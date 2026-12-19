---
title: "The copy bottleneck was the cipher: hardware-AES detection put aes256-gcm first, 2x over our chacha"
kind: "discovery"
summary: "Profiling showed the cipher WAS the copy bottleneck: hardware-AES-detected aes256-gcm runs 2x our chacha (688 vs 336 MB/s) — now the preferred AEAD where AES is accelerated, chacha stays the fallback."
tags: [ssh, cipher, aes-gcm, chacha20-poly1305, throughput, copy, latency, hardware-aes]
created: "2026-12-14T20:39:18.943Z"
updated: "2026-12-14T20:39:18.943Z"
---
The last copy-latency residual is closed: our raw ssh channel now moves data FASTER than the system pipeline, because the AEAD cipher choice is made by measurement instead of by habit. Both ends of our ssh transport preferred chacha20-poly1305 (our hand-written plain-C implementation, ~336 MB/s over loopback cat); the system pipeline (`/usr/bin/ssh host 'cat >f'`, LibreSSL) did 448 MB/s. Profiling both sides of a bulk transfer showed the CPU is almost entirely in `chacha20_block` and `poly1305_process` — the cipher itself, not allocation or queueing. Forcing aes256-gcm via the existing `-o Ciphers=` pin measured **688 MB/s**: the vendored mbedtls uses the ARMv8 AES instructions on Apple Silicon (aesce.c), exactly 2x our chacha. So the transport now DETECTS hardware AES and offers the GCM AEAD first wherever it exists: Apple Silicon (always), x86 via AES-NI (`__builtin_cpu_supports("aes")`), linux-arm64 via `getauxval(AT_HWCAP) & HWCAP_AES`, FreeBSD-arm64 via `elf_aux_info`; everywhere else chacha20-poly1305 stays first. Both ciphers are always offered and negotiated — only the order moves, and `-o Ciphers=` can still pin either one.

```mermaid
flowchart LR
    A["cat 64 MiB: ours 336 MB/s<br/>vs system pipeline 448"] --> B["sample(1) both sides:<br/>chacha20_block + poly1305<br/>dominate the CPU"]
    B --> C["zero-code A/B via the existing<br/>-o Ciphers= pin: gcm = 688 MB/s"]
    C --> D["aes_hw(): Apple Silicon / AES-NI /<br/>HWCAP_AES runtime detection"]
    D --> E["offer gcm first where detected,<br/>chacha first everywhere else,<br/>both always negotiated"]
    E --> F["final: cat 654, --put 656,<br/>--get 570 MB/s — all above<br/>the system pipeline's 469"]
```

## Final copy table (n=30, p50, loopback)

| case | ours | best competitor | verdict |
| --- | ---: | ---: | --- |
| put 1 KiB | **14.9 ms** | scp->ours 30.7, scp->system 75.0 | fastest by 2-5x |
| get 1 KiB | **15.1 ms** | — | same |
| put 64 MiB | **656 MB/s** | system pipeline 469, scp 315/245 | 1.4x the system pipeline |
| get 64 MiB | **570 MB/s** | system pipeline 469 | 1.2x |
| raw `cat >f` 64 MiB | **654 MB/s** | system pipeline 469 | residual CLOSED |

Everything else held: full session 20.0 vs 65.6 ms, keystroke RTT 0.11 vs 0.08 ms, TLS GET 6.6 vs 8.9 ms, callback 8.0 ms. Green: ssh-client 91 (x2), sshd-suite 35, fetch-transfer 34 (digests verified both directions), reverse-ssh 22, dial-catch 46, and all four hostile corpora (24+22+299+12, 0 failed) — the corpus matters here: the default cipher changed, and the hostile suites re-proved the transport refuses malformed input under the new default. Patches: ssh.c folded into 0128 via regen-ssh-patch.sh; patchcheck checked=145 bad=0.

## What to remember

- Our hand-written chacha20-poly1305 is the transport's CPU ceiling (~336 MB/s per direction on this machine). Any future bulk-throughput work should look at NEON-vectorizing it or at the remaining per-packet copies — but with hardware AES detected, chacha is now only the no-hardware fallback, so the payoff is small.
- The sample(1)-profile-then-ablate loop found this in one pass: profile said chacha+poly dominated; the existing `-o Ciphers=` pin provided a zero-code A/B that measured the alternative before any preference change was written.
- A cipher-preference change is a behavioral change for every peer: it must be (a) negotiated (both always offered), (b) pinnable (`-o Ciphers=chacha...` still works, verified), (c) re-run against the hostile corpora, not just the functional suites.
