# Plan for `pi`: Ultra-Low-Latency Darwin Optimization (`busybox-static`)

> **Goal:** Cut Darwin (`darwin-arm64`) cold/warm startup latency, `busybox run` wrapper latency, shell loop latency, and hot agent-applet latency (`search`, `files`, `peek`, `replace`, `ast`, `index`, `job`, `sha256`, `lua`) to near the Apple Silicon XNU kernel floor — plus an optional resident coprocess mode for sub-millisecond (<0.25 ms) tool calls — with **zero regressions**, **clean patch series (`patches/0050+`)**, and **Linux builds still green**.

---

## 1. Measured Baselines on This Mac (`darwin-arm64`)

Measured with a `libSystem`-only `posix_spawn` + `waitpid` timer (`CLOCK_UPTIME_RAW`, 50–100 runs after 5 warmups) and `busybox bench`:

| Workload | Baseline p50 | Baseline p95 | Target (Waves 1–4) | Target (Wave 5 Resident) |
| --- | ---: | ---: | ---: | ---: |
| `/usr/bin/true` *(OS floor)* | 1.53 ms | 1.75 ms | — | — |
| Minimal C binary (`libSystem` only) | 1.98 ms | 2.24 ms | — | — |
| `darwin-arm64-pure true` (`libSystem` only) | 2.85 ms | 3.14 ms | **≤ 2.3 ms** | — |
| **`darwin-arm64 true`** *(default binary)* | **4.18 ms** | **4.51 ms** | **≤ 2.3 ms (-45%)** | **≤ 0.10 ms** |
| **`darwin-arm64 lua -e 'return 1+1'`** | **4.02 ms** | **4.35 ms** | **≤ 2.5 ms (-38%)** | **≤ 0.08 ms** |
| **`darwin-arm64 sh -c true`** | **4.98 ms** | **5.39 ms** | **≤ 2.9 ms (-42%)** | — |
| `sh` loop running 10× `busybox true` | **55.14 ms** | 57.23 ms | **≤ 3.5 ms (-94%)** | — |
| **`busybox run --compact-header -- /usr/bin/true`** | **11.15 ms** | **21.51 ms** | **≤ 4.5 ms / p95 ≤ 5.5 ms** | — |
| `files src/coreutils` | 4.39 ms | 5.01 ms | **≤ 2.6 ms** | **≤ 0.40 ms** |
| `peek -l 1:50 src/coreutils/run.c` | 4.41 ms | 4.74 ms | **≤ 2.5 ms** | **≤ 0.15 ms** |
| `search -c main src/coreutils` | 14.26 ms | 15.78 ms | **≤ 5.5 ms (-60%)** | **≤ 2.5 ms** |

---

## 2. Hard Rules for `pi`

1. **Patch hygiene is mandatory:** Every edit under `src/` MUST be captured as a clean incremental patch in `patches/` starting at **`0050-...`** (one patch per wave so each wave is bisectable and reviewable). Before editing any file in `src/`, snapshot its pre-edit copy to `/tmp/bb-base-005X/` so `diff -u --label a/... --label b/...` generates an exact patch. After every wave, verify:
   - `./dist/darwin-arm64/bin/busybox patchcheck -d patches` → `bad=0`
   - `./tests/patch-reconstruct.sh` → `files differing: 0`
2. **Never regress correctness or Linux:** After every wave, rebuild and verify:
   - `./build.sh darwin-arm64` (and `./build.sh linux-arm64` at the end of each wave that touches `src/` or `vendor/`)
   - `./test.sh ./dist/darwin-arm64/bin/busybox`
   - `./tests/bugfix-0.8.3.sh ./dist/darwin-arm64/bin/busybox`
   - `./tests/agent-ops.sh ./dist/darwin-arm64/bin/busybox` (and `reaper.sh`, `pty.sh`, `timeline-query.sh`, `tier4-embedded.sh` whenever `run.c` or `lua_applet.c` changes)
