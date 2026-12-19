---
title: "sed is at parity with native, so its literal fast path was reverted"
kind: "discovery"
summary: "sed is already 7% faster than BSD sed on 2.5M lines; a verified pure-literal s/// fast path moved nothing and was reverted, leaving the single-huge-line pathology as the next target."
tags: [sed, latency, negative-result, darwin, musl]
created: "2026-12-09T19:02:20.763Z"
updated: "2026-12-09T19:02:20.763Z"
---
`sed` in this tree is **not** matcher-bound and needs no optimisation: on 2.5M lines (15 MB) `sed s/zzz/y/g` costs 9.13 s against BSD `sed`'s 9.80 s, i.e. we are already 7% ahead, and 100k lines costs ~3.4 µs per line for both. A pure-literal `s///` fast path (grep's promotion, via `bb_lit_extract` + `bb_memmem_simd`) was written, verified byte-identical to native across literal/global/Nth/`&`/backreferences/classes/anchors/`-E`/`-i`/15 MB, and then **reverted**: it moved nothing on normal input (340 → 343 ms per 589 KB) because the per-line loop dominates, and it only cut the pathological single-15 MB-line case 3166 → 2353 ms. Reverting beat carrying a second matching path in a core applet for a 26% win on a shape nobody hits.

## What the numbers actually say

| workload | native | busybox |
| --- | ---: | ---: |
| `s/zzz/y/g`, 2.5M lines / 15 MB | 9.80 s | **9.13 s** |
| `s/number/N/g`, 100k lines | 329 ms | 333 ms |
| `s/[0-9]/#/g`, 100k lines | 367 ms | 465 ms |
| `s/zzz/y/g`, one 15 MB line | 64 ms | 2.35 s (2.50 s with NULs) |

The last row is a real pathology, and it is *not* the regex engine: reading that line costs 5.5 ms (`sed -n 1p`) and a SIMD scan for the literal is ~1 ms, so the 2.3 s sits in sed's line/output path for a single enormous line — unexplained, and the next thing to profile with `dtrace` (root) or a marker build.

## The honest trade

A change that is correct but immeasurable is churn. The test that decided it: `s///` on realistic input, before and after, with the literal path *proven* engaged (`SED_LIT` diagnostic printing `lit=alpha len=5`) — 343.07 ms vs 340.66 ms. That is the whole story, and it is why the patch was dropped rather than shipped under a claim it does not earn.

```mermaid
flowchart TB
  A["sed 100k lines: 3.4 us/line, ours"] --> B["native: 3.9 us/line"]
  A --> C["literal fast path: 0.3 us/line saved"]
  C --> D["invisible: line loop dominates"]
  D --> E["revert, keep the measurement"]
  F["one 15 MB line: 2.35 s vs 64 ms"] --> G["line/output path, not the matcher"]
```
