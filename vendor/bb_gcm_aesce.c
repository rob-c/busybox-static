/*
 * bb_gcm_aesce.c - fused AES-GCM bulk path for Mbed TLS on AArch64.
 *
 * Mbed TLS 3.6's GCM encrypts one 16-byte block per call into the block
 * cipher layer, XORs it through memory three times, then does one GHASH
 * multiply-and-reduce per block. Each block's work goes through memory and a
 * call boundary, which the CPU can barely overlap: inside a Linux VM on Apple
 * silicon that path ran AES-GCM at ~0.6 GB/s while the same AES instructions,
 * interleaved, run at 11 GB/s. This file is that interleaving:
 *
 *  - 8 counter blocks are encrypted together with the round keys in
 *    registers (ARMv8 AESE/AESMC), XORed with the input in registers;
 *  - GHASH over those 8 ciphertext blocks is 8 carry-less products
 *    accumulated unreduced and reduced once, using precomputed H^1..H^8:
 *      X' = (X ^ C0)·H^8 ^ C1·H^7 ^ ... ^ C7·H^1
 *    (multiplication is linear before reduction, so this equals 8 rounds of
 *    X = (X ^ Ci)·H exactly).
 *
 * The arithmetic is Mbed TLS's own (library/aesce.c: the bit-reflected
 * domain via vrbitq_u8, poly_mult_128 and poly_mult_reduce), so the result is
 * bit-identical to the per-block path; vendor/build-vendor.sh hooks this in
 * front of mbedtls_gcm_update()'s full-block loop only when GCM has already
 * chosen the AESCE acceleration (CPU support detected at setkey time), and
 * the per-block loop still handles whatever is left (< 8 blocks).
 *
 * Built only for AArch64 with clang/GCC; elsewhere it compiles to nothing
 * and the hook is not emitted.
 */
#if defined(__aarch64__) && (defined(__clang__) || defined(__GNUC__))

#include <arm_neon.h>
#include <stddef.h>
#include <stdint.h>

/* AES + PMULL instructions for these functions only: the binary stays
 * runnable on cores without them, and GCM only reaches here after the
 * runtime check (MBEDTLS_AESCE_HAS_SUPPORT) chose the AESCE path. */
#if defined(__clang__)
#pragma clang attribute push (__attribute__((target("aes"))), apply_to = function)
#else
#pragma GCC push_options
#pragma GCC target ("+crypto")
#endif

static inline uint8x16_t pmull_lo(uint8x16_t a, uint8x16_t b)
{
	return vreinterpretq_u8_p128(vmull_p64(
		(poly64_t) vgetq_lane_u64(vreinterpretq_u64_u8(a), 0),
		(poly64_t) vgetq_lane_u64(vreinterpretq_u64_u8(b), 0)));
}

static inline uint8x16_t pmull_hi(uint8x16_t a, uint8x16_t b)
{
	return vreinterpretq_u8_p128(vmull_high_p64(vreinterpretq_p64_u8(a),
	                                            vreinterpretq_p64_u8(b)));
}

/* (h, m, l) ^= unreduced a·b — aesce.c's poly_mult_128, accumulating */
static inline void mul_acc(uint8x16_t a, uint8x16_t b,
                           uint8x16_t *h, uint8x16_t *m, uint8x16_t *l)
{
	uint8x16_t c = vextq_u8(b, b, 8);

	*h = veorq_u8(*h, pmull_hi(a, b));
	*l = veorq_u8(*l, pmull_lo(a, b));
	*m = veorq_u8(*m, veorq_u8(pmull_hi(a, c), pmull_lo(a, c)));
}

/* aesce.c's poly_mult_reduce: modulo x^128 + x^7 + x^2 + x + 1 */
static inline uint8x16_t reduce(uint8x16_t h, uint8x16_t m, uint8x16_t l)
{
	const uint8x16_t zero = vdupq_n_u8(0);
	const uint8x16_t mod = vreinterpretq_u8_u64(
		vshrq_n_u64(vreinterpretq_u64_u8(vdupq_n_u8(0x87)), 64 - 8));
	uint8x16_t c = pmull_hi(h, mod);
	uint8x16_t d = pmull_lo(h, mod);
	uint8x16_t e = veorq_u8(c, m);
	uint8x16_t f = pmull_hi(e, mod);
	uint8x16_t g = vextq_u8(zero, e, 8);

	return veorq_u8(veorq_u8(veorq_u8(d, l), f), g);
}

