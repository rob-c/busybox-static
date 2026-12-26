---
title: "console-tools — 16 applets"
kind: "architecture"
summary: "16 applets from src/console-tools, each with what it does, how it does it and why."
tags: [console-tools, applets, reference]
---


# console-tools — 16 applets

`16` applet name(s) below, `0` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`chvt`](#chvt) — N
- [`clear`](#clear) — Clear screen
- [`deallocvt`](#deallocvt) — Deallocate unused virtual terminal /dev/ttyN
- [`dumpkmap`](#dumpkmap) — > keymap
- [`fgconsole`](#fgconsole) — Get active console
- [`kbd_mode`](#kbd-mode) — Report or set VT console keyboard mode
- [`loadfont`](#loadfont) — < font
- [`loadkmap`](#loadkmap) — < keymap
- [`openvt`](#openvt) — Start PROG on a new virtual terminal
- [`reset`](#reset) — Reset terminal (ESC codes) and termios (signals, buffering, echo)
- [`resize`](#resize) — Resize the screen
- [`setconsole`](#setconsole) — Make writes to /dev/console appear on DEVICE (default: /dev/tty).
- [`setfont`](#setfont) — Load a console font
- [`setkeycodes`](#setkeycodes) — { SCANCODE KEYCODE }...
- [`setlogcons`](#setlogcons) — Pin kernel output to VT console N. Default:0 (do not pin)
- [`showkey`](#showkey) — Show keys pressed

## `chvt`

| | |
|---|---|
| source | `src/console-tools/chvt.c` |
| ownership | stock busybox |
| config | `CHVT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** N

```
N
Change the foreground virtual terminal to /dev/ttyN
```

**How it does it.** The implementation is `src/console-tools/chvt.c` (33 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `clear`

| | |
|---|---|
| source | `src/console-tools/clear.c` |
| ownership | stock busybox |
| config | `CLEAR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Clear screen

```
Clear screen
```

**How it does it.** The implementation is `src/console-tools/clear.c` (33 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `deallocvt`

| | |
|---|---|
| source | `src/console-tools/deallocvt.c` |
| ownership | stock busybox |
| config | `DEALLOCVT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Deallocate unused virtual terminal /dev/ttyN

```
[N]
Deallocate unused virtual terminal /dev/ttyN
```

**How it does it.** The implementation is `src/console-tools/deallocvt.c` (45 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `dumpkmap`

| | |
|---|---|
| source | `src/console-tools/dumpkmap.c` |
| ownership | stock busybox |
| config | `DUMPKMAP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** > keymap

```
> keymap
Print a binary keyboard translation table to stdout
```

**How it does it.** The implementation is `src/console-tools/dumpkmap.c` (88 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `fgconsole`

| | |
|---|---|
| source | `src/console-tools/fgconsole.c` |
| ownership | stock busybox |
| config | `FGCONSOLE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Get active console

```
Get active console
```

**How it does it.** The implementation is `src/console-tools/fgconsole.c` (44 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `kbd_mode`

| | |
|---|---|
| source | `src/console-tools/kbd_mode.c` |
| ownership | stock busybox |
| config | `KBD_MODE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Report or set VT console keyboard mode

```
[-a|k|s|u] [-C TTY]
Report or set VT console keyboard mode


-a	Default (ASCII)
-k	Medium-raw (keycode)
-s	Raw (scancode)
-u	Unicode (utf-8)
-C TTY	Affect TTY
```

**How it does it.** The implementation is `src/console-tools/kbd_mode.c` (94 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `loadfont`

| | |
|---|---|
| source | `src/console-tools/loadfont.c` |
| ownership | stock busybox |
| config | `LOADFONT` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** < font

```
< font
Load a console font from stdin
```

**How it does it.** The implementation is `src/console-tools/loadfont.c` (533 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `loadkmap`

| | |
|---|---|
| source | `src/console-tools/loadkmap.c` |
| ownership | stock busybox |
| config | `LOADKMAP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** < keymap

```
< keymap
Load a binary keyboard translation table from stdin
```

**How it does it.** The implementation is `src/console-tools/loadkmap.c` (102 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `openvt`

| | |
|---|---|
| source | `src/console-tools/openvt.c` |
| ownership | stock busybox |
| config | `OPENVT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Start PROG on a new virtual terminal

```
[-c N] [-sw] [PROG ARGS]
Start PROG on a new virtual terminal


-c N	Use specified VT
-s	Switch to the VT
```

**How it does it.** The implementation is `src/console-tools/openvt.c` (198 lines); it reaches the operating system through vfork(2), fork(2), ioctl(2), waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `reset`

| | |
|---|---|
| source | `src/console-tools/reset.c` |
| ownership | stock busybox |
| config | `RESET` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Reset terminal (ESC codes) and termios (signals, buffering, echo)

```
Reset terminal (ESC codes) and termios (signals, buffering, echo)
```

**How it does it.** The implementation is `src/console-tools/reset.c` (65 lines); it reaches the operating system through exec(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bt-one-model-three-backends-and-what-each-layer-refuses-to-claim.md`](../../architecture/bt-one-model-three-backends-and-what-each-layer-refuses-to-claim.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `resize`

| | |
|---|---|
| source | `src/console-tools/resize.c` |
| ownership | stock busybox |
| config | `RESIZE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Resize the screen

```
Resize the screen
```

**How it does it.** The implementation is `src/console-tools/resize.c` (115 lines); it reaches the operating system through ioctl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `setconsole`

| | |
|---|---|
| source | `src/console-tools/setconsole.c` |
| ownership | stock busybox |
| config | `SETCONSOLE` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Make writes to /dev/console appear on DEVICE (default: /dev/tty).

```
[-r] [DEVICE]
Make writes to /dev/console appear on DEVICE (default: /dev/tty).
"Does not redirect kernel log output or reads from /dev/console.
"	-r	Reset: writes to /dev/console go to kernel log tty(s)
```

**How it does it.** The implementation is `src/console-tools/setconsole.c` (64 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `setfont`

| | |
|---|---|
| source | `src/console-tools/loadfont.c` |
| ownership | stock busybox |
| config | `LOADFONT` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Load a console font

```
[-m MAPFILE] [-C TTY] FILE
Load a console font


-m MAPFILE	Load console screen map
-C TTY		Affect TTY instead of /dev/tty
```

**How it does it.** The implementation is `src/console-tools/loadfont.c` (533 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `setkeycodes`

| | |
|---|---|
| source | `src/console-tools/setkeycodes.c` |
| ownership | stock busybox |
| config | `SETKEYCODES` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** { SCANCODE KEYCODE }...

```
{ SCANCODE KEYCODE }...
Modify kernel's scancode-to-keycode map,

allowing unusual keyboards to generate usable keycodes.

SCANCODE is either xx or e0xx (hexadecimal), KEYCODE is decimal.
```

**How it does it.** The implementation is `src/console-tools/setkeycodes.c` (70 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `setlogcons`

| | |
|---|---|
| source | `src/console-tools/setlogcons.c` |
| ownership | stock busybox |
| config | `SETLOGCONS` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Pin kernel output to VT console N. Default:0 (do not pin)

```
[N]
Pin kernel output to VT console N. Default:0 (do not pin)
```

**How it does it.** The implementation is `src/console-tools/setlogcons.c` (65 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).

## `showkey`

| | |
|---|---|
| source | `src/console-tools/showkey.c` |
| ownership | stock busybox |
| config | `SHOWKEY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Show keys pressed

```
[-a | -k | -s]
Show keys pressed


-a	Display decimal/octal/hex values of the keys
-k	Display interpreted keycodes (default)
-s	Display raw scan-codes
```

**How it does it.** The implementation is `src/console-tools/showkey.c` (158 lines); it reaches the operating system through ioctl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/console-tools.md`](../../reference/families/console-tools.md).
