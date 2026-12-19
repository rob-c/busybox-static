---
title: "No applet may spawn a helper by bare name, or fetch what its argv does not show"
kind: "rule"
summary: "Never `posix_spawnp`/`execvp` a helper such as `busybox` from inside an applet: gron did, so a repo-local `./busybox` on PATH ran, and the URL fetch it performed was invisible on the command line."
tags: [gron, path-hijack, applet, exec, ssrf]
created: "2026-12-17T17:29:50.659Z"
updated: "2026-12-17T17:29:50.659Z"
---
An applet in this binary must never resolve a helper by bare name, and must never do network I/O that its own command line does not show. `gron` broke both rules in four lines: for an `http(s)://` argument it called `posix_spawnp("busybox", "http", "get", url)` with the caller's `environ`, fetching the URL silently and executing whatever `busybox` came first on `$PATH`.

## What it looked like

`busybox gron https://example.com/data.json` reads as a local JSON flattening step. It performed an outbound GET, and it ran a planted `./busybox` when the working directory was on `PATH`:

```sh
mkdir hostile && printf '#!/bin/sh\necho PLANTED_BUSYBOX_RAN\n' > hostile/busybox
chmod +x hostile/busybox
PATH=$PWD/hostile:$PATH busybox gron http://127.0.0.1:1/x.json   # -> PLANTED_BUSYBOX_RAN
```

```mermaid
sequenceDiagram
  participant U as caller argv
  participant G as gron
  participant P as PATH lookup
  participant N as network
  U->>G: gron http://host/x.json
  G->>P: posix_spawnp("busybox", http get URL)
  P-->>G: first busybox on PATH (may be a repo-local ./busybox)
  G->>N: outbound GET the argv never showed
  Note over G,N: fixed: refuse the URL, name the visible pipeline instead
```

`bat` had already been fixed for the same shape (its `--diff` shelled out to a PATH `git`, patch 0083); `gron` was missed because the call is a `posix_spawnp`, not an `execvp`.

## The rule

- No applet spawns `busybox`, `sh`, `git` or any other helper by bare name. If an applet needs another applet's engine, call the function; if it cannot, refuse with a message naming the visible pipeline (`busybox http get URL | busybox gron -`).
- Any applet that can touch the network says so in `//usage:`, or does not do it.
- Audit for `posix_spawnp`, `execlp`, `execvp` and `spawn_and_wait`, not just `execv`/`system`.

Section 12 of `tests/security-adversarial.sh` plants a fake `busybox` on `PATH` and asserts `gron` refuses the URL and never runs it (`gron.refuses_url`, `gron.no_path_busybox`).
