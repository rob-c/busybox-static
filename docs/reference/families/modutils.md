---
title: "modutils — 6 applets"
kind: "architecture"
summary: "6 applets from src/modutils, each with what it does, how it does it and why."
tags: [modutils, applets, reference]
---


# modutils — 6 applets

`6` applet name(s) below, `0` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`depmod`](#depmod) — Generate modules.dep, alias, and symbols files
- [`insmod`](#insmod) — IF_FEATURE_2_4_MODULES("[-fkvqLx] MODULE")
- [`lsmod`](#lsmod) — List loaded kernel modules
- [`modinfo`](#modinfo) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`modprobe`](#modprobe) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`rmmod`](#rmmod) — MODULE...

## `depmod`

| | |
|---|---|
| source | `src/modutils/depmod.c` |
| ownership | stock busybox |
| config | `DEPMOD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Generate modules.dep, alias, and symbols files

```
[-n] [-b BASE] [VERSION] [MODFILES]...
Generate modules.dep, alias, and symbols files
-b BASE	Use BASE/lib/modules/VERSION
-n	Dry run: print files to stdout
#endif
```

**How it does it.** The implementation is `src/modutils/depmod.c` (266 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/modutils.md`](../../reference/families/modutils.md).

## `insmod`

| | |
|---|---|
| source | `src/modutils/insmod.c` |
| ownership | stock busybox |
| config | `INSMOD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_2_4_MODULES("[-fkvqLx] MODULE")

```
IF_FEATURE_2_4_MODULES("[-fkvqLx] MODULE")
IF_NOT_FEATURE_2_4_MODULES("FILE")
IF_FEATURE_CMDLINE_MODULE_OPTIONS(" [SYMBOL=VALUE]...")


Load kernel module
IF_FEATURE_2_4_MODULES( 
-f	Force module to load into the wrong kernel version
-k	Make module autoclean-able
-v	Verbose
-q	Quiet
-L	Lock: prevent simultaneous loads
IF_FEATURE_INSMOD_LOAD_MAP(

-m	Output load map to stdout
)

-x	Don't export externs
)
#endif
```

**How it does it.** The implementation is `src/modutils/insmod.c` (75 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/modutils.md`](../../reference/families/modutils.md).

## `lsmod`

| | |
|---|---|
| source | `src/modutils/lsmod.c` |
| ownership | stock busybox |
| config | `LSMOD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** List loaded kernel modules

```
List loaded kernel modules
#endif
```

**How it does it.** The implementation is `src/modutils/lsmod.c` (133 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/modutils.md`](../../reference/families/modutils.md).

## `modinfo`

| | |
|---|---|
| source | `src/modutils/modinfo.c` |
| ownership | stock busybox |
| config | `MODINFO` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-adlpn0] [-F keyword] MODULE
	-a		Shortcut for '-F author'
-d		Shortcut for '-F description'
-l		Shortcut for '-F license'
-p		Shortcut for '-F parm'
```

**How it does it.** The implementation is `src/modutils/modinfo.c` (185 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/modutils.md`](../../reference/families/modutils.md).

## `modprobe`

| | |
|---|---|
| source | `src/modutils/modprobe-small.c` |
| ownership | stock busybox |
| config | `—` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-rq] MODULE" IF_FEATURE_CMDLINE_MODULE_OPTIONS(" [SYMBOL=VALUE]...")


	-r	Remove MODULE
-q	Quiet
```

**How it does it.** The implementation is `src/modutils/modprobe-small.c` (1056 lines); it reaches the operating system through /proc, CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/modutils.md`](../../reference/families/modutils.md).

## `rmmod`

| | |
|---|---|
| source | `src/modutils/modprobe-small.c` |
| ownership | stock busybox |
| config | `—` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** MODULE...

```
MODULE...
Unload kernel modules
```

**How it does it.** The implementation is `src/modutils/modprobe-small.c` (1056 lines); it reaches the operating system through /proc, CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/modutils.md`](../../reference/families/modutils.md).
