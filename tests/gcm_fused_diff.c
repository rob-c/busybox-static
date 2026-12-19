/* Differential + known-answer test for the fused AArch64 AES-GCM bulk path
 * (vendor/bb_gcm_aesce.c, hooked in by vendor/gcm-hook.awk). Reference =
 * Mbed TLS's own per-block path: updates under 256 bytes never take the
 * fused path, so one big update must equal the same data fed in small
 * chunks, byte for byte and tag for tag; plus random chunking (partial-block
 * offsets before the bulk path), in-place decrypt, a forced 32-bit counter
 * wrap, all three key sizes, non-96-bit IVs, and the NIST self-test.
 * Built and run by tests/gcm-fused-diff.sh. */
#define MBEDTLS_ALLOW_PRIVATE_ACCESS
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "mbedtls/gcm.h"
static unsigned long long rs = 88172645463325252ULL;
static unsigned rnd(void){ rs ^= rs<<13; rs ^= rs>>7; rs ^= rs<<17; return (unsigned)rs; }
static void fill(unsigned char *p, size_t n){ for(size_t i=0;i<n;i++) p[i]=(unsigned char)rnd(); }
/* encrypt with update sizes from mode: 0 = one call, 1 = <=200-byte chunks (never fused), 2 = random 1..5000 */
static void enc(int mode, int kb, const unsigned char *key, const unsigned char *iv, size_t ivl, const unsigned char *aad, size_t al,
                const unsigned char *pt, size_t n, unsigned char *ct, unsigned char tag[16], int wrap, int dir){
  mbedtls_gcm_context g; mbedtls_gcm_init(&g); mbedtls_gcm_setkey(&g, MBEDTLS_CIPHER_ID_AES, key, kb);
  if (mbedtls_gcm_starts(&g, dir, iv, ivl)) abort();
  if (wrap) { g.y[12]=0xff; g.y[13]=0xff; g.y[14]=0xff; g.y[15]=0xf3; }
  if (al && mbedtls_gcm_update_ad(&g, aad, al)) abort();
  size_t off=0, olen; while (off < n) { size_t c = mode==0 ? n-off : mode==1 ? 1+rnd()%200 : 1+rnd()%5000; if (c>n-off) c=n-off;
    if (mbedtls_gcm_update(&g, pt+off, c, ct+off, c, &olen)) abort(); off += c; }
  unsigned char rest[16]; if (mbedtls_gcm_finish(&g, rest, sizeof rest, &olen, tag, 16)) abort(); mbedtls_gcm_free(&g); }
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
int main(void){
  if (mbedtls_gcm_self_test(0)) { puts("NIST self-test FAILED"); return 1; } puts("NIST self-test ok");
  enum{MAX=40000}; unsigned char *pt=malloc(MAX),*c0=malloc(MAX),*c1=malloc(MAX),*c2=malloc(MAX),*dt=malloc(MAX), key[32], iv[64], aad[128], t0[16],t1[16],t2[16],t3[16];
  long cases=0, bad=0;
  for (int it=0; it<6000; it++) {
    int kb = 128 + 64*(it%3); size_t n = rnd()% (it%10==0 ? MAX : 4200); size_t ivl = (it%4==0) ? 1+rnd()%60 : 12; size_t al = rnd()%3 ? rnd()%100 : 0; int wrap = (it%7==0);
    fill(key,32); fill(iv,ivl); fill(aad,al); fill(pt,n);
    unsigned long long seed = rs;
    enc(0,kb,key,iv,ivl,aad,al,pt,n,c0,t0,wrap,MBEDTLS_GCM_ENCRYPT);
    enc(1,kb,key,iv,ivl,aad,al,pt,n,c1,t1,wrap,MBEDTLS_GCM_ENCRYPT);
    enc(2,kb,key,iv,ivl,aad,al,pt,n,c2,t2,wrap,MBEDTLS_GCM_ENCRYPT);
    memcpy(dt,c0,n); enc(0,kb,key,iv,ivl,aad,al,dt,n,dt,t3,wrap,MBEDTLS_GCM_DECRYPT);   /* in place */
    cases++;
    if (memcmp(c0,c1,n)||memcmp(t0,t1,16)||memcmp(c0,c2,n)||memcmp(t0,t2,16)||memcmp(dt,pt,n)||memcmp(t3,t0,16)) {
      if (bad++<5) printf("MISMATCH it=%d kb=%d n=%zu ivl=%zu al=%zu wrap=%d (seed %llx)\n",it,kb,n,ivl,al,wrap,seed); }
  }
  printf("differential: %ld cases, %ld mismatches\n", cases, bad);
  enum{REC=16384, TOTAL=256<<20}; unsigned char tag[16];
  for (int kb=128; kb<=256; kb+=128) { mbedtls_gcm_context g; mbedtls_gcm_init(&g); mbedtls_gcm_setkey(&g,MBEDTLS_CIPHER_ID_AES,key,kb);
    double s=now(); for(long q=0;q<TOTAL;q+=REC) mbedtls_gcm_crypt_and_tag(&g,MBEDTLS_GCM_ENCRYPT,REC,iv,12,NULL,0,pt,c0,16,tag);
    double e=now(); for(long q=0;q<TOTAL;q+=REC) mbedtls_gcm_auth_decrypt(&g,REC,iv,12,NULL,0,tag,16,c0,c1);
    printf("AES-%d-GCM 16K records: encrypt %6.0f MB/s, decrypt+verify %6.0f MB/s\n", kb, TOTAL/1e6/(e-s), TOTAL/1e6/(now()-e)); mbedtls_gcm_free(&g); }
  return bad ? 1 : 0; }
