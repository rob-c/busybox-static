---
title: "A release needs one frozen tree state, not a checkout two sessions are editing"
kind: "instruction"
summary: "A second session editing src/ mid-run makes build-all.sh and pack-release.sh mix two source states into one release, so check for other writers and re-run the whole sequence if any patched file moves."
tags: [release, build-all, concurrency, pack-release, process]
created: "2026-12-09T00:03:27.969Z"
updated: "2026-12-09T00:03:27.969Z"
---
Cutting a release means every artifact must come from **one** tree state: `./build-all.sh` builds six targets and `pack-release.sh` tars the working tree as the GPL source, so a `src/` file that changes between the first and last target — or between the last target and the packer — puts two different sources into one release. Two sessions working the same checkout make that certain rather than unlikely: during the 0.9.0 prep another session was editing `src/libbb/hash_md5_sha.c`, `src/coreutils/run.c` and `src/miscutils/lua_applet.c` while `build-all.sh` was running, and the build died mid-series on `static const uint32_t sha256_K_arm64[64] ALIGN16` (an `ALIGN16` macro that did not exist yet) on a target that had already succeeded minutes earlier.

```text
build-all.sh: linux-amd64 ✓ → linux-arm64 ✗ (ALIGN16) → ... → pack-release.sh
                 ▲ built from src@T0            ▲ src@T1        ▲ src@T2
                 └──────────── three source states in one release ───────┘
```

## Before you start

- Check for other writers: `ps -o pid,etime,command -A | grep -E 'build\\.sh|build-all|coverage\\.sh' | grep -v grep`, and `find src -newermt '-20 minutes' -name '*.c'`.
- Confirm the tree compiles **once**, and note the mtimes of the files the patches own. If any of them move during the build, discard the run.
- `git status --porcelain | wc -l` will be large and that is normal: `src/` is gitignored and `pack-release.sh` tars the working tree on purpose, so it never ships unpatched source.

## What a release run must leave you with

- `./build-all.sh` exit 0 and **no** `error:` lines — `grep -cE 'error:' <log>` is the number to check, not the exit code alone.
- All six `dist/*/bin/busybox` plus `dist/darwin-universal/bin/busybox`, each newer than the last `src/` edit.
- `./test.sh` on every binary, `./stress.sh` on the Darwin slices, `test.sh` inside `docker run --platform linux/{arm64,amd64}` for the ELF pair, `otool -L` on the `-pure` pair (one entry) and `llvm-readelf -d … | grep -c NEEDED` = 0 on the Linux pair.
- Then `./pack-release.sh`, which refuses if any `dist/` binary is missing.

## When it goes wrong

A build that fails on the *third* target after two clean ones is a sign the tree moved, not that the target is broken: compare `stat -f '%Sm %N'` of the failing file against the build's start time before debugging any code.
