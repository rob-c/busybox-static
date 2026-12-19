---
title: "`tests/` is untracked (a new file replaces an old suite), and `prof_sym.h` is the 0% file"
kind: "gotcha"
summary: "`tests/` is untracked, so writing a test file silently replaces an existing suite — list `tests/` first. The gate's only 0% file is `include/prof_sym.h`, not `tree_scan.c`."
tags: [tests, coverage, git, tree, prof]
created: "2026-12-19T15:47:58.325Z"
updated: "2026-12-19T15:47:58.325Z"
---
Two facts about this tree that are easy to get wrong: `include/prof_sym.h` is the only file the coverage gate reports at 0%, and `tests/` is untracked in the root repository, so creating a test file overwrites any existing one with the same name without warning or backup.

## `include/prof_sym.h` is the 0% file, not `tree_scan.c`

The gate's top-missed list reads `include/prof_sym.h 506 missing 0%` and `miscutils/tree_scan.c 372 missing 71.95%`. `tree_scan.c` is the network half of `tree` (`--ports/--listen`, `--scan`, `--hosts`, `--subnet`, `--trace`) and is already driven by `tests/tree-scan.sh`, `tests/tree-modes.sh` and `tests/tree-trace.sh`. `prof_sym.h` is a Mach-O/ELF64 symbol resolver included by `miscutils/prof_darwin.c`, `prof_bsd.c` and `prof_linux.c`; its lines are reached only when sampling runs, which on Darwin requires privileges. It is a `platform` / root-required entry for `scripts/cov-ledger.py`, not a missing suite.

## `tests/` is untracked: a new file can replace an existing suite

`git status` in the root repository reports every file under `tests/` as `??`. A tool that writes `tests/tree-scan.sh` replaces a suite that already exists there, with no copy in git, no `.bak`, and no way to reconstruct it from the coverage profiles (a `.profraw` carries counts, not assertions). The suite in the tree now was reconstructed from `build/test-matrix/nightly-*/darwin/tree-scan.out` (section headers) plus observed applet behaviour: 57 assertions over local sockets, one host, an explicit `127.0.0.0/30`, trace and validation.

Before creating anything under `tests/`, list what is there — the coverage log names every suite that ran, including untracked ones:

```sh
ls tests/*.sh
grep -n "ok  *$(basename X.sh .sh) " build/*-cov/coverage.log
```

`--hosts` and `--subnet` with no argument default to the host's local /24 and scan the real LAN, so a test must pass an explicit CIDR (`--hosts 127.0.0.0/30`), never the bare flag.

```mermaid
flowchart LR
    A["write tests/NAME.sh"] --> B{"listed by ls tests/?"}
    B -->|no| C["safe"]
    B -->|yes| D{"tracked in git?"}
    D -->|"untracked (always here)"| E["no backup: append, do not write"]
    D -->|tracked| F["git restore recovers it"]
```
