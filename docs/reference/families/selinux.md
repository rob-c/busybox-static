---
title: "selinux — 12 applets"
kind: "architecture"
summary: "12 applets from src/selinux, each with what it does, how it does it and why."
tags: [selinux, applets, reference]
---


# selinux — 12 applets

`12` applet name(s) below, `0` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`chcon`](#chcon) — chcon [-chfRv] [-u USER] [-r ROLE] [-l RANGE] [-t TYPE] FILE...
- [`getenforce`](#getenforce) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`getsebool`](#getsebool) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`load_policy`](#load-policy) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`matchpathcon`](#matchpathcon) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`restorecon`](#restorecon) — Reset security contexts of files in pathname
- [`runcon`](#runcon) — runcon CONTEXT PROG ARGS
- [`selinuxenabled`](#selinuxenabled) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`sestatus`](#sestatus) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`setenforce`](#setenforce) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`setfiles`](#setfiles) — IF_FEATURE_SETFILES_CHECK_OPTION(
- [`setsebool`](#setsebool) — boolean value

## `chcon`

| | |
|---|---|
| source | `src/selinux/chcon.c` |
| ownership | stock busybox |
| config | `CHCON` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** chcon [-chfRv] [-u USER] [-r ROLE] [-l RANGE] [-t TYPE] FILE...

```
[-chfRv] CONTEXT FILE...
chcon [-chfRv] [-u USER] [-r ROLE] [-l RANGE] [-t TYPE] FILE...
IF_LONG_OPTS(

chcon [-chfRv] --reference=RFILE FILE...
)


Change the security context of FILEs to CONTEXT


-v	Verbose
-c	Report changes made
-h	Affect symlinks instead of their targets
-f	Suppress most error messages
IF_LONG_OPTS(

--reference RFILE Use RFILE's group instead of using a CONTEXT value
)

-u USER	Set user/role/type/range in the target security context
-r ROLE
-t TYPE
-l RANGE
-R	Recurse
```

**How it does it.** The implementation is `src/selinux/chcon.c` (212 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `getenforce`

| | |
|---|---|
| source | `src/selinux/getenforce.c` |
| ownership | stock busybox |
| config | `GETENFORCE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/selinux/getenforce.c` (48 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `getsebool`

| | |
|---|---|
| source | `src/selinux/getsebool.c` |
| ownership | stock busybox |
| config | `GETSEBOOL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
-a or getsebool boolean...
	-a	Show all selinux booleans
```

**How it does it.** The implementation is `src/selinux/getsebool.c` (82 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `load_policy`

| | |
|---|---|
| source | `src/selinux/load_policy.c` |
| ownership | stock busybox |
| config | `LOAD_POLICY` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/selinux/load_policy.c` (38 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `matchpathcon`

| | |
|---|---|
| source | `src/selinux/matchpathcon.c` |
| ownership | stock busybox |
| config | `MATCHPATHCON` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-n] [-N] [-f file_contexts_file] [-p prefix] [-V]
	-n	Don't display path
-N	Don't use translations
-f	Use alternate file_context file
-p	Use prefix to speed translations
-V	Verify file context on disk matches defaults
```

**How it does it.** The implementation is `src/selinux/matchpathcon.c` (112 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `restorecon`

| | |
|---|---|
| source | `src/selinux/setfiles.c` |
| ownership | stock busybox |
| config | `SETFILES` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Reset security contexts of files in pathname

```
[-iFnRv] [-e EXCLUDEDIR]... [-o FILE] [-f FILE]
Reset security contexts of files in pathname


-i	Ignore files that don't exist
-f FILE	File with list of files to process
-e DIR	Directory to exclude
-R,-r	Recurse
-n	Don't change any file labels
-o FILE	Save list of files with incorrect context
-v	Verbose
-vv	Show changed labels
-F	Force reset of context to match file_context
for customizable files, or the user section,
if it has changed
```

**How it does it.** The implementation is `src/selinux/setfiles.c` (721 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `runcon`

| | |
|---|---|
| source | `src/selinux/runcon.c` |
| ownership | stock busybox |
| config | `RUNCON` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** runcon CONTEXT PROG ARGS

```
[-c] [-u USER] [-r ROLE] [-t TYPE] [-l RANGE] PROG ARGS

runcon CONTEXT PROG ARGS
Run PROG in a different security context


CONTEXT		Complete security context


-c	Compute process transition context before modifying
-t TYPE	Type (for same role as parent)
-u USER	User identity
-r ROLE	Role
-l RNG	Levelrange
```

**How it does it.** The implementation is `src/selinux/runcon.c` (161 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `selinuxenabled`

| | |
|---|---|
| source | `src/selinux/selinuxenabled.c` |
| ownership | stock busybox |
| config | `SELINUXENABLED` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/selinux/selinuxenabled.c` (30 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `sestatus`

| | |
|---|---|
| source | `src/selinux/sestatus.c` |
| ownership | stock busybox |
| config | `SESTATUS` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-vb]
	-v	Verbose
-b	Display current state of booleans
```

**How it does it.** The implementation is `src/selinux/sestatus.c` (220 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `setenforce`

| | |
|---|---|
| source | `src/selinux/setenforce.c` |
| ownership | stock busybox |
| config | `SETENFORCE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[Enforcing | Permissive | 1 | 0]
```

**How it does it.** The implementation is `src/selinux/setenforce.c` (57 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `setfiles`

| | |
|---|---|
| source | `src/selinux/setfiles.c` |
| ownership | stock busybox |
| config | `SETFILES` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_SETFILES_CHECK_OPTION(

```
[-dnpqsvW] [-e DIR]... [-o FILE] [-r alt_root_path]
IF_FEATURE_SETFILES_CHECK_OPTION(
 [-c policyfile] spec_file
)
 pathname
Reset file contexts under pathname according to spec_file

IF_FEATURE_SETFILES_CHECK_OPTION(

-c FILE	Check the validity of the contexts against the specified binary policy
)

-d	Show which specification matched each file
-l	Log changes in file labels to syslog
```

**How it does it.** The implementation is `src/selinux/setfiles.c` (721 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).

## `setsebool`

| | |
|---|---|
| source | `src/selinux/setsebool.c` |
| ownership | stock busybox |
| config | `SETSEBOOL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** boolean value

```
boolean value
Change boolean setting
```

**How it does it.** The implementation is `src/selinux/setsebool.c` (52 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/selinux.md`](../../reference/families/selinux.md).