3. **Never measure with a `fork()`-heavy harness:** Use the compiled `libSystem`-only `posix_spawn` driver from Wave 0 for all process-launch benchmarks so `busybox bench`'s own `fork()` never contaminates numbers.
4. **Never lose `iostat`, `lsblk`, or `nslookup` on `darwin-arm64`:** Wave 1A removes their eager framework linkage via lazy `dlopen()`, NOT by disabling the applets. Explicitly test `iostat`, `lsblk`, and `nslookup` after Wave 1A.
5. **Respect `COVERAGE=1` builds:** Any optimization flags added to `build.sh` (`-O2`, `-flto=thin`, `-Wl,-order_file`, `-mcpu=apple-m1`) MUST be skipped when `COVERAGE=1` so `scripts/coverage.sh` keeps working cleanly.
6. **Do not commit or push** unless explicitly asked. Do not remove stale untracked coverage files created in the earlier session unless clearly temporary scratch in `/tmp`.
7. **Never run `killall5` with a live signal** on macOS (it is disabled on Darwin as of patch `0049`).

---

## 3. Wave-by-Wave Execution Plan

### Wave 0 — Reproducible Darwin Latency Benchmark Harness
**Goal:** Lock in exact, uncontaminated before/after measurements before touching any C or build code.

1. Create `scripts/bench-darwin.sh` (and a tiny helper `scripts/bench-driver.c` compiled into `build/bench-driver` with `cc -O2`, linking ONLY `libSystem.B.dylib`):
   - `bench-driver` takes `<runs> <warmup> <prog> [args...]`, spawns via `posix_spawn()` + `waitpid()`, measures each iteration with `clock_gettime(CLOCK_UPTIME_RAW)`, and prints `min`, `p50`, `p95`, `max` in ms (plus optional `--json`).
   - `scripts/bench-darwin.sh [binary] [--out results.json]` benchmarks:
     - `true` (100 runs)
     - `echo hello` (100 runs)
     - `lua -e 'return 1+1'` (50 runs)
     - `sh -c true` (50 runs)
     - `sh -c 'i=0; while [ $i -lt 20 ]; do $BB true; i=$((i+1)); done'` (10 runs)
     - `run --compact-header -- /usr/bin/true` (40 runs)
     - `run -t --compact-header -- $BB seq 1 5000` (10 runs)
     - `files src/coreutils` (20 runs)
     - `search -c main src/coreutils` (15 runs)
     - `search -c 'int\s+[a-z_]+\(' src/coreutils` (15 runs, regex)
     - `peek -l 1:50 --diff-hash src/coreutils/run.c` (20 runs)
     - `sha256sum` on a 16 MB temp file in `/tmp` (10 runs)
     - `index build` on `src/coreutils` (3 runs, cold + incremental)
     - `job start` + `job status --wait-for READY` on a fast `sh -c 'echo READY; sleep 0.5'` (10 runs)
     - `otool -L` dylib count & `DYLD_PRINT_INITIALIZERS=1` initializer count
2. Run `./scripts/bench-darwin.sh ./dist/darwin-arm64/bin/busybox --out build/bench-baseline.json` and save the baseline table.

---

### Wave 1 — Eliminate Startup Initializers & `busybox run` Bottlenecks (Biggest Win)
**Patch:** `patches/0050-darwin-lazy-dlopen-and-run-latency.patch`

