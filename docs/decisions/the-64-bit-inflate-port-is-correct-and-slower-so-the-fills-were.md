---
title: "The 64-bit inflate port is correct and slower — the fills were never the cost"
kind: "decision"
summary: "The 64-bit accumulator port passes every correctness check yet is slower (0.36 vs 0.31 s CPU), proving the refills were never gunzip's cost; six mechanisms now leave the 3.4x untouched, so attribution needs a working profiler."
tags: [gunzip, inflate, 64-bit, negative-result, profiling, darwin]
created: "2026-12-12T20:15:57.317Z"
updated: "2026-12-12T20:15:57.317Z"
---
The 64-bit accumulator port was finished correctly and then **reverted for being slower**: 0.36 s CPU against the current binary's 0.31 for 200 MB of text. It passes every correctness check — 21/21 corpus × level decodes byte-identical, a three-member concatenated gzip of exactly the right length and checksum, `zcat`, `gunzip -t`, `zip`/`unzip`, and every input length 1–64 — so the work was real and the arithmetic right. The measurement is what kills it: the fills were never the cost, so making each fill move four bytes instead of one only adds a `memcpy` and a 64-bit shift per call.

## What the port had to do, and now knows

1. Widen **every** bit-buffer holder: `gunzip_bb`, `inflate_codes_bb`, `inflate_stored_b` and the locals `b`, `b_stored`, `b_dynamic`. Widening only some truncates on write-back and yields empty output.
2. Cap the fill so at most 32 bits are in flight — 4 bytes only at `k == 0`, 2 bytes only at `k <= 16` — because the 4 bytes of slack in front of `bytebuffer` bound the end-of-stream rewind.
3. Rewind by **pure offset move**: `bytebuffer_offset -= gunzip_bk / 8`. The refill only advances the offset, so the bytes it pulled are still in the buffer; the old code's byte-by-byte rewrite shifts the partial byte's bits, which is why every variant that reconstructed bytes failed with `crc error` while producing correct output. `floor(bits/8)` is exactly where the trailer starts.

## The conclusion about gunzip's 3x

Decode is 417 of 484 ms CPU (24 ns/symbol for 17.5 M symbols). It is unaffected by: batched refills (32-bit or 64-bit), `ALWAYS_INLINE` on the fill, hoisting the nine state fields into locals, the overlap-copy strategy, `GUNZIP_WSIZE` 32 K → 64 K, and now the full 64-bit accumulator. Six independent mechanisms, no movement — so the cost is not in any of the pieces the code visibly spends its time in. Attribution needs a profiler that works: `sample` returns no call graph for this binary even signed and unstripped, and `dtrace` needs root. Until that exists, further edits here are guesses, and this file has already absorbed more than a dozen.

The shipped gunzip win remains `0102`, stored blocks copied rather than fetched per byte (66.9 → 9.35 ms on incompressible data).

```mermaid
flowchart TD
  A["64-bit port: correct on 21/21 + multi-member + zip + len 1..64"] --> B{"CPU vs current"}
  B -->|"0.36 s vs 0.31 s"| C["regression: revert"]
  C --> D["decode 417/484 ms unchanged by 6 mechanisms"]
  D --> E["next: a working profiler (root dtrace or Instruments), not another edit"]
```
