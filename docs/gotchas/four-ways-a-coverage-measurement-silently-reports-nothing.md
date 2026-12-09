---
title: "Four ways a coverage measurement silently reports nothing"
kind: "gotcha"
summary: "Profiles vanish when a process leaves via _exit(), when two runs share a build dir, when one llvm-profdata merge gets 100k files, or when a test calls the host's vi instead of $BB."
tags: [coverage, llvm-profdata, ash, hush, testing]
created: "2026-12-08T20:51:10.730Z"
updated: "2026-12-08T20:51:10.730Z"
---
Four things silently destroy a coverage measurement here: a process that leaves through `_exit()`, two runs sharing one build dir, one `llvm-profdata merge` call over a hundred thousand profiles, and a test that calls `vi` instead of the binary under test.

```mermaid
flowchart TB
  A["coverage looks impossible low"] --> B{"file has 0% while its suite passes?"}
  B -->|yes| C["process left via _exit(): profile never written<br/>link scripts/coverage-exit-hook.c"]
  B -->|no| D{"merge says 'no profile can be merged'?"}
  D -->|yes| E{"concurrent run?"}
  E -->|yes| F["lock the build dir with mkdir"]
  E -->|no| G["fold in chunks of 500, --failure-mode=warn"]
  D -->|no| H{"suite 'passes' but covers nothing?"}
  H -->|yes| I["bare vi/less/script/stty on PATH is the HOST tool<br/>call $BB"]
```

## `_exit()` writes no profile

LLVM's runtime writes the `.profraw` from an atexit handler, so any process that calls `_exit()` writes nothing at all. busybox's shells do exactly that (`ash.c` ends with `_exit(exitstatus)`), which is why ash.c measured 2.53% and hush.c 0.00% while the upstream shell suites passed 1597 checks. The fix is `scripts/coverage-exit-hook.c`, linked into coverage builds only: it defines `_exit` in the executable so calls from our own objects interpose it, writes the profile, then `_Exit`s. It also interposes `vfork` (as `fork`) so a vfork child cannot run the profile writer against the suspended parent's heap. With the hook, one two-line script moves ash.c from 2.5% to 26%.

## One merge call cannot handle a whole run

Each busybox process writes a profile sized by the *instrumented binary*, not by what it ran: ~720 KB. A full run spawns busybox over a hundred thousand times (every applet call in every upstream suite), which is ~80 GB of temp files and far past ARG_MAX for a single `llvm-profdata merge`; `--input-files` gets further but still dies with "no profile can be merged". The merge is therefore folded per suite, 500 files at a time, into part files that are merged at the end, and `--failure-mode=warn` keeps one truncated profile (a child killed mid-write) from discarding a suite.

## Concurrent runs corrupt each other

Two `coverage.sh` runs share `build/<target>-cov/profraw`, `profraw-parts` and `merged.profdata`. The second one's `rm -rf "$PARTS"` deletes the first one's part files mid-merge, which surfaces as `error: part-68.profdata: No such file or directory` from a run with nothing wrong with it. The script takes a `mkdir` lock in the build dir and records its pid in it so a killed run's lock can be cleared.

## A bare applet name in a test is the host tool

`tests/cov-pty-interactive.sh` first drove `vi`, `less`, `stty` and `script` by bare name inside `run -Y`. All of them are the host's: the run executed macOS's VIM 9.1 and BSD `script` (which then rejected busybox's `-c`), and measured nothing. Every guest in a coverage suite has to be `"$BB" applet`. The same shape bites anywhere a suite relies on PATH.
