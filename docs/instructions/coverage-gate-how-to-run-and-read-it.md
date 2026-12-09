---
title: "The coverage gate: how to build it, run it and read the report"
kind: "instruction"
summary: "Run the coverage gate with ./scripts/coverage.sh --all --fail-under 75; build with COVERAGE=1, and use the printed top-30 missed files as the worklist rather than guessing."
tags: [coverage, llvm-cov, testing, scripts]
created: "2026-12-08T20:50:54.067Z"
updated: "2026-12-08T20:50:54.067Z"
---
`./scripts/coverage.sh --all --fail-under 75` measures src/ with LLVM source-based coverage: `COVERAGE=1 ./build.sh <target>` produces an instrumented unstripped binary in `build/<target>-cov`, the suites run against `build/<target>-cov/bin/busybox`, and `xcrun llvm-profdata`/`xcrun llvm-cov` turn the profiles into a per-file report plus a pass/fail on overall line coverage.

The pieces, and what each one is for:

- `build.sh` with `COVERAGE=1` builds into `build/<target>-cov` and leaves `dist/` alone. It installs the **unstripped** `busybox_unstripped` as `bin/busybox` with a symlink farm: a stripped or dead-stripped binary has no `__LLVM_COV`/`__llvm_covmap` sections and llvm-cov reads nothing from it.
- `scripts/run-upstream-tests.sh` copies `src/testsuite`, `src/shell/ash_test` and `src/shell/hush_test` into a scratch tree and runs each suite under a timeout, so src/ is never dirtied and one hung suite costs its own budget.
- `tests/cov-*.sh` are the coverage suites; the older `tests/*.sh` behaviour suites run too, against the same binary.
- `--suite GLOB` runs only matching suites (seconds instead of half an hour); `--fast` skips the upstream tree.

```mermaid
flowchart LR
  A["COVERAGE=1 build.sh"] --> B["build/target-cov/bin/busybox"]
  B --> C["local suites tests/*.sh"]
  B --> D["upstream suite runner"]
  C --> E["LLVM_PROFILE_FILE per suite"]
  D --> E
  E --> F["fold 500 at a time into part-N.profdata"]
  F --> G["merge parts into merged.profdata"]
  G --> H["llvm-cov report/export, then the gate"]
```

## Read the report before writing a test

`build/<target>-cov/coverage-report.txt` lists every file with line and region counts, and the script prints the 30 files with the most missed lines. Those 30 are the worklist; guessing which applet is thin is usually wrong, and the biggest single jump here came from one process-exit bug rather than from a missing test.

## Tier 1 is derived, not listed

Tier 1 (the files this project wrote or patched) comes from `git -C src diff --name-only HEAD` plus untracked files under `src/`. llvm-cov reports absolute paths and the git list is relative, so the join strips the `$SRC/` prefix; comparing them raw matches nothing and prints "tier 1 0/0 n/a".