#### Wave 1A: Lazy `dlopen()` for `IOKit`, `CoreFoundation`, and `libresolv`
- **Why:** Linking `-lresolv -framework IOKit -framework CoreFoundation` runs **381 extra `dyld` static initializers** on every launch (`CoreFoundation`, `libswiftCore`, `libswift_Concurrency`, `Network.framework` ~350 ctors, `CFOpenDirectory`, `Heimdal`, `LDAP`), adding **+1.0 to +1.3 ms** to every command.
- **Exact symbols to resolve lazily (verified via `nm -u`):**
  - `CoreFoundation` (`/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation`):
    - `CFGetTypeID`, `CFRelease`, `CFDictionaryGetTypeID`, `CFDictionaryGetValue`, `CFNumberGetTypeID`, `CFNumberGetValue`, `CFStringGetTypeID`, `CFStringGetCString`, `CFStringCreateWithCString`, `CFBooleanGetTypeID`, `CFBooleanGetValue`
    - **CRITICAL GOTCHA:** Replace every `CFSTR("...")` literal in `src/procps/iostat.c` and `src/util-linux/lsblk.c` with a helper using `p_CFStringCreateWithCString(NULL, "...", kCFStringEncodingUTF8)` (and `p_CFRelease()` it after use), because `CFSTR(...)` emits a compile-time `___CFConstantStringClassReference` link symbol that forces linking `CoreFoundation`! Use `NULL` for `kCFAllocatorDefault` and `0` (`MACH_PORT_NULL`) for `kIOMasterPortDefault`.
  - `IOKit` (`/System/Library/Frameworks/IOKit.framework/IOKit`):
    - `IOServiceMatching`, `IOServiceGetMatchingServices`, `IOIteratorNext`, `IORegistryEntryCreateCFProperty`, `IORegistryEntryGetChildIterator`, `IOObjectRelease`
  - `libresolv` (`/usr/lib/libresolv.9.dylib`, used in `src/networking/nslookup.c`):
    - `res_9_mkquery`, `res_9_ns_get16`, `res_9_ns_get32`, `res_9_ns_initparse`, `res_9_ns_name_uncompress`, `res_9_ns_parserr`
    - *(Or check if `nslookup.c` already defines `bb_ns_initparse`/`bb_ns_parserr` and only needs `res_9_mkquery` / `res_9_ns_name_uncompress` or all 6 via `dlopen`.)*
- **Build change (`build.sh`):**
  - Remove `-lresolv -Wl,-framework,IOKit -Wl,-framework,CoreFoundation` from `EXTRA_LDLIBS_BASE` on Darwin (`build.sh:244`).
- **Verification:**
  - `otool -L dist/darwin-arm64/bin/busybox` MUST show **only `/usr/lib/libSystem.B.dylib`** (1 dylib, 5 initializers instead of 386!).
  - Test `dist/darwin-arm64/bin/busybox iostat`, `lsblk`, and `nslookup -type=A localhost` (or `nslookup --help` + local query) to confirm lazy loading works cleanly with zero crashes.

#### Wave 1B: Fix the 4 Latency Bugs in `src/coreutils/run.c`
1. **Eliminate the 10–12 ms reap spin (`src/coreutils/run.c:3051-3071`):**
   - Currently, after `pump()` sees pipe EOF, `wait4(pid, &status, WNOHANG, &ru)` often races ahead of kernel process teardown and hits `sleep_ms(10)` (11–12 ms with macOS timer coalescing).
   - Fix: when `!m.timed_out && !m.cancelled && !m.idle_out`:
     - On `#ifdef __APPLE__`, use `kqueue()` + `EVFILT_PROC` (`NOTE_EXIT`) on `pid` with a 10 s timeout, then immediately call `wait4(pid, &status, WNOHANG, &ru)` (handling `ESRCH` if `pid` already exited before `kevent` registration by immediately calling `wait4`!). Zero polling, <0.05 ms wakeup!
     - On non-Darwin or fallback: try `wait4(pid, &status, WNOHANG, &ru)` first, and if still alive, use a short 1 ms backoff capped at 10 ms (or `SIGCHLD`-interruptible blocking `wait4`).
2. **Defer `spawn_reaper()` `fork()` (`src/coreutils/run.c:2936-2944` & `2200-2226`):**
   - Currently forks a second 14 MB process + closes 253 fds + `usleep(100ms)` + `SIGKILL`/`waitpid` on *every* command, even 2 ms commands!
   - Fix:
     - Only spawn the reaper once the child has been running longer than a short grace threshold inside `pump()` (e.g., `50 ms`, overridable via `BUSYBOX_REAPER_DELAY_MS=0` so `tests/reaper.sh` can still test immediate `SIGKILL` recovery — check `tests/reaper.sh` first so it stays 100% green without modification!).
     - Inside `spawn_reaper()` on `#ifdef __APPLE__`: replace `usleep(100 * 1000)` loop with `kqueue()` watching `EVFILT_PROC` (`NOTE_EXIT`) on `me` (`getppid()`). If `kevent` returns `ESRCH` (parent already gone), kill `-target_group` immediately; otherwise block at 0% CPU and kill within <0.2 ms when parent dies!
     - Also avoid blind `for (i = 3; i < 256; i++) close(i)`: mark internal pipes/log fds `FD_CLOEXEC` (or only close known open fds).
