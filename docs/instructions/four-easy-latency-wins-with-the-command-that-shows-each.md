---
title: "Four easy latency wins, with the command that shows each"
kind: "instruction"
summary: "Two of the four shipped (TS_LAZY now the build default: 62.8→6.4 MB; --list is one write instead of 658), and the other two were falsified by measuring them — `run`'s file work and the `ls -1` anomaly are not defects."
tags: [latency, performance, ts_lazy, appletlib, run, ls, bench]
created: "2026-12-09T15:00:00.000Z"
updated: "2026-12-09T15:45:00.000Z"
---

Run everything through `./scripts/bench-darwin.sh dist/<target>/bin/busybox` (posix_spawn + `CLOCK_UPTIME_RAW`, 150 runs after 25 warm). A `fork`-based python loop is fine for A/B work only if the two binaries are **interleaved** in one run — this machine's load average moved the `/usr/bin/true` floor from 1.65 to 2.7 ms mid-session, which is larger than every delta below.

## Shipped: TS_LAZY is now the build default (was 62.8 MB, now 6.4 MB)

`build.sh` sets `TS_LAZY="${TS_LAZY:-1}"` and exports it (the vendor stamp key includes it, `vendor/build-vendor.sh:31`, so the archive rebuilds). The 53 tree-sitter grammars move to `dist/<target>/lib/libbb_grammars.{dylib,so}`, which `src/libbb/ts_langs.c` finds via `$BB_GRAMMARS`, then the binary's own directory, then `../lib`.

```sh
./build.sh darwin-arm64
ls -l dist/darwin-arm64/bin/busybox dist/darwin-arm64/lib/libbb_grammars.dylib
# 6398272 bin/busybox   56510168 lib/libbb_grammars.dylib   (was one 62792800 file)
DYLD_PRINT_LIBRARIES=1 dist/darwin-arm64/bin/busybox true 2>&1 | grep -c grammars   # 0
DYLD_PRINT_LIBRARIES=1 dist/darwin-arm64/bin/busybox ast def src/libbb/simd_search.c bb_memmem_simd 2>&1 | grep -c grammars   # 1
mv dist/darwin-arm64/lib/libbb_grammars.dylib /tmp && busybox ast def …   # "unsupported language", rc=2 — degrades, never crashes
```

The launch delta needs an idle machine to reproduce (the recorded 4.36→3.61 ms p50 is in `darwin-launch-cost-is-image-size-so-grammars-move-to-a-dlopen.md`); under load 16 an interleaved A/B was a wash (min 4.07 lazy vs 4.01 fat, p10 4.45 vs 4.58). The size win is not in doubt: −56.4 MB of image, page cache and per-fork COW. `TS_LAZY=0 ./build.sh <target>` still produces the single fat file. `pack-release.sh` now ships `<artifact>.grammars.dylib|so` beside each binary and says so in `NOTES.md`, because a lone copied binary loses `ast`/`outline`/`bat --diff`/`sg`/`difft`/`index`.

## Shipped: `--list` is one `write(2)` instead of 658

`src/libbb/appletlib.c` built the list with `full_write1_str(name)` + `full_write1_str("\n")` per applet — 658 syscalls for 326 names. It now fills one buffer and issues a single `full_write` (patch `0076-appletlib-list-single-write.patch`). Interleaved A/B, 100 pairs, `--list` to a pipe: **min 6.38 vs 7.13 ms, p10 6.95 vs 7.48 ms** (buffered vs 658-write). On an idle machine the gap was 1.47 ms (`--list` 5.24 vs `--caps` 3.93). pi-managed-tools calls `--list` on every session start and every applet sync.

## Falsified: `run`'s per-call file work is not where its cost is

The earlier estimate ("five creates per call, three empty; lazy `stderr`/timeline would save 0.4–0.6 ms") does not survive measurement in this tree:

```text
busybox true                                        3.65-3.99 ms
busybox run --dir <fresh empty root> -- true        6.94
busybox run --dir <root with 2,000 R* dirs> -- true 6.62   (so .seq already bypasses the scan)
busybox run --run-dir <existing dir> -- true        6.60
busybox run --dir <root> -- <same busybox> true     7.76   (one extra exec on top)
```

- artifacts are already opened `O_NOFOLLOW` and the timeline only when `tl.on` (`src/coreutils/run.c:3076-3084`);
- `next_run_id` reads `<root>/.seq` and only scans on `force_scan` (`src/coreutils/run.c`, `next_run_id_scan`), so a full root costs nothing;
- two `open`+`close` pairs are ~10 µs, not hundreds, and buffering the timeline would break live `log --follow`.

What the 2.6 ms actually is: **the child spawn** — `run -- <busybox> true` pays one more exec than `run -- /usr/bin/true` (7.76 vs 6.60). Lazy artifact creation would trade a semantic change (`log … stderr` currently reports `NOT_FOUND` for a missing stream) for ~10 µs. Not worth it; closed without a change.

## Withdrawn: plain `ls` is not slower than `ls -l`

The inversion reproduces only on `/tmp` itself, not on the same names elsewhere:

```text
min-of-40, ms        ls -1    ls -1l
/tmp (999 entries)    12.34     7.92      <- long listing faster
/tmp/kcopy (same 999 names, empty files, fresh dir)  13.94  18.11   <- normal order
/tmp/d1/files (2,000 files)                          11.93  14.93   <- normal order
/tmp/d1/links (2,000 symlinks)                       12.67  17.48   <- normal order
```

`coreutils/ls.c:1043` stats every directory entry once in **both** formats (`my_stat(fullname, …, 0)`), so there is no short-path defect to fix; the `/tmp` reading was one warm directory's cached inodes against a freshly written copy. Do not "optimise" `ls -1` on the strength of the first measurement — copy the names into a fresh directory first and watch the order flip back.

## Measuring here

`uptime` first. Interleave A and B in a single python loop and compare `min` and `p10`, never a p50 from two separate runs; the floor itself moves by a millisecond under a build. `bench-driver` is still the reference for absolute numbers on an idle machine.
