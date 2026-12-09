---
title: "`run` reaps with kqueue; the deferred reaper needs the poll timeout clamped"
kind: "gotcha"
summary: "`run` was losing 10-12 ms to a wait4 spin; use kqueue EVFILT_PROC/NOTE_EXIT, and when deferring the reaper fork clamp the pump's poll timeout or tests/reaper.sh loses HUP/QUIT/KILL."
tags: [run.c, kqueue, reaper, latency, darwin, poll]
created: "2026-12-08T21:42:24.847Z"
updated: "2026-12-08T21:42:24.847Z"
---
`busybox run` paid 10–12 ms after every command in a `wait4(pid, &st, WNOHANG)` + `sleep_ms(10)` loop, because XNU tears a dead process down asynchronously: `wait4` answers 0 for several milliseconds after the child has actually exited. `reap_wait()` in `src/coreutils/run.c` waits on `kqueue()` `EVFILT_PROC` / `NOTE_EXIT` instead, and the watchdog reaper — a second 14 MB process — is forked only after the guest has lived past a grace period. `run --compact-header -- /usr/bin/true` went from 21.8 ms p50 to 11.5 ms.

```text
run true                                    tests/reaper.sh (sends HUP at ~50 ms)
  spawn guest ──► pump loop                   │
                    ├ poll(pfd, 100ms) ◄──────┼── clamped to reaper_at-now,
                    ├ maybe_spawn_reaper(now) │   or the fork lands after the kill
                    │    └ fork watchdog @5ms │
                    └ reap_wait(): kqueue     │
                         EVFILT_PROC/NOTE_EXIT┘
```

## The two traps in the reaper change

- **Deferring the fork breaks `tests/reaper.sh` unless the poll loop is clamped.** The pump blocks in `poll(pfd, nr + 2, 100)`; a silent guest (`exec sleep 30`) produces no data, so the loop wakes only every 100 ms and the reaper is forked long after the helper has sent HUP/QUIT/KILL at ~50 ms — the guest then survives and 13 checks fail. Clamp the timeout to `reaper_at - now` (at least 1 ms) whenever `reaper_target != 0 && reaper_pid == 0`, and keep the default grace at 5 ms. `BUSYBOX_REAPER_DELAY_MS=0` restores eager forking.
- **The reaper must not poll its parent.** `usleep(100 * 1000)` in a loop delays the group kill by up to 100 ms; block on `EVFILT_PROC` watching `getppid()` and kill as soon as it fires. If the `kevent` registration fails with ESRCH the parent is already gone, so kill at once. Replace the blind `for (i = 3; i < 256; i++) close(i)` with a loop that stops at the first EBADF — on a 14 MB process it is 250 wasted syscalls.

## How to check it

- `tests/reaper.sh dist/darwin-arm64/bin/busybox` → `reaper: 50 passed, 0 failed`, with no edits to the suite.
- `build/bench-driver --json 20 3 ./dist/darwin-arm64/bin/busybox run --compact-header -- /usr/bin/true`: read `min_ms`, and divide p50 by the same driver's `/usr/bin/true` p50 when the machine is loaded — otherwise the number is just the machine's mood.
