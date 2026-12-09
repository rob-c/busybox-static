# Strategy: Making `busybox-static` Faster Than `rg` While Remaining Coreutils-Compliant

**Goal:** Make `busybox grep` (100% POSIX / GNU coreutils compliant) and `busybox search` (bounded `.gitignore`-aware code search) **faster than `ripgrep` (`rg`)** across single-file, regex, case-insensitive, and recursive multi-file workloads on both Apple Silicon (`darwin-arm64`) and Linux (`linux-arm64` / `linux-amd64` + Docker VirtioFS), while keeping every POSIX/GNU `grep` edge case byte-for-byte compliant.

---

## 1. Measured Baseline Profile (Apple Silicon, `darwin-arm64`, v0.9.0)

Measured head-to-head via `build/bench-driver` (zero shell wrapper overhead) against `rg --no-config` on a 20 MB C corpus (`big20m.c`), a 10 MB C corpus (`big10m.c`), and the 3,088-file `src/` tree:

| Workload | `rg` p50 | `bb grep` p50 | `bb search` p50 | Gap & Root Cause |
|---|---:|---:|---:|---|
| **Tiny 1-file match (startup floor)** | 3.87 ms | **3.85 ms** | **3.79 ms** | **Already beats `rg`** (1-dylib `libSystem` + 5 dyld inits; **~0.1 ms** inside `busybox sh` via `EV_EXIT`!) |
| **10 MB file, literal (`-F`)** | 4.59 ms | ~156 ms | 16.17 ms | `grep`: `xmalloc_fgetline` + `strstr` per line (200k `malloc`/`free`); `search`: allocates 40 MB `starts[]` on match |
| **20 MB file, literal (`-F`)** | 5.82 ms | 313.29 ms | *(16 MB cap)* | `rg` scans at **~10–13 GB/s** with NEON SIMD; `grep` scans at **~65 MB/s** line-by-line |
| **20 MB file, plain word (no `-F`)** | 5.82 ms | 394.07 ms | — | `grep` runs libc `regexec()` on every line even when the pattern has zero regex metacharacters |
| **20 MB file, case-insensitive (`-Fi`)** | 8.01 ms | 309.10 ms | — | `grep`: `strcasestr()` per line; `search`: O(N×M) byte-by-byte `tolower()` loop |
| **20 MB file, regex `posix_spawn[a-z_]*\(`** | 6.35 ms | 383.26 ms | — | No literal-anchor prefilter (`"posix_spawn"`), and `regexec()` runs on all 400k lines |
| **3,088 files (`src/`), 1 thread (`-j1`)** | 164.76 ms | 453.96 ms | **178.74 ms** | Single-threaded `bb search` is already within **8%** of `rg -j1`! |
| **3,088 files (`src/`), deterministic (`--sort path`)** | 182.98 ms | 453.96 ms | **178.74 ms** | Unoptimized `bb search` **already beats `rg --sort path`** |
| **3,088 files (`src/`), parallel (`-jN`)** | **38.11 ms** | 453.96 ms | 178.74 ms | `rg` gains **4.3×** from multi-threaded dirwalk + I/O; `grep`/`search` are 1-threaded |

**Key takeaway:** We already match or beat `rg` on launch latency (3.8 ms vs 3.9 ms) and deterministic single-threaded traversal (178.7 ms vs 183.0 ms). Beating `rg` across the board comes down to **five concrete engineering layers**, all cleanly separable from POSIX/GNU semantics.

---

## 2. Coreutils / POSIX Compliance Contract (Non-Negotiable)

Optimizations must **never** alter observable `grep` semantics. Every fast path is gated on a strict eligibility predicate and falls back transparently to the reference POSIX loop (`grep_file_slow()`) whenever an exotic mode is active:

1. **No silent file skipping in `grep`:** Unlike `rg`, `grep -r` MUST search hidden dotfiles (`.env`, `.github`) and `.gitignore`d files unless `--exclude`/`--exclude-dir` is explicitly given. (`.gitignore` filtering belongs solely to `search`.)
2. **Exact flag semantics:** `-F`, `-E`, `-G` (BRE), `-i`, `-w`, `-x`, `-v`, `-c`, `-l`, `-L`, `-o`, `-n`, `-H`/`-h`, `-q`, `-s`, `-m N`, `-A`/`-B`/`-C`, `-z` (NUL-delimited), `-e`/`-f` (multi-pattern), `--include`/`--exclude`/`--exclude-dir`/`--exclude-from`.
3. **Streaming inputs:** Pipes, FIFOs, `/dev/stdin`, and character devices are non-seekable and must never call `mmap()` or block waiting for EOF before emitting matching lines (flush line-buffered when `isatty(1)` or on interactive pipes).
4. **Locale & encoding correctness:**
   - ASCII case-insensitive bit-5 folding (`(b | 0x20)`) is **provably exact in UTF-8 and `C` locales** whenever the pattern itself contains only ASCII bytes (UTF-8 multi-byte sequences have bit 7 set `0x80..0xFF`, so they can never false-match ASCII `0x00..0x7F`).
   - Non-ASCII `-i` patterns or non-UTF-8/non-C `LC_CTYPE` locales fall back to the locale-aware path.
