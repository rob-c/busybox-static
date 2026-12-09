---
title: "Darwin builds drop -Oz for -O2 -mcpu=apple-m1, and PCRE2 JIT needs sljit"
kind: "decision"
summary: "macOS targets skip Makefile.flags' size tuning and build at -O2 -mcpu=apple-m1 with -O3 vendor libs; PCRE2's JIT cannot be enabled because the release tarball has no deps/sljit."
tags: [build, flags, pcre2, sqlite, codegen, darwin]
created: "2026-12-08T21:43:31.959Z"
updated: "2026-12-08T21:43:31.959Z"
---
`src/Makefile.flags` tunes busybox for a Linux initramfs — `-Oz`, `-finline-limit=0`, `-fno-builtin-strlen`, `-fno-builtin-printf`, `-fno-guess-branch-probability`, `-falign-functions=1` — which is exactly backwards for a binary whose user-visible cost is the cold path of one applet. On a macOS target those are now skipped and `-O2 -mcpu=apple-m1` is appended instead, which took 25-30% off every cold start here. PCRE2's JIT is *not* usable: `pcre2_jit_compile.c` includes `../deps/sljit/...`, which the pcre2 release tarball does not ship.

```text
build.sh darwin-arm64
  CC="cc -arch arm64 -mmacosx-version-min=11.0"
  └─ make CC=...            src/Makefile.flags
       ├─ CC contains -mmacosx-version-min  →  DARWIN_LATENCY=1
       │     skips -Oz, -finline-limit=0, -fno-builtin-*, -fno-guess-branch-probability, -falign-*=1
       └─ CFLAGS += $(CONFIG_EXTRA_CFLAGS)     ← appended last, wins
             -O2 -mcpu=apple-m1              (never when COVERAGE=1)
  └─ vendor/build-vendor.sh  VENDOR_OPT=-O3 -mcpu=apple-m1   (parsers pinned to -O1)
```

## Where the flags go

- `src/Makefile.flags` sets `DARWIN_LATENCY := 1` when `$(CC)` contains `-mmacosx-version-min`, and every size-tuning line is wrapped in `ifeq ($(DARWIN_LATENCY),)`. Keep `-ffunction-sections -fdata-sections`: `-Wl,-dead_strip` needs them.
- `build.sh` appends `-O2 -mcpu=apple-m1` (arm64) through `CONFIG_EXTRA_CFLAGS`. It sits in an `elif` **after** the `COVERAGE=1` branch: coverage builds must stay `-O0` with no `-mcpu`.
- `vendor/build-vendor.sh`: `run_cc` takes `${VENDOR_OPT:--O2}`, defaulted to `-O3` (+`-mcpu=apple-m1` when `CC` mentions macOS), with generated tree-sitter `parser.c` pinned back to `-O1` via `VENDOR_OPT=-O1 run_cc …`.
- SQLite: `-DSQLITE_OMIT_PROGRESS_CALLBACK=1 -DSQLITE_DEFAULT_CACHE_SIZE=-16000`, plus `PRAGMA temp_store=MEMORY; PRAGMA cache_size=-32000; PRAGMA mmap_size=268435456;` right after `sqlite3_busy_timeout()` in `miscutils/index_applet.c` and `miscutils/sqlite_applet.c`.

## PCRE2 JIT: why it is off

`vendor/pcre2/` contains only `LICENCE.md` and `src/`; `pcre2_jit_compile.c` needs `vendor/pcre2/deps/sljit/sljit_src/sljitLir.c`, which pcre2 only ships in its git tree, so defining `SUPPORT_JIT` fails with `fatal error: '../deps/sljit/sljit_src/sljitLir.c' file not found`. `build-vendor.sh` sets `PCRE2_JIT_DEFINE=-DSUPPORT_JIT` only if that file exists, and `pcre2_jit_compile(re, PCRE2_JIT_COMPLETE)` is already called at both compile sites (`miscutils/search.c`, `miscutils/lua_applet.c`) with the return ignored — the interpreter path is unchanged, and the JIT turns itself on the day sljit is vendored.

## Checking it

`./build.sh darwin-arm64` then `./test.sh dist/darwin-arm64/bin/busybox` (201 checks) and `./tests/tier4-embedded.sh` (42) — both cover the lua/sqlite/zstd/PCRE2 behaviour a bad flag would break. `printf x | busybox sha256sum` must still print `2d711642…`.
