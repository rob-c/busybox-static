---
title: "sysklogd — 4 applets"
kind: "architecture"
summary: "4 applets from src/sysklogd, each with what it does, how it does it and why."
tags: [sysklogd, applets, reference]
---


# sysklogd — 4 applets

`4` applet name(s) below, `0` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`klogd`](#klogd) — Log kernel messages to syslog
- [`logger`](#logger) — Write MESSAGE (or stdin) to syslog
- [`logread`](#logread) — Show messages in syslogd's circular buffer
- [`syslogd`](#syslogd) — System logging utility

## `klogd`

| | |
|---|---|
| source | `src/sysklogd/klogd.c` |
| ownership | stock busybox |
| config | `KLOGD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Log kernel messages to syslog

```
[-c N] [-n]
Log kernel messages to syslog


-c N	Print to console messages more urgent than prio N (1-8)
-n	Run in foreground
```

**How it does it.** The implementation is `src/sysklogd/klogd.c` (301 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. Platform conditionals: `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/sysklogd.md`](../../reference/families/sysklogd.md).

## `logger`

| | |
|---|---|
| source | `src/sysklogd/logger.c` |
| ownership | stock busybox |
| config | `LOGGER` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Write MESSAGE (or stdin) to syslog

```
[-s] [-t TAG] [-p PRIO] [MESSAGE]
Write MESSAGE (or stdin) to syslog


-s	Log to stderr as well as the system log
-t TAG	Log using the specified tag (defaults to user name)
-p PRIO	Priority (number or FACILITY.LEVEL pair)
```

**How it does it.** The implementation is `src/sysklogd/logger.c` (181 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/sysklogd.md`](../../reference/families/sysklogd.md).

## `logread`

| | |
|---|---|
| source | `src/sysklogd/logread.c` |
| ownership | stock busybox |
| config | `LOGREAD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Show messages in syslogd's circular buffer

```
[-fF]
Show messages in syslogd's circular buffer


-f	Output data as log grows
-F	Same as -f, but dump buffer first
```

**How it does it.** The implementation is `src/sysklogd/logread.c` (230 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/sysklogd.md`](../../reference/families/sysklogd.md).

## `syslogd`

| | |
|---|---|
| source | `src/sysklogd/syslogd.c` |
| ownership | stock busybox |
| config | `SYSLOGD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** System logging utility

```
[OPTIONS]
System logging utility

IF_NOT_FEATURE_SYSLOGD_CFG(
(this version of syslogd ignores /etc/syslog.conf)

)

-n		Run in foreground
IF_FEATURE_REMOTE_LOG(

-R HOST[:PORT]	Log to HOST:PORT (default PORT:514)
-L		Log locally and via network (default is network only if -R)
)
IF_FEATURE_IPC_SYSLOG(
```

**How it does it.** The implementation is `src/sysklogd/syslogd.c` (1206 lines); it reaches the operating system through flock(2), fcntl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/sysklogd.md`](../../reference/families/sysklogd.md).
