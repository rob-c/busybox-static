# busybox-static

Statically linked [busybox](https://busybox.net) built from **upstream git master
(1.39.0.git)** for **Linux, macOS, FreeBSD, and Windows** — tuned for **ultra-low
latency**, **cross-platform flag parity**, **24-bit RGB terminal output**, and
**agent/container/security workflows** in one lean binary plus an optional on-demand
tree-sitter grammar sidecar.

**Project release: `0.11.0`** (see [VERSION](VERSION) and [CHANGELOG.md](CHANGELOG.md)) —
178 incremental patches (`patches/0001`–`0178`) plus 10 statically linked GPLv2-compatible
C libraries (Lua 5.4.7, SQLite 3.49.1, zstd 1.5.7, PCRE2 10.45, tree-sitter 0.25.3 with
14 core / 53 full language grammars, libyaml 0.2.5, Mbed TLS 3.6.3 LTS, jq 1.7.1, samurai
1.2, and libgit2 1.9.7).

> **New here?** Read **[What `busybox-static` Does Better Than Stock BusyBox & System Tools](docs/CAPABILITIES-VS-STOCK.md)**,
> **[Applets & Recipes](docs/APPLETS-AND-RECIPES.md)**, and **[Container Images & Recipes](containers/README.md)**.

| target | format | link | binary + sidecar | applets | runs on |
|---|---|---|---|---:|---|
| `linux-amd64` | ELF x86-64 | **fully static** (musl, `0 NEEDED`; sidecar `0 NEEDED`) | 8.1 MB + 11 MB `.grammars.so` | 544 | any Linux kernel (`FROM scratch` ready) |
| `linux-arm64` | ELF aarch64 | **fully static** (musl, `0 NEEDED`; sidecar `0 NEEDED`) | 7.6 MB + 11 MB `.grammars.so` | 544 | any Linux kernel (`FROM scratch` ready) |
| `darwin-arm64` | Mach-O arm64 | **libSystem only** (5 dyld inits; lazy `IOKit`/`Security`) | 7.6 MB + 11 MB `.grammars.dylib` | 397 | **every Apple Silicon Mac (11.0+)** |
| `darwin-amd64` | Mach-O x86-64 | **libSystem only** (lazy `IOKit`/`Security`) | 8.2 MB + 10.5 MB `.grammars.dylib` | 397 | **every Intel Mac (10.13+) + Rosetta** |
| `darwin-universal` | universal2 (both) | **libSystem only** (lazy `IOKit`/`Security`) | 15.8 MB + 21 MB `.grammars.dylib` | 397 | **every Mac, one binary + one dylib** |
| `darwin-arm64-pure` | Mach-O arm64 | **libSystem only** (no framework `dlopen`) | 7.6 MB + 11 MB `.grammars.dylib` | 392 | every Apple Silicon Mac (11.0+) |
| `darwin-amd64-pure` | Mach-O x86-64 | **libSystem only** (no framework `dlopen`) | 8.1 MB + 10.5 MB `.grammars.dylib` | 392 | every Intel Mac (10.13+) |
| `freebsd-arm64` | ELF aarch64 | base `libc`/`libthr`/`libm` only | 7.0 MB + 12 MB `.grammars.so` | 396 | FreeBSD 14+/15+ arm64 |
| `freebsd-amd64` | ELF x86-64 | base `libc`/`libthr`/`libm` only | 7.6 MB + 12 MB `.grammars.so` | 396 | FreeBSD 14+/15+ amd64 |
| `windows-amd64` | PE32+ x86-64 | standard Windows OS DLLs only | 8.3 MB + 11 MB `.grammars.dll` | 378 | Windows 10/11 x64 (`hush` NOMMU shell) |
| `windows-arm64` | PE32+ aarch64 | standard Windows OS DLLs only | 7.6 MB + 11 MB `.grammars.dll` | 378 | Windows 10/11 ARM64 (`hush` NOMMU shell) |

Dynamic Linux variants (`linux-{amd64,arm64}-musl-dyn`, `linux-{amd64,arm64}-glibc`) are also
supported by `./build.sh` for Alpine and AlmaLinux/RHEL containers (see [containers/README.md](containers/README.md)).

### On-demand grammar sidecars (`TS_LAZY=1`, all 4 platforms)

Every release target ships a **~7.5–8.5 MB** main binary plus an optional **~11 MB**
tree-sitter grammar sidecar (`libbb_grammars.{so,dylib,dll}`):

- **Static Linux (`0 DT_NEEDED`):** both `busybox` and `libbb_grammars.so` have zero
  `DT_NEEDED` entries. An in-process ELF64 loader (`libbb/ts_langs.c`) maps and relocates
  the sidecar on first grammar use, so `FROM scratch` containers stay fully static and load
  grammars without `ld.so` or libc.
- **macOS & FreeBSD:** `dlopen()`s `libbb_grammars.dylib` / `libbb_grammars.so` on first use.
- **Windows:** `LoadLibraryA()` / `GetProcAddress()` loads `libbb_grammars.dll` on first use.
- **Search order:** `$BB_GRAMMARS` → beside the executable → `../lib/libbb_grammars.{so,dylib,dll}`.
  Without the sidecar, all non-AST applets work normally (~8 MB footprint) and grammar applets
  degrade cleanly with exit code 2 instead of crashing.
- **Knobs:** `TS_GRAMMARS=core` (default 14 languages, ~11 MB) or `TS_GRAMMARS=full` (all 53
  languages, ~55 MB); `TS_LAZY=0` links grammars into a single fat file.

Since 0.9.0 (`patches/0050`), **even the full Darwin builds link `/usr/lib/libSystem.B.dylib`
alone** — `iostat` and `lsblk` lazy-`dlopen()` `IOKit` and `CoreFoundation` on first use
(`libbb/darwin_lazy.c`), and `nslookup` uses its in-tree DNS resolver instead of `-lresolv`.
That cuts link-time dylibs from 4 to **1** and dyld initializers from 386 to **5** (~1.3 ms
saved on every process launch). The `-pure` variants drop `nslookup`, `iostat`, and `lsblk`
at compile time.

---

## Why this build exists (highlights)

- **One binary, 56 `--caps` features, 10 embedded C engines:** full POSIX userland +
  LLM dev toolbelt (`rg`, `fd`, `git`, `jq`, `yq`, `bat`, `sd`, `fzf`, `scc`, `gron`,
  `difft`, `ast-grep`, `ninja`, `just`, `mlr`, `curl`, `duckdb`), supervised execution
  (`run`/`log`/`job`/`waitfor`/`brief`), version-guarded atomic edits
  (`peek`/`replace`/`writefile`/`checkpoint`/`snapshot`), 53-language tree-sitter AST &
  FTS5 code index (`ast`/`outline`/`index`/`search`/`codestat`), structured data (`json`,
  `yaml`, `toml`, `xml`, `dotenv`, `csv`, `semver`, `codec`), unified verified TLS 1.2/1.3
  (`http`, `curl`, `wget`, `ssl_client`, `ssl_server`, `nc --ssl`, `waitfor`, `cert`, `git`),
  `zstd`/`tar --zstd`/`zip`, `sqlite` 3.49.1, and `lua` 5.4.7 (with `bb.*` C helpers and
  a persistent `--server` NDJSON coprocess at **~35 µs/request**).
- **A machine-readable output contract (patches `0006`–`0220`):** every budgeted applet
  (`peek`, `replace`, `run`, `log`, `job`, `search`, `files`, `brief`, `http`, `sqlite`,
  `ast`, `check`) reports the exact ceiling that bounded its output. In `--format json` a
  `"budget":{"bytes":N,"source":"env|flag|default"}` object sits in the envelope, and
  truncation carries a continuation cursor (`"next":{"from_byte":N}`, `{"after":"name"}`,
  `{"path":...,"line":N}`) a harness can feed back verbatim (`--from-byte`, `--after`, `--after PATH:LINE`). One shared env ceiling,
  `BUSYBOX_MAX_OUTPUT_BYTES`, caps every flag default in the process — it can lower any
  budget, never raise one, and an unparseable value is ignored. `busybox --caps --tools`
  is the truth table: per tool, its exit codes, its budget capability (`"budget":true` only
  where a `-B`-style flag exists) and its cursor kind
  (`"next":"from_byte"|"after"|"after_path"|"run_id"|"none"`).
  The `check` case-table runner validates the whole table before running anything
  (`INVALID_ARGUMENT` with the offending line number, instead of silently skipping) and
  takes `--after NAME` to resume a truncated report.
- **The binary describes its own extension surface (patch `0224`):** `busybox lua --api`
  prints every `bb.*` binding — all 40+ functions, every kernel/bus sub-table, the JSON
  `null` sentinel — with a signature and a one-line doc, as text or one
  `--format json` object; `bb.api()` hands the same registry to scripts, and a
  reflection test (`tests/lua-helpers.sh`) fails when the registry and the live `bb`
  table disagree. `busybox --caps --tools` now lists the shell too: a `sh` row with the
  agent options ash has taken since patch `0138` (`--format json`, `--max-bytes`,
  `--timeout`, `--timestamps`, `--pty*`, `--brief`), truthfully marked
  `"budget":true` and `"next":"run_id"` because they dispatch through `run`;
  `ash --help` documents them.
- **Built for latency, not flash size (`patches/0050`–`0058`):**
  - `-O2` (`-mcpu=apple-m1` on Darwin arm64), `-O3` vendor libraries, zero `.eh_frame` bloat
    on Linux static builds.
  - **`ash` self-exec `NOFORK` + `EV_EXIT` (`0055`–`0056`):** runs our own applets in-process
    without `fork()`/`execve()` and **without** shadowing `PATH` (`20× true` loop: **6.6 ms**
    vs 90.3 ms in macOS `/bin/sh` — **13.7× faster**).
  - **ARMv8 NEON hardware SHA-256 (`0058`):** hashes a 15 MB binary in **14.3 ms** vs
    67.7 ms in macOS `/usr/bin/shasum` (**4.7× faster**).
  - **`sed -n 'A,Bp'` automatic early exit (`0056`):** stops reading at the upper line bound
    (**5.2 ms** vs 13.0 ms in macOS `/usr/bin/sed` on 100k lines).
  - **Event-driven `run` & `job` (`0050`, `0052`, `0057`):** Darwin `posix_spawn`, `kqueue`
    reaping & `EVFILT_VNODE` waits, Linux `pidfd_open` / `inotify` / `close_range`, deferred
    reaper, inline stream scanning, 16 KB buffered live timeline (**6.3× faster** on 5,000-line
    `run -t`), and O(1) `.seq` run IDs.
  - **Docker / VirtioFS fast paths (`0053`):** `bb_is_fuse_path()`, 64 KB copy buffers,
    `d_type`-first dirwalks, and non-WAL SQLite journaling on bind mounts (**2× faster**
    cold `index build`).
- **Identical flags on macOS and Linux:** **415 GNU long options** across 77 applets
  (`CONFIG_FEATURE_GNU_LONG_OPTS`) plus bashisms in `ash` (brace expansion, `${v^^}`/`${v,,}`,
  `$SECONDS`) and native Darwin ports of `ps`, `pgrep`, `pkill`, `pstree`, `pidof`,
  `killall`, `top`, `vmstat`, `mpstat`, `iostat`, `lsblk`, `lsof`, `fuser`, `free`,
  `uptime`, `df`, `mount`, `fdisk -l`, `ifconfig`, `route`, `ip`, `ping`, `watch`, and
  `fallocate`.

See **[docs/CAPABILITIES-VS-STOCK.md](docs/CAPABILITIES-VS-STOCK.md)** for the full
benchmark tables and feature matrix.

---

## Quick start

```sh
# Build any single target (Linux, macOS, FreeBSD, Windows)
./build.sh linux-arm64          # or linux-amd64, linux-*-musl-dyn, linux-*-glibc
./build.sh darwin-arm64         # or darwin-amd64, darwin-*-pure
./build.sh freebsd-arm64        # or freebsd-amd64
./build.sh windows-amd64        # or windows-arm64
./build-all.sh                  # all Linux/Darwin/Windows targets + universal2 lipo

# Build container images (FROM scratch ~19 MB, Alpine, AlmaLinux 9)
containers/build.sh --build     # or: containers/build.sh scratch
containers/test.sh

# Run verification suites
./test.sh dist/darwin-arm64/bin/busybox
./tests/grammar-sidecar.sh dist/darwin-arm64/bin/busybox
./tests/rgb-all-tools.sh dist/darwin-arm64/bin/busybox
```

Output lands in `dist/<target>/` (`bin/busybox` or `bin/busybox.exe`, `lib/libbb_grammars.{so,dylib,dll}`,
plus the symlink farm on POSIX targets).

### Container recipes (`containers/`)

Ready-to-build container definitions live in [containers/](containers/README.md):

- **`containers/Containerfile.scratch`** (`busybox-static:scratch`, ~19 MB arm64 / ~8 MB without sidecar): `FROM scratch` with static musl `/bin/busybox` (`0 NEEDED`), optional `/lib/libbb_grammars.so` (`0 NEEDED`), 544 applet symlinks, and reverse-SSH/PTY entrypoint `rssh-entry`.
- **`containers/Containerfile.alpine`** (`busybox-static:alpine`): Alpine 3.22 with `/opt/busybox` (`linux-ARCH-musl-dyn`), leaving Alpine's own `/bin/busybox` untouched.
- **`containers/Containerfile.alma9`** (`busybox-static:alma9`): AlmaLinux 9 minimal with `/opt/busybox` (`linux-ARCH-glibc`, system NSS).

See [containers/README.md](containers/README.md) for `FROM scratch` Dockerfiles, `kubectl debug`
ephemeral debug recipes, `dial`/`catch` reverse callbacks, and `box` sandbox usage.

---

## Deployment targets: one binary per arch covers every Mac

Both Darwin binaries are built with an explicit minimum so they are not pinned to
the SDK that made them:

| arch | `-mmacosx-version-min` | why that floor |
|---|---|---|
| `arm64` | **11.0** (Big Sur) | the first release *any* Apple Silicon Mac ever ran; nothing earlier exists to support |
| `x86_64` | **10.13** (High Sierra) | every Intel Mac still in service; also runs under Rosetta on Apple Silicon |

Verified in the load commands, not assumed:

```sh
$ otool -l dist/darwin-arm64/bin/busybox | grep minos
      minos 11.0
$ otool -l dist/darwin-amd64/bin/busybox | grep -A1 VERSION_MIN
   version 10.13
```

Without `-mmacosx-version-min`, clang stamps `minos` with **the SDK's own version**.
Override with `MACOS_MIN=10.9 ./build.sh darwin-amd64`. The x86_64 slice is compiled for
clang's `penryn` baseline with **zero AVX instructions** (and `-mcpu=apple-m1` is gated
strictly on `-arch arm64`).

