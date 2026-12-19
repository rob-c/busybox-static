# Plan: Muscle-Memory & LLM-Hallucination Parity (Waves 1–4)

**Goal:** Close the highest-frequency traps an unwary user or hallucinating LLM hits blindly on `busybox-static` — prioritizing **silent-corruption fixes**, **high-frequency missing flags on existing applets**, and **zero/thin-code aliases over engines already compiled into the binary** — while preserving all project invariants:
- **GPLv2-only**, **zero new external dependencies**
- **1-dylib Darwin** (`/usr/lib/libSystem.B.dylib`), **`0 NEEDED` static musl Linux**
- **Minimal new LOC (~810 LOC total across all 4 waves)** via maximum reuse of existing embedded engines (`ash`, PCRE2 10.45, SQLite 3.49.1 + JSON1, Mbed TLS 3.6.3, `libarchive`, `libgit2` 1.9.7, `nslookup`, `applets_sh`)
- Clean patch series (`patchcheck patches/*.patch` → `bad=0`) and parity regression suite (`tests/muscle-memory-parity.sh`)

> **Patch numbering:** `0001`–`0083` are landed. Target patches below start at `0084` (renumber on landing if concurrent work claims a slot).
> **Landed (2026-12-15):** the aliases shipped as `0096-muscle-memory-aliases-gzcat-shasum-ztools-dig-openssl.patch`; the wave items landed in `0087`–`0114`. The series is now `0001`–`0145`, so nothing here is still a target.

---

## Wave Overview

| Wave | Scope | Primary Files | Est. New LOC | Binary Impact | Patch Target |
|---|---|---|---:|---:|---|
| **Wave 1** | `ash` silent traps & bashism closure (`[[` no-glob/no-split, `(( ))`, `for (( ))`, `printf -v`, `read -a`, inline `declare`/`local` arrays, `shopt`, `BASH_SOURCE`, `bash` applet alias) | `src/shell/ash.c`, `build.sh` | ~155 | ~3 KB | `0084` |
| **Wave 2** | High-impact toolbelt fixes: `sqlite3` alias/CLI/dot-commands, `curl` missing flags + mTLS + double-prefix fix, `grep -P` over embedded PCRE2 | `src/miscutils/sqlite_applet.c`, `src/include/bb_http.h`, `src/networking/http.c`, `src/networking/curl_applet.c`, `src/findutils/grep.c` | ~270 | ~8 KB | `0085` |
| **Wave 3** | Coreutils, `git`, and `duckdb` surgical gaps (`date +%N`, `env -S`, `timeout --preserve-status`, `find -iregex`, `sed -z`, `tar --wildcards`, `diff --color`/`-y`, `awk asort`/`asorti`, `git log --follow`, `duckdb` SQL dialect rewrites + clear Parquet error) | `build.sh`, `src/coreutils/{env,timeout}.c`, `src/findutils/find.c`, `src/editors/{sed,diff,awk}.c`, `src/archival/tar.c`, `src/miscutils/{git_read,duckdb_applet}.c` | ~200 | ~6 KB | `0086` |
| **Wave 4** | Muscle-memory aliases & thin shims over existing engines (`gzcat`, `shasum`, `zgrep`/`zdiff`/`zless`, `dig`/`host`, `openssl` thin shim) | `src/archival/bbunzip.c`, `src/coreutils/md5_sha1_sum.c`, `src/applets_sh/{zgrep,zdiff,zless}`, `src/networking/nslookup.c`, `src/miscutils/openssl_applet.c`, `build.sh` | ~185 | ~5 KB | `0087` |

**Zero-overlap parallelism:** Waves 1, 2, 3, and 4 touch completely disjoint C files (only `build.sh` config lines are shared), so they can be implemented and reviewed independently or in sequence.

---

## Wave 1 — `ash` Silent Traps & Remaining Everyday Bashisms (`0084`)

### Why First
`ash` already supports ~85% of bash (`[[ =~ ]]`, `BASH_REMATCH`, `<<<`, `<(...)`, `${x^^}`, `{1..3}`, indexed/associative arrays, `mapfile`), which lulls users and LLMs into assuming the remaining 15% works. Two of the missing pieces **fail silently** (`[[ "abc" == a* ]]` globs against CWD and returns `1`; `printf -v x hi` prints `-v` and exits `0`).

### Exact Changes (~155 LOC)

1. **Enable `bash` applet alias (0 C LOC — config only)**
   - **Reuse:** `src/shell/ash.c:183` already defines `IF_BASH_IS_ASH(APPLET_ODDNAME(bash, ash, BB_DIR_BIN, BB_SUID_DROP, ash))`.
   - **Edit `build.sh`:** Add `"CONFIG_BASH_IS_ASH=y"` to both Linux and Darwin `EXTRA_CONFIG`.

