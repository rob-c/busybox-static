# Applets & Recipes Reference (`busybox-static` 0.9.0)

A practical guide to the **45+ custom/agent-facing applets** and **embedded engines** compiled into `busybox-static` (v0.9.0: **459 applets on Linux**, **310 on Darwin**, **64 `--caps` features**).

Every custom applet follows one shared contract:
- Human-readable text by default; **`-F json` / `--format json`** emits `{"schema":1,...}`.
- Explicit byte budgets (`-B` / `--max-bytes`) with truncation flags and continuation cursors.
- Unified exit codes: **`0`** = success (including truncated reads), **`1`** = operation failed (`NOT_FOUND`, `STALE_INPUT`, `AMBIGUOUS_MATCH`, etc.), **`2`** = usage/argument error, **`3`** = timeout or cancelled (never `124` or `128+N`).

---

## 1. Discovery & Diagnostics

```sh
# Query exact build identity, applet count, and 64 feature flags
busybox --caps --format json

# Explain why an applet is present, missing, or disabled on this platform
busybox why killall5
busybox why --format json

# Inspect binary health, toolchain, and runtime environment
busybox doctor
busybox doctor --build --format json

# Micro-benchmark any command (median / p95 / mean)
busybox bench -n 20 -- busybox true

# Tabular test runner (reads test cases from file or stdin)
busybox check -L cases.tsv
```

---

## 2. Supervised Execution, Timelines & Background Jobs

### `run` & `log` — captured execution with timelines, PTYs, and watchdogs
```sh
# Capture stdout/stderr/timeline with nanosecond compact stamps and 48 KB view budget
busybox run -t --stamp compact --compact-header -B 48000 -T 120 -W 60 -- make test

# Run with a real controlling terminal (guest sees isatty()=1, /dev/tty, window size)
busybox run --pty --pty-size 120x40 --pty-split -- my-interactive-cli

# Compress repetitive build output while keeping errors intact
busybox run -t -b both -- cargo test

# Stream live NDJSON events (one JSON object per line, flushed)
busybox run --jsonl -T 60 -- ./deploy.sh

# Keep only the 20 newest captured runs under the run root
busybox run -r 20 --compact-header -- echo ok

# Retrieve lines, matches, diffs, or follow a captured run
busybox log R12 --lines 100:140
busybox log R12 --match "ERROR" --context 3
busybox log R12 --stream timeline --after 5000ms
busybox log --diff R11:R12
busybox log --diff-timeline R11:R12
busybox log R12 --follow -s both --wait-for "listening"
```

Key guarantees in `run`:
- **Process-group isolation + deferred watchdog reaper**: even `SIGKILL` of `busybox` cleans up the entire guest process tree; on Darwin, short commands (< 5 ms) avoid spawning the reaper at all and use `posix_spawn` + `kqueue EVFILT_PROC`.
- **Live PGID CPU idle resets (`-W`/`--idle-timeout`)**: silent but CPU-active guests (compilers, linkers) reset the idle clock automatically; truly stuck guests report live child count and open socket endpoints (`idle_wait=`) before termination.
- **0600 private artifacts** (`stdout`, `stderr`, `timeline`, `meta`, `cwd`) with inline stream scanning and 16 KB buffered live timeline writes.

### `job` — detached background job supervision
```sh
# Start a server and wait via kqueue (Darwin) / inotify (Linux) for either needle
busybox job start -s --wait-for "listening on" --wait-for "READY" --wait-s 15 -F json -- \
  "node server.js"

# Poll incrementally from the last byte offset (or wait for a regex)
busybox job status J1 --from-byte 0 --from-stderr-byte 0 --wait-regex 'req [0-9]+ ok' --wait-s 10 -F json

# Send stdin or a signal to a running job, list jobs, or stop cleanly
busybox job send J1 --input "reload\n"
busybox job list -F json
busybox job stop J1
```

### `waitfor`, `brief`, `mark`, `ports`, `procinfo`, `fswatch`
```sh
# Event/readiness probes (no fragile sleep loops)
busybox waitfor --tcp 127.0.0.1:8080 --timeout 10
busybox waitfor --https https://localhost:8443/health --timeout 10
busybox waitfor --file build/ready.flag --timeout 30
busybox waitfor --glob 'dist/*.tar.gz' --timeout 30
busybox waitfor -x 'test -s output.json' --timeout 15

# Reduce repetitive logs without editing lines
make build | busybox brief -s

# Emit structured phase markers inside a `run` timeline
busybox mark phase:compile

# Inspect listening ports, process trees + resolved socket endpoints, and FS changes
busybox ports -F json
busybox procinfo --fds $$ -F json
busybox fswatch -t 10 src/
```

