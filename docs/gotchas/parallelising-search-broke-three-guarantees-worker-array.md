---
title: "Parallelising search broke three guarantees: the worker array, --exclude, and the -B budget"
kind: "gotcha"
summary: "Parallel search crashed on a single-file argument and silently dropped --exclude and the global -B budget; all three now have cases in tests/search-parallel.sh."
tags: [search, parallel, grep, regression, tests]
created: "2026-12-09T10:18:17.115Z"
updated: "2026-12-09T10:18:17.115Z"
---
Parallelising `search` silently changed three of its guarantees, and each one was found by a suite rather than by reading the code: a single-file argument crashed because the worker array only existed after a directory walk, `-X/--exclude` was not applied to files in the parallel path, and `-B` became a per-worker budget so a tree emitted one budget per thread. All three now have cases in `tests/search-parallel.sh`.

## The three failures and their fixes

- **Single file dereferenced `g_sw[0]` with `g_sw == NULL`.** The worker array was allocated inside `search_parallel()`, but a plain file argument goes through `search_path()` → `search_buf(stdout, &g_sw[0], ...)`. SIGSEGV at the first `search -P` of a file. Allocate `g_sw` once in `search_main`, before the argument loop, and free it after.
- **`--exclude` only pruned directories.** The sequential walker tests the glob against every child; `par_file_hit()` tested only `--glob`. `search alpha -X '*.c' src` went from exit 1 to exit 0. Apply `opt_excl` in the file callback too.
- **`-B N` was enforced per worker.** Each worker truncated its own output at `max_bytes`, so k workers could emit k budgets. The global cap has to be applied when the collected records are written (sorted), and the first record must always go out — otherwise a 20-byte budget emits nothing at all, where the line-by-line walker emits one line and then stops.

## Why the test missed the first one

`tests/search-parallel.sh` only ever passed a *directory*, so the file-argument path was never exercised. The suite now covers `search PATTERN FILE`, `-P` on a file, `-c` on a file, and `-P` over a tree; `cov-code-ast-index.sh` covered the other two from the start (`search --exclude`, `search -B budget`), which is why they surfaced immediately after the crash was fixed.

```mermaid
flowchart LR
  A["parallel search"] --> B["worker array owned by main"]
  A --> C["--exclude in the file callback"]
  A --> D["-B applied at merge time"]
  B --> E["tests/search-parallel: single file"]
  C --> F["tests/cov-code-ast-index: --exclude"]
  D --> F
```