2. **Fix `[[ ... ]]` pathname expansion & word splitting (~15 LOC in `src/shell/ash.c`)**
   - **Anchor:** `evalcommand()` (`src/shell/ash.c:11592`) and `expandarg()` (`src/shell/ash.c:8842`).
   - **Design:** When `cmd->ncmd.args` has literal first word `"[["` (`BASH_TEST2`), detect it before the argument expansion loop and expand all subsequent words in `cmd->ncmd.args->narg.next` with `EXP_TILDE` only (omitting `EXP_FULL` so `ifsbreakup()` and `expandmeta()` are skipped).
   - **Behavior:** `[[ "abc" == a* ]]` passes literal `"a*"` to `testcmd` even when `adversarial.sh` exists in CWD; unquoted `[[ $empty == foo ]]` passes `""` as one argument instead of dropping it; `[[ $spaced == "a b" ]]` stays one argument.

3. **`(( expr ))` arithmetic command (~25 LOC in `src/shell/ash.c`)**
   - **Anchor:** `parse_command()` (`src/shell/ash.c:13595`) where `TLP` (`(`) starts a subshell (`NSUBSHELL`).
   - **Design:** On `TLP`, peek one character/token: if immediately followed by another `(` with no intervening shell keyword/pipeline, scan balanced parentheses up to matching `))` into a raw expression string `expr`. Desugar at parse time into a normal `NCMD` calling a tiny internal builtin `arithcmd` (or `let` — `ash` already has `arith()`!):
     - `arithcmd` evaluates `arith(expr)` via `expandstr` + `arith()`, returning `0` if result `!= 0` and `1` if result `== 0`.
   - **Disambiguation:** If the inner expression fails balanced `))` (e.g., `( (echo a); echo b )`), fall back to normal `NSUBSHELL` parsing so valid POSIX nested subshells never break.
   - **Reuse:** 100% of `ash`'s existing arithmetic evaluator (`x++`, `x+=1`, `**`, ternary, bitwise, comma operator).

4. **`for (( init; cond; step )); do body; done` (~40 LOC in `src/shell/ash.c`)**
   - **Anchor:** `case TFOR:` inside `parse_command()` (`src/shell/ash.c`).
   - **Design:** When `TFOR` is immediately followed by `((`, read the balanced `init; cond; step` up to `))`, skip optional `;`/newline + `do`, parse `body` + `done`, and desugar directly into existing AST nodes:
     - `NSEMI(init_node, NWHILE(cond_node, NSEMI(body_node, step_node)))`
     - Empty `cond` defaults to `"1"`; empty `init`/`step` omit their node.
     - Note `continue` inside `body` must execute `step`: either handle `continue` cleanly by storing `step` on `nwhile` or desugaring with a small helper — check `evalfor`/`evalwhile` loop counter (`loopnest`/`continue`) so `for ((i=0;i<5;i++)); do ((i==2)) && continue; ...; done` advances `i` without infinite-looping!
   - **Reuse:** Zero new `evaltree` cases; reuses `arithcmd` from step 3.

5. **`printf -v VAR FMT [ARGS...]` (~20 LOC in `src/shell/ash.c`)**
   - **Anchor:** `printfcmd()` (`src/shell/ash.c:11293`).
   - **Design:** When `argc >= 3 && strcmp(argv[1], "-v") == 0`:
     - Validate `argv[2]` with `goodname()` (or allow `arr[idx]` via existing `mapfile --set` hook if bracketed).
     - Flush stdout, open a pipe (or `tmpfile`/memstream) with a 64 KB stack/heap read loop, redirect fd 1 around `printf_main(argc - 2, argv + 2)` (with `argv[2]` temporarily replaced by `argv[0]`), restore fd 1, strip nothing (keep exact formatted bytes), and call `setvar(varname, buf, 0)`.
   - **Reuse:** 100% of `coreutils/printf.c` (`printf_main`).

6. **`read -a ARR` + `declare`/`local` inline `=(...)` arrays (~35 LOC in `src/shell/ash.c`)**
   - **Anchor:** `readcmd()` (`src/shell/ash.c:15659`), `declarecmd()` (`src/shell/ash.c:15569`), `localcmd()` (`src/shell/ash.c:10993`), and the existing `mapfile --set` array parser at `src/shell/ash.c:13405-13430`.
   - **Design:**
     - In `readcmd()`: accept `-a VAR` in option parsing; after reading the line (respecting `-r`, `-d`, `-n`, `<<<`), split on `IFS` into `VAR[0]`, `VAR[1]`, … using the exact same internal helper backing `mapfile --set` (clearing prior elements of `VAR`).
     - In `simplecmd()` (`src/shell/ash.c:13380+`): extend the existing `arr=(...)` / `arr[k]=v` parser recognition so `declare -a name=(...)`, `declare -A name=([k]=v ...)`, and `local -a/-A name=(...)` are parsed identically and dispatched to `declare`/`local` + `mapfile --set`.

