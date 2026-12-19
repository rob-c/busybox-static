---
title: "Three optimisations that were verified identical, measured, and reverted"
kind: "decision"
summary: "gzip's 8-byte longest_match, tr's plain-translate path and chained fixups were all written, proven byte-identical, measured as no gain (one regression), and reverted — record nulls only when output was proven equal."
tags: [latency, negative-result, gzip, tr, launch, bench]
created: "2026-12-11T10:57:12.812Z"
updated: "2026-12-11T10:57:12.812Z"
---
Three optimisations were written, verified correct, measured, and **thrown away** this round: an 8-byte-compare `longest_match` in gzip, a plain-translate fast path in `tr`, and a chained-fixups launch experiment. None of them made the toolkit faster, and each was reverted rather than left in a core applet as a second code path. The compressed streams and translated bytes were byte-identical in every case, which is exactly what makes a null result trustworthy.

## What each attempt showed

- **gzip `longest_match`, 8 bytes per compare** (`memcpy` two words, `__builtin_ctzll` of the xor for the first differing byte): output byte-identical for `-1/-4/-6/-9` over random, zeros, mixed and text. Speed: text **97.4 → 106.2 ms** (worse), random 516.8 → 502.6, mixed unchanged. The `match[best_len] != scan_end` prechecks already reject nearly every candidate, so the inner loop only runs on near-matches, and 8-byte loads plus a `ctz` cost more than 3-6 predicted branches.
- **`tr` plain translate** (one table load and one store per byte, no per-byte `-d`/`-s` tests): identical output on 55 shapes (5 inputs × 11 specs including `-d`, `-s`, `-ds`, `-c`, `-C`, `-cd`). Speed 12.8 → 13.6 ms on 589 KB, inside the noise. The per-byte option tests are perfectly predicted branches; they were never the cost.
- **Chained fixups**: the shipped binary carries `LC_DYLD_INFO_ONLY` because `minos 11.0` predates the format; ld64 selects `LC_DYLD_CHAINED_FIXUPS` automatically at `minos 13.0` and needs no extra flag. Whether it is worth raising the deployment target could not be measured: at load average 40 the *native* `/usr/bin/true` floor moves from 1.8 to 5.0 ms, which is larger than the effect being looked for.

```mermaid
flowchart LR
  A["candidate optimisation"] --> B["verify byte-identical output"]
  B -->|differs| C["bug: stop"]
  B -->|identical| D["measure p50 vs previous binary, same run"]
  D -->|"within noise or worse"| E["revert: no second code path"]
  D -->|clear win| F["keep, patch, changelog"]
  E --> G["record the negative result: gzip ctz, tr translate, fixups"]
```

## The rule

A null result is only worth recording if the output was proven identical — otherwise you cannot tell "no gain" from "did something else faster". And check the floor row before believing a 10%: `build/bench-driver 40 10 /usr/bin/true` says whether the machine is in a state to answer the question.