3. **Darwin `posix_spawn()` fast path for non-PTY `run` (`src/coreutils/run.c:2833`):**
   - When `!pty_mode` on `#ifdef __APPLE__`:
     - Build `posix_spawn_file_actions_t` (`adddup2` for `outp[1] -> 1`, `errp[1] -> 2`, stdin `/dev/null` or `opt_stdin` or `ctl_in_pipe[0] -> 0`, `addchdir_np` when `opt_cwd` is set), `posix_spawnattr_t` (`POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT`, `setpgroup(0)`), and construct the child `envp` array with `BUSYBOX_RUN_ID`, `BUSYBOX_RUN_DIR`, `BUSYBOX_RUN_CWD`, and `child_env[]`.
     - Launch with `posix_spawn()` (for `self_exe` shell mode) or `posix_spawnp()` (for `argv[0]`).
     - Keep the existing `fork()` path for `pty_mode` (needs `setsid()` + `TIOCSCTTY`) and non-Darwin.
4. **Inline stream stats + buffered `tl_append_live()` (`src/coreutils/run.c:739-753`, `3099-3128`):**
   - Track `out_bytes`, `err_bytes`, `out_lines`, `err_lines`, `out_binary`, `err_binary`, `out_final_nl`, `err_final_nl` directly inside `pump()` as chunks are read from the child pipes. Remove the post-run `stat()` + `run_scan_stream()` file re-opens when those streams were pumped normally.
   - Add a 16 KB buffer in `tl` (`tl.wbuf[16384]`, `tl.wlen`) so `tl_append_live()` appends header + line + `\n` into memory and flushes with a single `full_write()` when full, on `poll()` idle (`rc == 0`), or before closing `tl.fd`.
   - Avoid unconditionally allocating/opening `cwd` file when `!use_shell` (or only read it if `open()` succeeds).
- **Wave 1 Gate:** Run `scripts/bench-darwin.sh`, `test.sh`, `tests/reaper.sh`, `tests/pty.sh`, `tests/timeline-query.sh`, `tests/agent-ops.sh`, `tests/bugfix-0.8.3.sh`, `tests/patch-reconstruct.sh`, and `./build.sh linux-arm64`.
- **Expected after Wave 1:** `busybox true` **~2.85 ms** (-32%), `busybox run /usr/bin/true` **~4.0–4.8 ms p50 / ≤ 5.5 ms p95** (-60% to -75%).

---

### Wave 2 — Apple Silicon Codegen, HW SHA-256, PCRE2 JIT, ThinLTO & PGO
**Patch:** `patches/0051-darwin-hw-sha256-pcre2-jit-codegen.patch` (for `src/` changes) + updates to `build.sh` and `vendor/build-vendor.sh`.

1. **Fix Darwin compiler flags (`src/Makefile.flags` + `build.sh`):**
   - Currently `src/Makefile.flags` forces `-Oz -finline-limit=0 -fno-builtin-strlen -fno-builtin-printf -fno-guess-branch-probability -falign-functions=1 -falign-jumps=1 -falign-labels=1 -falign-loops=1`!
   - On Darwin (`COVERAGE != 1`):
     - Compile with `-O2 -mcpu=apple-m1` (for `arm64`) / `-O2` (for `x86_64`), and skip `-Oz`, `-finline-limit=0`, `-fno-builtin-strlen`, `-fno-builtin-printf`, `-fno-guess-branch-probability`, and `-falign-*=1`.
     - Add `-fvisibility=hidden` to `vendor/build-vendor.sh` for Darwin so vendor symbols don't bloat the Mach-O symbol/export tables.
     - Test **`-flto=thin`** across `src/` + `vendor/libbb_vendor.a` on Darwin (with `-Wl,-dead_strip` and `-Wl,-cache_path_lto,$BUILD/lto-cache`). Keep `NO_LTO=1` escape hatch and always skip LTO when `COVERAGE=1`.
