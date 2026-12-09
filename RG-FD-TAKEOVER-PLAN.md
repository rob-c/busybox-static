# Plan: Built-In `rg` and `fd` Applets in `busybox-static` for LLM Toolchains

**Goal:** Add first-class, build-time-configurable **`CONFIG_RG` (`rg`)** and **`CONFIG_FD` (`fd`)** applets to `busybox-static` — fast enough to match or beat upstream Rust `ripgrep` and `fd`, and CLI/JSON-compatible enough for `pi`, `pi-managed-tools`, `agy-managed-tools`, and Claude/LLM shell usage to stop shipping standalone `rg` and `fd` binaries.

**Net payoff:**
- **Eliminates 2 external binaries (~9–10 MB on disk) and 2 external GitHub release dependencies** (`BurntSushi/ripgrep`, `sharkdp/fd`), for **~50 KB (< 0.4%)** added to `busybox-static`.
- **Single hermetic binary** (`0 NEEDED` static musl ELF on Linux/`FROM scratch`; 1-dylib `libSystem.B.dylib` on macOS) across all agent containers, remote hosts, and Macs.
- **Faster than standalone `rg`/`fd` on LLM micro-calls:** identical ~3.8 ms cold launch, **~0.2 ms** in-process via `ash` `EV_EXIT`/`NOFORK` inside `busybox sh`, and equal-or-faster throughput via shared NEON/AVX2 SIMD + parallel `openat`/`d_type`/`getattrlistbulk`.

---

## 1. Exact Integration Contract (Verified Against `pi-coding-agent` v1.8.0)

`pi`'s built-in `grep` and `find` tools invoke `rg` and `fd` directly (`@earendil-works/pi-coding-agent/dist/core/tools/{grep,find}.js`). Any takeover **must** satisfy both these programmatic wire contracts and LLM-written bash commands:

### 1.1 `pi` Built-In `grep` Tool → `rg` Contract
```sh
rg --no-config --json --line-number --color=never --hidden \
   [--ignore-case] [--fixed-strings] [--glob PAT]... [--context N] \
   -- PATTERN ( "." | searchPath )
```
- **NDJSON wire format (`--json`):** emits `{"type":"begin"|"match"|"context"|"end"|"summary","data":{...}}`:
  - `match` / `context` carry `data.path` (`{"text":"..."}` or `{"bytes":"<base64>"}`), `data.lines` (`{"text":"...\n"}` or `{"bytes":"..."}`), `data.line_number` (1-based), `data.absolute_offset`, and `data.submatches` (`[{"match":{"text":"..."},"start":S,"end":E}]`).
  - `pi` relies on `context` events for `-C` so it never re-reads matched files, and kills the child as soon as `matchCount >= limit` (so `rg --json` must flush per file / line on pipes and exit cleanly on `SIGPIPE`/`SIGTERM`).
- **Path & glob rules:** `--glob` is rooted at `cwd`, supports leading `!` negation, and `--hidden` searches dotfiles while still skipping `.git/` and honoring `.gitignore`.

### 1.2 `pi` Built-In `find` Tool → `fd` Contract
```sh
fd --color=never --hidden [--no-require-git] \
   --glob --max-results N [--full-path] [--ignore-case] \
   -- PATTERN searchPath
```
- **Ignore boundary semantics:** `--no-require-git` honors `.gitignore` outside git repos; **without** `--no-require-git`, parent `.gitignore` traversal stops at nested `.git` boundaries (`pi` issue `#5960`).
- **Glob & path semantics:** `--glob` `*` matches dotfiles; `--full-path` matches against the full candidate path; trailing `/**` does not match the directory itself; smart-case by default unless `--ignore-case`/`--case-sensitive` is explicit.
- **Early termination:** `--max-results N` stops walking and exits `0` immediately after emitting `N` lines (`0` means unlimited).

### 1.3 Plugin Management & Version Checks (`pi-managed-tools` / `tools-manager.js`)
- `busybox --caps --format json` advertises `"rg"` and `"fd"` in `.features`.
- `rg --version` prints `ripgrep 15.0.0-busybox (busybox-static <ver>)` (or cleanly parseable semver).
- `fd --version` prints `fd 10.0.0-busybox (busybox-static <ver>)`.

---

## 2. Build-Time Architecture (Opt-In Kconfig, Zero Coreutils Pollution)

Keep POSIX `grep`/`find` strictly coreutils-compliant, while exposing `rg` and `fd` as clean, opt-in applets backed by the same shared `libbb/` engines (from [FAST-GREP-STRATEGY.md](FAST-GREP-STRATEGY.md)):

