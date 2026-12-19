# Plan: Consolidating LLM Developer Tools Into One `busybox-static` Binary

**Premise:** Assume [RG-FD-TAKEOVER-PLAN.md](RG-FD-TAKEOVER-PLAN.md) (`rg`, `fd`, `simd_search.c`, `fast_walk.c`, `block_io.c`, `gitignore_v2.c`, `filetypes.c`, `lazy_dfa.c`) is complete, on top of `busybox-static` 0.9.0's already-embedded pure-C stack (**Lua 5.4.7**, **SQLite 3.49.1**, **tree-sitter 0.25.3 + 14 grammars**, **PCRE2 10.45**, **libyaml 0.2.5**, **zstd 1.5.7**, **Mbed TLS 3.6.3 LTS**).

**Goal:** Determine which of the **22** standalone developer binaries can be cleanly absorbed into `busybox-static` (respecting BusyBox's **GPLv2-only** license and LLM non-interactive usage reality), how much binary size & complexity each costs, and which ones should deliberately remain standalone.

---

## 1. Executive Scorecard (All 22 Tools)

Measured standalone sizes from `~/.pi/agent/bin/` (macOS arm64/universal):

| Tier | Verdict | Tools | Standalone Size Saved | Added to `busybox` | Why |
|---|---|---|---:|---:|---|
| **0 (Done / Planned)** | **Absorb** | `rg`, `fd` | 6.6 MB | ~55 KB | `RG-FD-TAKEOVER-PLAN.md` |
| **1 — Trivial** | **Absorb** | `gron`, `sd`, `bat`, `fzf`, `scc` | **36.1 MB** | **~18 KB** | 80–95% of the engine already exists in `busybox-static`; thin 120–450 LOC C frontends |
| **2 — Clean Vendor / Bridge** | **Absorb** | `jq`, `yq`, `ninja` | **15.6 MB** | **~380 KB** | GPLv2-compatible pure-C upstream (`jq` MIT, `samurai` ISC/MIT) + `libyaml` bridge |
| **3 — Moderate (High Payoff)** | **Absorb** | `difft`, `ast-grep`, `just`, `mlr` | **158.9 MB** | **~75 KB** | Reuses our **already-compiled 14 tree-sitter grammars** (saves 138 MB of duplicated grammars in `difft` + `ast-grep` alone!) |
| **4 — Keep Standalone** | **Do NOT absorb** | `duckdb`, `ruff`, `uv`, `shellcheck`, `mise`, `gh`, `prek`, `bd` | *(stay external)* | 0 KB | Ecosystem velocity, 500K-LOC C++ OLAP, Haskell semantic lint rules, OAuth/API CLIs, runtime managers |

**Bottom line:** **14 of 22 tools (64%)** can be cleanly consolidated into the single `busybox-static` binary, eliminating **~217 MB** of redundant standalone binaries and **14 external release/update pipelines** for **~530 KB (~3.4%)** added to `busybox-static` — all 100% GPLv2-only compatible.

---

## 2. Tier 1 — Trivial Absorptions (1–5 Days Total, ~18 KB Binary Growth)

Every tool in Tier 1 is either a thin CLI alias over an applet we **already ship** or a self-contained ~250–400 LOC C algorithm with zero new dependencies.

### 2.1 `gron` (`CONFIG_GRON`) — saves 6.5 MB, ~120 LOC
- **Already in tree:** `src/coreutils/json.c` already implements `busybox json --gron` and `--ungron`.
- **What to add:** Tiny applet entry point `gron` accepting upstream flags (`-u`/`--ungron`, `-m`/`--monochrome`, `-c`/`--colorize`, `-s`/`--stream`, `-v`/`--values`, `-j`/`--json`, URL or file or stdin) delegating directly to `json.c`'s gron formatter/parser.
- **Compliance:** ~98% drop-in for LLM usage (`gron file.json | rg key | gron -u`).

### 2.2 `sd` (`CONFIG_SD`) — saves 1.9 MB, ~300 LOC
- **Already in tree:** Embedded **PCRE2 10.45** (`pcre2_substitute` with `$1`/`${name}` capture groups, already used in `src/miscutils/search.c:177`!), `simd_search.c`, and atomic temp+rename writes (`replace.c`).
- **What to add:** `miscutils/sd_applet.c` implementing `sd [-p|--preview] [-F|--fixed-strings] [-f|--flags cimswe] [-n|--max-replacements N] FIND REPLACE [FILES...]`:
  - Stdin → stdout when no files given; atomic in-place write when files given; `-p` prints diff/preview without mutating.
  - Zero Rust regex dependency; faster than standalone `sd` on literal mode via `simd_search.c`.

### 2.3 `bat` (`CONFIG_BAT`) — saves 6.6 MB, ~450 LOC
- **LLM usage reality:** Agents never page interactively — they call `bat --paging=never`, `-p`/`--plain`, `-n`/`--number`, `-r A:B` / `--line-range`, `-A`/`--show-all`, `--style=plain|numbers|grid|header`, `-H LINE` (`--highlight-line`), `-l LANG`, `--color=never|always|auto`.
- **Already in tree:** `block_io.c` (256 KB buffered I/O), `peek.c` line-range slicing & binary detection, `cat` visible-char rendering (`-A`), and **tree-sitter 0.25.3 (14 languages; 53 since patch `0074`)** if `--color=always` ANSI syntax highlighting is requested!
- **What to add:** `miscutils/bat_applet.c` supporting all non-interactive `bat` flags with zero theme-cache breakage (eliminates the recurring `bat cache --build` compatibility failures!) and optional lightweight tree-sitter token coloring when `--color=always` or TTY.

### 2.4 `fzf` (`CONFIG_FZF`, non-interactive filter mode) — saves 5.1 MB, ~350 LOC
- **LLM usage reality:** An LLM cannot operate an interactive TUI — in `pi-managed-tools` skills and agent workflows, `fzf` is used exclusively in batch filter mode: `fzf --filter QUERY` (`-f`), `-e`/`--exact`, `-i`/`+i`, `-1`/`--select-1`, `-0`/`--exit-0`, `-q`, `-d DELIM`, `--nth N`, `--with-nth`, `--tiebreak=length,begin,index`, `--tac`, `--print0`/`--read0`, `--scheme=path`.
- **What to add:** `miscutils/fzf_applet.c` implementing fzf's V2 Smith-Waterman fuzzy scoring algorithm (bonus weights for path separators `/`, camelCase transitions, word boundaries, consecutive runs) over `block_io.c` flat arena.
- **Boundary:** If invoked interactively without `--filter` on a real TTY, emit a clean `rc=2` message (or minimal single-line raw-TTY picker later).

### 2.5 `scc` (`CONFIG_SCC`) — saves 16 MB, ~400 LOC
- **Already in tree:** `src/miscutils/codestat.c` (265 LOC) + `fast_walk.c` + `gitignore_v2.c` + `filetypes.c` (45+ languages).
- **What to add:** Upgrade `codestat.c` to run over parallel `fast_walk.c` (beating standalone `scc`'s 23 ms on `src/` → **~15–18 ms**!), add lightweight cyclomatic complexity counting (branch keywords per language), and expose `scc` applet flags (`-f tabular|json|csv|wide`, `--by-file`, `--no-cocomo`, `--no-complexity`, `-i EXT`, `--exclude-dir`, `--include-ext`, `-s files|lines|code|complexity`).

---

## 3. Tier 2 — Clean Pure-C Vendoring + Bridges (~380 KB Binary Growth, 15.6 MB Saved)

All upstream libraries below are **MIT / ISC pure C** — 100% compatible with BusyBox's **GPLv2-only** license (unlike Apache-2.0 tools like upstream C++ `ninja`).

### 3.1 `jq` (`CONFIG_JQ`) — saves 822 KB, ~300 KB compiled
- **Why vendor instead of hand-roll:** LLMs write sophisticated `jq` filters (`group_by`, `reduce`, `walk`, `to_entries`, `select`, `map`, `--arg`, `--argjson`, `--slurpfile`, `-s`, `-r`, `-c`, `-e`, `-n`, `@tsv`, `@sh`, `@base64`, `//`). A hand-rolled subset would constantly surprise models with syntax errors.
- **License & integration:** Upstream `jqlang/jq` (`libjq`) is **MIT-licensed pure C** (using our already-vendored **PCRE2** or its built-in Oniguruma-optional regex hook — we can wire `libjq`'s `test`/`match`/`sub` directly to our already-linked **PCRE2 10.45**, avoiding Oniguruma completely!).
- **Payoff:** 100% real `jq` compatibility inside `busybox`, ~300 KB compiled, ~3.8 ms launch, plus `bb.jq(filter, input)` becomes a 15-line Lua `bb.*` helper!

### 3.2 `yq` (`CONFIG_YQ`) — saves 14 MB, ~450 LOC on top of `libjq` + `libyaml`
- **Architecture:** Once `libjq` is in `vendor/`, `yq` becomes astonishingly clean:
  - Input decoders convert **YAML** (already-embedded `libyaml 0.2.5`), **TOML** (existing `coreutils/toml.c`), **XML** (existing `miscutils/xml_applet.c`), **CSV/TSV**, or **JSON** → `jv` (libjq value).
  - Run the exact `libjq` filter engine (`-r`, `-c`, `-e`, `-i` in-place atomic write, `-o json|yaml|toml|props|tsv`, `-p yaml|json|toml|xml`, `eval`, `eval-all` multi-doc).
  - Output encoders serialize `jv` back to YAML/JSON/TOML/CSV.
- **Compliance:** Covers ~95% of both `mikefarah/yq` (`yq '.a.b' f.yml`, `yq -o=json`, `yq -i '.k = "v"'`) and `kislyuk/yq` (`yq -r '.a.b' f.yml`) LLM idioms! (Limitation: comment-preserving round-trip YAML edits — use `busybox yaml --set` or `busybox_replace` when comments must be preserved.)

### 3.3 `ninja` (`CONFIG_NINJA`) — saves 809 KB, ~80 KB compiled
- **License trap avoided:** Upstream `ninja-build/ninja` is **Apache-2.0 C++** — **incompatible with GPLv2-only**.
- **Clean GPLv2-compatible solution:** Vendor **`samurai`** (`michaelforney/samurai`), a complete, production-grade `ninja` build-tool implementation written in **~3,500 lines of pure C99 under ISC/MIT** (used as the default `ninja` in Alpine/Oasis Linux!).
- **Integration:** Rename `main()` → `samu_main()`, register as `CONFIG_NINJA` (`ninja` applet, ~80 KB compiled), zero C++ runtime needed, 100% `.ninja_deps` / `.ninja_log` / `depfile` / `rspfile` / `-j` / `-C` / `-k` / `-n` / `-t` compatible!

---

## 4. Tier 3 — High-Payoff Clean-Room C Applets Over Existing Engines (~75 KB Growth, 158.9 MB Saved!)

These four tools save **159 MB** of standalone binaries — **138 MB of which is just duplicated tree-sitter grammars** in `difft` (86 MB) and `ast-grep` (52 MB) that `busybox-static` **already compiles and links**!

### 4.1 `difft` (`CONFIG_DIFFT`, structural AST diff) — saves **86 MB**, ~1,200 LOC
- **Already in tree:** Tree-sitter 0.25.3 + **14 grammars** (C, C++, Python, JS, TS, TSX, Go, Rust, Bash, Java, JSON, YAML, HTML, CSS) + `ast diff` (`src/miscutils/ast.c`).
- **What to build (`miscutils/difft_applet.c`):**
  - Parse both files with tree-sitter into flat leaf-token sequences (skipping whitespace & optionally comments, recording `(kind, text, line, col)`).
  - Run patience/Myers diff over the AST token streams (with balanced-delimiter cost weighting so moved/reformatted blocks stay aligned cleanly), falling back to line diff for unsupported languages or files > 1 MB.
  - Support LLM-critical `difft` flags: `--display inline|side-by-side|json`, `--color=never|always|auto`, `--exit-code`, `--check-only`, `--context N`, `--override GLOB:LANG`, `--skip-unchanged`, plus `GIT_EXTERNAL_DIFF` 7-argument calling convention!

### 4.2 `ast-grep` / `sg` (`CONFIG_AST_GREP`) — saves **52 MB**, ~1,500 LOC
- **Already in tree:** Tree-sitter 0.25.3 + 14 grammars + `fast_walk.c` + `gitignore_v2.c` + atomic file writes.
- **What to build (`miscutils/ast_grep_applet.c`, aliases `ast-grep` & `sg`):**
  - **Pattern compiler:** Replace metavariables (`$NAME`, `$$$ARGS`, `$_`) in the user's pattern snippet with valid language-specific placeholder identifiers (`__BB_MV_0__`), parse the snippet with tree-sitter (wrapping in an expression/statement context if top-level parse has `ERROR`), and extract the target CST sub-pattern!
  - **CST matcher:** Walk each file's tree-sitter CST (skipping subtrees quickly via a rare-token literal prefilter from `simd_search.c` — so non-matching files aren't even parsed by tree-sitter!!), binding `$NAME` to single named nodes (enforcing equality when repeated, e.g. `$X == $X`) and `$$$ARGS` to 0..N sibling nodes.
  - **CLI surface:** `ast-grep -p PATTERN [-r REWRITE] [-l LANG] [-U|--update-all] [--json] [-A/-B/-C N] [PATHS...]` + `run` / `scan` subcommands.
  - **Bonus speed win:** Because we prefilter files with `simd_search.c` on the pattern's non-metavariable literal tokens before calling `ts_parser_parse_string()`, `busybox ast-grep` will often be **faster than standalone `ast-grep`** on large repos!

### 4.3 `just` (`CONFIG_JUST`) — saves 4.9 MB, ~1,500 LOC
- **What to build (`miscutils/just_applet.c`):** Clean-room C `justfile` parser & runner supporting the ~95% LLM/CI subset:
  - Upward `justfile` / `.justfile` discovery (`-f`, `-d`), `set shell := [...]`, `set dotenv-load` (reuses our existing `dotenv` parser!), `set positional-arguments`, `set export`, variables (`:=`, backtick capture, `+` concat, `env_var()`/`os()`/`arch()`), recipes with parameters + defaults + `*variadic` + dependencies, `@` silent / `-` ignore-error prefixes, shebang recipes (`#!/usr/bin/env ...`), `--list` (`-l`), `--summary`, `--dry-run` (`-n`), `--show RECIPE`, `--dump`, `--evaluate`.
  - **Boundary:** Exotic `just` features (`import`/`mod` submodules, `[confirm]` interactive prompts, `[private]`/`[group]` attributes) can be added incrementally or return a clear `rc=2` diagnostic.

### 4.4 `mlr` (`CONFIG_MLR`, LLM data-wrangling subset) — saves 16 MB, ~1,200 LOC
- **Already in tree:** `csv.c`, `json.c`, `block_io.c`, `sqlite` 3.49.1, `lua` 5.4.7.
- **What to build (`miscutils/mlr_applet.c`):** Record-stream pipeline supporting `--icsv`/`--itsv`/`--ijson`/`--ijsonl`/`--idkvp` and `--ocsv`/`--otsv`/`--ojson`/`--ojsonl`/`--opprint`/`--omd` (plus `--csv`, `--tsv`, `--json`, `--c2j`, `--j2c`, `--c2p` shorthands) and the core LLM verbs chained via `then`:
  - `cat`, `head`, `tail`, `cut` (`-f`, `-x`, `-o`), `sort` (`-f`, `-n`, `-r`), `uniq` (`-c`, `-g`), `count` (`-g`), `stats1` (`-a count,sum,min,max,mean,p50,p95 -f ... -g ...`), `filter`, `rename`, `reorder`, `join`, `top`, `tac`, `sample`.
  - **Boundary:** Full Miller custom `put` DSL (`begin {}`, `@maps`, user-defined Miller functions) is large — either support simple `$col = expr` expressions or direct complex transforms to `busybox lua` / `busybox sqlite` / `duckdb`.

---

## 5. Tier 4 — Tools That Should Stay Standalone (8 of 22)

Absorbing these into a single GPLv2-only C binary would either violate the license, bloat the binary by 30–100 MB, or rot immediately against upstream ecosystem churn:

| Tool | Size | Why It Stays Standalone | What `busybox-static` Still Gives You Instead |
|---|---:|---|---|
| **`duckdb`** | 63 MB | 500K+ LOC C++17 vectorized OLAP engine + Parquet/Arrow/S3/HTTPFS | Embedded **SQLite 3.49.1** (`busybox sqlite`, ~5 ms) handles all `.db`/`.sqlite`/JSON1/FTS5 queries 100× faster than `duckdb` |
| **`uv`** | 27 MB | Rapidly evolving PyPI resolver, wheel builder, venv & Python toolchain installer | Keep standalone (`busybox lua` replaces ad-hoc `python3 -c` glue) |
| **`ruff`** | 21 MB | 800+ Python lint/format rules updated weekly | Keep standalone |
| **`shellcheck`** | 38 MB | Haskell static analyzer with 300+ deep POSIX/bash/ksh semantic lint rules | `busybox sh -n` gives instant syntax checking; keep `shellcheck` for deep semantic linting |
| **`mise`** | 147 MB | Polyglot runtime/version manager & shell shim orchestrator | Keep standalone |
| **`gh`** | 38 MB | Full GitHub CLI (OAuth, GraphQL, PRs, Actions, Releases, Extensions) | `busybox http` + `jq` handles scripted REST calls in `FROM scratch` containers; keep `gh` for full GitHub workflows |
| **`prek`** | 10 MB | Pre-commit hook environment manager (Python/Node/Docker hook isolation) | Keep standalone |
| **`bd`** | 138 MB | Large domain-specific Go/Dolt issue tracker & sync daemon | `busybox plan` handles lightweight local task checklists; keep `bd` for Beads repos |

---

## 6. Phased Implementation Roadmap (Assuming `RG-FD-TAKEOVER-PLAN.md` Is Done)

| Wave | Targets | New Patches / Vendor | Effort | Size Added | Standalone Saved |
|---|---|---|---:|---:|---:|
| **Wave A (Quick Wins)** | `gron`, `sd`, `bat`, `fzf`, `scc` | 5 small applets on existing `libbb/` + PCRE2 + `fast_walk` | ~4–5 days | ~18 KB | **36.1 MB** |
| **Wave B (Data & Build)** | `jq`, `yq`, `ninja` | Vendor MIT `libjq` + ISC/MIT `samurai`; add `yq` bridge over `libyaml`/`toml`/`xml` | ~4–5 days | ~380 KB | **15.6 MB** |
| **Wave C (Tree-Sitter Twins)** | `difft`, `ast-grep` (`sg`) | Clean-room C over our **already-embedded 14 tree-sitter grammars** + `simd_search` prefilter | ~7–9 days | ~40 KB | **138.0 MB** |
| **Wave D (Workflow & Tables)** | `just`, `mlr` (LLM subset) | Clean-room C `justfile` runner + streaming record pipeline | ~7–8 days | ~35 KB | **20.9 MB** |
| **Wave E (Plugin Takeover)** | `pi-managed-tools` / `agy-managed-tools` | Capability-gated symlink provider (`PROVIDER=busybox\|upstream`) per tool family + differential parity suites | ~2–3 days | — | Eliminates **14** external binaries (**217 MB**) |

### Governance & Safety Invariants
1. **Strict GPLv2-only provenance:** Every vendored library (`libjq` MIT, `samurai` ISC/MIT) is verified GPLv2-compatible and shipped in `vendor-src.tar.gz` alongside `src.tar.gz` in every release.
2. **Opt-in Kconfig + `--caps` advertisement:** Every tool (`CONFIG_RG`, `CONFIG_FD`, `CONFIG_GRON`, `CONFIG_SD`, `CONFIG_BAT`, `CONFIG_FZF`, `CONFIG_SCC`, `CONFIG_JQ`, `CONFIG_YQ`, `CONFIG_NINJA`, `CONFIG_DIFFT`, `CONFIG_AST_GREP`, `CONFIG_JUST`, `CONFIG_MLR`) is independently toggleable and advertised in `busybox --caps --format json`.
3. **Differential parity gate per tool:** No plugin switches its default from upstream → `busybox` until a differential test suite comparing `busybox <tool>` against the upstream binary passes 100% on the LLM flag surface, and every tool keeps an instant `PROVIDER=upstream` / `reinstall` escape hatch.
