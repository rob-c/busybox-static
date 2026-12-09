---
title: "bench-darwin.sh measures launch latency without a fork in the way"
kind: "instruction"
summary: "Use `./scripts/bench-darwin.sh <binary>` (posix_spawn + CLOCK_UPTIME_RAW via build/bench-driver) for launch latency, and normalise every p50 against the `/usr/bin/true` floor row before comparing runs."
tags: [benchmark, latency, darwin, posix_spawn, scripts]
created: "2026-12-08T21:42:57.073Z"
updated: "2026-12-08T21:42:57.073Z"
---
Latency claims about this binary are only worth something if the harness cannot contaminate them, and on Darwin the obvious harnesses all do: a shell loop forks before it spawns, `busybox bench` forks too, and p50 from a loaded machine moves by 2x. `scripts/bench-driver.c` (built to `build/bench-driver`) spawns one process per sample with `posix_spawnp()`, waits for it, and times the pair with `CLOCK_UPTIME_RAW`; `scripts/bench-darwin.sh` drives it over the workload list and prints a markdown table plus two shape rows.

```text
scripts/bench-darwin.sh <binary> [--json|--only PAT|--out FILE]
   └─ build/bench-driver RUNS WARMUP PROG ARGS...      (libSystem only)
        ├ posix_spawnp() + waitpid()  × (warmup + runs)
        ├ CLOCK_UPTIME_RAW around each pair
        └ min / p50 / p95 / max / mean in ms
   ├─ reference rows: /usr/bin/true (OS floor), darwin-arm64-pure
   └─ shape rows: otool -L count, DYLD_PRINT_INITIALIZERS count
```

## Using it

- `./scripts/bench-darwin.sh dist/darwin-arm64/bin/busybox` → full table. `--json` for one object, `--only search` to filter rows, `--out FILE` to also write the table to a file.
- Rebuild the driver by hand after editing the C: `cc -O2 -Wall -o build/bench-driver scripts/bench-driver.c` (the script also rebuilds it when the source is newer).
- Child stdout/stderr go to `/dev/null` unless you pass `--stdout FILE`; that is deliberate — the number is launch cost, not terminal throughput.

## Reading a table honestly

- **Check the `os floor: /usr/bin/true` row first.** It is spawned by the same driver, so it measures the machine. Baseline runs here had a floor of 1.74 ms p50; a table taken at 2.49 ms is 1.4x loaded and every other row is inflated by about that much. Divide each p50 by the floor p50 before comparing two tables taken at different times.
- **`dyld initializers` and `dylibs linked` are the load-independent rows** — `otool -L` and `DYLD_PRINT_INITIALIZERS=1 busybox true | grep -c initializ`, and the honest way to show a startup change survived on a busy machine.
- `run -t … seq 1 5000`, `index build` and `sha256sum 16 MB` are I/O- and CPU-bound; they move with cache and load, so treat 10-20% on them as noise.
