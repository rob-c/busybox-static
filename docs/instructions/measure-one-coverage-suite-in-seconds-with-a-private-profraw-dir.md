---
title: "Measure one coverage suite in seconds with a private profraw dir"
kind: "instruction"
summary: "Iterate a single coverage suite by pointing LLVM_PROFILE_FILE at a private dir and running xcrun llvm-cov yourself, instead of waiting for the locked 25-minute gate."
tags: [coverage, llvm-cov, workflow, tests]
created: "2026-12-09T12:21:52.994Z"
updated: "2026-12-09T12:21:52.994Z"
---
Write one suite, measure only that suite, and iterate in seconds instead of waiting 25 minutes for the full gate. `coverage.sh` takes a lock on `build/<target>-cov` and merges everything it finds, so the fast loop means pointing `LLVM_PROFILE_FILE` at a private directory and running `llvm-cov` yourself against the instrumented binary.

## The loop

```sh
cd /tmp/frozen                     # any tree with build/darwin-arm64-cov
BB=build/darwin-arm64-cov/bin/busybox
U=build/darwin-arm64-cov/busybox_unstripped
rm -rf /tmp/prof-x && mkdir /tmp/prof-x
LLVM_PROFILE_FILE="/tmp/prof-x/%p.profraw" bash tests/cov-my-suite.sh $PWD/$BB
xcrun llvm-profdata merge -o /tmp/prof-x/m.profdata /tmp/prof-x/*.profraw
xcrun llvm-cov report "$U" -instr-profile=/tmp/prof-x/m.profdata | rg 'less\.c|vi\.c'
```

Report columns are `Filename Regions MissedRegion% Functions MissedFn% Lines MissedLines LineCover%`; the ones people misread are `$8` lines, `$9` missed, `$10` line coverage.

```mermaid
flowchart LR
  A["cov suite"] -->|LLVM_PROFILE_FILE=/tmp/prof-x/%p.profraw| B["profraw per process"]
  B -->|llvm-profdata merge| C["m.profdata"]
  C -->|llvm-cov report U -instr-profile| D["per-file lines for this suite only"]
  D --> E["edit suite, rerun: seconds"]
```

## Three things that waste a run

- **A suite that shares a port with a still-running server.** Two `httpd`s from an earlier probe held the port and the next server died with `bind: Address already in use`, which reads as "the suite never listened". Kill by exact pid (`ps -Ao pid=,command= | awk '/arm64-cov\/bin\/busybox httpd/ {print $1}'`), never `pkill -f <pattern>` — the pattern matches your own shell's command line and kills it.
- **A `--suite` run while another `coverage.sh` holds the lock.** One run at a time per build dir; a second one's `rm -rf profraw-parts` corrupts the first.
- **Asserting a fixed exit code for a usage error.** This build uses 1 for `dpkg-deb` and `inetd`, 2 for `grep`: check the message (`Usage`) or compare two arms instead of hard-coding a number.

## Reachability first

A suite for an applet that is not built, needs `/proc`, or needs root buys nothing — see `docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md` for the check that decides it in under a minute.
