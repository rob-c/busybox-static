---
title: "Coverage runs: measured with xcrun, gated by scripts/coverage.sh"
kind: "instruction"
summary: "Measure src/ line coverage with `COVERAGE=1 ./build.sh <target>` plus `./scripts/coverage.sh --all [--fail-under N]`; shells need a `%c` profile pattern or their 16k lines measure as zero."
tags: [coverage, llvm-cov, testing, build, profraw]
created: "2026-12-08T20:23:14.269Z"
updated: "2026-12-08T20:23:14.269Z"
---
`COVERAGE=1 ./build.sh darwin-arm64` builds an instrumented, unstripped binary in `build/darwin-arm64-cov` and leaves `dist/` alone; `./scripts/coverage.sh --all [--fail-under N]` runs `test.sh`, every `tests/*.sh`, and the upstream suites against it, merges the profiles with `xcrun llvm-profdata`, and prints overall + per-directory + top-30-missed tables. Coverage is `src/` only: `vendor/` is built by `vendor/build-vendor.sh`, which never sees the instrumentation flags.

```text
COVERAGE=1 ./build.sh <target>
   └─ build/<target>-cov/busybox_unstripped  (+ bin/busybox symlink farm)
        └─ scripts/coverage.sh --all [--fail-under N]
             ├─ test.sh, tests/*.sh, scripts/run-upstream-tests.sh
             │     LLVM_PROFILE_FILE=<suite>-%p-%m.profraw
             ├─ xcrun llvm-profdata merge  -> merged.profdata
             └─ xcrun llvm-cov report/export -> report.txt, coverage.json
```

## What breaks a coverage run

- **Pair Apple clang with Apple llvm.\*** The binary is compiled by `cc` (Apple LLVM 21); Homebrew's `llvm@22` writes a different profraw version and fails with "malformed instrumentation profile data". Always `xcrun llvm-profdata` / `xcrun llvm-cov`.
- **Never strip.** `make install` strips `busybox`, which drops the Mach-O `__LLVM_COV`/`__llvm_covmap` sections; `-Wl,-dead_strip` also deletes every unreferenced function. `COVERAGE=1` omits both and installs `busybox_unstripped` into `build/<target>-cov/bin/busybox` with a symlink farm.
- **ash and hush exit through `_exit()`**, which skips the atexit handler that writes the profile: their `.profraw` files come back **0 bytes** and `src/shell` (16k lines, the largest directory) measures as ~1%. A `%c` in `LLVM_PROFILE_FILE` switches the runtime to continuous mode, which syncs during the run and survives `_exit()`: 19 ash-arith scripts took `math.c` from 0% to 93%. Apply it only to the shell phases - continuous mode writes a full 1.4 MB dump per process, and the plain `.tests` phase forks thousands (17 GB, 22k files, when it was on everywhere).
- **`merge *.profraw` hits "Argument list too long"** at ~30k files; pass the list through `--input-files=` or fold it in chunks.
- **A FIFO write blocks until a reader appears**, and a background job started inside `$( )` inherits the substitution's pipe - both hang a suite that only looks slow. Redirect the background job's own stdout, and bound every FIFO write with `timeout`.
- **`busybox timeout` cannot kill a test that traps SIGTERM**: use `timeout -k 2 10 …`, or the interactive-shell signal tests (`hush …/signal1.tests`) run forever.

## Suites that pay

`tests/cov-*.sh` are coverage drivers, not conformance tests: they exercise flags no existing suite touches, and a snippet only fails the suite if it dies on a signal. The cheapest big wins beyond the upstream suites: `ssl_server` behind `nc -l -e` driven by a python TLS client (tls.c 3.8% → 57%, with pstm/aes/rsa), a real `.deb` assembled inside the suite for `dpkg-deb`, and `stty` under `run -Y`.
