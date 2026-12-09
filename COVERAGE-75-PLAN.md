# Plan for `pi`: Reach 75% Code Coverage in `busybox-static`

> **Target:** ≥ **75.0% overall line coverage** across the compiled `busybox-static` C binary (`src/`, excluding `vendor/`), and ≥ **90.0% line coverage** across the 53 custom `busybox-static` files, measured with LLVM source-based coverage (`xcrun llvm-profdata` + `xcrun llvm-cov`), with **zero test flakes**, **zero broken existing suites**, and a reproducible `scripts/coverage.sh` gate.

---

## 1. Ground Truth & Numbers (Measured on `darwin-arm64`)

- **Total compiled C surface (`build/darwin-arm64`, excluding `vendor/`):** **494 `.c` files / 215,950 lines**.
  - **Custom `busybox-static` files:** **53 files / 29,289 lines** (`coreutils/run.c` 4,643; `editors/replace.c` 1,963; `miscutils/brief.c` 1,309; `coreutils/peek.c` 1,119; `miscutils/outline.c` 1,050; `coreutils/toml.c` 928; `miscutils/ast.c` 891; `coreutils/json.c` 872; `miscutils/lua_applet.c` 845; `miscutils/job.c` 788; `networking/http.c` 764; `miscutils/sqlite_applet.c` 685; `miscutils/search.c` 599; `libbb/gnu_longopts.c` 593; `editors/patchapply.c` 586; `miscutils/waitfor.c` 578; `miscutils/codec.c` 555; `libbb/json_read.c` 529; `miscutils/xml_applet.c` 512; `miscutils/checkpoint.c` 499; `coreutils/yaml_applet.c` 494; `miscutils/index_applet.c` 469; `archival/zip.c` 461; `procps/procinfo.c` 447; `miscutils/dotenv.c` 444; `archival/zstd_applet.c` 424; `miscutils/files.c` 418; `procps/ports.c` 410; `miscutils/plan.c` 397; `miscutils/semver.c` 396; `miscutils/doctor.c` 387; `miscutils/csv.c` 329; `miscutils/snapshot.c` 324; `editors/writefile.c` 306; `miscutils/fswatch.c` 292; `miscutils/diffstat.c` 286; `libbb/gitignore.c` 282; `miscutils/check.c` 276; `miscutils/codestat.c` 265; `miscutils/why.c` 248; `miscutils/cert.c` 238; `miscutils/patchcheck.c` 225; `miscutils/file.c` 210; `util-linux/column.c` 200; `miscutils/bench.c` 153; `libbb/json_write.c` 126; `libbb/mntent.c` 119; `miscutils/mark.c` 69; plus 5 headers).
  - **Compiled lines by top-level directory:**
    - `networking/` (37 files, 34,591 lines)
    - `shell/` (8 files, 31,504 lines — `ash.c` 16,081 + `hush.c` 13,081)
    - `coreutils/` (89 files, 28,603 lines)
    - `miscutils/` (47 files, 27,286 lines — `bc.c` 7,599 + `less.c` 2,193 + agent applets)
    - `libbb/` (146 files, 25,736 lines — `lineedit.c` 3,093 + `hash_md5_sha.c` 1,963 + `appletlib.c` 1,570)
    - `archival/` (49 files, 17,051 lines)
    - `editors/` (10 files, 16,672 lines — `vi.c` 5,055 + `awk.c` 4,145 + `replace.c` 1,963 + `sed.c` 1,703)
    - `util-linux/` (60 files, 15,729 lines — `fdisk.c` 3,032 + `mount.c` 2,674)
    - `procps/` (19 files, 9,289 lines)
    - `findutils/` (3 files, 3,800 lines)
    - `runit/`, `loginutils/`, `debianutils/`, `printutils/`, `e2fsprogs/`, `console-tools/`, `init/`, `libpwdgrp/`, `klibc-utils/`, `sysklogd/` (27 files, 5,679 lines combined)
