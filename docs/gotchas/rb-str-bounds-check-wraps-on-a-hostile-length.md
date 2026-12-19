---
title: "`rb_str`'s bounds check wraps on a hostile length"
kind: "gotcha"
summary: "An SSH length field near 2^32 makes `off + len > len` wrap and pass, handing callers a wild pointer with a 4 GB length; test subtraction-first, bound writer growth, and compare MACs in constant time."
tags: [ssh, security, oob, integer-overflow, constant-time, zeroize]
created: "2026-12-13T14:35:20.263Z"
updated: "2026-12-13T14:35:20.263Z"
---
The SSH client's only trust boundary is the server, so every length, count and key blob it receives is hostile input. An adversarial pass found one memory-safety bug and three hardening gaps; all are fixed, and the invariant list now lives at the top of `src/networking/ssh.c`.

```text
                hostile server                         client
   KEXINIT: str len = 0xFFFFFFF8  ──►  rb_u32() = 4294967288
   (no bytes follow)                   naive test: off(23) + len → wraps to 15
                                       "15 > b->len"? false  → ACCEPTED
                                       returns p+WILD, *n = 4 GB  → OOB read/write
                                       fixed test: len > b->len  → REJECTED
                                       "truncated string (len 4294967288, 0 left)"
```

## The bug: a wrapped bounds check in `rb_str`

`rb_str()` read a 32-bit length and tested `b->off + len > b->len`. That sum **wraps**: with `off = 23` and `len = 0xFFFFFFF8` it evaluates to 15, the test passes, `b->off += len` wraps back, and the caller is handed a pointer outside the packet with a length of ~4 GB. Reproduced with a hostile peer that sends one KEXINIT whose first name-list declares `0xFFFFFFF8` bytes; the client now reports `truncated string` and exits.

The fix tests subtraction-first, which cannot overflow:

```c
if (len > b->len || b->off > b->len - len)   /* NOT off + len > b->len */
```

`wb_need()` had the same shape (`(b->len + n) * 2 + 128` as a capacity) and now checks for overflow before growing. RSA host keys are bounded to 8192 bits and a 4-byte exponent, because verifying against a 40 KB modulus is quadratic work a hostile server gets for free.

## Hardening

- **Constant-time MAC comparison**: `memcmp` on the poly1305 tag and the HMACs leaked how much of the tag matched — a forgery oracle over a network. Both use `mbedtls_ct_memcmp` now.
- **Secrets wiped**: `scrub_secrets()` runs from an `atexit` hook and zeroizes `k_send`/`k_recv`/`ks_send`/`ks_recv`, the identity key material, the session id and the RSA context, so they do not outlive the process or land in a core dump.
- **Window inflation capped**: a peer could add arbitrary values to our send window; accumulation now saturates.

## The regression this pass also caught

`rekey` was broken in the shared tree: the sequence reset was gated on `!was_enc_out`, i.e. "first exchange only". Under strict KEX the reset happens on **every** NEWKEYS — asyncssh does `if pkttype == MSG_NEWKEYS and self._strict_kex: self._send_seq = 0` with no first-exchange condition. Gating it desynchronises the next rekey, which shows as `bad ciphertext length` on the peer's first packet after NEWKEYS. Confirmed by bisection: with every one of this pass's edits reverted the rekey still failed.

## What a reviewer should check next

The seven invariants at the top of `ssh.c` — all wire reads through `rb_*`, all writes through `wb_*`, PKTMAX before any read, padding validated before use, constant-time compares, secrets scrubbed, loops terminate — are the checklist. The hostile-peer case is a permanent regression test in `tests/ssh-client.sh`: it fails if the client crashes or accepts an oversized string instead of reporting `truncated string`.
