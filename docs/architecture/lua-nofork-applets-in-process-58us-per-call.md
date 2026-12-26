---
title: "Lua runs NOFORK applets in-process: 58 µs per call instead of 5.7 ms"
kind: "architecture"
summary: "NOFORK-flagged applets now run in-process under run_nofork_applet: 58 µs/call vs 5.7 ms forked (98.8×), with r.nofork and bb.nofork() reporting which path ran."
tags: [lua, nofork, bb.applet, latency, run_nofork_applet]
created: "2026-12-26T14:33:45.471Z"
updated: "2026-12-26T14:33:45.471Z"
---
`bb.applet()` now takes the same no-fork path busybox's own ash and hush use: when the applet is flagged NOFORK in the generated table, `run_nofork_applet()` calls its `main()` directly under a `setjmp` guard, with fd 1/2 captured to two reused temp files. Everything else still forks.

## Measured, 500 calls each in one Lua process

```text
bb.applet("echo", ...) in-process      58 us/call
same call forced through fork        5730 us/call    98.8x
```

The first version spent 560 µs of that on `mkstemp`+`unlink` per call; reusing the two capture fds with `ftruncate`+`lseek` between applets removed the filesystem churn and left 58 µs.

## What is NOFORK in this build — 38 applets

`[`, `[[`, `arch`, `basename`, `clear`, `dirname`, `echo`, `false`, `free`, `fsync`, `hostid`, `kill`, `killall`, `link`, `logname`, `mesg`, `mkdir`, `nproc`, `printenv`, `printf`, `pwd`, `pwdx`, `readlink`, `realpath`, `rmdir`, `sync`, `test`, `touch`, `true`, `truncate`, `tty`, `ttysize`, `uname`, `unlink`, `usleep`, `uuidgen`, `which`, `whoami`.

That is the set a shell uses most for orchestration — path handling, tests, echo/printf, mkdir/rmdir, true/false — which is exactly where the per-call latency matters.

## The contract

- `r.nofork` is `true` when the call ran in-process, `false` when it forked; `bb.nofork(name)` answers the question without running anything.
- In-process runs require **no `cwd`, no `stdin`, and a timeout of at least 1 s** (a timeout needs a child to kill); those combinations fall back to the fork path, which is why a forked call is asserted too.
- `run_nofork_applet()` saves and restores `die_func`, `applet_name`, `xfunc_error_retval` and `logmode`, and `longjmp`s on die — so an applet that calls `bb_error_msg_and_die` returns an error instead of ending the server.
- Output is captured through two temp files rather than pipes: an applet that writes more than a pipe buffer (help text, for one) would deadlock a pipe.

```mermaid
flowchart LR
    A["bb.applet(name, args)"] --> B{"APPLET_IS_NOFORK<br/>and no cwd/stdin/timeout?"}
    B -->|yes| C["run_nofork_applet() in-process<br/>fd1/fd2 to reused temp files"]
    C --> D["58 us"]
    B -->|no| E["fork + exec self<br/>select loop, timeout kill"]
    E --> F["5.7 ms"]
```

## One bug fixed on the way

The in-process argv is `{name, arg1, ...}` while the fork argv is `{self, name, arg1, ...}`. The first cut passed the applet its own name as the first argument — `basename` printed `basename` and `test` exited 2 — which the tests caught immediately.

Tests: `tests/lua-helpers.sh` 29 → 36 checks (bb.nofork true/false, echo/basename/test in-process, status 1 on a failing test, the forced fork path, no output leak). `tests/syntax.sh` 125, `tests/prek-bd.sh` 48. Patch `0224` (renumbered from 0223, which a concurrent session took).
