---
title: "debianutils — service and path shims"
kind: "architecture"
summary: "`which` and `start-stop-daemon` are what init scripts and agent wrappers call, so their exit codes are load-bearing."
tags: [debianutils, applets, reference]
---


# debianutils — service and path shims

**Why the family exists.** `which` and `start-stop-daemon` are what init scripts and agent wrappers call, so their exit codes are load-bearing.

**How they are built.** `which` walks `PATH` and answers with the first executable; `start-stop-daemon` matches by pid file, executable or name and then execs with the requested identity.

`4` applet name(s) below, `2` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`pipe_progress`](#pipe-progress) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`run-parts`](#run-parts) — IF_FEATURE_RUN_PARTS_LONG_OPTIONS("[--reverse] [--test] [--exit-on-error] "IF_FEATURE_RUN_PARTS_FANCY("[--list
- [`start-stop-daemon`](#start-stop-daemon) — Search for matching processes, and then
- [`which`](#which) — Locate COMMAND

## `pipe_progress`

| | |
|---|---|
| source | `src/debianutils/pipe_progress.c` |
| ownership | stock busybox |
| config | `PIPE_PROGRESS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/debianutils/pipe_progress.c` (48 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/debianutils.md`](../../reference/families/debianutils.md).

## `run-parts`

| | |
|---|---|
| source | `src/debianutils/run_parts.c` |
| ownership | stock busybox |
| config | `RUN_PARTS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_RUN_PARTS_LONG_OPTIONS("[--reverse] [--test] [--exit-on-error] "IF_FEATURE_RUN_PARTS_FANCY("[--list] "))

```
[-a ARG]... [-u UMASK] 
IF_FEATURE_RUN_PARTS_LONG_OPTIONS("[--reverse] [--test] [--exit-on-error] "IF_FEATURE_RUN_PARTS_FANCY("[--list] "))
DIRECTORY
Run a bunch of scripts in DIRECTORY


-a ARG		Pass ARG as argument to scripts
-u UMASK	Set UMASK before running scripts
IF_FEATURE_RUN_PARTS_LONG_OPTIONS(

--reverse	Reverse execution order
--test		Dry run
--exit-on-error	Exit if a script exits with non-zero
IF_FEATURE_RUN_PARTS_FANCY(

--list		Print names of matching files even if they are not executable
)
)
```

**How it does it.** The implementation is `src/debianutils/run_parts.c` (254 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/debianutils.md`](../../reference/families/debianutils.md).

## `start-stop-daemon`

| | |
|---|---|
| source | `src/debianutils/start_stop_daemon.c` |
| ownership | this fork |
| config | `START_STOP_DAEMON` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Search for matching processes, and then

```
-S|-K [OPTIONS] [-- ARGS]
Search for matching processes, and then

-S: start a process unless a matching process is found

-K: stop all matching processes


Process matching:
-u USERNAME|UID	Match only this user's processes
-n NAME		Match processes with NAME
in comm field in /proc/PID/stat
-x EXECUTABLE	Match processes with this command
in /proc/PID/cmdline
-p FILE		Match a process with PID from FILE
All specified conditions must match
-S only:
-x EXECUTABLE	Program to run
-a NAME		Zeroth argument
-b		Background
-O FILE		Append stdout and stderr to FILE
IF_FEATURE_START_STOP_DAEMON_FANCY(

-N N		Change nice level
)

-c USER[:[GRP]]	Change user/group
-d DIR		Change to DIR
-m		Write PID to pidfile specified by -p
-K only:
-s SIG		Signal to send
-t		Match only, exit with 0 if found
Other:
IF_FEATURE_START_STOP_DAEMON_FANCY(

-o		Exit with status 0 if nothing is done
-v		Verbose
-q		Quiet
)
```

**How it does it.** The implementation is `src/debianutils/start_stop_daemon.c` (783 lines); it reaches the operating system through vfork(2), fork(2), exec(2), /proc, readdir(3), waitpid(2), kill(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (5).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/debianutils.md`](../../reference/families/debianutils.md).

## `which`

| | |
|---|---|
| source | `src/debianutils/which.c` |
| ownership | this fork |
| config | `WHICH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Locate COMMAND

```
[-a] COMMAND...
Locate COMMAND


-a	Show all matches
```

**How it does it.** The implementation is `src/debianutils/which.c` (85 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/debianutils.md`](../../reference/families/debianutils.md).
