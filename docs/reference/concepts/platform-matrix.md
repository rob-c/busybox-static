# Platform matrix

## What it does

Four target families, and what each applet can actually do on each of them.

| capability | Darwin | Linux | FreeBSD | Windows |
|---|---|---|---|---|
| supervision: `run`, `job`, `timeout`, `pty` | yes (pty via `/dev/ptmx`) | yes | yes | yes (no `/dev/ptmx`; pipes, no pty) |
| process inspection | `proc_pidinfo`, `proc_pid_rusage` | `/proc` | `sysctl KERN_PROC` | Toolhelp32, `GetProcessTimes` |
| PC/stack sampling | `task_for_pid` (root/entitlement) | `perf_event_open` (`perf_event_paranoid≤1`) | `hwpmc` (root) | ETW/DbgHelp: not in this build |
| GPU counters | IOKit `IOAccelerator` | `/sys/class/drm` | — | PDH `GPU Engine` |
| sandbox | Seatbelt (SBPL) | namespaces + `pivot_root` | — | — |
| file events | FSEvents/kqueue | inotify | kqueue | ReadDirectoryChangesW |
| TLS / ssh | yes | yes | yes | yes (client); server restricted |
| `-pure` variant | libSystem only | n/a | n/a | n/a |

## How it does it

Each row is one ops table or one helper with per-target implementations —
`bb_prof.h`, `bb_box.h`, `sysinfo_compat.h`, `simd_search`'s kernel selection —
rather than `#ifdef` inside applets. `src/include/platform.h` hides the
libc-level differences (`strcasecmp`, `O_NOFOLLOW`, 64-bit `off_t`), and the
build matrix compiles every conditional on every change.

## Why that's useful

The honest answer to "does this work on Windows" is a table, not a claim. Where a
capability is missing the applet says so and names the alternative (`prof flame`
prints the `task_for_pid` hint; `redteam net` prints `NET-NOPROC` and points at
the `sockets` module), because a capability that silently degrades reads as a
clean result and is worse than one that refuses.
