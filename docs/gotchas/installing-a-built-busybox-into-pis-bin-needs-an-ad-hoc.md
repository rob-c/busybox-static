---
title: "Installing a built busybox into pi's bin needs an ad-hoc codesign or the harness dies"
kind: "gotcha"
summary: "An unsigned lipo'd busybox in ~/.pi/agent/bin is killed with SIGKILL on arm64 and takes the bash wrapper with it; codesign --force --sign - first, and `managed_tools reinstall busybox` is the one-command recovery."
tags: [darwin, codesign, lipo, install, harness, gotcha]
created: "2026-12-11T16:27:41.761Z"
updated: "2026-12-11T16:27:41.761Z"
---
Installing a freshly linked busybox over `~/.pi/agent/bin/busybox` kills the pi harness with `Killed: 9` unless the image is re-signed: `lipo` writes a new universal binary whose signature no longer matches, arm64 refuses to execute it, and the *first* victim is the `busybox run` wrapper every bash call goes through.

## Recover in one command

`managed_tools({action:"reinstall", tool:"busybox"})` restores the packaged, sha256-verified binary (`0.10.0`, `sha256 51be8792…`) even while every bash call is failing, because it does not go through the busybox wrapper. Do that before debugging anything else.

## Install a local build safely

```
cd /tmp/final2 && TS_LAZY=0 ./build.sh darwin-arm64 && TS_LAZY=0 ./build.sh darwin-amd64
./mklipo.sh                                   # dist/darwin-universal/bin/busybox
codesign --force --sign - dist/darwin-universal/bin/busybox
codesign --verify dist/darwin-universal/bin/busybox && echo OK   # must print OK first
cp -p ~/.pi/agent/bin/busybox ~/.pi/agent/bin/busybox.backup
cp dist/darwin-universal/bin/busybox ~/.pi/agent/bin/busybox
codesign --force --sign - ~/.pi/agent/bin/busybox
~/.pi/agent/bin/busybox true && echo wrapper-runs
```

`codesign -dv` prints `Signature=adhoc` when it is right. Build with `TS_LAZY=0` (no `libbb_grammars.dylib` dependency) or copy that dylib beside the binary — mklipo does not handle the lazy pair, so a universal lazy install loses grammars.

pi's managed tools are sha256-pinned to a GitHub release, so `managed_tools update busybox` reinstalls the published binary and silently reverts a local install; publishing is what makes the change durable.

```mermaid
flowchart TD
  A["lipo -create two slices"] --> B{"signature still valid?"}
  B -->|"no, and arm64 enforces it"| C["Killed: 9"]
  C --> D["every bash call fails: the wrapper is that binary"]
  D --> E["managed_tools reinstall busybox: restores 0.10.0"]
  B -->|"codesign --force --sign -"| F["Signature=adhoc, verify OK"]
  F --> G["copy in, then busybox true to prove the wrapper"]
```