### One file for every Mac

`./mklipo.sh` combines both slices into a universal2 binary whose two slices keep their own
minimums (`arm64` 11.0, `x86_64` 10.13):

```sh
./mklipo.sh
dist/darwin-universal/bin/busybox uname -m               # arm64
arch -x86_64 dist/darwin-universal/bin/busybox uname -m  # x86_64
```

### Code signing

arm64 macOS **requires** a code signature, and `ld` applies an ad-hoc one automatically
(`flags=0x2(adhoc,linker-signed)`). `lipo` drops the arm64 signature, so `mklipo.sh`
re-signs. For distributing to other Macs via browser download, expect Gatekeeper quarantine
(`xattr -d com.apple.quarantine`) unless signed with Developer ID + notarised.

---

## Darwin is not statically linked, and cannot be

**Apple ships no static libSystem.** There is no `libc.a` for macOS, and Apple's `ld`
rejects `-static` for anything that uses libc (`ld: library 'crt0.o' not found`). On modern
macOS, `/usr/lib/libSystem.B.dylib` is not even a file on disk — it lives in the **dyld
shared cache**, and arm64 macOS kills dyld-free Mach-O executables (`LC_LOAD_DYLINKER == 0`)
with `Killed: 9` as kernel policy even when ad-hoc signed.

