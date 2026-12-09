---
title: "`cmd | grep -q` guards skip silently under `pipefail`"
kind: "gotcha"
summary: "`cmd | grep -q PAT` under `set -o pipefail` makes the writer die of SIGPIPE, the `if` go false, and a whole suite group stop running while the suite still says \"0 failed\" — match the captured output instead."
tags: [tests, pipefail, sigpipe, flaky, suites]
created: "2026-12-08T23:39:33.826Z"
updated: "2026-12-08T23:39:33.826Z"
---
A suite guard written as `cmd | grep -q PATTERN` silently stops running its whole group when the script also sets `set -o pipefail`: `grep -q` exits on the first match, the writer dies of SIGPIPE, the pipeline reports 141, the `if` is false, and the suite still prints "0 failed". `tests/bugfix-0.8.3.sh` lost its seven lua checks this way — 33 passed one run, 40 the next — and it took ~50 runs to catch, because the race only loses when the writer has not finished filling the pipe buffer before `grep` exits.

```text
set -euo pipefail
if "$BB" --list | "$BB" grep -qx lua; then   ──►   --list  ──► 310 lines ──► pipe
                                                      │
                                          grep -q matches line N ──► exits
                                                      │
                                    --list writes on ──► SIGPIPE (141)
                                                      ▼
                            pipeline status = 141 (pipefail) ──► if false
                                                      ▼
                        7 checks skipped, summary still "0 failed"
```

## The fix

Match the captured output; nothing is left running to be signalled:

```sh
# race-prone
if "$BB" --list | "$BB" grep -qx lua; then

# race-free
if [[ " $("$BB" --list | "$BB" tr '\n' ' ') " == *" lua "* ]]; then
```

Equivalent shapes: `case $("$BB" --list) in *lua*) …;; esac`, or `[ "$("$BB" --list | "$BB" grep -cx lua)" -gt 0 ]` (`grep -c` reads to EOF, so no SIGPIPE).

## Where to look for more

`rg -n 'grep -q' tests/*.sh`, then check whether that file sets `pipefail`. The usual victims are `--list | grep -qx APPLET` feature guards. Two more already fixed here for the same reason: `tests/cov-code-ast-index.sh` (`files | grep -q`) and `tests/ash-nofork.sh` both count instead of early-exiting.

## Why a varying check count matters

"N passed, 0 failed" is only evidence if N is stable. Diff the count against the previous run before believing a green result: a group that stops running is worse than one that fails, because nothing announces it.