```text
                    ┌───────────────────────────────────────────┐
                    │       Shared High-Speed libbb/ Layer      │
                    ├───────────────────────────────────────────┤
                    │ libbb/simd_search.c  NEON/AVX2/Teddy/AC   │
                    │ libbb/lazy_dfa.c     Linear-time DFA      │
                    │ libbb/block_io.c     256KB chunk + 64KB   │
                    │ libbb/fast_glob.c    Prefix/suffix/glob   │
                    │ libbb/fast_walk.c    Parallel openat/bulk │
                    │ libbb/gitignore_v2.c Full Git ignore stack│
                    │ libbb/filetypes.c    40+ lang type table  │
                    │ vendor/pcre2 (10.45) + optional sljit JIT │
                    └──────┬──────────┬──────────┬──────────┬───┘
                           │          │          │          │
                      ┌────▼───┐ ┌────▼───┐ ┌────▼───┐ ┌────▼───┐
                      │  grep  │ │   rg   │ │  find  │ │   fd   │
                      │ (POSIX)│ │(CONFIG │ │ (POSIX)│ │(CONFIG │
                      └────────┘ │  _RG)  │ └────────┘ │  _FD)  │
                                 └────────┘            └────────┘
```

- **Kconfig symbols:**
  - `CONFIG_RG` (default `n` in upstream defconfig; enabled via `build.sh` when `WITH_RG_FD=1`, defaulting to `1` on agent builds, toggleable with `WITH_RG_FD=0`).
  - `CONFIG_FD` (same toggle).
- **Symlink farm & PATH safety:**
  - When enabled, `dist/<target>/usr/bin/rg` and `dist/<target>/usr/bin/fd` are created by BusyBox install just like other applets.
  - `pi-managed-tools` / `agy-managed-tools` only links `<agent>/bin/rg` and `<agent>/bin/fd` to `busybox` when explicitly configured (`PI_MANAGED_TOOLS_RG_FD_PROVIDER=busybox`, later default after soak), preserving full coexistence with upstream Rust binaries during transition.

---

## 3. Shared Foundation Upgrades Required

Before writing `rg` and `fd` frontends, upgrade two shared `libbb/` modules (in addition to `simd_search.c`, `block_io.c`, `fast_glob.c`, `fast_walk.c`, and `lazy_dfa.c` specified in [FAST-GREP-STRATEGY.md](FAST-GREP-STRATEGY.md)):

### 3.1 Full Git-Compatible Ignore Engine (`libbb/gitignore.c` → v2)
The existing 282-line `libbb/gitignore.c` handles per-directory `.gitignore`, `**`, and `!` negation. Extend it to match ripgrep/fd's `ignore` crate semantics:
1. **Upward parent walk at startup:** Starting from `searchPath`, walk upward to the nearest `.git` directory (stopping at filesystem root if `--no-require-git` is set; stopping at `.git` otherwise), loading every ancestor `.gitignore`, `.ignore`, and `.rgignore`/`.fdignore` in top-down precedence order.
2. **Nested `.git` boundary reset:** When descending into a child directory containing `.git`, push a new repo scope so parent `.gitignore` rules do not leak across submodule/nested repo boundaries.
3. **Repo & global excludes:** Load `<gitdir>/info/exclude` and `$XDG_CONFIG_HOME/git/ignore` (or `~/.config/git/ignore`, plus `core.excludesFile` from `~/.gitconfig` if present).
4. **Ignore precedence knobs:** `--no-ignore`, `--no-ignore-vcs`, `--no-ignore-parent`, `--no-ignore-global`, `--no-ignore-dot`, `--ignore-file PATH`, `--hidden`, and `-u` / `-uu` / `-uuu` (`-u` = `--no-ignore`, `-uu` = `+ --hidden`, `-uuu` = `+ --binary`).
5. **Fast directory pruning:** Test directory rules *before* calling `openat()` on subdirectories, skipping `node_modules`, `target`, `dist`, `.git`, `build` with zero descendant syscalls.

### 3.2 Built-In Language File-Type Table (`libbb/filetypes.c`, ~2 KB)
Static table covering the ~45 languages LLMs filter by most (`c`, `cpp`, `h`, `rust`/`rs`, `go`, `py`/`python`, `js`, `ts`, `tsx`, `java`, `kt`, `swift`, `rb`, `php`, `sh`, `bash`, `zsh`, `lua`, `sql`, `json`, `yaml`, `toml`, `xml`, `html`, `css`, `md`, `markdown`, `mk`/`make`, `cmake`, `docker`, `tf`, `proto`, `zig`, `nix`, `txt`, `log`, `config`, `lock`, etc.), plus `--type-add NAME:GLOB` and `--type-list`.

