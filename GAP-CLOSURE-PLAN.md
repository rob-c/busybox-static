# Plan: Closing Symbol Extraction, Missing Core Workflow Tools & Deep LLM Applet Gaps

**Goal:** Close the three highest-impact remaining capability gaps in `busybox-static` while preserving all core invariants (**GPLv2-only**, **1-dylib Darwin** `/usr/lib/libSystem.B.dylib`, **`0 NEEDED` static musl Linux**, **`<10 ms` CLI startup**, and **100% LLVM line coverage** on all new C code):

1. **Track A — Unified 53-Language Symbol Extraction** (`outline`, `index`, `ast def`, `ast diff`)
2. **Track B — Core Workflow Tools Still Missing From the Single Binary** (`curl`, `duckdb`-compatible SQL-over-files, `ash` remaining bashisms, and integration with [GIT-APPLET-PLAN.md](GIT-APPLET-PLAN.md))
3. **Track C — Deep Feature Gaps Inside the New LLM Applets** (`difft`, `ast-grep`, `yq`, `just`, `mlr`, `rg`/`fd`, `bat`/`scc`/`fzf`)

---

## Priority & Wave Overview

> Patch numbers below are the *next free* ones as of the last landing: `0069`–`0075` are written (the one-binary LLM tools, the 53-language registry, and the `git` applet), so Wave 0 starts at `0076`. Renumber on landing rather than before — a number that is not yet taken has a way of being taken.

| Wave | Scope | Primary Files | Est. New LOC | Binary Impact | Patch Target |
|---|---|---|---:|---:|---|
| **Wave 0 (Zero new C)** | Alias names for applets we already ship (`shasum`, `md5`/`sha1`/`sha256`/`sha512`), plus the two names the census found in real use and we have no equivalent for (`pgrep`, `pkill`) | the owning applet's `.c` (`//applet:` line), `libbb/` helper for the BSD output form, `miscutils/pgrep_applet.c` | ~300 | ~2 KB | `0076` |
| **Wave 1 (Quickest High-ROI)** | Unified 53-language symbol extraction across `outline`, `index`, `ast def`, `ast diff` | `libbb/ts_langs.c`, `include/ts_langs.h`, `miscutils/{outline,index_applet,ast}.c` | ~350 | ~6 KB | `0077` |
| **Wave 2 (Missing Core Tools)** | `curl` applet (over `http.c`), `duckdb` SQL-over-files applet (over `sqlite` + PCRE2), `ash` `=~` regex groups + `BASH_REMATCH` + indexed arrays + `mapfile` | `networking/{http,curl_applet}.c`, `miscutils/duckdb_applet.c`, `shell/ash.c` | ~1,800 | ~45 KB | `0078`–`0080` |
| **Wave 3 (Git Integration)** | Built-in `git` applet & `bb.git.*` per [GIT-APPLET-PLAN.md](GIT-APPLET-PLAN.md) + in-process `bat --diff` / `bat --style=changes` | `vendor/libgit2`, `miscutils/git_*.c`, `miscutils/bat_applet.c` | *(see `GIT-APPLET-PLAN.md`)* | ~1.2 MB | **landed as `0075`** (the `bat --diff` hook is still open) |
| **Wave 4 (Deep Applet Parity I)** | `just` (shebangs, backticks, variadics, `export`, `dotenv-load`), `difft` (tree-structured AST diff, dir diff, `GIT_EXTERNAL_DIFF`), `ast-grep` (recursive `any`/`all`/`not`, `stopBy`, `$$$ARGS`, conflict-safe `-U`, `test`) | `miscutils/{just,difft,ast_grep}_applet.c` | ~1,500 | ~35 KB | `0081`–`0083` |
| **Wave 5 (Deep Applet Parity II)** | `yq` (anchor/merge-key support, structural comment-preserving updates, `eval-all` `fileIndex`/`filename`), `mlr` (DSL control flow + `begin`/`end`/`@oos`, streaming mode, `dkvp`/`xtab`/`nidx`/`pprint`), `rg` (parallel `-j N` + `-z` compressed search), `bat`/`scc`/`fzf` polish | `miscutils/{yq,mlr,rg,bat,scc,fzf}_applet.c` | ~1,900 | ~45 KB | `0084`–`0087` |

> **Recommended execution order:** **Wave 0 → Wave 1 → Wave 2 → Wave 4 → Wave 5**, with **Wave 3 (`GIT-APPLET-PLAN.md`)** running independently in parallel (zero file overlap except a 20-line hook in `bat_applet.c`).

---

## Track A (Wave 1): Unified 53-Language Symbol Extraction