static inline uint8x16_t gf_mul(uint8x16_t a, uint8x16_t b)
{
	uint8x16_t h = vdupq_n_u8(0), m = h, l = h;

	mul_acc(a, b, &h, &m, &l);
	return reduce(h, m, l);
}

/*
 * Encrypt/decrypt as many whole 8-block groups of `nblk` 16-byte blocks as
 * there are, exactly as mbedtls_gcm_update()'s per-block loop would:
 *   rk, nr   the AES encryption round keys (nr+1 of them, AESCE layout) and
 *            round count (10/12/14), from the GCM context's AES context;
 *   y        the GCM counter block; each block first increments its low 32
 *            bits (big-endian, wrapping) and encrypts it; updated on return;
 *   buf      the GHASH accumulator (standard byte order); updated;
 *   hkey     H = E_K(0^128) (standard byte order);
 *   decrypt  GHASH the input (decrypt) or the output (encrypt);
 *   in, out  may be the same buffer (in-place); must not otherwise overlap.
 * Returns the number of blocks processed (a multiple of 8, possibly 0).
 */
size_t bb_gcm_aesce_bulk(const unsigned char *rk, int nr,
                         unsigned char y[16], unsigned char buf[16],
                         const unsigned char hkey[16], int decrypt,
                         const unsigned char *in, unsigned char *out,
                         size_t nblk)
{
	uint8x16_t k[15], hp[8], x_acc, ybase;
	uint32_t ctr;
	size_t b;
	int i, r;

	if (nr != 10 && nr != 12 && nr != 14)
		return 0;
	nblk &= ~(size_t) 7;
	if (nblk == 0)
		return 0;

	for (i = 0; i <= nr; i++)
		k[i] = vld1q_u8(rk + 16 * i);

	/* hp[j] = H^(j+1), in the bit-reflected domain */
	hp[0] = vrbitq_u8(vld1q_u8(hkey));
	for (i = 1; i < 8; i++)
		hp[i] = gf_mul(hp[i - 1], hp[0]);

	x_acc = vrbitq_u8(vld1q_u8(buf));
	ybase = vld1q_u8(y);
	ctr = ((uint32_t) y[12] << 24) | ((uint32_t) y[13] << 16)
	    | ((uint32_t) y[14] << 8) | (uint32_t) y[15];

	for (b = 0; b < nblk; b += 8) {
		const unsigned char *ip = in + 16 * b;
		unsigned char *op = out + 16 * b;
		uint8x16_t s[8], d[8], c[8];
		uint8x16_t h = vdupq_n_u8(0), m = h, l = h;

		for (i = 0; i < 8; i++) {
			ctr++;
			s[i] = vreinterpretq_u8_u32(vsetq_lane_u32(
				__builtin_bswap32(ctr), vreinterpretq_u32_u8(ybase), 3));
			/* load all input first: out may alias in */
			d[i] = vld1q_u8(ip + 16 * i);
		}
		for (r = 0; r < nr - 1; r++)
			for (i = 0; i < 8; i++)
				s[i] = vaesmcq_u8(vaeseq_u8(s[i], k[r]));
		for (i = 0; i < 8; i++) {
			s[i] = veorq_u8(vaeseq_u8(s[i], k[nr - 1]), k[nr]);
			s[i] = veorq_u8(s[i], d[i]);
			vst1q_u8(op + 16 * i, s[i]);
			c[i] = vrbitq_u8(decrypt ? d[i] : s[i]);	/* the ciphertext */
		}

		mul_acc(veorq_u8(x_acc, c[0]), hp[7], &h, &m, &l);
		for (i = 1; i < 8; i++)
			mul_acc(c[i], hp[7 - i], &h, &m, &l);
		x_acc = reduce(h, m, l);
	}

	vst1q_u8(buf, vrbitq_u8(x_acc));
	y[12] = (unsigned char) (ctr >> 24);
	y[13] = (unsigned char) (ctr >> 16);
	y[14] = (unsigned char) (ctr >> 8);
	y[15] = (unsigned char) ctr;
	return nblk;
}

#if defined(__clang__)
#pragma clang attribute pop
#else
#pragma GCC pop_options
#endif

#else
/* not AArch64: nothing to build (ISO C wants a non-empty unit) */
typedef int bb_gcm_aesce_unused;
#endif
