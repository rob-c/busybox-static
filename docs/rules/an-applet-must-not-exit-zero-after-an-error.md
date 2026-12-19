---
title: "An applet must not exit 0 after an error or after doing nothing"
kind: "rule"
summary: "fd/scc/codestat printed \"No such file or directory\" and exited 0, and `duckdb :memory: \"<SQL>\"` exited 0 while creating a file named after the SQL; make failure visible in the exit status."
tags: [exit-status, fd, scc, codestat, duckdb, agent]
created: "2026-12-17T17:29:56.015Z"
updated: "2026-12-17T17:29:56.015Z"
---
For an applet meant to be driven by a model or a script, an exit status that says "0" after printing an error is a detection hole: the caller's `||`, `set -e`, or the model's own reading of `rc` cannot tell "no matches" from "never searched". Three applets shipped this way and one had the mirror-image bug — exit 0 after doing nothing at all.

## The cases

- `fd pattern /typo` printed `[fd error]: Search path "..." is not a directory.` and exited 0. The walk helper `bb_fw_walk()` already returns 2 for a root it cannot stat; the call sites dropped it. `scc` and `codestat` were worse: they printed `No such file or directory` and exited 0, i.e. "counted everything, found nothing".
- `duckdb :memory: "<SQL>"` executed nothing, printed nothing and exited 0 **while creating a file named after the SQL text** in the cwd (`select 1 as x;`, or `selec 1;` for a syntax error). The positional-DB test was `strcmp(db_path, ":memory:")`, so the SQL overwrote the DB path. A flag now tracks the positional DB, and a name containing SQL punctuation is refused rather than created.

## The rule

- Propagate the walk/read status: `if (bb_fw_walk(...) != 0) status = 1;`, and exit non-zero if any named path failed.
- Never print an error and return 0. Never return 0 after doing no work.
- A tool that accepts a positional query must not be able to turn that query into a filename; keep "has the positional argument been seen" as a flag, not as a comparison against a default string.

```mermaid
flowchart LR
  A["fd /typo"] --> B["bb_fw_walk returns 2"]
  B --> C["call site ignored it (old: exit 0)"]
  B --> D["call site sets status (new: exit 1)"]
  E["duckdb :memory: 'SQL'"] --> F["db_path compared to ':memory:'"]
  F --> G["SQL became the DB path -> file 'select 1 as x;' created, exit 0"]
  H["flag db_seen"] --> I["SQL runs; SQL-looking names refused"]
```

Section 13 and 14 of `tests/security-adversarial.sh` cover both: `duckdb.positional_sql_runs`, `duckdb.no_sql_named_file`, `fd.missing_path_is_error`, `scc.missing_path_is_error`, `codestat.missing_path_is_error`.
