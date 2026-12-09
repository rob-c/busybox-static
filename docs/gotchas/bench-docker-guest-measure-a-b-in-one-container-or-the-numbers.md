---
title: "bench-docker-guest: measure A/B in one container, or the numbers lie"
kind: "gotcha"
summary: "Compare Docker-guest builds with `scripts/bench-docker-guest.sh --ab OLD` (both binaries in one container, alternating); keep the copy named `busybox`, run scripts as `busybox sh`, and never compare two separate runs."
tags: [docker, benchmark, virtiofs, latency, busybox-name, scripts]
created: "2026-12-08T22:24:29.942Z"
updated: "2026-12-08T22:24:29.942Z"
---
On a Docker-on-macOS host the OS floor moves by 2x from minute to minute, and the VirtioFS side moves by much more because every syscall waits for the host's fuse daemon — so two benchmark runs minutes apart cannot be compared, and a "2x faster" claim from them is fiction. `scripts/bench-docker-guest.sh --ab <older-binary>` measures both builds inside one container, in one pass, alternating. Two silent bugs made the first version of that harness report spectacular numbers: a binary copied in as `bb` makes busybox ask for an applet called `bb` and exit "applet not found" in 0.6 ms, and a `sh -c "..."` loop nested inside a quoted heredoc ran zero iterations.

```text
scripts/bench-docker-guest.sh --ab build/bb-baseline-linux-arm64
  │
  ├─ zig cc aarch64-linux-musl static → build/bench-driver-linux-arm64
  ├─ /work  = $PWD (host source tree, read-only, VirtioFS)   ┐ one `docker run`
  ├─ /virtio = temp dir: bd, cur/busybox, base/busybox, blob ┘
  │        └─ guest.sh runs every case against cur, then base, in one pass
  └─ docker exec loop: 20× `docker exec <cid> /virtio/cur/busybox lua -e …`
```

## The harness

- `./scripts/bench-docker-guest.sh [--image IMG] [--ab OLD] [--only PAT] [--json] [--out FILE]`
- Driver: `zig cc -target aarch64-linux-musl -static -O2 scripts/bench-driver.c -o build/bench-driver-linux-arm64` — `CLOCK_MONOTONIC` there, `CLOCK_UPTIME_RAW` on Darwin; `posix_spawn` on both, `POSIX_SPAWN_CLOEXEC_DEFAULT` only under `__APPLE__`.
- Cases: VM-local `/tmp` (startup, `lua -e`, `sh -c`, 20x loop, `run`, sha256, `job start+wait`) and VirtioFS `/work`+`/virtio` (`files`, `search`, `codestat`, `peek`, sha256, `index build` with the DB on either filesystem), plus a `docker exec` row.
- Suites are bash scripts: run them as `bash /work/tests/<suite>.sh`. `debian:bookworm-slim`'s `/bin/sh` is dash and dies on `set -o pipefail`.

## Traps that produce fake wins

- **Keep the file named `busybox`** — `/virtio/cur/busybox`, never `/virtio/bb`. busybox dispatches on `argv[0]`; a copy named `bb` answers "applet not found" in 0.6 ms and every row looks 5x faster.
- **`busybox /path/script` is not a script runner** — it treats the path as an applet name ("loop.sh: applet not found"). Use `busybox sh /path/script`.
- **Do not nest the shell command inside the heredoc inside a substitution** — a 20x `sh -c` loop written that way silently ran zero iterations (1.1 ms vs 18 ms). Write the loop to its own file on the bind mount.
- **A/B swap only the guest binary.** For the `/bin/true` floor row both columns must measure `/bin/true`, or you compare `/bin/true` against `busybox` with no arguments.
