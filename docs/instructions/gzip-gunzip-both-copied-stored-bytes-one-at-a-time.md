---
title: "gzip and gunzip both copied stored bytes one at a time"
kind: "instruction"
summary: "Chunked memcpy on both stored-block paths took gunzip of 15 MB incompressible data from 66.9 to 9.35 ms; gzip's remaining gap is the match search, proved by `-1`/`-6`/`-9` costing the same."
tags: [gzip, gunzip, inflate, deflate, latency, darwin]
created: "2026-12-11T10:21:25.831Z"
updated: "2026-12-11T10:21:25.831Z"
---
Both ends of the gzip path fetched one byte at a time even though the bytes were already contiguous in memory: `inflate_stored()` in `decompress_gunzip.c` called `fill_bitbuffer(..., 8)` per byte (a call, a bounds test, a shift-or) and `copy_block()` in `gzip.c` wrote with `put_8bit` per byte (a store, an `outcnt` compare, a branch). Chunked `memcpy` on each took `gunzip` of 15 MB of incompressible data from 66.9 to **9.35 ms** (native 4.59) and the 4 MB text case from 17.7 to **7.39 ms**.

The deflate side barely moved (538.8 → 503.7 ms) and that is itself the finding: `gzip -1`, `-6` and `-9` all cost the same ~570 ms on incompressible input, so the remaining 500 ms is the match search and window fill, not the block copy. Decompress-side work is done; compress-side needs a profile of `longest_match`/`fill_window`.

## Verification

`gunzip` output byte-identical for `-1/-2/-6/-9` over random, zeros and mixed data; compressed output byte-identical for the same matrix; zip/unzip, `zcat` and `gunzip -t` all clean; archival and coreutils parity suites green.

```mermaid
flowchart TD
  A["gunzip -c 15MB random: was 66.9 ms"] --> B["inflate_stored: fill_bitbuffer per byte"]
  B --> C["memcpy from bytebuffer to window"]
  C --> D["9.35 ms (native 4.59)"]
  E["gzip -6 -c 15MB random: 503.7 ms"] --> F{"level changes it?"}
  F -->|"-1 = -6 = -9"| G["no: match search + fill_window, not the copy"]
```