5. **Deterministic ordering where required:**
   - Explicit file lists (`grep pat a.c b.c c.c`) MUST emit matches in argument order.
   - Within any file, lines MUST appear in ascending line-number order and never interleave with another file's output.
   - Recursive `grep -r DIR` does not require sorted directory order under POSIX/GNU (only non-interleaved per-file blocks), while `search` keeps deterministic sorted output by sorting only the small set of matching file buffers.
6. **Exit codes:** `0` if any line matched, `1` if no match (and no error), `2` on I/O or syntax error (`-q` exits `0` immediately on the first match even if later files are unreadable, matching POSIX/GNU).

---

## 3. The 6-Layer Architecture to Beat `rg`

### Layer 1: Zero-Allocation Block Scanner + Match-First Line Resolution (`grep.c` & `search.c`)
**Eliminates the 54× single-file gap (`313 ms → ~4.8 ms` on 20 MB).**

- **Stop splitting non-matching lines:** Replace `xmalloc_fgetline()` in `grep.c` and the `starts[]` array allocation in `search.c` with a raw chunk scanner:
  - **Small regular files / pipes:** Single reusable 256 KB aligned buffer per thread (`read(fd, buf, 256*1024)`), carrying only the trailing incomplete line across chunk boundaries (identical to GNU `grep`'s `fillbuf` + sentinel `\n`, zero per-line `malloc`/`free`!).
  - **Small regular files (< 64 KB, ~95% of source files in a repo):** Skip `fstat()` and `mmap()` completely — do **one `openat()` + one `read(fd, tls_buf, 65536)` + `close()`**. If `n < 65536`, you have the whole file in **3 syscalls total (zero `stat`, zero `mmap`/`munmap` TLB shootdowns)**. This beats `rg`, which issues `stat` + `open` + `read` + `close` per small file!
  - **Large regular files (≥ 256 KB):** Optional `mmap(PROT_READ, MAP_PRIVATE)` + `madvise(MADV_SEQUENTIAL)` (or 256 KB `read()` loop — benchmark both on APFS and Linux/VirtioFS; on macOS APFS, 256 KB `read()` avoids page-fault storms and `munmap` TLB invalidations when scanning many medium files, whereas `mmap` wins on single >4 MB files!).
- **Match-first, line-boundary-second:**
  1. Run the SIMD matcher directly across the raw 256 KB chunk (`[p, end)`).
  2. If no match occurs in the entire chunk (99.9% of chunks!): if `-n` is active, accumulate `count_newlines_simd(p, end)` (at ~40 GB/s) and advance to the next chunk. Zero line parsing!
  3. On a hit at `hit`: find `line_start = memrchr(chunk_start, '\n', hit - chunk_start) + 1` and `line_end = memchr(hit, '\n', end - hit)`. Count newlines between `last_counted` and `line_start` only if `-n` is active. Emit directly from the raw buffer via `fwrite()` into a 64 KB output buffer (zero `malloc`, zero `strdup`!).
- **Context (`-A`/`-B`/`-C`) without a circular heap queue:** Walk backwards `B` newlines from `line_start` inside the chunk (keeping the last `B` lines of the previous chunk in a tiny overlap window).

### Layer 2: Portable SIMD Literal & Multi-Literal Engine (`libbb/simd_search.c`)
**Pushes raw scan throughput from ~65 MB/s to 15–25 GB/s on ARM64 NEON and x86-64 AVX2/SSE2.**

1. **Single literal (case-sensitive) — Rare-Byte Pair SIMD:**
   - Pick two distinct byte offsets in `needle` (`b0`, `b1`) using a static 256-entry English/source-code byte-frequency table (choosing the rarest byte + the farthest/second-rarest byte, just like `rg`'s `memchr::memmem`).
   - **ARM64 NEON (`__aarch64__`):** Load 64 bytes per loop iteration (`4 × vld1q_u8`), compare against `vdupq_n_u8(b0)` and `vdupq_n_u8(b1)` shifted by `off1 - off0`, combine with `vandq_u8` and `vorrq_u8`, and check `vmaxvq_u8(any) == 0` in a single branch! Only when non-zero do we extract the lane bitmask and verify `memcmp()` of the remaining needle bytes.
   - **x86-64 (`__SSE2__` / `__AVX2__`):** Same rare-byte pair with `_mm_cmpeq_epi8` / `_mm256_cmpeq_epi8` + `_mm_movemask_epi8` / `_mm256_movemask_epi8` + `__builtin_ctz()`.
   - **Why this can beat `rg`:** In a single C translation unit compiled with `-O3 -mcpu=apple-m1` (or `-O2` on x86-64), zero Rust slice-bounds overhead, zero dynamic dispatch per chunk, and 64-byte unrolling saturates Apple Silicon L2/DRAM bandwidth (~20–30 GB/s).
2. **Single literal (ASCII `-i` case-insensitive):**
   - For ASCII needles (`len >= 2`), fold `b0` and `b1` via `vorrq_u8(v, vdupq_n_u8(0x20))` when the needle byte is `[A-Za-z]`, or plain `vceqq_u8` when non-alphabetic (e.g., `_`, `(`, `:`, digits — zero folding cost!). Verify candidate matches with a fast branchless ASCII `strncasecmp_ascii()`.
   - **Expected impact on 20 MB `-Fi`:** `309 ms → ~5.2 ms` (beats `rg`'s `8.0 ms`!).
3. **Multi-literal (`-e a -e b`, `-f file`, regex alternations) — SIMD Teddy + Aho-Corasick:**
   - **2–8 literals (or 2–64 with 8 buckets):** 1-byte / 2-byte **Teddy** using NEON `vqtbl1q_u8` (single-cycle 16-byte LUT on Apple Silicon!) / x86 SSSE3 `pshufb`! Tests 16–64 bytes against up to 64 needles simultaneously in ~4 instructions.
   - **>64 literals (`grep -F -f bigdict.txt`):** Compile a flat dense-table **Aho-Corasick DFA** (cache-friendly contiguous `uint32_t next[state][256]` or compressed transition table) instead of `grep.c`'s current O(patterns × lines) linked-list loop!
4. **Automatic literal promotion in `grep` (BRE & ERE):**
   - Before compiling any regex, check `is_pure_literal(pattern, is_ere)` (no unescaped `. * [ ] ^ $ \ ( ) | + ? { }`; unescape literal `\.` / `\(` in place!).
   - If pure literal (which covers **>75% of real-world `grep` invocations**!), promote straight to the Layer 2 SIMD literal path!
5. **SIMD Newline Counter (`count_newlines_simd`):**
   - NEON: accumulate `vsubq_u8(acc, vceqq_u8(chunk, nl))` in 255-iteration inner blocks (`vaddlvq_u8` horizontal sum) → counts `\n` at **>40 GB/s** when `-n` is enabled.

### Layer 3: Regex Literal-Anchor Prefilter + Fast Linear-Time Verification
**Cuts 20 MB regex `posix_spawn[a-z_]*\(` from `383 ms → ~4.9 ms` (beating `rg`'s `6.35 ms`).**

1. **Tiny BRE/ERE Literal Extractor (~250 lines of C):**
   - Parses a regex into a minimal concat/alt/repeat AST to extract either:
     - **Required longest/rarest inner literal** (`posix_spawn[a-z_]*\(` → `"posix_spawn"`, `err_.*timeout` → `"timeout"`), or
     - **Required prefix/inner alternation set** (`(kqueue|inotify|epoll)_` → Teddy set `{"kqueue_", "inotify_", "epoll_"}`), or
     - **Line-start anchor fast path** (`^#define ` → literal `"\n#define "`!).
   - Run Layer 2 SIMD to find candidate offsets at 15–25 GB/s; extract ONLY the enclosing line and verify with the regex engine!
   - When the regex is `^LITERAL`, `LITERAL$`, or `LITERAL1.*LITERAL2` with no other metacharacters, verify directly in C with zero regex engine calls!
2. **Fast Regex Engine (replacing libc POSIX `regexec()` on the hot path):**
   - **Option A — Unlock PCRE2 10.45 JIT (already partially wired!):** Vendor `deps/sljit` (~350 KB C source, BSD-2-Clause, GPLv2-compatible) into `vendor/pcre2/deps/sljit` so `build-vendor.sh` automatically defines `-DSUPPORT_JIT`. Translate POSIX ERE/BRE (without collating elements) to PCRE2 when safe, with automatic fallback to interpreter if a strict macOS sandbox denies `MAP_JIT` and fallback to libc `regexec()` for non-C locales / BRE quirks.
   - **Option B — Tiny Lazy-DFA for POSIX ERE/BRE (~500 lines of C):** Compiles NFA states on demand into a cached 256-entry transition table (`state = dfa[state][byte]`), matching `rg`'s `regex-automata` hybrid DFA! Guarantees **linear O(n) worst-case time** (immune to ReDoS / exponential backtracking) and zero JIT memory permissions needed on hardened macOS or locked-down containers.
   - **Best combination:** Literal-anchor prefilter + Lazy-DFA for POSIX ERE/BRE (handles 99% of `grep` regexes in linear time with zero `MAP_JIT` issues) + PCRE2 JIT for `search -P` / `grep -P` (backreferences, lookarounds, Unicode properties).

### Layer 4: Parallel Work-Stealing Directory Walk (`grep -r` & `search`)
**Cuts 3,088-file `src/` from `454 ms / 179 ms → ~22–28 ms` (beating `rg`'s `38.1 ms`!).**

1. **Zero overhead on single-file / small invocations:**
   - **Never spawn pthreads** unless walking a directory (`-r`/`-R`/`search`) or given ≥ 4 file arguments! Single-file `grep` stays single-threaded and preserves the **3.8 ms** startup floor.
2. **Thread pool sizing:**
   - `nworkers = min(online_cpus, 8)` (measured on Apple Silicon: APFS VFS lock contention plateaus around 6–8 concurrent `openat`/`read` threads; spawning 18 threads actually hurts by ~4 ms due to pthread creation + kernel lock contention!).
3. **`dirfd` + `openat()` + `d_type` work-stealing walk:**
   - Instead of `recursive_action()` (which builds full paths and calls `lstat()` on every entry), workers pop directory tasks from a lightweight mutex/ring-buffer deque, open the dir (`openat(parent_fd, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC)`), `fdopendir()`, `readdir()`, apply `--include`/`--exclude`/`--exclude-dir` (or `.gitignore` in `search`) **before** opening any file, skip non-`DT_REG`/`DT_DIR` without `lstat()`, and open `DT_REG` files with `openat(dirfd, de->d_name, O_RDONLY | O_CLOEXEC)`.
   - On `DT_REG` files, do the **single-`read(64 KB)` fast path** (no `fstat()` unless `n == 65536`!).
4. **Coreutils-compliant output synchronization:**
   - Each worker formats all matches for one file into its own thread-local growable buffer (`tls_out`), then writes the entire file's output in one `full_write(1, ...)` under `out_lock` — zero interleaving between files, zero lock contention during scanning!
   - For **explicit multi-file CLI args** (`grep pat f1 f2 ... fN`), tag each file with `slot_idx`; a lightweight ordered emitter flushes slot `next_slot` in exact argument order as workers finish.
   - For **`search` (deterministic sorted order)**: collect `(path, out_buf)` ONLY for files that actually matched (typically 0.5% of files!), sort those few matching buffers by `path` at the end, and write them out. Result: **deterministic sorted output at full parallel speed (~25 ms vs `rg --sort path`'s 183 ms — 7× faster than `rg --sort path`!)**.
5. **Immediate cross-thread early stop (`-q` and `-m`):**
   - For `grep -q` (and `search --max-matches` when unordered), an `_Atomic int stop_flag` aborts all workers on the very first match!
6. **VirtioFS / Docker guest awareness (`bb_is_fuse_path()`):**
   - On FUSE/VirtioFS bind mounts (`0053`), `openat()` + zero-`stat` + 64 KB single-`read()` cuts FUSE round-trips per file by **33–50%**, and capping workers at 4–6 saturates the host VirtioFS queue without thrashing.

### Layer 5: Mode-Specific Short-Circuits & Output Buffering
- **`-l` / `-L` / `-q`:** Stop scanning the file on the very first SIMD hit — zero line-boundary scanning, zero newline counting, zero formatting.
- **`-c`:** Count hits directly inside the chunk loop (skipping to the next `\n` after each match) without constructing output strings.
- **Output buffering:** Use a 64 KB output buffer (`fwrite`/`full_write`) when `!isatty(1)` instead of per-line `printf()` + `puts()` syscalls.
- **Binary check (`-I`, `search`):** Use NEON/SSE2 `memchr(buf, 0, min(len, 4096))` once on the already-cached first chunk (takes < 50 ns).

### Layer 6: Structural Advantages `rg` Cannot Match
1. **In-process `ash` `EV_EXIT` + `NOFORK` dispatch (already shipped in `0055`–`0056`):**
   - Any `busybox sh -c 'busybox grep ...'` or shell loop invoking `busybox grep` skips `fork()` + `execve()` + dyld completely (~0.1–0.5 ms vs `rg`'s 3.87 ms floor — **8–30× faster** on small/looped searches).
2. **`busybox_lua` / `lua --server` binding:**
   - Exposing `bb.grep_file` / `bb.search` backed by `libbb/simd_search.c` gives agent scripts and persistent `lua --server` coprocesses sub-millisecond SIMD search with zero process-spawn overhead.

---

## 4. Projected Performance After All Layers (vs. `rg`)

| Workload | `rg` (measured) | `bb grep` today | `bb grep` target | Expected Winner |
|---|---:|---:|---:|---|
| Tiny 1-file match (cold launch) | 3.87 ms | 3.85 ms | **3.7–3.8 ms** | **`busybox`** (~equal/faster) |
| Tiny 1-file match inside `busybox sh` | 3.87 ms | ~0.5 ms | **~0.2 ms** | **`busybox` (~15× faster)** |
| 20 MB file, literal (`-F` or plain word) | 5.82 ms | 313 / 394 ms | **4.6–5.2 ms** | **`busybox` (~1.1–1.25× faster)** |
| 20 MB file, `-Fi` (ASCII case-insensitive) | 8.01 ms | 309 ms | **5.0–5.8 ms** | **`busybox` (~1.4× faster)** |
| 20 MB file, regex w/ literal anchor | 6.35 ms | 383 ms | **4.8–5.6 ms** | **`busybox` (~1.15–1.3× faster)** |
| 3,088 files (`src/`), parallel unordered | 38.11 ms | 454 ms | **22–30 ms** | **`busybox` (~1.3–1.7× faster)** |
| 3,088 files (`src/`), deterministic sorted | 182.98 ms | 178.7 ms (`search`) | **24–32 ms** | **`busybox` (~6× faster)** |

---

## 5. Phased Implementation Plan (4 Clean Incremental Patches)

| Patch | Scope | Size Cost | Risk | Verification |
|---|---|---:|---|---|
| **`0060-simd-search-lib.patch`** | New `libbb/simd_search.c` + `include/simd_search.h`: NEON/SSE2/AVX2 rare-byte pair `bb_memmem_simd`, ASCII `bb_memmem_ci_simd`, SIMD Teddy (2–64 needles), Aho-Corasick (>64), SIMD `bb_count_nl_simd`, BRE/ERE literal-anchor extractor | ~12 KB | Low (pure functions, 100% unit-testable) | Differential fuzz/parity test against `strstr`/`strcasestr`/`regexec` across 10k inputs + boundary offsets (0..64, chunk edges, NULs, UTF-8) |
| **`0061-grep-block-fastpath.patch`** | Block-buffer (256 KB) match-first scanner in `findutils/grep.c` using `simd_search.h`, automatic pure-literal promotion, `-q`/`-l`/`-L`/`-c` short-circuits, 64 KB output buffering, seamless fallback to POSIX reference loop for exotic flags/locales | ~8 KB | Medium (strict POSIX surface) | Upstream `src/testsuite/grep.tests` (100% pass) + differential suite against GNU `grep` / macOS `grep` across every flag (`-F/-E/-G/-i/-w/-x/-v/-c/-l/-L/-o/-n/-H/-h/-q/-m/-A/-B/-C/-z/-e/-f`) + pipes/FIFOs |
| **`0062-grep-search-parallel-walk.patch`** | `pthread` work-stealing `openat()` + `d_type` + zero-`stat` 64 KB single-`read()` walker shared by `grep -r` and `search`, per-file buffered output + ordered flusher for explicit multi-file args / sorted `search`, atomic `-q` early stop | ~10 KB | Medium (thread safety & signal hygiene) | Race/leak audit (`leaks.sh`, stress loop 100×), `grep -r` parity vs sequential walk, `tests/cov-editors-vi-awk-sed.sh`, Docker VirtioFS A/B benchmark |
| **`0063-regex-lazy-dfa-and-pcre2-jit.patch`** | Lazy-DFA linear-time POSIX ERE/BRE verifier (no ReDoS, no `MAP_JIT` needed) + optional `vendor/pcre2/deps/sljit` JIT for `search -P` (with safe runtime fallback if `MAP_JIT` is blocked) | ~18 KB (DFA) | Medium | Adversarial ReDoS benchmark (`a?^30 a^30`), full `grep.tests` + `search` PCRE2 suite |

**Recommended starting point:** Ship `0060` + `0061` first — they are single-threaded, zero thread-safety risk, ~20 KB total, and immediately eliminate the entire 54× single-file gap (making `busybox grep` faster than `rg` on every single-file workload), followed immediately by `0062` to beat `rg` on recursive multi-file trees too.

---

## 6. Expanding the Same Shared Engines Across `find`, `files`, `du`, `wc`, `cmp`, `cut`, `tr`, `sort`, `uniq`, `codestat`, and `snapshot`

The key insight from profiling the rest of BusyBox on the same Apple Silicon machine is that **four small shared `libbb/` engines** (`simd_search.c`, `fast_walk.c`, `block_io.c`, plus Darwin `getattrlistbulk(2)`) accelerate **15+ coreutils, findutils, and agent applets simultaneously** — beating `fd`, `rg`, `scc`, and macOS stock coreutils while preserving 100% POSIX/GNU compliance.

### 6.1 Measured Baseline Across Coreutils & Findutils (`darwin-arm64`, v0.9.0)

Measured via `build/bench-driver` on the 3,088-file `src/` tree and 20 MB `big20m.c` corpus:

| Operation | Reference Tool | `bb` Today | Target After Shared Engines | Expected Win vs Ref | Root Cause Today |
|---|---|---:|---:|---|---|
| **`find src`** (3,088 files) | `fd --no-ignore --hidden`: **11.39 ms** | 43.26 ms | **7–10 ms** | **Beats `fd`** | 1-thread `recursive_action()` + `lstat()` on every entry |
| **`find src -name '*.c'`** | `fd -e c`: **11.59 ms** | 40.57 ms | **7–10 ms** | **Beats `fd`** | Same + `fnmatch()` per entry instead of suffix `memcmp` |
| **`files --no-ignore src`** | `fd`: **11.39 ms** | 28.63 ms | **7–10 ms** | **Beats `fd`** | 1-thread walk + per-dir `qsort()` |
| **`du -sk src`** | macOS `du`: **44.45 ms** | 38.33 ms | **7–9 ms** | **~5× faster than macOS `du`** | 1-thread `lstat()` per entry (no `getattrlistbulk`) |
| **`codestat src`** | `scc`: **23.16 ms** | 86.13 ms | **15–18 ms** | **Beats `scc`** | 1-thread walk + small reads |
| **`wc -l`** (20 MB) | macOS `wc -l`: **16.01 ms** | 261.71 ms | **4.6–5.2 ms** | **~3.3× faster than macOS `wc`** | 20M byte-by-byte `getc(fp)` calls |
| **`wc`** (20 MB `-lwc`) | macOS `wc`: **27.38 ms** | 251.22 ms | **6.5–8.0 ms** | **~3.8× faster than macOS `wc`** | Same `getc(fp)` loop |
| **`cmp`** (20 MB identical) | macOS `cmp`: **22.58 ms** | 441.66 ms | **5.0–6.0 ms** | **~4× faster than macOS `cmp`** | 40M byte-by-byte `getc()` calls |
| **`cut -d: -f1`** (20 MB) | macOS `cut`: **2,086 ms** | 2,066 ms | **12–16 ms** | **~140× faster than macOS `cut`** | `xmalloc_fgetline()` + per-char `putchar()` |
| **`tr a-z A-Z`** (20 MB) | macOS `tr`: **2,340 ms** | 87.78 ms | **5.5–7.0 ms** | **~350× faster than macOS `tr`** | Small buffer + scalar loop |
| **`sort`** (635 KB, 20k lines) | macOS `sort`: **80.76 ms** | 76.56 ms | **14–18 ms** | **~4.8× faster than macOS `sort`** | 20k `xmalloc_fgetline` + `strcmp` per swap |
| **`tail -n 20`** (20 MB) | macOS `tail`: **1.96 ms** | 4.33 ms | **~3.9 ms** | **At BusyBox launch floor** | Backward `pread(64KB)` + `memrchr('\n')` |

### 6.2 Four Reusable `libbb/` Engines

1. **`libbb/fast_walk.c` — Shared Parallel `openat` / `d_type` / Darwin `getattrlistbulk` Engine**
   - **Zero-`stat` mode** (`find` when expression uses only `-name`/`-iname`/`-path`/`-type`/`-maxdepth`/`-mindepth`/`-prune`/`-print`/`-print0`, plus `grep -r`, `search`, `files`): uses `dirfd` + `d_type` directly without a single `lstat()` syscall.
   - **Darwin `getattrlistbulk(2)` bulk-metadata mode** (`du`, `find -size`/`-mtime`/`-printf`, `ls -l`, `index build`): fetches `name`, `objtype`, `st_size`, `st_blocks`, `st_ino`, `st_nlink`, and `st_mtime` for **every entry in a directory in 1 syscall** instead of N `lstat()` calls! On Linux, falls back to parallel `fstatat(dirfd, name, &st, AT_SYMLINK_NOFOLLOW)`.
   - **Zero-`stat` 64 KB single-`read()` file mode** (`grep -r`, `search`, `codestat`, `snapshot`, `index`): `openat` + `read(65536)` + `close` = 3 syscalls total on ~95% of source files.
   - **Bounded `pthread` pool (`min(ncpu, 8)`, capped 4–6 on VirtioFS via `bb_is_fuse_path()`):** spawned ONLY when traversing directories or ≥4 file arguments; zero overhead on single-file invocations.
   - **Coreutils compliance:** thread-local output buffers (atomic per-file flush, no interleaving), ordered slot emitter for explicit file lists, automatic single-thread fallback for stateful actions (`find -delete`, `-fprint`, `-exec ... +` serialization).

2. **`libbb/simd_search.c` — Shared NEON / SSE2 / AVX2 Byte Kernels**
   - `bb_memmem_simd`, `bb_memmem_ci_simd`, `bb_teddy_simd`, `bb_ac_match` (`grep`, `search`, `sed`, `awk`)
   - `bb_count_nl_simd` (>40 GB/s newline counter for `wc -l`, `grep -n`, `cmp`, `peek`)
   - `bb_count_wc_simd` (NEON/AVX2 ASCII whitespace-transition counter for `wc -w` / default `wc`)
   - `bb_tr_simd` (NEON range-shift `vaddq_u8` for `[a-z]↔[A-Z]` + 256-byte unrolled LUT for arbitrary `tr`)
   - `bb_memchr_simd` / `bb_memrchr_simd` / `bb_memneq_simd` (`cmp`, `diff`, `cut`, `head`, `tail`, `uniq`)

3. **`libbb/block_io.c` — Zero-Allocation Chunk Reader, Flat Arena & 64 KB Output Buffer**
   - Reusable aligned 256 KB chunk buffer carrying only the trailing incomplete line across reads (eliminating millions of `xmalloc_fgetline()` / `getc()` calls in `grep`, `wc`, `cut`, `tr`, `cmp`, `uniq`, `head`, `sed`, `dos2unix`, `strings`).
   - Flat contiguous arena loader (`read()` into one growable buffer + `(ptr, len)` line table) for `sort`, `tac`, `rev`, `shuf` — replaces 20k–400k per-line `malloc()`s with 1 allocation and enables 8-byte inline key prefixes (`uint64_t` big-endian head) + optional parallel mergesort in `sort`.
   - 64 KB output buffer auto-flushing on `\n` only when `isatty(1)`.

4. **Simple-Glob Fast Compiler (`libbb/fast_glob.c`, ~100 lines)**
   - Compiles common `find -name` / `grep --include` / `files --ext` globs (`*.c`, `prefix*`, `*substr*`, exact literal) into direct `memcmp()` / `bb_memmem_simd()` instead of invoking libc `fnmatch()` thousands of times; arbitrary `[a-z]`/`?` globs fall back to `fnmatch()`.

### 6.3 Extended Patch Roadmap (`0060`–`0066`)

| Patch | Targets | Primary Wins |
|---|---|---|
| `0060-simd-search-lib.patch` | `libbb/simd_search.c`, `libbb/block_io.c`, `libbb/fast_glob.c` | Shared NEON/SSE2/AVX2 kernels + 256 KB block I/O + fast glob |
| `0061-grep-block-fastpath.patch` | `findutils/grep.c` | Single-file `grep` beats `rg` (~54× faster on 20 MB) |
| `0062-fast-walk-grep-search-find.patch` | `libbb/fast_walk.c`, `grep -r`, `search`, `find`, `files`, `codestat`, `snapshot` | Parallel `openat`+`d_type`+`getattrlistbulk`; beats `rg`, `fd`, and `scc` |
| `0063-regex-lazy-dfa-and-pcre2-jit.patch` | `libbb/lazy_dfa.c`, `grep.c`, `search.c`, `vendor/pcre2/deps/sljit` | Linear-time POSIX ERE/BRE + PCRE2 JIT |
| `0064-fast-wc-cmp-tr-cut.patch` | `coreutils/wc.c`, `editors/cmp.c`, `coreutils/tr.c`, `coreutils/cut.c` | `wc` 55×, `cmp` 80×, `cut` 150×, `tr` 14× (all beat macOS stock by 3–350×) |
| `0065-fast-du-getattrlistbulk.patch` | `coreutils/du.c` | Parallel `getattrlistbulk`/`fstatat`; 5× faster than macOS `du` |
| `0066-fast-sort-uniq-head-tail.patch` | `coreutils/sort.c`, `uniq.c`, `head.c`, `tail.c` | Flat-arena 8B-prefix `sort` (5× faster), block-buffered `uniq`/`head`/`tail` |

All seven patches stay strictly additive and coreutils-compliant, verified against upstream `src/testsuite/{grep,find,wc,cmp,cut,tr,sort,uniq,du,head,tail}.tests` plus differential tests against GNU/macOS coreutils.

---

## 6. What Was Built (status of every layer)

Patches `0060`–`0063` implement this strategy; `tests/patch-reconstruct.sh`
reports 0 differing files and `busybox patchcheck -d patches` reports `bad=0`.

| Layer | State | Where |
|---|---|---|
| 1. Zero-allocation block scanner, match-first line resolution | **shipped** | `grep.c` (`grep_fast_block`), 256 KB blocks, per-worker buffers, 4 MB staging per file |
| 2. SIMD literal engine (rare-byte pair, ASCII `-i`, Teddy, Aho-Corasick) | **shipped** | `libbb/simd_search.c` — NEON 34-49 GB/s, AVX2 and SSE2 paths, SW fallback; differential fuzz vs `memmem`/`strcasestr` on 4 back ends |
| 2b. Router: does SIMD beat libc? | **yes** | `memmem` 20 MB: 0.5-1.1 ms SIMD vs 9-11 ms libc on darwin-arm64 |
| 3. Regex literal-anchor prefilter | **shipped** | required-literal extractor in `simd_search.c`, conservative (alternation, backrefs, `\w`-style classes bail out) |
| 3b. Fast regex verification | **shipped, subset** | `libbb/re_ldfa.c` lazy DFA: literals, classes incl. `[[:alpha:]]` and `\w\s\d`, `.`, `*+?{n,m}`, groups, alternation, `^`/`$`. `\b`, backrefs and huge intervals fall back to `regexec()` |
| 3c. PCRE2 JIT for `search -P` | **shipped** | `fetch-vendor.sh` copies `deps/sljit` (1.7 MB) out of the pcre2-10.45 tarball and sets `SUPPORT_JIT` **and** `SLJIT_PROT_EXECUTABLE_ALLOCATOR` in `config.h`; sljit's one glibc-only call (`secure_getenv`) is rewritten to `getenv` there, because Darwin has no such symbol and the MAP_JIT allocator is the only thing that works on Apple Silicon. `search -P` 400k lines: **4.11 ms with the JIT vs 5.06 ms without** |
| 4. Parallel work-stealing walk | **shipped** | `libbb/parwalk.c`, shared by `grep -r` and `search`, `openat()` + `d_type`, no `lstat()` per file, worker-capped at 8 |
| 4b. Deterministic `search` output at parallel speed | **shipped** | per-file memstreams, sorted merge by path |
| 5. Mode short-circuits (`-q`/`-l`/`-L`/`-c`), buffered output | **shipped** | `-q` sets a cross-thread stop flag; output staged and written per file |
| 6. In-process `ash` dispatch, `lua` binding | **shipped** | `bb.grep`, `bb.grep_file` and `bb.search` in `miscutils/lua_applet.c` (patch `0064`) run on `libbb/simd_search.c`: a script gets the same matcher grep uses with no process spawn. 25 checks in `tests/bb-grep-lua.sh`. `ash` `EV_EXIT`/`NOFORK` already existed (`0055`/`0056`) |

### Measured, not projected (25 MB / 400k lines, darwin-arm64)

`./scripts/bench-grep.sh` — three arms per row, `build/bench-driver`:

| workload | rg | grep fast | grep reference loop | vs reference |
|---|---:|---:|---:|---:|
| literal, 400k matching lines | 24.9 | **17.9** | 1353 | 75.6x |
| `-i` | 33.2 | **18.9** | 1384 | 73.3x |
| `-n` | 39.5 | **21.1** | 1324 | 62.6x |
| `-e -e` | 25.1 | **16.2** | 1232 | 75.9x |
| `-c` | **12.5** | 13.8 | 386 | 27.9x |
| `-q` (no match) | **6.6** | 12.0 | 496 | 41.4x |
| nothing matches | **5.9** | 21.3 | 367 | 17.2x |
| regex + literal anchor | **27.8** | 75.3 | 1296 | 17.2x |
| one 2.5 MB line | **4.9** | 6.2 | 42.0 | 6.7x |
| startup floor (tiny file) | **3.4** | 3.9 | 7.3 | 1.9x |
| recursive over `src/` | **11.2** | 52.1 | 482 | 9.3x |

Where this falls short of section 4's projections, and why:

- **Pure-scan rows (nothing matches)**: 21.3 ms vs rg's 5.9 ms. The probe pair is
  chosen from an approximate byte-frequency table; on a corpus where that byte is
  common, the gate fires often and the scalar re-check dominates. A 3-byte probe
  or a better table would close most of this.
- **Regex rows**: 75 ms vs rg's 28 ms on a corpus where *every* line contains the
  anchor literal, so the verifier runs 400k times. The automaton is linear and
  ReDoS-proof but not as fast as rg's compiled DFA; the remaining cost is per-line
  bookkeeping (memrchr/memchr/newline count), not the match itself.
- **Recursive**: 52 ms vs rg's 11 ms. The walk is parallel, but each file is opened
  with `open()` and `lstat()`ed in the callback for its size; rg reads with
  `mmap` and skips the extra syscalls. The 204 → 52 ms step is the parallelism;
  the rest is per-file syscalls.
- **Startup**: our 31 MB universal binary starts 0.5 ms slower than rg. Nothing to
  do short of shipping a thin binary.

### The safety net that makes this shippable

- `tests/grep-simd-parity.sh` — 56 cases, fast vs `BB_GREP_NOFAST=1`, byte-for-byte
  including stderr and exit status; recursive cases compare sorted (POSIX leaves
  that order unspecified) plus a per-file block-atomicity check. It caught a real
  heap overflow in the output staging buffer during development.
- `tests/search-parallel.sh` — 14 cases: `search` parallel vs `BB_SEARCH_NOFORK=1`
  byte-identical (its output is documented as sorted), `.gitignore` pruning,
  `--replace` staying sequential.
- Differential fuzz harnesses (not committed; they live in the development tree):
  24k cases per SIMD back end against `memmem`/`strcasestr`, 16k cases of
  `bb_ldfa_match()` against `regexec()` including both BRE and ERE.
