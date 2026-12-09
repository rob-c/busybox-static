# Changelog

Project releases of `busybox-static` on top of upstream busybox
(`1.39.0.git`). The upstream applet set is unchanged except where noted; the
`patches/` series is the record of every local change.

## 0.10.0 (2026-12-09) — One-binary LLM toolbelt, native `git`, unified TLS 1.3, 53 grammars & security hardening (patches 0059–0084)

Major expansion from **459/310** to **477 Linux / 329 Darwin applets** (**84 `--caps` features**,
10 statically linked GPLv2-compatible C libraries) while preserving the single-dylib
Darwin invariant (`/usr/lib/libSystem.B.dylib` only) and `0 NEEDED` static musl Linux ELF.

### Highlights (patches 0069–0084)

- **One-binary LLM dev toolbelt (`0069`–`0073`, `0077`, `0079`–`0080`):** native `jq`
  (vendored `jqlang/jq` 1.7.1 + `bb.jq` Lua bindings), `yq`, `ninja` (vendored
  `samurai` 1.2), `bat`, `sd`, `fzf`, `scc`, `gron`, `difft`, `ast-grep`, `just`, `mlr`,
  `curl`, and `duckdb` (SQLite-backed CLI shim), plus `rg --passthru` and braced replace.
- **53 tree-sitter language grammars (`0074`, `0076`):** unified symbol registry shared
  across `ast`, `index`, `bat`, `difft`, `ast-grep`, `outline`, and `codestat`.
- **Native `git` applet (`0075`):** vendored `libgit2` 1.9.7 + `bb.git` Lua bindings
  supporting local/remote workflows, HTTPS/HTTP/SSH (`GIT_SSH_EXEC`), real Git hooks,
  GPG/SSH commit & tag signing, credential helpers (`.netrc`/`~/.git-credentials`),
  `rebase`, `worktree`, `submodule`, `reflog`, `shortlog`, `for-each-ref`, `format-patch`,
  and plumbing (`tests/git-parity.sh` 61/61 on Darwin & Linux; 0 cross-platform deltas
  in `tests/git-cross-platform.sh`).
- **`ash` bashisms (`0078`):** `[[ =~ ]]` regex matching with `BASH_REMATCH`, indexed
  arrays, and `mapfile`/`readarray`.
- **Unified verified Mbed TLS 3.6.3 LTS (`0081`):** `libbb/bb_tls.c` powers `http`,
  `curl`, `wget`, `ssl_client`, `ssl_server`, `nc --ssl`, `waitfor`, `cert`, and `git`
  with TLS 1.2 + 1.3, X.509/SAN hostname verification, mTLS, and system CA bundle
  discovery (`WITH_EMBEDDED_CA=0` default). Retires legacy unverified `networking/tls*.c`
  (`CONFIG_TLS=n`, `CONFIG_FEATURE_WGET_OPENSSL=n`) and enables `ssl_client`/`ssl_server`
  on both Darwin and Linux (`tests/tls-100-parity.sh` 27/27 on both platforms).
- **Security & gotcha hardening (`0082`–`0084`):**
  - Hardened `patchapply`, `run`, `job`, `bat`, `git`, and `rg` (`tests/security-adversarial.sh`).
  - Compiled out `nc -e PROG` (`CONFIG_NC_EXEC=n`) and implemented `dpkg -x`.
  - macOS live System Root Certificates via lazy `dlopen` of `Security.framework`
    (`SecTrustCopyAnchorCertificates`, still 1 linked dylib `/usr/lib/libSystem.B.dylib`),
    fixing sites chaining to modern roots such as SSL.com TLS ECC Root CA 2022.
  - Distinct TLS error reporting: `http` emits `TLS_CERT_ERROR`/`TLS_ERROR` (no longer
    `NOT_FOUND`), `curl` exits `60`/`35`, `wget` documents `--ca-certificate`/`--no-check-certificate`
    with `--ca-bundle`/`--cacert` aliases and single-prefixed errors, `ssl_client` gains
    `-w SEC` idle/handshake timeout (default 30s).
  - `tar`/`libarchive` refuses extracting through pre-existing symlinks (parent check +
    `O_NOFOLLOW` + dir-over-symlink refusal), replaces empty directories via `rmdir()`
    for idempotent symlink re-extraction, and reports `ENOTEMPTY` instead of `EPERM` on
    non-empty directories (`tests/gotchas-tls-tar.sh` 27/27 on Darwin & Linux).

### `rg` and `fd` applets (patches 0065–0068)

`busybox rg` and `busybox fd` ship as opt-in applets (`CONFIG_RG`, `CONFIG_FD`,
on by default in `build.sh` via `WITH_RG_FD=1`, off with `WITH_RG_FD=0`), so an
agent container can stop downloading `BurntSushi/ripgrep` and `sharkdp/fd`.

