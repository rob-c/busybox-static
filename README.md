# busybox-static

Statically linked [busybox](https://busybox.net) built from **upstream git master
(1.39.0.git)** for Linux and macOS — tuned for **ultra-low latency**, **macOS ↔ Linux
flag parity**, and **agent/automation workflows** in one self-contained binary.

**Project release: `0.10.0`** (see [VERSION](VERSION) and [CHANGELOG.md](CHANGELOG.md)) —
84 incremental patches (`patches/0001`–`0084`) plus 10 statically linked GPLv2-compatible
C libraries (Lua 5.4.7, SQLite 3.49.1, zstd 1.5.7, PCRE2 10.45, tree-sitter 0.25.3 with
53 language grammars, libyaml 0.2.5, Mbed TLS 3.6.3 LTS, jq 1.7.1, samurai 1.2, and
libgit2 1.9.7).

> **New here?** Read **[What `busybox-static` Does Better Than Stock BusyBox & System Tools](docs/CAPABILITIES-VS-STOCK.md)**
> for measured head-to-head benchmarks and feature comparisons, and **[Applets & Recipes](docs/APPLETS-AND-RECIPES.md)**
> for concrete command examples.

| target | format | link | applets | runs on |
|---|---|---|---|---|
| `linux-amd64` | ELF x86-64 | **fully static** (musl, 0 `NEEDED`) | 477 | any Linux kernel (`FROM scratch` ready) |
| `linux-arm64` | ELF aarch64 | **fully static** (musl, 0 `NEEDED`) | 477 | any Linux kernel (`FROM scratch` ready) |
| `darwin-arm64` | Mach-O arm64 | **libSystem only** (5 dyld inits; lazy `IOKit`/`Security`) | 329 | **every Apple Silicon Mac (11.0+)** |
| `darwin-amd64` | Mach-O x86-64 | **libSystem only** (lazy `IOKit`/`Security`) | 329 | **every Intel Mac (10.13+) + Rosetta** |
| `darwin-universal` | universal2 (both) | **libSystem only** (lazy `IOKit`/`Security`) | 329 | **every Mac, one file** |
| `darwin-arm64-pure` | Mach-O arm64 | **libSystem only** (no `dlopen`) | 326 | every Apple Silicon Mac (11.0+) |
| `darwin-amd64-pure` | Mach-O x86-64 | **libSystem only** (no `dlopen`) | 326 | every Intel Mac (10.13+) |

Since 0.9.0 (`patches/0050`), **even the full Darwin builds link `/usr/lib/libSystem.B.dylib`
alone** — `iostat` and `lsblk` lazy-`dlopen()` `IOKit` and `CoreFoundation` on first use
(`libbb/darwin_lazy.c`), and `nslookup` uses its in-tree DNS resolver instead of `-lresolv`.
That cuts link-time dylibs from 4 to **1** and dyld initializers from 386 to **5** (~1.3 ms
saved on every process launch). The `-pure` variants drop `nslookup`, `iostat`, and `lsblk`
at compile time so they never call `dlopen()` at all.

---

## Why this build exists (highlights)

- **One binary, 84 `--caps` features, 10 embedded C engines:** full POSIX userland +
  LLM dev toolbelt (`rg`, `fd`, `git`, `jq`, `yq`, `bat`, `sd`, `fzf`, `scc`, `gron`,
  `difft`, `ast-grep`, `ninja`, `just`, `mlr`, `curl`, `duckdb`), supervised execution
  (`run`/`log`/`job`/`waitfor`/`brief`), version-guarded atomic edits
  (`peek`/`replace`/`writefile`/`checkpoint`/`snapshot`), 53-language tree-sitter AST &
  FTS5 code index (`ast`/`outline`/`index`/`search`/`codestat`), structured data (`json`,
  `yaml`, `toml`, `xml`, `dotenv`, `csv`, `semver`, `codec`), unified verified TLS 1.2/1.3
  (`http`, `curl`, `wget`, `ssl_client`, `ssl_server`, `nc --ssl`, `waitfor`, `cert`, `git`),
  `zstd`/`tar --zstd`/`zip`, `sqlite` 3.49.1, and `lua` 5.4.7 (with `bb.*` C helpers and
  a persistent `--server` NDJSON coprocess at **~35 µs/request**).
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
./build.sh linux-amd64      # or linux-arm64 / darwin-arm64 / darwin-amd64 / darwin-*-pure
./build-all.sh              # all targets from clean build dirs, then universal2 lipo
./test.sh dist/darwin-arm64/bin/busybox
./tests/perf-0.9.0.sh dist/darwin-arm64/bin/busybox
```

Output lands in `dist/<target>/` (binary at `bin/busybox`, plus the symlink farm in `bin/`,
`sbin/`, `usr/bin/`, `usr/sbin/`).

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
| **tree-sitter** | 0.25.3 + 14 grammars | MIT | `ast`, `outline`, `index`, `bb.treesitter_sexp` (C, C++, Python, JS, TS, TSX, Go, Rust, Bash, Java, JSON, YAML, HTML, CSS) |
| **libyaml** | 0.2.5 | MIT | `yaml` (query, validate, edit, convert) |
| **Mbed TLS** | 3.6.3 LTS | GPL-2.0-or-later | `http` (HTTPS), `waitfor --https`, `cert` (X.509 inspect & verify) |

---

## Source and build dependencies

- **`src/`** is a clone of `https://git.busybox.net/busybox` (branch `master`,
  `aac079e98e19d25ed4274211e8799b64955f67be`, `1.39.0.git`) patched in place by
  `patches/0001`–`0058`. Verify exact reconstruction at any time with
  `./tests/patch-reconstruct.sh` (0 differing files) and `busybox patchcheck -d patches`.