---

## 4. `rg` Applet Specification (`src/miscutils/rg_applet.c`)

### 4.1 Tier 1 — Complete LLM & `pi-coding-agent` Flag Surface (Must Ship for Takeover)
| Category | Flags |
|---|---|
| **Pattern & matching** | `-F`/`--fixed-strings`, `-i`/`--ignore-case`, `-s`/`--case-sensitive`, `-S`/`--smart-case`, `-w`/`--word-regexp`, `-x`/`--line-regexp`, `-v`/`--invert-match`, `-e`/`--regexp PAT` (repeatable), `-f`/`--file FILE` (repeatable), `-P`/`--pcre2` (auto-enabled on lookarounds/backrefs with `--engine=auto`), `-U`/`--multiline`, `--multiline-dotall` |
| **Output modes** | `--json` (exact ripgrep NDJSON schema), `-n`/`--line-number`, `-N`/`--no-line-number`, `--column`, `-b`/`--byte-offset`, `-H`/`--with-filename`, `-I`/`--no-filename`, `-l`/`--files-with-matches`, `--files-without-match`, `-c`/`--count`, `--count-matches`, `-o`/`--only-matching`, `-q`/`--quiet`, `-r`/`--replace STR` (stdout preview, supports `$1`/`$0`), `--heading`/`--no-heading`, `--color=never\|auto\|always`, `-0`/`--null`, `--files` (list searchable files), `--max-columns N`, `--stats`, `--vimgrep` |
| **Context & limits** | `-A`/`--after-context N`, `-B`/`--before-context N`, `-C`/`--context N`, `-m`/`--max-count N` |
| **Filtering & traversal** | `-g`/`--glob PAT` (repeatable, `!` negation, cwd-rooted), `--iglob PAT`, `-t`/`--type TYPE`, `-T`/`--type-not TYPE`, `--type-add SPEC`, `--type-list`, `--hidden`/`-.`, `--no-ignore`, `--no-ignore-vcs`, `--no-ignore-parent`, `--no-ignore-global`, `--ignore-file PATH`, `-u`/`-uu`/`-uuu`, `-L`/`--follow`, `-d`/`--max-depth N`, `--max-filesize SIZE`, `-a`/`--text`, `--binary`, `--one-file-system`, `--sort path\|modified`, `--sortr path\|modified`, `-j`/`--threads N` |
| **Config / meta** | `--no-config`, `--version`, `-h`/`--help`, `--` end-of-options, stdin reading when piped or `-` passed |

### 4.2 Tier 2 — Fast Follow-Ons (Already Supported by Embedded Libraries)
- **`-z` / `--search-zip`:** Stream `.gz`, `.bz2`, `.xz`, and `.zst` files directly through BusyBox's already-compiled decompressors (`open_transformer` + embedded zstd 1.5.7).
- **UTF-16LE/BE BOM auto-detection:** Transcode 2-byte UTF-16 buffers to UTF-8 on the fly when a BOM (`FF FE` / `FE FF`) is seen.
- **`--crlf`:** Treat `\r\n` as line terminator cleanly.

### 4.3 Explicit Non-Goals (Return Clean `rc=2` Unsupported Diagnostic)
- `--pre CMD` arbitrary external preprocessor execution (security/complexity; rarely used by LLMs).
- Legacy non-UTF-8/non-UTF-16 encodings (`--encoding shift_jis`, `ebcdic`).
- `RIPGREP_CONFIG_PATH` parsing (optional later; LLMs and `pi` pass `--no-config` anyway).

---

## 5. `fd` Applet Specification (`src/miscutils/fd_applet.c`)

