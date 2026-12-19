---
title: "The launch floor is exec and dyld, not bindings, bytes or our code"
kind: "decision"
summary: "Bindings 9046→477, a 6.3 MB hello and our 45 µs startup all leave the floor unchanged, so minos bumps and vendor dylibs are dead ends; the deflate stored-skip was reverted for corrupting output."
tags: [launch, dyld, fixups, gzip, negative-result, darwin]
created: "2026-12-12T02:43:33.823Z"
updated: "2026-12-12T02:43:33.823Z"
---
Four hypotheses about the last two latency gaps were tested and each came back negative or unsafe, so nothing shipped for them: **chained fixups do not help launch**, **image bytes are free at exec**, **busybox's own startup is 45 µs**, and **a stored-block shortcut in deflate corrupts output**. Together they close the launch question and mark gzip as needing a rewrite rather than a tweak.

## The numbers that settle the launch question

| measurement | result |
| --- | ---: |
| `busybox true`, classic bind opcodes | 3.992 ms (9,046 bindings) |
| `busybox true`, chained fixups (minos 12, `-Wl,-fixup_chains`) | 3.961 ms (**477 bindings**) |
| hello-world, 16 KB | 2.317 ms |
| hello-world padded to 6.3 MB of `__const` | 2.269 ms |
| busybox `main()` entry → applet dispatch (`clock_gettime` prints) | **45 µs** |

So bindings cost nothing measurable, mapped bytes cost nothing measurable, and our own code costs 45 µs. The ~1.8 ms above a minimal Mach-O is exec/dyld work that no flag reachable from `build.sh` removes. Consequence: **do not raise `minos` to 12 or 13 for fixups**, and **do not split vendor libraries into dylibs** to shrink the image — neither would pay.

## The gzip attempt, and why it is out

Design was sound in principle: `flush_block` already decides stored-beats-compressed, so after a stored block, a 4 KB entropy probe (≥250 distinct bytes and ≥1500 of 2048 four-gram buckets) could skip the hash-chain search and `memcpy` 16 KB stored blocks instead. Measured failure: output decompressed **differently from the source** for random, mixed, PCM and photo data, sizes grew (PCM 3.85 → 6.58 MB), and random got *slower* (138 → 897 ms). The likely cause is copying from the window at `strstart` when the valid lookahead does not extend that far or the window has slid — precisely the invariant that makes deflate changes dangerous. Reverted; `patch-reconstruct` reports 0 differing files.

Next attempt at this should model the window invariants (`strstart`, `lookahead`, `block_start`, window sliding in `fill_window`) before writing a byte, and verify with the corpus matrix *plus* a decompressed-content comparison on every case, not just compressible ones.

```mermaid
flowchart TD
  A["launch floor: 1.8 ms above a minimal Mach-O"] --> B{"bindings? 9046 -> 477"}
  B -->|"floor unchanged"| C["no"]
  A --> D{"mapped bytes? 16 KB vs 6.3 MB hello"}
  D -->|"2.317 vs 2.269 ms"| C
  A --> E{"our code? T0->dispatch"}
  E -->|"45 us"| C
  C --> F["exec/dyld work: not addressable from build.sh"]
```
