---
title: "klibc-utils — 2 applets"
kind: "architecture"
summary: "2 applets from src/klibc-utils, each with what it does, how it does it and why."
tags: [klibc-utils, applets, reference]
---


# klibc-utils — 2 applets

`2` applet name(s) below, `0` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`nuke`](#nuke) — DIR...
- [`resume`](#resume) — BLOCKDEV [OFFSET]

## `nuke`

| | |
|---|---|
| source | `src/klibc-utils/nuke.c` |
| ownership | stock busybox |
| config | `NUKE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** DIR...

```
DIR...
Remove DIRs
```

**How it does it.** The implementation is `src/klibc-utils/nuke.c` (46 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/klibc-utils.md`](../../reference/families/klibc-utils.md).

## `resume`

| | |
|---|---|
| source | `src/klibc-utils/resume.c` |
| ownership | stock busybox |
| config | `RESUME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** BLOCKDEV [OFFSET]

```
BLOCKDEV [OFFSET]
"Restore system state from 'suspend-to-disk' data in BLOCKDEV
```

**How it does it.** The implementation is `src/klibc-utils/resume.c` (122 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/klibc-utils.md`](../../reference/families/klibc-utils.md).
