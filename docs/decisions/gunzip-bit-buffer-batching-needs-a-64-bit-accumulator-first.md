---
title: "gunzip's bit refill is free; the cost is the per-symbol decode loop"
kind: "decision"
summary: "Ablating the bit refill entirely changes gunzip's time not at all (15.459 vs 15.496 ms), so batching it was never going to help; the cost is per-symbol huffman decode plus the output write, and the fix is an inflate_fast-style loop."
tags: [gunzip, inflate, ablation, negative-result, darwin]
created: "2026-12-12T19:00:56.533Z"
updated: "2026-12-12T19:19:36.064Z"
---
`gunzip` on text runs about 2× the system tool, and the obvious suspect — the byte-at-a-time refill in `fill_bitbuffer()`, one call per decoded symbol — is **not where the time goes**. An env-gated ablation that made the refill a no-op entirely changed nothing: 15.459 ms with the fill versus 15.496 ms without, on 15 MB of text. Four batched-refill variants had already failed to produce a working patch; this measurement says no working variant would have gained anything either.

## The measurement

| condition, 15 MB text, floor 3.6 ms at the time | p50 |
| --- | ---: |
| `gunzip -c` with the byte-at-a-time fill | 15.459 ms |
| same build, `BB_NOFILL=1` (refill disabled entirely) | 15.496 ms |
| `/usr/bin/gzip -d -c` | 7.791 ms |
| `/bin/cat` of the 15 MB output (pure write) | 5.892 ms |

The fill is free because it only runs when the bit buffer runs low, and a symbol costs one table lookup plus a shift either way. What remains above the write is per-symbol work in the huffman decode (`huft_decode` on the two-level tables) and the match copy in `inflate_codes`, and `cat` shows ~5.9 ms of the 15.5 is the output write itself.

## What the fix actually requires

An `inflate_fast`-style loop, as zlib has: a 64-bit bit accumulator, 8+ decoded symbols per bounds check, and the length/distance copy inlined against direct window pointers. That is a rewrite of the decode core, not a tweak, and it is the only change that would move this number. Recorded so the next attempt starts from the ablation rather than from the refill.

```mermaid
flowchart TD
  A["gunzip text: 15.5 ms vs native 7.8"] --> B["ablate the bit refill: no-op"]
  B --> C["15.496 ms: identical"]
  C --> D["the refill is not the cost; batching it cannot help"]
  D --> E["per-symbol huft_decode + match copy + ~5.9 ms of output write"]
  E --> F["real fix: inflate_fast-style loop with a 64-bit accumulator"]
```
