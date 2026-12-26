---
title: "init — the first process and boot"
kind: "architecture"
summary: "Boot-time questions are the ones nobody can reproduce later, so the tools have to record rather than print."
tags: [init, applets, reference]
---


# init — the first process and boot

**Why the family exists.** Boot-time questions are the ones nobody can reproduce later, so the tools have to record rather than print.

**How they are built.** `bootchartd` samples `/proc` into a file while the boot proceeds; the applets here write to a path they were given rather than a timestamps-only console.

`6` applet name(s) below, `1` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`bootchartd`](#bootchartd) — start [PROG ARGS]|stop|init
- [`halt`](#halt) — Halt the system
- [`init`](#init) — Init is the first process started during boot. It never exits.
- [`linuxrc`](#linuxrc) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`poweroff`](#poweroff) — Halt and shut off power
- [`reboot`](#reboot) — Reboot the system

## `bootchartd`

| | |
|---|---|
| source | `src/init/bootchartd.c` |
| ownership | this fork |
| config | `BOOTCHARTD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch` |
| tests | `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** start [PROG ARGS]|stop|init

```
start [PROG ARGS]|stop|init
Create /var/log/bootchart.tgz with boot chart data


start: start background logging; with PROG, run PROG, then kill logging with USR1
stop: send USR1 to all bootchartd processes
init: start background logging; stop when getty/xdm is seen (for init scripts)
Under PID 1: as init, then exec $bootchart_init, /init, /sbin/init
```

**How it does it.** The implementation is `src/init/bootchartd.c` (478 lines); it reaches the operating system through vfork(2), fork(2), exec(2), /proc, readdir(3), waitpid(2), kill(2).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (5).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/init.md`](../../reference/families/init.md).

## `halt`

| | |
|---|---|
| source | `src/init/halt.c` |
| ownership | stock busybox |
| config | `HALT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Halt the system

```
[-d DELAY] [-nf"IF_FEATURE_WTMP("w")"]
Halt the system


-d SEC	Delay interval
-n	Do not sync
-f	Force (don't go through init)
IF_FEATURE_WTMP(

-w	Only write a wtmp record
)
```

**How it does it.** The implementation is `src/init/halt.c` (249 lines); it reaches the operating system through exec(2), /proc, kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/init.md`](../../reference/families/init.md).

## `init`

| | |
|---|---|
| source | `src/init/init.c` |
| ownership | stock busybox |
| config | `INIT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Init is the first process started during boot. It never exits.

```
Init is the first process started during boot. It never exits.
IF_FEATURE_USE_INITTAB(

"It (re)spawns children according to /etc/inittab.
"Signals:
"HUP: reload /etc/inittab
)
IF_NOT_FEATURE_USE_INITTAB(

"This version of init doesn't use /etc/inittab,
"has fixed set of processed to run.
"Signals:
)

"TSTP: stop respawning until CONT
"QUIT: re-exec another init
"USR1/TERM/USR2/INT: run halt/reboot/poweroff/Ctrl-Alt-Del script
```

**How it does it.** The implementation is `src/init/init.c` (1378 lines); it reaches the operating system through vfork(2), fork(2), exec(2), ioctl(2), /proc, fcntl(2), waitpid(2), kill(2), termios(3), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (2), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md).

## `linuxrc`

| | |
|---|---|
| source | `src/init/init.c` |
| ownership | stock busybox |
| config | `INIT` |
| install dir | `BB_DIR_ROOT`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/init/init.c` (1378 lines); it reaches the operating system through vfork(2), fork(2), exec(2), ioctl(2), /proc, fcntl(2), waitpid(2), kill(2), termios(3), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (2), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/gotchas/the-streams-sweep-hangs-at-linuxrc-on-linux.md`](../../gotchas/the-streams-sweep-hangs-at-linuxrc-on-linux.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/init.md`](../../reference/families/init.md).

## `poweroff`

| | |
|---|---|
| source | `src/init/halt.c` |
| ownership | stock busybox |
| config | `HALT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Halt and shut off power

```
[-d DELAY] [-nf]
Halt and shut off power


-d SEC	Delay interval
-n	Do not sync
-f	Force (don't go through init)
```

**How it does it.** The implementation is `src/init/halt.c` (249 lines); it reaches the operating system through exec(2), /proc, kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/init.md`](../../reference/families/init.md).

## `reboot`

| | |
|---|---|
| source | `src/init/halt.c` |
| ownership | stock busybox |
| config | `HALT` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Reboot the system

```
[-d DELAY] [-nf]
Reboot the system


-d SEC	Delay interval
-n	Do not sync
-f	Force (don't go through init)
```

**How it does it.** The implementation is `src/init/halt.c` (249 lines); it reaches the operating system through exec(2), /proc, kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/init.md`](../../reference/families/init.md).
