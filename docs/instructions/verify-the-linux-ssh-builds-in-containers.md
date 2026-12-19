---
title: "Verify the linux ssh builds in containers"
kind: "instruction"
summary: "Verify the ssh client's linux binaries in alpine containers (arm64 native, amd64 via Rosetta — where seccomp installs are EINVAL, so the filter is structurally validated on arm64 instead); mind the container's sleep-based lifetime and never pkill -f from the host."
tags: [ssh, testing, docker, linux-arm64, linux-amd64, rosetta, seccomp, verification]
created: "2026-12-14T09:26:22.654Z"
updated: "2026-12-14T09:26:22.654Z"
---
The ssh client ships for linux-arm64 and linux-amd64, but its host is an Apple Silicon Mac — so Linux behavior, and the seccomp sandbox in particular, is verified in alpine containers: arm64 natively, amd64 through Rosetta. This is the exact rig, including the three ways it bites.

```text
host (darwin-arm64)                container (alpine 3.20)
  ./build.sh linux-arm64   ->  dist/linux-arm64/bin/busybox  --\
  ./build.sh linux-amd64   ->  dist/linux-amd64/bin/busybox  --+-> -v $PWD/dist:/dist
                                                                  (binary visible as /dist/...)
  docker run --platform linux/arm64 --rm -d --name seccomp-ssh \
      -v /Users/rcurrie/src/busybox-static/dist:/dist alpine:3.20 sleep 3000
  docker exec seccomp-ssh sh -c '<the whole battery in one sh -c: sshd up, run, exit 0>'

  one-shot sshd inside:  /usr/sbin/sshd -d -f /dev/null -p PORT -h /tmp/uk \
      -o UsePAM=no -o StrictModes=no -o AuthorizedKeysFile=/tmp/authorized_keys &
  keys:  ssh-keygen -q -t ecdsa -b 256 -m PEM -N "" -f /tmp/uk
         cp /tmp/uk /tmp/uk.der && chmod 600 /tmp/uk /tmp/uk.der   <- chmod: ssh-keygen
         ssh-keygen -y -f /tmp/uk > /tmp/authorized_keys               refuses 0644 DERs
```

## The three traps

- **`docker run -d … sleep N` is the container's lifetime.** A `sleep 2400` container is gone forty minutes later and the next `docker exec` says `No such container`. Give the verify container a sleep long enough for the session, or check it exists before each use.
- **`docker exec` hangs if a backgrounded child inherits the pipe.** Anything started with `&` inside the exec must redirect every fd (`>/dev/null 2>&1 </dev/null`) and the script should end with `exit 0`; a `pkill` inside the same exec can kill the exec itself. And never `pkill -f <pattern>` from the host: the busybox run wrapper's own command line contains the pattern and pkill kills the shell — kill stray listeners by port instead: `pid=$(lsof -t -iTCP:PORT -sTCP:LISTEN); kill $pid`.
- **`apk add openssh strace` needs network**; the earlier httpd-only tests ran with `--network none` — don't reuse that flag for the ssh rig. `sshd -d` still serves exactly one connection and still needs `mkdir -p /run/sshd`.

## What each platform can and cannot prove here

- **arm64**: everything, including the seccomp filter (install, session, rekey entropy, full `-L` tunnel through it, and the enforcement probes). The strace used to derive the filter's allow-list runs here too.
- **amd64 under Rosetta**: session correctness and pinning behavior, live (`AMD64-PIN-OK`, negotiated `cipher aes256-ctr`, nonsense-pin die at parse). What it CANNOT prove: seccomp enforcement — Rosetta refuses seccomp installs from translated processes (a one-instruction trivial filter returns EINVAL). The amd64 filter is instead structurally validated on the arm64 kernel: the validator accepts the 81-instruction program and its wrong-architecture guard then kills on the first syscall, which is the x32-ABI defense working. Live amd64 enforcement needs real amd64 hardware.
- Cross-compile both binaries before verifying: `./build.sh linux-arm64 && ./build.sh linux-amd64` — the dist mount serves whatever was built last, so a stale binary there reads as a client regression that is really a stale artifact (check `strings dist/<target>/bin/busybox | grep <recent feature string>` if unsure).
