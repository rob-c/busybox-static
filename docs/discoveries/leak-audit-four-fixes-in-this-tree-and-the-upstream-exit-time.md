---
title: "Leak audit: four fixes in this tree, and the upstream exit-time allocations that remain"
kind: "discovery"
summary: "Fixed four leaks (80 KB usage table, replace slice overflow+strings, dump engine, xxd -r dumper); project applets measure 0, upstream tail/dd/sha256sum/tar/column/ls/df leak at exit with FEATURE_CLEAN_UP off."
tags: [leaks, asan, lsan, leaks-tool, memory, replace, xxd, dump]
created: "2026-11-29T07:35:56.670Z"
updated: "2026-11-29T07:35:56.670Z"
---
The project's own applets are leak-free under both detectors; upstream busybox applets are not, and cannot be made so without a FEATURE_CLEAN_UP rewrite, because with that option off they allocate in main() and exit without freeing (LeakSanitizer reads a dead stack frame as unreachable). Four real defects in this tree were found and fixed; the rest is upstream's exit-time allocation pattern.

## Method

- Linux: build busybox with `gcc -fsanitize=address -g -O1` in a `gcc:13` container (`make O=/tmp/asan CC=...`), run with `ASAN_OPTIONS=detect_leaks=1:exitcode=0`. LeakSanitizer reports unreachable blocks at exit. A short stack means kbuild's `-fomit-frame-pointer` won, so attribute by running one applet per process.
- Darwin: `/usr/bin/leaks --atExit -- /path/to/busybox APPLET ...` prints `N leaks for M total leaked bytes` (singular `1 leak for` — a plural-only regex misses most results). It is flaky for very fast processes; retry once if the summary line is absent.
- `tests/leaks.sh BINARY` runs a 46-command corpus in a fresh temp tree under either detector and prints `LEAK <case> <bytes>`.

## Fixed in this tree

- The decompressed usage table (~80 KB) was freed only under `FEATURE_CLEAN_UP` (off), so every `--help` and every usage error leaked it. `bb_show_usage()` now frees it unconditionally: `peek --help` went from 1 leak / 81920 bytes to 0 on Darwin.
- `replace --lines` gave `xmemdup()`'d text to `collect_matches()`, which uses `strlen()`: ASan reported `READ of size 5` (a heap-buffer-overflow) on a slice that happened to lack a NUL. It is `xstrndup()` now, and the verb strings (`--lines` slice, `--with-file`, `--insert*`) are freed after `do_edit()`.
- The hexdump/xxd/od engine never released its format units or the two block buffers. New `bb_dump_free()` walks FS/FU/PR and frees `PR.fmt` only when `PR.own_fmt` (text PRs point into `FU.fmt`); called from all three applets. The xxd suite's 102 LeakSanitizer reports dropped to 28, all on `xxd -r`.
- The remaining 28 were the `priv_dumper_t` allocated before the `-r` branch (exactly 120 bytes) plus a `FILE *` whose `fclose()` was commented out. Both fixed. The final LSan re-run against the rebuilt ASan binary: **xxd suite 0 leak reports, 85/0**, `tests/llm-support.sh` **0, 79/79**, and the 46-command corpus leaves only the upstream applets listed below (13,903 bytes in 8 runs).

## Measured residual (upstream, release config: FEATURE_CLEAN_UP=n)

- Linux ASan: `tests/llm-support.sh` 79/79 with **0 leak reports**; a `--help` sweep over all 434 applets, **0**; functional corpus leaves `tail` 8200 B, `sha256sum` 4096 B, `dd` 512 B, `tar` 432 B, `column` 525 B, `df` 10 B, `ls` 128 B — 13,903 bytes across 8 runs, none in the project's applets.
- Darwin `leaks`: same applet families (tail, dd, sha256sum, tar, column, df, ls), plus `check` 48 B at the time; `xxd`/`hexdump` disappeared once `bb_dump_free()` landed.
- With `FEATURE_CLEAN_UP=y` the same Linux suites drop to 0 leak reports for llm/coreutils, but `test.sh` still produces 24 reports (dd and others), and the xxd engine leaks until the free above exists. Enabling it costs size and does not reach zero.

## What zero means

- Zero for every process this project adds (peek, replace, files, checkpoint, plan, search, csv, file, diffstat, why, caps) and for the shared paths they use. All are fork-per-invocation `APPLET`s, not `NOFORK`, so nothing accumulates inside a long-lived shell.
- Not zero for the upstream multicall binary at exit. Those blocks are freed by the OS when the process exits; the risk of "leak" in a one-shot applet is academic, but LeakSanitizer counts them and an absolute "zero" claim across all 434 applets would be false until upstream adopts `FEATURE_CLEAN_UP`-style teardown everywhere.

```mermaid
flowchart TD
  R["run one applet"] --> Q{"project code?"}
  Q -->|yes| Z["0 leaks (fixed: usage table, replace slice, dump engine, -r dumper)"]
  Q -->|"upstream"| E{"exits after allocating?"}
  E -->|yes| L["LSan/leaks reports the dead-stack blocks<br/>tail/dd/sha256sum/tar/column/ls/df"]
  E -->|no| Z
```
