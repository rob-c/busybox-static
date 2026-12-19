---
title: "The coverage loop: one suite in seconds, and where the remaining gap is"
kind: "instruction"
summary: "Measure one suite in seconds with a private LLVM_PROFILE_FILE, use --save-base/--merge-base for batches, and read the gap list by file; Darwin is at 92.03% overall / 92.10% of reachable with 7,946 reachable lines still untested."
tags: [coverage, llvm-cov, workflow, ledger, tests]
created: "2026-12-18T01:06:23.976Z"
updated: "2026-12-18T01:15:51.005Z"
---
The coverage loop is seconds, not half an hour, if you measure one suite at a time against the instrumented binary — and the gate is `./scripts/coverage.sh --all --save-base --ledger`, which takes ~40 minutes and is only worth running per batch. Current Darwin state: 150,842 instrumented lines, 138,817 covered (**92.03% overall, 92.10% of reachable**), 122 lines excluded with a named guard, so **7,946 reachable lines still have no test**.

```mermaid
flowchart LR
  A["COVERAGE=1 build.sh"] --> B["build/darwin-arm64-cov"]
  B --> C["one suite + private LLVM_PROFILE_FILE"]
  C --> D["llvm-profdata merge"]
  D --> E["llvm-cov report / show"]
  E --> F{"missed lines"}
  F -->|reachable| G["write the test, re-measure in seconds"]
  F -->|guarded off| H["ledger entry: ENABLE_X=0 or _WIN32"]
  B --> I["coverage.sh --all --save-base --ledger (40 min)"]
  I --> J["base.profdata + gate"]
  K["new suite"] --> L["--suite 'cov-new*' --merge-base (≈40 s)"]
  J --> L
```

## The fast loop

```sh
COVERAGE=1 ./build.sh darwin-arm64
LLVM_PROFILE_FILE=/tmp/p-%p.profraw bash tests/cov-httpd-deep.sh build/darwin-arm64-cov/bin/busybox
xcrun llvm-profdata merge -o /tmp/m.profdata /tmp/p-*.profraw
xcrun llvm-cov report build/darwin-arm64-cov/busybox_unstripped -instr-profile=/tmp/m.profdata \
  | awk 'index($1,"src/")==1'
xcrun llvm-cov show build/darwin-arm64-cov/busybox_unstripped -instr-profile=/tmp/m.profdata \
  -show-line-counts-or-regions src/networking/httpd.c | awk -F'|' '$2+0==0'
```

`--save-base` on the full run stores `build/<target>-cov/base.profdata`; later `--suite 'cov-new*' --merge-base` runs only the new suites, merges them with the base and re-prints the gate — 40 s, not 40 minutes. Measured: `tests/cov-net-dns-traceroute.sh` took 92.05% → 92.10% of reachable in one such run.

## Traps that cost real time

- **A suite that hangs costs 300 s and all of its coverage.** Two did (a `grep -r` on a FIFO, a `plan` on a FIFO plan file); both were real product bugs, fixed in patch 0152, and both suites then ran in 8-16 s.
- **Instrumentation artifacts look like product failures.** `reverse-ssh` fails because the sandboxed session cannot write its `.profraw`; `fetch-*` suites fail on recursive-restore `mkdir parent`, a pre-existing fetch defect that reproduces with the release binary too. Read the log before blaming the run.
- **`--ledger` shows `excluded 0` when the ledger paths carry a `src/` prefix.** They parse and match nothing; see `tests/coverage-ledger/README.md`.
- **`traceroute` cannot be covered unprivileged on Darwin**: `socket: Operation not permitted`, so its 500+ missed lines need root (or a Linux container) and should be excluded with that reason, not chased with more flags.

## Reading the gap list

`python3 scripts/cov-ledger.py --emit-missing` proposes one entry per file and inferred category, with the reason left as `TODO: cover or justify`: replace it with the actual guard (`if (ENABLE_FEATURE_CLEAN_UP)` with that macro 0, `#ifdef _WIN32`, ...) or drop the entry and write the test. `tests/coverage-ledger/darwin-arm64.ledger` here was generated that way and audited: 43 `compile-dead` (all `ENABLE_FEATURE_CLEAN_UP=0`) and 14 `platform` (all `_WIN32`/`__linux__`), 122 lines.
