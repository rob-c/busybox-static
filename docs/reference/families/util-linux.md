---
title: "util-linux — block devices, mounts and terminals"
kind: "architecture"
summary: "Some questions are about the machine rather than the process: what is mounted, what the disk looks like, what the console is doing."
tags: [util-linux, applets, reference]
---


# util-linux — block devices, mounts and terminals

**Why the family exists.** Some questions are about the machine rather than the process: what is mounted, what the disk looks like, what the console is doing.

**How they are built.** Direct ioctls and syscalls where they exist (`TIOCGWINSZ`, `BLKGETSIZE64`, `mount(2)`), with the Darwin and Windows equivalents in the same applet where the concept exists at all.

`74` applet name(s) below, `15` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`acpid`](#acpid) — Listen to ACPI events and spawn specific helpers on event arrival
- [`blkdiscard`](#blkdiscard) — Discard sectors on DEVICE
- [`blkid`](#blkid) — Print UUIDs of all filesystems
- [`blockdev`](#blockdev) — OPTION BLOCKDEV
- [`cal`](#cal) — Display a calendar
- [`chrt`](#chrt) — Change scheduling priority and class (default RR) for a process
- [`column`](#column) — Format lines into columns
- [`dmesg`](#dmesg) — Print or control the kernel ring buffer
- [`eject`](#eject) — IF_FEATURE_EJECT_SCSI("[-s] ") "[-t] [-T] [DEVICE]
- [`fallocate`](#fallocate) — Preallocate space for FILE
- [`fatattr`](#fatattr) — Change file attributes on FAT filesystem
- [`fatlabel`](#fatlabel) — BLOCKDEV [LABEL]
- [`fbset`](#fbset) — Show and modify frame buffer settings
- [`fdflush`](#fdflush) — DEVICE
- [`fdformat`](#fdformat) — Format floppy disk
- [`fdisk`](#fdisk) — Change partition table
- [`findfs`](#findfs) — LABEL=label | UUID=uuid
- [`flock`](#flock) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`freeramdisk`](#freeramdisk) — DEVICE
- [`fsck.minix`](#fsck.minix) — Check MINIX filesystem
- [`fsfreeze`](#fsfreeze) — Flush and halt writes to MOUNTPOINT
- [`fstrim`](#fstrim) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`getopt`](#getopt) — IF_FEATURE_GETOPT_LONG(
- [`hd`](#hd) — FILE...
- [`hexdump`](#hexdump) — Display FILEs (or stdin) in a user specified format
- [`hwclock`](#hwclock) — Show or set hardware clock (RTC)
- [`ionice`](#ionice) — Change I/O priority and class
- [`ipcrm`](#ipcrm) — Upper-case options MQS remove an object by shmkey value.
- [`ipcs`](#ipcs) — Resource specification:
- [`last`](#last) — "IF_FEATURE_LAST_FANCY("[-HW] [-f FILE]")
- [`linux32`](#linux32) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`linux64`](#linux64) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`losetup`](#losetup) — losetup -c LOOPDEV: reread file size
- [`lsblk`](#lsblk) — List block devices
- [`lspci`](#lspci) — List all PCI devices
- [`lsusb`](#lsusb) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`mdev`](#mdev) — IF_FEATURE_MDEV_DAEMON(
- [`mesg`](#mesg) — Control write access to your terminal
- [`mkdosfs`](#mkdosfs) — Make FAT filesystem
- [`mke2fs`](#mke2fs) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`mkfs.ext2`](#mkfs.ext2) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`mkfs.minix`](#mkfs.minix) — Make MINIX filesystem
- [`mkfs.reiser`](#mkfs.reiser) — Make ReiserFS V3 filesystem
- [`mkfs.vfat`](#mkfs.vfat) — Make FAT filesystem
- [`mkswap`](#mkswap) — Prepare BLOCKDEV to be used as swap partition
- [`more`](#more) — View FILE (or stdin) one screenful at a time
- [`mount`](#mount) — Mount a filesystem. Filesystem autodetection requires /proc.
- [`mountpoint`](#mountpoint) — Check if DIR is a mountpoint
- [`nologin`](#nologin) — Politely refuse a login
- [`nsenter`](#nsenter) — IF_LONG_OPTS(
- [`pivot_root`](#pivot-root) — NEW_ROOT PUT_OLD
- [`rdate`](#rdate) — Set and print time from HOST using RFC 868
- [`rdev`](#rdev) — Print the device node associated with the filesystem mounted at '/'
- [`readprofile`](#readprofile) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`renice`](#renice) — Change scheduling priority of a running process
- [`rev`](#rev) — Reverse lines of FILE
- [`rtcwake`](#rtcwake) — Enter a system sleep state until specified wakeup time
- [`run-init`](#run-init) — Free initramfs and switch to another root fs:
- [`script`](#script) — Default OUTFILE is 'typescript'
- [`scriptreplay`](#scriptreplay) — TIMINGFILE [TYPESCRIPT [DIVISOR]]
- [`setarch`](#setarch) — PERSONALITY [-R] PROG ARGS
- [`setpriv`](#setpriv) — Run PROG with different privilege settings
- [`setsid`](#setsid) — Run PROG in a new session. PROG will have no controlling terminal
- [`swaplabel`](#swaplabel) — Show or set swap label on BLOCKDEV
- [`swapoff`](#swapoff) — Stop swapping on DEVICE
- [`swapon`](#swapon) — Start swapping on DEVICE
- [`switch_root`](#switch-root) — Free initramfs and switch to another root fs:
- [`taskset`](#taskset) — Set or get CPU affinity
- [`uevent`](#uevent) — uevent runs PROG for every netlink notification.
- [`umount`](#umount) — Unmount filesystems
- [`unshare`](#unshare) — Modify mount propagation in mount namespace
- [`uuidgen`](#uuidgen) — Generate a random UUID
- [`wall`](#wall) — Write content of FILE or stdin to all logged-in users
- [`xxd`](#xxd) — Hex dump FILE (or stdin)

## `acpid`

| | |
|---|---|
| source | `src/util-linux/acpid.c` |
| ownership | stock busybox |
| config | `ACPID` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Listen to ACPI events and spawn specific helpers on event arrival

```
[-df] [-c CONFDIR] [-l LOGFILE] [-a ACTIONFILE] [-M MAPFILE] [-e PROC_EVENT_FILE] [-p PIDFILE]
Listen to ACPI events and spawn specific helpers on event arrival


-d	Log to stderr, not log file (implies -f)
-f	Run in foreground
-c DIR	Config directory [/etc/acpi]
-e FILE	/proc event file [/proc/acpi/event]
-l FILE	Log file [/var/log/acpid.log]
IF_FEATURE_PIDFILE(

-p FILE	Pid file [" CONFIG_PID_FILE_PATH "/acpid.pid]
)

-a FILE	Action file [/etc/acpid.conf]
-M FILE Map file [/etc/acpi.map]
IF_FEATURE_ACPID_COMPAT(

Accept and ignore compatibility options -g -m -s -S -v
)
```

**How it does it.** The implementation is `src/util-linux/acpid.c` (387 lines); it reaches the operating system through poll(2), /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `blkdiscard`

| | |
|---|---|
| source | `src/util-linux/blkdiscard.c` |
| ownership | stock busybox |
| config | `BLKDISCARD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Discard sectors on DEVICE

```
[-o OFS] [-l LEN] [-s] DEVICE
Discard sectors on DEVICE


-o OFS	Byte offset into device
-l LEN	Number of bytes to discard
-s	Perform a secure discard
```

**How it does it.** The implementation is `src/util-linux/blkdiscard.c` (91 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `blkid`

| | |
|---|---|
| source | `src/util-linux/blkid.c` |
| ownership | this fork |
| config | `BLKID` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Print UUIDs of all filesystems

```
[BLOCKDEV]...
Print UUIDs of all filesystems
```

**How it does it.** The implementation is `src/util-linux/blkid.c` (135 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `blockdev`

| | |
|---|---|
| source | `src/util-linux/blockdev.c` |
| ownership | stock busybox |
| config | `BLOCKDEV` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** OPTION BLOCKDEV

```
OPTION BLOCKDEV
	--setro		Set ro
--setrw		Set rw
--getro		Get ro
--getss		Get sector size
--getbsz	Get block size
--setbsz BYTES	Set block size
--getsz		Get device size in 512-byte sectors
```

**How it does it.** The implementation is `src/util-linux/blockdev.c` (213 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `cal`

| | |
|---|---|
| source | `src/util-linux/cal.c` |
| ownership | stock busybox |
| config | `CAL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Display a calendar

```
[-jmy] [[MONTH] YEAR]
Display a calendar


-j	Use julian dates
-m	Week starts on Monday
-y	Display the entire year
```

**How it does it.** The implementation is `src/util-linux/cal.c` (403 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `chrt`

| | |
|---|---|
| source | `src/util-linux/chrt.c` |
| ownership | stock busybox |
| config | `CHRT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Change scheduling priority and class (default RR) for a process

```
-m | [-rfobiR] { -p [PRIO] PID | PRIO PROG ARGS }
Change scheduling priority and class (default RR) for a process


-m	Show min/max priorities
-p	Operate on PID
-r	Set SCHED_RR class
-f	Set SCHED_FIFO class
-o	Set SCHED_OTHER class
-b	Set SCHED_BATCH class
-i	Set SCHED_IDLE class
-R	Set SCHED_RESET_ON_FORK
```

**How it does it.** The implementation is `src/util-linux/chrt.c` (220 lines); it reaches the operating system through fork(2).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (1).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `column`

| | |
|---|---|
| source | `src/util-linux/column.c` |
| ownership | this fork |
| config | `COLUMN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Format lines into columns

```
[-t] [-s SEP] [-o SEP] [FILE]...
Format lines into columns
-t	Build a table: align fields into columns
-s SEP	Input field separator (default: runs of blanks)
-o SEP	Output separator between columns (default: two spaces)
```

**How it does it.** The implementation is `src/util-linux/column.c` (183 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/why-reports-enabled-applets-as-disabled-and-caps-omits-six.md`](../../discoveries/why-reports-enabled-applets-as-disabled-and-caps-omits-six.md), [`docs/gotchas/cross-platform-checks-found-no-in-busybox-grep-a-memset-that.md`](../../gotchas/cross-platform-checks-found-no-in-busybox-grep-a-memset-that.md), [`docs/instructions/every-direct-call-applet-answers-format-json-with-one-schema-1.md`](../../instructions/every-direct-call-applet-answers-format-json-with-one-schema-1.md).

## `dmesg`

| | |
|---|---|
| source | `src/util-linux/dmesg.c` |
| ownership | stock busybox |
| config | `DMESG` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Print or control the kernel ring buffer

```
[-cr] [-n LEVEL] [-s SIZE]
Print or control the kernel ring buffer


-c		Clear ring buffer after printing
-n LEVEL	Set console logging level
-s SIZE		Buffer size
-r		Print raw message buffer
```

**How it does it.** The implementation is `src/util-linux/dmesg.c` (122 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `eject`

| | |
|---|---|
| source | `src/util-linux/eject.c` |
| ownership | stock busybox |
| config | `EJECT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_EJECT_SCSI("[-s] ") "[-t] [-T] [DEVICE]

```
IF_FEATURE_EJECT_SCSI("[-s] ") "[-t] [-T] [DEVICE]
Eject DEVICE or default /dev/cdrom

IF_FEATURE_EJECT_SCSI(

-s	SCSI device
)

-t	Close tray
-T	Open/close tray (toggle)
```

**How it does it.** The implementation is `src/util-linux/eject.c` (152 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fallocate`

| | |
|---|---|
| source | `src/util-linux/fallocate.c` |
| ownership | this fork |
| config | `FALLOCATE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Preallocate space for FILE

```
[-o OFS] -l LEN FILE
Preallocate space for FILE
```

**How it does it.** The implementation is `src/util-linux/fallocate.c` (103 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `sysinfo_compat.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fatattr`

| | |
|---|---|
| source | `src/util-linux/fatattr.c` |
| ownership | this fork |
| config | `FATATTR` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Change file attributes on FAT filesystem

```
[-+rhsvda] FILE...
Change file attributes on FAT filesystem


-	Clear attributes
+	Set attributes
r	Read only
h	Hidden
s	System
v	Volume label
d	Directory
a	Archive
```

**How it does it.** The implementation is `src/util-linux/fatattr.c` (135 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fatlabel`

| | |
|---|---|
| source | `src/util-linux/fatlabel.c` |
| ownership | stock busybox |
| config | `FATLABEL` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** BLOCKDEV [LABEL]

```
BLOCKDEV [LABEL]
Show or set FAT32 label (11 bytes at offset 0x47) on BLOCKDEV
```

**How it does it.** The implementation is `src/util-linux/fatlabel.c` (288 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fbset`

| | |
|---|---|
| source | `src/util-linux/fbset.c` |
| ownership | stock busybox |
| config | `FBSET` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Show and modify frame buffer settings

```
[OPTIONS] [MODE]
Show and modify frame buffer settings
```

**How it does it.** The implementation is `src/util-linux/fbset.c` (577 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fdflush`

| | |
|---|---|
| source | `src/util-linux/freeramdisk.c` |
| ownership | stock busybox |
| config | `FDFLUSH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** DEVICE

```
DEVICE
Force floppy disk drive to detect disk change
```

**How it does it.** The implementation is `src/util-linux/freeramdisk.c` (78 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fdformat`

| | |
|---|---|
| source | `src/util-linux/fdformat.c` |
| ownership | stock busybox |
| config | `FDFORMAT` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Format floppy disk

```
[-n] DEVICE
Format floppy disk


-n	Don't verify after format
```

**How it does it.** The implementation is `src/util-linux/fdformat.c` (146 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fdisk`

| | |
|---|---|
| source | `src/util-linux/fdisk.c` |
| ownership | this fork |
| config | `FDISK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Change partition table

```
[-ul" IF_FEATURE_FDISK_BLKSIZE("s") "] 
[-C CYLINDERS] [-H HEADS] [-S SECTORS] [-b SSZ] [-t PARTTYPE] DISK
Change partition table


-u		Start and End are in cylinders (instead of sectors)
Also enable rounding of sizes to cylinders
-l		Show partition table for each DISK and exit
IF_FEATURE_FDISK_BLKSIZE(

-s		Show size in kb for each DISK and exit
```

**How it does it.** The implementation is `src/util-linux/fdisk.c` (3137 lines); it reaches the operating system through select(2), ioctl(2), sysctlbyname(3), /proc, readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (6), `__APPLE__/darwin` (7), `__FreeBSD__` (7).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/vmstat-on-darwin-and-the-mapping-for-top-mpstat-ifconfig-route.md`](../../discoveries/vmstat-on-darwin-and-the-mapping-for-top-mpstat-ifconfig-route.md), [`docs/gotchas/enabling-a-darwin-applet-in-a-build-config-is-lost-by-build-all.md`](../../gotchas/enabling-a-darwin-applet-in-a-build-config-is-lost-by-build-all.md), [`docs/gotchas/four-traps-a-python-newline-in-c-source-checkout-reverting-the.md`](../../gotchas/four-traps-a-python-newline-in-c-source-checkout-reverting-the.md), [`docs/gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md`](../../gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md), [`docs/gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md`](../../gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md).

## `findfs`

| | |
|---|---|
| source | `src/util-linux/findfs.c` |
| ownership | stock busybox |
| config | `FINDFS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_MAYBE |
| in this build | no |

**What it does.** LABEL=label | UUID=uuid

```
LABEL=label | UUID=uuid
Find filesystem device based on label or UUID
```

**How it does it.** The implementation is `src/util-linux/findfs.c` (59 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `flock`

| | |
|---|---|
| source | `src/util-linux/flock.c` |
| ownership | stock busybox |
| config | `FLOCK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-sxun] FD | { FILE [-c] PROG ARGS }
[Un]lock file descriptor, or lock FILE, run PROG


-s	Shared lock
-x	Exclusive lock (default)
-u	Unlock FD
-n	Fail rather than wait
```

**How it does it.** The implementation is `src/util-linux/flock.c` (119 lines); it reaches the operating system through flock(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md`](../../decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md), [`docs/instructions/adding-a-gnu-long-option-one-table-row-three-traps.md`](../../instructions/adding-a-gnu-long-option-one-table-row-three-traps.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `freeramdisk`

| | |
|---|---|
| source | `src/util-linux/freeramdisk.c` |
| ownership | stock busybox |
| config | `FDFLUSH` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | no |

**What it does.** DEVICE

```
DEVICE
Free all memory used by the specified ramdisk
```

**How it does it.** The implementation is `src/util-linux/freeramdisk.c` (78 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fsck.minix`

| | |
|---|---|
| source | `src/util-linux/fsck_minix.c` |
| ownership | stock busybox |
| config | `FSCK_MINIX` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Check MINIX filesystem

```
[-larvsmf] BLOCKDEV
Check MINIX filesystem


-l	List all filenames
-r	Perform interactive repairs
-a	Perform automatic repairs
-v	Verbose
-s	Output superblock information
-m	Show "mode not cleared" warnings
-f	Force file system check
```

**How it does it.** The implementation is `src/util-linux/fsck_minix.c` (1327 lines); it reaches the operating system through termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fsfreeze`

| | |
|---|---|
| source | `src/util-linux/fsfreeze.c` |
| ownership | stock busybox |
| config | `FSFREEZE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Flush and halt writes to MOUNTPOINT

```
--[un]freeze MOUNTPOINT
Flush and halt writes to MOUNTPOINT
```

**How it does it.** The implementation is `src/util-linux/fsfreeze.c` (52 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `fstrim`

| | |
|---|---|
| source | `src/util-linux/fstrim.c` |
| ownership | stock busybox |
| config | `FSTRIM` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[OPTIONS] MOUNTPOINT
	-o OFFSET	Offset in bytes to discard from
-l LEN		Bytes to discard
-m MIN		Minimum extent length
-v		Print number of discarded bytes
```

**How it does it.** The implementation is `src/util-linux/fstrim.c` (98 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `getopt`

| | |
|---|---|
| source | `src/util-linux/getopt.c` |
| ownership | stock busybox |
| config | `GETOPT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_GETOPT_LONG(

```
[OPTIONS] [--] OPTSTRING PARAMS
IF_FEATURE_GETOPT_LONG(
	-a		Allow long options starting with single -

	-l LOPT[,...]	Long options to recognize

)
	-n PROGNAME	The name under which errors are reported
-o OPTSTRING	Short options to recognize
-q		No error messages on unrecognized options
-Q		No normal output
-s SHELL	Set shell quoting conventions
-T		Version test (exits with 4)
-u		Don't quote output
IF_FEATURE_GETOPT_LONG( /* example uses -l, needs FEATURE_GETOPT_LONG */



Example:
O=`getopt -l bb: -- ab:c:: "$@"` || exit 1
eval set -- "$O"
while true; do
case "$1" in
-a)	echo A; shift;;
-b|--bb) echo "B:'$2'"; shift 2;;
-c)	case "$2" in
")	echo C; shift 2;;
*)	echo "C:'$2'"; shift 2;;
esac;;
--)	shift; break;;
*)	echo Error; exit 1;;
esac
done
)
```

**How it does it.** The implementation is `src/util-linux/getopt.c` (417 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `4`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md`](../../gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md), [`docs/gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md`](../../gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md), [`docs/instructions/adding-a-gnu-long-option-one-table-row-three-traps.md`](../../instructions/adding-a-gnu-long-option-one-table-row-three-traps.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `hd`

| | |
|---|---|
| source | `src/util-linux/hexdump.c` |
| ownership | this fork |
| config | `HEXDUMP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0019-hexdump-error-diagnostics.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** FILE...

```
FILE...
hd is an alias for hexdump -C
```

**How it does it.** The implementation is `src/util-linux/hexdump.c` (164 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `dump.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/instructions/xxd-the-advertised-surface-is-byte-exact-s-at-exactly-eof-used.md`](../../instructions/xxd-the-advertised-surface-is-byte-exact-s-at-exactly-eof-used.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/small-helpers.md`](../../reference/components/small-helpers.md). Links the same components as `hexdump`, `xxd`.

## `hexdump`

| | |
|---|---|
| source | `src/util-linux/hexdump.c` |
| ownership | this fork |
| config | `HEXDUMP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0019-hexdump-error-diagnostics.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Display FILEs (or stdin) in a user specified format

```
[-bcdoxCv] [-e FMT] [-f FMT_FILE] [-n LEN] [-s OFS] [FILE]...
Display FILEs (or stdin) in a user specified format


-b		1-byte octal display
-c		1-byte character display
-d		2-byte decimal display
-o		2-byte octal display
-x		2-byte hex display
-C		hex+ASCII 16 bytes per line
-v		Show all (no dup folding)
-e FORMAT_STR	Example: '16/1 "%02x|""\
'
-f FORMAT_FILE
```

**How it does it.** The implementation is `src/util-linux/hexdump.c` (164 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `dump.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/instructions/xxd-the-advertised-surface-is-byte-exact-s-at-exactly-eof-used.md`](../../instructions/xxd-the-advertised-surface-is-byte-exact-s-at-exactly-eof-used.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/small-helpers.md`](../../reference/components/small-helpers.md). Links the same components as `hd`, `xxd`.

## `hwclock`

| | |
|---|---|
| source | `src/util-linux/hwclock.c` |
| ownership | this fork |
| config | `HWCLOCK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Show or set hardware clock (RTC)

```
[-ul] [-f DEV] [-s|-w|--systz|--param-get PARAM|--param-set PARAM=VAL]
Show or set hardware clock (RTC)


-f DEV	Use this device (e.g. /dev/rtc2)
-u	Assume RTC is kept in UTC
-l	Assume RTC is kept in local time
(if neither is given, read from "ADJTIME_PATH")
```

**How it does it.** The implementation is `src/util-linux/hwclock.c` (542 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (4), `__linux__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `ionice`

| | |
|---|---|
| source | `src/util-linux/ionice.c` |
| ownership | stock busybox |
| config | `IONICE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Change I/O priority and class

```
[-c 1-3] [-n 0-7] [-t] { -p PID | PROG ARGS }
Change I/O priority and class


-c N	Class. 1:realtime 2:best-effort 3:idle
-n N	Priority
-t	Ignore errors
```

**How it does it.** The implementation is `src/util-linux/ionice.c` (118 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `ipcrm`

| | |
|---|---|
| source | `src/util-linux/ipcrm.c` |
| ownership | stock busybox |
| config | `IPCRM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Upper-case options MQS remove an object by shmkey value.

```
[-MQS key] [-mqs id]
Upper-case options MQS remove an object by shmkey value.

Lower-case options remove an object by shmid value.


-mM	Remove memory segment after last detach
-qQ	Remove message queue
-sS	Remove semaphore
```

**How it does it.** The implementation is `src/util-linux/ipcrm.c` (230 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `ipcs`

| | |
|---|---|
| source | `src/util-linux/ipcs.c` |
| ownership | stock busybox |
| config | `IPCS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Resource specification:

```
[[-smq] -i SHMID] | [[-asmq] [-tcplu]]
	-i ID	Show specific resource
Resource specification:
-m	Shared memory segments
-q	Message queues
-s	Semaphore arrays
-a	All (default)
Output format:
-t	Time
-c	Creator
-p	Pid
-l	Limits
-u	Summary
```

**How it does it.** The implementation is `src/util-linux/ipcs.c` (637 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `last`

| | |
|---|---|
| source | `src/util-linux/last.c` |
| ownership | stock busybox |
| config | `LAST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** "IF_FEATURE_LAST_FANCY("[-HW] [-f FILE]")

```
"IF_FEATURE_LAST_FANCY("[-HW] [-f FILE]")


Show listing of the last users that logged into the system
IF_FEATURE_LAST_FANCY( 
```

**How it does it.** The implementation is `src/util-linux/last.c` (166 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `linux32`

| | |
|---|---|
| source | `src/util-linux/setarch.c` |
| ownership | stock busybox |
| config | `SETARCH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/util-linux/setarch.c` (102 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `linux64`

| | |
|---|---|
| source | `src/util-linux/setarch.c` |
| ownership | stock busybox |
| config | `SETARCH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/util-linux/setarch.c` (102 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `losetup`

| | |
|---|---|
| source | `src/util-linux/losetup.c` |
| ownership | stock busybox |
| config | `LOSETUP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** losetup -c LOOPDEV: reread file size

```
[-rP] [-o OFS] {-f|LOOPDEV} FILE: associate loop devices

	losetup -c LOOPDEV: reread file size

	losetup -d LOOPDEV: disassociate

	losetup -a|LOOPDEV: show status

	losetup -f: show next free loop device
	-o OFS	Start OFS bytes into FILE
-P	Scan for partitions
-r	Read-only
-f	Show/use next free loop device
```

**How it does it.** The implementation is `src/util-linux/losetup.c` (195 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `lsblk`

| | |
|---|---|
| source | `src/util-linux/lsblk.c` |
| ownership | this fork |
| config | `LSBLK` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** List block devices

```
[BLOCKDEV]...
List block devices
```

**How it does it.** The implementation is `src/util-linux/lsblk.c` (593 lines); it reaches the operating system through ioctl(2), CoreFoundation, sysctlbyname(3), /proc, openat(2), readdir(3).

Shared components: `darwin_lazy.h`. Platform conditionals: `_WIN32` (4), `__APPLE__/darwin` (8), `__FreeBSD__` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `32`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/ip-on-darwin-one-kconfig-gate-plus-getifaddrs-and-net-rt-dump.md`](../../discoveries/ip-on-darwin-one-kconfig-gate-plus-getifaddrs-and-net-rt-dump.md), [`docs/discoveries/lsblk-on-darwin-iokit-iomedia-plus-the-existing-getmntinfo-layer.md`](../../discoveries/lsblk-on-darwin-iokit-iomedia-plus-the-existing-getmntinfo-layer.md), [`docs/discoveries/vmstat-on-darwin-and-the-mapping-for-top-mpstat-ifconfig-route.md`](../../discoveries/vmstat-on-darwin-and-the-mapping-for-top-mpstat-ifconfig-route.md), [`docs/instructions/darwin-lazy-dlopen-of-iokit-needs-cfstr-gone-and-string-literal.md`](../../instructions/darwin-lazy-dlopen-of-iokit-needs-cfstr-gone-and-string-literal.md).

## `lspci`

| | |
|---|---|
| source | `src/util-linux/lspci.c` |
| ownership | this fork |
| config | `LSPCI` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** List all PCI devices

```
[-mk]
List all PCI devices
-m	Parsable output
-k	Show driver
```

**How it does it.** The implementation is `src/util-linux/lspci.c` (227 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md`](../../instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `lsusb`

| | |
|---|---|
| source | `src/util-linux/lsusb.c` |
| ownership | stock busybox |
| config | `LSUSB` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/util-linux/lsusb.c` (113 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md`](../../instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md), [`docs/instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md`](../../instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md), [`docs/instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md`](../../instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md).

## `mdev`

| | |
|---|---|
| source | `src/util-linux/mdev.c` |
| ownership | stock busybox |
| config | `MDEV` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | no |

**What it does.** IF_FEATURE_MDEV_DAEMON(

```
[-vS] " IF_FEATURE_MDEV_DAEMON("{ ") "[-s]" IF_FEATURE_MDEV_DAEMON(" | [-df] }")


	-v	Verbose

	-S	Log to syslog too

	-s	Scan /sys and populate /dev

IF_FEATURE_MDEV_DAEMON(
	-d	Daemon, listen on netlink

	-f	Run in foreground

)


Bare mdev is a kernel hotplug helper. To activate it:

	echo /sbin/mdev >/proc/sys/kernel/hotplug

IF_FEATURE_MDEV_CONF(


It uses /etc/mdev.conf with lines

	[-][ENV=regex;]...DEVNAME UID:GID PERM
IF_FEATURE_MDEV_RENAME(" [>|=PATH]|[!]")
IF_FEATURE_MDEV_EXEC(" [@|$|*PROG]")


where DEVNAME is device name regex, @major,minor[-minor2], or

environment variable regex. A common use of the latter is

to load modules for hotplugged devices:

	$MODALIAS=.* 0:0 660 @modprobe "$MODALIAS
)


If /dev/mdev.seq file exists, mdev will wait for its value

to match $SEQNUM variable. This prevents plug/unplug races.

To activate this feature, create empty /dev/mdev.seq at boot.



If /dev/mdev.log file exists, debug log will be appended to it.
```

**How it does it.** The implementation is `src/util-linux/mdev.c` (1312 lines); it reaches the operating system through regcomp(3), /proc, kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mesg`

| | |
|---|---|
| source | `src/util-linux/mesg.c` |
| ownership | stock busybox |
| config | `MESG` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Control write access to your terminal

```
[y|n]
Control write access to your terminal

	y	Allow write access to your terminal

	n	Disallow write access to your terminal
```

**How it does it.** The implementation is `src/util-linux/mesg.c` (80 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mkdosfs`

| | |
|---|---|
| source | `src/util-linux/mkfs_vfat.c` |
| ownership | stock busybox |
| config | `MKDOSFS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Make FAT filesystem

```
[-Cv] [-n LABEL] [-F12|16|32] [-b NUM] [-R NUM] [-S SECTSIZE] [-s SECTCLUST] FILE|BLOCKDEV [KBYTES]
Make FAT filesystem
```

**How it does it.** The implementation is `src/util-linux/mkfs_vfat.c` (913 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mke2fs`

| | |
|---|---|
| source | `src/util-linux/mkfs_ext2.c` |
| ownership | stock busybox |
| config | `MKE2FS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-Fn] 
	-b BLK_SIZE	Block size, bytes
```

**How it does it.** The implementation is `src/util-linux/mkfs_ext2.c` (701 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mkfs.ext2`

| | |
|---|---|
| source | `src/util-linux/mkfs_ext2.c` |
| ownership | stock busybox |
| config | `MKE2FS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-Fn] 
	-b BLK_SIZE	Block size, bytes
```

**How it does it.** The implementation is `src/util-linux/mkfs_ext2.c` (701 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mkfs.minix`

| | |
|---|---|
| source | `src/util-linux/mkfs_minix.c` |
| ownership | stock busybox |
| config | `MKFS_MINIX` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh` |
| in this build | no |

**What it does.** Make MINIX filesystem

```
[-c | -l FILE] [-nXX] [-iXX] BLOCKDEV [KBYTES]
Make MINIX filesystem


-c		Check device for bad blocks
-n [14|30]	Maximum length of filenames
-i INODES	Number of inodes for the filesystem
-l FILE		Read bad blocks list from FILE
-v		Make version 2 filesystem
```

**How it does it.** The implementation is `src/util-linux/mkfs_minix.c` (714 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mkfs.reiser`

| | |
|---|---|
| source | `src/util-linux/mkfs_reiser.c` |
| ownership | stock busybox |
| config | `MKFS_REISER` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Make ReiserFS V3 filesystem

```
[-f] [-l LABEL] BLOCKDEV [4K-BLOCKS]
Make ReiserFS V3 filesystem


-f	Force
-l LBL	Volume label
```

**How it does it.** The implementation is `src/util-linux/mkfs_reiser.c` (371 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mkfs.vfat`

| | |
|---|---|
| source | `src/util-linux/mkfs_vfat.c` |
| ownership | stock busybox |
| config | `MKDOSFS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh` |
| in this build | no |

**What it does.** Make FAT filesystem

```
[-Cv] [-n LABEL] [-F12|16|32] [-b NUM] [-R NUM] [-S SECTSIZE] [-s SECTCLUST] FILE|BLOCKDEV [KBYTES]
Make FAT filesystem
```

**How it does it.** The implementation is `src/util-linux/mkfs_vfat.c` (913 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mkswap`

| | |
|---|---|
| source | `src/util-linux/mkswap.c` |
| ownership | stock busybox |
| config | `MKSWAP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | no |

**What it does.** Prepare BLOCKDEV to be used as swap partition

```
[-L LBL] BLOCKDEV [KBYTES]
Prepare BLOCKDEV to be used as swap partition


-L LBL	Label
```

**How it does it.** The implementation is `src/util-linux/mkswap.c` (168 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `more`

| | |
|---|---|
| source | `src/util-linux/more.c` |
| ownership | stock busybox |
| config | `MORE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-pty-interactive.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** View FILE (or stdin) one screenful at a time

```
[FILE]...
View FILE (or stdin) one screenful at a time
```

**How it does it.** The implementation is `src/util-linux/more.c` (224 lines); it reaches the operating system through termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `mount`

| | |
|---|---|
| source | `src/util-linux/mount.c` |
| ownership | this fork |
| config | `MOUNT` |
| install dir | `BB_DIR_BIN`, IF_DESKTOP(BB_SUID_MAYBE |
| fork patches | `0004-agent-ergonomics.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Mount a filesystem. Filesystem autodetection requires /proc.

```
[OPTIONS] [-o OPT] DEVICE NODE
Mount a filesystem. Filesystem autodetection requires /proc.


-a		Mount all filesystems in fstab
IF_FEATURE_MOUNT_FAKE(
IF_FEATURE_MTAB_SUPPORT(

-f		Update /etc/mtab, but don't mount
)
IF_NOT_FEATURE_MTAB_SUPPORT(

-f		Dry run
)
)
IF_FEATURE_MOUNT_HELPERS(

-i		Don't run mount helper
)
IF_FEATURE_MTAB_SUPPORT(

-n		Don't update /etc/mtab
)
IF_FEATURE_MOUNT_VERBOSE(

-v		Verbose
)
```

**How it does it.** The implementation is `src/util-linux/mount.c` (2692 lines); it reaches the operating system through fork(2), /proc.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2), `__APPLE__/darwin` (5), `__FreeBSD__` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsblk-on-darwin-iokit-iomedia-plus-the-existing-getmntinfo-layer.md`](../../discoveries/lsblk-on-darwin-iokit-iomedia-plus-the-existing-getmntinfo-layer.md).

## `mountpoint`

| | |
|---|---|
| source | `src/util-linux/mountpoint.c` |
| ownership | stock busybox |
| config | `MOUNTPOINT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Check if DIR is a mountpoint

```
[-q] { [-dn] DIR | -x DEVICE }
Check if DIR is a mountpoint


-q	Quiet
-d	Print major:minor of the filesystem
-n	Print device name of the filesystem
```

**How it does it.** The implementation is `src/util-linux/mountpoint.c` (105 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `nologin`

| | |
|---|---|
| source | `src/util-linux/nologin.c` |
| ownership | stock busybox |
| config | `NOLOGIN` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Politely refuse a login

```
Politely refuse a login
```

**How it does it.** The implementation is `src/util-linux/nologin.c` (27 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/instructions/reference-docs-generated-verified-and-gated.md`](../../instructions/reference-docs-generated-verified-and-gated.md), [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `nsenter`

| | |
|---|---|
| source | `src/util-linux/nsenter.c` |
| ownership | stock busybox |
| config | `NSENTER` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_LONG_OPTS(

```
[OPTIONS] [PROG ARGS]
-t PID		Target process to get namespaces from
-m[FILE]	Enter mount namespace
-u[FILE]	Enter UTS namespace (hostname etc)
-i[FILE]	Enter System V IPC namespace
-n[FILE]	Enter network namespace
-p[FILE]	Enter pid namespace
-U[FILE]	Enter user namespace
-S UID		Set uid in entered namespace
-G GID		Set gid in entered namespace
IF_LONG_OPTS(

--preserve-credentials	Don't touch uids or gids
)

-r[DIR]		Set root directory
-w[DIR]		Set working directory
-F		Don't fork before exec'ing PROG
```

**How it does it.** The implementation is `src/util-linux/nsenter.c` (274 lines); it reaches the operating system through vfork(2), fork(2), /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `pivot_root`

| | |
|---|---|
| source | `src/util-linux/pivot_root.c` |
| ownership | stock busybox |
| config | `PIVOT_ROOT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** NEW_ROOT PUT_OLD

```
NEW_ROOT PUT_OLD
Move the current root file system to PUT_OLD and make NEW_ROOT

the new root file system
```

**How it does it.** The implementation is `src/util-linux/pivot_root.c` (51 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/bb-box.md`](../../reference/components/bb-box.md), [`docs/reference/concepts/platform-matrix.md`](../../reference/concepts/platform-matrix.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `rdate`

| | |
|---|---|
| source | `src/util-linux/rdate.c` |
| ownership | stock busybox |
| config | `RDATE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Set and print time from HOST using RFC 868

```
[-s/-p] HOST
Set and print time from HOST using RFC 868


-s	Only set system time
-p	Only print time
```

**How it does it.** The implementation is `src/util-linux/rdate.c` (110 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `rdev`

| | |
|---|---|
| source | `src/util-linux/rdev.c` |
| ownership | stock busybox |
| config | `RDEV` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Print the device node associated with the filesystem mounted at '/'

```
Print the device node associated with the filesystem mounted at '/'
```

**How it does it.** The implementation is `src/util-linux/rdev.c` (41 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `readprofile`

| | |
|---|---|
| source | `src/util-linux/readprofile.c` |
| ownership | stock busybox |
| config | `READPROFILE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[OPTIONS]
	-m MAPFILE	(Default: /boot/System.map)
-p PROFILE	(Default: /proc/profile)
-M NUM		Set the profiling multiplier to NUM
-i		Print only info about the sampling step
-v		Verbose
-a		Print all symbols, even if count is 0
-b		Print individual histogram-bin counts
-s		Print individual counters within functions
-r		Reset all the counters (root only)
-n		Disable byte order auto-detection
```

**How it does it.** The implementation is `src/util-linux/readprofile.c` (273 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `renice`

| | |
|---|---|
| source | `src/util-linux/renice.c` |
| ownership | stock busybox |
| config | `RENICE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Change scheduling priority of a running process

```
[-n] PRIORITY [[-p|g|u] ID...]...
Change scheduling priority of a running process


-n	Add PRIORITY to current nice value
Without -n, nice value is set to PRIORITY
-p	Process ids (default)
-g	Process group ids
-u	Process user names
```

**How it does it.** The implementation is `src/util-linux/renice.c` (140 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `rev`

| | |
|---|---|
| source | `src/util-linux/rev.c` |
| ownership | stock busybox |
| config | `REV` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Reverse lines of FILE

```
[FILE]...
Reverse lines of FILE
```

**How it does it.** The implementation is `src/util-linux/rev.c` (121 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `rtcwake`

| | |
|---|---|
| source | `src/util-linux/rtcwake.c` |
| ownership | stock busybox |
| config | `RTCWAKE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Enter a system sleep state until specified wakeup time

```
[-a | -l | -u] [-d DEV] [-m MODE] [-s SEC | -t TIME]
Enter a system sleep state until specified wakeup time


-a	Read clock mode from "ADJTIME_PATH" (default)
-l	Clock is set to local time
-u	Clock is set to UTC time
-d DEV	Specify the RTC device
-m MODE	Set sleep state (default: standby)
-s SEC	Set timeout in SEC seconds from now
-t TIME	Set timeout to TIME seconds from epoch
```

**How it does it.** The implementation is `src/util-linux/rtcwake.c` (233 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `run-init`

| | |
|---|---|
| source | `src/util-linux/switch_root.c` |
| ownership | stock busybox |
| config | `SWITCH_ROOT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Free initramfs and switch to another root fs:

```
[-d CAP,CAP...] [-n] [-c CONSOLE_DEV] NEW_ROOT NEW_INIT [ARGS]
Free initramfs and switch to another root fs:

chroot to NEW_ROOT, delete all in /, move NEW_ROOT to /,

execute NEW_INIT. PID must be 1. NEW_ROOT must be a mountpoint.


-c DEV	Reopen stdio to DEV after switch
-d CAPS	Drop capabilities
-n	Dry run
```

**How it does it.** The implementation is `src/util-linux/switch_root.c` (376 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `script`

| | |
|---|---|
| source | `src/util-linux/script.c` |
| ownership | this fork |
| config | `SCRIPT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-pty-interactive.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Default OUTFILE is 'typescript'

```
[-afq] [-t[FILE]] [-c PROG] [OUTFILE]
Default OUTFILE is 'typescript'
-a	Append output
-c PROG	Run PROG, not shell
```

**How it does it.** The implementation is `src/util-linux/script.c` (297 lines); it reaches the operating system through vfork(2), fork(2), exec(2), poll(2), ioctl(2), waitpid(2), termios(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/prek-golang-envs-and-bd-git-sync-complete-the-family.md`](../../architecture/prek-golang-envs-and-bd-git-sync-complete-the-family.md), [`docs/architecture/prek-try-repo-runs-hooks-completing-the-command-set.md`](../../architecture/prek-try-repo-runs-hooks-completing-the-command-set.md), [`docs/decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md`](../../decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md), [`docs/gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md`](../../gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `scriptreplay`

| | |
|---|---|
| source | `src/util-linux/scriptreplay.c` |
| ownership | stock busybox |
| config | `SCRIPTREPLAY` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-pty-interactive.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** TIMINGFILE [TYPESCRIPT [DIVISOR]]

```
TIMINGFILE [TYPESCRIPT [DIVISOR]]
Play back typescripts, using timing information
```

**How it does it.** The implementation is `src/util-linux/scriptreplay.c` (56 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `setarch`

| | |
|---|---|
| source | `src/util-linux/setarch.c` |
| ownership | stock busybox |
| config | `SETARCH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** PERSONALITY [-R] PROG ARGS

```
PERSONALITY [-R] PROG ARGS
PERSONALITY may be:
"	linux32	Set 32bit uname emulation
"	linux64	Set 64bit uname emulation
"	-R	Disable address space randomization
```

**How it does it.** The implementation is `src/util-linux/setarch.c` (102 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `setpriv`

| | |
|---|---|
| source | `src/util-linux/setpriv.c` |
| ownership | stock busybox |
| config | `SETPRIV` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | no |

**What it does.** Run PROG with different privilege settings

```
[OPTIONS] PROG ARGS
Run PROG with different privilege settings

IF_FEATURE_SETPRIV_DUMP(

-d,--dump		Show current capabilities
)

--nnp,--no-new-privs	Ignore setuid/setgid bits and file capabilities
IF_FEATURE_SETPRIV_CAPABILITIES(

--inh-caps CAP,CAP	Set inheritable capabilities
--ambient-caps CAP,CAP	Set ambient capabilities
)
```

**How it does it.** The implementation is `src/util-linux/setpriv.c` (380 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `setsid`

| | |
|---|---|
| source | `src/util-linux/setsid.c` |
| ownership | this fork |
| config | `SETSID` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Run PROG in a new session. PROG will have no controlling terminal

```
[-c] PROG ARGS
Run PROG in a new session. PROG will have no controlling terminal

and will not be affected by keyboard signals (^C etc).


-c	Set controlling terminal to stdin
```

**How it does it.** The implementation is `src/util-linux/setsid.c` (92 lines); it reaches the operating system through ioctl(2), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/timeout-exits-128-plus-signal-not-124.md`](../../gotchas/timeout-exits-128-plus-signal-not-124.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `swaplabel`

| | |
|---|---|
| source | `src/util-linux/swaplabel.c` |
| ownership | stock busybox |
| config | `SWAPLABEL` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Show or set swap label on BLOCKDEV

```
[-L LBL] BLOCKDEV
Show or set swap label on BLOCKDEV


-L LBL	Label
```

**How it does it.** The implementation is `src/util-linux/swaplabel.c` (82 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `swapoff`

| | |
|---|---|
| source | `src/util-linux/swaponoff.c` |
| ownership | stock busybox |
| config | `SWAPON` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | no |

**What it does.** Stop swapping on DEVICE

```
[-a] [DEVICE]
Stop swapping on DEVICE


-a	Stop swapping on all swap devices
```

**How it does it.** The implementation is `src/util-linux/swaponoff.c` (345 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `swapon`

| | |
|---|---|
| source | `src/util-linux/swaponoff.c` |
| ownership | stock busybox |
| config | `SWAPON` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | no |

**What it does.** Start swapping on DEVICE

```
[-a] [-e]" IF_FEATURE_SWAPON_DISCARD(" [-d[POL]]") IF_FEATURE_SWAPON_PRI(" [-p PRI]") " [DEVICE]
Start swapping on DEVICE


-a	Start swapping on all swap devices
IF_FEATURE_SWAPON_DISCARD(

-d[POL]	Discard blocks at swapon (POL=once),
as freed (POL=pages), or both (POL omitted)
)

-e	Silently skip devices that do not exist
IF_FEATURE_SWAPON_PRI(

-p PRI	Set swap device priority
)
```

**How it does it.** The implementation is `src/util-linux/swaponoff.c` (345 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `switch_root`

| | |
|---|---|
| source | `src/util-linux/switch_root.c` |
| ownership | stock busybox |
| config | `SWITCH_ROOT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Free initramfs and switch to another root fs:

```
[-c CONSOLE_DEV] NEW_ROOT NEW_INIT [ARGS]
Free initramfs and switch to another root fs:

chroot to NEW_ROOT, delete all in /, move NEW_ROOT to /,

execute NEW_INIT. PID must be 1. NEW_ROOT must be a mountpoint.


-c DEV	Reopen stdio to DEV after switch
```

**How it does it.** The implementation is `src/util-linux/switch_root.c` (376 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `taskset`

| | |
|---|---|
| source | `src/util-linux/taskset.c` |
| ownership | stock busybox |
| config | `TASKSET` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Set or get CPU affinity

```
[-ap] [HEXMASK"IF_FEATURE_TASKSET_CPULIST(" | -c LIST")"] { PID | PROG ARGS }
Set or get CPU affinity


-p	Operate on PID
-a	Operate on all threads
-c	Affinity is a list, not mask
```

**How it does it.** The implementation is `src/util-linux/taskset.c` (345 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `uevent`

| | |
|---|---|
| source | `src/util-linux/uevent.c` |
| ownership | stock busybox |
| config | `UEVENT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** uevent runs PROG for every netlink notification.

```
[PROG ARGS]
uevent runs PROG for every netlink notification.
"PROG's environment contains data passed from the kernel.
"Typical usage (daemon for dynamic device node creation):
"	# uevent mdev & mdev -s
```

**How it does it.** The implementation is `src/util-linux/uevent.c` (123 lines); it reaches the operating system through mmap(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `umount`

| | |
|---|---|
| source | `src/util-linux/umount.c` |
| ownership | this fork |
| config | `UMOUNT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Unmount filesystems

```
[-rlf"IF_FEATURE_MTAB_SUPPORT("m")"d"IF_FEATURE_UMOUNT_ALL("a")"] [-t FSTYPE] FILESYSTEM|DIRECTORY
Unmount filesystems

IF_FEATURE_UMOUNT_ALL(

-a	Unmount all filesystems" IF_FEATURE_MTAB_SUPPORT(" in /etc/mtab")
)
IF_FEATURE_MTAB_SUPPORT(

-n	Don't erase /etc/mtab entries
)

-r	Remount devices read-only if mount is busy
-l	Lazy umount (detach filesystem)
-f	Force umount (i.e., unreachable NFS server)
-d	Free loop device if it has been used
-t FSTYPE[,...]	Unmount only these filesystem type(s)
```

**How it does it.** The implementation is `src/util-linux/umount.c` (343 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2), `__APPLE__/darwin` (5), `__FreeBSD__` (5).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/mount-and-umount-on-darwin-listing-works-because-libbb-already.md`](../../discoveries/mount-and-umount-on-darwin-listing-works-because-libbb-already.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md`](../../instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `unshare`

| | |
|---|---|
| source | `src/util-linux/unshare.c` |
| ownership | stock busybox |
| config | `UNSHARE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Modify mount propagation in mount namespace

```
[OPTIONS] [PROG ARGS]
-m,--mount[=FILE]	Unshare mount namespace
-u,--uts[=FILE]		Unshare UTS namespace (hostname etc.)
-i,--ipc[=FILE]		Unshare System V IPC namespace
-n,--net[=FILE]		Unshare network namespace
-p,--pid[=FILE]		Unshare PID namespace
-U,--user[=FILE]	Unshare user namespace
-f			Fork before execing PROG
-r			Map current user to root (implies -U)
--mount-proc[=DIR]	Mount /proc filesystem first (implies -m)
--propagation slave|shared|private|unchanged
Modify mount propagation in mount namespace
--setgroups allow|deny	Control the setgroups syscall in user namespaces
```

**How it does it.** The implementation is `src/util-linux/unshare.c` (384 lines); it reaches the operating system through vfork(2), fork(2), /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `uuidgen`

| | |
|---|---|
| source | `src/util-linux/uuidgen.c` |
| ownership | stock busybox |
| config | `UUIDGEN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Generate a random UUID

```
Generate a random UUID
```

**How it does it.** The implementation is `src/util-linux/uuidgen.c` (56 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `wall`

| | |
|---|---|
| source | `src/util-linux/wall.c` |
| ownership | stock busybox |
| config | `WALL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_REQUIRE |
| in this build | no |

**What it does.** Write content of FILE or stdin to all logged-in users

```
[FILE]
Write content of FILE or stdin to all logged-in users
```

**How it does it.** The implementation is `src/util-linux/wall.c` (62 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/util-linux.md`](../../reference/families/util-linux.md).

## `xxd`

| | |
|---|---|
| source | `src/util-linux/hexdump_xxd.c` |
| ownership | this fork |
| config | `XXD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0028-xxd-uppercase-seek-outfile.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/bt.sh`, `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Hex dump FILE (or stdin)

```
[-riu] [-ps] [-g N] [-c N] [-l LEN] [-s OFS] [-o OFS] [FILE [OUTFILE]]
Hex dump FILE (or stdin)


-g N		Bytes per group (default 2)
-c N		Bytes per line (default:16, -ps:30, -i:12)
-u		Use upper case hex letters
-ps		Show only hex bytes (-c 0: output as one line)
-i		C include file style
```

**How it does it.** The implementation is `src/util-linux/hexdump_xxd.c` (491 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `dump.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md`](../../discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md). Links the same components as `hd`, `hexdump`.