7. **Minimal `shopt` builtin + `BASH_SOURCE` (~25 LOC in `src/shell/ash.c`)**
   - **Anchor:** Builtin table (`src/shell/ash.c:11330+`), `expandmeta()` (`src/shell/ash.c:8572`), `readcmdfile()` (`src/shell/ash.c:15114`).
   - **Design:**
     - Add `shopt` builtin supporting `-s` (set), `-u` (unset), `-q` (query exit status), `-p` (print):
       - `nullglob`: boolean flag checked in `expandmeta()` — when set and glob matches 0 files, omit the unmatched pattern instead of keeping it literally.
       - `dotglob` / `nocaseglob`: wire directly into `expmeta()` (`'.'` leading check / `FNM_CASEFOLD`).
       - `pipefail`: alias to existing `o_pipefail`.
       - `globstar` / `extglob` / `compat*`: stored in bitmask so scripts running `shopt -s nullglob globstar` succeed cleanly.
     - In `readcmdfile()` (and dotcmd/source): push/pop `name` onto `BASH_SOURCE[0]` via the existing array helper so `${BASH_SOURCE[0]}` resolves to the sourced script path.

### Wave 1 Acceptance Criteria
- `busybox bash -c 'echo ok'` → `ok`
- With `adversarial.sh` in CWD: `busybox sh -c '[[ "abc" == a* ]] && echo OK'` → `OK`
- `busybox sh -c '(( x = 1 + 2 )); (( x++ )); echo $x'` → `4`
- `busybox sh -c 's=0; for ((i=0;i<5;i++)); do ((i==2)) && continue; ((s+=i)); done; echo $s'` → `8`
- `busybox sh -c 'printf -v out "hi %d" 42; echo "$out"'` → `hi 42` (nothing leaked to stdout)
- `busybox sh -c 'IFS=, read -ra a <<< "x,y,z"; echo ${#a[@]}:${a[1]}'` → `3:y`
- `busybox sh -c 'declare -A m=([k]=v); echo ${m[k]}'` → `v`
- `busybox sh -c 'f() { local -a a=(p q); echo ${#a[@]}; }; f'` → `2`
- `busybox sh -c 'shopt -s nullglob; set -- /nonexistent_glob_*; echo $#'` → `0`
- `busybox ash` existing suites (`tests/cov-shell-*.sh`, `tests/llm-tools-parity.sh`) remain 100% green.

---

## Wave 2 — `sqlite3`, `curl`, and `grep -P` (`0085`)

### Why Second
These three applets are among the top-5 commands LLMs emit in dev/debugging loops, and every underlying engine (SQLite 3.49.1, Mbed TLS 3.6.3 + `http.c`, PCRE2 10.45 + JIT) is **already linked into the binary**.

### Exact Changes (~270 LOC)

#### 2A. `sqlite3` alias + standard CLI flags & dot-commands (~90 LOC in `src/miscutils/sqlite_applet.c`)
- **Applet alias (1 line):**
  `//applet:IF_SQLITE(APPLET_ODDNAME(sqlite3, sqlite, BB_DIR_USR_BIN, BB_SUID_DROP, sqlite))`
- **Flag mapping in `sqlite_main()` (`src/miscutils/sqlite_applet.c:411`):**
  - `-csv` → `fmt = FMT_CSV`
  - `-json` → `fmt = FMT_JSON`
  - `-list` / `-line` / `-column` / `-box` / `-table` → `FMT_TEXT` with separator/alignment mode (`|` default for `-list`, padded columns for `-column`, `col = val` for `-line`, reuse `duckdb_applet.c`-style minimal box or tab alignment)
  - `-header` / `-noheader` → toggle header row printing
  - `-separator SEP` → custom column delimiter (default `|` when invoked as `sqlite3`, `\t` when `sqlite`)
  - `-readonly` → alias for existing `-r` / `--readonly`
  - `-bail` → stop on first SQL error (already default, accept flag cleanly)
  - `-cmd SQL` (repeatable) → append to pre-SQL list executed before positional SQL / stdin
  - When invoked as `sqlite3` (`applet_name[6] == '3'`), default `max_rows = 0` and `max_bytes = 0` (unbounded, matching upstream `sqlite3`) unless explicitly overridden by `-B`/`--max-rows`.
