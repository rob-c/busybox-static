---
title: "POSIX_SPAWN_CLOEXEC_DEFAULT closes caller-inherited fds and diverges from fork()"
kind: "gotcha"
summary: "Using POSIX_SPAWN_CLOEXEC_DEFAULT in run.c's Darwin posix_spawn fast path closes fds > 2 inherited from the caller (breaking 3>file redirects and tests/pty.sh S10.4); instead mark run's own fds O_CLOEXEC and addclose its pipe ends explicitly."
tags: [darwin, posix_spawn, run, pty, cloexec, patch-0057, gotcha]
created: "2026-12-09T00:35:00.000Z"
updated: "2026-12-09T00:35:00.000Z"
---
When adding the Darwin `posix_spawn()` fast path to `src/coreutils/run.c` (`patches/0057`), setting `POSIX_SPAWN_CLOEXEC_DEFAULT` caused `tests/pty.sh` check **S10.4** (`the master fd is not inherited by the guest`) to fail:

```text
FAIL S10.4 the master fd is not inherited by the guest
  want [0 1 2 3 4 ] got [0 1 2 3 4 5 6 7 8 9 ]
```

## What actually happened

Two things combined:

1. `run.c` had historically opened `art_out`, `art_err`, `tl.fd`, and `ctl_srv_fd` **without `O_CLOEXEC`**, so the `fork()` path (used by `--pty`) leaked `run`'s own artifact fds into the guest. Previously both `--pty` and non-PTY used `fork()`, so both leaked the same fds and S10.4 (`o1 == o2`) passed accidentally.
2. `POSIX_SPAWN_CLOEXEC_DEFAULT` on the non-PTY `posix_spawn` path closed *every* fd > 2 — not just `run`'s internal fds, but also any extra fd intentionally passed by the caller (e.g., `busybox run -- sh -c 'echo hi >&3' 3>out.txt`).

## The fix

1. Open `art_out`, `art_err`, `tl.fd`, and `ctl_srv_fd` with `O_CLOEXEC`, so **neither** `fork()` nor `posix_spawn()` ever leaks `run`'s internal descriptors.
2. Drop `POSIX_SPAWN_CLOEXEC_DEFAULT` from the `posix_spawn` fast path and explicitly `posix_spawn_file_actions_addclose()` `outp[0..1]`, `errp[0..1]`, and `ctl_in_pipe[0..1]` after `adddup2()` (guarded on `> 2`).

Result: `tests/pty.sh` passes **100/100**, zero internal fds leak in either mode, and caller-inherited fds (`3>file`) work identically across `posix_spawn`, `--pty`, Darwin, and Linux.