What is achievable on macOS — and what `busybox-static` delivers on **every** Darwin target —
is **`/usr/lib/libSystem.B.dylib` as the sole linked dylib**:

```sh
$ otool -L dist/darwin-arm64/bin/busybox
dist/darwin-arm64/bin/busybox:
	/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1359.40.3)
```

Linux builds *are* genuinely static — `llvm-readelf -d` reports **zero** `NEEDED` entries,
and they run directly in a `FROM scratch` container with no libc and no filesystem. See
[docs/discoveries/static-macos-binaries-are-impossible-no-static-libc-exists-only.md](docs/discoveries/static-macos-binaries-are-impossible-no-static-libc-exists-only.md)
for the full evidence.

---

## Embedded C libraries (`vendor/`)

Fetched via `./vendor/fetch-vendor.sh` and compiled at `-O3` (tree-sitter generated tables
at `-O1`) via `./vendor/build-vendor.sh`. Every library is GPLv2-compatible:

| Library | Version | License | Powered Applets / Features |
|---|---|---|---|
| **Lua** | 5.4.7 | MIT | `lua` (12 native `bb.*` C helpers + `--server` NDJSON coprocess) |
| **SQLite** | 3.49.1 | Public Domain | `sqlite` (JSON1 + FTS5 + 16 MB page cache), `index`, `bb.sqlite_query` |
| **zstd** | 1.5.7 | BSD-3-Clause / GPLv2 | `zstd`, `unzstd`, `zstdcat`, `tar --zstd`, `bb.zstd_*` |
| **PCRE2** | 10.45 | BSD-3-Clause | `search -P`, `bb.pcre_match`, `bb.pcre_gsub` |
| **tree-sitter** | 0.25.3 + 53 grammars | MIT | `ast`, `outline`, `index`, `bb.treesitter_sexp`, `bat`, `difft`, `ast-grep` (grammars lazy-load per language; `busybox ast langs` lists them) |
| **libyaml** | 0.2.5 | MIT | `yaml` (query, validate, edit, convert) |
| **Mbed TLS** | 3.6.3 LTS | GPL-2.0-or-later | `http` (HTTPS), `waitfor --https`, `cert` (X.509 inspect & verify) |

---

## Source and build dependencies

- **`src/`** is a clone of `https://git.busybox.net/busybox` (branch `master`,
  `aac079e98e19d25ed4274211e8799b64955f67be`, `1.39.0.git`) patched in place by
  `patches/0001`–`0178`. Verify patch structural integrity with `busybox patchcheck -d patches`.
- **`zig`** — provides a self-contained cross-compiler for Linux (`*-linux-musl`, `*-linux-gnu.2.28`),
  FreeBSD (`*-freebsd`), and Windows (`*-windows-gnu`). No Docker, no `musl-cross-make`, no custom sysroot.