- **Dot-command dispatcher (~40 LOC):**
  - When reading SQL lines from stdin or `-cmd`/`-f`, intercept lines starting with `.` (ignoring leading whitespace):
    - `.tables [PAT]` → run existing `--tables` query (`SELECT name FROM sqlite_master WHERE type IN ('table','view') ...`)
    - `.schema [PAT]` → run existing `--schema` query (`SELECT sql FROM sqlite_master WHERE sql IS NOT NULL ...`)
    - `.mode csv|json|ndjson|list|column|line|tabs` → update `fmt`
    - `.headers on|off` → update `show_header`
    - `.separator S` → update `sep`
    - `.databases` → `PRAGMA database_list;`
    - `.quit` / `.exit` → break cleanly (`rc=0`)
  - Non-dot lines accumulate until `;` (or EOF) and execute via existing `sqlite3_prepare_v2` loop.

#### 2B. `curl` everyday flags + mTLS + double-prefix fix (~125 LOC)
- **Files:** `src/include/bb_http.h`, `src/networking/http.c`, `src/networking/curl_applet.c`
- **Double-prefix fix (4 lines in `curl_applet.c:83, 236, 240, 327`):**
  - Strip `"curl: "` from `bb_error_msg_and_die` / `bb_perror_msg_and_die` (which already prepend `applet_name`).
- **mTLS (`--cert FILE`, `--key FILE`, ~12 LOC):**
  - Extend `bb_http_set_tls_opts(int insecure, const char *ca_bundle)` or add `bb_http_set_client_cert(const char *cert, const char *key)` in `bb_http.h` / `http.c`; pass into `topts.cert_file` / `topts.key_file` inside `run_mbedtls_proxy()` (`http.c:152`). Wire `--cert` / `-E` and `--key` in `curl_applet.c` (and `--cert`/`--key` in `http.c` for free).
- **`--json DATA` (~10 LOC in `curl_applet.c`):**
  - Reuse `read_at_data(arg, &len)`, set `method = "POST"` (unless `-X` overrides), append `Content-Type: application/json` and `Accept: application/json` if not already set.
- **`-D FILE` / `--dump-header FILE` (~10 LOC in `curl_applet.c`):**
  - Open `FILE` (`-` for stdout) and write `resp.status_line` + `\r\n` + `resp.headers_raw`.
- **`-v` / `--verbose` (~20 LOC in `curl_applet.c`):**
  - Print `* Requesting <url>`, `> <METHOD> <path> HTTP/1.1` + request headers, `< <status_line>` + response headers to `stderr`.
- **`--compressed` (~25 LOC in `curl_applet.c`):**
  - Add `Accept-Encoding: gzip` request header; if `find_header_ci(resp.headers_raw, ..., "Content-Encoding")` contains `gzip`, pipe `resp.body` through BusyBox's existing `setup_unzip_on_fd()` / `unpack_gz_stream()` into a replacement buffer.
- **`-T FILE` / `--upload-file FILE` (~8 LOC in `curl_applet.c`):**
  - Read `FILE` via `read_at_data` (prepend `@`), set default `method = "PUT"`.
- **`-C OFFSET` / `-C -` (~15 LOC in `curl_applet.c`):**
  - If `-C -` and `-o FILE` exists, `stat()` file size `N`; send `Range: bytes=N-`; when response status is `206`, open output with `O_WRONLY | O_APPEND`.
- **`--unix-socket PATH` and `-x` / `--proxy URL` (~35 LOC in `http.c` + `bb_http.h`):**
  - Add `bb_http_set_transport(const char *unix_sock, const char *proxy_url)` in `bb_http.h` / `http.c`.
  - In `do_one_request()` (`http.c:187`):
    - If `unix_sock`: open `AF_UNIX` `SOCK_STREAM` socket and `connect()` to `sockaddr_un` (validating `strlen(unix_sock) < sizeof(sun.sun_path)`).
    - If `proxy_url`: parse proxy host/port with existing `parse_url()`; connect to proxy; for plain `http://`, emit full target URL in request line (`GET http://host/path HTTP/1.1`); for `https://`, send `CONNECT host:port HTTP/1.1\r\nHost: host:port\r\n\r\n`, read until `\r\n\r\n` verifying `200`, then hand the socket to existing `run_mbedtls_proxy()`.

