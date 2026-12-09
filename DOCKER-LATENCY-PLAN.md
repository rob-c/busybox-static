# Plan for `pi`: Ultra-Low-Latency Docker Guests on Darwin (`busybox-static`)

> **Goal:** Optimize `dist/linux-arm64/bin/busybox` (and `dist/linux-amd64/bin/busybox`) for ultra-low latency inside Linux Docker guests running on macOS Apple Silicon (Docker Desktop VirtioFS / OrbStack / Colima / Lima), attacking the four real bottlenecks:
> 1. **VirtioFS bind-mount syscall explosion** (double `lstat()`, missing `d_type`, 4 KB buffers, SQLite WAL/mmap on FUSE),
> 2. **Linux polling paths** left behind by Darwin patches `0050`–`0052` (`pidfd_open`, `PR_SET_PDEATHSIG`, `inotify`, buffered `run.c` timeline + inline stream scan),
> 3. **Linux ELF codegen & crypto** (drop `-Oz` pessimizations, runtime `HWCAP_SHA2` ARMv8 Crypto SHA-256, drop 231 KB `.eh_frame`, `--gc-sections` / ThinLTO / symbol ordering),
> 4. **Cross-platform `ash` self-exec `NOFORK`** + an optional **persistent stdio NDJSON coprocess (`busybox lua --server`)** to bypass Docker Desktop's 25–80 ms `docker exec` overhead.

---

## 1. Current State & Codebase Findings (Post-`patches/0052`)

`patches/0050`–`0052` already fixed Darwin lazy `dlopen`, Darwin `kqueue` reaping/reaper, Darwin `-O2 -mcpu=apple-m1`, `-O3` vendor libs, SQLite pragmas, and Darwin `posix_spawnp`. Almost all of that was `#ifdef __APPLE__` / `DARWIN_LATENCY`-only, leaving the Linux static musl ELF (`dist/linux-arm64/bin/busybox`, 15.69 MB) with:

- **Double `lstat()` + missing `d_type` pre-filtering** in `src/miscutils/search.c:370–448`, `src/miscutils/index_applet.c:154–255`, `src/miscutils/codestat.c:160–195`, `src/miscutils/ast.c:492–525`, plus un-filtered `lstat()` in `src/miscutils/files.c:131` and `src/coreutils/run.c:626` (`eff_walk`). On a VirtioFS bind mount (50–300 µs per `lstat`), this causes **2× VM exits per searched file + 1 VM exit per gitignored/filtered file**.
- **4 KB I/O buffers:** `build/linux-arm64/.config:107` has `CONFIG_FEATURE_COPYBUF_KB=4`, `src/miscutils/files.c:191` has `char buf[4096]`, and `src/coreutils/run.c:671` has `char buf[8192]` — turning a 16 MB read over VirtioFS into **4,096 FUSE round-trips** instead of 64–256.
- **VirtioFS-hostile SQLite pragmas:** `0051` unconditionally sets `PRAGMA journal_mode=WAL; PRAGMA mmap_size=268435456;` in `index_applet.c` and `sqlite_applet.c`, which causes severe FUSE `-shm` mmap / `fdatasync` overhead when a DB lives on a VirtioFS bind mount (`statfs().f_type == 0x65735546`, `FUSE_SUPER_MAGIC`). `index_applet.c:206` also allocates/frees `ts_parser_new()` per file and re-hashes unchanged files.
- **Linux polling in `run.c`, `job.c`, `waitfor.c`:**
  - `src/coreutils/run.c:282` (`reap_wait`) falls back to `sleep_ms(1)` on Linux instead of `pidfd_open()` + `poll()`.
  - `src/coreutils/run.c:2387–2391` (`spawn_reaper`) falls back to `usleep(100 * 1000)` on Linux instead of `pidfd_open(me)` / `prctl(PR_SET_PDEATHSIG)`.
  - `src/coreutils/run.c:858` (`tl_append_live`) still does **3 `full_write()` syscalls per output line**, and `run_scan_stream()` (`run.c:667`) re-opens and re-reads `stdout`/`stderr` from disk after `pump()`.
  - `src/miscutils/job.c:405,633` still polls with `usleep(25*1000)` and `usleep(10*1000)` on Linux instead of `inotify` + `pidfd_open()`.
