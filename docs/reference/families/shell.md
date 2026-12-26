---
title: "shell — 5 applets"
kind: "architecture"
summary: "5 applets from src/shell, each with what it does, how it does it and why."
tags: [shell, applets, reference]
---


# shell — 5 applets

`5` applet name(s) below, `5` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`ash`](#ash) — Unix shell interpreter
- [`bash`](#bash) — Unix shell interpreter
- [`cttyhack`](#cttyhack) — Give PROG a controlling tty if possible.
- [`hush`](#hush) — Unix shell interpreter
- [`sh`](#sh) — Unix shell interpreter

## `ash`

| | |
|---|---|
| source | `src/shell/ash.c` |
| ownership | this fork |
| config | `SHELL_ASH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0055-ash-self-exec-nofork.patch`, `0056-ash-ev-exit-self-exec-and-sed-early-exit.patch`, `0079-ash-regex-rematch-arrays-mapfile.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/agent-ops.sh`, `tests/cov-pty-interactive.sh` |
| in this build | yes |

**What it does.** Unix shell interpreter

```
[-il] [-|+Cabefmnuvx] [-|+o OPT]... [-c 'SCRIPT' [ARG0 ARGS] | FILE ARGS | -s ARGS]
Unix shell interpreter
Agent options (also under the 'sh' name; dispatched through 'run'):

	--timeout SECS	Kill the shell's children after SECS (exit 3 on timeout)

	--format text|json	JSON run envelope on stdout (budget object included)

	--max-bytes N	Output budget the same way 'run --max-bytes' applies it

	--capture-limit N	Byte cap kept from the child (excess dropped, counted)

	--timestamps	Timestamp every output line (offsets since start)

	--stamp-ns	Nanosecond-resolution timestamps

	--pty	Give the shell a controlling terminal (raw or split)

	--pty-size CxR	Pty size in COLSxROWS

	--brief WHICH	Keep only a brief (head|tail) of the output
```

**How it does it.** The implementation is `src/shell/ash.c` (17235 lines); it reaches the operating system through posix_spawn(3), vfork(2), fork(2), pipe(2), poll(2), ioctl(2), /proc, fcntl(2), readdir(3), waitpid(2), setpgid(2), kill(2), termios(3), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (5), `__FreeBSD__` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `127`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/lua-api-registry.md`](../../architecture/lua-api-registry.md), [`docs/architecture/watchdog-process-kills-the-guest-when-busybox-is-killed.md`](../../architecture/watchdog-process-kills-the-guest-when-busybox-is-killed.md), [`docs/discoveries/for-shrinking-a-string-set-aggregation-beats-token-minimization.md`](../../discoveries/for-shrinking-a-string-set-aggregation-beats-token-minimization.md), [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md).

## `bash`

| | |
|---|---|
| source | `src/shell/ash.c` |
| ownership | this fork |
| config | `SHELL_ASH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0055-ash-self-exec-nofork.patch`, `0056-ash-ev-exit-self-exec-and-sed-early-exit.patch`, `0079-ash-regex-rematch-arrays-mapfile.patch`, `0138-four-platform-test-parity.patch` |
| in this build | yes |

**What it does.** Unix shell interpreter

```
[-il] [-|+Cabefmnuvx] [-|+o OPT]... [-c 'SCRIPT' [ARG0 ARGS] | FILE ARGS | -s ARGS]
Unix shell interpreter
Agent options (also under the 'sh' name; dispatched through 'run'):

	--timeout SECS	Kill the shell's children after SECS (exit 3 on timeout)

	--format text|json	JSON run envelope on stdout (budget object included)

	--max-bytes N	Output budget the same way 'run --max-bytes' applies it

	--capture-limit N	Byte cap kept from the child (excess dropped, counted)

	--timestamps	Timestamp every output line (offsets since start)

	--stamp-ns	Nanosecond-resolution timestamps

	--pty	Give the shell a controlling terminal (raw or split)

	--pty-size CxR	Pty size in COLSxROWS

	--brief WHICH	Keep only a brief (head|tail) of the output
```

**How it does it.** The implementation is `src/shell/ash.c` (17235 lines); it reaches the operating system through posix_spawn(3), vfork(2), fork(2), pipe(2), poll(2), ioctl(2), /proc, fcntl(2), readdir(3), waitpid(2), setpgid(2), kill(2), termios(3), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (5), `__FreeBSD__` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `127`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/syntax-check-exact-engines-with-grammar-fallback.md`](../../architecture/syntax-check-exact-engines-with-grammar-fallback.md), [`docs/decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md`](../../decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md), [`docs/discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md`](../../discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md), [`docs/gotchas/a-zero-argument-call-to-a-bash-function-defined-in-an-if-block.md`](../../gotchas/a-zero-argument-call-to-a-bash-function-defined-in-an-if-block.md), [`docs/gotchas/bench-docker-guest-measure-a-b-in-one-container-or-the-numbers.md`](../../gotchas/bench-docker-guest-measure-a-b-in-one-container-or-the-numbers.md), [`docs/gotchas/default-y-does-not-build-an-applet-here-build-sh-s-extra-config.md`](../../gotchas/default-y-does-not-build-an-applet-here-build-sh-s-extra-config.md).

## `cttyhack`

| | |
|---|---|
| source | `src/shell/cttyhack.c` |
| ownership | this fork |
| config | `CTTYHACK` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch` |
| in this build | yes |

**What it does.** Give PROG a controlling tty if possible.

```
[PROG ARGS]
Give PROG a controlling tty if possible.
Example for /etc/inittab (for busybox init):
::respawn:/bin/cttyhack /bin/sh
Giving controlling tty to shell running with PID 1:
$ exec cttyhack sh
Starting interactive shell from boot shell script:
setsid cttyhack sh
```

**How it does it.** The implementation is `src/shell/cttyhack.c` (193 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (2), `__APPLE__/darwin` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md`](../../gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/arch-reports-aarch64-on-darwin-the-usage-text-is-cached.md`](../../instructions/arch-reports-aarch64-on-darwin-the-usage-text-is-cached.md), [`docs/instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md`](../../instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md).

## `hush`

| | |
|---|---|
| source | `src/shell/hush.c` |
| ownership | this fork |
| config | `HUSH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0055-ash-self-exec-nofork.patch`, `0126-win32-single-binary-support.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-shell-builtins.sh` |
| in this build | yes |

**What it does.** Unix shell interpreter

```
[-enxl] [-c 'SCRIPT' [ARG0 ARGS] | FILE ARGS | -s ARGS]
Unix shell interpreter
```

**How it does it.** The implementation is `src/shell/hush.c` (13492 lines); it reaches the operating system through vfork(2), fork(2), exec(2), pipe2(2), pipe(2), poll(2), ioctl(2), /proc, fcntl(2), waitpid(2), setpgid(2), kill(2), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (12), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/discoveries/0-9-0-halves-pis-per-bash-call-wrapper-cost-against-0-8-2.md`](../../discoveries/0-9-0-halves-pis-per-bash-call-wrapper-cost-against-0-8-2.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md`](../../discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md).

## `sh`

| | |
|---|---|
| source | `src/shell/ash.c` |
| ownership | this fork |
| config | `SHELL_ASH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0055-ash-self-exec-nofork.patch`, `0056-ash-ev-exit-self-exec-and-sed-early-exit.patch`, `0079-ash-regex-rematch-arrays-mapfile.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/agent-ops-sweep.sh`, `tests/agent-ops.sh`, `tests/ash-nofork.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-dirs-small-90b.sh`, `tests/cov-net-90.sh`, `tests/cov-net-90b.sh`, `tests/cov-shell-builtins.sh`, `tests/cov-shell-lineedit.sh`, `tests/cov-tls-net.sh`, `tests/cov-util-linux-procps.sh`, `tests/cov-wave3-surgical.sh` |
| in this build | yes |

**What it does.** Unix shell interpreter

```
[-il] [-|+Cabefmnuvx] [-|+o OPT]... [-c 'SCRIPT' [ARG0 ARGS] | FILE ARGS | -s ARGS]
Unix shell interpreter
Agent options (also under the 'sh' name; dispatched through 'run'):

	--timeout SECS	Kill the shell's children after SECS (exit 3 on timeout)

	--format text|json	JSON run envelope on stdout (budget object included)

	--max-bytes N	Output budget the same way 'run --max-bytes' applies it

	--capture-limit N	Byte cap kept from the child (excess dropped, counted)

	--timestamps	Timestamp every output line (offsets since start)

	--stamp-ns	Nanosecond-resolution timestamps

	--pty	Give the shell a controlling terminal (raw or split)

	--pty-size CxR	Pty size in COLSxROWS

	--brief WHICH	Keep only a brief (head|tail) of the output
```

**How it does it.** The implementation is `src/shell/ash.c` (17235 lines); it reaches the operating system through posix_spawn(3), vfork(2), fork(2), pipe(2), poll(2), ioctl(2), /proc, fcntl(2), readdir(3), waitpid(2), setpgid(2), kill(2), termios(3), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (5), `__FreeBSD__` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `127`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bd-event-log-and-prek-init-with-syntax-hook.md`](../../architecture/bd-event-log-and-prek-init-with-syntax-hook.md), [`docs/architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md`](../../architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md).