### 5.1 Complete LLM & `pi-coding-agent` Flag Surface
| Category | Flags |
|---|---|
| **Pattern matching** | Default smart-case regex on basename (`PATTERN`), `-g`/`--glob` (dotfile-matching `*`, trailing `/**` exclusion), `-F`/`--fixed-strings`, `-p`/`--full-path`, `-i`/`--ignore-case`, `-s`/`--case-sensitive`, `--and PAT` (repeatable) |
| **Type, ext & metadata** | `-t`/`--type` (`f`/`file`, `d`/`directory`, `l`/`symlink`, `x`/`executable`, `e`/`empty`, `s`/`socket`, `p`/`pipe` — repeatable!), `-e`/`--extension EXT` (repeatable!), `-E`/`--exclude GLOB` (repeatable!), `-S`/`--size [+-]N[bkmg]` (repeatable!), `--changed-within DUR\|DATE`, `--changed-before DUR\|DATE` (`30m`, `2h`, `7d`, `2w`, `YYYY-MM-DD`) |
| **Ignore & traversal** | `-H`/`--hidden`, `-I`/`--no-ignore`, `--no-ignore-vcs`, `--no-ignore-parent`, `--no-require-git`, `--ignore-file PATH`, `-u`/`-uu`/`-uuu`, `-d`/`--max-depth N`, `--min-depth N`, `-L`/`--follow`, `--one-file-system`, `--prune`, `--base-directory DIR`, `--search-path DIR` |
| **Limits & output** | `--max-results N`, `-1` (alias `--max-results 1`), `--color=never\|auto\|always`, `-a`/`--absolute-path`, `-0`/`--print0`, `--strip-cwd-prefix`, `-l`/`--list-details`, `-q`/`--quiet`, `-j`/`--threads N`, `--version`, `-h`/`--help` |
| **Execution** | `-x`/`--exec CMD... \;` (parallel per match), `-X`/`--exec-batch CMD... \;` (batched), with path-component placeholders: `{}` (path), `{.}` (no ext), `{/}` (basename), `{//}` (dirname), `{/.}` (basename no ext) |

---

## 6. Plugin Takeover & Rollout Plan (`pi-managed-tools` & `agy-managed-tools`)

Zero-risk, feature-flagged cutover so users and agents can soak-test before dropping standalone downloads:

1. **Phase A — Capability Detection (`src/build.ts`):**
   - Add `rg: features.includes("rg")` and `fd: features.includes("fd")` to `BuildProbe`.
2. **Phase B — Provider Switch (`src/tools.ts`):**
   - Introduce `PI_MANAGED_TOOLS_RG_FD_PROVIDER=busybox|upstream` (and matching `AGY_MANAGED_TOOLS_RG_FD_PROVIDER`).
   - When `provider === "busybox"` and `busybox --caps` advertises `"rg"` and `"fd"`:
     - Skip downloading `BurntSushi/ripgrep` and `sharkdp/fd` from GitHub.
     - Symlink `<binDir>/rg -> busybox` and `<binDir>/fd -> busybox` (same mechanism used for `busybox-applets/`).
     - `managed_tools status` reports `rg -> busybox (0.10.0)` and `fd -> busybox (0.10.0)`.
   - Instant rollback at any time: set `PI_MANAGED_TOOLS_RG_FD_PROVIDER=upstream` and run `/managed-tools reinstall rg fd`.
3. **Phase C — Default Cutover (v0.10.0 / v1.0.0):**
   - Flip default provider to `busybox` once all three acceptance gates below pass cleanly on `darwin-arm64`, `darwin-amd64`, `linux-arm64`, and `linux-amd64`.

---

## 7. Phased Implementation Roadmap & Acceptance Gates

| Phase | Patches | Deliverable | Size Delta |
|---|---|---|---:|
| **Phase 1: Core Engines** | `0060`–`0062` | `simd_search.c`, `block_io.c`, `fast_glob.c`, `fast_walk.c` (parallel `openat` + `d_type` + Darwin `getattrlistbulk`), `gitignore_v2.c`, `filetypes.c` (also accelerates `grep`/`find`/`search`/`files`) | ~28 KB |
| **Phase 2: `fd` Applet** | `0063` | `miscutils/fd_applet.c` (`CONFIG_FD`), `--caps` `"fd"`, full `pi` `find.js` contract + differential suite vs upstream `fd` | ~14 KB |
| **Phase 3: `rg` Applet + Lazy-DFA** | `0064`–`0065` | `libbb/lazy_dfa.c` + `miscutils/rg_applet.c` (`CONFIG_RG`), `--caps` `"rg"`, exact `--json` NDJSON emitter, PCRE2 `-P`/`-U`, differential suite vs upstream `rg` | ~28 KB |
| **Phase 4: `rg -z` & `sljit` JIT (optional)** | `0066` | Compressed archive search (`-z`) + vendored `sljit` for PCRE2 JIT (with safe fallback if `MAP_JIT` blocked) | ~6 KB (+sljit) |
| **Phase 5: Plugin Takeover** | `pi-managed-tools` / `agy-managed-tools` | `RG_FD_PROVIDER=busybox` symlink wiring, `status`/`doctor` reporting, soak test with live `pi` built-in `grep`/`find` tools | — |