### Problem

> **Update (2026-12-15):** this problem is closed for `outline` — the hardcoded 14-language list is gone (zero `strcmp(lang…)` branches remain in `src/miscutils/outline.c`) and `outline` returns definitions on the previously-failing languages (verified: Haskell → 3 definitions, SQL → 2). Re-verify `index` / `ast def` / `ast diff` the same way before quoting the paragraph below.

All 53 tree-sitter grammars are linked into `libbb_vendor.a` via `src/libbb/ts_langs.c`, so `ast dump`, `ast query`, `difft`, `bat`, `ast-grep`, and `bb.treesitter_sexp` work across all 53 languages. However, `outline.c`, `index_applet.c`, and `ast.c` (`ast def` / `ast diff`) each maintain a separate hardcoded ~10-node list tuned only for the original 14 languages. As a result, `outline`/`index`/`ast def`/`ast diff` return **0 definitions** on SQL, Protobuf, GraphQL, Haskell, Scala, Solidity, Makefile, Markdown, Nix, Clojure, Elisp, Scheme, Groovy, Prisma, PowerShell, Vim, etc.

### Design
Add a single declarative symbol-extraction engine in **`src/include/ts_langs.h`** and **`src/libbb/ts_langs.c`**:

```c
struct bb_ts_sym {
    const char *kind;       /* "function" | "method" | "class" | "struct" | "interface"
                             * | "enum" | "type" | "module" | "table" | "rule" | "heading"
                             * | "constant" | "import" */
    TSNode span_node;       /* Full definition node (for byte/line range & ast def) */
    const char *name;       /* Pointer into src buffer */
    size_t name_len;
    const char *container;  /* Optional enclosing class/struct/module/impl name */
    size_t container_len;
};

typedef int (*bb_ts_sym_cb)(const struct bb_ts_sym *sym, void *ctx);

void FAST_FUNC bb_ts_extract_symbols(
    const struct bb_ts_lang *lang,
    TSNode root,
    const char *src,
    size_t src_len,
    int want_imports,
    bb_ts_sym_cb cb,
    void *ctx
);
```

### Language-Family Node Mapping (Covering All 53 Grammars)
1. **C-family & Systems** (`c`, `cpp`, `rust`, `zig`, `odin`, `glsl`, `c_sharp`, `java`, `kotlin`, `groovy`, `solidity`, `php`, `scala`):
   - Functions/methods: `function_definition`, `function_declaration`, `function_item`, `function_decl`, `method_definition`, `method_declaration`, `constructor_declaration`, `procedure_declaration`, `test_declaration`.
   - Types/containers: `struct_specifier`, `struct_item`, `class_specifier`, `class_declaration`, `interface_declaration`, `trait_item`, `trait_declaration`, `trait_definition`, `object_declaration`, `object_definition`, `enum_specifier`, `enum_item`, `enum_declaration`, `contract_definition`, `impl_item`, `type_alias_declaration`, `type_definition`.
2. **Scripting & Dynamic** (`python`, `javascript`, `typescript`, `tsx`, `ruby`, `lua`, `bash`, `powershell`, `r`, `awk`, `vim`, `starlark`, `jq`):
   - `function_definition`, `function_declaration`, `generator_function_declaration`, `arrow_function` (when bound to `variable_declarator`), `method`, `singleton_method`, `class`, `class_definition`, `module`, `function_statement`, `func_def`, `func_decl`, `jq_func_def`.
3. **Functional & Lisp** (`haskell`, `clojure`, `scheme`, `commonlisp`, `elisp`, `nix`):
   - Haskell: `function`, `signature`, `data_type`, `newtype`, `type_synonym`, `class`, `instance`.
   - Lisp family (`clojure`/`scheme`/`commonlisp`/`elisp`): `function_definition`, `defun`, `list_lit` whose first symbol is `defn`/`defn-`/`defmacro`/`defprotocol`/`defrecord`/`define`/`defun`.
   - Nix: top-level `binding` (`attrpath`).
4. **Schema, Query, Build & Markup** (`sql`, `proto`, `graphql`, `prisma`, `make`, `cmake`, `dockerfile`, `markdown`, `rst`, `toml`, `yaml`, `json`, `xml`, `html`, `css`, `scss`, `svelte`, `dot`, `diff`, `regex`):
   - SQL: `create_table`, `create_view`, `create_function`, `create_index`, `create_type`.
   - Protobuf: `message`, `enum`, `service`, `rpc`.
   - GraphQL: `object_type_definition`, `interface_type_definition`, `input_object_type_definition`, `enum_type_definition`, `union_type_definition`, `operation_definition`, `fragment_definition`.
   - Prisma: `model_declaration`, `enum_declaration`, `generator_declaration`, `datasource_declaration`.
   - Build/Infra: Makefile `rule` (`targets`), CMake `normal_command` (`function`/`macro`/`add_executable`/`add_library`), Dockerfile `from_instruction` (stage aliases).
   - Docs/Config: Markdown `atx_heading` / `setext_heading`, RST `section`/`title`, TOML `table`, CSS/SCSS `rule_set` / `mixin_statement`, Svelte `script_element` / `style_element`.

