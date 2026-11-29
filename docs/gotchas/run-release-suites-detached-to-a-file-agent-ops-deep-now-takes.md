---
title: "Run release suites detached to a file: agent-ops-deep now takes ~100 s"
kind: "gotcha"
summary: "A release build takes ~8 min and agent-ops-deep now ~100 s, so suites must run detached to a file and be polled — piping through tail hits the 120 s silence limit and looks like a hang."
tags: [release, testing, build-all, timeouts, harness]
created: "2026-11-29T01:01:54.620Z"
updated: "2026-11-29T01:01:54.620Z"
---
A release build of all seven binaries takes 8m13s, and `tests/agent-ops-deep.sh` now needs about 100 s — longer than the 120 s of silence a piped run allows, so piping a suite through `tail` looks like a hang and gets the whole call killed. Write suite output to a file, run it detached, and poll the file.

```mermaid
flowchart LR
  A["build-all.sh<br/>8m13s, 7 binaries"] --> B["suite out to a FILE"]
  B --> C["poll with tail"]
  A --> D["pipe through tail<br/>120 s silence → killed"]
```

## What a release build and test pass looks like

```sh
./build-all.sh                    # 6 targets + lipo, ~8 min, prints "done:" per target
./tests/patch-reconstruct.sh      # files differing: 0
build/…/busybox patchcheck        # checked=33 bad=0
./test.sh dist/darwin-arm64/bin/busybox      # 198 passed
./tests/agent-ops.sh  …                      # 1299 passed (darwin), 1318 (linux)
./tests/agent-ops-deep.sh …                  # 1036 passed, 1 skipped, ~100 s
./tests/agent-ops-sweep.sh …                 # 1311 passed, 8 skipped
./tests/brief.sh …                           # 910 passed
```

Run each suite as `(nohup ./tests/x.sh BIN > /tmp/x.out 2>&1 &); sleep 60; tail -2 /tmp/x.out`. A `timeout 100 ./tests/x.sh | tail -3` returns nothing at all, because `tail` buffers to EOF and the harness kills the call first — which reads as a suite failure when it is only a buffering artefact.

## Suites still to run in a full cross-platform pass

`coreutils-parity`, `llm-support`, `new-applets`, `plugin-reports`, `pty`, `reaper`, `streams`, `surface-2k`, `timeline-query`, `timeout-resilience`, `timeout-resilience-matrix`, `wrapper-signals`, `xxd` — and every suite on the Linux side except `test.sh` and `agent-ops`.