#### 2C. `grep -P` reusing embedded PCRE2 10.45 (~55 LOC in `src/findutils/grep.c`)
- **Reuse:** `BB_VENDOR_PCRE2` + `pcre2.h` (`PCRE2_CODE_UNIT_WIDTH 8`) is already linked into every build for `rg_applet.c` and `lua_applet.c`.
- **Changes in `src/findutils/grep.c`:**
  - Add `OPTBIT_P` / `OPT_P` (`-P`, `--perl-regexp`) under `#ifdef BB_VENDOR_PCRE2`, and disable the block/LDFA fastpath when `OPT_P` is set so `grep_file()` handles it cleanly (or compile PCRE2 JIT — `pcre2_jit_compile(re, PCRE2_JIT_COMPLETE)` — which is already blazingly fast!).
  - Add `pcre2_code *pcre; pcre2_match_data *mdata;` to `grep_list_data_t`.
  - Add 20-line `grep_re_exec(grep_list_data_t *gl, const char *str, size_t len, int eflags)` helper:
    - When `OPT_P`: call `pcre2_match()`, map `ovector[0]`/`ovector[1]` into `gl->matched_range.rm_so` / `rm_eo`, return `0` on match, `1` on `PCRE2_ERROR_NOMATCH`, and emit diagnostic + exit `2` on match-limit error (consistent with patch `0082` in `rg_applet.c`).
    - Otherwise: call existing `regexec()`.
  - Replace the 2 `regexec()` call sites in `grep_file()` (`grep.c:459, 604`) with `grep_re_exec()`.
  - `-o`, `-v`, `-c`, `-n`, `-i`, `-w`, `-x`, `-A/-B/-C`, `-r`, `--include`, `--exclude-dir` all work automatically with `-P`.

### Wave 2 Acceptance Criteria
- `busybox sqlite3 -csv -header :memory: "SELECT 1 AS a, 2 AS b;"` → `a,b\n1,2`
- `printf '.tables\n' | busybox sqlite3 :memory:` → exits `0`
- `busybox curl -v`, `--json '{"a":1}'`, `-D hdr.txt`, `--compressed`, `-T file`, `-C -`, `--cert`/`--key` (mTLS against local `ssl_server`), `--unix-socket` (against local Python `AF_UNIX` HTTP server), and `-x` proxy all pass; bad flag prints single `curl: unknown option ...` (no `curl: curl:`).
- `printf 'foo=bar123\n' | busybox grep -oP '(?<=foo=)\w+'` → `bar123` (`rc=0`).

---

## Wave 3 — Coreutils, `git`, and `duckdb` Surgical Gaps (`0086`)

### Exact Changes (~200 LOC across 9 small edits)

1. **`date +%N` / `+%3N` nanoseconds (0 C LOC — config only)**
   - **Reuse:** `src/coreutils/date.c:741` already implements `%N` and `%[1-9]N` width precision under `ENABLE_FEATURE_DATE_NANO`.
   - **Edit `build.sh`:** Add `"CONFIG_FEATURE_DATE_NANO=y"` to both Linux and Darwin `EXTRA_CONFIG`.

2. **`env -S STRING` / `--split-string` (~25 LOC in `src/coreutils/env.c`)**
   - **Anchor:** `env_main()` (`src/coreutils/env.c:56`).
   - **Design:** Add `S:` (`"split-string\0" Required_argument "S"`) to `getopt32long` (`"+i0u:*C:S:"`). When `-S` is provided, parse `split_str` into tokens (handling whitespace splitting, single quotes `'...'`, double quotes `"..."`, backslash escapes `\n`/`\t`/`\_`/`\\`/`\'`/`\"`, and `#` comments per GNU/FreeBSD `env -S`), prepend those tokens before remaining `argv`, and re-run `NAME=VALUE` assignment + `BB_EXECVP_or_die`.

3. **`timeout --preserve-status` (~8 LOC in `src/coreutils/timeout.c`)**
   - **Anchor:** `timeout_main()` (`src/coreutils/timeout.c:71`).
   - **Design:** Switch `getopt32` → `getopt32long` accepting `"preserve-status\0" No_argument "\xff"` (plus `"signal\0" Required_argument "s"`, `"kill-after\0" Required_argument "k"`). Because BusyBox `timeout` execs `PROG` directly in the parent process and kills it from the grandchild, it **already** preserves the child's exit/signal status (`128 + signo`) on timeout — so accepting `--preserve-status` (and `--signal`/`--kill-after`) makes GNU scripts work cleanly with zero architectural churn.

4. **`find -iregex` (~6 LOC in `src/findutils/find.c`)**
   - **Anchor:** `PARM_regex` (`src/findutils/find.c:1316, 1369, 1638`).
   - **Design:** Add `PARM_iregex` / `"-iregex\0"` sharing `ACTF(regex)` and compiling with `REG_ICASE` when `parm == PARM_iregex`.

5. **`sed -z` / `--null-data` (~15 LOC in `src/editors/sed.c`)**
   - **Anchor:** `sed_main()` (`src/editors/sed.c:1643`) and `get_next_line()` / `puts_maybe_newline()`.
   - **Design:** Add `OPT_z` (`-z`, `--null-data`), store `char line_delim = (opt & OPT_z) ? '\0' : '\n'` in globals, use `getdelim()` (or `bb_get_chunk_from_file` with `'\0'`) when `line_delim == '\0'`, and emit `'\0'` instead of `'\n'` on output.

