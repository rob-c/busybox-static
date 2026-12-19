---
title: "e2fsprogs — filesystem attributes"
kind: "architecture"
summary: "Immutable and append-only flags are how a file survives an attacker who has root, and how a probe can tell whether one did."
tags: [e2fsprogs, applets, reference]
---


# e2fsprogs — filesystem attributes

**Why the family exists.** Immutable and append-only flags are how a file survives an attacker who has root, and how a probe can tell whether one did.

**How they are built.** `ioctl(FS_IOC_GETFLAGS/SETFLAGS)` on Linux, with the same flag names exposed on the platforms that have an equivalent.

`4` applet name(s) below, `2` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`chattr`](#chattr) — Change ext2 file attributes
- [`fsck`](#fsck) — Check and repair filesystems
- [`lsattr`](#lsattr) — List ext2 file attributes
- [`tune2fs`](#tune2fs) — Adjust filesystem options on ext[23] filesystems

## `chattr`

| | |
|---|---|
| source | `src/e2fsprogs/chattr.c` |
| ownership | this fork |
| config | `CHATTR` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Change ext2 file attributes

```
[-R] [-v VERSION] [-p PROJID] [-+=AacDdijsStTu] FILE...
Change ext2 file attributes


-R	Recurse
-v NUM	Set version/generation number
-p NUM	Set project number
```

**How it does it.** The implementation is `src/e2fsprogs/chattr.c` (309 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/e2fsprogs.md`](../../reference/families/e2fsprogs.md).

## `fsck`

| | |
|---|---|
| source | `src/e2fsprogs/fsck.c` |
| ownership | stock busybox |
| config | `FSCK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Check and repair filesystems

```
[-ANPRTV] [-t FSTYPE] [FS_OPTS] [BLOCKDEV]...
Check and repair filesystems


-A	Walk /etc/fstab and check all filesystems
-N	Don't execute, just show what would be done
-P	With -A, check filesystems in parallel
-R	With -A, skip the root filesystem
-T	Don't show title on startup
-V	Verbose
```

**How it does it.** The implementation is `src/e2fsprogs/fsck.c` (1127 lines); it reaches the operating system through waitpid(2), kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md), [`docs/discoveries/vmstat-on-darwin-and-the-mapping-for-top-mpstat-ifconfig-route.md`](../../discoveries/vmstat-on-darwin-and-the-mapping-for-top-mpstat-ifconfig-route.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/e2fsprogs.md`](../../reference/families/e2fsprogs.md).

## `lsattr`

| | |
|---|---|
| source | `src/e2fsprogs/lsattr.c` |
| ownership | this fork |
| config | `LSATTR` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** List ext2 file attributes

```
[-Radlpv] [FILE]...
List ext2 file attributes


-R	Recurse
-a	Include names starting with .
-d	List directory names, not contents
```

**How it does it.** The implementation is `src/e2fsprogs/lsattr.c` (199 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/e2fsprogs.md`](../../reference/families/e2fsprogs.md).

## `tune2fs`

| | |
|---|---|
| source | `src/e2fsprogs/tune2fs.c` |
| ownership | stock busybox |
| config | `TUNE2FS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Adjust filesystem options on ext[23] filesystems

```
[-c MAX_MOUNT_COUNT] 
Adjust filesystem options on ext[23] filesystems
```

**How it does it.** The implementation is `src/e2fsprogs/tune2fs.c` (102 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/e2fsprogs.md`](../../reference/families/e2fsprogs.md).