- **Existing tests already in repo:**
  - Local suites: `test.sh` + 28 scripts in `tests/*.sh`.
  - **Upstream BusyBox test suites already in `src/`:**
    - `src/testsuite/` (76 `*.tests` suites + `runtest`: `awk`, `bc`, `sed`, `grep`, `tar`, `gzip`, `bzip2`, `xz`, `cpio`, `unzip`, `diff`, `patch`, `find`, `xargs`, `sort`, `cut`, `uniq`, `tr`, `dc`, `ed`, `vi`, `printf`, `test`, `expr`, `dd`, `od`, `hexdump`, `xxd`, etc.)
    - `src/shell/ash_test/` (`run-all`)
    - `src/shell/hush_test/` (`run-all`)

---

## 2. Hard Rules for `pi`

1. **Match Clang and `llvm-cov` versions:** `build.sh` compiles Darwin with Apple `cc` (Apple LLVM 21). Always pair it with **`xcrun llvm-profdata`** and **`xcrun llvm-cov`** (NOT `/opt/homebrew/opt/llvm@22/bin/llvm-cov`, which can fail with profraw version mismatch against Apple Clang).
2. **Always point `llvm-cov` at `busybox_unstripped`:** BusyBox strips `busybox_unstripped` → `busybox`, which drops Mach-O `__LLVM_COV` / `__llvm_covmap` sections. For coverage runs, execute `build/darwin-arm64-cov/busybox_unstripped` (or copy it unstripped to `build/darwin-arm64-cov/bin/busybox` with applet symlinks) AND pass `--disable-dead-strip` (omit `-Wl,-dead_strip` when `COVERAGE=1`).
3. **Keep `vendor/` uninstrumented:** Do NOT pass `-fprofile-instr-generate` into `vendor/build-vendor.sh`. Keep `libbb_vendor.a` plain so coverage measures only `src/` and stays fast.
4. **Never break production code or patches:** Do not edit `src/` to game coverage. If a test uncovers a real bug in `src/`, stop and fix it properly (with a patch + `tests/patch-reconstruct.sh` check); otherwise **only add/update build/coverage scripts and `tests/cov-*.sh`**.
5. **No network dependency on external hosts:** All `http`, `wget`, `tls`, `httpd`, `nc`, `telnet`, `ftp`, `tftp`, `waitfor`, `ports`, `cert` tests MUST use local loopback (`127.0.0.1` ephemeral port `0`) Python/BusyBox servers and generated local test certificates in `$TMPDIR`.
6. **Clean up processes and temp dirs — NEVER broadcast system-wide signals:**
   - Every test script must use `mktemp -d` + `trap 'kill ...; rm -rf "$T"' EXIT`, and bound every potentially blocking command with `busybox run -T` or `timeout`.
   - **FORBIDDEN in tests:** `killall5` with any live signal (even `-0` calls `kill(-1, SIGSTOP)` on macOS, freezing/crashing the entire user desktop session!), `kill -1`, `renice -u $(id -un)`, or broad `killall`/`pkill` not scoped to `-P $$` or a nonexistent process name. Only test `killall5` via `--help` or invalid signal names (`-NOSUCHSIG`).
7. **Run long suites via `busybox_job`:** Full coverage runs take 2–5 minutes; run them as background jobs (`busybox_job`) rather than blocking foreground bash calls.

---

## 3. Wave-by-Wave Execution Plan

### Wave 0 — Build Coverage Infrastructure & Measure Baseline
**Goal:** Working `COVERAGE=1` build + `scripts/coverage.sh` + exact baseline JSON/table.

1. **Add `COVERAGE=1` support to `build.sh`:**
   - When `COVERAGE=1`:
     - Set `BUILD="$ROOT/build/${TARGET}-cov"` (isolated from normal `build/<target>` and `dist/<target>`).
     - Remove stale `src/include/usage.h` if untracked before building so out-of-tree usage headers are fresh.
     - Omit `-Wl,-dead_strip` on Darwin.
     - Append `-fprofile-instr-generate -fcoverage-mapping -O0 -g` to `EXTRA_CFLAGS_VAL` and `-fprofile-instr-generate` to `EXTRA_LDFLAGS_VAL`.
     - Do **not** overwrite `dist/$TARGET`; instead install the **unstripped** `busybox_unstripped` binary and applet symlink farm into `$BUILD/bin/busybox` (`cp "$BUILD/busybox_unstripped" "$BUILD/bin/busybox"` and link all applets from `"$BUILD/bin/busybox" --list`).