- **Linux size-pessimized codegen & scalar SHA-256:**
  - `src/Makefile.flags:55–100` still compiles Linux with `-Oz`, `-finline-limit=0`, `-fno-builtin-strlen`, `-fno-builtin-printf`, `-fno-guess-branch-probability`, and `-falign-*=1`.
  - `src/libbb/hash_md5_sha.c:17` only compiles `SHA256_HWACCEL` for `__i386__ || __x86_64__` (pure scalar C on `aarch64` despite `CONFIG_SHA256_HWACCEL=y`).
  - `dist/linux-arm64/bin/busybox` carries **231 KB of dead `.eh_frame` / `.eh_frame_hdr`** from `vendor/libbb_vendor.a`.
- **Shell `NOFORK` still off** (see `docs/discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md`).

---

## 2. Hard Rules for `pi`

1. **Generate patches ONLY from the applied patch series (never from a hand-edited base):**
   Follow `docs/gotchas/patch-bases-come-from-the-applied-series-not-a-hand.md` for every wave (`patches/0053-...` through `patches/0057-...`):
   ```sh
   rm -rf /tmp/bb-series && mkdir -p /tmp/bb-series/tree
   git -C src archive HEAD | tar -x -C /tmp/bb-series/tree
   (cd /tmp/bb-series/tree && for p in "$PWD"/patches/*.patch; do patch -p1 -N --no-backup-if-mismatch < "$p"; done)
   # diff /tmp/bb-series/tree/<file> src/<file> with diff --git + a/ b/ headers
   ```
   After every wave, verify:
   - `./dist/darwin-arm64/bin/busybox patchcheck -d patches` → `bad=0`
   - `./tests/patch-reconstruct.sh` → `files differing: 0`
2. **Docker daemon recovery:** Docker may be stopped when you start. See `docs/gotchas/docker-daemon-recovery-open-a-docker-and-poll-docker-info.md` (`open -a Docker` and poll `docker info` up to 45 s; if Docker is unavailable in your environment, still verify builds + Darwin tests + note the Docker benchmark step clearly).
3. **Never break Darwin, Linux `amd64`, or `COVERAGE=1`:**
   - Every wave touching `src/`, `build.sh`, or `vendor/build-vendor.sh` MUST rebuild and verify:
     - `./build.sh linux-arm64`
     - `./build.sh darwin-arm64`
     - `./test.sh ./dist/darwin-arm64/bin/busybox`
     - `./tests/bugfix-0.8.3.sh ./dist/darwin-arm64/bin/busybox`
     - `./tests/agent-ops.sh ./dist/darwin-arm64/bin/busybox`
     - When Docker is up: run `test.sh`, `tests/reaper.sh`, `tests/bugfix-0.8.3.sh`, `tests/cov-run-log-job.sh`, `tests/tier3-coding-applets.sh`, and `tests/tier4-embedded.sh` **inside a `linux/arm64` Docker container** against `/work/dist/linux-arm64/bin/busybox`!
   - Keep `COVERAGE=1` strictly `-O0 -g` without `-flto=thin` or `-mcpu=...`.
4. **Stay portable on `linux-arm64`:** Default `linux-arm64` MUST run on any ARMv8-A Linux host (use runtime `getauxval(AT_HWCAP)` gating for ARMv8 Crypto SHA-256 rather than requiring `+crypto` globally). Provide an optional `LINUX_CPU=apple-m1` env override in `build.sh` for dedicated Apple Silicon VM builds.
5. **Respect VirtioFS semantics:** Never assume guest `inotify` receives macOS host-side edits on a VirtioFS mount (`FUSE_SUPER_MAGIC = 0x65735546`). Gate `inotify` file watching on `!bb_is_fuse_path()` (guest-side `job.c` logs in `/tmp` are local FS, so `inotify` works there!).
6. **Do not commit or push** unless explicitly asked.

---

## 3. Wave-by-Wave Execution Plan

### Wave 0 — Dual-FS Docker-on-Darwin Benchmark Harness
**Goal:** Reproducible side-by-side latency numbers on **VM-local FS (`/tmp`)** AND **VirtioFS bind mounts (`/work`, `/virtio`)**.