- **`zig`** — provides a self-contained musl cross-compiler (`zig cc -target x86_64-linux-musl`
  / `aarch64-linux-musl`). No Docker, no `musl-cross-make`, no custom sysroot.
- **LLVM binutils (`brew install llvm`)** — `llvm-ar`, `llvm-ranlib`, `llvm-nm`, `llvm-strip`
  (Apple's `/usr/bin/ar` fails on empty archives created by kbuild, and cannot handle ELF).
  `build.sh` looks in `/opt/homebrew/opt/llvm@22/bin`; override with `LLVM_BIN=/path/to/bin`.
- **macOS SDK (Command Line Tools)** for Darwin targets.

---

## Patch series (`patches/0001`–`0084`)

The entire divergence from upstream BusyBox is maintained as 84 ordered, independently
auditable patches (verified by `busybox patchcheck -d patches` and
`./tests/patch-reconstruct.sh`):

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

## Disabled applets on Darwin (`prune/darwin-off.txt`)

Everything disabled on macOS is hard-wired to Linux kernel ABIs or meaningless on Darwin:

- **Linux-only networking / netlink / packet ioctls:** `arp`, `brctl`, `tc`, `tunctl`,
  `nameif`, `ifup`/`ifdown`, `udhcpc`, `udhcpc6`, `udhcpd`, `ntpd` (`adjtimex`),
  `traceroute` (note: `ip`, `ifconfig`, `route`, `ping`, `ping6`, `nc`, `http`, `ports`,
  and `nslookup` **are** enabled and work on Darwin).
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

52 targeted test suites live in `tests/`, plus root harnesses and benchmarks:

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

# rg/fd takeover: 230 differential cases against the upstream Rust binaries
./tests/rg-fd-parity.sh                                   # needs rg and fd on PATH
./scripts/bench-rg-fd.sh                                  # p50 vs upstream, per workload

# Patch integrity
./dist/darwin-arm64/bin/busybox patchcheck -d patches           # 84/84 structural checks
./tests/patch-reconstruct.sh                                    # proves patches/ reproduces src/ (0 diffs)

# Stress & adversarial (~1,270 hostile-input checks)
./stress.sh                     dist/darwin-arm64/bin/busybox
./adversarial.sh                dist/darwin-arm64/bin/busybox

# LLVM source-based coverage gate & latency benchmarks
./scripts/coverage.sh --fail-under 60
./scripts/bench-darwin.sh       dist/darwin-arm64/bin/busybox
./scripts/bench-docker-guest.sh dist/linux-arm64/bin/busybox
```

---

## Repository layout

```text
README.md               project overview, targets, architecture, test commands
CHANGELOG.md            release history (0.1.0 – 0.10.0)
VERSION                 current project release version (0.10.0)
RELEASING.md            release & upstream-bump runbook
BUSYBOX-CONTRACT.md     stable CLI/JSON contract consumed by pi/agy plugins
AGENT-FEATURES.md       original agent-applet design record (patches 0006–0008)
docs/
  CAPABILITIES-VS-STOCK.md  measured comparison vs stock BusyBox & macOS/Linux tools
  APPLETS-AND-RECIPES.md    cookbook for all custom applets, Lua bb.*, SQLite, AST
  README.md                 full index of 170+ engineering notes (rules/decisions/gotchas/…)
build.sh                build one target (COVERAGE=1 for instrumented coverage builds)
build-all.sh            clean build of all targets + universal2 lipo
mklipo.sh               combine Darwin arm64 + amd64 into universal2 + ad-hoc sign
pack-release.sh         assemble release/ (binaries + GPLv2 source tarball + patches + configs)
vendor/                 pinned GPLv2-compatible C libraries + fetch/build scripts
patches/                84 ordered patches reproducing src/ with 0 diffs
prune/                  Darwin Kconfig disable list (darwin-off.txt) + helpers
scripts/                coverage gate, Darwin & Docker guest latency harnesses
tests/                  68 regression, coverage, parity, and perf test suites
LICENSE                 BusyBox GPLv2 text (v2 only, no "or later")
src/                    upstream clone, patched in place (git-ignored)
build/<target>/         out-of-tree build dirs (git-ignored)
dist/<target>/          install tree + symlink farm (git-ignored)
release/<tag>/          packaged release assets (git-ignored)
```

Shipping a new build? Start at [RELEASING.md](RELEASING.md).
Every hard-won lesson from this port is indexed in [docs/README.md](docs/README.md).