- **`rg`** speaks ripgrep's `--json` NDJSON protocol (`begin`/`match`/`context`/
  `end`/`summary`, the same field names, the same `{"text":...}` / `{"bytes":
  "<base64>"}` encoding, `binary_offset`, submatches per match) and the flag
  surface `pi`'s built-in `grep` tool and LLM one-liners use: `-F -i -s -S -w -x
  -v -e -f -P -U --multiline-dotall -n -N --column -b -H -I -l
  --files-without-match -c --count-matches -o -r -q --files --heading
  --color=never|auto|always -0 --max-columns(-preview) --stats --vimgrep -A -B
  -C -m -g --iglob -t -T --type-add --type-list --hidden -u/-uu/-uuu
  --no-ignore* --ignore-file -L -d --max-filesize -a --binary
  --one-file-system --sort(path|modified) --sortr -j -z`.
- **`fd`** covers `-H -I -u/-uu/-uuu --no-require-git -i -s -g -F --exact --and
  -p -a -0 -l -t -e -E -S --changed-within/--changed-before -d --min-depth
  --exact-depth -L --prune --one-file-system --strip-cwd-prefix -C
  --search-path --ignore-file -q -j --max-results -1 -x/-X` with the `{}`,
  `{/}`, `{//}`, `{.}`, `{/.}` placeholders, and prints directories with a
  trailing `/` in fd's sorted order.
- **Shared engines.** `libbb/fastwalk.c` walks with one `readdir` pass per
  directory and consults the ignore stack *before* opening a directory, so an
  ignored subtree costs no descendant syscalls; `libbb/gitignore.c` gained an
  absolute-path v2 stack (user-level rules, the ancestor chain floored at the
  repository root, per-directory `.gitignore`/`.ignore`/`.rgignore`, a fresh
  scope for a nested `.git`); `libbb/filetypes.c` is a 45-language type table.
- **Engine choice.** Regex work goes through the vendored PCRE2 in UTF mode
  (`.` consumes a character, `[[:alpha:]]` stays ASCII, invalid UTF-8 is
  tolerated) with a required-literal prefilter and a pure-literal fast path;
  `POSIX regcomp` remains the fallback when the vendored PCRE2 is absent.

Gates, all green on darwin-arm64 (darwin-amd64 passes the same suite under
Rosetta; both Linux/musl builds compile and pass a smoke suite in
`debian:bookworm-slim`):

| gate | result |
|---|---|
| `tests/rg-fd-parity.sh` | **230 / 230** cases byte-identical to upstream `rg` 16.0.0 / `fd` 10.5.2 (stdout, stderr, exit code), on darwin-arm64 and darwin-amd64 |
| `scripts/bench-rg-fd.sh` | every case within 2.0–2.5x of the upstream p50: 9 MB literal 10.7 vs 6.0 ms, `-i` 10.9 vs 6.6 ms, anchored regex **9.3 vs 10.1 ms**, 3,000-file walk **5.3 vs 10.6 ms**, `fd` walk **5.6 vs 6.4 ms** |
| `grep`/`search` regressions | `tests/grep-simd-parity.sh` 56/56, `tests/llm-support.sh` 79/79, `tests/new-applets.sh` 81/81, `tests/plugin-reports.sh` 28/28 |

Known, deliberate differences: `--type-list` ships ~45 languages with this
project's glob spellings (ripgrep has ~180); walking and scanning are single
threaded so output order is deterministic (`rg -j1` order, fd's sorted order);
`fd -l` prints its own `ls -l`-style columns instead of calling a host `ls`;
`-j/--threads` is accepted as a hint; `.gitignore` is honoured only inside a git
repository (as upstream does), `--pre`, `--encoding` and `RIPGREP_CONFIG_PATH` are
rejected rather than emulated.

### Fast grep/search (patches 0059–0064)

`grep` and `search` now scan in 256 KB blocks with a SIMD substring engine
instead of one `getline()` + `regexec()` per line, recurse with a pthread
work-stealing walk, and verify regex candidates with a linear-time automaton
before falling back to `regexec()`. Every fast path is gated on a strict
eligibility predicate and falls back to the untouched reference loop; output is
byte-identical (proved by `tests/grep-simd-parity.sh`, which diffs the fast and
forced-slow paths across 56 flag/pattern cases, and by
`tests/search-parallel.sh` for the walk).

Measured on a 25 MB / 400k-line corpus, `build/bench-driver`, darwin-arm64
(`./scripts/bench-grep.sh`):

| workload | rg | grep (fast) | grep (reference loop) | vs reference |
| --- | ---: | ---: | ---: | ---: |
| literal, 400k matching lines | 24.9 ms | **17.9 ms** | 1353 ms | 75.6x |
| literal `-i` | 33.2 ms | **18.9 ms** | 1384 ms | 73.3x |
| `-n` line numbers | 39.5 ms | **21.1 ms** | 1324 ms | 62.6x |
| two literals (`-e -e`) | 25.1 ms | **16.2 ms** | 1232 ms | 75.9x |
| literal `-c` | **12.5 ms** | 13.8 ms | 386 ms | 27.9x |
| literal `-q`, no match | **6.6 ms** | 12.0 ms | 496 ms | 41.4x |
| literal, nothing matches | **5.9 ms** | 21.3 ms | 367 ms | 17.2x |
| regex with a literal anchor | **27.8 ms** | 75.3 ms | 1296 ms | 17.2x |
| recursive over `src/` (3k files) | **11.2 ms** | 52.1 ms | 482 ms | 9.3x |

- `0060-simd-search-lib`: `libbb/simd_search.c` — NEON / AVX2 / SSE2 / software
  rare-byte-pair `memmem`, ASCII case-insensitive search, an 8-bucket Teddy for
  2–8 literals, Aho-Corasick above that, a SIMD newline counter, and a
  conservative required-literal extractor for BRE/ERE.
- `0061-grep-block-fastpath`: the block scanner in `grep.c`, pure-literal
  promotion, `-q`/`-l`/`-L`/`-c`/`-m` short-circuits, per-worker 4 MB staging
  buffers written with one `full_write()` per file.
- `0062-grep-search-parallel-walk`: `libbb/parwalk.c` (work-stealing
  `openat()`/`d_type` walk with relative paths for `.gitignore`) plus
  deterministic sorted output for `search`.
- `0063-regex-lazy-dfa`: `libbb/re_ldfa.c`, a bounded lazy-DFA verifier for the
  POSIX ERE/BRE subset — linear time per line, so `grep -E '(a*)*b'` cannot be
  made to backtrack. Unsupported constructs and an exhausted state cache both
  return "cannot decide", which falls back to `regexec()`.

- `0064-lua-bb-grep-bindings`: `bb.grep(haystack, needle [, icase])`,
  `bb.grep_file(path, needle [, opts])` and `bb.search(dir, needle [, opts])` on
  the same SIMD engine, so a Lua script (or `lua --server` coprocess) searches
  without spawning `grep`. `tests/bb-grep-lua.sh`: 25 checks.

`search -P` now runs on PCRE2's JIT: `fetch-vendor.sh` copies `deps/sljit` out of
the pcre2-10.45 tarball and enables `SUPPORT_JIT` plus
`SLJIT_PROT_EXECUTABLE_ALLOCATOR` in `config.h`, and patches sljit's one
glibc-only call (`secure_getenv` -> `getenv`) because Darwin has no such symbol
while the MAP_JIT allocator is the only executable-memory path on Apple Silicon.
Both flags have to be in `config.h`, not on a command line: a `-DSUPPORT_JIT`
alone leaves the header and the objects disagreeing and crashes on the first
match. `search -P` over 400k lines: 4.11 ms with the JIT, 5.06 ms without.

## 0.9.0 — 2026-12-09

Fourteen patches (`0045`–`0058`) and a large change to how this project is built,
optimized, and measured. Nothing in the applet *set* grew (except `killall5`
disabled on Darwin); what changed is that the binaries are built for latency
rather than flash size, the hot shell/`run`/`job`/`sed`/`sha256`/`lua` paths
were systematically accelerated, latent crashes are gone, and the tree carries a
coverage gate, latency harnesses, and refreshed documentation.

- **`check` reads stdin through the fd, not `/dev/stdin` (patch `0045`).**
  - `-L`/case-table input used `xmalloc_open_read_close("/dev/stdin")`, which
    fails with `EPERM` on macOS when stdin is a redirect. It now reads
    `STDIN_FILENO` directly, and frees its allocations on the `-L` path.
- **`sh` (`ash`) quoted heredocs no longer emit `0x81` before `{`, `,`, `}` (P0,
  patch `0046`).**
  - The bash-compat brace parser escaped `{`, `}`, `,` with `CTLESC` whenever
    `SQSYNTAX`/`DQSYNTAX` was active, including `<<'EOF'`. Because `NHERE`
    bypasses expansion the raw byte landed in output files. Gated on
    `eofmark == NULL`.
- **`run`, `replace`, `job`, `peek`, `ast`, `procinfo`, `log` — the 0.8.2 fix
  batch (patches `0046`–`0048`).**
  - `run -r/--prune` reports `pruned=N keep=K` only when there is something to
    report, and emits NDJSON/`-q` output without polluting it; `-J` gains a
    structured prune event.
  - `run -t` framing fixed, `--stamp us|ns|ms|compact` and `--compact-header`
    added, and `idle_cpu_resets` / `child_exit_ms` now appear in text headers,
    `meta` and JSONL exit events.
  - `job`: incremental `--from-byte`/`--from-stderr-byte` scanning instead of
    full-file re-reads, `"exit_code":null` while running, `wait_reason`, early
    crash (`rc=1`) vs wait timeout (`rc=3`), repeatable `--wait-for`,
    `--wait-regex`, `-s` on `start`, live PGID `cpu_ms`, `EEXIST`-safe starts.
  - `job`'s CPU accounting counts reaped children (`ri_child_*`), so a quiet
    parent spawning short-lived workers is no longer IDLE-killed.
  - `ast def` keeps original indentation, decorators and `export`/`const`,
    resolves `Class.method` / `Class::method`, and suggests close symbols on a
    miss; `peek` gains `-l A:+N`, repeatable `-l`, `-b`/`-A`, `-c B:A`;
    `replace` validates `-R` schemas, adds `--all`/`-x all`, `\1`–`\9` and
    `$1`–`$9` groups, multiline `first_diff_line` diagnostics and
    `--old-file`/`--new-file`; `procinfo --fds` resolves socket endpoints;
    `log --follow` watches both streams; `sed` accepts GNU `ADDR,~N` ranges and
    expands `~` in paths; `lua` keeps `bb.null` in arrays.
- **`killall5` and `envdir` no longer crash (patch `0049`).**
  - `killall5 -0` no longer sends `SIGSTOP`/`SIGCONT` while probing.
  - `envdir` used `strchr(buf, '\n')` where `buf` can contain NUL before the
    newline, returning `NULL` and dereferencing it; `chpst`/`envdir` now use
    `memchr(buf, '\n', size + 1)`. `killall5` is disabled on Darwin
    (`prune/darwin-off.txt`), where it is a SysVinit shutdown tool.
- **Startup is ~1.3 ms faster per command and the Darwin binary links libSystem
  alone (patch `0050`).**
  - `iostat` and `lsblk` were the only users of IOKit, which drags in
    CoreFoundation and its 381 dyld initializers. They now `dlopen()` both
    frameworks on first use (`libbb/darwin_lazy.c`); `CFSTR()` is gone (it emits
    `___CFConstantStringClassReference` and re-links CoreFoundation) and the
    IOKit property keys are built from their SDK literals. `nslookup` uses its
    in-tree resolver instead of Apple's `res_9_*`, dropping `-lresolv`.
  - Result: **1 dylib and 5 dyld initializers**, from 4 and 386.
  - `run` reaps with `kqueue EVFILT_PROC/NOTE_EXIT` instead of a 10 ms
    `wait4` poll (XNU tears a dead process down asynchronously), and its
    watchdog reaper is forked only after a 5 ms grace
    (`BUSYBOX_REAPER_DELAY_MS` overrides), with the pump's poll timeout clamped
    so a silent guest cannot delay it. `run --compact-header -- /usr/bin/true`:
    **21.8 ms → 11.5 ms p50**.
- **Built for latency, not size (patches `0051`, `0054`).**
  - `src/Makefile.flags` skips `-Oz`, `-finline-limit=0`, `-fno-builtin-strlen`,
    `-fno-builtin-printf`, `-fno-guess-branch-probability` and `-falign-*=1`
    when `LATENCY_MODE` is set, which `build.sh` does for every non-coverage
    build (macOS via `CC`, Linux via `LATENCY_BUILD=1`). Linux gains `-O2` and
    `-Wl,--gc-sections`; `LINUX_CPU=apple-m1` tunes a dedicated VM build.
  - Vendor libraries (Lua, SQLite, zstd, PCRE2, libyaml, tree-sitter) build at
    `-O3`, with tree-sitter's generated parser tables pinned to `-O1`; SQLite
    loses the progress callback and gains a 16 MB page cache.
  - Linux binaries drop **231 KB** of `.eh_frame`/`.eh_frame_hdr` that nothing
    in a static musl binary unwinds.
  - `COVERAGE=1` is unaffected: it stays `-O0 -g` with no codegen flags.
- **`spawn()` uses `posix_spawnp()` on Darwin (patch `0052`).** `vfork()` is
  deprecated there and `fork()` copies a 15 MB process; this is the one call
  site behind `xargs`, `find -exec`, `tar`, `watch` and `timeout`.
- **VirtioFS / Docker guest work (patch `0053`).**
  - New `bb_is_fuse_path()` (one `statfs`, `FUSE_SUPER_MAGIC`/`V9FS_MAGIC`,
    parent-directory fallback) so callers can state the policy once.
  - `search`, `files`, `index`, `codestat` and `ast` use `d_type` before
    `lstat()` and pass the stat they already have down instead of taking a
    second one; read buffers go from 4 KB to 64 KB
    (`CONFIG_FEATURE_COPYBUF_KB=64`); `index build` keeps one tree-sitter parser
    per walk and skips open/read/SHA-256/parse entirely when a file's
    `(mtime, size)` is unchanged and safely older than "now".
  - SQLite avoids WAL and mmap on a bind mount, where `-wal`/`-shm` mean an
    mmap'd shared file and an `fdatasync` through the fuse daemon per commit:
    **`index build` cold with the database on VirtioFS: 51 → 25 ms**.
- **`ash` runs our own `APPLET_NOFORK` applets in-process (patch `0055`).**
  - When a command resolves to *this* binary — the `dist/` symlink farm on
    `PATH`, or an explicit `/path/to/busybox <applet>` — it runs without
    `fork()`/`execve()`. `CONFIG_FEATURE_SH_STANDALONE` stays off, so PATH
    precedence, `type`, `command -v` and `hash` are unchanged; the identity check
    is one cached `(st_dev, st_ino)` plus the stat `find_command()` already
    takes. `hush`'s NOFORK branch is guarded by `STANDALONE` so it can never
    shadow PATH.
  - **`sh` loop 20× `busybox true`: 106 ms → 6.6 ms p50 (~15×; 13.7× faster than macOS `/bin/sh`).**
- **`ash` `EV_EXIT` in-process self-exec & `sed -n 'A,Bp'` early exit (patch `0056`).**
  - Generalized self-exec resolution in `shell/ash.c` so any non-shell busybox
    applet (`sed`, `awk`, `grep`, `cat`, `tr`, …) runs in-process via
    `run_applet_no_and_exit()` when `EV_EXIT` is set (last command in `sh -c`
    or pipeline stage, no traps), preserving redirections, temp env vars,
    signals, and `PATH` precedence.
  - Fixed `GETOPT_RESET()` on Darwin (`include/libbb.h`) to
    `(optind = 1, optreset = 1)` so Apple BSD `getopt()` (used by `awk`) resets
    cleanly after in-process dispatch.
  - Added `compute_early_stop_line()` in `editors/sed.c` so `sed -n 'A,Bp'`
    (single non-stdin file, finite positive line ranges, no `!`/regex/branch/
    hold/next-line commands) stops reading immediately once `linenum >= early_stop`.
  - Measured vs 0.8.2 on Darwin: `sh -c 'bb sed -n 10,20p run.c'`
    **22.7 → 10.1 ms** (2.25×); `sh -c 'bb awk END{print NR} run.c'`
    **21.9 → 11.3 ms** (1.94×); `sed -n '10,20p'` on 100k lines
    **28.7 → 7.0 ms** (4.09×; 2.5× faster than macOS `/usr/bin/sed`).
- **Event-driven `job` waits (`kqueue`/`inotify`) & `run` fast paths (patch `0057`).**
  - `miscutils/job.c`: replaced 10–25 ms `usleep()` polling in
    `wait_for_ready_file()` and `wait_for_job()` with `kqueue` (`EVFILT_VNODE`)
    on Darwin and `inotify` on non-FUSE Linux filesystems, keeping `stdout`/
    `stderr` fds open across scans (**37.4 → 27.2 ms** p50, **66.7 → 32.0 ms** p95).
  - `coreutils/run.c`: Darwin `posix_spawn`/`posix_spawnp` fast path for
    non-PTY runs (with `O_CLOEXEC` on artifact/timeline/ctl fds so guest fd
    inheritance matches `fork()` exactly); inline `stream_scan` in `pump()` to
    eliminate post-run disk re-reads; 16 KB buffered live timeline writes
    (`tl_flush_live`: `run -t -- seq 1 5000` **145.0 → 23.0 ms** p50, **6.3×**,
    p95 **10.1×**); O(1) `<root>/.seq` run-id hint; `qsort()` in
    `prune_runs()`; and Linux `pidfd_open()` + `close_range()` in
    `reap_wait()` / `spawn_reaper()`.
- **ARMv8 hardware SHA-256 & persistent `lua --server` coprocess (patch `0058`).**
  - `libbb/hash_md5_sha.c`: added ARMv8 NEON SHA-256 hardware block function
    (`sha256_process_block64_arm64`), unconditionally enabled on `darwin-arm64`
    and runtime-gated via `HWCAP_SHA2` on `linux-arm64`. Hashing the ~15 MB
    binary drops **99.6 → 18.8 ms** (5.3×; **4.7× faster** than macOS
    `/usr/bin/shasum`).
  - `miscutils/lua_applet.c`: cached reusable `TSParser *` across
    `bb.treesitter_sexp()` calls, and added `busybox lua --server` persistent
    NDJSON stdio coprocess with per-request `_ENV` isolation, protected JSON
    result encoding, `print()` capture, and `fchdir()` `cwd` restore
    (**35.2 µs p50** per request, >28,000 req/s — ~200× faster than one-shot
    `lua` and ~980× faster than `python3`).
- **Coverage, benchmarks and docs (repo files, not patches).**
  - `scripts/coverage.sh` + `COVERAGE=1` build: LLVM source-based line coverage
    of `src/` with an `--fail-under` gate, 51 suites, upstream `src/testsuite`,
    `ash_test` and `hush_test` corpora, and a report of the top missed files.
  - `scripts/bench-darwin.sh` / `bench-driver.c` and
    `scripts/bench-docker-guest.sh`: `posix_spawn`-based launch timing with an
    OS-floor control row, and an interleaved A/B mode for two builds in one
    container.
  - `tests/`: 30+ new `cov-*` suites, `ash-nofork.sh`, `perf-0.9.0.sh` (49
    checks covering patches `0056`–`0058`), Docker/VirtioFS sweeps.
  - `docs/`: added `docs/CAPABILITIES-VS-STOCK.md` (head-to-head comparison vs
    stock BusyBox & macOS/Linux tools), `docs/APPLETS-AND-RECIPES.md`, rebuilt
    `docs/README.md` across all 170+ notes, and updated `README.md`,
    `BUSYBOX-CONTRACT.md`, `AGENT-FEATURES.md`, and `RELEASING.md` to 0.9.0.
- **Build fix: the x86_64 Darwin slices (repo file `vendor/build-vendor.sh`).**
  - `-mcpu=apple-m1` is gated on `-arch arm64`. It had been keyed off
    `-mmacosx-version-min`, which every Darwin target passes, so
    `darwin-amd64`, `darwin-amd64-pure` and `darwin-universal` failed in the
    vendor archive with clang's misleading
    `unsupported option '-mcpu=' for target 'arm64-apple-darwin'`.
  - Only `./build-all.sh` exercises those targets; `./build.sh darwin-arm64`
    never showed it.

## 0.8.2 — 2026-12-05

- **`run -r/--prune` protocol hygiene (P0, patch `0047`).**
  - Text-mode `pruned=N keep=K` is now printed only when `!json && !jsonl_on && !quiet && gone > 0`, stopping unconditional `pruned=0 keep=N` noise and fixing NDJSON (`-J`) and `--quiet` (`-q`) stdout corruption. Under `-J`, a structured `{"event":"prune","pruned":N,"keep":K}` event is emitted only when `N > 0`.
- **`job` incremental wait scanning, stderr offset, liveness & ergonomics (patch `0047`).**
  - Replaced full-file `file_contains()` re-reads with incremental offset-tracked scanning (`--from-byte` and new `--from-stderr-byte`) with overlap windows, applied to both `wait_for_job()` and `emit_job_status()`.
  - Reports `"exit_code":null` (JSON) / `exit_code=-` (text) while running (`status` and `list`), adds `"wait_reason":"matched"|"exited"|"timeout"`, and distinguishes early crash (`rc=1`) from wait timeout (`rc=3`).
  - Added repeatable `--wait-for STR` (OR semantics), `--wait-regex ERE`, `-s`/`--shell` on `job start`, live PGID `cpu_ms` (resolving `pgid` from `ready` while running), and `EEXIST`-safe `mkdir` claiming for concurrent starts.
- **`ast def` indentation, decorators, scope qualification & miss hints (patch `0047`).**
  - Expands start byte to start-of-line so extracted snippets keep original indentation and leading modifiers (`const`, `export`) and round-trip verbatim into `replace --old`; includes enclosing Python `decorated_definition`, JS/TS `export_statement`/`lexical_declaration`, and Rust `attribute_item`s.
  - Tracks enclosing scope for `Class.method` / `Class::method` queries, falls back to C++/Rust `::sym` suffix matching, and emits up to 5 closest symbol suggestions on stderr (and `"suggestions"` in JSON) when a symbol is not found.
- **`peek` relative spans, repeated `-l`, asymmetric context & `--help` (patch `0047`).**
  - Added `-l A:+N` relative spans (clamped to EOF), accumulated repeatable `-l`/`--lines` flags, added `-b`/`--before`, `-A`/`--after`, and `-c BEFORE:AFTER` (plus JSON batch `before`/`after`), and documented all long flags in `peek --help`.
- **`replace` schema validation, `--all`, regex backreferences & multiline diff (patch `0047`).**
  - Rejects missing/empty `-R` schemas with `rc=2` (`INVALID_ARGUMENT`), and supports multi-file `"files": [...]` with preflight-all-then-commit semantics.
  - Added `--all` / `-x all` / `-x -1` (requiring `>= 1` match), deduplicated `candidates`/`candidate_lines` by line number, added `\1`–`\9` / `$1`–`$9` capture-group expansion in `-r` mode, pinpointed multiline `NOT_FOUND` divergence (`first_diff_line`, `expected_line`, `actual_line`), and added `--old-file`/`--new-file`.
- **`run -t` framing and `-t -b` formatting (patch `0047`).**
  - Fixed stray trailing space in `run -t -b` (`(5x ..0.009247)`).
  - Added `--stamp us|ns|ms|compact` / `--compact-stamps` (collapsing `<1ms` same-stream bursts to `[= out]` / `[= err]` in stdout while preserving full timestamps on disk) and `--compact-header`.
- **`procinfo --fds` socket endpoints & `run` `idle_wait`/`children` diagnostics (patch `0047`).**
  - Resolves `AF_UNIX`, `AF_INET`, and `AF_INET6` socket endpoints via `PROC_PIDFDSOCKETINFO` (Darwin) and `/proc/net/{unix,tcp,tcp6,udp}` (Linux).
  - Snapshots live PGID children and socket endpoints before `SIGTERM` on `IDLE`/`TIMEOUT`, emitting `idle_wait=` and `children=` in text headers, `meta`, JSON, and JSONL exit events.
- **`log --follow -s both` parity (patch `0047`).**
  - Supported `--stream both` in `log --follow` and defaulted `--follow --wait-for` (without explicit `-s`) to watch both `stdout` and `stderr`.

## 0.8.1 — 2026-12-04

- **`sh` (`ash`) quoted heredocs no longer inject `0x81` (`CTLESC`) before `{`, `,`, `}` (P0, patch `0046`).**
  - The bash-compat brace-expansion parser (`readtoken1` `case CWORD:` in `shell/ash.c`) previously emitted `CTLESC` for `{`, `}`, `,` whenever `SQSYNTAX` or `DQSYNTAX` was active, including quoted heredocs (`<<'EOF'`, `<<"EOF"`, `<<\EOF`, `<<-'EOF'`). Because `NHERE` bypasses expansion, the raw `0x81` bytes leaked verbatim into output files.
  - Gating the `CTLESC` escape on `eofmark == NULL` eliminates the corruption while keeping quoted brace suppression (`echo '{a,b}'`, `echo "{a,b}"`, `echo \{a,b\}`) and unquoted brace expansion (`echo {a,b}`) intact.
- **`run` text header and `--help` diagnostics for `idle-cpu` and detached grandchildren (patch `0046`).**
  - Both standard and timeline (`-t`) `run=` text headers now emit `idle_cpu_resets=N` whenever `idle=true` or `idle_cpu_resets > 0`, and `child_exit_ms=N` whenever `child_exit_ms != duration_ms`.
  - `meta` and `--jsonl` exit events now also include `idle_cpu_resets` (and `child_exit_ms` in `--jsonl`).
  - `run --help` now explicitly notes that `-W` / `--idle-timeout` tracks only local process-group CPU (not Docker daemon containers, remote SSH/HTTP servers, or detached daemons).
  - Fixed a small leak in `run`'s `cmdline` assembly loop.
- **`replace` `NOT_FOUND` near-match / whitespace / CRLF diagnostics (patch `0046`).**
  - Both single-edit and transactional (`--request -`) `NOT_FOUND` failures now run a bounded near-match check and report `nearest_lines`, `nearest_line_texts`, and `mismatch_hint` (`"crlf_vs_lf"`, `"whitespace"`, or `"near_match"`) in JSON output, plus human-readable nearest lines and hints on stderr in text mode.
- **Permanent regression coverage (`tests/bugfix-0.8.1.sh` & `test.sh`).**
  - Added 73 checks covering quoted/unquoted/UTF-8 heredocs, `run` text header `idle_cpu_resets` & `child_exit_ms`, `run` `meta` integrity (16 KB+ commands, multi-line spoofed `state=`/`exit_code=`/`pgid=` fields, detached `--pty-split --run-dir`), `replace` near-match hints, and `cat -A` / `-v` / `-e` / `-t` (`CONFIG_FEATURE_CATV`) on Darwin and Linux.

## 0.8.0 — 2026-12-04

- **macOS / Linux parity fixes (`0041`, `0045`)**:
  - `xmalloc_ttyname()` now allocates `PATH_MAX` with a Darwin `F_GETPATH` fallback,
    eliminating sandbox `ERANGE` failures in `tty` / `run --pty` (`tests/pty.sh`: 100/100).
  - `check` reads `STDIN_FILENO` directly instead of opening `"/dev/stdin"` (fixing macOS
    sandbox `EPERM` when stdin is redirected) and frees its allocations on exit.
- **Tiers 1–4 coding-agent applets and embedded pure-C libraries (`0036`–`0040`)**:
  - Shared `json_write` and `.gitignore` matcher (`files`, `search`, `snapshot`, `tree`,
    `codestat`, `ast`).
  - `run`/`log` live primitives (`--stream`, `--jsonl-chunks`, `--ready-file`, `--run-dir`),
    `replace` transactional multi-edit & `candidate_lines`, `patchapply`, `diffstat --hunks`,
    `writefile`, `tree`, `waitfor --file-match`, `outline` spans + tree-sitter AST,
    `brief -E/--strip-ansi/--head-tail`, `doctor --project`, `zip`.
  - Structured coding-agent applets: `http`, `ports`, `toml`, `dotenv`, `codec`, `semver`.
  - Embedded pure-C vendor libraries (`vendor/fetch-vendor.sh`, `vendor/build-vendor.sh`):
    `lua` (Lua 5.4.7 + `bb.*` helpers), `sqlite` (SQLite 3.49.1 with JSON1/FTS5), `zstd` /
    `unzstd` / `zstdcat` (zstd 1.5.7), PCRE2 10.45 (`search -P`), tree-sitter 0.25.3.
- **Tiers A–C expansion (`0042`–`0044`)**:
  - **Tier A**: Seamless `tar --zstd` / `.tar.zst` / `tar -a`, `run -t --brief`,
    `run --jsonl-chunks` `idle_ms`, `run --ctl PATH` (`0600` control FIFO), `job`
    background job supervisor, and `peek` `--around`/`--from-byte` + JSON key fixes.
  - **Tier B**: Expanded tree-sitter to 14 MIT grammars (+C++, Java, JSON, YAML, HTML, CSS),
    `ast` (`def`/`query`/`diff`/`dump`/`langs`), `outline` C++/Java AST, `index`
    incremental SQLite FTS5 + tree-sitter workspace symbol index, expanded `lua` `bb.*`
    bindings, and `sqlite --import TABLE=FILE` (CSV/TSV/JSON/NDJSON).
  - **Tier C**: `yaml` (libyaml 0.2.5), `json --gron`/`--ungron`, Mbed TLS 3.6.3 LTS
    (selected under GPL-2.0-or-later) powering native HTTPS TLS 1.3/1.2 in `http`, X.509
    `cert inspect`/`verify`, and `codec jwt-verify` (HS256/RS256/ES256); plus pure-C `xml`
    (XML & forgiving HTML5 DOM with CSS/XPath-lite selectors), `fswatch` (`kqueue`/`inotify`),
    `codestat`, `procinfo` (`libproc`/`/proc`), and `search --replace` (with PCRE2 `$1`).

## 0.7.0 — 2026-11-29

- **`run --idle-timeout` no longer kills a guest that is working.** Idle was "no output
  for N seconds" and nothing else, so silent CPU-bound work — a compile, a link, a test, a
  simulation, anything whose output goes to a file — was ended exactly like a hang.
  Measured: a loop with 2961 ms of CPU in 3038 ms, killed as idle by `--idle-timeout 3`.
  The deadline now also reads the CPU time of the guest's process group (a few samples per
  idle window) and restarts the silence whenever it has advanced by 2% of one core or more.
  A real hang uses no CPU and is ended as before; work at 5% of a core is left alone.
  Advertised as feature `idle-cpu` in `--caps`. Patch `0023`.
- **`xxd -s N` at exactly EOF no longer dumps the file a second time.** The shared
  dump engine (`libbb/dump.c`) subtracted `st_size` from the skip and returned with the
  stream still at byte 0, so `xxd -s 16 f` on a 16-byte file printed the whole file again
  under address `00000010`; `hexdump -s`/`hd -s` had the same defect. The whole-file skip
  now tells `next()` that the file is consumed, which moves on to the next file and, with
  none, prints nothing. `od -j` already refused a skip past EOF and is unchanged; `-s`
  past EOF was already empty. Patch `0024`.
- **Coreutils parity for four applets.** `date -d` now takes GNU-style strings:
  ISO-8601 with `T`/`Z`/`±hh:mm` (plus fractional seconds), `now`/`today`/`yesterday`/
  `tomorrow`/`midnight`/`noon`, and relative steps (`2 days ago`, `+3 hours`) after an
  `@epoch` or ISO base. Month arithmetic goes through `mktime()` like coreutils, so
  `2023-01-31 1 month` is `2023-03-03` and a DST day is 23 or 25 hours, not 24. Every
  legacy layout still parses (14-case comparison against the previous binary: identical).
  `cut --complement` selects everything *not* listed; overlapping ranges are unioned first,
  and complementing a full selection prints one empty line per input line. `seq -f FMT`
  prints each number through exactly one `printf(3)` floating conversion, rejecting `%d`,
  two-directive formats and a format with no directive (`-f` with `-w` is an error, as in
  coreutils). `ln -r` stores a relative symlink target, resolving the link's directory
  with `realpath()` so `/tmp` and `/private/tmp` agree, and keeping a dangling basename
  (`../nope`). Patches `0025` (date), `0026` (cut), `0027` (seq), `0029` (ln).
- **`date -f FILE`** (added to patch `0025`): every line is parsed like `-d` and printed
  through the same `+FMT`/`-I` format, so a file of `@epoch`, ISO and relative strings can
  be converted in one call. `-f -` reads stdin; a bad line dies with the same
  `invalid date` message; `-d` and `-f` are mutually exclusive, as in coreutils.
- **`uniq -D`** (patch `0030`): print every line of each duplicate group, not just the
  first as `-d` does. The group is buffered, so `-D -c` puts the count before each line
  and `-z` still NUL-terminates. `-d`, `-u` and `-c` output is unchanged.
- **GNU long aliases** (regenerated `0003`): `ln --relative` maps to the `-r` from `0029`,
  and `seq --equal-width`/`--separator` map to the existing `-w`/`-s`. The shared table
  stays the only place a long name is declared, so the aliases cost one row each.
- **Three applets a busybox user expects are now built** (config only, every target):
  `uncompress` (.Z), `unlzop` and `lzopcat` (both were already compiled as part of
  `lzop`, just not linked as applets). Census at the time of writing: upstream defines
  467 applet names, the Linux build has 434, the Darwin build 286; of Linux's 33 missing
  names 28 are SELinux/MTD/tc/reiser/`inotifyd` kernel-only applets. `ar` stays off: its
  long-name archives are unreadable by BSD/GNU `ar` (`/usr/bin/ar x` reports
  `a.txt/: No such file`), and upstream marks it "needs to be improved".
- **Leak fixes found by ASan/LSan and macOS `leaks`.** The decompressed usage table
  (~80 KB) was freed only under `FEATURE_CLEAN_UP`, so every `--help`/usage error leaked
  it; it is now freed unconditionally. `replace --lines` handed `xmemdup`'d text to
  `collect_matches()`, which reads it with `strlen()` — a heap-buffer-overflow ASan
  reported as `READ of size 5`; it is `xstrndup`'d now, and the verb strings are freed.
  The hexdump/xxd/od engine never released its format units or block buffers: new
  `bb_dump_free()` plus a `PR.own_fmt` flag, called from all three applets. `xxd -r`
  leaked the dumper it allocated and never closed its input; both fixed. `tests/leaks.sh`
  runs a 46-command corpus under `leaks --atExit` (Darwin) or LeakSanitizer (Linux ASan).
- **Capability discovery tells the truth.** `--caps --format json` now derives its features from
  `ENABLE_*` and includes why/check/snapshot/patchcheck/bench/column plus the seven new
  applets; `--caps --tools` emits one NDJSON record per agent applet
  (`name`, `usage`, `exit_codes`, `budget`). `why APPLET` checks the applet table first, so an
  enabled applet is never reported "disabled" again, and an absent one reports `absent` with
  the `.config` line or a hint to pass `-C build/<target>/.config`. Patch `0033`.
- **Seven applets for long tool-driven work** (patch `0032`): `files` (sorted inventory with
  mode/size/mtime, optional sha256 and EOL, `--glob/--exclude/--type/--max-depth/--changed-since`,
  byte budget and `--after` continuation), `checkpoint` (content-addressed save/list/restore/diff
  under `.busybox-agent/objects`, atomic restore, symlink refusal), `plan` (NDJSON-ish task state
  with add/next/done/list/status, atomic under a lock), `search` (bounded literal/ERE with
  `-l/-c/-C`, `--glob`, `--max-matches/--max-bytes`, NDJSON, binary skip), `csv` (RFC 4180 →
  NDJSON or TSV, `--header`, `--columns` by index or name), `file` (magic-byte type and MIME,
  `--brief/--mime/--json`) and `diffstat` (per-file +/- from a unified diff, text or JSON).
- **Editing and verification verbs.** `replace` gained `--lines A:B --with STR|--with-file FILE`,
  `--delete-lines A:B`, `--insert-before STR --text STR` and `--insert-after`; it keeps the
  all-or-nothing preflight, `--sha256`, `--dry-run` and atomic write. `check` gained `--list`,
  `--only NAME`, and per-case JSON `status`/`duration_ms`. `peek` gained `--eol` (lf/crlf/mixed/
  none/binary plus `final_newline`), while `-l 5:9,40:60` and `--diff HASH` were already present.
- **`dd status=progress`** (patch `0031`): one CR-terminated line per second on stderr
  (`N bytes (…) copied, T s`), followed by a newline before the summary. The first line
  cannot appear before one second has elapsed, so a fast `dd bs=1M count=4` prints exactly
  what it did before; `status=none` still silences everything.
- **`date --rfc-3339=date|seconds|ns` and `--iso-8601[=SPEC]`** (patch `0025`): GNU's long
  spellings. RFC-3339 uses a space separator and a `+hh:mm` offset; `ns` prints nine digits
  (all zero without `CONFIG_FEATURE_DATE_NANO`, which this build leaves off). `--iso-8601`
  maps onto the existing `-I`, so `--iso-8601=seconds` is `-Iseconds`.
- **`ls --time-style=full-iso|long-iso|iso|locale|+FMT`** (patch `0003`, which owns `ls.c`):
  `--time-style=X` and `--time-style X` both work. The option has no free bit — ls already
  uses all 32 of `option_mask32` and the 33rd is the ignored `-k` — so it is peeled off
  `argv` before `getopt32long` instead of adding a table row. `iso` prints the year for
  files older than six months, like coreutils; the default and `--full-time` are unchanged.
- **`xxd` closed four of its gaps.** `-u` upper-cases the hex digits (and the `0X` prefix
  in `-i`, matching vim), `-s +N` is accepted as `-s N`, `-s -N` starts N bytes before EOF
  (and `-r -s -N` subtracts N from the dump's addresses), and `xxd IN OUT` writes to a
  file. Patch `0028`; the remaining gaps (`-b -e -E -d -C -v`, `-a` autoskip, `-r`
  strictness, the `-i` trailing comma) are listed by the suite as GAP.
- **`tests/coreutils-parity.sh`**: 88 checks for the applets above — pinned `@epoch`
  date arithmetic, ISO/timezone forms, legacy layouts, month and year overflow, `-f`
  batch files and stdin, `--rfc-3339`/`--iso-8601`, `--complement` on fields/bytes/chars with overlaps and a full
  selection, `seq -f` goldens and its errors, `uniq -D` with and without `-c`, and
  `ln -r` at one and two levels plus a dangling target and the `--relative` alias,
  `dd status=progress` on a slow pipe, and `ls --time-style` in every spelling. Every check
  runs under `TZ=UTC0` in a temporary tree, so it is identical on musl and libSystem.
- **`tests/xxd.sh`**: 85 conformance checks for the advertised xxd surface — dump goldens
  for `-g -c -l -s -o -p -ps -i -u`, reverse round-trips on six corpora, fixed dumps with
  gaps/descending offsets/CRLF/ASCII columns, `-s` at the EOF edge and from EOF on a file
  and on stdin, the `xxd IN OUT` form, and the error paths. `--ref /usr/bin/xxd` adds a
  differential matrix and fails on any divergence outside the 11 known gaps, which are
  printed as `GAP`.

## 0.6.1 — `json --set`/`--delete`, and compact timeline stamps

- **`json` can write.** `json -f FILE -g .a.b --set --value 42` sets a member
  (`--json-value` for a typed value instead of a string) and `--delete` removes
  one, with `--dry-run` printing the result and writing nothing. The document is
  re-serialised only after the edit applies to a parsed tree, so a parse or path
  failure leaves the file untouched.
- **`run -t` stamps are compact.** `[   0.019841 out]` became `[0.019841 out]`:
  the seconds field is unpadded and fractional digits are trimmed, so the same
  information costs fewer bytes per line. `run -t -n` keeps nanosecond
  resolution and still reports `res_ns`.
- **Suite updates** for the trimmed stamp shape (`tests/agent-ops-sweep.sh`
  asserts 1-6 and 1-9 fractional digits rather than a fixed width), and
  `tests/new-applets.sh` covers the JSON writer.

## 0.6.0 — darwin/linux parity, ns timeline, richer run metadata

- **`ip neigh` and `ip tunnel` on Darwin.** `ip neigh` reads the ARP cache through
  `sysctl(NET_RT_FLAGS, RTF_LLINFO)` and `flush` sends `RTM_DELETE` per entry;
  `ip tunnel` creates and configures `gif` clones with `SIOCIFCREATE` and
  `SIOCSIFPHYADDR`. `ip` now accepts and rejects exactly what the Linux applet
  does, case by case, and `ip --help` lists `address|route|link|tunnel|neigh` —
  only `rule` is absent, because it is netlink-only.
- **`run` / `sh --format json` say what happened.** `exit_kind` plus
  `signal`/`signal_name` (a killed child no longer reads as a bare `-1`),
  `argv[]` with real argument boundaries and `argv0_resolved`,
  `cpu_user_ms`/`cpu_sys_ms`/`max_rss_kb` from `wait4`,
  `stdout_lines`/`stderr_lines`/`binary`/`final_newline`/`dropped_bytes`,
  `replay`, `inputs_hash`, `view_next`, `busybox_version`, and the guest shell's
  final `cwd` beside `busybox`'s own absolute path. `-x/--effects` reports the
  files added, changed or removed under the run's cwd.
- **Nanosecond timeline.** `run -t -n` stamps every line and declares the clock's
  real granularity (`res_ns`, measured 41 ns here). Darwin uses
  `CLOCK_MONOTONIC_RAW` because its `CLOCK_MONOTONIC` is 1 µs quantised.
- **Darwin/Linux parity pass.** Option diagnostics are one message owned by
  busybox instead of each libc's own (`getopt32` applets plus `head`, `awk`,
  `hexdump`, `hush`, `rpm`, `unzip`, `dc`, `nmeter`, `ifconfig`); `mount`,
  `umount` and `mkpasswd` help text are identical; `arch` reports `aarch64`.
  Audit result: 451/453 option probes and 111/132 behavioural probes identical,
  with the residue being pruned capabilities and machine data.
- **Patch series re-cut.** Each file is owned by exactly one patch, and
  `tests/patch-reconstruct.sh` proves that applying the series to the upstream
  base reproduces `src/` with 0 differing files.
- **New tooling.** `tests/platform-probe.sh` + `tests/platform-diff.sh` audit two
  binaries probe by probe; `tests/patch-reconstruct.sh` validates the series;
  `tests/agent-ops-sweep.sh` grows to 1300+ checks.

## 0.5.1 — fixes from the plugin's defect reports

- **`run --prune N` works with `--timestamps`.** It unlinked a fixed list
  (`stdout`, `stderr`, `meta`) and then `rmdir` failed on the extra `timeline`
  file, so a wrapped session — which always asks for the timeline — never pruned.
  The directory is now emptied entry by entry: 8 runs with `-t --prune 3` leave 3.
- **`unzip a.zip -d DIR` extracts.** BSD getopt stops at the first non-option, so
  on macOS `-d out` was read as member names: nothing matched and the exit status
  was 0 while the same command worked on Linux. `-d DIR`, `-dDIR` and `-qd DIR`
  are peeled out of argv wherever they appear.
- **The text timeline keeps head *and* tail.** `run -t` printed only the first M
  lines; a failing suite therefore hid its failure at the end and the plugin had
  to spend a retrieval on `log RUN --lines N-40:N`. Three quarters of the budget
  now go to the head, one quarter to the tail, with one marker between.
- **One id per diagnostic.** `--error-ids` printed both `E FAILED` (from
  getopt's option message) and `E USAGE` (from `bb_show_usage`) for a single
  usage error. An unknown option is now marked as a usage error and
  `bb_show_usage` does not repeat an id that already went to stdout.
- **brief's budget hint is true again**: it said `-B 0` meant "no limit" while
  `-B 0` is a zero budget, and `-R` is now documented as literal.
- New `tests/plugin-reports.sh` — 26 checks named after the report each one
  guards. `tests/streams.sh` is 37/37 again.

## 0.5.0 — a real terminal for the guest (`run --pty`)

- `run -Y`/`--pty` launches the guest under a fresh pty: the slave is the child's
  0/1/2, `setsid()` makes the child a session leader and `TIOCSCTTY` makes the
  slave its controlling terminal, so `isatty()`, `tty`, `/dev/tty`, `stty` and
  every full-screen tool behave as they would in a terminal. The master is
  drained like any other stream, so the merged output still lands in the
  `stdout` artifact and the view budgets are unchanged. `--pty-raw` (line
  discipline off), `--pty-split` (stderr keeps its own pipe) and
  `--pty-size COLSxROWS` modify it; `sh --pty` dispatches the whole shell
  through `run --pty`.
- The environment is *not* touched by pty mode: the guest sees exactly the
  variables a pipe run would see (checked byte for byte by the suite), plus the
  parent's terminal size, which the pty inherits when the parent has one.
- stdin is fed through the master (`--stdin FILE`, or a piped parent stdin) and
  terminated with `VEOF` - twice when the input ends mid-line - so line readers
  get a real EOF rather than a hang. Feeding is byte-exact up to the platform's
  canonical line limit; `--pty-raw` is byte-exact beyond it.
- Fixed: `run`'s cancellation was dead code. `bb_signals()` takes `1 << signo`,
  and `run` passed `1 << (signo - 1)`, so the handler was installed on SIGHUP
  and SIGALRM: a SIGTERM to the wrapper killed it outright (128+15) instead of
  recording the cancellation and returning the documented exit 3.
- Fixed: two concurrent runs in the same artifact root could pick the same run
  id and truncate each other's artifacts. The id is now claimed with `mkdir`
  and re-scanned on `EEXIST`.
- New `tests/pty.sh` — 100 checks on the guest's terminal: identity, capture
  fidelity (binary, NUL, 228 KB), the option matrix, stdin feeding and EOF,
  exit codes and deadlines, environment inheritance, JSON/meta surface,
  concurrency, and fd/artifact hygiene. 100/100 on darwin-arm64, darwin-amd64
  (Rosetta), linux-arm64 and linux-amd64.
- `tests/streams.sh` skips `linuxrc`: in a container it swallows `SIGTERM`, so
  the applet sweep could never get past it.

### Also in 0.5.0 — child cleanup when the wrapper is killed

- `run` and `sh` now start a watchdog in its own process group that kills the
  command's group when the wrapper disappears for **any** reason, `SIGKILL`
  included (which cannot be caught). `kill -9` of busybox now stops the work it
  started instead of orphaning it.
- `sh` becomes its own process-group leader when non-interactive, so one group
  kill reaches every child; interactive shells are left alone (job control).
- New `tests/wrapper-signals.sh` — 21 checks: TERM/INT/HUP/KILL against `run`
  and `sh`, guests that ignore TERM, grandchildren, and that ordinary exit
  codes, output and process hygiene are unchanged.
- New `tests/reaper.sh` — 50 checks on the watchdog itself: 5 signals × 3 guest
  shapes per applet, no watchdog left after success or after a kill, no
  premature kill while the wrapper lives, nested wrappers, and three concurrent
  runs stopped at once.
- The watchdog is stopped before the wrapper returns, so it is never visible to
  a process scan of a completed run.

## 0.4.0 — deadline control, output reduction, contract audit

Second agent-facing release. Everything below is carried in `patches/`
(`0004` shell and libbb ergonomics, `0006` core ops, `0008` run/log,
`0015` runlevel) and verified by four suites on darwin-arm64 and, for the
deadline work, in `almalinux:9`.

### Deadlines that hold when the guest fights back

- `run --timeout SECS` exits **3** on expiry, never 124 and never 128+N;
  `--kill-after` (default 2 s) escalates SIGTERM to SIGKILL for the whole
  process group.
- `run --timeout 0` means "the deadline has already passed".
- `sh --timeout SECS` gives the shell the same guarantee. It is implemented by
  dispatching to `run --timeout --quiet` in-process, because ash resets signal
  dispositions while it waits on a child — an in-shell alarm measurably returned
  142/143/158 and could never produce exit 3.
- New `run --quiet`: captured streams only, no summary, so a dispatching
  wrapper is output-identical to a plain shell.

### Output reduction built in

- `run --brief stdout|stderr|both` and `sh --brief [stream]` pipe a stream
  through `brief -d`; `--brief-json` emits brief's schema-1 payload instead of
  the text view, and `run --format json` adds nested `stdout_brief` /
  `stderr_brief` objects.
- `sh --brief` accepts only `stdout`, `stderr` or `both` as a value, so
  `sh --brief script.sh` runs the script instead of eating its name.

### Shell and applet behaviour

- `log --stream timeline` interleaves stdout and stderr by timestamp, with a
  separate printed budget so a small budget shortens the view and not the
  evidence on disk.
- `runlevel` writes its failure diagnostic to stderr (patch 0015).
- `peek -p --format json` now emits `preview` (hex) and `guessed_type`, so a
  binary file is describable instead of merely flagged.
- `replace --sha256` accepts the 12-digit prefix `peek` prints.
- `replace --request` continues past `INVALID_ARGUMENT` but stops on
  `STALE_INPUT`/`NOT_FOUND`, reporting how many edits were skipped.
- `log --stream both --format json` emits two objects instead of text inside
  the array; `log NOSUCH` carries a `message`; `waitfor --timeout 0` performs a
  single attempt.

### Tests

- `tests/streams.sh` — 37 checks on stdout/stderr discipline and error ids.
- `tests/timeout-resilience.sh` — 50 checks: guests that trap TERM, ignore
  TERM/INT/HUP, exit 0 on TERM, leave grandchildren, plus sub-second deadlines.
- `tests/timeout-resilience-matrix.sh` — 200 checks: 10 hostile guests × 4
  invocation paths × 5 assertions. Survivors are found by pid file and
  `kill -0`, because a command-line scan goes blind once the guest exec()s its
  last command; both suites refuse to run unless a deliberately leaked process
  is detected first.
- Existing suites unchanged: `test.sh` 198, `tests/agent-ops.sh` 1299.

## 0.3.0-dev — agent operations (patches 0006-0008)

Adds the agent-facing surface specified in `AGENT-FEATURES.md`: bounded reads
with a truncation cursor, guarded all-or-nothing edits, captured execution with
retrievable artifacts, and readiness polling. Darwin verified; Linux runtime
verification outstanding (see `docs/instructions/agent-ops-patches-0006-0008-what-shipped-and-what-is-unverified.md`).

New applets (269 on Darwin, 416 on Linux):

- `peek` — numbered, byte-budgeted reads with `version=sha256:...`, `--lines`,
  `--around`, `--from-byte` continuation, `--request` batches, binary detection.
- `replace` — literal replacement with `--expect N` match count, `--sha256`
  precondition, `--dry-run`, `--follow` symlink policy, atomic temp+rename.
- `waitfor` — one deadline for `--file`, `--tcp`, `--unix`, `--http` (`--expect`
  status); `https://` is deliberately out of scope.
- `run` / `log` — stdout/stderr captured to 0700 artifacts, process-group
  TERM→KILL, `run=R<n>` ids, retrieval by line range, pattern or `--meta`.
- `doctor` — cwd, executable, temp writability and named tool paths only.
- `busybox --caps [--format json]` — schema, version, platform, arch, applet
  count and compiled-in features.

New libbb module: `json_read` (strict RFC 8259 subset, duplicate keys rejected).

Contract: exit codes 0/1/2/3 only (never 124, never 128+N), `{"schema":1,...}`
for every structured output, and an explicit `truncated`/`next` pair instead of
silent truncation.

Tests: `./test.sh` 168 → 198 checks, all passing on `darwin-arm64`,
`darwin-arm64-pure` and `darwin-amd64`. Binary growth +4.0 % (inside the 5 %
budget); `-pure` still links libSystem only.

## 0.2.x — Darwin port and agent ergonomics (patches 0002-0005)

Port to macOS (263 applets), GNU long options for short-only applets
(`CONFIG_FEATURE_GNU_LONG_OPTS`, 415 rows over 77 applets), and the 0004
ergonomics set: `grep --include/--exclude`, `find -printf`, `printf %q`,
`env -C`, `xargs -d`, `realpath -m`, `mktemp --suffix`, `split -d`, `column`,
ash brace expansion, `${v^^}`, `$SECONDS`.