---

## 3. Version-Guarded Reading, Atomic Editing & Rollback

### `peek` — bounded, numbered, version-stamped reads
```sh
# Read lines 100..145 (relative span) and get whole-file sha256 version stamp
busybox peek -l 100:+45 src/main.c

# Multiple ranges in one call
busybox peek -l 1:30 -l 200:+20 src/main.c

# Asymmetric context around a match (3 lines before, 15 after)
busybox peek --around "handle_request" -b 3 -A 15 src/main.c

# Fast whole-file change check against a previously seen hash prefix
busybox peek --diff-hash sha256:e55428b071cc src/main.c -F json

# Batch multiple file reads in one process
busybox peek --request batch.json -F json
```

### `replace` & `writefile` — optimistic-concurrency atomic edits
```sh
# Guarded single edit: verified under flock against whole-file sha256 prefix, atomic rename
busybox replace src/main.c \
  --sha256 sha256:e55428b071cc \
  --old 'timeout = 10;' \
  --new 'timeout = 30;' \
  --expect 1 -F json

# Regex replacement with capture groups (\1..\9 or $1..$9) across all matches
busybox replace src/main.c -r --all --old 'log_err\(([^)]+)\)' --new 'log_warn($1)' --dry-run

# Multi-file transactional batch (preflight ALL files before committing ANY)
busybox replace --request - -F json <<'EOF'
{
  "files": [
    {"path": "a.c", "sha256": "e55428b0", "edits": [{"old": "FOO", "new": "BAR", "expect": 1}]},
    {"path": "b.c", "edits": [{"old": "FOO", "new": "BAR", "all": true}]}
  ]
}
EOF

# Atomic file creation/overwrite with optional sha256 precondition
busybox writefile config/app.json --mode 0644 --from-stdin < new-config.json
```

### `checkpoint`, `snapshot`, `patchapply`, `patchcheck`, `diffstat`
```sh
# Rollback point in any workspace (even outside git)
busybox checkpoint save src/main.c src/util.c
busybox checkpoint diff src/main.c
busybox checkpoint restore src/main.c --dry-run
busybox checkpoint restore src/main.c

# Tree content snapshot & diff
busybox snapshot src/ > before.snap
busybox snapshot --diff before.snap after.snap

# Patch verification, dry-run/apply, and summary stats
busybox patchcheck -d patches
busybox patchapply --dry-run fix.patch
busybox diffstat fix.patch
```

---

## 4. Structural Code Intelligence & Search

Built on **tree-sitter 0.25.3** (14 languages: `c`, `cpp`, `python`, `javascript`, `typescript`, `tsx`, `go`, `rust`, `bash`, `java`, `json`, `yaml`, `html`, `css`), **SQLite 3.49.1 FTS5**, and **PCRE2 10.45**:

```sh
# Supported tree-sitter languages & file extensions
busybox ast langs

# Symbol outline with line numbers, kinds, byte offsets, and whole-file sha256
busybox outline src/coreutils/run.c

# Extract exact symbol source (preserves indentation, decorators, export/const, Class.method)
busybox ast def src/coreutils/run.c pump
busybox ast def app.py Server.handle_request

# Run a tree-sitter S-expression query
busybox ast query '(function_definition declarator: (function_declarator declarator: (identifier) @fn))' src/coreutils/true.c

# Symbol-level diff between two revisions of a file
busybox ast diff old_run.c new_run.c

# Incremental SQLite FTS5 + tree-sitter repository index
busybox index -d .idx.db build src/
busybox index -d .idx.db sym run_main
busybox index -d .idx.db search "posix_spawn"
busybox index -d .idx.db stats

# Fast recursive search (respects .gitignore, supports PCRE2 -P) & LOC stats
busybox search -P 'posix_spawn[p]?\(' src/
busybox files --ext c,h src/
busybox codestat src/
```

---

## 5. Structured Data, Formats, TLS & Compression

