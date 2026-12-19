---
title: "printutils — printing"
kind: "architecture"
summary: "The one place a system still speaks a line protocol to hardware."
tags: [printutils, applets, reference]
---


# printutils — printing

**Why the family exists.** The one place a system still speaks a line protocol to hardware.

**How they are built.** LPD client and server implemented directly over TCP, with the spool directory as the only state.

`3` applet name(s) below, `1` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`lpd`](#lpd) — SPOOLDIR [HELPER [ARGS]]
- [`lpq`](#lpq) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`lpr`](#lpr) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its

## `lpd`

| | |
|---|---|
| source | `src/printutils/lpd.c` |
| ownership | this fork |
| config | `LPD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** SPOOLDIR [HELPER [ARGS]]

```
SPOOLDIR [HELPER [ARGS]]
SPOOLDIR must contain (symlinks to) device nodes or directories
with names matching print queue names. In the first case, jobs are
sent directly to the device. Otherwise each job is stored in queue
directory and HELPER program is called. Name of file to print
is passed in $DATAFILE variable.
Example:
tcpsvd -E 0 515 softlimit -m 999999 lpd /var/spool ./print
```

**How it does it.** The implementation is `src/printutils/lpd.c` (315 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/printutils.md`](../../reference/families/printutils.md).

## `lpq`

| | |
|---|---|
| source | `src/printutils/lpr.c` |
| ownership | stock busybox |
| config | `LPR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-P queue[@host[:port]]] [-U USERNAME] [-d JOBID]... [-fs]
	-P	lp service to connect to (else uses $PRINTER)
-d	Delete jobs
-f	Force any waiting job to be printed
-s	Short display
```

**How it does it.** The implementation is `src/printutils/lpr.c` (293 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/printutils.md`](../../reference/families/printutils.md).

## `lpr`

| | |
|---|---|
| source | `src/printutils/lpr.c` |
| ownership | stock busybox |
| config | `LPR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
-P queue[@host[:port]] -U USERNAME -J TITLE -Vmh [FILE]...
	-P	lp service to connect to (else uses $PRINTER)
-m	Send mail on completion
-h	Print banner page too
-V	Verbose
```

**How it does it.** The implementation is `src/printutils/lpr.c` (293 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/printutils.md`](../../reference/families/printutils.md).
