---
title: "ash self-exec NOFORK runs our own applets in-process"
kind: "discovery"
summary: "ash runs APPLET_NOFORK applets in-process when a command resolves to this binary (PATH symlink or `busybox <applet>`), 15x faster shell loops, with STANDALONE still off — and hush needs the same STANDALONE guard or it shadows PATH."
tags: [ash, nofork, shell, latency, hush, patches]
created: "2026-12-08T23:15:32.465Z"
updated: "2026-12-08T23:15:32.465Z"
---
`busybox ash` now runs its own `APPLET_NOFORK` applets in-process when a command resolves to *this* binary — the `dist/` symlink farm on `PATH`, or an explicit `/path/to/busybox <applet>` — while `CONFIG_FEATURE_SH_STANDALONE` stays off, so `PATH` precedence (`rg`, `fd`, `jq`), `type`, `command -v` and `hash` are unchanged. `sh loop 20x busybox true` went from **106 ms to 7.1 ms p50** (15x), 19.6x on min.

```text
sh -c 'mkdir x'
  find_command("mkdir")
    ├─ path hit: stat() already done ──► is_self = stat_is_self(&statb)   (0 extra syscalls)
    │                                     cached on tblentry + cmdentry
    └─ resolve_self_nofork(argv, cmdentry)
         ├─ entry.is_self ──► base = bb_basename(argv[0]) = "mkdir"
         │                    applet_no = find_applet_by_name("mkdir")
         └─ APPLET_IS_NOFORK? ──► flush_stdout_stderr; swap environ;
                                  run_nofork_applet()  (no fork, no execve)
```

## Why the obvious switch does nothing

Upstream compiles the dispatch out without STANDALONE (`#if ENABLE_FEATURE_SH_STANDALONE && ENABLE_FEATURE_SH_NOFORK`), because only standalone `find_command()` encodes an applet number (`-2 - applet_no`) in `cmdentry.u.index`. Turning on `SH_NOFORK` alone is a no-op; turning on `STANDALONE` shadows PATH. So instead:

- **identity**: cache `(st_dev, st_ino)` of our own executable once (`/proc/self/exe` on Linux, `_NSGetExecutablePath()`+`stat()` on Darwin) and compare against the stat `find_command()` already has — a repeated command costs nothing.
- **dispatch**: `resolve_self_nofork()` maps the basename (or `argv[1]` when the basename is `busybox`) through `find_applet_by_name()`, requires `APPLET_IS_NOFORK`, and leaves `cmdtype`/`u.index` untouched.
- **safety**: `flush_stdout_stderr()` before (output order), `environ` swapped around it (`VAR=val cmd` neither leaks nor duplicates), `clearerr()` after (a `| false` must not poison later applets), and `run_nofork_applet()` sets `applet_name` from `bb_basename()` so messages read `mkdir: ...`.

## Traps

- **Guard `hush.c` too.** Its NOFORK branch is not behind `STANDALONE`, so without the guard `hush` answers `echo`/`mkdir`/`uname` from itself and shadows PATH. `tests/ash-nofork.sh` group E checks both shells with a script named `uname` first on PATH.
- **A NOFORK applet must be in the install farm to be reachable by bare name.** This project installs 77 symlinks, not all 310: `basename`, `dirname`, `hostid` are not there, so a PATH benchmark using them measures `/usr/bin/basename` forking and looks like the patch does nothing.
- `true`/`printf`/`echo` are ash builtins and never reach the dispatch; use a farmed non-builtin such as `usleep` or `mkdir` to test the fast path.
