---
title: "gunzip costs 3.4x native in CPU, and the refill, copy and inlining are not it"
kind: "decision"
summary: "Measured: gunzip burns 0.44 s user vs native's 0.13 on 200 MB; the bit refill, inlining and the overlap copy each change nothing, the mix is 16.6M matches with no long codes, and hoisting the state fields breaks the resume path."
tags: [gunzip, inflate, profiling, ablation, negative-result, darwin]
created: "2026-12-12T19:40:41.662Z"
updated: "2026-12-12T19:40:41.662Z"
---
`gunzip` uses 3.4× the system tool's CPU on text — 0.44 s versus 0.13 s user for 200 MB — and this round established what it is *not*, with three ablations and a rewrite attempt, before reverting. The decode mix is **16.6 M matches + 0.87 M literals** (mean match 12.6 bytes) with **zero two-level table walks**, so the flat cost is per match symbol plus its copy.

## What was measured and ruled out

| experiment | result |
| --- | ---: |
| reference: `/usr/bin/gzip -d -c`, 200 MB text | 0.13 s user |
| ours | 0.44 s user |
| bit refill disabled entirely (`BB_NOFILL=1`, 15 MB) | 15.496 ms vs 15.459 — **no change** |
| `fill_bitbuffer` marked `ALWAYS_INLINE` | 0.51 vs 0.50 s — **no change** |
| overlapping copy: doubling `memcpy` (buggy: overlapping source is UB) | no change, and wrong output |
| hoisting the nine hot state fields into locals (correct: 21/21 decodes byte-identical) | 0.41 s vs 0.41 — **no change**; clang already kept them in registers |
| `GUNZIP_WSIZE` 32 K → 64 K (half the flushes, twice the copy room) | 0.34 vs 0.32 — no change, inside the noise; per-decode memory doubled for nothing |
| `getenv()` probe inside the copy loop | dominates the measurement (16.6 M calls) and can hang the loop — a probe's own cost must be hoisted out |

Phase split over 200 MB: decode ≈ 1.9 s wall, crc 40–94 ms, write 59–269 ms (6401 windows); the wall time exceeds CPU because the machine is loaded, so **user CPU is the only trustworthy metric here**.

## Measurement limits on this machine

User CPU for the same 200 MB decode swings between **0.32 s and 0.44 s with machine load** (other sessions), so a 10–20% change is not detectable here; only a change that removes whole work can be judged. The refill ablation qualifies (it removes all of that work and moved nothing). The window-size and hoisting results are within that noise and are reported as such.

## Why the obvious rewrite fights back

The nine hot values (`bb`, `k`, `w`, `tl`, `td`, `ml`, `md`, `bl`, `bd`) are **macros over state-struct fields**, and the state is behind a pointer, so a store through `gunzip_window` may alias them: the compiler reloads all of them after every literal. Hoisting them into locals is the right fix but the file fights it — the field names are themselves macros (`inflate_codes_ml` → `(S()inflate_codes_ml)`), the short names must be `#undef`ed before a later function declares its own `w`, and the `resume_copy` path re-enters the function expecting the state to hold everything. Copying `l*`-named locals and storing back at the two `return 1` points compiles but breaks resume; the next attempt should start from that exact failure, not from scratch.

```mermaid
flowchart TD
  A["gunzip text: 0.44 s user vs native 0.13"] --> B["ablate refill"]
  B --> C["no change: refill is free"]
  A --> D["inline fill_bitbuffer"]
  D --> E["no change: already inlined"]
  A --> F["16.6M matches, 12.6 B mean, no long codes"]
  F --> G["cost is per-symbol table walk + copy"]
  G --> H["hoist state fields to locals: aliasing fix, but resume path broke"]
```