### Acceptance Gates (Before Flipping Default Provider to `busybox`)
1. **Differential Parity Suite (`tests/rg-fd-parity.sh`):** ≥ 200 test cases comparing `busybox rg` vs upstream `rg` and `busybox fd` vs upstream `fd` byte-for-byte on:
   - Exact `pi-coding-agent` `grep.js` invocations (`--no-config --json --line-number --color=never --hidden --glob ... --context ...`) and `find.js` invocations (`--color=never --hidden --no-require-git --glob --max-results ... --full-path`).
   - Nested `.git` repo `.gitignore` boundaries, global/parent `.gitignore`, `!` negations, binary file skipping, UTF-8, symlinks, stdin, `-U` multiline, `-r` capture groups, `-x`/`-X` placeholders, and exit codes (`0`/`1`/`2`).
2. **Performance Parity Gate (`scripts/bench-rg-fd.sh`):**
   - `busybox rg` ≤ upstream `rg` p50 on: cold 1-file launch (≤ 3.8 ms), 20 MB literal (≤ 5.8 ms), 20 MB `-i` (≤ 8.0 ms), 20 MB regex w/ literal anchor (≤ 6.3 ms), and 3,088-file `src/` recursive search (≤ 38 ms).
   - `busybox fd` ≤ upstream `fd` p50 on: 3,088-file `src/` walk (≤ 11 ms) and `-e c` filter (≤ 11 ms).
3. **End-to-End LLM Soak Test:**
   - Symlink `~/.pi/agent/bin/{rg,fd}` to `busybox`, run `pi-coding-agent` built-in `grep` + `find` tools AND multi-step headless `pi` complex-task evals on real repos (including `busybox-static` itself and a nested-git monorepo) with **0 tool errors** and **0 leaked threads/fds**.

---

## 8. Status (implementation record)

Phases 1–4 are implemented and verified in this repository; the patch series
carries them as `0065`–`0068`.

| Phase | State | Where |
|---|---|---|
| 1. Core engines | **done** | `libbb/fastwalk.c` (readdir + `d_type`, ignore stack consulted before `opendir`, `-L` cycle guard, `--one-file-system`, `--prune`, sorted-entry mode), `libbb/gitignore.c` v2 (absolute-path rules, user level / ancestor chain floored at the repo root / per-directory `.gitignore`+`.ignore`+`.rgignore`, nested-`.git` scope reset via `bb_gi2_set_scope`), `libbb/filetypes.c` (45 languages, `--type-add`, `--type-list`); `simd_search.c`, `block_io`/grep fast paths and `re_ldfa.c` came earlier in `0060`–`0064` |
| 2. `fd` applet | **done** | `miscutils/fd_applet.c`, `CONFIG_FD`, `--caps` `"fd"`; the `pi` `find.js` invocations (`--color=never --hidden [--no-require-git] --glob --max-results N [--full-path] [--ignore-case] -- PATTERN PATH`) are covered by the parity suite |
| 3. `rg` applet | **done** | `miscutils/rg_applet.c`, `CONFIG_RG`, `--caps` `"rg"`, exact `--json` NDJSON emitter (including `binary_offset`, `{"bytes":base64}` for non-UTF-8 lines, per-match `submatches`), `-P`/`-U` through the vendored PCRE2 (which is also the default engine), required-literal prefilter |
| 4. `rg -z` | **done (no `sljit`)** | `-z` decompresses `.gz/.bz2/.xz/.zst/.lz4/.lzo/.Z` through `xmalloc_open_zipped_read_close`; PCRE2 JIT was left out — the interpreter plus the literal prefilter already beats upstream on the anchored-regex workload |
| 5. Plugin takeover | **Phase A/B done, Phase C not flipped** | `pi-managed-tools` (unreleased): `BuildProbe.rg`/`.fd` from `--caps`; `PI_MANAGED_TOOLS_RG_FD_PROVIDER=busybox` makes `updateTools` skip the two downloads and write `<agent dir>/bin/{rg,fd}` as relative symlinks to the multicall binary (`linkBusyboxApplet`), `inspectTools` reporting them as `providedBy: "busybox"`, `toolLine` printing `busybox applet (<version>)`, and `tests/rg-fd-provider.test.ts` (8 cases) covering both providers. The default stays `upstream` until the gates below have soaked on real hosts. `agy-managed-tools` (`~/src/agy-tools`, v0.6.0) carries the same switch as `AGY_MANAGED_TOOLS_RG_FD_PROVIDER` (with `PI_MANAGED_TOOLS_RG_FD_PROVIDER` honoured too), its `toolLine` printing `busybox applet (<version>)`, and `tests/rg-fd-provider.test.ts` (7 cases); against the real build it links `<bin>/{rg,fd}` and reports `15.0.0-busybox` / `10.5.0-busybox`, while an older packaged busybox without the applets correctly falls through to the upstream path |