2. **Create `scripts/coverage.sh`:**
   - Usage: `./scripts/coverage.sh [--fast | --all] [--fail-under PCT] [--suite GLOB]`
   - Exports `LLVM_PROFILE_FILE="$PROFDIR/bb-%p-%m.profraw"` so every spawned BusyBox process (including nested children inside `run`, `job`, `sh`, `xargs`) writes its own profile cleanly without races.
   - Runs:
     1. `./test.sh "$COV_BB"`
     2. All local test suites in `tests/*.sh` (skipping `patch-reconstruct.sh`, `platform-diff.sh`, `leaks.sh` which either don't execute `$BB` heavily or conflict with `-O0`/profile runtime; keep a clear skip list with reasons).
     3. All new `tests/cov-*.sh` suites.
     4. Optional upstream runner script `scripts/run-upstream-tests.sh` (Wave 1).
   - Merges profiles:
     ```bash
     xcrun llvm-profdata merge -sparse "$PROFDIR"/*.profraw -o "$BUILD/merged.profdata"
     ```
   - Prints three clean summaries using `xcrun llvm-cov report` and `xcrun llvm-cov export`:
     1. **Overall summary** (total lines, covered lines, line %, region %, function %).
     2. **Tier 1 (53 custom files) summary** (computed from `llvm-cov export` JSON).
     3. **Top 30 files by missed lines** (the exact worklist for `pi` to attack next!).
   - Writes full report to `build/darwin-arm64-cov/coverage-report.txt` and JSON to `build/darwin-arm64-cov/coverage.json`.
   - Exits non-zero if `--fail-under PCT` is given and total line coverage is below `PCT`.
3. **Run Wave 0 baseline** and record the starting numbers in `build/darwin-arm64-cov/baseline.txt`.

---

### Wave 1 — Wire Up Upstream BusyBox Test Suites (Fastest +20–35% Jump!)
**Goal:** Harvest the massive existing upstream test suites in `src/testsuite/`, `src/shell/ash_test/`, and `src/shell/hush_test/` cleanly on Darwin without modifying upstream test files.

1. **Create `scripts/run-upstream-tests.sh`:**
   - Copies `src/testsuite`, `src/shell/ash_test`, and `src/shell/hush_test` into a temp scratch dir (so `src/` stays spotless!).
   - Prepends `$BUILD/bin` (the coverage symlink farm) to `PATH`, sets `bindir="$BUILD/bin"`, and sets `SKIP_KNOWN_BUGS=1`.
   - Runs each `.tests` file in `src/testsuite/` (filtering out Linux-only suites like `mount`, `losetup`, `modprobe`, `ip`, `ar` that cannot pass on Darwin, and logging per-suite pass/skip counts with a per-suite 60s timeout).
   - Runs `ash_test/run-all` and `hush_test/run-all` (using `$COV_BB sh` / `$COV_BB hush`) with per-subdir timeouts; skip or isolate any Linux-only `/proc` test cases in the temp copy.
   - Note: Even if an individual upstream test checks a Linux-specific errno string, every executed line still writes `.profraw` data! Log pass/fail counts clearly and keep a small Darwin skip list for tests that hang or require root.
2. **Re-run `scripts/coverage.sh`** and inspect the new **Top 30 files by missed lines**.
   - Expected jump: `ash.c` (16k LOC), `hush.c` (13k LOC), `bc.c` (7.6k LOC), `awk.c` (4.1k LOC), `sed.c` (1.7k LOC), `coreutils/`, `archival/`, `findutils/` should immediately jump dramatically!

---

### Wave 2 — Custom `busybox-static` Applets to ≥ 90% (53 files, 29,289 LOC)
**Goal:** Bring every custom `busybox-static` file to ≥ 85–95% line coverage (~+10–12% overall binary coverage on its own).

Create modular, fast, deterministic suites (`tests/cov-*.sh`), each taking `< 15s`:

1. **`tests/cov-run-log-job.sh`** (`coreutils/run.c` 4,643 LOC, `miscutils/job.c` 788 LOC):
   - `run`: `-T`, `-k`, `-W` (idle kill, CPU reset, streaming no-reset, reaped children), `-J`, `--jsonl-chunks` (partial line flush with `idle_ms`), `-B` (truncation head+tail, `-B 0`), `-C` (capture limit truncation), `-D`, `--run-dir`, `--ready-file`, `--ctl` FIFO (`stdin`, `stdin_raw <hex>`, `eof`, `sig TERM/INT/USR1`, `resize 80x24`, malformed commands), `-d/--cwd`, `-s/--shell`, `-i/--stdin`, `--no-stdin`, `-P/--pgid`, `-e/--env`, `-r/--prune` + `--prune-age`, `-q/--quiet`, `-t/--timestamps`, `--stamp us|ns|ms|compact`, `--compact-header`, `-b stdout|stderr|both`, `-j/--brief-json`, `-I/--error-ids`, `-x/--effects`, `-Y/--pty`, `--pty-raw`, `--pty-split`, `--pty-size`, `-F json|text`, `SPAWN_FAILED`, signal cancellation (`SIGTERM`/`SIGINT`), non-zero exits (0, 1, 2, 42, 126, 127, signal death).
   - `log`: `-l/--lines`, `-m/--match`, `-C/--context`, `-s stdout|stderr|timeline|both`, `--meta`, `--summary`, `--sample`, `--since`/`--until`, `--around-gap`, `--diff-timeline R1:R2`, `--follow` (with `--from-byte`, `--wait-for`, `--timeout`, `-s both`), `-B`, `-F json|text`, missing run/stream errors.
   - `job`: `start`, `status`, `list`, `stop`, `send`, `clean`; `--wait-for` (single + repeatable OR), `--wait-regex`, `--wait-s`, `--from-byte`, `--from-stderr-byte`, `-s/--shell`, `-d/--cwd`, `-T/--timeout`, `-F json|text`, early crash (`rc=1`), wait timeout (`rc=3`), invalid job IDs, missing subcommands.

2. **`tests/cov-edit-peek-brief.sh`** (`replace.c` 1,963; `brief.c` 1,309; `peek.c` 1,119; `patchapply.c` 586; `writefile.c` 306; `diffstat.c` 286):
   - `replace`: single literal, `--all` / `-x N` / `-x -1`, `-r/--regex` with `\1`–`\9` and `$1`–`$9`, `--old-file`/`--new-file`, `--lines A:B --with`/`--with-file`, `--delete-lines`, `--insert-before`/`--insert-after`, `--sha256` (full + 12-char prefix + `STALE_INPUT`), `--dry-run`, `--follow`, `--max-diff-bytes`, `-R` batch JSON (`edits`, `atomic:true`, `files:[...]` preflight rollback, invalid/empty schema `rc=2`), `NOT_FOUND` (CRLF vs LF, whitespace, multiline `first_diff_line`), `AMBIGUOUS_MATCH` (deduped `candidate_lines`), binary/missing/symlink refusals.
   - `peek`: `-l A:B`, `-l A:+N`, repeated `-l`, comma-separated `-l`, `-a/--around` with `-c N`, `-c B:A`, `-b/--before`, `-A/--after`, `-r/--regex`, `-F/--from-byte`, `-B/--max-bytes`, `-p` binary preview, `-R` JSON batch, `--format json|text`, out-of-range / binary / missing file errors.
   - `brief`: `-d`, `-s`, `-t N`, `-B N` & `-B 0`, `-R STR`, `-E/--regex`, `-o`/`-x`/`-k`, `--strip-ansi`, `--head-tail`, `-F json|text`, empty input, long lines, high repetition.
   - `patchapply` & `diffstat` & `writefile`: multi-file unified diffs, hunk offsets/fuzz, dry-run, reverse/conflict/corrupt patch errors, `diffstat --hunks`/`-F json`, `writefile` (`--from -`, `--must-not-exist`, `--sha256`, `--mkdir`, `--mode`, `--dry-run`, `--follow`, `ALREADY_EXISTS`, `STALE_INPUT`, symlink refusal).

3. **`tests/cov-code-ast-index.sh`** (`outline.c` 1,050; `ast.c` 891; `search.c` 599; `index_applet.c` 469; `files.c` 418; `gitignore.c` 282; `codestat.c` 265):
   - Exercise **every supported grammar** (C, C++, Python, JS, TS, TSX, Go, Rust, Bash, Java, JSON, YAML, HTML, CSS) through `outline`, `ast def` (including decorators, exports, Rust attrs, `Class.method`, `C++::sym` suffix, miss suggestions, JSON/text), `ast query`, `ast diff`, `ast dump`, `ast langs`, `index build/sym/search/stats` (incremental rebuild, delete, update), `codestat` (text/JSON, `.gitignore` rules including `#`, `!`, trailing `/`, anchored `/`, `**`), `files` (`--glob`, `--exclude`, `--type`, `--max-depth`, `--changed-since`, `--sha256`, `--after`, `-f json|ndjson`), `search` (literal, ERE, `-P` PCRE2, `-l/-c/-C`, `--glob`, `--max-matches`, `--max-bytes`, `--replace` with `$1`, binary skip, NDJSON).

4. **`tests/cov-data-formats.sh`** (`toml.c` 928; `json.c` 872; `json_read.c` 529; `json_write.c` 126; `xml_applet.c` 512; `yaml_applet.c` 494; `dotenv.c` 444; `csv.c` 329; `codec.c` 555; `semver.c` 396):
   - Cover parsing, querying, modifying (`--set`/`--delete`), format conversion (`--gron`/`--ungron`, JSON↔YAML↔TOML, XML/HTML5 CSS & XPath-lite selectors, CSV RFC 4180 quotes/newlines/headers/columns → NDJSON/TSV), `dotenv` (`get`/`set`/`list`/`export`/quoted/multiline/comments), `codec` (base64/base64url/hex/url/html/jwt-decode/jwt-verify HS256/RS256/ES256 + bad signatures/expired), `semver` (`parse`/`compare`/`sort`/`bump`/`satisfies` with prerelease/build metadata + invalid inputs), and malformed-input error paths for every parser.

5. **`tests/cov-embedded-net-sys.sh`** (`lua_applet.c` 845; `http.c` 764; `sqlite_applet.c` 685; `waitfor.c` 578; `zip.c` 461; `procinfo.c` 447; `zstd_applet.c` 424; `ports.c` 410; `fswatch.c` 292; `cert.c` 238):
   - `lua`: `-e`, `-l`, `-v`, script file, stdin `-`, `arg`, every `bb.*` function (`sha256`, `readfile`, `writefile`, `json_decode` incl. `bb.null`/opts, `json_encode`, `glob`, `pcre_match`, `pcre_gsub`, `zstd_compress`/`decompress`, `sqlite_query`, `treesitter_sexp`) plus error returns & syntax/runtime errors.
   - `sqlite`: inline SQL, file SQL, `--import TABLE=FILE` (CSV, TSV, JSON, NDJSON), output modes (table/csv/tsv/json/ndjson), JSON1 & FTS5 queries, invalid SQL errors.
   - `http` + `cert` + `waitfor` + `ports` + `procinfo` + `fswatch`: spin up a short-lived local Python `http.server` + TLS `ssl.wrap_socket` (using `openssl req -x509` self-signed cert in `$TMPDIR`) and local Unix socket server; exercise `http` GET/POST/PUT/HEAD/headers/redirects/HTTPS/TLS verify & failure/timeouts, `cert inspect`/`verify` (valid, expired, wrong host, PEM/DER, bad input), `waitfor` (`--file`, `--tcp`, `--unix`, `--http`, `--glob`, `--exec`, `--file-match --literal`, timeout `rc=3`, usage `rc=2`), `ports` (listening TCP/UDP, filter, JSON/text), `procinfo` (`--fds`, `--tree`, `--env`, JSON/text), `fswatch` (create/modify/delete events + `--once`/timeout), `zip` (`-r`, `-q`, `-j`, `-0`..`-9`), `zstd`/`unzstd`/`zstdcat` (levels, stdin/stdout, corrupt frame).

6. **`tests/cov-agent-utils.sh`** (`gnu_longopts.c` 593; `checkpoint.c` 499; `plan.c` 397; `doctor.c` 387; `snapshot.c` 324; `check.c` 276; `why.c` 248; `patchcheck.c` 225; `file.c` 210; `column.c` 200; `bench.c` 153; `mark.c` 69; `mntent.c` 119):
   - Cover every subcommand, long option, JSON/text output, and error path of all remaining custom applets (including `gnu_longopts` long-opt rewriting across representative applets, `checkpoint save/list/diff/restore` + `--dry-run` + symlink refusal, `plan add/next/done/list/status`, `snapshot` + `snapshot diff`, `file` magic bytes for ELF/Mach-O/PNG/JPEG/PDF/ZIP/gzip/bzip2/xz/zstd/UTF-8/binary, `check` stdin/file/failures, `why` enabled/disabled/absent/`-C`, `doctor --project`, `column -t -s`, `bench`, `mark`).

---

### Wave 3 — High-ROI Upstream Heavyweights (The Biggest Missed-Line Files)
**Goal:** Attack the top 15–20 largest upstream files ranked by `llvm-cov` missed lines until overall coverage crosses **65%**.

Use `xcrun llvm-cov report` after Wave 2 to pick the exact top missed-line files, typically:

1. **`tests/cov-editors-vi-awk-sed.sh`** (`vi.c` 5,055; `awk.c` 4,145; `sed.c` 1,703; `ed.c`; `diff.c`; `patch.c`):
   - Drive `vi` non-interactively via `busybox run --pty --ctl` (or `-c` commands + piped keystrokes: `i`, `a`, `o`, `dd`, `yy`, `p`, `u`, `/search`, `:s/a/b/g`, `:1,3d`, `:w`, `:q!`, visual/motion `hjklwb0$^G`, markers, registers, `:set` options) — `vi.c` alone is **5,055 lines** (~2.3% of the entire binary!).
   - Drive `less.c` (2,193 LOC) via `busybox run --pty --ctl` (paging `space`/`b`/`g`/`G`, `/pattern`, `n`/`N`, `-N`, `-S`, `-F`, `-E`, `q`).
   - Supplement `awk`, `sed`, `ed`, `diff`, `patch` for uncovered flags (`diff -u/-r/-N/-i/-w/-q`, `patch -p/-R/--dry-run`, `ed` commands, `awk` builtins/arrays/getline/printf).

2. **`tests/cov-shell-lineedit.sh`** (`ash.c` 16,081; `hush.c` 13,081; `lineedit.c` 3,093):
   - Target uncovered `ash`/`hush` builtins (`trap`, `getopts`, `ulimit`, `umask`, `times`, `type`, `command -v/-V`, `hash`, `alias`/`unalias`, `readonly`, `local`, `shift`, `eval`, `exec`, `set -o/-e/-u/-x/-f/-C`, `fc`/`history`, arithmetic `((...))`, `${var//pat/rep}`, `${var:off:len}`, brace expansion, job control under PTY).
   - Exercise `libbb/lineedit.c` (3,093 LOC) by running interactive `ash -i` inside `busybox run --pty --ctl` sending raw keystrokes (`stdin_raw` hex for Ctrl-A, Ctrl-E, Ctrl-K, Ctrl-U, Ctrl-W, Ctrl-R reverse search, Tab completion, Up/Down history, Left/Right, Delete, Backspace).

3. **`tests/cov-archival-coreutils.sh`** (`archival/` 17,051 LOC; `coreutils/` 28,603 LOC; `findutils/` 3,800 LOC):
   - `archival/`: `tar` (create/extract/list/gz/bz2/xz/zst/`-a`/exclude/strip-components/sparse/symlinks/hardlinks), `gzip`/`gunzip`/`zcat`, `bzip2`/`bunzip2`, `xz`/`unxz`/`lzma`, `lzop`/`unlzop`, `compress`/`uncompress`, `cpio` (`-o`/`-i`/`-p`/`-t`), `unzip` (`-l`/`-p`/`-o`/`-n`/`-d`/`-x`), `dpkg`/`dpkg-deb` (build minimal valid `.deb` = `ar` or pre-packed tiny fixture in test script with `debian-binary` + `control.tar.gz` + `data.tar.gz`), `rpm`/`rpm2cpio` (minimal header fixture).
   - `coreutils/`: sweep every uncovered flag across `ls` (`-laRhStXr1C`), `dd` (`bs`/`ibs`/`obs`/`skip`/`seek`/`conv=ucase,lcase,notrunc,sync,swab`/`status=progress`), `stty` (under PTY!), `stat`, `df`, `du`, `sort` (`-n/-r/-u/-k/-t/-V/-h/-M/-c/-m`), `date` (`-d`/`-f`/`-u`/`-I`/`+FMT`), `cut` (`-b/-c/-f/--complement/-s`), `tr` (`-d/-s/-c`, POSIX classes), `od`/`hexdump`/`xxd`, `split`, `csplit`, `fold`, `fmt`, `expand`/`unexpand`, `comm`, `join`, `paste`, `nl`, `shuf`, `tac`, `tsort`, `expr`, `test`/`[`, `printf`, `seq`, `uniq`, `wc`, `head`, `tail`, `tee`, `env`, `install`, `mktemp`, `realpath`, `readlink`, `chmod`, `chown`, `touch`, `ln`, `cp`, `mv`, `rm`, `mkdir`, `rmdir`, `base64`/`base32`, `cksum`/`md5sum`/`sha1sum`/`sha256sum`/`sha512sum`, `factor`, `paste`, `timeout`, `nproc`, `uname`, `id`, `whoami`, `groups`, `tty`, `yes`, `true`, `false`, `sleep`, `usleep`.
   - `findutils/`: `find` (all primaries `-name`, `-iname`, `-path`, `-regex`, `-type`, `-size`, `-mtime`, `-newer`, `-perm`, `-maxdepth`, `-mindepth`, `-prune`, `-exec ... {} \;`, `-exec ... {} +`, `-delete`, `-print0`, `-printf`), `grep`/`egrep`/`fgrep` (all context/invert/count/binary/recursive/include/exclude flags), `xargs` (`-0`, `-d`, `-n`, `-L`, `-I`, `-P`, `-r`, `-t`, `-s`).

---

### Wave 4 — Networking, Util-Linux & Procps (Push Past 75%!)
**Goal:** Cover the highest-LOC remaining directories (`networking/` 34.6k LOC, `util-linux/` 15.7k LOC, `procps/` 9.3k LOC) until overall line coverage comfortably exceeds **75.0%** (aim for **76–78%** for safety margin).

1. **`tests/cov-networking.sh`** (`networking/` 34,591 LOC):
   - **`httpd.c` (3,172 LOC):** Start `busybox httpd -f -p 127.0.0.1:$PORT -h "$DOCROOT" -c httpd.conf` in a subshell; test static GET/HEAD, directory listing, `index.html`, HTTP Basic Auth (`httpd.conf` `/:user:pass`), IP allow/deny, `Range:` byte requests, `If-Modified-Since` 304, custom MIME types, CGI script execution (`cgi-bin/test.sh` GET + POST), custom error pages (404/403/400), URL decoding, proxy/redirect rules (`P:`/`R:`), gzipped `.gz` pre-compressed serving.
   - **`wget.c` (1,701 LOC) + `tls*.c` (~7,085 LOC) + `ssl_client`:** Point `busybox wget` and `busybox ssl_client` at BOTH the local `busybox httpd` (HTTP: `-O`, `-q`, `-S`, `-c` resume, `--header`, `--post-data`, `-U`, redirects, 404/500) AND a local Python TLS 1.2/1.3 HTTPS server (`ssl.SSLContext` with RSA + ECDSA certs in `$TMPDIR`) — hitting `tls.c`, `tls_pstm.c`, `tls_sp_c32.c`, `tls_aes.c`, `tls_rsa.c`, `tls_fe.c` in one sweep!
   - **`nc`, `telnet`/`telnetd`, `ftpget`/`ftpput`, `tftp`/`tftpd`, `inetd`, `whois`, `ipcalc`, `pscan`, `nslookup`, `ifconfig`, `route`, `ip`, `ping`:** Localhost loopback client+server pairs (`nc -l` ↔ `nc`, `tftpd` ↔ `tftp`, `ftpd` ↔ `ftpget`/`ftpput`, `ipcalc` CIDR math, read-only `ifconfig`/`route`/`ip addr`/`ip route`/`ping -c 1 127.0.0.1`).

2. **`tests/cov-util-linux-procps.sh`** (`util-linux/` 15,729 LOC; `procps/` 9,289 LOC):
   - **`fdisk.c` (3,032 LOC):** Generate tiny sparse disk images (1 MiB in `$TMPDIR`) with valid MBR partition tables (primary + extended + GPT protective header) via Python, and run `busybox fdisk -l img` (exercises MBR, GPT, CHS/LBA parsing and listing!).
   - **`util-linux/`:** `cal`, `getopt` (short + GNU longopts + `-u`/`-q`/`-s`), `flock` (`-n`, `-s`, `-x`, `-w`, `-u`), `rev`, `more` (PTY), `script`/`scriptreplay` (PTY), `setsid`, `renice`, `hexdump`/`hd`, `fallocate`, `mkswap`/`blkid`/`fsck`/`mdev` (read-only probes on temp images where Darwin supports them), `mount` (no-arg table print), `chrt`/`ionice`/`taskset` (usage/help paths).
   - **`procps/`:** `top -b -n 1`, `ps` (all format columns `-o pid,ppid,user,comm,args,vsz,rss,stat`), `pgrep`/`pkill` (scoped with `-P $$` against own temp `sleep` child!), `pidof`, `pstree`, `mpstat`, `iostat`, `nmeter` (bounded with `timeout 1`), `uptime`, `watch -n 0.1` (bounded with `-T 1`), `kill` (against own temp `sleep` child only; `killall`/`killall5` via `--help`/nonexistent/invalid-signal error paths only — NEVER `killall5 -0`!), `lsof`, `pwdx`, `fuser`.

---

### Wave 5 — Gap-Filling Loop & Ratchet Verification
**Goal:** Close any remaining gap to **≥ 75.0% overall** (and **≥ 90.0% on Tier 1**), lock the floor, and verify clean non-coverage builds.

1. Run an iterative coverage-driven loop:
   ```bash
   ./scripts/coverage.sh --all
   # Inspect top 20 missed-line files from build/darwin-arm64-cov/coverage-report.txt
   xcrun llvm-cov show build/darwin-arm64-cov/busybox_unstripped \
     -instr-profile=build/darwin-arm64-cov/merged.profdata \
     --show-line-counts-or-regions src/<target_file>.c | rg '^\s*[0-9]+\|\s*0\|' | head -60
   ```
2. Add targeted tests for the highest-yield uncovered functions until:
   - **Overall line coverage ≥ 75.0%** (target **76%+** for buffer)
   - **Tier 1 (53 custom files) line coverage ≥ 90.0%**
3. Verify `./scripts/coverage.sh --all --fail-under 75` exits **0** cleanly on a fresh run (no leftover temp files or orphan processes).
4. Verify normal release builds and suites remain 100% green:
   - `./build.sh darwin-arm64`
   - `./test.sh dist/darwin-arm64/bin/busybox`
   - `./tests/patch-reconstruct.sh`
   - `./dist/darwin-arm64/bin/busybox patchcheck -d patches`

---

## 4. Deliverables Expected from `pi`

1. `build.sh` updated with `COVERAGE=1` mode (isolated `build/<target>-cov`, unstripped binary, uninstrumented `vendor/`, stale `src/include/usage.h` guard).
2. `scripts/coverage.sh` (orchestrates all suites, merges `.profraw` via `xcrun llvm-profdata`, prints overall + Tier 1 + top-missed tables, supports `--fail-under PCT`).
3. `scripts/run-upstream-tests.sh` (runs upstream `src/testsuite/`, `ash_test/`, `hush_test/` cleanly in a temp copy).
4. Modular test suites under `tests/`:
   - `tests/cov-run-log-job.sh`
   - `tests/cov-edit-peek-brief.sh`
   - `tests/cov-code-ast-index.sh`
   - `tests/cov-data-formats.sh`
   - `tests/cov-embedded-net-sys.sh`
   - `tests/cov-agent-utils.sh`
   - `tests/cov-editors-vi-awk-sed.sh`
   - `tests/cov-shell-lineedit.sh`
   - `tests/cov-archival-coreutils.sh`
   - `tests/cov-networking.sh`
   - `tests/cov-util-linux-procps.sh`
5. Final verified report showing:
   - Baseline % → Post-Wave-1 % → Final % (overall + Tier 1 + per-directory table).
   - Exact command and output of `./scripts/coverage.sh --all --fail-under 75` passing.
   - Confirmation that `git -C src status` has zero unintended source edits (or clean patch + `patch-reconstruct.sh` pass if any real bugs were fixed).