6. **`tar --wildcards` (~8 LOC in `src/archival/tar.c`)**
   - **Anchor:** `tar_main()` (`src/archival/tar.c:949`, same pre-scan pattern as `--zstd` at line 983) and `filter_accept_list` (`src/archival/libarchive/filter_accept_list.c`).
   - **Design:** Accept `--wildcards` (and `--no-wildcards`), set a flag on `archive_handle->ah_flags` so `find_list_entry` matches via existing `fnmatch(..., 0)` when `--wildcards` is active.

7. **`diff --color` and `diff -y` / `--side-by-side` (~55 LOC in `src/editors/diff.c`)**
   - **Anchor:** `diff_main()` (`src/editors/diff.c:982`) and `print_status()` / unified output routine.
   - **Design:**
     - `--color[=auto|always|never]`: wrap `---`/`+++` (bold), `@@` (cyan), `-` (red), `+` (green) with ANSI SGR sequences when enabled (`always`, or `auto && isatty(1)`).
     - `-y` / `--side-by-side` (plus `-W N` / `--width=N`, default 130): format matched/deleted/inserted/changed hunks from the existing diff edit script into two fixed-width columns separated by ` `, `<`, `>`, or `|`.

8. **`awk` `asort(src [, dst])` and `asorti(src [, dst])` (~35 LOC in `src/editors/awk.c`)**
   - **Anchor:** Builtin table `B_ge` (`src/editors/awk.c:381, 510, 3137`).
   - **Design:** Add `B_as` (`asort`) and `B_ai` (`asorti`) accepting 1 or 2 arguments (`src`, optional `dst` defaulting to `src`). Iterate `iamarray(src)`'s hash buckets into a temporary vector, `qsort()` using `awk`'s existing value/string comparator (`cmp_vars`), clear `dst`, and populate `dst["1"] .. dst["N"]` returning `N`.

9. **`git log --follow` (~35 LOC in `src/miscutils/git_read.c`)**
   - **Anchor:** `cmd_log()` in `src/miscutils/git_read.c`.
   - **Design:** When `--follow` is passed with a single pathspec:
     - On each commit with a parent, compute `git_diff_tree_to_tree(repo, parent_tree, commit_tree, &dopts)` + `git_diff_find_similar(diff, &fopts)` (already compiled into embedded `libgit2`!).
     - If a delta matches `cur_path` with `GIT_DELTA_RENAMED`, emit the commit and update `cur_path = delta->old_file.path` for subsequent ancestors.
     - If `--follow` is passed without a single path, exit non-zero with a clear diagnostic (never silently exit `0` with an unsupported warning).

10. **`duckdb` SQL dialect rewrites + clear Parquet error (~85 LOC in `src/miscutils/duckdb_applet.c`)**
    - **Anchor:** `rewrite_duckdb_sugar()` (`src/miscutils/duckdb_applet.c:540`) and `load_file_pattern_as_table()` (`duckdb_applet.c:392`).
    - **Design (pure SQL rewrite passes over existing SQLite 3.49.1 + JSON1):**
      1. **Fail fast on Parquet (~10 LOC):** Detect `read_parquet(` or `.parquet'` in `preprocess_sql_files()` / `load_file_pattern_as_table()` and exit `1` with an unmistakable message (`duckdb: Parquet (.parquet) is not supported in SQLite-backed busybox duckdb; convert to CSV/NDJSON or use upstream duckdb`).
      2. **`expr::TYPE` → `CAST(expr AS TYPE)` (~25 LOC):** Single-pass scanner skipping single/double-quoted strings; converts identifier/literal/parenthesized expression before `::` and type token after `::` (mapping `VARCHAR`/`STRING`→`TEXT`, `BIGINT`/`INT`/`INT64`→`INTEGER`, `DOUBLE`/`FLOAT`→`REAL`, `BOOLEAN`→`INTEGER`).
      3. **`ILIKE` → `LIKE` (~10 LOC):** Case-insensitive keyword rewrite outside quotes (SQLite `LIKE` is ASCII case-insensitive; also covers `NOT ILIKE` → `NOT LIKE`).
      4. **`unnest([a,b,c])` (~20 LOC):** Rewrite `SELECT unnest([expr])` → `SELECT value FROM json_each('[expr]')` reusing embedded SQLite **JSON1**.
      5. **`QUALIFY cond` (~20 LOC):** Rewrite `SELECT ... QUALIFY <cond> [ORDER BY ...]` → `SELECT * FROM (SELECT ...) WHERE <cond> [ORDER BY ...]`.

