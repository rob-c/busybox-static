---
title: "What LLMs actually run: 65% of commands are busybox today, and 90% is not an applet problem"
kind: "discovery"
summary: "14-day census of real LLM shell calls: busybox serves 65% of invocations and 57% of calls; 90% is unreachable by applets since 28% of calls are python/node, so steer those to bb applets instead of writing C."
tags: [census, coverage, applets, usage, python, gh, curl]
created: "2026-12-09T12:15:24.985Z"
updated: "2026-12-09T12:15:24.985Z"
---
`scripts/applet-census.py` answers "what should busybox add next" with counts instead of guesses. Over 14 days (50 sessions, 56,362 bash tool calls, 255,433 simple commands) the current 326-applet build serves **65.1% of command invocations** and **57.4% of tool calls** outright. The rest is not a set of missing utilities — it is interpreters and a very long tail.

```text
255,433 command invocations (56,362 bash tool calls, 14 days, 50 sessions)
├── 166,278 (65.1%)  served by busybox today            -> 32,323 calls (57.3%) need nothing else
└──  89,155 (34.9%)  not served
    ├── 21,734 (8.5%)  interpreters: python, python3, node, ROOT    no applet replaces these
    ├──  4,791 (1.9%)  one-off tools: 4,832 distinct heads, 2.7 uses each
    ├──  2,692 (1.1%)  tooling: ruff, mypy, pytest, mkdocs
    ├──  2,186 (0.9%)  local scripts: *.py, *.sh, *.mjs
    ├──    970 (0.4%)  docker (ps/logs/exec subset is applet-shaped)
    ├──    844 (0.3%)  npm, npx, mvn
    ├──    657 (0.3%)  gh          <- biggest remaining applet-shaped gap
    ├──    370 (0.1%)  curl, ssh, scp
    ├──    283 (0.1%)  make, cmake, objdump, nm, otool
    └──   rest         one-offs far below 0.1%
```

## What this means for the target

Of the 71.5% of calls that contain no interpreter at all, **80.3% already run on busybox alone**. 90% of *calls* is not reachable by adding applets: 14,831 calls (26%) run python, 2,849 run node, and the non-interpreter gap is 13,156 invocations spread over 4,832 distinct tools. Implementing every one of those would be 94.8% of invocations and is not a plan. The plausible applet-shaped remainder — gh, curl, make, ssh/scp, binutils, a docker subset — is worth about +1,700 calls, landing near 60–62% of all calls.

The lever that actually moves the number is the interpreter bucket, and it is not C. Python calls are 51% file writes, 34% glob/walk, 37% asserts, 13% JSON: `bb.code`/`sd`/`jq`/`sqlite`/`rg`/`writefile` already do those.

## How to re-measure

```sh
./scripts/applet-census.py            # 14 days, target 0.90
./scripts/applet-census.py 30 0.95
```

It reads the real session JSONL, so it reflects what models type, not what a fixture guesses.

## How GAP-CLOSURE-PLAN.md scores against this measurement

`GAP-CLOSURE-PLAN.md` (227 lines) ranks its work by "highest-impact" without a usage number. Measured against 14 days of real calls, its waves are in the wrong order and one item is missing entirely:

| plan item | line | measured weight | verdict |
|---|---|---:|---|
| Wave 3 `git` (GIT-APPLET-PLAN.md) | 17 | **17,188 invocations, 6.7% of everything, 6,195 calls** | the whole game; already landed in the tree |
| Wave 2 B1 `curl` applet ("covers ~95% of LLM & CI curl invocations", line 92) | 89-99 | 233 invocations, **0.09%**, 130 calls | correct shape, trivial weight — do it for CI parity, not for coverage |
| Wave 2 B2 `duckdb` SQL-over-files | 101-125 | ~100 invocations (csv 1%, sqlite 0.03% of python calls) | lowest measured return of any wave |
| Wave 2 `ash` bashisms (`=~`, `BASH_REMATCH`, `mapfile`) | 16 | 0 direct invocations; the shell features that matter are already there (`. file` works in ash) | not a coverage item |
| — | — | **`gh` 657 invocations / 471 calls — absent from the plan** | the largest remaining applet-shaped gap |
| — | — | **`make` 123, `docker` subset 970, `ssh`/`scp` 122, binutils 116** | also absent |

The plan's invariant of "100% LLVM line coverage on all new C code" (line 225) measures the C, not the product. The census is the missing half: it says whether the C will ever run.