### Consumer Refactors
- **`outline.c`**: Replace `ts_walk()`'s ~130-line hardcoded dispatch with `bb_ts_extract_symbols()`, preserving exact output format (`line:kind:byte:name` and `--json`), `-k/--kind`, `-q/--query`, `-I/--imports`, and ERROR-node fallback.
- **`index_applet.c`**: Replace `index_walk()` with `bb_ts_extract_symbols()`, populating SQLite `symbols` table across all 53 languages (including `container` for qualified method lookups like `Class.method`).
- **`ast.c`**: Replace `collect_defs()` in `ast def` and `ast diff` with `bb_ts_extract_symbols()`, making semantic symbol diffing (`ast diff old.rb new.rb`, `ast diff old.sql new.sql`, `ast diff old.proto new.proto`) work across all 53 languages.

### Acceptance Criteria
- Parity test exercises `outline`, `index`, `ast def`, and `ast diff` on representative fixtures from every language family (≥25 distinct languages including `ruby`, `zig`, `sql`, `proto`, `graphql`, `haskell`, `scala`, `kotlin`, `c_sharp`, `php`, `lua`, `make`, `markdown`, `nix`, `clojure`, `solidity`, `prisma`, `toml`).
- **100% LLVM line coverage** on `bb_ts_extract_symbols()`.

---

## Track B (Wave 2 + Wave 3): Core Workflow Tools Still Missing

### B1. `curl`-Compatible HTTP/HTTPS Applet (`networking/curl_applet.c`)
**Architecture:** Extract the transport core of [src/networking/http.c](src/networking/http.c) into an internal shared helper (`bb_http_request(const struct bb_http_req *, struct bb_http_resp *)`) using the already-vendored **Mbed TLS 3.6.3 LTS** (zero new libraries, 1-dylib preserved). Expose `CONFIG_CURL` (`curl` applet) on top of it.

