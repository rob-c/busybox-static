---
title: "The 256-byte line-buffer step is not the cost — and a loaded Mac is not a benchmark"
kind: "gotcha"
summary: "Darwin's realloc extends in place, so geometric growth in the line reader changed nothing (1217 vs 1178 ms) — and at load 100 the bench floor is 57 ms, where no latency number means anything."
tags: [latency, bench, darwin, load, sed, libbb]
created: "2026-12-10T05:07:36.950Z"
updated: "2026-12-10T05:07:36.950Z"
---
The 256-byte growth step in `bb_get_chunk_from_file()` (`src/libbb/get_line_from_file.c`, used by 53 files: `xmalloc_fgetline`, `xmalloc_fgets`) looks like O(n²) and is not: on Darwin `xrealloc` extends a large buffer in place, so a 15 MB line pays for the per-byte `getc` loop (~15M calls, already `getc_unlocked` via `libbb.h`) and not for the reallocs. Measured before/after a geometric-growth rewrite: **1217 vs 1178 ms** for `sed -n 1p` on a single 15 MB line — inside the noise, so the change was reverted rather than left in a 53-applet path unproven.

## What the numbers did say

| workload (15 MB, one line) | native | busybox |
| --- | ---: | ---: |
| `sed -n 1p` | 184 ms | 1178 ms |
| `sed s/zzz/y/g` | 277 ms | 1409 ms |
| `grep -c` | — | 88 ms |
| `wc -l` | — | 82 ms |
| `cat` | — | 113 ms |

Those were taken at an OS floor of **57.6 ms**, i.e. a machine ~30× loaded, so only the ratios are usable. The remaining 4-6x on `sed` for a single enormous line is the getc loop, and the next real attempt is a bulk `fread` + `memchr` reader — which needs a pushback scheme for the bytes it over-reads, and a quiet machine to prove it.

## Read the floor before believing anything

`sysctl -n vm.loadavg` returned **103.75 / 201.62 / 227.51** with five unrelated Python processes near 100% each. `build/bench-driver` reported the OS floor as 57.6 ms against the documented 1.7-2.0 ms baseline. Under that, a "2x" or a "10%" is meaningless, and a timing assertion like `tests/ash-nofork.sh`'s `S1 under 40 ms p50` fails on *every* binary — it did, on both the patched and the pre-change build (149 vs 116 ms).

```mermaid
flowchart LR
  A["latency change"] --> B["build/bench-driver floor row"]
  B -->|"1.7-2.3 ms"| C["quote p50 and ratios"]
  B -->|"> 3 ms"| D["only floor-normalised ratios, and only for large deltas"]
  D --> E["loadavg 100: stop, measure later"]
```