- **LLVM binutils (`brew install llvm`)** — `llvm-ar`, `llvm-ranlib`, `llvm-nm`, `llvm-strip`
  (Apple's `/usr/bin/ar` fails on empty archives created by kbuild, and cannot handle ELF).
  `build.sh` looks in `/opt/homebrew/opt/llvm@22/bin`; override with `LLVM_BIN=/path/to/bin`.
- **macOS SDK (Command Line Tools)** for Darwin targets.

---

## Patch series (`patches/0001`–`0178`)

The entire divergence from upstream BusyBox is maintained as 178 ordered, independently
auditable patches (verified `checked=178 bad=0` by `busybox patchcheck -d patches`):

| Range | Area | Summary |
|---|---|---|
| `0001` | Upstream fix | `archival/rpm.c` aarch64 `INIT_PAGESIZE` build break |
| `0002`, `0005`, `0018`, `0020`, `0021`, `0041` | Darwin port & parity | `mntent` over `getmntinfo`, `ppoll` emulation, `sysinfo_compat.h`, `sysctl`/`libproc`/`getifaddrs`/`PF_ROUTE`/`IOKit` backends, unified monotonic clock, `ttyname`/PTY parity, diagnostic parity |
| `0003` | GNU long options | `CONFIG_FEATURE_GNU_LONG_OPTS`: 415 `--long` mappings across 77 applets in `libbb/gnu_longopts.c` + `strverscmp()` fallback |
| `0004`, `0025`–`0031` | Coreutils & shell ergonomics | `grep --include/--exclude*`, `find -printf`, `printf %q`, `env -C`, `xargs -d`, `realpath -m/--relative-to`, `mktemp --suffix`, `split -d`, `column`, `ash` brace expansion + `${v^^}`/`${v,,}` + `$SECONDS`, GNU `date -d`, `cut --complement`, `seq -f`, `xxd -u/-s/-o`, `ln -r`, `uniq --all-repeated`, `dd status=progress`, `unzip` Zip64 |
| `0006`–`0014`, `0017`, `0022`–`0023` | Agent-ops core | `peek`, `waitfor`, `replace`, `run` (with `--pty`, ns timelines, reaper watchdog, `--idle-timeout` with live CPU resets), `log`, `doctor`, `why`, `json`, `patchcheck`, `bench`, `snapshot`, `brief`, `check`, `mark`, `outline`, `patchapply`, `busybox --caps` |
| `0015`–`0016`, `0019`, `0024`, `0034`–`0036`, `0045`–`0049` | Hardening & bugfixes | Stream/error diagnostics, memory leak fixes, shared `json_write`, `ash` quoted-heredoc `0x81` fix, `run` prune/timeline/idle fixes, `job`/`ast`/`peek`/`replace`/`procinfo`/`log`/`sed`/`lua` upgrades, `killall5`/`envdir` crash fixes |
| `0032`–`0033`, `0037`–`0040`, `0042`–`0044` | Coding-agent & embedded tiers | `files`, `checkpoint`, `plan`, `file`, `search` (PCRE2), `csv`, `diffstat`, `writefile`, `zip`, `http` (Mbed TLS), `ports`, `toml`, `dotenv`, `codec`, `semver`, `lua` 5.4, `sqlite` 3, `zstd`/`tar --zstd`, `job`, `run --ctl-sock`, `ast`, `index`, `yaml`, `cert`, `json --gron`, `xml`, `fswatch`, `codestat`, `procinfo` |
| `0050`–`0058` | 0.9.0 Latency & VirtioFS | Darwin lazy `dlopen` (1 dylib, 5 inits), `kqueue` reap & deferred reaper, `-O2` + `-mcpu=apple-m1` + `-O3` vendor libs, Darwin `posix_spawn`, VirtioFS `bb_is_fuse_path()` + 64 KB buffers + non-WAL SQLite, Linux `-O2` + `.eh_frame` drop, `ash` self-exec `NOFORK` + `EV_EXIT` + Darwin `GETOPT_RESET`, `sed` early-exit, `job` `kqueue`/`inotify`, `run` inline scan + 16 KB timeline buffer + `.seq` + `pidfd_open`/`close_range`, ARMv8 NEON HW SHA-256, `lua --server` |
| `0060`–`0064` | Fast grep/search | SIMD substring engine, 256 KB block scanner, pthread work-stealing walk, linear-time regex verifier, `bb.grep` in Lua |
| `0065`–`0068` | **`rg` and `fd`** | ripgrep-compatible `rg` (`--json` NDJSON, globs, language types, `-P`/`-U`, PCRE2 default engine) and fd-compatible `fd` (`-t/-e/-E/-S`, `-x/-X`, placeholder expansion), on a shared walker (`libbb/fastwalk.c`), the absolute-path ignore stack with nested-repo scope reset (`libbb/gitignore.c` v2) and a 45-language type table (`libbb/filetypes.c`). Verified by `tests/rg-fd-parity.sh` (230 cases against the upstream Rust binaries) |
| `0069`–`0073`, `0077`–`0080` | **One-binary LLM toolbelt & `ash` bashisms** | `jq` (jqlang 1.7.1 + `bb.jq`), `yq`, `ninja` (samurai 1.2), `bat`, `sd`, `fzf`, `scc`, `gron`, `difft`, `ast-grep`, `just`, `mlr`, `curl`, `duckdb`, `ash` `[[ =~ ]]`/`BASH_REMATCH`/arrays/`mapfile`, `rg --passthru` & braced replace |
| `0074`, `0076` | **53 tree-sitter grammars** | Unified 53-language symbol registry powering `ast`, `index`, `bat`, `difft`, `ast-grep`, `outline`, `codestat` |
| `0075` | **Native `git` applet** | `libgit2` 1.9.7 + `bb.git` Lua bindings: full local/remote workflow, HTTPS/HTTP/SSH (`GIT_SSH_EXEC`), real hooks, GPG/SSH signing, credential helpers, `rebase`/`worktree`/`submodule`/`reflog`/`shortlog`/`for-each-ref`/`format-patch`/plumbing (`tests/git-parity.sh` 61/61 on Darwin & Linux) |
| `0081` | **Unified Mbed TLS 3.6.3 LTS** | `libbb/bb_tls.c` powering `http`, `curl`, `wget`, `ssl_client`, `ssl_server`, `nc --ssl`, `waitfor`, `cert`, `git` (TLS 1.2 + 1.3, X.509/SAN verify, mTLS, system CA bundles); retires legacy unverified `networking/tls*.c` (`CONFIG_TLS=n`, `CONFIG_FEATURE_WGET_OPENSSL=n`) |
| `0082`–`0084` | **Security & gotcha hardening** | `patchapply`/`run`/`job`/`bat`/`git`/`rg` hardening, `nc -e` compiled out (`CONFIG_NC_EXEC=n`), `dpkg -x`, live macOS `Security.framework` lazy CA trust store (still 1 dylib), accurate `http`/`curl` `TLS_CERT_ERROR`/`TLS_ERROR` codes, `wget` CA docs/aliases & clean error prefixes, `ssl_client -w` idle timeout, `tar` symlink traversal guard + `O_NOFOLLOW` + safe empty-dir replacement |
| `0085`–`0114` | **Post-0.10 latency & correctness sweep** | lazy-loading 53 tree-sitter grammars; `wc`/`base64`/`head`/`cmp`/`xxd` block fastpaths; `ash` `posix_spawn` + `[[ =~ ]]`/arrays/`mapfile`; ARMv8 CRC32; Darwin unlocked stdio; gunzip/gzip stored-block + skip-search fastpaths (and their off-by-one fixes); `git config --replace-all`/push refspecs/URLs/dry-run + `gh` credentials; `dig`/`openssl`/`gzcat`/`shasum` muscle-memory aliases; dpkg/bc/nmeter/Darwin-`xsendto` fixes |
| `0113`, `0122`, `0140`, `0142` | **`dial`/`catch` connect-back terminal** | TLS-PSK/mTLS reverse terminal, identity allow-lists, ephemeral keys, NAT traversal + relay |
| `0115`–`0118` | **`box` sandbox** | core CLI with seatbelt (Darwin), namespace (Linux), and jail (BSD) backends |
| `0119`–`0121`, `0123`–`0125`, `0130`, `0132` | **FreeBSD portability, multi-libc, dead-code guards** | native system applets, glibc/musl variants, Darwin `route`/`inetd` fixes |
| `0126`–`0127`, `0129`, `0131`, `0135`, `0137`, `0139` | **Windows (win32) target** | single-binary support, sockets/https/tar/hush parity, native backends, dev/vfs/sysctl parity |
| `0128`, `0133`, `0136` | **SSH-2 client + hardening** | curve25519/ECDSA/RSA-SHA2, chacha20-poly1305/AES-GCM, strict KEX (Terrapin), TOFU known_hosts, secrets off disk, sandboxing, adversarial packet hardening |
| `0134` | **`sniff` + `proxy` applets** | BPF/AF_PACKET capture, pcap write/read, DNS/HTTP decode, structured logging; TCP/serial proxy |
| `0138` | **Four-platform test parity** | darwin/linux/freebsd/windows suite matrix |
| `0141`, `0145` | **`fetch` file transfer** | fetch protocol over dial/catch/ssh; parallel streams, WAL resume, proxying, OpenSSH interop |
| `0143`–`0144` | **Networking latency & throughput** | `TCP_NODELAY` everywhere, throughput + body-integrity fixes |
| `0154` | **`redteam` offensive posture engine** | privesc (`SUID`/GTFOBins, file caps, sudo+`sudo -n -l`, cron/launchd, PATH, container sockets, NFS, units), config abuse (perms, sshd, secrets, daemons, mounts, cloud), kernel-CVE matching, `expose` unauth-service proofs, `chains`; `-p` proves without persisting; text/JSON/NDJSON, exit 3 on findings, `--root` for offline images (`tests/redteam.sh`, 52 cases) |
| `0155` | **Leaner artifacts by default** | `TS_GRAMMARS=core` (14 languages, 14.1 MB of grammar objects vs 62.6 MB for 53): `linux-arm64` 60 → 18 MB, darwin grammar dylib 54 → 11 MB; `BUILD_DIR`/`DIST_DIR` build isolation; per-target install lock with retry; `applets/Kbuild.src` depends on the source-tree `include/applets.h` so a new `//applet:` can never be dropped from the name table; retires 12 unreferenced `volume_id/unused_*.c`; `WITH_HUSH=0` drops the second POSIX shell (−66,384 B, −13,492 lines) |
| `0156` | **Legacy TLS stack deleted** | 10 files / 9,926 lines (`networking/tls*.c`) that no shipped config has compiled since Mbed TLS replaced them (patch 0081); `config TLS` remains as a no-op symbol so `ENABLE_TLS` guards in `http.c`/`waitfor.c` keep compiling |
| `0157` | **`blueteam` defensive mirror** | 17 control modules, signed baselines/drift, reversible `harden -x/-u` ledger, SARIF/HTML/CSV/Prom, `fleet` over ssh, policy/waivers (`tests/blueteam.sh`, 237 cases) |
| `0158`–`0168` | **`redteam` engagement suite & `prof` v1** | rule packs, SARIF/HTML/DOT reports, parallel fleet + UDP probes, state/drift/receipts, OPSEC counter-measures, defender baseline/waiver analysis; initial `prof` kernel counters & flame graphs |
| `0169`–`0170`, `0177` | **Reference docs & `clip`/`term`** | 566-applet reference generator in 22 family pages (under 800-file index cap); `clip`/`pbcopy`/`pbpaste` (tmux/screen/OSC 52/native) and `term` terminal-contract detector; `run --pty` live SIGWINCH resize |
| `0171` | **Container networking & pentest debug suite** | `dnsq`, `sntp`, `iperf`, `ndp`, `mdns`, `ss`, `nstat`, `ethtool`, `fwstat`, `netmap`, `conntrack`, `ctraudit`, `cgstat`, `elfinfo`, `secscan`, `grpc`, `k8sprobe`, `imds`, `oci`, `ws`, `traceroute`/`traceroute6` (`tests/net-container-debug.sh`, `tests/container-stack-audit.sh`) |
| `0172` | **Cross-platform `strace`** | syscall tracer across Linux (`ptrace`), Darwin (`dtruss`/Mach), and FreeBSD (`ptrace`) with filtering, timing, summary tables, and JSON (`tests/strace-ptrace.sh`) |
| `0173` | **`prof` v2 & v3 profiler suite** | hardware PMC/IPC (`prof hw`), `-T` process-tree stat, `watch`/`guard` breach snapshots, `merge`, interactive HTML5 flame graphs + pprof Protobuf + differential regression gates (`-M`), multi-way `bench` with MAD/CV histograms (`tests/prof-v2.sh`, `tests/prof-v3.sh`) |
| `0174` | **`tree` modes, WireGuard client & `box` tunnel isolation** | `tree --scan`/`--net` (subnet host + open-port tree), `tree --hw`/`--devices`/`--mounts` (physical devices, drivers, addresses, mounts), `tree --trace` (tree traceroute), `tree --proc`/`--lsof`/`--deleted` (open/deleted files & deleted running executables), minimal WireGuard client + proxy/tunnel exec, HTTP CONNECT proxy tunnel exec, and `box --ro-above DIR` read-only-above / RW-below isolation |
| `0175` | **`blueteam` v2 (secrets, cloud, hunt, triage)** | `secrets` (credentials/keys), `cloud` (K8s/kubelet/containerd), MITRE ATT&CK tags, `hunt` IOC/YARA-style rule engine, `triage` HMAC-attested evidence manifests, interactive SOC HTML dashboard (`tests/blueteam-v2.sh`) |
| `0176` | **Global 24-bit RGB truecolor engine** | `bb_color.h`/`bb_color.c`: 24-bit RGB truecolor by default on TTYs across all tools (native RGB on ~30 major applets + `--help`/`--list` + universal auto-RGB stdout wrapper), rainbow MAC/IPv6 coloring, `ls`-equivalent file colors, global `--color=auto|rgb|256|16|never` / `--no-color` / `BB_COLOR` / `NO_COLOR`, raw-safe pipes & JSON (`tests/rgb-all-tools.sh`, `tests/tree-proc-color.sh`) |
| `0178` | **Linux & Windows grammar sidecars** | `TS_LAZY=1` on all 4 platforms: static Linux in-process ELF64 loader for `0 DT_NEEDED` `libbb_grammars.so` (19 MB → ~8 MB binary, `FROM scratch` intact) and Win32 `LoadLibraryA` loader for `libbb_grammars.dll` (`tests/grammar-sidecar.sh`) |

---

## GNU long options (`CONFIG_FEATURE_GNU_LONG_OPTS`)

Rather than duplicate `getopt32long()` tables across ~40 applets, `libbb/gnu_longopts.c`
maps `(applet, --long-name) -> short letter` and rewrites argv in place before `getopt_long`
runs:

- Whether an option takes an argument comes from the applet's **own optstring** at run time.
- `--name=value`, `--name value`, unambiguous prefixes, and `--` termination all work;
  applet-native long options take priority.
- Only mappings whose semantics match GNU are included (e.g., `ls -C` is omitted because
  BusyBox uses `-C` differently from GNU).
- Custom agent applets use `getopt32long()` natively and need no table entry.

---

## A terminal for the guest (`run --pty`)

`run` normally connects the child to two pipes. `-Y`/`--pty` allocates a real controlling
terminal (slave on fds 0/1/2, child as session leader, `/dev/tty` functional):

- Echo and CR translation are disabled so a pty run and a pipe run of `echo hi` capture
  identical bytes while `isatty()` returns 1.
- `--pty-split` keeps stderr on its own pipe; `--pty-raw` provides byte-transparent mode for
  lines exceeding `MAX_CANON` (1024 B on macOS, 4096 B on Linux); `--pty-size COLSxROWS`
  overrides window dimensions.
- The environment is inherited untouched; stdin is fed through the master with proper `VEOF`
  handling; `sh --pty` dispatches to `run --pty`.
- Verified **100/100** across `darwin-arm64`, `darwin-amd64` (Rosetta), `linux-arm64`, and
  `linux-amd64` in [tests/pty.sh](tests/pty.sh).

---

## Connect-back debug terminal (`dial` + `catch`)

When a container or namespace has outbound reachability but no inbound path — the usual
case behind NAT and egress-only firewalls — a forward shell is useless. `dial` is a
**payload that calls back**: you run it where the problem is, it opens one *outbound* TLS
connection to a `catch` listener you already have, and that connection carries a real
terminal the other way. It is the reverse-tunnel model (think `ssh -R`, `ngrok`,
`cloudflared`) reduced to one static binary with no daemon, no account, and no config file,
for getting a shell into a wedged system in seconds instead of rebuilding an image.

- **`catch`** — the operator side. Listens (default `:8443`), puts your terminal into raw
  mode, and bridges it to the first payload that connects. `-L` keeps listening for more.
- **`dial`** — the payload side. Connects out to `host:port`, allocates a PTY for the
  requested program (default `sh`), and bridges it back. `-T` uses plain pipes instead of a
  PTY; `-r` reconnects with backoff so it survives a flaky link or a restarting operator.

The channel is **always authenticated and encrypted** — there is no anonymous-shell mode:

- **Passphrase (default).** A shared secret (`-k`, `--key-file`, or `$DIAL_KEY`/`$CATCH_KEY`)
  keys a forward-secret TLS 1.2 **ECDHE-PSK** handshake (`TLS-ECDHE-PSK-WITH-CHACHA20-POLY1305`).
  No certificates to mint or distribute; a wrong passphrase fails the handshake and no shell
  is ever spawned.
- **mTLS.** Supply `catch -f server.pem` and `dial --cacert server.crt -n <name>` and the
  pair authenticates with X.509 up to TLS 1.3; add `--client-ca` on `catch` to also verify
  the payload's certificate. `dial` always verifies the operator in cert mode.

Egress that only allows a web proxy is handled: `dial -x http://proxy:port` (or
`$HTTPS_PROXY`) tunnels the connection through an **HTTP `CONNECT`** proxy. Window size is
propagated live (`SIGWINCH` → framed resize → `TIOCSWINSZ` on the remote PTY), so full-screen
tools redraw correctly and resize with your terminal.

```sh
# operator, on a host the container can reach:
export CATCH_KEY='correct horse battery staple'
busybox catch -p 8443

# payload, inside the wedged container (one outbound connection, interactive root shell):
DIAL_KEY='correct horse battery staple' busybox dial -r debug.example.com:8443
```

This is a deliberately *openly-operated* debugging tool: it authenticates both ends, encrypts
the stream, and spawns nothing without a key — the opposite of a covert `nc -e` backdoor
(which this build compiles **out**, see `patches`). Covered by
[tests/dial-catch.sh](tests/dial-catch.sh): passphrase roundtrip, wrong-passphrase rejection,
no-auth refusal, PTY + initial/live resize, HTTP `CONNECT` proxying, and mTLS with wrong-CA
rejection.

---

## Minimal SSH-2 client and server (`ssh` / `sshd`)

A small `ssh` that talks to stock OpenSSH (verified against OpenSSH 10.5p1 and asyncssh).
It stays intentionally narrow — one session channel, no config files, no agent, no
remote forwarding — but negotiates a full modern algorithm set, so it drops into
real environments rather than demanding they bend to it. It is built on the unified
Mbed TLS; Ed25519, which Mbed TLS lacks, comes from a bundled, byte-verified TweetNaCl
subset (`networking/tweetnacl_ed25519.h`).

```sh
busybox ssh user@host                      # interactive pty login shell
busybox ssh -i ~/.ssh/id_ed25519 host tar c /data | tar x   # exec, clean plumbing
busybox ssh user@host --get /srv/backup.img ./backup.img    # parallel SFTP download
```

- **Everything negotiated, modern only.** Key exchange `curve25519-sha256` (and the
  `@libssh.org` alias), `ecdh-sha2-nistp256`/`384`/`521`, or MODP Diffie-Hellman
  `group14-sha256`/`group16-sha512` for ECC-disabled servers (exchange hash SHA-256/384/512);
  host keys and publickey auth over
  `ssh-ed25519`, `ecdsa-sha2-nistp256` or `rsa-sha2-256`/`rsa-sha2-512` (RFC 8332 — never
  SHA-1 `ssh-rsa`); transport `chacha20-poly1305@openssh.com`, `aes256-gcm@openssh.com`,
  or `aes128-ctr`/`aes256-ctr` with `hmac-sha2-256`/`512` in both `-etm` and
  encrypt-and-MAC framings. No SHA-1, CBC, 3DES or compression.
- **Keys in the formats you have.** OpenSSH v1, SEC1 EC (PEM/DER) and PKCS#1/PKCS#8 PEM,
  read directly — no `openssl` conversion step. Default identity is the first of
  `~/.ssh/id_ed25519`, `id_ecdsa`, `id_rsa`.
- **Interactive or exec.** No command on a tty requests a pty + login shell with raw mode
  and live `SIGWINCH` resize; `-T` forces no pty. A command execs with stdout/stderr kept
  separate, the remote exit status propagated, stdin forwarded, and EOF half-closed.
- **`--get` from any stock OpenSSH server, faster and sturdier than scp/sftp.** Over the
  `sftp` subsystem every OpenSSH sshd ships (no remote install): `-j N` parallel
  connections (auto by size, up to 8), 8 MiB of 255 KiB READs in flight per connection
  in a 16 MiB window, `pwrite()` straight from the decrypted packet. The file lands in
  `LOCAL.part` and replaces LOCAL only when complete, with the server's mode and mtime,
  and only if the remote size/mtime did not change during the copy. Dead or stalled
  streams (`-o StallTimeout=SEC`) are respawned; an interrupted run keeps
  `LOCAL.part.map` and the same command resumes; `-o RateLimit=50M` caps bandwidth.
  Against OpenSSH 9.9 / OpenSSL 3 on Linux (512 MiB, best stock client = 100%):

  | path | stock scp/sftp/cat | `--get -j 1` | `-j 4` | `-j 8` |
  |---|---|---|---|---|
  | loopback | 458–597 MB/s | 553 | **1129** | 988 |
  | 20 ms RTT | 68–75 MB/s | 98 | 245 | **342 (4.6×)** |
  | 50 ms RTT | 26–31 MB/s | 41 | 111 | **150 (4.8×)** |

  macOS (OpenSSH 10.5 / LibreSSL, loopback): stock sftp 182 MB/s, `--get` 692 MB/s on one
  stream, 1180 MB/s on four. One OpenSSH connection is bounded by the server (one sshd
  core; its TCP send buffer per round trip), so the speed comes from parallel connections.
  A server without sftp falls back to busybox sshd's `fetch` subsystem.
- **Host keys checked and remembered** against `~/.ssh/known_hosts` (trust-on-first-use;
  `-o StrictHostKeyChecking=yes|no`), and **strict key exchange** advertised to close
  Terrapin (CVE-2023-48795).

Listed in `busybox --caps` with a `--caps --tools` discovery record. Covered by
[tests/ssh-client.sh](tests/ssh-client.sh), self-contained on loopback: every kex, cipher,
MAC, host-key and auth type, the pty shell, exec/exit/stdin plumbing, known-hosts
behaviour and the refusals — 91 assertions; and
[tests/ssh-sftp-openssh.sh](tests/ssh-sftp-openssh.sh) (`--linux`, `--rtt MS`, `--bench`)
drives `--get` against a real OpenSSH sshd: sizes and block edges at 1–8 streams,
metadata, clean failures that never touch LOCAL, rekey storms, a SIGKILLed stream, a
frozen sftp-server, SIGINT + resume, a file changing mid-copy and RateLimit — 48 checks.

The same hardened transport ships as a minimal **`sshd`** (`busybox sshd -p PORT -b ADDR
-a authorized_keys`): publickey-only, strict KEX, per-connection fork with a 120 s grace,
`exec`/shell channels, server-initiated rekey, a `@revoked` key list checked first, and a
`fetch` subsystem so `ssh --get` works even without sftp — verified against the busybox
client, OpenSSH 10.5, and asyncssh ([tests/sshd-suite.sh](tests/sshd-suite.sh) 35 checks,
[tests/sshd-hostile.py](tests/sshd-hostile.py) 22 cases,
[tests/sshd-postauth.py](tests/sshd-postauth.py) 12 cases,
[tests/ssh-hostile.sh](tests/ssh-hostile.sh) 24 cases, and
[tests/ssh-keyfuzz.py](tests/ssh-keyfuzz.py) 299 malformed-key cases).

---

## Disabled applets on Darwin (`prune/darwin-off.txt`)

Everything disabled on macOS is hard-wired to Linux kernel ABIs or meaningless on Darwin:

- **Linux-only networking / netlink / packet ioctls:** `arp`, `arping`, `ether-wake`,
  `conntrack`, `brctl`, `tc`, `tunctl`, `nameif`, `ifup`/`ifdown`, `udhcpc`, `udhcpc6`,
  `udhcpd`, `ntpd` (`adjtimex`) (note: `traceroute`/`traceroute6`, `iperf`, `ndp`, `mdns`,
  `ip`, `ifconfig`, `route`, `ping`, `ping6`, `nc`, `http`, `ports`, `sniff`, and `nslookup`
  **are** enabled and work on Darwin).
- **Linux kernel modules & sysfs/proc-only daemons:** `insmod`, `rmmod`, `lsmod`,
  `modprobe`, `depmod`, `sysctl`, `syslogd`, `klogd`, `killall5` (SysVinit shutdown tool,
  disabled in `0049`).
- **Linux block/filesystem tools:** `losetup`, `blkdiscard`, `mkfs.*`, `fsck`,
  `swapon`/`swapoff` (`df`, `lsblk`, `iostat`, `fdisk -l`, and read-only `mount`/`umount`
  **are** enabled on Darwin).
- **Hardware / init / console:** `nandwrite`, `ubi*`, `flashcp`, `i2c*`, `fbsplash`,
  `watchdog`, `hdparm`, `setserial`, `init`, `mdev`, `openvt`, `showkey`, `loadfont`,
  `chvt`.
- **Account tools:** `adduser`, `passwd`, `su`, `login` (macOS accounts live in
  OpenDirectory, not `/etc/passwd`; `USE_BB_PWD_GRP` is off so `id`/`whoami` query macOS
  libc cleanly).
- **ELF-only assembly:** `SHA*_HWACCEL` (upstream `.S` files use ELF syntax; replaced on
  ARM64 by portable NEON C intrinsics in `patches/0058`).

---

## Testing, coverage & benchmarks

Test suites and hostile corpora live in `tests/` — 169 files: the core and feature suites
below, the SSH client/server suites, and the networking battery with its fourteen hostile
corpora plus the incident-response functional checks:

```sh
# Core & feature suites
./test.sh                       dist/darwin-arm64/bin/busybox   # ~201 smoke & GNU long-opt checks
./tests/perf-0.9.0.sh           dist/darwin-arm64/bin/busybox   # 49 checks for 0.9.0 latency paths
./tests/ash-nofork.sh           dist/darwin-arm64/bin/busybox   # 51 checks for ash self-exec NOFORK
./tests/agent-ops.sh            dist/darwin-arm64/bin/busybox   # 1,299 agent-applet checks
./tests/pty.sh                  dist/darwin-arm64/bin/busybox   # 100 pty/tty checks
./tests/reaper.sh               dist/darwin-arm64/bin/busybox   # 50 watchdog-reaper checks
./tests/timeline-query.sh       dist/darwin-arm64/bin/busybox   # 55 timeline/idle/compact-stamp checks
./tests/timeout-resilience.sh   dist/darwin-arm64/bin/busybox   # 50 hostile-guest deadline checks
./tests/timeout-resilience-matrix.sh dist/darwin-arm64/bin/busybox # 200 deadline matrix checks
./tests/brief.sh                dist/darwin-arm64/bin/busybox   # 910 brief checks
./tests/tier4-embedded.sh       dist/darwin-arm64/bin/busybox   # 42 Lua/SQLite/zstd/PCRE2/AST checks
./tests/bugfix-0.8.3.sh         dist/darwin-arm64/bin/busybox   # 40 regression checks
./tests/ssh-client.sh            dist/darwin-arm64/bin/busybox   # 91 ssh client assertions
./tests/sshd-suite.sh            dist/darwin-arm64/bin/busybox   # 35 sshd assertions
./tests/net-tools.sh             dist/darwin-arm64/bin/busybox   # 84 checks + 14 hostile corpora
./tests/ssh-sftp-openssh.sh      dist/darwin-arm64/bin/busybox   # 48 --get checks vs real OpenSSH

# rg/fd takeover: 230 differential cases against the upstream Rust binaries
./tests/rg-fd-parity.sh                                   # needs rg and fd on PATH
./scripts/bench-rg-fd.sh                                  # p50 vs upstream, per workload

# Patch integrity
./dist/darwin-arm64/bin/busybox patchcheck -d patches           # 84/84 structural checks
./tests/patch-reconstruct.sh                                    # proves patches/ reproduces src/ (0 diffs)

# Stress & adversarial (~1,270 hostile-input checks)
./stress.sh                     dist/darwin-arm64/bin/busybox
./adversarial.sh                dist/darwin-arm64/bin/busybox

# Cross-platform parity: every suite on darwin (native), linux (docker image
# bb-test-linux, unprivileged), freebsd (Lima VM bb-freebsd) and windows (UTM
# VM "Windows", MSYS2 bash over ssh); failures re-run alone to separate
# flakes; exits 1 on a parity gap (passes on darwin+linux, fails on freebsd
# or windows). Results land in build/test-matrix/<stamp>/summary.tsv.
./scripts/freebsd-vm.sh up                                # once: FreeBSD 15.1 arm64 VM
./scripts/windows-vm.sh up                                # start + provision MSYS2
./tests/new-capabilities.sh dist/darwin-arm64/bin/busybox # 50 checks, any platform
./scripts/test-matrix.sh                                  # all suites, all platforms
./scripts/test-matrix.sh -p freebsd net-tools ssh-client  # a subset
./scripts/parity-nightly.sh       # wait for a quiet src/, build 4 targets, run, log history.tsv

# LLVM source-based coverage gate & latency benchmarks
./scripts/coverage.sh --fail-under 60
./scripts/bench-darwin.sh       dist/darwin-arm64/bin/busybox
./scripts/bench-docker-guest.sh dist/linux-arm64/bin/busybox
```

---

## Repository layout

```text
README.md               project overview, 4-platform targets, sidecars, container recipes
CHANGELOG.md            release history (0.1.0 – 0.11.0)
VERSION                 current project release version (0.11.0)
RELEASING.md            release & upstream-bump runbook
BUSYBOX-CONTRACT.md     stable CLI/JSON contract consumed by pi/agy plugins
AGENT-FEATURES.md       original agent-applet design record (patches 0006–0008)
containers/             Containerfile.{scratch,alpine,alma9}, build.sh, test.sh, rssh-entry
docs/
  CAPABILITIES-VS-STOCK.md  measured comparison vs stock BusyBox & macOS/Linux tools
  APPLETS-AND-RECIPES.md    cookbook for all custom applets, Lua bb.*, SQLite, AST, RGB, tree
  reference/                566 applets documented across 22 family pages + components
  README.md                 index of engineering notes (rules/decisions/gotchas/…)
build.sh                build one target (Linux/Darwin/FreeBSD/Windows; TS_LAZY=1 default)
build-all.sh            clean build of release targets + universal2 lipo
mklipo.sh               combine Darwin arm64 + amd64 (+ grammars dylib) into universal2
pack-release.sh         assemble release/ (11 binaries + 11 grammar sidecars + GPLv2 sources)
vendor/                 pinned GPLv2-compatible C libraries + fetch/build scripts
patches/                178 ordered patches (verified by busybox patchcheck -d patches)
prune/                  Darwin, FreeBSD, and Windows Kconfig disable lists + helpers
scripts/                coverage gate, reference-doc generator, VM/test-matrix harnesses
tests/                  203 test files: regression, hostile corpora, sidecar, RGB, parity, perf
LICENSE                 BusyBox GPLv2 text (v2 only, no "or later")
src/                    upstream clone, patched in place (git-ignored)
build/<target>/         out-of-tree build dirs (git-ignored)
dist/<target>/          install tree + sidecar + symlink farm (git-ignored)
release/<tag>/          packaged release assets (git-ignored)
```

Shipping a new build? Start at [RELEASING.md](RELEASING.md).
Every hard-won lesson from this port is indexed in [docs/README.md](docs/README.md).
