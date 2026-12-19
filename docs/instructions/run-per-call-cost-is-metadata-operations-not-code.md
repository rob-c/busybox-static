---
title: "`run`'s per-call cost is metadata operations, not code"
kind: "instruction"
summary: "A clock trace of `busybox run` shows ~3 ms of mkdir/creates/meta writes; dropping the in-flight meta rename takes run -t from 6.67 to 5.77 ms p50."
tags: [run, latency, darwin, apfs, metadata]
created: "2026-12-09T14:53:29.759Z"
updated: "2026-12-09T14:53:29.759Z"
---
`busybox run` costs ~3 ms of its own work per call, and a clock trace shows almost all of it is filesystem metadata operations, not code: 1 `mkdir` plus 6 artifact creates (`stdout`, `stderr`, `timeline`, `meta`, `cwd`, `pipestatus`), two `write_meta` calls (each create-tmp + write + close + rename), two `pipe()` pairs, and `posix_spawn`. Cutting the in-flight meta write from create-tmp+rename to a direct create takes `run -t --max-bytes -- echo hi` from 6.67 to 5.77 ms p50 (−13%).

## Where the ~3 ms goes (darwin-arm64, clock trace in a scratch build)

| phase | cost | notes |
| --- | ---: | --- |
| option parse → `.seq` read | ~60 µs | |
| `ensure_private_dir` + `mkdir` run dir + `.seq` write | ~300 µs | APFS: ~35 µs mkdir, ~60 µs per create |
| 3 artifact opens (`stdout`, `stderr`, `timeline`) | ~200 µs | ~65 µs each |
| `write_meta` (running) | ~300 µs | create tmp + write + close + rename = 4 ops |
| 2 × `pipe()` | ~120 µs | |
| `posix_spawn` | ~750 µs | includes the child's `exec`/dyld |
| pump + final meta + teardown | rest | the child's own runtime |

Reproduce: `BB_RUN_TRACE=1 busybox run -D DIR --quiet -- true` in a scratch build with `clock_gettime` marks at `artifact_root`, `write_meta`, the pipes, `posix_spawn` and pump entry.

## What changed (patch 0087)

`write_meta` runs twice — `state=running` before the spawn, `state=done` after. Only the second can race a concurrent `log`, so the in-flight write now goes straight to `meta` and only the finished write keeps create-tmp + `rename()`:

```c
int fd = open(m->finished ? tmp : path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
...
	close(fd);
	if (m->finished)
		rename(tmp, path);
```

```mermaid
flowchart LR
  A["run call"] --> B["mkdir + 6 creates ~500 µs"]
  A --> C["meta(running): was 4 ops, now 3"]
  A --> D["pipes ~120 µs"]
  A --> E["posix_spawn ~750 µs (child exec)"]
  C --> F["run -t: 6.67 → 5.77 ms"]
```

| workload | before | after |
| --- | ---: | ---: |
| `run -t --max-bytes 48000 -- /bin/echo hi` | 6.67 ms | **5.77 ms** |
| `run --quiet -- true` | 7.13 ms | 6.90 ms (p95 9.34 → 7.92) |

`state=running` is still visible mid-run and `state=done` afterwards (verified by reading `meta` at 0.4 s into a 1.2 s guest).

## What is left, and why it is bounded

The residue is 1 `mkdir` + 6 separate creates. Cutting further means a packed store (one file with offsets), which is a format change: `log`, `tests/timeline-query.sh`, `tests/cov-run-log-job.sh` and pi's `busybox_run` all read those names by name. `--prune N` cannot be amortised either — `tests/cov-run-log-job.sh:126` asserts the exact retained count after `run -r 2`.

Verified after the change: `cov-run-log-job` 106/0, `timeline-query` 55/0, `reaper` 50/0, `agent-ops` 1299/0, `streams` 37/0; `pty` 99/100 with the identical `S5.6` NUL-byte failure on the pre-change binary (pre-existing).