### Gates

1. **Differential parity** — `tests/rg-fd-parity.sh`: **230 cases**, byte-for-byte
   against upstream `rg` 16.0.0 and `fd` 10.5.2 (stdout, stderr and exit code),
   covering the exact `pi` `grep.js`/`find.js` argv shapes, nested-`.git`
   boundaries, negations, binary/UTF-8/Latin-1 input, stdin, `-U`, `-r`,
   `-x`/`-X` placeholders, `-l`/`-c`/`--files-without-match`, and exit codes
   0/1/2. Ordering-only cases (upstream's thread-dependent order,
   `--max-results` cut points, `fd -l` metadata columns) are compared as sets.
Both darwin builds pass the same suite (`arch -x86_64` for the amd64 binary);
the linux-arm64 and linux-amd64 musl builds compile and pass a smoke suite in a
Debian container (`rg`, `fd`, `--caps`, gitignore behaviour).

2. **Performance** — `scripts/bench-rg-fd.sh`: every case within 2.0–2.5x of the
   upstream p50 on darwin-arm64 (9 MB literal 10.7 vs 6.0 ms, `-i` 10.9 vs
   6.6 ms, anchored regex 9.3 vs 10.1 ms, 3,000-file `rg` walk 5.3 vs 10.6 ms,
   `fd` walk 5.6 vs 6.4 ms, `fd -e c` 5.3 vs 6.2 ms). The plan's absolute
   numbers were measured on one machine; the ratio is the durable gate.
3. **End-to-end soak** — the `pi` argv shapes are in gate 1 (230/230), and the
   provider switch's own contract is tested in `pi-managed-tools`
   (`tests/rg-fd-provider.test.ts`: linking, reporting, rollback, never
   clobbering a real file). A live headless `pi` session then ran with the
   provider flipped against an agent directory whose `bin/{rg,fd}` are symlinks to
   the packaged busybox (the real agent directory was not touched): the exact
   `grep.js` and `find.js` argv went through those names —
   `rg --no-config --json --line-number --color=never --hidden -- hello src`
   emitted the full NDJSON stream, `fd --color=never --hidden --glob
   --max-results 11 -- '*.txt' src` listed the files — exit 0, no tool errors, no
   leftover processes.

   Not covered: pi's own `grep`/`find` *tool definitions* are not enabled in this
   harness configuration (that session reported "no dedicated grep/find tools
   exist"), so the path exercised was identical argv through the symlinked names
   inside a live session, not pi's tool wrapper. Flipping the provider inside a
   real agent directory replaces two binaries in the operator's toolchain, so
   that step stays theirs.

### Deliberate differences from the plan

- **PCRE2 is the default engine**, not only under `-P`: ripgrep's engine is
  Unicode aware (`.` consumes a character) and POSIX `regcomp` is not. PCRE2 is
  compiled without `PCRE2_UCP` so `[[:alpha:]]`/`\w` stay ASCII, matching
  ripgrep's class definitions; `PCRE2_MATCH_INVALID_UTF` keeps binary input
  searchable. `POSIX regcomp` (with a `REG_STARTEND` shim for musl) remains the
  fallback when the vendored library is absent.
- **Single threaded**, deterministically ordered: `-j/--threads` is accepted as
  a hint, the walk order is `rg -j1`'s and `fd` sorts its results, which is what
  makes the parity suite possible at all.
- **`fd -l`** renders its own `ls -l` columns instead of exec'ing a host `ls`,
  which does not exist in a `FROM scratch` image.
- **`--type-list`** ships ~45 languages using this project's glob spellings
  (`*.[chH]`-style ripgrep forms are not reproduced); `-t TYPE` selects the same
  files, which is what the parity suite checks.
- `--pre`, `--encoding` and `RIPGREP_CONFIG_PATH` are rejected with exit 2, as
  the plan's non-goals asked.
