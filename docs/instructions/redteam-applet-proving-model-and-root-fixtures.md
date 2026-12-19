---
title: "`redteam` reports only what it can prove, and `--root DIR` makes it testable"
kind: "instruction"
summary: "When changing the redteam applet, keep the OPEN/CONFIRMED/PROVEN/REFUTED model, keep content parsers independent of writability checks, and test through `--root` fixtures plus a link named `busybox` (argv[0] dispatch)."
tags: [redteam, applet, security, testing, fixtures, argv0]
created: "2026-12-18T03:21:56.344Z"
updated: "2026-12-18T03:21:56.344Z"
---
`redteam` (patch 0154, `src/miscutils/redteam.c`) is a posture engine whose output is only credible because every finding carries the state of its evidence: `OPEN` (matched a signature), `CONFIRMED` (the misconfiguration was read back a second way), `PROVEN` (the harmless half of the payload ran and the privileged result was observed), or `REFUTED` (it looked real, verification said no). Keep that distinction when editing it; downgrading a `REFUTED` finding to nothing hides that the check ran.

## What "proven" means here

`-p` runs the payload's first step only: a SUID shell asked to `echo RT_UID=$(id -u)`, chunks of `/etc/shadow` piped through `head -c 1` so the read happens with the *binary's* euid, `open(O_WRONLY)` on a writable config that is closed again, a `connect(2)` to a container socket followed by `GET /version`, `PING` to a redis port. Nothing persists, nothing is written outside the process's own workdir, and `--prove` inside a `--root` image is limited to things that are local even then (unix sockets) — the kernel, `PATH`, group set and metadata service belong to the live host, so those modules return early under `--root`.

```mermaid
flowchart LR
    A["module match"] --> B["OPEN<br/>signature matched"]
    B --> C["CONFIRMED<br/>read back / parsed second way"]
    C --> D["PROVEN<br/>payload half ran, result observed"]
    B --> E["REFUTED<br/>verification said no"]
    C --> F["chains<br/>plan built from CONFIRMED+"]
    D --> F
```

## Three traps that already bit this applet

- **A writable file must not stop its own parse.** `/etc/crontab` writable is a finding *and* the same file still needs parsing for `root /opt/x.sh` targets; the same bug pattern appeared for systemd `.service` files and launchd plists. Keep the writability check and the content parse as independent `if`s, not `if/else if`.
- **launchd: only `Program` and `ProgramArguments` are executables.** A first version scanned every `<string>` in the plist and reported `StandardOutPath` log files under `/tmp` as root-executed binaries — a false CRIT on a stock macOS agent.
- **Socket permissions are decided by `connect(2)`, not by mode bits.** `root:docker 0660` is reachable for a docker-group member; the mode-only test missed it. Try the connect when `-p` is given, and treat mode bits as a weaker fallback.

## Testing it

`tests/redteam.sh` builds a fixture tree and points the engine at it with `--root`, so assertions do not depend on how the host is configured. Two things to remember when running it:

- busybox dispatches on `argv[0]`, so a copy named `rt` or a bind-mounted `/bb` answers `applet not found`; the suite therefore links the binary to `$FIX/bin/busybox` and always invokes that.
- run it on both platforms: `bash tests/redteam.sh dist/darwin-arm64/bin/busybox` and, for Linux, the same script inside a container with the linux-arm64 binary mounted read-only (`docker run --rm --user 1000:1000 -v ... busybox-static:alma9 bash /t.sh /bb`). Darwin has no `security.capability` xattr and no `/proc`, so the `caps`/`kernel`/`mounts` paths only get exercised on the Linux run.
