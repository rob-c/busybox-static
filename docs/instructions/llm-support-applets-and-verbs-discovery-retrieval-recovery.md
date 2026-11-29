---
title: "LLM-support applets and verbs: discovery, retrieval, recovery, verification"
kind: "instruction"
summary: "--caps --tools and a truthful why; files, checkpoint, plan, search, csv, file, diffstat; replace edit verbs and check --list/--only; peek --eol; 79 checks in tests/llm-support.sh, patches 0032-0033."
tags: [llm, agents, caps, why, files, checkpoint, plan, search]
created: "2026-11-28T23:01:40.301Z"
updated: "2026-11-28T23:01:40.301Z"
---
The binary now answers "what can I do?" honestly and ships the pieces a model needs for long tool-driven work: `--caps --tools` describes every agent applet in one call, `why` no longer lies, and `files`, `checkpoint`, `plan`, `search`, `csv`, `file` and `diffstat` cover inventory, recovery, state, search, tabular data, type detection and diff review. `tests/llm-support.sh` has 79 checks and runs on all seven targets.

## Discovery

- `busybox --caps --tools` prints one NDJSON record per agent applet: `{"schema":1,"name","usage","exit_codes","budget"}`. `budget` says whether the applet honours a byte/record budget. Rows are compiled in, so a disabled applet is never advertised.
- `busybox --caps --format json` lists `features` derived from `ENABLE_*`, including why/check/snapshot/patchcheck/bench/column and the new applets.
- `busybox why APPLET` checks the applet table first: `enabled` means it is in `--list`. For an absent applet it reports `absent`, the `CONFIG_*` symbol, and either the `.config` line (pass `-C build/<target>/.config`) or a hint that the default `.config` is missing from the current directory. Exit 0 only when enabled.

## Applets

- `files [--glob PAT] [--exclude PAT] [--type f|d|l] [--max-depth N] [--changed-since T] [--sha256] [--eol] [-L] [-v] [-B N] [--after PATH] [--format json] [DIR...]` — sorted inventory, one path per line, or `{"schema":1,"records":[{path,type,size,mode,mtime,sha256?,eol?,final_newline?}],"count","truncated","next":{"after"},"errors"}`. `.git`/`.hg`/`.svn` are skipped unless `-v`. `--changed-since` takes epoch, `@epoch` or `YYYY-MM-DD`. The first record is always emitted so `--after` always has a cursor; text mode reports truncation on stderr.
- `checkpoint [-d DIR] save PATH... | list | restore PATH [--version H|--tag T] [--dry-run] | diff PATH` — blobs at `<dir>/objects/<sha256>`, refs in `<dir>/refs` (tab-separated, escaped). `restore` refuses a path that is now a symlink and keeps the current mode; `diff` exits 0 unchanged, 1 changed/missing. Only regular files are saved.
- `plan [-p FILE] add TEXT... | next | done ID[,ID] | list [--status S] | status` — tab-separated state under `<FILE>.lock`, atomic rewrite via temp+rename. `next` marks the first todo as doing and prints it; an empty plan exits 1 with `EMPTY` in JSON.
- `search [-F] [-i] [-l] [-c] [-C N] [--glob PAT] [--exclude PAT] [--max-matches N] [--max-bytes N] [--format json] PATTERN [PATH...]` — literal or POSIX ERE, deterministic sorted walk, binary files skipped, `.git` skipped, exit 0 on match and 1 on none (grep semantics). JSON is NDJSON records plus a final summary line.
- `csv [-d CHAR] [-H] [--columns LIST] [--format json] [FILE]` — RFC 4180 (quoted commas and embedded newlines). JSON is NDJSON: with `-H` objects keyed by header, without it `{"row":N,"fields":[...]}`. `--columns` takes 1-based indices or header names. Text mode is TSV and does not escape embedded newlines — use JSON for those.
- `file [-b] [--mime] [--format json] FILE...` — ELF, Mach-O, ar, zip, gzip, xz, zstd, bzip2, PNG/JPEG/GIF, PDF, SQLite, UTF-16, ASCII text with CRLF/mixed detection, or binary. `--mime` maps to application/* and text/*.
- `diffstat [-f FMT] [FILE]` — reads a unified diff (`diff -u a b | busybox diffstat`) and prints `path +A -R` plus `total +A -R files=N`, or `{"schema":1,"files":[{path,added,removed,binary}],"added","removed","count"}`.

## Editing and verification verbs

- `replace` gained `--lines A:B --with STR|--with-file FILE`, `--delete-lines A:B`, `--insert-before STR --text STR` and `--insert-after STR --text STR`, on top of `--old/--new`, `--expect`, `--sha256`, `--dry-run`, `--backup` and `--request`. Insertions replace the first literal occurrence (an ambiguous pattern refuses with candidate lines).
- `check` gained `--list`, `--only NAME`, and per-case JSON `status` and `duration_ms` beside name/exit/want_exit/why.
- `peek --eol` adds `eol=lf|crlf|mixed|none|binary final_newline=true|false` to the header and `eol`/`final_newline` to JSON; `-l 5:9,40:60` and `--diff HASH` were already there.

## Verify

- `./tests/llm-support.sh dist/<target>/bin/busybox` — 79 checks, no GNU tools needed; runs on the five Darwin binaries and in the Linux containers.
- Patches `0032` (the seven applets) and `0033` (discovery, peek --eol, replace verbs, check flags); `patchcheck -d patches` → `checked=33 bad=0`; `tests/patch-reconstruct.sh` → 0 files differing.

```mermaid
flowchart LR
  D["discover: --caps --tools, why"] --> R["retrieve: peek --eol, files, search, file"]
  R --> E["edit: replace verbs, patchapply"]
  E --> X["run: run, log, waitfor"]
  X --> V["verify: check --only, bench, diffstat"]
  V --> C["recover: checkpoint, plan"]
  C --> D
```
