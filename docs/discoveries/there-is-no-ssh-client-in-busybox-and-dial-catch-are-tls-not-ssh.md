---
title: "There is no SSH client in BusyBox, and dial/catch are TLS, not SSH"
kind: "discovery"
summary: "`busybox --list | grep -Ei 'ssh|scp|sftp'` prints nothing — no SSH client exists here; use the system ssh or Dropbear, and do not call dial/catch SSH."
tags: [ssh, dial, catch, tls, applets, inventory]
created: "2026-12-12T22:06:24.881Z"
updated: "2026-12-12T22:06:24.881Z"
---
This build ships **no SSH client** — no `ssh`, `scp` or `sftp` applet, no applet source, no `Config.in` entry, and no patch in `patches/` that adds one. Upstream BusyBox has never shipped an SSH client either; Dropbear is the separate project for that. Verify on any checkout with `busybox --list | grep -Ei 'ssh|scp|sftp'`, which prints nothing, and `rg -l 'ssh_main|CONFIG_SSH' src/`, which finds nothing.

## What exists instead, and what each is honestly worth

| need | in this build | status |
| --- | --- | --- |
| encrypted remote shell | `dial` + `catch` (TLS connect-back pair) | works: `tests/dial-catch.sh` 13/13; live loopback shows `session up: TLSv1.2 TLS-ECDHE-PSK-WITH-CHACHA20-POLY1305-SHA256` and a real PTY |
| TLS client for HTTPS | `ssl_client` (vendored Mbed TLS 3.6.3) | present |
| plaintext remote shell | `telnet`, `nc` | present, **unencrypted** |
| file transfer | `wget`, `ftpget`/`ftpput`, `tftp` | present |
| `git` over `ssh://` | the `git` applet | **delegates**: `src/miscutils/git_net.c:4` — "*GIT_SSH_EXEC (system ssh)*" |

So `docker run … busybox ssh host` cannot work; use the host's `/usr/bin/ssh` or Dropbear. Do not describe `dial`/`catch` as SSH — they are TLS-PSK/mTLS with one outbound connection, no inbound port on the target.

```mermaid
flowchart LR
  A["need a remote shell"] --> B{"encrypted?"}
  B -->|no| C["telnet / nc (plaintext)"]
  B -->|yes, SSH protocol| D["NOT in busybox: use /usr/bin/ssh or dropbear"]
  B -->|yes, TLS connect-back| E["dial (payload) -> catch (operator)"]
```
