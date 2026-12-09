---
title: "Working on rg/fd means running the differential suite, not eyeballing output"
kind: "instruction"
summary: "After touching rg/fd run build.sh, then tests/rg-fd-parity.sh (230 differential cases vs upstream, VERBOSE=1/KEEP=1 to reproduce one), then scripts/bench-rg-fd.sh; ordering and volatile JSON fields are normalised on purpose."
tags: [rg, fd, parity, tests, bench, workflow]
created: "2026-12-09T11:23:59.078Z"
updated: "2026-12-09T11:23:59.078Z"
---
`rg` and `fd` are the only applets in this tree whose whole point is to match another program's output byte for byte. Upstream `rg` and `fd` are on PATH in the dev environment, so the check is a differential run, not an eyeball test.

## Change then re-run, in this order

```sh
./build.sh darwin-arm64                                   # 25 s incremental
BB=build/darwin-arm64/busybox ./tests/rg-fd-parity.sh     # 230 cases, 6 s
RUNS=7 ./scripts/bench-rg-fd.sh                           # p50 vs upstream
```

The parity script prints only a pass count unless `VERBOSE=1` (per-case diff) or `DEBUG=1` (resolved command lines and exit codes). `KEEP=1` leaves the fixture tree in place and prints its path, which is how one failing case gets reproduced by hand.

```mermaid
flowchart LR
  F["fixture: git repo + nested repo<br/>.ignore, node_modules, symlinks,<br/>binary, Latin-1, no-EOL, hidden"]
  A["same argv through<br/>upstream rg/fd and busybox"]
  N["normalise: elapsed, bytes_*,<br/>summary event, order"]
  C{"equal stdout,<br/>stderr, exit code?"}
  F --> A --> N --> C
  C -->|yes| P["pass++"]
  C -->|no| X["fail: print both diffs"]
```

## What the fixture is built to catch

A git repo with a `.gitignore`, a nested repo made by `git init` with its own `.gitignore`, a `.ignore` file, `node_modules/` and `build/`, a symlink to a file and one to a directory, a binary file with NUL bytes around the match, a Latin-1 file, a file with no trailing newline, an empty file, and hidden files. Each is a place where a hand-rolled walker or matcher diverges.

## Normalisation is deliberate

Volatile fields (`elapsed`, `elapsed_total`, `bytes_searched`, `bytes_printed`, the trailing JSON `summary` event) and out-of-order lines are normalised away: upstream's own order is thread dependent, so `rg` cases compare as *sets*, while `--sort`/`--sortr` and single-file cases compare byte for byte so ordering bugs still fail. `fd -l` metadata columns come from the host `ls` upstream, so only the paths are compared.

## Adding a case

One `run_case` (exact or set) or `run_case_count` line. Keep exact comparisons for single-file and `--sort` cases. A new case that fails is usually a real divergence — check the diff before normalising anything.
