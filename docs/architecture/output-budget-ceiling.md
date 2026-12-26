---
title: "The output-budget ceiling: BUSYBOX_MAX_OUTPUT_BYTES, budget objects, truthful --tools"
kind: "architecture"
summary: "Patch 0220 gives every budgeted applet one shared env ceiling and a \"budget\" JSON object, fixes --caps --tools to tell the truth about budgets and cursors, and rebuilds check with preflight validation, a report budget and an --after resume cursor."
tags: [output-budget, ceiling, budget-object, tools, check, cursor, agents]
created: "2026-12-26T05:00:00.000Z"
updated: "2026-12-26T05:00:00.000Z"
---
Patch 0220 closes the biggest gap the agent-first audit found in the binary's own contract: limits that existed but were not discoverable, a tools table that claimed budgets and cursors that did not exist, and a case-table runner that silently skipped malformed input. One header (`src/include/output_budget.h`) now defines the semantics, and every budgeted applet reports the exact ceiling that bounded its output.

## The ceiling

`BUSYBOX_MAX_OUTPUT_BYTES` in the environment caps the *effective* output budget of every budgeted applet in the process, after each applet parses its own `-B`-style flag. The semantics, all implemented in `bb_obudget_apply(has_flag, flag_val, dflt, &src)`:

- result = `min(flag_or_default, env)` — the env can lower any budget, never raise one;
- an env of `0` or unparseable junk is ignored (a typo must not zero out an agent's reads);
- `has_flag=0` uses the applet default, and `src` reports which side won: `"env"`, `"flag"` or `"default"`;
- a flag of `0` means "no limit" for applets where that is meaningful (`sqlite`), and the env still caps it.

## The budget object

Every applet with a real `-B` mechanism now emits `,"budget":{"bytes":N,"source":"..."}` in its `--format json` envelope (peek per file, search, files, brief, http, sqlite, ast, job status, run, log views, replace, check), and text footers gained `budget=N`. The canonical cursor shapes are unchanged: peek `"shown_bytes":N,"truncated":bool,"next":{"from_byte":M}`, and now check `"truncated":bool,"shown":N,"next":{"after":"name"}`.

## search, resumed to the contract

`search` gained the same resume discipline: when the budget or `--max-matches` stops it, the JSON summary carries `"next":{"path":...,"line":N}` (text: `next=--after PATH:LINE` on stdout, no longer a bare stderr note), and `--after PATH:LINE` resumes: every file before the cursor is skipped without even being read, the cursor file resumes above the cursor line, and a cursor naming a file that no longer exists is `STALE_INPUT`, exit 1. In `-l`/`-c` modes the record is the file, so the cursor line is 0 and `--after PATH:0` skips the whole file.

## check, rebuilt to the contract

- **Preflight**: the whole table is validated before anything runs. A line with no `|` (no command column) is `INVALID_ARGUMENT` with the 1-based `line` number in JSON, `check: line N: ...` on stderr in text — instead of the old behaviour where garbage read as `status:ok,total:0`.
- **Report budget**: `--max-output-bytes N` (default 65536) bounds the case report with an upper-bound precheck per case (JSON is estimated at `160 + 6*len(name) + 6*len(why)`, text at `48 + len(name) + len(why)`), so output never exceeds the budget. At least one case is always emitted. Truncation is data, not an error: the summary reports run-wide `total/passed/failed` (the exit code still reflects every case that ran) plus view-local `shown/truncated/next`.
- **Resume**: `--after NAME` skips cases without running them until it has passed NAME, then reports from the next one. A cursor that no longer exists is `STALE_INPUT`, exit 1.

## --tools tells the truth

The `--caps --tools` discovery table gained a `next` field declaring each tool's cursor kind (`from_byte`, `after`, `run_id`, `none`) and stopped claiming budgets that do not exist: `outline`, `patchapply`, `bench`, `csv`, `index`, `box`, `rg`, `fd` are now `"budget":false`. The rows with real mechanisms (`peek`, `replace`, `run`, `log`, `job`, `search`, `files`, `brief`, `http`, `sqlite`, `ast`, `check`) say `"budget":true` and mean it.

## Tests

`tests/agent-ops.sh` section P (37 checks) and 29 checks in `test.sh` cover the ceiling semantics (caps, never raises, alone applies, junk ignored, still caps a zero), the budget objects with all three sources, the tools truth rows, check's preflight/truncate/resume/stale paths, and search's cursor truncate/resume/stale paths — 1336 passed / 0 failed on darwin-arm64 (was 1299; test.sh 231, was 202). Size: 8,723,904 bytes vs 8,707,376 pre-patch (+16.5 KB, +0.19%, inside the 5% budget).