*(Deliberate non-change: keep GNU `sed -i[SUFFIX]` semantics — macOS `sed -i ''` is mutually ambiguous with GNU `sed -i`.)*

### Wave 3 Acceptance Criteria
- `busybox date '+%Y-%m-%dT%H:%M:%S.%3NZ'` prints real 3-digit milliseconds (no literal `N`)
- `busybox env -S "FOO=1 sh -c 'echo \$FOO'"` → `1`
- `busybox timeout --preserve-status 1 true` → `rc=0`; `busybox timeout --preserve-status 0.1 sleep 5` → `rc=143`
- `busybox find . -maxdepth 1 -iregex '.*readme\.md'` matches `README.md`
- `printf 'a\0b\0' | busybox sed -z 's/a/X/'` → `X\0b\0`
- `busybox tar --wildcards -tf archive.tar '*.txt'` filters matching members
- `busybox diff --color=always` emits ANSI codes; `busybox diff -y` outputs two columns
- `printf 'c\na\nb\n' | busybox awk '{a[NR]=$0} END{n=asort(a); for(i=1;i<=n;i++) print a[i]}'` → `a\nb\nc`
- `busybox git log --follow` tracks a `git mv`-renamed file across commits
- `busybox duckdb -c "SELECT 1::TEXT, 'abc' ILIKE 'ABC';"` → `1|1`, `SELECT unnest([1,2,3])` → 3 rows, `SELECT * FROM read_parquet('x.parquet')` → clear Parquet unsupported error.

---

## Wave 4 — Muscle-Memory Aliases & Thin Shims (`0087`)

### Why Fourth
Eliminates `applet not found` when users or LLMs type the most common macOS/Linux/container utility names whose underlying engines are **already in the binary**.

### Exact Changes (~185 LOC)

1. **`gzcat` alias (1 line in `src/archival/bbunzip.c` + `build.sh`)**
   - Add `//applet:IF_ZCAT(APPLET_ODDNAME(gzcat, gunzip, BB_DIR_BIN, BB_SUID_DROP, zcat))` next to `zcat` (`src/archival/bbunzip.c:324`).

2. **`shasum` (~25 LOC in `src/coreutils/md5_sha1_sum.c`)**
   - **Reuse:** `md5_sha1_sum.c` already supports SHA-1, SHA-256, SHA-384, SHA-512, and `-a:+` width parsing (`md5_sha1_sum.c:294`) + `-c` verification!
   - **Design:** Add `APPLET_NOEXEC(shasum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, shasum)` under `CONFIG_SHASUM` (`default y` when `SHA256SUM`). When `applet_name[3] == 's'` (`shasum`), parse `-a 1|256|384|512` (default `1`), `-c`, `-b`, `-t`, `-U` (ignored universal newline compat), and route straight into the existing hash algorithm switch. (For `-a 224`, reuse `sha256_begin` with SHA-224 IV or return explicit error — SHA-224 is 10 lines via Mbed TLS `mbedtls_sha256(..., is224=1)`!).

3. **`zgrep` / `zdiff` / `zless` (~25 LOC total in `src/applets_sh/`)**
   - **Reuse:** BusyBox's built-in `src/applets_sh/` embedded-script mechanism (same as existing `src/applets_sh/mim` & `nologin`, compressed inside `include/embedded_scripts.h` — costs ~200 bytes total!).
   - **`src/applets_sh/zgrep`:** Delegates to `exec rg -z "$@"` when simple or pipes `zcat -f` into `grep` preserving POSIX `zgrep` flags (`-E`, `-F`, `-i`, `-n`, `-l`, `-c`, `-v`, `-h`, `-H`).
   - **`src/applets_sh/zdiff`:** Decompresses `.gz`/`.bz2`/`.xz`/`.zst` args via `zcat -f` / `unzstd -c` into `/tmp` fifos (or `<(...)` now that `ash` supports process substitution!) and runs `diff`.
   - **`src/applets_sh/zless`:** `exec zcat -f "$@" | less`.

4. **`dig` & `host` (~60 LOC in `src/networking/nslookup.c`)**
   - **Reuse:** `src/networking/nslookup.c` already has a complete DNS UDP/TCP packet encoder, resolver (`/etc/resolv.conf`), and record decoder for `A`, `AAAA`, `CNAME`, `MX`, `NS`, `PTR`, `SOA`, `SRV`, `TXT` (`ENABLE_FEATURE_NSLOOKUP_BIG`)!
   - **Design:** Add `APPLET_ODDNAME(dig, nslookup, BB_DIR_USR_BIN, BB_SUID_DROP, dig)` and `APPLET_ODDNAME(host, nslookup, BB_DIR_USR_BIN, BB_SUID_DROP, host)`.
     - **`dig` mode (`applet_name[0] == 'd'`):** Parse `@server`, `+short`, `+noall`, `+answer`, `-t TYPE`, `-x IP` (reverse PTR), positional `[name] [type]`; feed directly into `add_query()` + `send_queries()`; when `+short`, print bare answer values only (one per line).
     - **`host` mode (`applet_name[0] == 'h'`):** Parse `-t TYPE`, `name [server]`; reuse `add_query()` + `send_queries()` and print concise `name has address ...` / `mail is handled by ...` lines.