```sh
# JSON: query, validate, mutate, or flatten to greppable gron paths
busybox json -f package.json -g .dependencies
busybox json -f package.json --gron | busybox grep react
busybox json -f package.json --set .version --value '"1.2.3"'

# YAML (libyaml 0.2.5), TOML, XML/HTML (CSS selectors), dotenv, CSV
busybox yaml -f config.yml -g .server.port
busybox toml -f Cargo.toml -g .package.version
busybox xml -f page.html --html -s 'a.nav' --attr href
busybox dotenv -f .env -g DATABASE_URL
busybox csv -f data.csv --cols 1,3 --format json

# SemVer 2.0.0 & developer encodings (URL, base64url, JWT inspect, HMAC)
busybox semver satisfies 0.9.0 '>=0.8.0 <1.0.0'
busybox semver sort 0.10.0 0.9.0 0.8.2
busybox codec url-parse 'https://example.com:8443/v1/items?k=1'
busybox codec jwt "$TOKEN"

# Verified HTTPS & X.509 certificate inspection (Mbed TLS 3.6.3 LTS)
busybox http -X GET -H 'Accept: application/json' -T 10 -B 65536 https://api.example.com/status
busybox cert inspect example.com:443
busybox cert verify example.com:443

# Native zstd 1.5.7 & Zip creation/extraction
busybox zstd -q -k big.log
busybox tar --zstd -cf archive.tar.zst src/
busybox zip -r bundle.zip dist/
```

---

## 6. Embedded Lua 5.4.7 & Persistent `--server` Mode

`busybox lua` embeds **Lua 5.4.7** plus **12 native C `bb.*` helpers** (and `bb.null`) so multi-stage workflows (glob → read → parse JSON/PCRE2/tree-sitter/SQLite → transform → atomic write) run in a single ~5–10 ms process:

| `bb.*` Helper | Purpose |
|---|---|
| `bb.glob(pattern)` | Glob files matching pattern |
| `bb.readfile(path)` | Read whole file as string (or `nil, err`) |
| `bb.writefile(path, data)` | Atomic temp+rename write |
| `bb.sha256(str)` | Hardware-accelerated SHA-256 hex digest (ARMv8 NEON on arm64) |
| `bb.json_decode(str [, opts])` | Fast C JSON parser (preserves `bb.null` in arrays) |
| `bb.json_encode(val)` | Fast C JSON serializer |
| `bb.pcre_match(pattern, str)` | PCRE2 10.45 match + captures |
| `bb.pcre_gsub(pattern, str, repl)` | PCRE2 10.45 global substitution |
| `bb.sqlite_query(db, sql [, params])` | Execute SQLite 3.49.1 query (JSON1 + FTS5) |
| `bb.treesitter_sexp(lang, src)` | Parse source to tree-sitter S-expression (reuses cached `TSParser`) |
| `bb.zstd_compress(str [, level])` | Zstd 1.5.7 compress bytes |
| `bb.zstd_decompress(str)` | Zstd 1.5.7 decompress bytes |

### One-shot Lua example
```sh
busybox lua -e '
  local files = bb.glob("patches/*.patch")
  print(bb.json_encode({count = #files, first = files[1]}))
'
```

### Persistent NDJSON coprocess (`busybox lua --server`)
For hosts or MCP plugins that invoke Lua repeatedly, `busybox lua --server` reads one JSON request per line on stdin and emits one JSON response per line on stdout (~**35 µs p50** per request on Apple Silicon, >28,000 req/s):

- Each request runs in a fresh `_ENV` inheriting `_G` read-only (globals never leak between requests).
- `print(...)` output is captured into `"stdout"` instead of corrupting the NDJSON stream.
- Optional `"cwd"` temporarily switches directory and restores via `fchdir()` after the request.
- Errors and cyclic-table JSON encoding failures return `"ok":false,"error":...` without crashing the server.

```sh
printf '%s\n' \
  '{"id":1,"code":"print(\"hi\"); return {hash=bb.sha256(\"abc\")}"}' \
  '{"id":2,"code":"return bb.readfile(\"VERSION\")","cwd":"/path/to/repo"}' \
| busybox lua --server
```

---

## 7. Embedded SQLite 3.49.1

```sh
# Query JSON1 / FTS5 / CSV directly from a single static binary
busybox sqlite :memory: "SELECT json_extract('{\"v\":\"0.9.0\"}', '$.v');"
busybox sqlite -F json app.db "SELECT id, name FROM users LIMIT 10;"
```

On Docker VirtioFS / FUSE bind mounts, `busybox-static` automatically detects `FUSE_SUPER_MAGIC` / `V9FS_MAGIC` (`bb_is_fuse_path()`) and avoids WAL/mmap stalls.