2. **Hardware SHA-256 on Darwin (`src/libbb/hash_md5_sha.c`):**
   - On `#if defined(__APPLE__) && defined(__aarch64__)`, accelerate `sha256_begin`/`sha256_hash`/`sha256_end` using `<CommonCrypto/CommonDigest.h>` (`CC_SHA256_Init`/`Update`/`Final` — lives inside `libSystem.B.dylib`, verified **zero extra dylibs**) OR direct ARMv8 Crypto intrinsics (`__ARM_FEATURE_CRYPTO` via `-mcpu=apple-m1`).
   - Verify exact output matches `sha256sum`, `peek --diff-hash`, `replace --sha256`, `files --sha256`, `snapshot`, `checkpoint`, and `index`.
   - **Expected win:** 8–15× faster SHA-256 (~1.5–2.5 GB/s vs ~180 MB/s scalar C).
3. **Enable PCRE2 JIT & `-O3` on hot vendor libraries (`vendor/build-vendor.sh` + `src/` PCRE2 callers):**
   - In `vendor/build-vendor.sh`:
     - Compile Lua 5.4, SQLite 3, zstd, libyaml, `ts_runtime.o`, and tree-sitter `scanner.c` with `-O3` (plus `-mcpu=apple-m1` on Darwin arm64). Keep giant tree-sitter `parser.c` tables at `-O1`.
     - Add `-DSQLITE_USE_ALLOCA=1 -DSQLITE_OMIT_PROGRESS_CALLBACK=1 -DSQLITE_DEFAULT_CACHE_SIZE=-16000` to SQLite.
     - For PCRE2 on Darwin arm64: pass `-DSUPPORT_JIT` (check `vendor/pcre2/src/config.h` so `SUPPORT_JIT` isn't overridden). In PCRE2 call sites (`src/miscutils/search.c`, `src/editors/replace.c`, `src/miscutils/lua_applet.c`, `src/miscutils/brief.c`), call `pcre2_jit_compile(re, PCRE2_JIT_COMPLETE)` right after `pcre2_compile()` (ignore return error so it falls back cleanly to interpreter if `MAP_JIT` is blocked in a restricted sandbox, and pass `pcre2_jit_match()` when JIT succeeded!).
     - Test inside the macOS sandbox too! (Verify whether `MAP_JIT` works under Seatbelt/sandbox; if JIT compile fails under sandbox, graceful fallback to `pcre2_match()` MUST work transparently with zero errors.)
4. **PGO + Linker Order File (`PGO=1 ./build.sh darwin-arm64`):**
   - Add `PGO=1` support in `build.sh` using Apple Clang `-fprofile-instr-generate` (training on `scripts/bench-darwin.sh` + `test.sh` + `tests/agent-ops.sh`), merging with `xcrun llvm-profdata`, and rebuilding with `-fprofile-instr-use=...`.
   - Generate a `scripts/darwin-order-file.txt` passed via `-Wl,-order_file,...` packing hot startup & dispatch symbols (`_main`, `_lbb_prepare`, `_find_applet_by_name`, `_run_applet_and_exit`, `_busybox_main`, `_ash_main`, `_lua_main`, `_run_main`, `_peek_main`, `_replace_main`) into the first 2–4 16 KB pages of `__TEXT,__text`.
   - Benchmark `MACOS_MIN=12.0` (`LC_DYLD_CHAINED_FIXUPS`) vs `11.0` (`LC_DYLD_INFO_ONLY`) and record exact delta in the report (keep `11.0` default unless `12.0` gives a clear >0.15 ms win or user opts in).
- **Wave 2 Gate:** Run `scripts/bench-darwin.sh`, `test.sh`, `tests/bugfix-0.8.3.sh`, `tests/tier4-embedded.sh`, `tests/agent-ops.sh`, `tests/patch-reconstruct.sh`, and `./build.sh linux-arm64`.

---

### Wave 3 — Shell `NOFORK`/`NOEXEC` & Universal `posix_spawn` on Darwin
**Patch:** `patches/0052-darwin-posix-spawn-and-shell-nofork.patch`

1. **Replace `fork()` / deprecated `vfork()` with `posix_spawn()` on Darwin:**
   - `src/libbb/vfork_daemon_rexec.c`: implement `spawn()` via `posix_spawnp()` under `#ifdef __APPLE__` (eliminates deprecated `vfork()` warnings and `fork()` overhead across `xargs`, `find -exec`, `tar`, `watch`, `timeout`, `ash`).
   - `src/miscutils/bench.c`: replace `fork()` + `execvp()` with `posix_spawnp()` on Darwin.
   - `src/miscutils/waitfor.c` and `src/miscutils/job.c`: use `posix_spawnp()` where no post-fork custom setup prevents it.
2. **Safe `NOFORK` / `NOEXEC` in `ash` (`build.sh` + `src/shell/ash.c`):**
   - Enable `CONFIG_FEATURE_SH_NOFORK=y` in `build.sh` (keep `CONFIG_FEATURE_SH_STANDALONE=n` by default so external tools on `PATH` like `rg`, `fd`, `jq` are NEVER shadowed!).
   - In `src/shell/ash.c`, when a command resolves via `PATH` to a symlink pointing to `self_exe` (or when invoked explicitly as `busybox <applet>` or when `BB_STANDALONE=1` is set in env), dispatch `APPLET_IS_NOFORK` applets (`true`, `false`, `echo`, `printf`, `test`, `[`, `basename`, `dirname`, `pwd`, `mkdir`, `rm`, `rmdir`, `cat`, `wc`, `cut`, `tr`, `head`, `tail`, `seq`, `sleep`, `env`, `which`, etc.) directly in-process without `fork()`/`execve()`!
   - **Test carefully:** Run `tests/cov-shell-lineedit.sh`, `test.sh`, `tests/bugfix-0.8.*.sh`, and upstream `ash_test` to confirm zero signal/fd/cwd/exit-code leaks in `NOFORK` dispatch!
- **Expected win:** `sh` loop running 20× `busybox` applets drops from **~100 ms → ~3–5 ms (~20–30× faster)**; `xargs` / `find -exec` spawns cut by ~30–40%.

---

### Wave 4 — APFS Directory Walkers, `kqueue` Event Waiters, Tree-Sitter & SQLite Hot Paths
**Patch:** `patches/0053-darwin-apfs-kqueue-ast-sqlite-fastpaths.patch`

1. **`d_type` + `fstatat()` + Darwin `getattrlistbulk()` directory walks:**
   - Audit and optimize:
     - `src/miscutils/files.c` (`walk()`)
     - `src/miscutils/search.c`
     - `src/miscutils/codestat.c`
     - `src/miscutils/index_applet.c` (`idx_walk_dir()`)
     - `src/miscutils/ast.c`
     - `src/coreutils/run.c` (`eff_walk()`)
   - First: check `de->d_type` (`DT_DIR`/`DT_REG`/`DT_LNK`) and evaluate `bb_gitignore_match()` + `--glob` / `--exclude` / `--type` filters **BEFORE** calling `lstat()`. When stat metadata is needed, use `fstatat(dirfd(d), de->d_name, &st, AT_SYMLINK_NOFOLLOW)`.
   - Second (Darwin APFS): add a clean shared helper `src/libbb/darwin_dirwalk.c` using `getattrlistbulk()` (`ATTR_CMN_NAME | ATTR_CMN_OBJTYPE | ATTR_FILE_DATALENGTH | ATTR_CMN_MODTIME`) so `files`, `search`, `codestat`, `index`, and `eff_walk` fetch an entire directory's names + types + sizes + mtimes in **1 syscall per directory** on macOS!
2. **`kqueue()` in `job.c` & `waitfor.c`:**
   - `src/miscutils/job.c` (`L405`, `L633`): replace `usleep(25*1000)` / `usleep(10*1000)` loops in `job start` and `job status --wait-for` with Darwin `kqueue()` watching `EVFILT_VNODE` (`NOTE_WRITE | NOTE_EXTEND`) on the job log fd + `EVFILT_PROC` (`NOTE_EXIT`) on child pid.
   - `src/miscutils/waitfor.c`: use `kqueue()` `EVFILT_VNODE` on parent dir for `--file` / `--glob` readiness instead of sleeping.
   - **Expected win:** `job wait_for` and `waitfor --file` latency drops from **10–25 ms → <0.2 ms**.
3. **Reuse `TSParser *`, `mmap()` read-only scans, and SQLite fast PRAGMAs:**
   - `src/miscutils/index_applet.c` (`L206-214`) & `src/miscutils/ast.c` (`L385,438,581`): allocate `TSParser *` **once** per walk and reuse it across files (only call `ts_parser_set_language()` when `lang != last_lang`), freeing once at the end.
   - In `index_applet.c`: check cached `(mtime, bytes)` from SQLite `files` table **before** reading the file and computing SHA-256 — makes incremental `index build` skip unchanged files with zero file reads!
   - Add `PRAGMA mmap_size=268435456; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-32000;` to SQLite initialization in `index_applet.c` and `sqlite_applet.c`.
   - Use `mmap()` + `madvise(MADV_SEQUENTIAL)` for read-only files ≥ 16 KB in `search.c`, `peek.c`, `codestat.c`, and `index_applet.c`.
- **Wave 4 Gate:** Run `scripts/bench-darwin.sh`, `test.sh`, `tests/tier3-coding-applets.sh`, `tests/tier4-embedded.sh`, `tests/agent-ops.sh`, `tests/bugfix-0.8.*.sh`, `tests/patch-reconstruct.sh`, and `./build.sh linux-arm64`.

---

### Wave 5 (Optional Architecture Extension) — Sub-100 µs Resident Worker (`busybox lua --server` / `serve`)
**Patch:** `patches/0054-resident-lua-worker-mode.patch`

> Only start Wave 5 after Waves 0–4 are verified and benchmarked.

1. Add `busybox lua --server` (stdio line-delimited JSON coprocess; optional `--socket PATH` Unix-domain socket with `getpeereid()` same-UID check and `--idle-exit SECS`):
   - Request NDJSON: `{"id":1,"code":"return bb.readfile(...)","cwd":"/path"}` (or `{"id":2,"applet":"peek","argv":["-l","1:50","file.c"]}`).
   - Response NDJSON: `{"id":1,"ok":true,"stdout":"...","stderr":"...","rc":0,"us":74}`.
   - Keeps one warm Lua 5.4 VM (resetting a fresh per-request `_ENV` sandbox table inheriting read-only `bb` + stdlib), reusable `TSParser *`, and cached compiled PCRE2 JIT patterns in memory.
2. Benchmark 200 back-to-back calls over the resident pipe/socket in `scripts/bench-darwin.sh`:
   - Target: **p50 ≤ 0.15 ms (150 µs)** for `lua` + `bb.readfile`/`bb.glob`/`bb.json_decode`/`bb.ast` — a **30–60×** latency cut over spawning a fresh process.
3. Add `tests/resident-server.sh` testing isolation (per-request `_ENV`, cwd restore, error recovery, idle timeout, same-UID socket permissions, no fd leaks).

---

## 4. Final Deliverables Expected from `pi`

1. `scripts/bench-darwin.sh` + `scripts/bench-driver.c` and a before/after markdown comparison table saved to `build/darwin-latency-results.md`.
2. Clean incremental patches `patches/0050-...` through `patches/0053-...` (and `0054-...` if Wave 5 is included), with:
   - `patchcheck -d patches` → `bad=0`
   - `./tests/patch-reconstruct.sh` → `files differing: 0`
3. Rebuilt `dist/darwin-arm64/bin/busybox` (linking **only** `/usr/lib/libSystem.B.dylib`, 5 dyld initializers) and `dist/linux-arm64/bin/busybox`.
4. All verification suites passing with 0 failures (`test.sh`, `bugfix-0.8.1..3.sh`, `reaper.sh`, `pty.sh`, `timeline-query.sh`, `agent-ops.sh`, `tier3-coding-applets.sh`, `tier4-embedded.sh`), plus explicit verification of `iostat`, `lsblk`, and `nslookup`.

---

## 5. Copy-Paste Prompt for `pi`

```text
Read DARWIN-LATENCY-PLAN.md in full and execute Waves 0 through 4 in order (then ask before starting Wave 5, or proceed through Wave 5 if you have runway).
Follow every Hard Rule in Section 2 strictly:
- Snapshot pre-edit src/ files before each wave and generate one clean incremental patch per wave starting at patches/0050-*.patch.
- Verify patchcheck, tests/patch-reconstruct.sh, test.sh, tests/bugfix-0.8.3.sh, tests/reaper.sh, tests/pty.sh, tests/agent-ops.sh, and ./build.sh linux-arm64 after each wave.
- Record before/after numbers from scripts/bench-darwin.sh after every wave into build/darwin-latency-results.md.
- Do not commit or push.
```
