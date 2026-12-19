---
title: "`ash` spawns the common command with `posix_spawn` and falls back on error"
kind: "instruction"
summary: "Patch 0092 gives ash a posix_spawn path for commands with no redirects/assignments/job control (−17% on 6-applet scripts) and falls through to vforkexec on any error."
tags: [ash, posix_spawn, latency, darwin, shell]
created: "2026-12-09T19:11:48.202Z"
updated: "2026-12-09T19:11:48.202Z"
---
`ash` on Darwin paid a `fork()` for every command in a script because Darwin implements `vfork()` as `fork()`, copying the shell's page tables: 5.1 ms per command against 3.25 ms for a `posix_spawn`. Patch 0092 makes `evalcommand` try `posix_spawnp` first for the shape that needs no child-side work, and **fall through to the existing `vforkexec` on any spawn error**, so the pre-existing behaviour is the fallback rather than a rewrite.

## The window, and why it is that narrow

Eligible: no redirections (`n->ncmd.redirect == NULL`), no per-command assignments (`varlist.list == NULL`), no job control (`!jobctl`), not already inside a vfork child, and a non-empty `argv[0]`. Everything else takes the old path unchanged.

That is the shape a harness actually produces — pi's wrapper captures output itself, so `bash -c 'cmd1; cmd2'` has no per-command redirects.

| workload (floor-normalised, 3 rounds) | before | after |
| --- | ---: | ---: |
| `sh -c`, 6 applets, no redirects | 39.7 ms | **32.8 ms** (−17%, −23% in two rounds) |
| `sh -c`, 6 applets, redirects (fallback) | 35.3 ms | 34.4 ms |
| `sh -c 'busybox true'` (already EV_EXIT) | 5.51 ms | 5.48 ms |

## What the child side needed, and what it did not

- **Signals**: `execve` resets caught handlers but keeps ignored ones ignored, which is why `forkchild()` calls `setsignal(SIGQUIT)`. `POSIX_SPAWN_SETSIGDEF` does it with no child code; `POSIX_SPAWN_SETSIGMASK` with an empty set undoes the `sigblockall()` around the fork. Interactive shells additionally ignore INT/TERM, so those join the default set when `iflag`.
- **`SHLVL`**: nothing. It lives in the environment and the child bumps it at startup (`ash.c` `setvar("SHLVL", … + 1)`), so the parent's `listvars()` is already correct.
- **`$!` and job bookkeeping**: `makejob(1)` + `forkparent(jp, cmd, FORK_FG, pid)` exactly as `vforkexec` does, with the pid `posix_spawnp` returns.
- **`PATH`**: `posix_spawnp` resolves it, so no re-walk of ash's `path`/`idx` pair.

## Verification

20 shapes compared against the previous shell with output *and* exit status: exit 126/127, `FOO=bar cmd`, redirects, `cmd &` + `wait`, pipelines, subshells, `&&`/`||`, `SHLVL` nesting, nested busybox `sh`, traps, `$( )`, loops, `exec`, bad `PATH`, stdin redirect, SIGQUIT survival — **0 differences**. Suites on the patched binary: `adversarial` 1599/0, `test.sh` 201/0, `cov-shell-lineedit` 81/0, `reaper` 50/0, `timeout-resilience` 50/0, `wrapper-signals` 21/0, `cov-shell-builtins` 9/0.

`tests/ash-nofork.sh` reports 50/1 on *both* the patched and the pre-change binary when the machine is loaded (149 ms vs 116 ms on the 20× loop), so its `S1 under 40 ms p50` row is a load-sensitive assertion, not a signal about this change — quote it only on a quiet machine.

```mermaid
flowchart LR
  A["evalcommand: external command"] --> B{"redirects, assignments, jobctl?"}
  B -->|any| C["vforkexec (fork on Darwin): unchanged"]
  B -->|none| D["posix_spawnp + SIGDEF/SIGMASK"]
  D -->|"rc != 0"| C
  D -->|pid| E["makejob + forkparent, $! correct"]
```
