---
title: "The bash wrapper costs 9.9 ms per call, and one avoided re-run pays for it"
kind: "discovery"
summary: "pi's wrapper adds 9.9 ms p50 per bash call (12.4 vs 2.6 ms bare) and is repaid by one avoided re-run, or by rg/fd search being 5-9x faster than grep -r/find."
tags: [bench, pi-harness, wrapper, run, rg, fd, cost]
created: "2026-12-09T09:20:37.590Z"
updated: "2026-12-09T09:21:28.541Z"
---
The plugin's bash wrapper costs 9.9 ms p50 per call on a quiet machine (12.4 ms for the full pi argv against 2.6 ms for a bare `/bin/bash -c 'echo hi'` redirected to a file, floor 1.4-1.6 ms). It repays that with the first call it saves from being re-run, and the packaged search tools repay it thousands of times over on any real tree.

## What the tax is made of

Incremental, `build/bench-driver`, quiet machine:

| step | p50 |
| --- | --- |
| `/bin/bash -c 'echo hi'`, no capture | 2.14 ms |
| same, stdout+stderr to files (pi's own capture) | 2.56-2.80 ms |
| + busybox launch (`busybox true` minus floor) | +1.3 ms |
| `run --quiet -- bash` (artifacts, capture, reaper) | 6.80 ms |
| + `--max-bytes 48000 --prune 200 --prune-age 7200` | +2.0 ms |
| + `--pty-split` | +1.6 ms |
| + 16 `--env` pairs | +1.2 ms |
| full pi argv | 12.42 ms (p95 14.55) |

Under contention the same argv measured 46 ms p50 at a 2.2 ms floor. Quote it as a ratio to `/usr/bin/true`, never as a constant.

## What buys it back

| workload | with the plugin | plugin-less fallback on this machine |
| --- | ---: | ---: |
| grep for a symbol across 3k files of `src/` | `rg` 36.3 ms | `/usr/bin/grep -rn` 312.3 ms |
| find all `*.c` under `src/` | `fd` 11.1 ms | `/usr/bin/find` 58.2 ms |
| re-read a stored run | `log --lines` 4.5 ms | re-run the command |
| JSON field | `json -g` 2.8 ms | `python3 -c` 26.5 ms |
| SHA-256 of 15 MB | 10.0 ms | `shasum` 41.9 ms |
| 20 applet calls in one `sh -c` | 4.3 ms | `/bin/sh` loop 49.8 ms |

There is no system `rg`, `fd` or `bat` outside `~/.pi/agent/bin` on this machine, and system `jq` is the same 1.8.2, so the PATH substitution is a wash for jq and a 5-9x win for search.

```mermaid
flowchart TB
  A["pi bash call"] --> B["+9.9 ms wrapper"]
  B --> C["artifacts, timeline, log query 4.5 ms"]
  B --> D["applets: json 2.8, lua 2.8, sha256 10.0"]
  B --> E["PATH: rg 36.3 vs grep -r 312.3"]
  C --> F["re-read a 43 s or 120 s command for free"]
  E --> G["8.6x on every search pi's grep makes"]
```