**Supported flag surface (covers ~95% of LLM & CI `curl` invocations):**
- Request method & headers: `-X/--request`, `-H/--header` (repeatable), `-A/--user-agent`, `-e/--referer`, `-u/--user user:pass` (Base64 `Authorization: Basic ...` via `libbb` base64), `-I/--head`, `-G/--get` (append `-d` as query string).
- Bodies: `-d/--data`, `--data-raw`, `--data-binary` (supporting `@file` and `@-` for stdin), `--data-urlencode`, `-F/--form name=val` / `name=@file` (basic `multipart/form-data`).
- Output & error control: `-s/--silent`, `-S/--show-error`, `-f/--fail`, `--fail-with-body`, `-i/--include`, `-o/--output FILE`, `-O/--remote-name`, `-w/--write-out FMT` (`%{http_code}`, `%{content_type}`, `%{size_download}`, `%{time_total}`, `%{url_effective}`, `%{redirect_url}`), unbounded stdout by default (unlike `http`'s 64 KB cap).
- Redirects, retries, cookies, TLS & timeouts: `-L/--location`, `--max-redirs N`, `--retry N`, `--retry-delay S`, `-m/--max-time S`, `--connect-timeout S`, `-k/--insecure`, `--cacert FILE`, `-b/--cookie` / `-c/--cookie-jar` (Netscape cookie file format), `HTTP_PROXY`/`HTTPS_PROXY`/`NO_PROXY` (`CONNECT` tunnel for HTTPS).
- Combined short flags (`-fsSL`, `-sSfL`, `-iL`, etc.) parsed identically to upstream `curl`.

**Explicit non-goals:** HTTP/2 & HTTP/3/QUIC, FTP/SFTP/SMTP/IMAP protocols, Kerberos/NTLM auth, telnet.

### B2. `duckdb`-Compatible SQL-Over-Files Applet (`miscutils/duckdb_applet.c`)
**Architecture:** Thin, pure-C analytical SQL CLI (`CONFIG_DUCKDB`, `duckdb` applet) built on top of our already-embedded **SQLite 3.49.1** (JSON1 + FTS5) + **PCRE2 10.45** + **zstd 1.5.7** / gzip decompression.

**Key capabilities to implement (~600–800 LOC):**
1. **CLI flag parity:**
   - `duckdb [DB] [-c SQL]... [-f FILE] [-readonly] [-json|-jsonlines|-csv|-tsv|-markdown|-box|-table|-list] [-noheader] [-bail]`
   - Defaults to `:memory:` when no DB path is given (matching `duckdb -c "SELECT ..."`).
2. **Zero-import file querying (SQL pre-processor + auto-import):**
   - Detect `FROM 'path/to/file.{csv,tsv,json,jsonl,ndjson}'` (including `.gz` / `.zst` compressed variants and glob patterns like `'logs/*.csv'` via `glob()`).
   - Detect table-function calls: `read_csv('...')`, `read_csv_auto('...')`, `read_json('...')`, `read_json_auto('...')`, `read_ndjson('...')`, `read_text('...')`.
   - Auto-infer column types (`INTEGER`, `REAL`, `TEXT`) from first 1,000 rows, load into temporary in-memory SQLite tables (`__ddb_t0`, ...), and rewrite the SQL `FROM` target transparently before execution.
3. **High-value DuckDB SQL conveniences (SQL rewriter + custom SQLite functions):**
   - `COPY (<query> | <tbl>) TO 'out.{csv,tsv,json,jsonl}' [(HEADER, DELIMITER '...')]`
   - `DESCRIBE <tbl | 'file'>` (column name, type, nullability)
   - `SUMMARIZE <tbl | 'file'>` (min, max, approx_unique, avg, count, null_percentage per column)
   - `SELECT * EXCLUDE (col1, col2) FROM ...` and `GROUP BY ALL` rewrite
   - Registered SQLite scalar/aggregate functions via `sqlite3_create_function_v2`:
     - PCRE2 regex: `regexp_matches(s, pat)`, `regexp_extract(s, pat[, grp])`, `regexp_replace(s, pat, repl[, flags])`
     - String/list helpers: `string_split`, `contains`, `starts_with`, `ends_with`, `left`, `right`, `reverse`, `md5`, `sha256`
     - Math/stats: `median(x)`, `percentile_cont(x, p)`, `stddev(x)`
     - Date/time: `epoch_ms`, `date_trunc(part, ts)`, `strftime`
4. **Output formatters:** `-box` (Unicode box-drawing table matching DuckDB default), `-markdown`, `-json`, `-jsonlines`, `-csv`, `-tsv`, `-list`.

**Explicit boundary (documented clearly in `--help` and error messages):**
- Native `.duckdb` binary database files and **Parquet / Arrow / Iceberg** files are not supported by SQLite; detecting a `.parquet` path or `DUCK` magic header prints a clear, actionable diagnostic (`duckdb: Parquet/.duckdb binary format requires standalone duckdb; CSV/TSV/JSON/NDJSON/SQLite supported natively`) with exit code 2.
- *(Optional future Phase B2.5)*: A minimal pure-C Parquet v1/v2 reader (Thrift compact protocol + Snappy/Gzip/Zstd pages + plain/RLE-dictionary encoding) is feasible in ~1,800 LOC pure C with zero C++ deps if Parquet support becomes a priority later.

### B3. `ash` Remaining Bashisms (`shell/ash.c`)
We verified that `busybox sh` (`ash`) already supports `[[ ... ]]`, `<<<`, `${v^^}`, `${v:a:b}`, `${v//a/b}`, `$'...'`, `&>`, `pipefail`, and `<(...)`. The three highest-impact remaining bashism failures in LLM-generated scripts are:

1. **Regex parentheses & pipes on RHS of `[[ str =~ pat ]]` + `BASH_REMATCH`:**
   - Currently `[[ "abc123" =~ ^([a-z]+)([0-9]+)$ ]]` fails at parse time with `syntax error: unexpected "("`.
   - Fix `ash.c`'s `[[ ... ]]` parser to lex the RHS token of `=~` in regex mode (tracking balanced `(...)` and `[...]` without triggering subshell parsing), match via embedded PCRE2 (or POSIX ERE), and populate `BASH_REMATCH` capture groups (`${BASH_REMATCH[0]}`, `${BASH_REMATCH[1]}`, ...).
2. **1D Indexed Arrays (`CONFIG_ASH_ARRAYS`):**
   - Assignment: `arr=(a b "c d")`, `arr+=(e)`, `arr[2]=x`, `local -a arr=(...)`, `declare -a arr`.
   - Expansion: `${arr[i]}` (including negative index `-1`), `${arr[@]}` / `${arr[*]}`, `${#arr[@]}` (length), `${!arr[@]}` (indices), `${arr[@]:off:len}` (slice), `unset 'arr[i]'`.
   - Storage: clean hash/dynamic-vector table attached to `struct var` (zero overhead for non-array scalar variables; preserves NOFORK `EV_EXIT` fast path).
3. **`mapfile` / `readarray` builtin:**
   - `mapfile [-t] [-n count] [-s skip] [-d delim] [ARRAY]` reading lines from stdin into an indexed array.

### B4. Built-In `git` Applet & In-Process `bat` Git Diff
- Implement per existing **[GIT-APPLET-PLAN.md](GIT-APPLET-PLAN.md)** (`vendor/libgit2` + Mbed TLS + PCRE2 + `git` applet + `bb.git.*`).
- Once `libgit2` is linked, upgrade `bat_applet.c`'s `compute_git_changes()` to call `git_diff_index_to_workdir()` in-process when `BB_VENDOR_LIBGIT2` is enabled (eliminating the `popen("git diff ...")` fork and working in `FROM scratch` containers without host `git`).

---

## Track C (Wave 4 & Wave 5): Deep Feature Gaps Inside the New LLM Applets

### C1. `difft` ([src/miscutils/difft_applet.c](src/miscutils/difft_applet.c))
1. **True tree-structured AST diffing (structural move/reformat resilience):**
   - Compute bottom-up structural hashes (`uint64_t` FNV-1a over `(ts_node_symbol, child_hashes...)` for non-leaves, `(symbol, token_text)` for leaves) on both syntax trees.
   - Top-down greedy matching of identical subtrees above a node-count threshold (immediately marks entire unchanged functions/blocks/statements equal regardless of re-indentation or line wrapping!), followed by token-level Myers/LCS diff *only* inside mismatched subtrees.
   - Result: reformatting a 50-line function across lines or re-indenting a block produces **0 false diffs**, matching upstream difftastic's core advantage.
2. **Directory diff (`difft dirA dirB`):**
   - Walk both directories with `bb_fw_walk()` (respecting `.gitignore`), pair relative paths sorted lexicographically, report added/removed files, and structurally diff modified files sequentially.
3. **`GIT_EXTERNAL_DIFF` 7-argument protocol:**
   - Detect `argc == 8` (`path old-file old-hex old-mode new-file new-hex new-mode`), use `argv[1]` as display path & language hint, handle `/dev/null` creations/deletions, and exit `0` (as required by `git diff`).

### C2. `ast-grep` / `sg` ([src/miscutils/ast_grep_applet.c](src/miscutils/ast_grep_applet.c))
1. **Arbitrary recursive rule combinators (`any`, `all`, `not`):**
   - Refactor `struct ag_rule` into a recursive `struct ag_pred` AST (`PRED_PATTERN`, `PRED_KIND`, `PRED_REGEX`, `PRED_ALL`, `PRED_ANY`, `PRED_NOT`, `PRED_INSIDE`, `PRED_HAS`, `PRED_FOLLOWS`, `PRED_PRECEDES`) parsed recursively from libyaml.
   - Enables real-world rules like `all: [pattern: ..., not: { inside: { any: [...] } }]`.
2. **`stopBy: neighbor | end` (and `field:`) on relational rules:**
   - Add `stop_by` mode (`STOP_NEIGHBOR` checks immediate parent/child/sibling only; `STOP_END` walks to root/leaves/end-of-siblings; `STOP_RULE` stops when a sub-predicate matches).
3. **`$$$ARGS` variadic metavariable matching:**
   - In `match_nodes()`, when a child in the pattern is a variadic `$$$NAME` placeholder, allow it to match **0, 1, or N consecutive named children** in the code AST (capturing the byte span from first to last matched sibling for `--rewrite` substitution).
4. **Conflict-safe multi-edit `--update-all`:**
   - Sort edits by `(start_byte, -end_byte)`, drop overlapping inner edits cleanly (instead of corrupting offsets), and apply atomically via temp-file + `xrename()`.
5. **`ast-grep test` subcommand:**
   - Load `sgconfig.yml` `testDirs`, run `valid:` / `invalid:` YAML test cases against rules, and exit non-zero on any failure (enabling CI rule verification).

### C3. `yq` ([src/miscutils/yq_applet.c](src/miscutils/yq_applet.c))
1. **YAML anchors, aliases & merge keys (`&anchor`, `*alias`, `<<: *base`):**
   - Track anchors in a symbol table during `parse_yaml_docs()` (already supported for scalar/alias expansion; add `<<` merge-key object merging for both single alias `<<: *a` and sequence `<<: [*a, *b]`, with explicit local keys winning over merged keys).
2. **Structural comment-preserving `-i` updates:**
   - Extend `try_comment_preserving_update()` beyond simple scalar edits to handle:
     - Adding a new key under an existing mapping (inserting at matching indentation before dedent),
     - Deleting a key (`del(.a.b)`) while keeping sibling comments intact,
     - Appending a scalar item to an existing block sequence (`.a.list += ["item"]`).
3. **`eval-all` multi-file context (`fileIndex`, `filename`, `document_index`):**
   - Inject `def fileIndex: ...; def filename: ...;` or wrap multi-file inputs so common `yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1)' a.yml b.yml` deep-merge commands work out of the box.

### C4. `just` ([src/miscutils/just_applet.c](src/miscutils/just_applet.c))
1. **Shebang recipes (`#!/usr/bin/env python3`, `#!/usr/bin/env bash`, `#!/bin/sh -eu`):**
   - When the first line of a recipe body starts with `#!`, write the interpolated body to a temp file (`0700` in `$TMPDIR`), execute it directly via `posix_spawn()`, and unlink on exit (matching upstream `just` semantics).
2. **Backtick command substitution (`` ver := `git rev-parse --short HEAD` ``):**
   - Recognize `` `...` `` expressions in `eval_expr()` and execute via the existing `shell(...)` runner (stripping trailing newline).
3. **Variadic parameters (`+args` one-or-more, `*args` zero-or-more):**
   - Collect remaining CLI args into a space-joined value (or `$@` under `[positional-arguments]`) and enforce `>= 1` arg for `+args`.
4. **`export` & `dotenv` support:**
   - `export VAR := expr` and `set export` (export all variables into child recipe `environ`).
   - `set dotenv-load`, `set dotenv-filename := "..."`, `set dotenv-required` (load `.env` key=value pairs via `setenv()`, reusing `dotenv.c` parsing rules).

### C5. `mlr` ([src/miscutils/mlr_applet.c](src/miscutils/mlr_applet.c))
1. **Richer `put`/`filter` DSL:**
   - Add `if (cond) { ... } elif (cond) { ... } else { ... }` blocks, local scalar variables (`x = ...`), `begin { ... }` / `end { ... }` hooks, and `@name` out-of-stream variables (accumulators/counters across rows).
   - Add ternary `cond ? a : b`, string functions (`sub`, `gsub`, `substr`, `index`, `strip`), and `NR` / `NF` / `FILENAME` built-in variables.
2. **Additional Miller formats:**
   - Input + output support for `dkvp` (`k1=v1,k2=v2`), `xtab` (vertical key/value blocks), `nidx` (space-delimited numbered fields), and `pprint` (`--opprint` / `--c2p` aligned ASCII table) + `--omd` (Markdown table).
3. **Streaming execution path:**
   - When a pipeline contains only row-local verbs (`cat`, `cut`, `filter`, `put`, `rename`, `reorder`, `grep`, `head`, `label`, `bar`, `merge-fields`, `reshape`) without blocking verbs (`sort`, `stats1`, `stats2`, `tac`, `tail`, `join`, `top`, `sample`, `histogram`), stream records one-by-one in O(1) memory instead of buffering the whole table.

### C6. `rg` & `fd` ([src/miscutils/rg_applet.c](src/miscutils/rg_applet.c), [src/miscutils/fd_applet.c](src/miscutils/fd_applet.c))
1. **Multi-threaded `-j N` parallel scanning in `rg`:**
   - Wire `rg`'s file-walk → scan pipeline onto our existing `libbb/parwalk.c` work-stealing thread pool when `-j > 1` (defaulting to deterministic per-file ordered output buffers so `--json` and text output never interleave mid-file).
2. **`-z` / `--search-zip` transparent archive search in `rg`:**
   - Detect `.gz`, `.zst`, `.bz2`, `.xz` magic/extensions and decompress in-memory using BusyBox's already-embedded decompressors (`archival/libarchive` + `vendor/zstd`) before running the SIMD/PCRE2 scanner.
3. **`rg --passthru` & named capture groups in `--replace` (`$name` / `${name}`):**
   - Support `--passthru` (print all lines, highlighting matches) and `$1` / `${1}` / `$name` PCRE2 capture replacement in `-r`/`--replace`.

### C7. `bat`, `scc`, `fzf` Polish
- **`bat` ([bat_applet.c](src/miscutils/bat_applet.c)):** Honor `--theme` with 4 built-in ANSI 256-color palettes (`Monokai Extended`, `GitHub`, `OneHalfDark`, `ansi`), and add optional `$PAGER` (`less -R`) spawning on interactive TTY unless `--paging=never` / `-p`.
- **`scc` ([scc_applet.c](src/miscutils/scc_applet.c)):** Sync language extension table with `ts_langs.c` (so all 53+ tree-sitter languages plus config/script formats are counted consistently), add `--by-file` sorted per-file output and `--ci` (ASCII-only table borders).
- **`fzf` ([fzf_applet.c](src/miscutils/fzf_applet.c)):** Keep non-interactive `-f`/`--filter` zero-overhead fast path untouched; add an optional raw-TTY interactive fuzzy picker (`termios` raw mode + `/dev/tty` input + incremental top-N redraw + `--preview CMD` pane) when stdout is a TTY and `-f` is not given.

---

## Track D (Wave 0): Alias Names — the Cheap Half of a Coverage Point

### Problem

The model types the name it learned, not the name we ship. On macOS that means `shasum` (a Perl script), `md5`/`sha256` (BSD tools that print `ALGO (file) = hash`), and — in real use, 257 times in 14 days — `pgrep`/`pkill`, for which this build has `pidof`/`killall` under different names *and* with different matching rules. Every one of those calls leaves busybox for a host binary that may be older, missing in a container, or absent from a `FROM scratch` image.

The demand is measured, not assumed ([scripts/applet-census.py](scripts/applet-census.py), 14 days, 50 sessions, 56,368 bash tool calls, 255,490 commands):

| name typed | equivalent we ship | invocations | calls | tier |
|---|---|---:|---:|---|
| `pgrep` | *(none — `pidof` is exact-name)* | 172 | 134 | 2 |
| `pkill` | *(none — `killall` is exact-name)* | 85 | 66 | 2 |
| `shasum` | `sha1sum` | 15 | 15 | 0 |
| `md5` | `md5sum` | 13 | 9 | 1 |
| `sha1`, `sha256`, `sha512` | `sha1sum`, `sha256sum`, `sha512sum` | 0 (this window) | 0 | 1 |
| `vim`, `less` | `vi`, `less` (both already applets) | 1, 9 | 1, 6 | — |
| `gdate`, `gsed`, `ggrep`, `gawk`, `gtar`, `gls`, `gcat`, `ghead`, `gtail`, `gsort`, `guniq`, `gwc`, `gcut`, `gtr`, `gfind`, `gstat`, `greadlink`, `grealpath`, `gmkdir`, `grm`, `gmv`, `gcp`, `gchmod`, `gtimeout`, `gnproc`, `gxargs`, `gdiff`, `gecho`, `gdu`, `gdf`, `gps`, `gkill`, `ginstall`, `glink` | the bare names | **0** | 0 | — |

The `g*` family — the usual "GNU coreutils on macOS" list — never appeared once. They are not worth a link, and adding 30 of them would be pure noise in `busybox --list`. What earns a name is what the model actually typed.

### Design

**Tier 0 — a name, nothing else.** One `//applet:` line in the applet's own `.c`, no new file, no new Kconfig symbol:

```c
//applet:IF_SHA1SUM(APPLET_ODDNAME(shasum, sha1sum, BB_DIR_USR_BIN, BB_SUID_DROP, sha1sum))
```

`scripts/gen_build_files.sh` turns that into `applets.h`, so `busybox --list` gains the name, `make install` creates the symlink, and `busybox shasum FILE` works. Cost: the name string plus one dispatch table entry (~30 bytes). Checked against the host tools: `shasum f` and `sha1sum f` both print `f572d396…  f`, byte for byte. `shasum -a 256` is the only divergence; accept `-a` by mapping it to the right algorithm in the same applet's option parse (`-a` is three lines), or document it.

**Tier 1 — a name plus the BSD output form.** `md5 f` prints `MD5 (f) = b1946ac9…`, `md5sum f` prints `b1946ac9…  f`. One shared helper (`libbb/hash_print.c`, ~40 lines) plus a `bb_bsd_hash_format` flag on each of `md5sum`/`sha1sum`/`sha256sum`/`sha512sum`; the oddname applet sets it. Still no new applet, still no new vendor code.

**Tier 2 — `pgrep` and `pkill` are not aliases.** `pidof NAME` matches an exact executable name; `pgrep` matches an extended regex against the process name (`-f`: against the full argv), with `-x` (exact whole match), `-l` (print names), `-n`/`-o` (newest/oldest only), `-u USER`, `-P PPID`, and `pkill` adding `-SIGNAL`/`--signal` and `-g`. Pointing the name at `pidof` would silently change the match rule — the worst kind of shadowing. This is one small applet:

- `miscutils/pgrep_applet.c`, `CONFIG_PGREP` + `CONFIG_PKILL` sharing one implementation, `//applet:` names `pgrep` and `pkill`.
- Process enumeration: `opendir("/proc")` on Linux; `sysctl(KERN_PROC_ALL)` on Darwin — the backend patches `0021`/`0041` already established for `ps`/`top`, so no new platform code beyond the call.
- Match: PCRE2 is already linked (355 objects in `libbb_vendor.a`, no new dependency); `pcre2_match` keeps the flags that matter identical to upstream. Never `kill(0)` on a pattern that matched nothing, and exit `1` when no process matches (upstream behaviour, and what `pgrep -q` scripts rely on).
- Estimate ~250 lines with option parsing, ~0 new vendor weight, and the differential suite from Wave 5's tooling.

### The shadowing rule (decision)

Every name above already exists on the host: `/usr/bin/shasum`, `/usr/bin/pgrep`, `/usr/bin/pkill`, `/sbin/md5`, `/sbin/sha256`. Linking them into `<agent dir>/bin` would change what a bare name runs for every command on the machine — exactly what the applet policy in [pi-managed-tools `CORE_APPLETS`](https://github.com/rob-c/pi-managed-tools) forbids ("no working command changes meaning").

Therefore:

1. The names ship **in the binary** (so `busybox shasum`, `busybox pgrep` work anywhere, including `FROM scratch`).
2. They are linked into the **applet directory** (`busybox-applets/`, second on Path), never into `bin/` beside a managed binary.
3. Tiers 0 and 1 may join the default core set — their output is identical or strictly additive. **`pgrep`/`pkill` stay opt-in**: a matcher that differs from the host's in a kill path is not a default anyone should get, and the census shows the demand is real but small (257 invocations).

### Acceptance Criteria

- `busybox --list | grep -xE 'shasum|md5|sha1|sha256|sha512|pgrep|pkill'` lists every name added, and `make install` creates each symlink.
- Tier 0/1 parity: `busybox shasum FILE` byte-identical to `busybox sha1sum FILE`; `busybox md5 FILE` byte-identical to the host `md5 FILE` for a fixture set (empty, 1 byte, 1 MB, binary, missing file, `-`/stdin).
- Tier 2 parity: differential tests against upstream `pgrep`/`pkill` on `darwin-arm64` (sysctl) and `linux-amd64` (procfs) for `-f -x -l -n -o -u -P`, plus signal delivery to a spawned sleeper and the exit codes `0`/`1`.
- No new files for tiers 0/1; `busybox patchcheck -d patches` stays `bad=0`; startup latency unchanged (`./tests/perf-0.9.0.sh`).
- Census delta re-measured with `./scripts/applet-census.py 14 0.90`: expect roughly +297 invocations (+0.1%) and up to +233 calls (+0.4%) — small, but it is the cheapest point in the whole plan, and it is the only wave whose cost is measured in bytes rather than kilobytes.

## Cross-Cutting Requirements (All Waves)

1. **Binary Size Profile (`TS_GRAMMARS=core|full`):**
   - Keep `TS_GRAMMARS=full` (all 53 grammars, 59 MB) as the default full-featured build, and add `TS_GRAMMARS=core` (~14–18 MB, excluding the 5 multi-MB outlier parsers `sql`/`c_sharp`/`kotlin`/`haskell`/`scala` or building with the 14 base grammars) in [vendor/build-vendor.sh](vendor/build-vendor.sh) + [build.sh](build.sh) for size-constrained containers.
2. **Cross-Platform Verification Matrix:**
   - Verify clean compilation and test passage on **`darwin-arm64`** (1 dylib: `/usr/lib/libSystem.B.dylib`), **`linux-amd64`** (`0 NEEDED` static musl), and **`linux-arm64`** (`0 NEEDED` static musl).
3. **100% LLVM Line Coverage & Patch Hygiene:**
   - Every wave adds dedicated parity/regression test sections in `tests/` and maintains **100.00% LLVM line coverage** on all newly added or upgraded C code (measured via `COVERAGE=1 ./build.sh darwin-arm64` + `llvm-cov report`).
   - Emit clean, incremental patches (`0076`+, the next free number) verified with `busybox patchcheck patches/*.patch` (`bad=0`).
   - Fix the 3 existing `miscutils/Config.in` `Overlong line` kconfig warnings (`lines 40, 642, 825`) and update `README.md`, `CAPABILITIES.md`, and `pack-release.sh`.
