---
title: "procps — processes and counters"
kind: "architecture"
summary: "The first question about a running system is who is using it, and the answer must come from the kernel rather than from a tool that might not be installed."
tags: [procps, applets, reference]
---


# procps — processes and counters

**Why the family exists.** The first question about a running system is who is using it, and the answer must come from the kernel rather than from a tool that might not be installed.

**How they are built.** `/proc` on Linux, libproc on Darwin, `sysctl` on FreeBSD and Toolhelp32 on Windows, behind per-family selection; cumulative counters are differenced over a measured window so a rate is a rate and not a lifetime average.

`27` applet name(s) below, `20` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`cgstat`](#cgstat) — Inspect cgroup limits, OOM/CPU-throttle events, and PSI pressure
- [`free`](#free) — Memory and swap usage with the cache accounted separately.
- [`fuser`](#fuser) — Find processes which use FILEs or PORTs
- [`iostat`](#iostat) — Per-device and per-CPU I/O statistics over an interval.
- [`kill`](#kill) — Send a signal (default: TERM) to given PIDs
- [`killall`](#killall) — Send a signal (default: TERM) to given processes
- [`killall5`](#killall5) — Send a signal (default: TERM) to all processes outside current session
- [`lsof`](#lsof) — Lists open files per process, including sockets and pipes.
- [`minips`](#minips) — Show list of processes
- [`mpstat`](#mpstat) — Per-CPU utilisation for one interval or a loop.
- [`nmeter`](#nmeter) — Monitor system in real time
- [`pgrep`](#pgrep) — `pgrep`/`pkill`: find or signal processes by name, pattern, user or parent.
- [`pidof`](#pidof) — IF_FEATURE_PIDOF_SINGLE("[-s] ")IF_FEATURE_PIDOF_OMIT("[-o PID] ")"[NAME]...
- [`pkill`](#pkill) — Send signal to processes selected by regex PATTERN
- [`pmap`](#pmap) — Display process memory usage
- [`ports`](#ports) — Lists listeners and their owning process, one line per port.
- [`powertop`](#powertop) — Analyze power consumption on Intel-based laptops
- [`procinfo`](#procinfo) — Shows one process: CPU time delta, children, memory, open sockets, and whether it is making progress.
- [`ps`](#ps) — Show list of processes
- [`pstree`](#pstree) — Prints the process tree.
- [`pwdx`](#pwdx) — PID...
- [`smemcap`](#smemcap) — >SMEMDATA.TAR
- [`sysctl`](#sysctl) — Reads and writes kernel tunables.
- [`top`](#top) — A process table with CPU, memory, threads and state, in snapshot or repeated form.
- [`uptime`](#uptime) — System uptime, user count and load averages.
- [`vmstat`](#vmstat) — Virtual memory, scheduler and paging counters as a rate over an interval.
- [`watch`](#watch) — Run PROG periodically

## `cgstat`

| | |
|---|---|
| source | `src/procps/cgstat.c` |
| ownership | this fork |
| config | `CGSTAT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Inspect cgroup limits, OOM/CPU-throttle events, and PSI pressure

```
[-J] [-p PID] [-f CG_DIR] [-t SEC]
Inspect cgroup limits, OOM/CPU-throttle events, and PSI pressure


-p PID		Inspect cgroup of PID (default: self)
-f CG_DIR	Read cgroup files from directory CG_DIR
-t SEC		Sample delta over SEC seconds
-J		Emit JSON
```

**How it does it.** The implementation is `src/procps/cgstat.c` (216 lines); it reaches the operating system through /proc, libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (3). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md). Links the same components as `ports`, `procinfo`.

## `free`

| | |
|---|---|
| source | `src/procps/free.c` |
| ownership | this fork |
| config | `FREE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Memory and swap usage with the cache accounted separately.

```
" IF_DESKTOP("[-bkmgh]")


Display free and used memory
```

**How it does it.** Reads the platform's memory counters and reports available rather than merely free.

Shared components: `sysinfo_compat.h`. Platform conditionals: `_WIN32` (4), `__linux__` (1), `__APPLE__/darwin` (5), `__FreeBSD__` (4).

**Why that is useful.** 'Free' memory looks alarming and usually is not; available is the number that matters, and swap use is the one that predicts a stall.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md). Links the same components as `minips`, `ps`, `top`.

## `fuser`

| | |
|---|---|
| source | `src/procps/fuser.c` |
| ownership | this fork |
| config | `FUSER` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| tests | `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Find processes which use FILEs or PORTs

```
[-msk46] [-SIGNAL] FILE or PORT/PROTO
Find processes which use FILEs or PORTs


-m	Find processes which use same fs as FILEs
-4,-6	Search only IPv4/IPv6 space
-s	Don't display PIDs
-k	Kill found processes
-SIGNAL	Signal to send (default: KILL)
```

**How it does it.** The implementation is `src/procps/fuser.c` (546 lines); it reaches the operating system through mmap(2), proc_pidinfo(3), /proc, readdir(3), kill(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (5), `__APPLE__/darwin` (7).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md).

## `iostat`

| | |
|---|---|
| source | `src/procps/iostat.c` |
| ownership | this fork |
| config | `IOSTAT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Per-device and per-CPU I/O statistics over an interval.

```
[-c] [-d] [-t] [-z] [-k|-m] [ALL|BLOCKDEV...] [INTERVAL [COUNT]]
Report CPU and I/O statistics


-c	Show CPU utilization
-d	Show device utilization
-t	Print current time
-z	Omit devices with no activity
-k	Use kb/s
-m	Use Mb/s
```

**How it does it.** Differences the kernel's disk and CPU counters between two samples, so the numbers are rates rather than totals.

Shared components: `darwin_lazy.h`. Platform conditionals: `_WIN32` (6), `__APPLE__/darwin` (21).

**Why that is useful.** A slow test is often I/O-bound; the rate is what says so.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/ip-on-darwin-one-kconfig-gate-plus-getifaddrs-and-net-rt-dump.md`](../../discoveries/ip-on-darwin-one-kconfig-gate-plus-getifaddrs-and-net-rt-dump.md).

## `kill`

| | |
|---|---|
| source | `src/procps/kill.c` |
| ownership | stock busybox |
| config | `KILL` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh`, `tests/timeout-resilience-matrix.sh`, `tests/wrapper-signals.sh` |
| in this build | yes |

**What it does.** Send a signal (default: TERM) to given PIDs

```
[-l] [-SIG] PID...
Send a signal (default: TERM) to given PIDs


-l	List all signal names and numbers
```

**How it does it.** The implementation is `src/procps/kill.c` (353 lines); it reaches the operating system through kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/decisions/darwin-process-matching-argv-not-comm.md`](../../decisions/darwin-process-matching-argv-not-comm.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/gotchas/a-nonzero-exit-is-not-a-hang-test-watchdog-sigkills-create.md`](../../gotchas/a-nonzero-exit-is-not-a-hang-test-watchdog-sigkills-create.md), [`docs/gotchas/bb-signals-takes-1-signo-so-run-s-sigterm-handler-was-on-sighup.md`](../../gotchas/bb-signals-takes-1-signo-so-run-s-sigterm-handler-was-on-sighup.md).

## `killall`

| | |
|---|---|
| source | `src/procps/kill.c` |
| ownership | stock busybox |
| config | `KILL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Send a signal (default: TERM) to given processes

```
[-lq] [-SIG] PROCESS_NAME...
Send a signal (default: TERM) to given processes


-l	List all signal names and numbers
```

**How it does it.** The implementation is `src/procps/kill.c` (353 lines); it reaches the operating system through kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/decisions/darwin-process-matching-argv-not-comm.md`](../../decisions/darwin-process-matching-argv-not-comm.md).

## `killall5`

| | |
|---|---|
| source | `src/procps/kill.c` |
| ownership | stock busybox |
| config | `KILL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | no |

**What it does.** Send a signal (default: TERM) to all processes outside current session

```
[-l] [-SIG] [-o PID]...
Send a signal (default: TERM) to all processes outside current session


-l	List all signal names and numbers
-o PID	Don't signal this PID
```

**How it does it.** The implementation is `src/procps/kill.c` (353 lines); it reaches the operating system through kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md).

## `lsof`

| | |
|---|---|
| source | `src/procps/lsof.c` |
| ownership | this fork |
| config | `LSOF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Lists open files per process, including sockets and pipes.

```
Show all open files
```

**How it does it.** Walks the process table and each process's descriptor table, resolving each descriptor to its path.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2), `__APPLE__/darwin` (3), `__FreeBSD__` (2).

**Why that is useful.** A file that cannot be deleted or a port that cannot be bound is answered by who holds it.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/the-sshd-is-the-client-transport-reversed.md`](../../architecture/the-sshd-is-the-client-transport-reversed.md), [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md).

## `minips`

| | |
|---|---|
| source | `src/procps/ps.c` |
| ownership | this fork |
| config | `PS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | no |

**What it does.** Show list of processes

```
[-o COL1,COL2=HEADER]" IF_FEATURE_SHOW_THREADS(" [-T]")


Show list of processes


-o COL1,COL2=HEADER	Select columns for display
IF_FEATURE_SHOW_THREADS(

-T			Show threads
)
#else /* !ENABLE_DESKTOP */
#if !ENABLE_SELINUX && !ENABLE_FEATURE_PS_WIDE

Show list of processes

USAGE_PS
IF_SELINUX(

-Z	Show selinux context
)
IF_FEATURE_PS_WIDE(

w	Wide output
)
IF_FEATURE_PS_LONG(

l	Long output
)
IF_FEATURE_SHOW_THREADS(

T	Show threads
)
#endif /* ENABLE_DESKTOP */
```

**How it does it.** The implementation is `src/procps/ps.c` (815 lines); it reaches the operating system through /proc, clock_gettime(2).

Shared components: `sysinfo_compat.h`. Platform conditionals: `_WIN32` (1), `__linux__` (5), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md). Links the same components as `free`, `ps`, `top`.

## `mpstat`

| | |
|---|---|
| source | `src/procps/mpstat.c` |
| ownership | this fork |
| config | `MPSTAT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Per-CPU utilisation for one interval or a loop.

```
[-A] [-I SUM|CPU|ALL|SCPU] [-u] [-P num|ALL] [INTERVAL [COUNT]]
Per-processor statistics


-A			Same as -I ALL -u -P ALL
-I SUM|CPU|ALL|SCPU	Report interrupt statistics
-P num|ALL		Processor to monitor
-u			Report CPU utilization
```

**How it does it.** Reads the per-CPU tick counters and reports busy/idle/steal per processor, which is the only way to see a single hot core.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (9), `__APPLE__/darwin` (13), `__FreeBSD__` (9).

**Why that is useful.** Aggregate CPU hides a saturated core behind seventeen idle ones.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md).

## `nmeter`

| | |
|---|---|
| source | `src/procps/nmeter.c` |
| ownership | this fork |
| config | `NMETER` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0107-fix-dpkg-hash-and-nmeter-argv.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Monitor system in real time

```
[-d MSEC] FORMAT_STRING
Monitor system in real time
-d MSEC	Milliseconds between updates, default:1000, none:-1
Format specifiers:
%Nc or %[cN]	CPU. N - bar size (default 10)
(displays: S:system U:user N:niced D:iowait I:irq i:softirq)
%[nINTERFACE]	Network INTERFACE (if error counters change, prepends *)
%m		Allocated memory
%[md]		Dirty file-backed memory
%[mw]		Memory being written to storage
%[mf]		Free memory
%[mt]		Total memory
%s		Allocated swap
%f		Number of used file descriptors
%Ni		Total/specific IRQ rate
%x		Context switch rate
%p		Forks
%[pn]		# of processes
%b		Block io
%Nt		Time (with N decimal points)
%NT		Zero-based timestamp (with N decimal points)
%r		Print <cr> instead of <lf> at EOL
```

**How it does it.** The implementation is `src/procps/nmeter.c` (1136 lines); it reaches the operating system through fork(2), /proc.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md`](../../instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md), [`docs/instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md`](../../instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `pgrep`

| | |
|---|---|
| source | `src/procps/pgrep.c` |
| ownership | this fork |
| config | `PGREP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch` |
| tests | `tests/agent-ops.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** `pgrep`/`pkill`: find or signal processes by name, pattern, user or parent.

```
[-flanovx] [-s SID|-P PPID|PATTERN]
Display process(es) selected by regex PATTERN


-l	Show command name too
-a	Show command line too
-f	Match against entire command line
-n	Show the newest process only
-o	Show the oldest process only
-v	Negate the match
-x	Match whole name (not substring)
-s	Match session ID (0 for current)
-P	Match parent process ID
```

**How it does it.** Scans the process table and matches on the pattern with optional filters; `pkill` sends the signal to the matches.

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (1).

**Why that is useful.** A test harness needs to kill exactly the children it started, and matching by pattern with a parent filter is the safest way.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/decisions/darwin-process-matching-argv-not-comm.md`](../../decisions/darwin-process-matching-argv-not-comm.md).

## `pidof`

| | |
|---|---|
| source | `src/procps/pidof.c` |
| ownership | stock busybox |
| config | `PIDOF` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh`, `tests/tier3-coding-applets.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_PIDOF_SINGLE("[-s] ")IF_FEATURE_PIDOF_OMIT("[-o PID] ")"[NAME]...

```
IF_FEATURE_PIDOF_SINGLE("[-s] ")IF_FEATURE_PIDOF_OMIT("[-o PID] ")"[NAME]...
[NAME]...
List PIDs of all processes with names that match NAMEs
USAGE_PIDOF
IF_FEATURE_PIDOF_SINGLE(

-s	Show only one PID
)
IF_FEATURE_PIDOF_OMIT(

-o PID	Omit given pid
Use %PPID to omit pid of pidof's parent
)
```

**How it does it.** The implementation is `src/procps/pidof.c` (143 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/decisions/darwin-process-matching-argv-not-comm.md`](../../decisions/darwin-process-matching-argv-not-comm.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md).

## `pkill`

| | |
|---|---|
| source | `src/procps/pgrep.c` |
| ownership | this fork |
| config | `PGREP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Send signal to processes selected by regex PATTERN

```
[-l|-SIGNAL] [-xfvnoe] [-s SID|-P PPID|PATTERN]
Send signal to processes selected by regex PATTERN


-l	List all signals
-x	Match whole name (not substring)
-f	Match against entire command line
-s SID	Match session ID (0 for current)
-P PPID	Match parent process ID
-v	Negate the match
-n	Signal the newest process only
-o	Signal the oldest process only
-e	Display name and PID of the process being killed
```

**How it does it.** The implementation is `src/procps/pgrep.c` (259 lines); it reaches the operating system through regcomp(3), /proc, kill(2).

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/decisions/darwin-process-matching-argv-not-comm.md`](../../decisions/darwin-process-matching-argv-not-comm.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/darwin-process-layer-what-it-took-argv-rewind-static-cursor.md`](../../discoveries/darwin-process-layer-what-it-took-argv-rewind-static-cursor.md).

## `pmap`

| | |
|---|---|
| source | `src/procps/pmap.c` |
| ownership | stock busybox |
| config | `PMAP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Display process memory usage

```
[-xq] PID...
Display process memory usage
-x	Show details
-q	Quiet
```

**How it does it.** The implementation is `src/procps/pmap.c` (226 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md).

## `ports`

| | |
|---|---|
| source | `src/procps/ports.c` |
| ownership | this fork |
| config | `PORTS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0039-tier3-coding-agent-applets.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** Lists listeners and their owning process, one line per port.

```
[-a] [-p PORT] [--pid PID] [-F FMT]
List listening TCP/UDP sockets and their owning processes
-a, --all		Include non-listening sockets
-p, --port PORT		Filter to local port PORT
--pid PID		Filter to process PID
-F, --format FMT	text (default) or json
```

**How it does it.** Joins the socket table to the process table by socket inode, the same mechanism `redteam net` uses, so the answer does not depend on `lsof` being installed.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (2), `__APPLE__/darwin` (4), `__FreeBSD__` (2). JSON it emits declares schema 1.

**Why that is useful.** "What is on this port" is the first question when a test server will not bind, and the answer needs the pid, not just the port.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md). Links the same components as `cgstat`, `procinfo`.

## `powertop`

| | |
|---|---|
| source | `src/procps/powertop.c` |
| ownership | stock busybox |
| config | `POWERTOP` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Analyze power consumption on Intel-based laptops

```
Analyze power consumption on Intel-based laptops
```

**How it does it.** The implementation is `src/procps/powertop.c` (849 lines); it reaches the operating system through poll(2), /proc, readdir(3), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md).

## `procinfo`

| | |
|---|---|
| source | `src/procps/procinfo.c` |
| ownership | this fork |
| config | `PROCINFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0138-four-platform-test-parity.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch` |
| in this build | yes |

**What it does.** Shows one process: CPU time delta, children, memory, open sockets, and whether it is making progress.

```
[--tree] [--fds] [--security] [--cmdline] [-F text|json] [PID...]
Inspect processes (defaults to current process if no PID given)


--tree		Include descendant processes of each PID
--fds		Include open file descriptors (paths/sockets)
--security	Include UID/caps/seccomp/LSM/cgroup/namespaces
--cmdline	Include full command line
-F, --format FMT	text (default) or json
```

**How it does it.** Reads the platform's process data — `/proc` on Linux, libproc (`proc_pidinfo`, `proc_pid_rusage`) on macOS — and differences cumulative counters over a short window to get rates.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (3), `__linux__` (4), `__APPLE__/darwin` (4), `__FreeBSD__` (4). JSON it emits declares schema 1.

**Why that is useful.** Telling a working process from a hung one needs a rate, not a snapshot; a cumulative tick count read once looks identical in both cases.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md). Links the same components as `cgstat`, `ports`.

## `ps`

| | |
|---|---|
| source | `src/procps/ps.c` |
| ownership | this fork |
| config | `PS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| tests | `tests/applet-behavior-500.sh`, `tests/cov-agent-utils.sh`, `tests/cov-util-linux-procps.sh`, `tests/timeout-resilience.sh` |
| in this build | yes |

**What it does.** Show list of processes

```
[-o COL1,COL2=HEADER]" IF_FEATURE_SHOW_THREADS(" [-T]")


Show list of processes


-o COL1,COL2=HEADER	Select columns for display
IF_FEATURE_SHOW_THREADS(

-T			Show threads
)
#else /* !ENABLE_DESKTOP */
#if !ENABLE_SELINUX && !ENABLE_FEATURE_PS_WIDE

Show list of processes

USAGE_PS
IF_SELINUX(

-Z	Show selinux context
)
IF_FEATURE_PS_WIDE(

w	Wide output
)
IF_FEATURE_PS_LONG(

l	Long output
)
IF_FEATURE_SHOW_THREADS(

T	Show threads
)
#endif /* ENABLE_DESKTOP */
```

**How it does it.** The implementation is `src/procps/ps.c` (815 lines); it reaches the operating system through /proc, clock_gettime(2).

Shared components: `sysinfo_compat.h`. Platform conditionals: `_WIN32` (1), `__linux__` (5), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md`](../../architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md). Links the same components as `free`, `minips`, `top`.

## `pstree`

| | |
|---|---|
| source | `src/procps/pstree.c` |
| ownership | this fork |
| config | `PSTREE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Prints the process tree.

```
[-p] [PID|USER]
Display process tree, optionally start from USER or PID


-p	Show pids
```

**How it does it.** Builds a parent to child map from the process table and prints it depth-first.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Which child of a shell is holding a port is a tree question.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/darwin-process-layer-what-it-took-argv-rewind-static-cursor.md`](../../discoveries/darwin-process-layer-what-it-took-argv-rewind-static-cursor.md), [`docs/gotchas/darwin-procps-three-faults-found-in-the-reverted-first-attempt.md`](../../gotchas/darwin-procps-three-faults-found-in-the-reverted-first-attempt.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md).

## `pwdx`

| | |
|---|---|
| source | `src/procps/pwdx.c` |
| ownership | this fork |
| config | `PWDX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch` |
| tests | `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** PID...

```
PID...
Show current directory for PIDs
```

**How it does it.** The implementation is `src/procps/pwdx.c` (85 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md).

## `smemcap`

| | |
|---|---|
| source | `src/procps/smemcap.c` |
| ownership | stock busybox |
| config | `SMEMCAP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** >SMEMDATA.TAR

```
>SMEMDATA.TAR
Collect memory usage data in /proc and write it to stdout
```

**How it does it.** The implementation is `src/procps/smemcap.c` (121 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/procps.md`](../../reference/families/procps.md).

## `sysctl`

| | |
|---|---|
| source | `src/procps/sysctl.c` |
| ownership | this fork |
| config | `BB_SYSCTL` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Reads and writes kernel tunables.

```
[-enq] { -a | -p [FILE]... | [-w] [KEY[=VALUE]]... }
Show/set kernel parameters


-e	Don't warn about unknown keys
-n	Don't show key names
-q      Quiet
-a	Show all values
```

**How it does it.** Maps `a.b.c` to the platform's tunable namespace and reads or writes through the kernel interface.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** Half of the hardening checks in `blueteam` and `redteam` are a sysctl value, and reading them needs no shell.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/gotchas/the-256-byte-line-buffer-step-is-not-the-cost-and-a-loaded-mac.md`](../../gotchas/the-256-byte-line-buffer-step-is-not-the-cost-and-a-loaded-mac.md).

## `top`

| | |
|---|---|
| source | `src/procps/top.c` |
| ownership | this fork |
| config | `TOP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** A process table with CPU, memory, threads and state, in snapshot or repeated form.

```
[-b"IF_FEATURE_TOPMEM("m")IF_FEATURE_SHOW_THREADS("H")"]
 [-n COUNT] [-d SECONDS]
Show a view of process activity in real time.
"Read the status of all processes from /proc each SECONDS
"and show a screenful of them.
IF_FEATURE_TOP_INTERACTIVE(
Keys:
"	N/M
IF_FEATURE_TOP_CPU_USAGE_PERCENTAGE("/P")
IF_FEATURE_TOP_CPU_USAGE_PERCENTAGE("/T")
: " IF_FEATURE_TOPMEM("show CPU usage, ") "sort by pid/mem
IF_FEATURE_TOP_CPU_USAGE_PERCENTAGE("/cpu")
IF_FEATURE_TOP_CPU_USAGE_PERCENTAGE("/time")
IF_FEATURE_TOPMEM(

"	S: show memory
)

"	R: reverse sort
IF_SHOW_THREADS_OR_TOP_SMP(

"	
IF_FEATURE_SHOW_THREADS("H: toggle threads")
IF_FEATURE_SHOW_THREADS(IF_FEATURE_TOP_SMP_CPU(", "))
IF_FEATURE_TOP_SMP_CPU("1: toggle SMP")
)

"	Q,^C: exit
"Options:
)

"	-b	Batch mode
"	-n N	Exit after N iterations
"	-d SEC	Delay between updates
IF_FEATURE_TOPMEM(

"	-m	Same as 's' key
)
IF_FEATURE_SHOW_THREADS(

"	-H	Show threads
)
```

**How it does it.** Samples the process table twice and reports the delta, so the percentage is measured rather than derived from a lifetime average.

Shared components: `sysinfo_compat.h`. Platform conditionals: `_WIN32` (9), `__APPLE__/darwin` (18), `__FreeBSD__` (9).

**Why that is useful.** The process that is busy now is not the one with the most total CPU time, and the delta is what tells them apart.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md`](../../architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md). Links the same components as `free`, `minips`, `ps`.

## `uptime`

| | |
|---|---|
| source | `src/procps/uptime.c` |
| ownership | this fork |
| config | `UPTIME` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** System uptime, user count and load averages.

```
Display the time since the last boot
```

**How it does it.** Reads the kernel's uptime and load values.

Shared components: `sysinfo_compat.h`. Platform conditionals: `__linux__` (1).

**Why that is useful.** Load average over one minute is the fastest health check there is.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md). Links the same components as `free`, `minips`, `ps`.

## `vmstat`

| | |
|---|---|
| source | `src/procps/vmstat.c` |
| ownership | this fork |
| config | `VMSTAT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Virtual memory, scheduler and paging counters as a rate over an interval.

```
[-n] [INTERVAL [COUNT]]
Show virtual memory statistics


-n	Show header once
```

**How it does it.** Differences `/proc/vmstat`-style counters between samples and prints the deltas per second.

Shared components: `sysinfo_compat.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (6), `__FreeBSD__` (3).

**Why that is useful.** Swap-in rate and run-queue length explain a stall that a CPU percentage does not.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md). Links the same components as `free`, `minips`, `ps`.

## `watch`

| | |
|---|---|
| source | `src/procps/watch.c` |
| ownership | this fork |
| config | `WATCH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Run PROG periodically

```
[-n SEC] [-tx] PROG ARGS
Run PROG periodically


-n SEC	Period (default 2)
-t	Don't print header
-x	exec(PROG,ARGS) instead of sh -c 'PROG ARGS'
```

**How it does it.** The implementation is `src/procps/watch.c` (138 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/blueteam-scoring-signed-baselines-and-sarif.md`](../../architecture/blueteam-scoring-signed-baselines-and-sarif.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/the-linux-macos-behaviour-gaps-hide-in-have-undefs-and-off-by.md`](../../discoveries/the-linux-macos-behaviour-gaps-hide-in-have-undefs-and-off-by.md), [`docs/instructions/spawn-uses-posix-spawnp-on-darwin-for-xargs-find-exec-tar-watch.md`](../../instructions/spawn-uses-posix-spawnp-on-darwin-for-xargs-find-exec-tar-watch.md).