5. **`openssl` thin shim (~75 LOC in `src/miscutils/openssl_applet.c`)**
   - **Reuse:** Dispatches the 5 subcommands LLMs actually invoke directly into already-embedded applets & Mbed TLS 3.6.3:
     - `openssl version` → `OpenSSL-compat (busybox Mbed TLS 3.6.3)`
     - `openssl rand [-hex|-base64] N` → Mbed TLS `psa_generate_random()` + `bin2hex()` / `bb_uuencode()`
     - `openssl dgst [-sha256|-sha512|-sha1|-md5] [FILE...]` → `md5_sha1_sum_main()`
     - `openssl enc -base64 [-d] [-A]` → `base64_main()`
     - `openssl x509 -in FILE [-noout] [-text|-subject|-issuer|-dates|-enddate|-fingerprint]` → Mbed TLS `mbedtls_x509_crt_parse_file()` + `mbedtls_x509_crt_info()` (same calls already used in `miscutils/cert.c`)
     - `openssl s_client -connect HOST:PORT [-servername SNI] [-CAfile F] [-showcerts]` → `bb_tls_client_handshake()` + `ssl_client_main()`
     - Any other subcommand → explicit `exit 2` (`openssl: subcommand '<cmd>' is not supported by busybox openssl shim`).

### Wave 4 Acceptance Criteria
- `printf 'hi\n' | busybox gzip | busybox gzcat` → `hi`
- `printf 'abc' | busybox shasum -a 256` matches `busybox sha256sum`
- `busybox zgrep`, `busybox zdiff`, `busybox zless` work on `.gz` fixtures
- `busybox dig +short example.com A` / `busybox host example.com` parse args and query DNS using `nslookup`'s engine (verified offline against a local mock UDP DNS server in tests)
- `busybox openssl rand -hex 16` outputs 32 hex chars; `openssl dgst -sha256` matches `sha256sum`; `openssl x509 -in test.crt -noout -subject -dates` prints subject and validity dates; `openssl enc -base64` round-trips; unknown subcommand exits `2`.

---

## Explicitly Out of Scope (Do Not Fake)
- **`make`**: GNU Make semantics (`$(eval)`, pattern rules, VPATH, recursive make) would be a broken trap if thinly faked. If needed later, vendor a small real POSIX C make (`pdpmake`, ~3k LOC).
- **`ssh` / `scp` / `rsync`**: Full SSH2/rsync protocol surface (~15k–40k LOC). If needed later, consider vendoring Dropbear `dbclient` as a dedicated effort.
- **Full Apache Parquet in `duckdb`**: Requires Thrift compact protocol + columnar/RLE/dictionary decoders (~700–1,000 LOC read-only minimum). Wave 3 gives an unmistakable error; a minimal read-only Parquet reader can be a separate Wave 5 if demanded.

---

## Verification & Landing Checklist (Per Wave)

1. **Test suite (`tests/muscle-memory-parity.sh`):** One self-contained suite with dedicated sections for Waves 1, 2, 3, and 4 (zero internet dependency — uses local Python loopback servers for `curl`/`dig` and generated fixtures for `sqlite3`/`duckdb`/`tar`/`zgrep`/`openssl`/`git`).
2. **Coverage check:** `COVERAGE=1 ./build.sh darwin-arm64` → run `tests/muscle-memory-parity.sh` + relevant existing suites and verify >90% coverage on every new/modified function.
3. **Release build & invariants:**
   - `./build.sh darwin-arm64` → confirm `otool -L dist/darwin-arm64/bin/busybox` lists **only** `/usr/lib/libSystem.B.dylib`.
   - Run full regression suites: `muscle-memory-parity.sh`, `security-adversarial.sh`, `tls-100-parity.sh`, `llm-tools-parity.sh`, `llm-workflow-e2e.sh`, `cov-archival-dpkg.sh`, `perf-0.9.0.sh`.
4. **Patch emission:** Generate `0084`–`0087` cleanly against a frozen tree (`0001`..`0083` applied), dry-run apply each patch with zero fuzz, and confirm `busybox patchcheck patches/*.patch` reports `bad=0`.
