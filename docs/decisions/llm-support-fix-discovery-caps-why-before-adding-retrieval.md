---
title: "LLM support: discovery, retrieval, recovery and verification are implemented"
kind: "decision"
summary: "Implemented: --caps --tools plus a truthful why, seven new applets (files, checkpoint, plan, search, csv, file, diffstat), replace edit verbs and check --list/--only; 79 checks in tests/llm-support.sh."
tags: [llm, agents, caps, why, files, checkpoint, plan, search]
created: "2026-11-28T20:28:52.356Z"
updated: "2026-11-28T22:59:30.406Z"
---
This decision is now implemented: the discovery commands tell the truth, seven new applets cover inventory, recovery, state, search, CSV, file type and diff review, and the existing edit/verify tools gained the verbs a model reaches for. `tests/llm-support.sh` (79 checks) runs on every target; the binary grew from `__text` 718,348 to 737,320 (+18,972 bytes of text) and from 940,128 to 973,472 bytes on darwin-arm64 — 3.6 % of the 940 KB baseline, inside the 5 % budget.

## What shipped

- `0032-llm-support-applets.patch`: `files` (sorted inventory, mode/size/mtime, optional sha256 and EOL, `--glob/--exclude/--type/--max-depth/--changed-since`, byte budget with `--after` continuation), `checkpoint` (content-addressed save/list/restore/diff under `.busybox-agent/objects`, atomic restore, symlink refusal), `plan` (task state: add/next/done/list/status, atomic under `flock`), `search` (bounded literal/ERE, `-l/-c/-C`, `--glob`, `--max-matches/--max-bytes`, NDJSON, binary skip, exit 0 match / 1 none), `csv` (RFC 4180, quoted newlines, `-H`, `--columns` by index or name, NDJSON or TSV), `file` (magic-byte type and MIME) and `diffstat` (per-file +/− from a unified diff).
- `0033-llm-discovery-and-verbs.patch`: `--caps --tools` NDJSON (name, usage, exit codes, budget) and features derived from `ENABLE_*` plus the six missing applets; `why` consults the applet table first and reports `absent` with a config hint; `peek --eol`; `replace --lines/--with/--with-file/--delete-lines/--insert-before/--insert-after/--text`; `check --list/--only` and per-case JSON `status`/`duration_ms`.

## Deviations from the original plan, and why

- `diff --stat --json` is a separate `diffstat` applet that reads a unified diff, instead of a mode inside `diff`. The diff engine streams hunks and adding counters there risked a core applet for a feature `diff -u | diffstat` already gives; the applet is portable and composable.
- `peek` already had multi-range `-l 5:9,40:60` and `--diff HASH` (the earlier plan said they were missing); only `--eol` was added.
- `search` and `csv` are compiled in every target at their measured size rather than left behind a CONFIG gate; if a target ever exceeds the 5 % budget they are the first candidates to gate.
- `plan` stores a tab-separated file with escaped fields, not JSON lines; the applet reads and writes it atomically and emits JSON on request, which is the contract that matters.

## Keep out of the binary

Unchanged: no MCP server or tool-call protocol, no daemons/job queues, no token counting, no embeddings or AST index, no file watchers, no JSON Schema, no YAML/TOML subset parsers, no `jq` clone, no `git`/`make`, no cgroups/namespaces. A skill/plugin layer wraps this substrate.

```mermaid
flowchart LR
  D["discover: --caps --tools, why"] --> R["retrieve: peek --eol, files, search, file"]
  R --> E["edit: replace verbs, patchapply"]
  E --> X["run: run, log, waitfor"]
  X --> V["verify: check --only, bench, diffstat"]
  V --> C["recover: checkpoint, plan"]
  C --> D
```
