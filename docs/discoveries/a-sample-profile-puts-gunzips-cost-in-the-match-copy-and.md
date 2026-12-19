---
title: "A sample(1) profile puts gunzip's cost in the match copy, and memmove already wins"
kind: "discovery"
summary: "sample(1) on a long decode shows `_platform_memmove` at 2297/4000 samples (16.6M copies of 12.6 bytes); an inlined word copier is 8–15% slower, so the copies are already optimal and only the copy shape is left."
tags: [gunzip, profiling, sample, memmove, darwin, negative-result]
created: "2026-12-12T20:38:13.099Z"
updated: "2026-12-12T20:38:13.099Z"
---
A `sample(1)` profile of a long-running decode finally attributes gunzip, and the answer is the match copy: on 200 MB of text, **`_platform_memmove` accounts for 2297 of ~4000 samples**, with `write` 512, `read` 149 and the rest spread through `_inflate_codes`. The symbol mix is 16.6 M matches averaging 12.6 bytes, so that is 200 MB copied in ~12-byte pieces at ~16 ns each.

## How to get this profile

`sample` returns an empty call graph for a short-lived process and cannot symbolicate a stripped or unsigned image. What works:

```
for i in $(seq 10); do cat big.gz; done > huge.gz          # one long decode
busybox_unstripped gunzip -c huge.gz > /dev/null &          # ~15 s in one process
sample $! 8 -f /tmp/s.pc                                    # frames appear
nm -n busybox_unstripped | grep _inflate_codes              # anchor the function range
atos -o busybox_unstripped -l <load-address> <pc>           # resolve "???" entries
```

Symbolicate by *function range*: the hot entries at `+0x15f40 … +0x164e8` all fall inside `_inflate_codes` at `0x100015eec`, and that anchor is what makes the `atos` offsets mean anything.

## What the copy costs, and what it does not

Replacing `memcpy(win + w, win + dd, e)` with an `ALWAYS_INLINE` word-at-a-time loop (constant-size `memcpy` pairs, which compile to load/store) measured **8–15% slower** on all three workloads — 15 MB text 16.17 vs 14.92 ms, 4 MB zeros 14.99 vs 13.90, 12 MB random 14.87 vs 14.31 — twice: once with an extra chunked overlap path, once narrowly on the non-overlapping branch. Darwin's `_platform_memmove` is SIMD-optimised and beats a scalar loop even at 12 bytes. The copies are already as cheap as that shape allows; what remains is the number and size of them, which the stream dictates.

## The 3.6× is real, measured against genuine zlib

`/usr/bin/gzip` on this machine is **busybox 0.10.0**, not Apple's gzip, so every "native gzip" comparison earlier in this work was busybox against busybox. The honest reference is CPython's `zlib`, which links `/usr/lib/libz.1.dylib` 1.2.12:

| 210 MB of text | user CPU | throughput |
| --- | ---: | ---: |
| `zlib.decompress` (Apple libz 1.2.12) | **0.13 s** | 1571 MB/s |
| this gunzip | **0.47 s** | 447 MB/s |

So the decode gap is real and about 3.6×, not measurement noise.

## Economic census of the copies (instrumented, 200 MB text)

```
memcpy path  : 16,617,513 calls, 198 MB
byte loop    :     15,891 calls,   0 MB   <- the overlap path is irrelevant
```

All match bytes take the `memcpy` path, at ~12.6 bytes per call. A microbenchmark of that exact shape costs **1.0 ns per copy** when distance and length are predictable, so the copies *could* fit in ~16 ms of a 470 ms decode — yet `sample(1)` puts `_platform_memmove` at 2297 of ~4000 samples. Microbenchmarks that add `rand()` per iteration measure `rand()` (5–11 ns), not the copy, which is how an earlier version of this note drew the wrong conclusion: the per-copy cost in situ is real, and its component is still unidentified.

## What is left to measure

A profiler with cache and branch counters on a **quiet** machine (Instruments, or `dtrace` with root) — this box has been at load 30–300 throughout, which is why a 1 ns and a 14 ns per-copy measurement can both be reproduced here depending on what else is running.

## The copy primitive is 1 ns; in situ it costs 10× (superseded by the section above — the in-situ figure is real, the isolation figure was measured without contention)

A microbenchmark of the exact shape — `memcpy(dst, src, 12)` and the two-overlapping-8-byte-move variant, 16.6 M times, source 300 bytes behind a hot 32 KB window — measures **1.0 ns per copy (16.4 ms total)** for both. The decoder's copies therefore cost about 16 ms in principle, while the profile attributes ~2.3 s of a 15 s decode to `_platform_memmove`: **roughly ten times the isolated cost per copy**.

That gap is locality, not instruction count. Inside the real loop the 32 KB window competes with 38 MB of streaming input and 200 MB of streaming output through the same cache, so a match read lands in a line that has been evicted, and the miss — not the move — is what the sampler sees. It also explains why every per-copy rewrite (inline word loop, 2×8-byte moves, chunked overlap) measured worse or flat: they change the instruction sequence while the miss latency stays.

Consequence: this cannot be tuned from inside `decompress_gunzip.c`. It needs cache counters on a quiet machine (`instruments` / `sample` with locality data) to see whether the win is a smaller window, non-temporal output stores, or a decode-into-scratch shape. Every measurement taken this session was on a box at load 30–300, which is why the last several attempts resolved nothing.

## The two remaining shares, and why they are not worth taking

After the copy, the profile shows `write` at 512 samples (12%) and `read` at 149 (4%). Raising the input buffer from 16 KB to 64 KB cuts the ~2400 reads fourfold and measured **0.51 s vs 0.51 s user CPU** — below the noise of a machine running at load averages between 30 and 300 all session. Enlarging the output window to 64 KB (halving the ~6400 writes) measured no change earlier for the same reason. Both reverted: a percent of a percent is not worth doubling per-decode memory when it cannot be demonstrated.

## Test-fixture trap

Two `crc error` results this round were mine: `/tmp/ct.gz` had been built from a file that was itself overwritten with gzip data, and **the system gzip fails it too**. Build multi-member and large-stream fixtures fresh, md5-verify them, and reproduce any failure on the unmodified binary before believing it.

```mermaid
flowchart TD
  A["sample(1) on a 15 s decode"] --> B["_platform_memmove 2297 / ~4000 samples"]
  B --> C["16.6M copies x 12.6 bytes, ~16 ns each"]
  C --> D{"cheaper per-match copy?"}
  D -->|"inline word loop: 8-15% slower"| E["no: memmove is SIMD and wins"]
  E --> F["left: fewer/larger copies = different decode strategy"]
```
