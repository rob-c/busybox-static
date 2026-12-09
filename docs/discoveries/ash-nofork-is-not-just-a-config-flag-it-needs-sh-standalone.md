---
title: "ash NOFORK is not just a config flag: it needs SH_STANDALONE"
kind: "discovery"
summary: "`CONFIG_FEATURE_SH_NOFORK` does nothing on its own: ash's in-process dispatch is compiled out unless `FEATURE_SH_STANDALONE=y`, which is the symbol the latency plan forbids — so NOFORK needs new self-exec detection in find_command instead."
tags: [ash, nofork, standalone, shell, latency]
created: "2026-12-08T21:46:35.098Z"
updated: "2026-12-08T21:46:35.098Z"
---
The plan asks for `CONFIG_FEATURE_SH_NOFORK=y` while keeping `CONFIG_FEATURE_SH_STANDALONE=n` so that `rg`, `fd` and `jq` on `PATH` are never shadowed. Those two cannot both hold: `src/shell/ash.c:11571` guards the entire in-process dispatch with `#if ENABLE_FEATURE_SH_STANDALONE && ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1`, because `find_command()` only encodes an applet number when the shell may resolve *its own* applets from `PATH`. With `SH_STANDALONE=n` a `busybox <applet>` invocation resolves to an external file and is `exec`ed, so turning `SH_NOFORK` on alone changes nothing.

```text
ash $BB true
  find_command("true")
    ├─ SH_STANDALONE=y  → applet_no encoded → SH_NOFORK=y → run_nofork_applet()   (today: both n)
    └─ SH_STANDALONE=n  → PATH hit, it is an external file → fork + execve         (today)
                                  ▲
        the fast path needs a NEW check: stat(path) st_dev/st_ino == self_exe
```

## What it would actually take

In `find_command()`/`evaltree()`, after `PATH` resolution succeeds, `stat()` the winner and compare `st_dev`/`st_ino` with the running binary (`_NSGetExecutablePath` on Darwin, `/proc/self/exe` on Linux); if they match, map the basename to an applet number and check `APPLET_IS_NOFORK(applet_no)`. Refuse the fast path when the simple command has redirections, runs in the background, or belongs to a pipeline; then save and restore `environ`, stdio state and `exitstatus` around `run_nofork_applet()`. `ash.c` already does the `environ` half for the STANDALONE case, including the duplicate-variable rule documented in `listvars()`.

## Why not just enable SH_STANDALONE

It rewrites command lookup for the whole shell: `ls`, `sed`, `grep`, `find` would resolve to this binary's applets ahead of whatever the user's `PATH` provides, and the `PATH` order agent workflows depend on disappears. It also changes what `type`/`command -v` report.

## Verification a change like this needs

`src/shell/ash_test/*` (the corpus runner in `scripts/run-upstream-tests.sh` drives ~784 scripts), `tests/agent-ops.sh` (1299 checks), `tests/pty.sh` (100), `tests/cov-shell-lineedit.sh` (80) and `tests/bugfix-0.8.*` — the shell is where an fd, signal or `exitstatus` leak shows up as a wrong answer three commands later.
