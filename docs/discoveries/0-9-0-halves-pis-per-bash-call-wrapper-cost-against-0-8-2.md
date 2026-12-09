---
title: "0.9.0 halves pi's per-bash-call wrapper cost and fixes four 0.8.2 defects"
kind: "discovery"
summary: "Measured against the v0.8.2 asset: 0.9.0 takes pi's wrapper from 81 to 46 ms p50, in-shell applet loops from 139 to 5.8 ms, and clears four 0.8.2 defects."
tags: [bench, 0.9.0, latency, pi-harness, release]
created: "2026-12-09T01:55:23.671Z"
updated: "2026-12-09T01:55:23.671Z"
---
The 0.9.0 binary that pi runs cuts the cost of the wrapper pi puts around every bash call from 81 ms to 46 ms p50 (p95 84.5 → 49.8 ms), and closes four 0.8.2 defects that the agent suites catch. Measured against the v0.8.2 release asset, interleaved, floor-normalised, five rounds, quiet machine.

## The wrapper pi actually runs

Same argv pi emits per bash call (`run --timestamps --stamp-ns --max-bytes 48000 --prune 200 --prune-age 7200 --timeout 120 -W 120 -- /bin/bash -c 'echo hi'`), driven by `build/bench-driver` (posix_spawn, 120 runs, 25 warmup):

| workload | 0.8.2 p50 | 0.9.0 p50 | delta |
| --- | --- | --- | --- |
| pi wrapper argv, `run --timestamps` | 81.3 / 83.0 ms | 46.4 / 47.8 ms | -43% |
| `run --timestamps -- sh -c true` | 23.97 ms | 11.99 ms | -50% |
| `run --quiet -- true` | 29.56 ms | 9.11 ms | -70% |
| `peek` 200 B | 6.14 ms | 4.46 ms | -28% |
| `sh -c '<bb> sed -n 2p f'` | 12.07 ms | 5.68 ms | -53% |
| `sh -c '<bb> awk ...'` | 12.10 ms | 5.66 ms | -54% |
| 20-iteration pure bash loop | 6.96 ms | 5.63 ms | -20% |
| loop of 20 applet launches | 139.4 ms | 5.8 ms | 24x |

OS floor was 2.27 / 2.29 ms in the same rounds; `tests/ash-nofork.sh` reports the same thing natively (20x PATH loop 110.4 ms -> 9.0 ms, 20x `$BB` loop 136.5 ms -> 10.1 ms).

## What the old build got wrong that the new one gets right

- `tests/plugin-reports.sh`: `prune.timeline_stays_clean` want 0 got 1 — 0.8.2 left timeline debris behind `run --prune`.
- `tests/perf-0.9.0.sh`: 0.8.2 aborts at `run .seq file created` and at `lua: unrecognized option '--server'`; 0.9.0 passes 49/49.
- `tests/tier-abc-next.sh`: 0.8.2 dies rc=133 (SIGTRAP) inside the Tier C group; 0.9.0 passes 65/65.
- `hush -c CMD name -a`: 0.8.2 dropped the arguments after command_name (empty output where bash and ash print `a:`); 0.9.0 matches bash and ash.

## The board

49 suites, 10,992 checks, 0 failures against `/Users/rcurrie/.pi/agent/bin/busybox`. The one red check found on the first pass (`hush getopts` in `tests/cov-shell-lineedit.sh`) encoded the 0.8.2 bug and was rewritten to the POSIX shape; it is the only file changed.

```mermaid
flowchart LR
  A["pi bash call"] --> B["busybox run --timestamps ..."]
  B --> C["sh -c '<bb> applet'"]
  C --> D["0.8.2: fork + exec per applet<br/>81 ms, 139 ms per 20-loop"]
  C --> E["0.9.0: NOFORK/EV_EXIT in-process<br/>46 ms, 5.8 ms per 20-loop"]
```

## Measure it again

```sh
mkdir -p /tmp/pibbx/old082
gh release download v0.8.2 -R rob-c/busybox-static -p 'busybox-static-*-darwin-universal*' --clobber
cp busybox-static-*-darwin-universal /tmp/pibbx/old082/busybox
build/bench-driver 120 25 /tmp/pibbx/old082/busybox run --timestamps -- sh -c true
build/bench-driver 120 25 ~/.pi/agent/bin/busybox      run --timestamps -- sh -c true
```

Check the `/usr/bin/true` floor first and kill any leaked `hush ./signal1.tests` before quoting either number.