1. Create `scripts/bench-docker-guest.sh`:
   - Cross-compile `scripts/bench-driver.c` statically for Linux:
     ```sh
     zig cc -target aarch64-linux-musl -static -O2 scripts/bench-driver.c -o build/bench-driver-linux-arm64
     ```
     *(If `scripts/bench-driver.c` uses `CLOCK_UPTIME_RAW`, `#ifdef __APPLE__` it and use `CLOCK_MONOTONIC` on Linux!)*
   - Check `docker info` (print a clear hint if Docker isn't running).
   - Run a `linux/arm64` container (`alpine:latest` or `debian:bookworm-slim` — or any local cached arm64 image, mounting `$PWD:/work:ro` and a temp host dir `$TMPDIR/bb-virtio-bench:/virtio`) measuring:
     - **VM-local (`/tmp`):**
       - OS floor (`/bin/true`)
       - `busybox true` (100 runs), `echo hello` (100), `lua -e 'return 1+1'` (50), `sh -c true` (50)
       - `sh` loop 20× `busybox true` (10)
       - `run --compact-header -- /bin/true` (40)
       - `run -t --compact-header -- busybox seq 1 5000` (10)
       - `sha256sum` on a 16 MB file in `/tmp` (10)
       - `job start` + `job status --wait-for READY` on `sh -c 'echo READY; sleep 0.5'` (10)
     - **VirtioFS bind mount (`/work` & `/virtio`):**
       - `files /work/src/coreutils` (15)
       - `search -c main /work/src/coreutils` (10)
       - `codestat /work/src/coreutils` (10)
       - `peek -l 1:50 --diff-hash /work/src/coreutils/run.c` (15)
       - `sha256sum` on a 16 MB file on `/virtio` (10)
       - `index build` on `/work/src/coreutils` with `-d /virtio/idx.db` (cold + incremental) vs `-d /tmp/idx.db`
     - **Host→Guest `docker exec` overhead:**
       - 20× `docker exec <cid> /work/dist/linux-arm64/bin/busybox lua -e 'return 1+1'`
2. Save baseline to `build/docker-latency-results.md` (with `os floor` column, matching `build/darwin-latency-results.md`).

---

### Wave 1 — VirtioFS Syscall Elimination, 64 KB Buffers, `TSParser` Reuse & FUSE-Aware SQLite
**Patch:** `patches/0053-virtiofs-dirwalk-buffers-and-sqlite.patch`

1. **Add `src/libbb/fuse_detect.c` (+ header decl in `include/libbb.h` & entry in `libbb/Kbuild.src`):**
   - `int FAST_FUNC bb_is_fuse_path(const char *path)`:
     - On `#ifdef __linux__`: call `statfs(path, &sf)` (if `ENOENT`, retry on parent directory); return `1` if `sf.f_type == 0x65735546 /* FUSE_SUPER_MAGIC */ || sf.f_type == 0x01021997 /* V9FS_MAGIC */`, else `0`.
     - On non-Linux: return `0`.
2. **Eliminate double `lstat()` + add `d_type`-first filtering + `fstatat()`/`openat()` in all 6 walkers:**
   - `src/miscutils/search.c`:
     - Replace `char **names` with `struct { char *name; unsigned char dtype; } *ents` so `de->d_type` is preserved through `qsort()`.
     - Run `bb_gitignore_match()`, `--exclude`, and `--glob` using `dtype` (`DT_DIR`/`DT_REG`/`DT_LNK`; only call `fstatat(dirfd, name, &cst, AT_SYMLINK_NOFOLLOW)` when `dtype == DT_UNKNOWN` or `DT_LNK`) **before** recursing!
     - Pass known `dtype` (or `dirfd` + `name` for `openat()`) into the child call so `search_path()` **never calls `lstat()` a second time**!
   - `src/miscutils/index_applet.c`:
     - Pass `const struct stat *st` from `idx_walk_dir()` into `index_file()` so `index_file()` does **not** call `lstat()` again!
     - Check `de->d_type` + `bb_gitignore_match()` before `fstatat(dirfd, ...)`.
     - **Hoist `TSParser *` out of `index_file()`** into `struct idx_ctx` (`ic->parser`, `ic->last_lang`); allocate once, call `ts_parser_set_language()` only when `lang != ic->last_lang`, delete once after walk.
     - **Incremental `(mtime, bytes)` fast-path:** prepare `SELECT sha256, mtime, bytes FROM files WHERE path=?` and if `mtime == (long long)st->st_mtime && bytes == (long long)st->st_size`, skip `open()`/`read()`/SHA-256/tree-sitter completely! *(Confirm incremental tests in `tests/tier3-coding-applets.sh` and `tests/cov-code-ast-index.sh` still pass — note if a test modifies a file within the same 1-second mtime tick with the same byte length, check `st_mtim.tv_nsec` or guard same-second edits where `st->st_mtime >= now_t - 1` by still reading/hashing! That guarantees zero stale-mtime test flakes!)*
   - `src/miscutils/codestat.c` & `src/miscutils/ast.c`:
     - Same `d_type`-first + single `fstatat()` + `TSParser *` reuse in `ast.c`.
   - `src/miscutils/files.c` & `src/coreutils/run.c` (`eff_walk`):
     - Check `de->d_type`, `bb_gitignore_match()`, `--glob`, `--exclude`, `--type` before `fstatat()`. In `files.c`, skip `fstatat()` entirely when plain-text listing doesn't need size, mtime, `--since`, `--sha256`, or JSON metadata!
3. **Scale I/O buffers from 4 KB → 64 KB:**
   - In `build.sh`: set `CONFIG_FEATURE_COPYBUF_KB=64` in `EXTRA_CONFIG` (both Linux and Darwin).
   - Bump `char buf[4096]` → `65536` (heap or static/stack-safe) in `src/miscutils/files.c` (`hash_file`), `src/coreutils/run.c` (`pump` read buffer & `run_scan_stream`), and check `src/coreutils/md5_sha1_sum.c` read buffer (`bb_copyfd`/buffer size).
4. **FUSE/VirtioFS-safe SQLite pragmas (`src/miscutils/index_applet.c` & `src/miscutils/sqlite_applet.c`):**
   - Check `bb_is_fuse_path(db_path)`:
     - On local FS (`!is_fuse`): keep `PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-32000; PRAGMA mmap_size=268435456;`.
     - On FUSE/VirtioFS (`is_fuse`): set `PRAGMA mmap_size=0; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-32000;` and for `index build` write mode use `PRAGMA journal_mode=MEMORY; PRAGMA locking_mode=EXCLUSIVE; PRAGMA synchronous=OFF;` inside the build transaction (avoiding FUSE `-wal`/`-shm` mmap stalls and per-commit `fdatasync` overhead).
- **Wave 1 Gate:** Rebuild `linux-arm64` + `darwin-arm64`, run `scripts/bench-docker-guest.sh` (if Docker up) + `test.sh` + `tests/tier3-coding-applets.sh` + `tests/cov-code-ast-index.sh` + `tests/bugfix-0.8.3.sh` + `patchcheck` + `tests/patch-reconstruct.sh`.

---

### Wave 2 — Linux Native Kernel Fast Primitives (`pidfd_open`, `PR_SET_PDEATHSIG`, `inotify`) & `run.c` I/O
**Patch:** `patches/0054-linux-pidfd-pdeathsig-inotify-and-run-io.patch`

1. **`reap_wait()` on Linux via `pidfd_open()` + `poll()` (`src/coreutils/run.c:229–285`):**
   - Under `#elif defined(__linux__)`:
     - Call `syscall(__NR_pidfd_open, pid, 0)` (define `#ifndef __NR_pidfd_open / #define __NR_pidfd_open 434 / #endif`, identical on both `aarch64` and `x86_64` Linux!).
     - If `pfd >= 0`, `poll(&pf, 1, remaining_ms)` (clamped to 1000 ms), `close(pfd)`, and loop immediately to `wait4(pid, status, WNOHANG, ru)`.
     - If `pidfd_open` fails with `ESRCH`, loop immediately to `wait4` without sleeping; only fall back to `sleep_ms(1)` on `ENOSYS`/`EPERM`.
2. **`spawn_reaper()` on Linux via `pidfd_open(me)` + `PR_SET_PDEATHSIG` (`src/coreutils/run.c:2337–2394`):**
   - Under `#elif defined(__linux__)`:
     - First try `pidfd_open(me, 0)`: immediately verify `if (getppid() != me) { close(pfd); kill(-target_group, SIGKILL); _exit(0); }` to close the fork/reparent race, then block in `poll(&pf, 1, -1)` at 0% CPU until the parent exits, then `kill(-target_group, SIGKILL); _exit(0);`.
     - Also set `prctl(PR_SET_PDEATHSIG, SIGTERM)` as belt-and-suspenders (with a handler that kills `-target_group` and `_exit(0)`) if `pidfd_open` returns `ENOSYS`.
     - Replace the fd-closing loop on Linux with `syscall(__NR_close_range, 3U, ~0U, 0U)` (`#ifndef __NR_close_range / #define __NR_close_range 436 / #endif`) falling back to the `EBADF`-bounded loop on `ENOSYS`.
3. **Buffered `tl_append_live()` + inline stream stats in `src/coreutils/run.c` (benefits BOTH Linux and Darwin!):**
   - Add a 16 KB buffer to `tl` (`char wbuf[16384]; size_t wlen;`) with `tl_flush_live()`. Flush when full, when `pump()` sees `poll()` idle (`rc == 0`), and before `close(tl.fd)`. Cuts 30,000 `write()` syscalls per 10k lines to ~40.
   - Track `out_bytes`, `err_bytes`, `out_lines`, `err_lines`, `out_binary`, `err_binary`, `out_final_nl`, `err_final_nl` inline inside `pump()` as bytes arrive from the child pipes — eliminating post-run `stat()` + `run_scan_stream()` disk re-opens on lines 3099–3128!
   - **Verify carefully** with `tests/agent-ops.sh` (1,299 checks), `tests/timeline-query.sh`, `tests/pty.sh`, `tests/reaper.sh`, `tests/cov-run-log-job.sh`, and `tests/bugfix-0.8.*.sh` on both Darwin and Linux Docker!
4. **Event-driven `inotify` + `pidfd_open()` in `src/miscutils/job.c` & `src/miscutils/waitfor.c`:**
   - In `src/miscutils/job.c`:
     - On Linux (`!bb_is_fuse_path(root)`):
       - Ready-file wait (`L632`): `inotify_init1(IN_CLOEXEC | IN_NONBLOCK)` + `inotify_add_watch(ifd, jdir, IN_CREATE | IN_MOVED_TO | IN_CLOSE_WRITE)` + `poll()` (re-checking `stat(readyf)` right after adding watch to prevent missed-event race!).
       - `wait_for` / `wait_regex` loop (`L405`): `poll()` on `inotify` (`IN_MODIFY` on stdout/stderr logs) + `pidfd_open(child_pid, 0)` so either new output or child exit wakes in **<0.1 ms** instead of 25 ms!
     - Keep `usleep` fallback when `bb_is_fuse_path(root)` is true or `inotify`/`pidfd_open` returns error.
   - In `src/miscutils/waitfor.c`:
     - On Linux for `--file` / `--glob` when `!bb_is_fuse_path(parent_dir)`: watch parent dir with `inotify` (`IN_CREATE | IN_MOVED_TO | IN_ATTRIB`), waking in **<0.1 ms**!
     - On VirtioFS/FUSE (`bb_is_fuse_path(parent_dir)`): keep polling, using adaptive 2 ms → 10 ms → 25 ms backoff so host-side macOS file writes are still caught promptly without pegging CPU.
- **Wave 2 Gate:** Rebuild `linux-arm64` + `darwin-arm64`; run `tests/reaper.sh`, `tests/pty.sh`, `tests/timeline-query.sh`, `tests/cov-run-log-job.sh`, `tests/agent-ops.sh`, `tests/bugfix-0.8.3.sh` (both Darwin & Docker `linux/arm64`), `patchcheck`, `tests/patch-reconstruct.sh`, and re-run `scripts/bench-docker-guest.sh`.

---

### Wave 3 — Linux Codegen (`-O2`), ARMv8 `HWCAP_SHA2` Crypto SHA-256 & Static ELF Optimization
**Patch:** `patches/0055-linux-codegen-arm64-hw-sha256-elf-layout.patch` + `build.sh` / `vendor/build-vendor.sh`

1. **Drop `-Oz` pessimizations for Linux builds too (`src/Makefile.flags` + `build.sh`):**
   - In `src/Makefile.flags`: replace `DARWIN_LATENCY` with `LATENCY_BUILD` (triggered if `LATENCY_BUILD=1` OR `CC` contains `-mmacosx-version-min`).
   - In `build.sh`: for Linux non-coverage builds (`COVERAGE != 1`), pass `LATENCY_BUILD=1` to `make` and append `-O2` to `EXTRA_CFLAGS_VAL` (and if `LINUX_CPU` is set, e.g. `LINUX_CPU=apple-m1`, append `-mcpu=$LINUX_CPU` to both `EXTRA_CFLAGS_VAL` and `VENDOR_CC`).
2. **Runtime-dispatched ARMv8 Crypto SHA-256 (`src/libbb/hash_md5_sha.c`):**
   - Under `#if ENABLE_SHA256_HWACCEL && defined(__aarch64__) && defined(__linux__)`:
     - Query `getauxval(AT_HWCAP) & (1UL << 6)` (`HWCAP_SHA2`, `#include <sys/auxv.h>`) once and cache in `static smallint arm64_sha2`.
     - Implement `static void FAST_FUNC __attribute__((target("+crypto"))) sha256_process_block64_arm64(sha256_ctx_t *ctx)` using standard ARMv8 NEON SHA-256 intrinsics (`<arm_neon.h>`: `vsha256hq_u32`, `vsha256h2q_u32`, `vsha256su0q_u32`, `vsha256su1q_u32`).
     - In `sha256_begin()`: assign `ctx->process_block = (arm64_sha2 > 0) ? sha256_process_block64_arm64 : sha256_process_block64;`.
     - Verify byte-exact digests against `sha256sum` on empty input, 1 byte, 55/56/63/64/65 bytes, and 16 MB random file inside Docker `linux/arm64`!
     - *(Bonus: if Darwin arm64 doesn't yet have HW SHA-256, `__APPLE__ && __aarch64__` ALWAYS has ARMv8 Crypto, so the exact same `sha256_process_block64_arm64` works on Darwin too without even needing `getauxval`!)*
3. **Strip 231 KB `.eh_frame` bloat + `--gc-sections` + `--icf=safe` + symbol ordering (`vendor/build-vendor.sh` + `build.sh`):**
   - In `vendor/build-vendor.sh`: add `-fno-unwind-tables -fno-asynchronous-unwind-tables` to `run_cc` on Linux targets (drops `.eh_frame` + `.eh_frame_hdr` by ~231 KB!).
   - In `build.sh` for Linux non-coverage builds:
     - Pass `-Wl,--gc-sections -Wl,--icf=safe` via `EXTRA_LDFLAGS_VAL` (verify `zig ld.lld` accepts both and shrinks dead sections).
     - Test `-flto=thin` across `src/` + `vendor/libbb_vendor.a` on `linux-arm64` (keep `NO_LTO=1` escape hatch; only keep enabled if build succeeds cleanly and benchmarks improve).
     - Add `scripts/linux-order-file.txt` (`_start`, `main`, `lbb_prepare`, `find_applet_by_name`, `run_applet_and_exit`, `busybox_main`, `ash_main`, `lua_main`, `run_main`, `peek_main`, `replace_main`, `search_main`) passed via `-Wl,--symbol-ordering-file=...`.
   - Also build `./build.sh linux-amd64` and verify it links cleanly and (if Docker Rosetta 2 is available) passes `sha256sum` + `test.sh` under `--platform linux/amd64`.
- **Wave 3 Gate:** Rebuild `linux-arm64`, `linux-amd64`, `darwin-arm64`; verify `llvm-size -A dist/linux-arm64/bin/busybox` (`.eh_frame` gone), `sha256sum` 16 MB speedup (target **8–15×**), all test suites, `patchcheck`, `patch-reconstruct.sh`, and update `build/docker-latency-results.md`.

---

### Wave 4 — Cross-Platform Self-Exec `NOFORK` in `ash`
**Patch:** `patches/0056-ash-self-exec-nofork.patch`

Follow the exact design documented in `docs/discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md`:
1. In `build.sh`: enable `CONFIG_FEATURE_SH_NOFORK=y` while keeping **`CONFIG_FEATURE_SH_STANDALONE=n`** (so `rg`, `fd`, `jq`, and host `PATH` order are never altered).
2. In `src/shell/ash.c`:
   - Cache `(self_dev, self_ino)` once at `ash` startup via `stat("/proc/self/exe", ...)` on Linux and `_NSGetExecutablePath()` + `stat()` on Darwin.
   - Guard the `run_nofork_applet()` dispatch with `#if ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1` (removing the requirement that `ENABLE_FEATURE_SH_STANDALONE` also be 1).
   - After normal `PATH` resolution finds an external file `path`, `stat()` it (cached in `ash`'s command hash table so repeated loop calls do zero `stat()`!):
     - If `st.st_dev == self_dev && st.st_ino == self_ino`, resolve the invoked basename (or `argv[1]` when invoked as `busybox <applet>`) via `find_applet_by_name()`.
     - If `applet_no >= 0 && APPLET_IS_NOFORK(applet_no)` and the simple command has **no redirections, no background `&`, and is not inside a pipeline**, save/restore `environ`, stdio, `optind`, and `exitstatus` around `run_nofork_applet()`.
3. **Strict verification:** Run `scripts/run-upstream-tests.sh` (`ash_test/*`), `tests/cov-shell-lineedit.sh`, `tests/agent-ops.sh`, `tests/pty.sh`, `tests/bugfix-0.8.*.sh` on BOTH Darwin and Docker `linux/arm64`!
- **Expected win:** `sh` 20× loop drops from ~30–100 ms to **~2–5 ms** on both Docker Linux and native Darwin.

---

### Wave 5 (Optional / High-Leverage) — Persistent Stdio Coprocess (`busybox lua --server`)
**Patch:** `patches/0057-lua-resident-stdio-server.patch`

> Start Wave 5 after Waves 0–4 are green and benchmarked.

1. Add `--server` flag to `src/miscutils/lua_applet.c`:
   - Reads one JSON request per line from `stdin` (`{"id":1,"code":"return bb.readfile('/work/foo.c')","cwd":"/work"}`), writes one JSON response per line to `stdout` (`{"id":1,"ok":true,"result":...,"stdout":"...","stderr":"...","us":85}`), and exits cleanly on `stdin` EOF.
   - Keeps one warm `lua_State *` (creating a fresh per-request `_ENV` table inheriting read-only globals + `bb.*` so requests stay isolated), a reusable `TSParser *` cache in `bb.ast`, and `chdir()` restore if `cwd` is specified.
   - Designed for `docker exec -i <cid> busybox lua --server`: turns **25–80 ms per `docker exec`** into **~0.2–0.5 ms per warm call**!
2. Add `tests/lua-server.sh` (isolation, error handling, `cwd`, multi-request throughput, clean EOF exit) and benchmark 200 requests over `docker exec -i` in `scripts/bench-docker-guest.sh`.

---

## 4. Final Deliverables Expected from `pi`

1. `scripts/bench-docker-guest.sh` + updated `scripts/bench-driver.c` (Linux + Darwin portable) and before/after tables in `build/docker-latency-results.md` (both **VM-local `/tmp`** and **VirtioFS `/work` & `/virtio`** columns).
2. Clean incremental patches `patches/0053-...` through `patches/0056-...` (and `0057-...` for Wave 5), verified with:
   - `patchcheck -d patches` → `bad=0`
   - `./tests/patch-reconstruct.sh` → `files differing: 0`
3. Rebuilt `dist/linux-arm64/bin/busybox`, `dist/linux-amd64/bin/busybox`, and `dist/darwin-arm64/bin/busybox`.
4. All test suites green on both Darwin and Docker `linux/arm64`.

---

## 5. Copy-Paste Prompt for `pi`

```text
Read DOCKER-LATENCY-PLAN.md in full and execute Waves 0 through 4 in order (then proceed to Wave 5 if Waves 0-4 are green and you have runway).
Follow every Hard Rule in Section 2 strictly:
- Build every patch base from `git -C src archive HEAD` plus all earlier patches applied (never a hand-reconstructed base), generating one clean incremental patch per wave starting at patches/0053-*.patch.
- Verify patchcheck, tests/patch-reconstruct.sh, ./build.sh linux-arm64, ./build.sh darwin-arm64, test.sh, tests/bugfix-0.8.3.sh, tests/reaper.sh, tests/pty.sh, tests/agent-ops.sh, and Docker linux/arm64 verification after each wave.
- Record before/after numbers (VM-local AND VirtioFS bind mount) from scripts/bench-docker-guest.sh into build/docker-latency-results.md after every wave.
- Do not commit or push.
```
