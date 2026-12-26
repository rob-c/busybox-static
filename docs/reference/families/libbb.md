---
title: "libbb — 2 applets"
kind: "architecture"
summary: "2 applets from src/libbb, each with what it does, how it does it and why."
tags: [libbb, applets, reference]
---


# libbb — 2 applets

`2` applet name(s) below, `1` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`busybox`](#busybox) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`unit`](#unit) — Run the unit-test suite

## `busybox`

| | |
|---|---|
| source | `src/libbb/appletlib.c` |
| ownership | this fork |
| config | `—` |
| install dir | `BB_DIR_BIN`, BB_SUID_MAYBE |
| fork patches | `0004-agent-ergonomics.patch`, `0006-agent-ops-core.patch`, `0023-idle-deadline-counts-cpu.patch`, `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0075-git-applet-and-lua-bindings.patch`, `0078-curl-and-duckdb-applets.patch`, `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0113-dial-catch-connect-back-terminal.patch`, `0124-multi-libc-glibc-musl-caps-and-nslookup.patch`, `0126-win32-single-binary-support.patch`, `0128-minimal-ssh-2-client.patch`, `0141-fetch-file-transfer.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0176-global-rgb-truecolor-all-tools.patch`, `0184-multicast-debug-craft-and-service-suite.patch` |
| tests | `tests/arp.sh`, `tests/bench-fetch-vs-rsync.sh`, `tests/cov-appletlib-cli.sh`, `tests/cov-embedded-net-sys.sh`, `tests/cov-networking.sh`, `tests/fetch-openssh-parallel.sh`, `tests/fetch-ssh-reliable.sh`, `tests/git-cross-platform.sh`, `tests/parity-bd.sh`, `tests/parity-gh.sh`, `tests/parity-prek.sh`, `tests/rgb-all-tools.sh` |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/libbb/appletlib.c` (1752 lines); it reaches the operating system through mmap(2), /proc.

Shared components: `error_ids.h`. Platform conditionals: `_WIN32` (2), `__linux__` (1), `__APPLE__/darwin` (3), `__FreeBSD__` (2). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `127`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bd-interop-with-a-beads-jsonl-export.md`](../../architecture/bd-interop-with-a-beads-jsonl-export.md), [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md`](../../architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md).

## `unit`

| | |
|---|---|
| source | `src/libbb/bbunit.c` |
| ownership | stock busybox |
| config | `—` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Run the unit-test suite

```
Run the unit-test suite
```

**How it does it.** The implementation is `src/libbb/bbunit.c` (65 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/libbb.md`](../../reference/families/libbb.md).
