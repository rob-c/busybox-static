---
title: "runit — supervision primitives"
kind: "architecture"
summary: "Dropping privileges and limiting resources before `exec` is the only place it can be done reliably."
tags: [runit, applets, reference]
---


# runit — supervision primitives

**Why the family exists.** Dropping privileges and limiting resources before `exec` is the only place it can be done reliably.

**How they are built.** The uid/gid change and the `setrlimit` happen in the child, immediately before `execve`, so the target program cannot undo them.

`11` applet name(s) below, `5` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`chpst`](#chpst) — Change the process state, run PROG
- [`envdir`](#envdir) — DIR PROG ARGS
- [`envuidgid`](#envuidgid) — USER PROG ARGS
- [`runsv`](#runsv) — DIR
- [`runsvdir`](#runsvdir) — Start a runsv process for each subdirectory. If it exits, restart it.
- [`setuidgid`](#setuidgid) — USER PROG ARGS
- [`softlimit`](#softlimit) — PROG ARGS
- [`sv`](#sv) — Control services monitored by runsv supervisor.
- [`svc`](#svc) — Control services monitored by runsv supervisor
- [`svlogd`](#svlogd) — Read log data from stdin and write to rotated log files in DIRs
- [`svok`](#svok) — SERVICE_DIR

## `chpst`

| | |
|---|---|
| source | `src/runit/chpst.c` |
| ownership | this fork |
| config | `CHPST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Change the process state, run PROG

```
[-vP012] [-u USER[:GRP]] [-U USER[:GRP]] [-e DIR]

	[-/ DIR] [-n NICE] [-m BYTES] [-d BYTES] [-o N]

	[-p N] [-f BYTES] [-c BYTES] PROG ARGS
Change the process state, run PROG


-u USER[:GRP]	Set uid and gid
-U USER[:GRP]	Set $UID and $GID in environment
-e DIR		Set environment variables as specified by files
in DIR: file=1st_line_of_file
-/ DIR		Chroot to DIR
-n NICE		Add NICE to nice value
-m BYTES	Same as -d BYTES -s BYTES -l BYTES
-d BYTES	Limit data segment
-o N		Limit number of open files per process
-p N		Limit number of processes per uid
-f BYTES	Limit output file sizes
-c BYTES	Limit core file size
-v		Verbose
-P		Create new process group
-0		Close stdin
-1		Close stdout
-2		Close stderr
```

**How it does it.** The implementation is `src/runit/chpst.c` (503 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `envdir`

| | |
|---|---|
| source | `src/runit/chpst.c` |
| ownership | this fork |
| config | `CHPST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** DIR PROG ARGS

```
DIR PROG ARGS
Set various environment variables as specified by files

in the directory DIR, run PROG
```

**How it does it.** The implementation is `src/runit/chpst.c` (503 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `envuidgid`

| | |
|---|---|
| source | `src/runit/chpst.c` |
| ownership | this fork |
| config | `CHPST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** USER PROG ARGS

```
USER PROG ARGS
Set $UID to USER's uid and $GID to USER's gid, run PROG
```

**How it does it.** The implementation is `src/runit/chpst.c` (503 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `runsv`

| | |
|---|---|
| source | `src/runit/runsv.c` |
| ownership | stock busybox |
| config | `RUNSV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** DIR

```
DIR
Start and monitor a service and optionally an appendant log service
```

**How it does it.** The implementation is `src/runit/runsv.c` (715 lines); it reaches the operating system through vfork(2), fork(2), exec(2), poll(2), flock(2), waitpid(2), kill(2), clock_gettime(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`](../../gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `runsvdir`

| | |
|---|---|
| source | `src/runit/runsvdir.c` |
| ownership | stock busybox |
| config | `RUNSVDIR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Start a runsv process for each subdirectory. If it exits, restart it.

```
[-P] [-s SCRIPT] DIR
Start a runsv process for each subdirectory. If it exits, restart it.


-P		Put each runsv in a new session
-s SCRIPT	Run SCRIPT <signo> after signal is processed
```

**How it does it.** The implementation is `src/runit/runsvdir.c` (426 lines); it reaches the operating system through vfork(2), fork(2), exec(2), poll(2), readdir(3), kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`](../../gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `setuidgid`

| | |
|---|---|
| source | `src/runit/chpst.c` |
| ownership | this fork |
| config | `CHPST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** USER PROG ARGS

```
USER PROG ARGS
Set uid and gid to USER's uid and gid, drop supplementary group ids,

run PROG
```

**How it does it.** The implementation is `src/runit/chpst.c` (503 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `softlimit`

| | |
|---|---|
| source | `src/runit/chpst.c` |
| ownership | this fork |
| config | `CHPST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** PROG ARGS

```
[-a BYTES] [-m BYTES] [-d BYTES] [-s BYTES] [-l BYTES]

	[-f BYTES] [-c BYTES] [-r BYTES] [-o N] [-p N] [-t N]

	PROG ARGS
Set soft resource limits, then run PROG


-a BYTES	Limit total size of all segments
-m BYTES	Same as -d BYTES -s BYTES -l BYTES -a BYTES
-d BYTES	Limit data segment
-s BYTES	Limit stack segment
-l BYTES	Limit locked memory size
-o N		Limit number of open files per process
-p N		Limit number of processes per uid
Options controlling file sizes:
-f BYTES	Limit output file sizes
-c BYTES	Limit core file size
Efficiency opts:
-r BYTES	Limit resident set size
-t N		Limit CPU time, process receives
a SIGXCPU after N seconds
```

**How it does it.** The implementation is `src/runit/chpst.c` (503 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `sv`

| | |
|---|---|
| source | `src/runit/sv.c` |
| ownership | stock busybox |
| config | `SV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Control services monitored by runsv supervisor.

```
[-v] [-w SEC] CMD SERVICE_DIR...
Control services monitored by runsv supervisor.

Commands (only first character is enough):



status: query service status

up: if service isn't running, start it. If service stops, restart it

once: like 'up', but if service stops, don't restart it

down: send TERM and CONT signals. If ./run exits, start ./finish

	if it exists. After it stops, don't restart service

exit: send TERM and CONT signals to service and log service. If they exit,

	runsv exits too

pause, cont, hup, alarm, interrupt, quit, 1, 2, term, kill: send

STOP, CONT, HUP, ALRM, INT, QUIT, USR1, USR2, TERM, KILL signal to service
```

**How it does it.** The implementation is `src/runit/sv.c` (812 lines); it reaches the operating system through waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `100`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`](../../gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `svc`

| | |
|---|---|
| source | `src/runit/sv.c` |
| ownership | stock busybox |
| config | `SV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Control services monitored by runsv supervisor

```
[-udopchaitkx] SERVICE_DIR...
Control services monitored by runsv supervisor
"	-u	If service is not running, start it; restart if it stops
"	-d	If service is running, send TERM+CONT signals; do not restart it
"	-o	Once: if service is not running, start it; do not restart it
"	-pchaitk Send STOP, CONT, HUP, ALRM, INT, TERM, KILL signal to service
"	-x	Exit: runsv will exit as soon as the service is down
```

**How it does it.** The implementation is `src/runit/sv.c` (812 lines); it reaches the operating system through waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `100`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/static-macos-binaries-are-impossible-no-static-libc-exists-only.md`](../../discoveries/static-macos-binaries-are-impossible-no-static-libc-exists-only.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `svlogd`

| | |
|---|---|
| source | `src/runit/svlogd.c` |
| ownership | stock busybox |
| config | `SVLOGD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Read log data from stdin and write to rotated log files in DIRs

```
[-tttv] [-r C] [-R CHARS] [-l MATCHLEN] [-b BUFLEN] DIR...
Read log data from stdin and write to rotated log files in DIRs
"	-r C	Replace non-printable characters with C
"	-R CHARS Also replace CHARS with C (default _)
"	-t	Timestamp with @tai64n
"	-tt	Timestamp with yyyy-mm-dd_hh:mm:ss.sssss
"	-ttt	Timestamp with yyyy-mm-ddThh:mm:ss.sssss
"	-v	Verbose
"DIR/config file modifies behavior:
"sSIZE - when to rotate logs (default 1000000, 0 disables)
"nNUM - number of files to retain
```

**How it does it.** The implementation is `src/runit/svlogd.c` (1261 lines); it reaches the operating system through vfork(2), fork(2), exec(2), poll(2), flock(2), fcntl(2), readdir(3), waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).

## `svok`

| | |
|---|---|
| source | `src/runit/sv.c` |
| ownership | stock busybox |
| config | `SV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** SERVICE_DIR

```
SERVICE_DIR
Check whether runsv supervisor is running.

Exit code is 0 if it does, 100 if it does not,

111 (with error message) if SERVICE_DIR does not exist.
```

**How it does it.** The implementation is `src/runit/sv.c` (812 lines); it reaches the operating system through waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `100`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/runit.md`](../../reference/families/runit.md).
