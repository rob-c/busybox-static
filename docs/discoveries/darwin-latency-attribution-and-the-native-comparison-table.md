---
title: "Darwin latency attribution and the native-tool comparison table"
kind: "discovery"
summary: "Startup splits as dyld+libSystem 0.40 ms, own init 0.024 ms, image size ~1.4 ms; busybox beats native on hash/sed/sort/scripting/loops and loses only on launch-bound wc/cat."
tags: [latency, darwin, bench, attribution, native-comparison]
created: "2026-12-09T14:46:14.227Z"
updated: "2026-12-09T14:46:14.227Z"
---
Every number below was produced with `build/bench-driver` (`posix_spawn` + `CLOCK_UPTIME_RAW`, `RUNS WARMUP PROG ARGS...`), and the phase numbers with a clock trace compiled into a scratch build. It is the evidence behind the two latency changes (`patches/0085`, `0086`) and the honest comparison against the native tools.

## Reproduce it

```sh
D=build/bench-driver
$D 150 25 /usr/bin/true                       # OS floor, quote everything against this
$D 150 25 /tmp/core/bin/busybox true          # binary must be *named* busybox (argv[0] dispatch)
$D 60 10 /usr/bin/wc -l /tmp/l100k.txt        # native side of a comparison
$D 60 10 /tmp/B/bin/busybox wc -l /tmp/l100k.txt
```

Phase trace (scratch only): insert `clock_gettime` marks at the top of `main`, after `lbb_prepare`, before `run_applet_and_exit` in `src/libbb/appletlib.c`, then `BB_INIT_TRACE=1 busybox true` prints `T1 prepare 10 us`, `T2 dispatch 14 us`.

## Startup attribution (p50 ms, floor 1.8 ms)

| binary | size | `true` p50 | isolates |
| --- | ---: | ---: | --- |
| `int main(void){return 0;}` linked against libSystem | 0.02 MB | 2.23 | dyld + libSystem = +0.40 over floor |
| grammars linked (`TS_LAZY=0`) | 62.8 MB | 4.36 | the 0.10.0 default |
| grammars lazy (`TS_LAZY=1`) | 6.4 MB | 3.61 | grammars out of `__TEXT` |
| core grammars only | 17.5 MB | 4.06 | fewer tables |
| core + 45 MB inert const | 65 MB | 4.41 | +0.35 for raw bytes |
| 53 grammars linked | 62.8 MB | 4.68 | +0.27 more than inert |

`otool -l | rg __const` shows 52.8 MB of `__TEXT,__const` against 8.4 MB of `__text`; `ts_sql_parser.o` alone is 13.3 MB (`size build/darwin-arm64/vendor/libbb_grammars.dylib`).

## Native vs this build (p50 ms, floor 2.85 that round)

| workload | native | busybox |
| --- | ---: | ---: |
| `sha256sum` 15 MB | 53.6 (`shasum -a 256`) | **11.4** |
| `sed -n 10,20p` 100k lines | 10.4 (`/usr/bin/sed`) | **4.6** |
| `sort` 100k lines | 264.7 | **251.6** |
| one-shot script `1+1` | 22.2 (`python3 -c`) | **3.1** (`lua -e`) |
| JSON field query 4 KB | 26.9 (`python3 json`) | **2.9** (`json -g`) |
| 20x applet loop in `sh -c` | 49.2 (`/bin/sh`) | **4.1** |
| `wc -l` 100k lines | **2.60** | 3.68 |
| `cat` 15 MB | **3.10** | 4.73 |
| `grep -c` 100k lines | 7.31 | 7.42 |

The two losses are launch-bound: the work is a rounding error, the 3.6 ms start is the whole number, and it is 1.8 ms above the OS floor no matter what the applet does.

```mermaid
flowchart TB
  A["busybox launch 3.6 ms"] --> B["dyld + libSystem 0.4"]
  A --> C["own init 0.024"]
  A --> D["image size/page-in ~1.4"]
  D --> E["62 MB image: +1.0"]
  E --> F["fixups +0.27, bytes +0.35"]
  F --> G["TS_LAZY=1 removes both"]
```
