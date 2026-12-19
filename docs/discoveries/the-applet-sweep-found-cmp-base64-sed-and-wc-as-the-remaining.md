---
title: "The applet sweep: cmp, base64 -d, sed-on-one-line and wc -w are the remaining hot spots"
kind: "discovery"
summary: "A 47-row applet sweep ranked the remaining latency: cmp 17.7x, base64 -d 15x, sed on one huge line 4.25x, wc -w 4.55x — and showed `base64` \"11x\" was a BSD syntax mismatch, not a loss."
tags: [latency, sweep, bench, cmp, base64, wc, sed]
created: "2026-12-11T03:08:18.254Z"
updated: "2026-12-11T03:08:18.254Z"
---
A sweep of 47 applet/workload pairs (`scripts/bench-applets.sh`, ours vs the system tool through `build/bench-driver`) found four use cases worth more than anything left on the plan: `cmp` at 17.7× (`468.7 → 8.72 ms` after the block prefix skipper, patch 0098, now 2.5× faster than Darwin's own), `base64 -d` at 15× internal (patch 0097), `sed` on a single 4 MB line at 4.25×, and `wc` with `-w`/`-m` at 4.55×. Everything else is launch-bound or already ahead.

## How to read the sweep

Sort by `busybox/native`. Rows under ~1.5× are launch cost: our floor is 3.6-4.0 ms against Darwin's 1.7-2.2, so `cat`, `head`, `stat`, `wc -c`, `xargs`, `id` cannot improve without shrinking the binary. A native side that exits in ~2 ms did no work, and the resulting "win" is fiction: `base64 15MB` read 11× until the native side was given BSD's spelling. BSD `base64` does not wrap by default (`-b num` sets it), so `/usr/bin/base64 -i f` was compared against our default `-w 76`; at the same width the two are 798.66 vs 785.07 ms, i.e. parity, and both pay it because 20 MB of 76-column output is 263k short writes.

| applet, 15 MB or 100k lines | darwin | busybox | ratio |
| --- | ---: | ---: | ---: |
| `sha256sum` 15 MB | 59.3 | 13.5 | **0.23×** |
| `grep -c` 15 MB binary | 100.7 | 25.1 | **0.25×** |
| `tail -c 1M` | 46.5 | 4.7 | **0.10×** |
| `od -c` 100k | 191.8 | 132.8 | **0.69×** |
| `sed -n 10,20p` 100k | 13.2 | 5.1 | **0.39×** |
| `cmp` 15 MB | 22.2 | 8.7 | **0.39×** |
| `gzip -c` 15 MB | 283.7 | 606.1 | 2.14× |
| `gunzip` 4 MB | 3.7 | 17.7 | 4.79× |
| `wc` (all counts) 100k | 3.3 | 14.8 | 4.55× |
| `sed s///g` one 4 MB line | 18.4 | 78.4 | 4.25× |
| `xxd` 100k | 126.0 | 181.8 | 1.44× |

```mermaid
flowchart TD
  A["row: ratio = busybox p50 / native p50"] --> B{"native exit status 0?"}
  B -->|no| C["NATIVE-FAILED: wrong spelling, no measurement"]
  B -->|yes| D{"ratio < 1.5"}
  D -->|yes| E["launch-bound: floor 3.6-4.0 vs 1.7-2.2 ms, nothing to win"]
  D -->|no| F["work-bound: open it, fix with a block path"]
  F --> G["cmp 17.7x, base64 -d 15x, wc -w 4.55x, sed one line 4.25x"]
```
