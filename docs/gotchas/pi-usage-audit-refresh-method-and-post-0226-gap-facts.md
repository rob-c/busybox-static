---
title: "Rebuilding the pi usage corpus and the post-0226 busybox gap facts"
kind: "gotcha"
summary: "Rebuild the pi usage corpus with a 32-day mtime filter (not 8), reuse prep2's family()/leading() verbatim, and know that busybox sysctl vm.loadavg is broken on Darwin and the in-tree build needs BB_GRAMMARS."
tags: [usage-audit, corpus, waitfor, syntax, sysctl, grammar-sidecar]
created: "2026-12-27T18:11:15.472Z"
updated: "2026-12-27T18:11:15.472Z"
---
Rebuilding the pi usage corpus with a 31-day window ending 2026-12-27T17:59Z gives 91,173 commands / 815,614 s (vs 87,518 / 826,306 the day before); the gap-check on the post-0226 binary found one prior gap fixed (bb.applet('basename') segfault) and two new ones: busybox `sysctl -n vm.loadavg` prints garbage on Darwin, and the in-tree build cannot find libbb_grammars.dylib.

```mermaid
flowchart LR
  S["~/.pi/agent/sessions/** + ~/.pi/workflows/projects/**"] -->|scan_sessions2.py| C["/tmp/pi_corpus2.jsonl<br/>91,173 rows {ts,proj,tool,cmd,durMs,isError}"]
  C -->|prep2.family()/leading()| F["22 families + leading-token split"]
  C -->|busybox jq -s| T["totals in 0.42 s (byte-identical to python)"]
```

## How to rebuild the corpus

- `python3 /tmp/scan_sessions2.py` walks every `*.jsonl` with mtime within 32 days of now, reads `assistant` messages for `toolCall` items named `bash`/`busybox_job`/`busybox_run`, and pairs `toolResult` rows by `toolCallId` to attach `durMs`/`isError`; it keeps timestamps >= the cut and writes `/tmp/pi_corpus2.jsonl`.
- Filter the file's mtime with **32 days**, not 8: sessions from the window can have last mtime older than a week (8 days gave 43,231 rows; 32 days gave 91,173).
- Recompute totals with `busybox jq -s '[.[].durMs // 0] | add / 1000'` — 0.42 s, digit-identical to the ~8 s python loop.
- Reuse `/tmp/pi-usage/prep2.py`'s `family()`/`leading()` verbatim so families stay comparable with the previous window (the 22-family table and the leading-token split).
- The refreshed window: 91,173 calls, 815,614 s, p50 257 ms, p90 10,382 ms, 4,102 errors, 2,617 null durMs; 4,560 calls ≥30 s hold 79.98% of seconds; hard floor pytest+build+node+docker+ruff = 382,190 s (46.9%); leading token: busybox binary 5.2%, managed symlink drop-ins 19.9%, applet-named system binaries (sed 12,827, grep 4,848, cat 4,178) 35.2%, other 39.7%.
- Reachable-by-busybox total restated from ~5,000 to ~3,830 s/mo: apply ONE uniform half-interval overshoot model (`sum(min(interval/2, durMs))`) — the earlier 1,523 s/mo blind-sleep claim implied full-interval overshoot and does not reproduce (655 s/mo).

## Gap-check facts on build/darwin-arm64/busybox (after patch 0226)

- `bb.applet('basename', …)` loop is fixed: 5,000 iterations rc=0 (0.617 s); dirname/realpath/echo/true/printf loops of 200 all rc=0.
- `syntax` accepts only `-l bash|python|lua` even though `vendor/libbb_grammars.dylib` exports `_tree_sitter_javascript/_typescript/_tsx` — a wiring gap, not missing code.
- `waitfor --help` lists 7 condition kinds, none load-related (no `--load-below`); `busybox sysctl -n vm.loadavg` prints 2 garbage bytes on Darwin (real sysctl prints `{ 16.36 … }`); `busybox uptime` is the only working in-binary load source.
- The in-tree `build/darwin-arm64/busybox` cannot find `libbb_grammars.dylib` (it is in `vendor/`, not beside the binary or `../lib/`): `ast`, `sg`, `shellcheck` need `BB_GRAMMARS`; the `dist/darwin-arm64/{bin,lib}` layout resolves it.
- `gh` applet has no `run watch`; `gh run list --help` actually fires an HTTP request and exits 1. `peek` has no raw/no-numbers flag, `peek -` fails rc=1, numeric-only ranges, `-a` not repeatable. `bb.search`/`bb.grep_file` are literal-only with no context option. `http` has no `--unix-socket`.
- `waitfor -f FILE PATTERN` now ignores the pattern (existence-only) and `-t N` now means `--tcp` — the corpus's old forms (17 + 21 commands) silently weaken or error.
