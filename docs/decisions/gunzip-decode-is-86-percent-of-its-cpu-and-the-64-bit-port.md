---
title: "gunzip decode is 86% of its CPU, and the 64-bit port needs three steps"
kind: "decision"
summary: "CPU-time probes: decode is 417 of 484 ms (24 ns/symbol vs zlib's 7). The 64-bit port needs all bb holders widened, the fill capped at 32 bits, and the trailer read from the bit buffer — the last step is all that remains."
tags: [gunzip, inflate, profiling, cpu-time, darwin, inflate_fast]
created: "2026-12-12T20:11:20.693Z"
updated: "2026-12-12T20:11:20.693Z"
---
CPU-time probes (not wall — this machine's load makes wall-clock useless) put `gunzip`'s cost precisely: of 484 ms CPU for 200 MB of text, **decode is 417 ms**, CRC 25 ms, output write 37 ms. That is **24 ns per decoded symbol** for 17.5 M symbols (16.6 M matches + 0.87 M literals, mean match 12.6 bytes), against zlib's ~7 ns. Everything else in the function is rounding error, so only the symbol loop matters.

## Why the local fixes all missed

The loop pays four inlined `fill_bitbuffer` calls per match — length code, length extra bits, distance code, distance extra bits — and each reloads `bytebuffer_offset`/`bytebuffer_size` from the state struct. Inlining, batching the fill with a 32-bit accumulator, hoisting the code fields, and enlarging the window all changed nothing (see the sibling decision doc), because with 32 bits you can still only decode one field per fill.

The structural fix is zlib's `inflate_fast`: a 64-bit accumulator, several fields decoded per bounds check, and the trailer read out of the bit buffer.

## What the 64-bit port needs, in order

1. Widen **every** bit-buffer holder, not just the accumulators: `gunzip_bb`, `inflate_codes_bb`, `inflate_stored_b` plus the locals `bb`/`b`/`b_stored`/`b_dynamic`. Widening only the locals truncates on write-back and produces empty output.
2. Guard the batched fill so at most 32 bits are in flight — 4 bytes only when `k == 0`, 2 bytes when `k <= 16` — because the four bytes of slack in front of `bytebuffer` are what the end-of-stream rewind depends on.
3. **Read the gzip trailer from the bit buffer**, not by rewinding `bytebuffer`: `crc = bb & 0xffffffff; bb >>= 32; k -= 32;` and refill for ISIZE. Rewinding was measured both ways — `floor(k/8)` bytes pushed back leaves 6 of 21 corpus decodes failing with `crc error`, `ceil(k/8)` leaves 15 — so the rewind convention alone cannot express where the trailer starts once a fill over-reads by more than one byte.

Steps 1 and 2 are done and verified (21/21 decodes produce the correct bytes); step 3 is what remains. The port is one change away from working, and the failure mode is exactly `crc error` with correct output, never corrupted data.

```mermaid
flowchart TD
  A["gunzip CPU 484 ms / 200 MB"] --> B["decode 417 ms (86%)"]
  A --> C["crc 25 ms"]
  A --> D["write 37 ms"]
  B --> E["24 ns/symbol, 17.5M symbols"]
  E --> F["4 inlined fills per match reload bytebuffer state"]
  F --> G["64-bit accumulator + multi-field decode (inflate_fast)"]
  G --> H["done: widen all bb holders, guard the fill to 32 bits"]
  G --> I["remaining: read the trailer from bb, not by rewinding bytebuffer"]
```
