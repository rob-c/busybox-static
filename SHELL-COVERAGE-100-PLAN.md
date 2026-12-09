# Plan: Reach 100% Test Code Coverage — Phase 1: BusyBox Shell Component

> **Targets & Policy (Phase 1 — Shell Component: `src/shell/*` + `src/libbb/lineedit.c`):**
> - **Hard Gate:** `≥ 95.0%` line coverage (enforced via `--fail-under 95` on both host `darwin-arm64` and Docker `linux-arm64`).
> - **Stretch Target:** **100.0% reachable line coverage** (and pushing branch/region/function coverage as close to 100% as possible), with every uncovered line explicitly accounted for in a machine-verified exclusions ledger.
> - **Fault Injection Allowed:** Use a coverage-only syscall fault-injection interposer (`scripts/coverage-fault-hook.c`, linked only when `COVERAGE=1`, zero edits to `src/`) to test `fork`/`pipe`/`dup`/`ioctl`/`open`/`read`/`tcgetattr` error handlers deterministically.
> - **Platform-Specific Code Policy:** Ignore other-platform / platform-dead branches in the **100% claim** per target, **AND** run coverage on **both** host (`darwin-arm64`) and Docker (`linux-arm64`) so every Darwin-specific and Linux-specific path is genuinely executed and verified on its native OS.
> - **Zero Production Compromises:** Never edit upstream `src/` just to game coverage. Any real bug found while writing tests gets a proper numbered patch + `tests/patch-reconstruct.sh` + `busybox patchcheck -d patches` verification.

---

## 1. Ground Truth & Live Baseline (`darwin-arm64-cov`)

Measured directly against `build/darwin-arm64-cov/busybox_unstripped` using `xcrun llvm-cov report` across the existing local shell suites (`tests/cov-shell-builtins.sh`, `tests/cov-shell-lineedit.sh`, `tests/ash-nofork.sh` — before adding upstream `ash_test` / `hush_test`):

| File | Functions | Exec Lines | Missed Lines | Line % | Branch % | Notes |
|---|---:|---:|---:|---:|---:|---|
| `src/shell/ash.c` | 326 | 8,854 | 2,426 | 72.60% | 59.49% | Primary `/bin/sh`; includes custom patches 0004, 0046, 0055 |
| `src/shell/hush.c` | 229 | 6,541 | 2,048 | 68.69% | 56.25% | Secondary shell; includes patch 0055 NOFORK guard |
| `src/libbb/lineedit.c` | 51 | 1,503 | 1,355 | **9.85%** | **6.67%** | Interactive editing/history/tab-completion (bypassed in current PTY harness!) |
| `src/shell/math.c` | 9 | 481 | 197 | 59.04% | 45.16% | `$((...))` arithmetic evaluator shared by `ash` and `hush` |
| `src/shell/shell_common.c` | 4 | 331 | 172 | 48.04% | 37.04% | `varcmp`, `shell_builtin_read`, `shell_builtin_ulimit` |
| `src/shell/match.c` (+ `match.h`) | 2 | 55 | 16 | 70.91% | 46.88% | `${var#pat}` / `${var%pat}` scanner (`hush`) |
| `src/shell/cttyhack.c` | 1 | 37 | 37 | **0.00%** | **0.00%** | Controlling-TTY helper (Darwin fallback in patch 0021; Linux sysfs/VT `#ifdef __linux__`) |
| `src/shell/random.c` | 1 | 25 | 25 | **0.00%** | **0.00%** | `$RANDOM` PRNG (`next_random`) |
| `ash_ptr_hack.c`, `*.h` | 0 | 0 | 0 | — | — | Data-only / declarations |
| **Total Shell Component** | **623** | **17,827** | **6,276** | **64.79%** | **52.54%** | **18,197 regions, 9,037 branches** |

Upstream BusyBox already ships **784 shell test scripts** in `src/shell/ash_test/` (375) and `src/shell/hush_test/` (409) plus `src/testsuite/ash.tests`. Wiring these into the fast shell runner in Wave 0 will immediately raise baseline coverage across `ash.c`, `hush.c`, and `math.c` before writing a single new test.

---

## 2. Three Instrumentation & Harness Blind Spots to Fix First

1. **`libbb/lineedit.c` is silently bypassed under `busybox run -Y` (43 of 51 functions at 0.00%)**
   - `src/libbb/lineedit.c:2499` checks `if (n != 0 || (initial_settings.c_lflag & (ECHO|ICANON)) == ICANON)` and immediately bails out to plain `fgets()`, skipping the entire line editor.
   - `tests/cov-shell-lineedit.sh` runs `ash -i` under `busybox run -Y`, which leaves the PTY slave without `ECHO` set. All 13 interactive tests reported `80 passed`, yet `lineedit_read_key`, `input_tab`, `reverse_i_search`, `remember_in_history`, `load_history`, `save_history`, `win_changed`, `ash_command_name`, and `hush_command_name` all executed **0 times**.
   - **Fix:** Drive interactive PTY tests through a fast, deterministic stdlib Python PTY driver (`tests/helpers/pty_driver.py` using `pty.openpty()` with default `ECHO|ICANON` termios + `TIOCSWINSZ` resize support + prompt-marker synchronization instead of fixed `sleep` delays).

2. **Forked children calling `execve()` drop their coverage counters (`ash.c:shellexec` is 0.00%)**
   - Code running exclusively between `fork()` and a successful `execve()` (`forkchild()`, `shellexec()`, `tryexec()`, child-side redirections/pgrp setup, `pseudo_exec_argv()`) never reaches `_exit()`, so LLVM's profile buffer is discarded on image replacement unless flushed first or using `%c` continuous mode.
   - In addition, `scripts/coverage-exit-hook.c` replaces `vfork()` with `fork()`, yet still sets `in_vfork_child = 1` and skips `__llvm_profile_write_file()` in `_exit()` — needlessly dropping `vfork`-child failure paths even though `fork()` gives the child an independent address space.
   - **Fix:** Update `scripts/coverage-exit-hook.c` to (a) interpose `execve()` and flush `__llvm_profile_write_file()` before invoking the real `execve`, and (b) allow `vfork`→`fork` children to write their own `%p` `.profraw` cleanly (suppressing duplicate-write stderr noise).

3. **Stale coverage binary & missing fast shell-only feedback loop**
   - `build/darwin-arm64-cov/busybox_unstripped` predates patch `0055-ash-self-exec-nofork.patch`.
   - Full `./scripts/coverage.sh --all` takes ~30 minutes. Reaching 95–100% on `shell/` needs a **<60s shell-only coverage loop** (`scripts/coverage-shell.sh`) plus a Docker counterpart (`scripts/coverage-shell-docker.sh`) for `linux-arm64`.

---

## 3. Coverage Accounting & Exclusion Taxonomy

In an `-O0` LLVM coverage build of BusyBox C source, raw `llvm-cov` counts lines that cannot execute in a single target/config build. Every uncovered line is classified into one of six buckets:

```mermaid
flowchart LR
  U["Uncovered Line in llvm-cov"] --> A{"Reachable via normal/PTY/limit tests?"}
  A -->|Yes| T["1. TESTABLE / LIMIT-ENV<br/>Write deterministic shell/PTY test<br/>Target: 0 remaining"]
  A -->|No| B{"Syscall/OS error<br/>(fork/pipe/dup/ioctl/tcgetattr)?"}
  B -->|Yes| F["2. FAULT-INJECT<br/>scripts/coverage-fault-hook.c<br/>Target: 0 remaining"]
  B -->|No| C{"Platform-specific?<br/>(#ifdef / Darwin vs Linux dead branch)"}
  C -->|Yes| P["3. PLATFORM-SPECIFIC<br/>Ignored in single-OS 100% claim;<br/>tested on BOTH host & Docker"]
  C -->|No| D{"Compile-time constant false?<br/>if (ENABLE_FOO == 0) / sizeof()"}
  D -->|Yes| CD["4. COMPILE-DEAD<br/>Auto-audited ledger entry"]
  D -->|No| X["5. PROVEN-DEAD<br/>Exclusions JSON (or remove if in our patch)"]
```

Concrete examples already identified in `src/shell/` + `src/libbb/lineedit.c`:
- **Platform-specific (ignored in per-OS 100% claim, tested on BOTH host & Docker):**
  - `src/shell/cttyhack.c:119-150` (`#ifdef __linux__` sysfs `/sys/class/tty/console/active` + `VT_GETSTATE`), `160-164` (`__APPLE__` `/dev/hvc0` vs Linux `console[0] = '\0'`), and `170-171` (`if (!console[0])` — dead on Darwin, live on Linux).
  - `src/shell/ash.c:init_self_id()` (`_NSGetExecutablePath` on Darwin vs `/proc/self/exe` on Linux).
  - `src/shell/shell_common.c` Linux-only `RLIMIT_*` entries (`RLIMIT_NICE`, `RLIMIT_SIGPENDING`, `RLIMIT_MSGQUEUE`, `RLIMIT_RTPRIO`, `RLIMIT_LOCKS`).
  - `src/shell/ash.c` / `hush.c` POSIX signal/termios/pty nuances that differ between macOS and Linux.
- **Compile-dead under `-O0`:** 27 disabled `ENABLE_*` constants referenced in C `if (ENABLE_...)` expressions (e.g., `!ENABLE_FEATURE_SH_READ_FRAC` at `shell_common.c:96`, `ENABLE_FEATURE_SH_STANDALONE`, `ENABLE_FEATURE_EDITING_VI`, `ENABLE_UNICODE_WIDE_WCHARS`, `ENABLE_LOCALE_SUPPORT`, `ENABLE_ASH_SLEEP`, `ENABLE_HUSH_MEMLEAK`), plus 32-bit `sizeof(rlim_t) == sizeof(int)` at `shell_common.c:696`.
- **Mathematically unreachable / defensive:**
  - `src/shell/ash.c:15894-15901` (our own patch 0004): redundant `--brief` validation right after lines 15873–15881 only ever assign `"stdout"`, `"stderr"`, or `"both"` — clean up in patch 0004.
  - `src/shell/ash.c:15732-15735`: `find_applet_by_name("run") < 0` (always present when `CONFIG_RUN=y`).
  - `src/shell/random.c:113-114`: `if (rnd->xs64_y == 0 && rnd->xs64_x <= 2) goto again;` ($2/2^{64}$ state skip — verify algebraically whether any 32-bit `RANDOM=seed` reaches it; if not, log as proven-dead).
  - Upstream `default: /* impossible */`, `abort()`, and OOM guards.

Every excluded line lives in a machine-verified ledger `tests/cov-shell-exclusions.json` (with `file`, `lines`, `function`, `category`, `platform`, `reason`). `scripts/coverage-shell.sh` reports **both**:
1. **Raw `llvm-cov` coverage** (lines, regions, functions, branches) — gated at `--fail-under 95` (adjustable; start ratcheting upward as waves land).
2. **Adjusted reachable coverage** (excluding verified `[PLATFORM-SPECIFIC]`, `[COMPILE-DEAD]`, and `[PROVEN-DEAD]` lines) — targeting **100.00%**.

---

## 4. Phase 1 Execution Plan: Shell Component (Waves 0–6)

### Wave 0 — Coverage Workbench, Hook Fixes & Clean Dual-Platform Baseline
1. **Rebuild instrumented Darwin binary:** `COVERAGE=1 ./build.sh darwin-arm64` (includes patch 0055).
2. **Upgrade `scripts/coverage-exit-hook.c`:**
   - Interpose `execve()` to call `__llvm_profile_write_file()` before forwarding to the real syscall (using `dlsym(RTLD_NEXT, "execve")` on Darwin/glibc or raw syscall / `__execve` on musl), capturing `shellexec()` / `forkchild()` / `pseudo_exec_argv()`.
   - Remove the `in_vfork_child` skip (since `vfork()` is already interposed as `fork()`, the child has its own memory and `%p` profile file).
   - Guard against double-flushing in the same process so stderr stays clean.
3. **Create `scripts/coverage-shell.sh`:**
   - Usage: `./scripts/coverage-shell.sh [--rebuild] [--fail-under 95] [--exclusions tests/cov-shell-exclusions.json]`
   - Runs all shell suites (`tests/cov-shell-*.sh`, `tests/cov-ash-*.sh`, `tests/cov-hush-*.sh`, `tests/ash-nofork.sh`, `tests/bugfix-0.8.*.sh`) plus upstream `src/shell/ash_test/`, `src/shell/hush_test/`, and `src/testsuite/ash.tests` in a scratch dir.
   - Reports per-file line/region/function/branch coverage for `src/shell/*` + `src/libbb/lineedit.c`, prints top missed functions, and computes both raw % and exclusion-adjusted % (failing if below `--fail-under`, default `95`).
4. **Create `scripts/shell-uncovered.py` (or `busybox lua` script):**
   - Reads `coverage.json` + `llvm-cov show` for `src/shell/*` + `src/libbb/lineedit.c`.
   - Lists every 0-hit line cluster grouped by function, auto-annotating `if (ENABLE_* == 0)`, `sizeof()`, and `#ifdef` platform blocks so we have the exact reachable denominator from Day 1.
5. **Prepare Docker `linux-arm64` coverage support (`scripts/coverage-shell-docker.sh`):**
   - Builds an instrumented `linux-arm64` coverage binary (either via `COVERAGE=1 ./build.sh linux-arm64` if `zig cc` links `libclang_rt.profile` cleanly, or via `clang` inside the `linux/arm64` container so `llvm-profdata` and `llvm-cov` versions match seamlessly).
   - Runs the exact same shell test suites + upstream `ash_test`/`hush_test` inside the `linux/arm64` Docker container (following `scripts/bench-docker-guest.sh` conventions for `docker info` check and local image detection) and outputs `build/linux-arm64-cov/shell-coverage-report.txt`.
6. **Record Wave 0 baseline** on both host (`darwin-arm64`) and Docker (`linux-arm64`).

---

### Wave 1 — Small Shell Modules to 100% (929 Executable Lines)
Create `tests/cov-shell-core-libs.sh` targeting 100% reachable coverage across all five small modules:
1. **`src/shell/random.c` (25 lines):** unseeded `$RANDOM` init (`UNINITED_RANDOM_T`), seeded `RANDOM=0` / `RANDOM=42`, `unset RANDOM`, multi-step reads hitting both `galois_LFSR < 0` and `>= 0` branches; algebraically check `xs64_y == 0 && xs64_x <= 2` reachability.
2. **`src/shell/match.c` + `match.h` (55 lines):** via `hush` `${v#pat}`, `${v##pat}`, `${v%pat}`, `${v%%pat}` — match, no-match, empty string/pattern, early-exit Case 1 (`*zy` on `%`/`%%`), early-exit Case 2 (`qz*` on `#`/`##`), escaped `\*` and `\\*` back-scan loop.
3. **`src/shell/cttyhack.c` (37 lines):**
   - **Host (Darwin) & Docker (Linux):**
     - Inside PTY (`open("/dev/tty")` succeeds): bare `cttyhack` (prints `/dev/tty`), `cttyhack true` (`dup2` 0/1/2, `close(fd)`, `TIOCSCTTY`, exec), `cttyhack /no/such/cmd` (`BB_EXECVP_or_die`).
     - Detached via `setsid` (no ctty → `open("/dev/tty")` fails): bare `cttyhack` (prints `/dev/hvc0` on Darwin; fails or prints active console on Linux), `cttyhack true` (warns on unwritable/missing console and execs `true`).
   - **Docker (Linux-specific):** exercises `#ifdef __linux__` sysfs `/sys/class/tty/console/active` read (including multi-console space-separated handling when present), `VT_GETSTATE` ioctl, and `console[0] == '\0'` exit failure path.
4. **`src/shell/math.c` (481 lines):** full arithmetic matrix in both `ash` and `hush`:
   - Every operator & precedence level: `||`, `&&`, `|`, `^`, `&`, `==`, `!=`, `<`, `<=`, `>`, `>=`, `<<`, `>>`, `+`, `-`, `*`, `/`, `%`, `**` (0, negative, positive, overflow), unary `+`/`-`/`~`/`!`, prefix & postfix `++`/`--`, ternary `?:` (nested, short-circuit, missing `:`, missing `?`), comma `,`, all 11 compound assignments (`=`, `+=`, `-=`, `*=`, `/=`, `%=`, `<<=`, `>>=`, `&=`, `^=`, `|=`).
   - Number bases: decimal, octal `077`, hex `0x1f`/`0XFF`, arbitrary `base#digits` (bases 2, 10, 16, 36, 62, 64 with `a-z`, `A-Z`, `@`, `_`; invalid base `<2`/`>64`, invalid digit, overflow).
   - Variables & error paths: recursive variable indirection (`a=b; b=5; $((a))`), unset/empty vars, invalid identifier, `isalnum_` boundaries, division/modulo by `0`, `INT64_MIN / -1` and `INT64_MIN % -1`, unbalanced parens, non-lvalue assignment (`1=2`, `++1`), trailing garbage, empty expression.
5. **`src/shell/shell_common.c` (331 lines):**
   - `varcmp`: equal, prefix-with-`=`, mismatch, empty.
   - `shell_builtin_read`: bad var name, `-n` (valid, `0`, negative/non-numeric, EOF before `n`, backslash with `-n`), `-t` (`0` ready vs empty pipe, integer, fractional `0.05` / `0.123456`, invalid `"abc"` / `"1.x"`, huge value clamp `UINT_MAX/2048`, timeout expiry), `-u FD` (valid, invalid, closed fd), `-p PROMPT` (PTY vs pipe), `-s` silent (PTY termios save/restore), `-d DELIM`, embedded NUL byte skipping, `-r` vs backslash continuation/escaping, no var (`REPLY`), multi-var IFS splitting (leading/trailing whitespace IFS, non-whitespace IFS `X:Y:`, `X:Y:Z:`, `X:Y  : `, extra vars cleared to `""`, lines >256 bytes triggering `xrealloc`), signal `EINTR` interrupting blocked `read`.
   - `shell_builtin_ulimit`: bare `ulimit`, `-a`, `-H`, `-S`, `-HS`, multi-option verbose (`-f -n`), implicit `-f` (`ulimit 1024`), attached vs separate arg (`-n256` vs `-n 256`), `"unlimited"`, invalid number, unknown opt `-z`, `setrlimit` failure (raising hard limit → `EPERM`), every compiled `RLIMIT_*` flag on Darwin (`-c -d -f -l -m -n -s -t -u -v`) and Linux (`-e -i -q -r -x`).

---

### Wave 2 — Unlock & Exhaust `src/libbb/lineedit.c` (1,503 Executable Lines)
Build `tests/helpers/pty_driver.py` (stdlib Python PTY harness with `ECHO|ICANON` intact, `TIOCSWINSZ`, raw byte injection, and prompt-marker synchronization — runs 50+ interactive cases in ~5s) and `tests/cov-shell-lineedit-full.sh` driving both `ash -i` and `hush -i`:
- **Line editing primitives:** typing, mid-line insert, `Ctrl-A`/`Home`, `Ctrl-E`/`End`, `Ctrl-B`/`Left`, `Ctrl-F`/`Right`, `Alt-B`/`Ctrl-Left`, `Alt-F`/`Ctrl-Right` (`ctrl_left`, `ctrl_right`, `BB_isspace`, `BB_ispunct`), `Backspace`/`Ctrl-H`, `Delete`/`Ctrl-D` (mid-line delete vs empty-line EOF), `Ctrl-K`, `Ctrl-U`, `Ctrl-W`, `Ctrl-L` redraw, `Ctrl-C` cancel line, `Ctrl-V` literal next char, unknown escape sequences, `beep()` at boundaries.
- **Line wrapping & resize:** narrow PTY (`20x10`), multi-row wrapped lines moving cursor across row boundaries (`input_backward`, `put_cur_glyph_and_inc_cursor`, `goto_new_line`), live `TIOCSWINSZ` + `SIGWINCH` (`win_changed`, `cmdedit_setwidth`).
- **History & persistence:** `Up`/`Ctrl-P`, `Down`/`Ctrl-N`, editing a recalled line (`save_command_ps_at_cur_history`), duplicate suppression, wraparound at small `HISTFILESIZE=5` (plus unset/0/huge/non-numeric for `size_from_HISTFILESIZE`), `HISTFILE` load (`load_history`), save (`save_history`), unwritable `HISTFILE`, `history` builtin (`show_history`).
- **Reverse incremental search (`reverse_i_search`):** `Ctrl-R`, incremental match, repeated `Ctrl-R` previous match, `Backspace` narrowing/widening, no-match beep, `Ctrl-G`/`ESC` abort restoring buffer, `Enter` accept, arrow key leaving search in-place.
- **Tab completion (`lineedit.c` ~450 lines + `ash_command_name` + `hush_command_name`):**
  - Command position: unique match, common prefix + beep, double-Tab `showfiles` multi-column display, builtins, aliases, functions, `$PATH` executables, relative `./` executable.
  - File/dir position: unique file, directory appending `/`, multiple matches, filenames with spaces/quotes/metacharacters (`is_special_char`, `quote_special_chars`), quoted prefix (`"foo` / `'foo`), mid-line completion (`remove_chunk`), nonexistent path.
  - Username completion: `~` + Tab, `~<prefix>` + Tab (`complete_username`), `~<user>/` + Tab (`username_path_completion`).
- **Fancy prompts, Unicode & fallback:**
  - `PS1` with `\u`, `\h`, `\H`, `\w` (inside `$HOME` → `~`, and outside `$HOME`), `\W`, `\$`, `\\`, `\n`, `\r`, `\e`, `\a`, `\033`, `\!`, `\[...\]` non-printing escapes (`parse_and_put_prompt`, `get_username_str`, `get_user_strings`, `get_homedir_or_NULL`).
  - UTF-8 multibyte chars (2/3/4-byte, invalid UTF-8 sequences, backspace/delete/cursor over multibyte via `load_string`, `save_string`, `adjust_width_and_validate_wc`, `BB_PUTCHAR`).
  - `TMOUT` expiry inside `read_line_input()` (`ash`), plus `stty -echo` triggering the `fgets()` fallback (`lineedit.c:2499`).

---

### Wave 3 — `src/shell/ash.c` to ≥95% Gate / 100% Reachable (8,854 Executable Lines)
Split into three focused, fast (<15s each) suites:
1. **`tests/cov-ash-custom.sh` (100% of our own patches 0004, 0046, 0055):**
   - `ash_strip_agent_opts`, `ash_dispatch_run`, `ash_brief_stream`: every long option (`--timestamps`, `--stamp-ns`, `--pty`, `--pty-raw`, `--pty-split`, `--pty-size`, `--format text|json|bad`, `--max-bytes`, `--capture-limit`, `--timeout`, `--brief` bare/stdout/stderr/both, `--brief-json`, `--`, `-c`, script path, missing command error). Clean up the dead `--brief` check at `ash.c:15894-15901` in patch 0004 if desired.
   - `resolve_self_nofork`, `init_self_id`, `stat_is_self`: cached self-id hit, slash-path self vs non-self, PATH symlink self vs non-self, `busybox <nofork>` vs `busybox <non-nofork>` vs `busybox --help` vs bare `busybox`, `rehash` invalidation after `cd`, redirection + temp env + EPIPE + `xfunc_die` recovery. (Both `_NSGetExecutablePath` on Darwin and `/proc/self/exe` on Linux!)
   - Patch 0046 heredoc `CTLESC`: all quoted/unquoted/indented heredoc forms containing `{a,b}`, `$x`, `\`, quotes.
2. **`tests/cov-ash-interactive-jobs.sh` (via `pty_driver.py`):**
   - `cmdtxt` (151 lines) & `cmdputs` (105 lines): background/stopped jobs containing pipelines, `&&`/`||`/`;`, subshells, `if`/`for`/`while`/`until`/`case`, `!`, functions, and every redirect type, displayed via `jobs`/`jobs -l`.
   - `getjob` (67 lines): `%`, `%%`, `%+`, `%-`, `%1`, `%prefix`, `%?substr`, unknown/ambiguous specs.
   - Job lifecycle: `Ctrl-Z` (`SIGTSTP`), `jobs -l/-p/-r/-s`, `bg`, `fg`, `kill %1`, `wait` (pid, `%job`, all, signaled child, nonexistent pid, `EINTR` with trap), `set -b` async notify, `set -m`/`+m`, exit-with-stopped-jobs warning + second `exit`.
   - Interactive env: `chkmail` (`MAIL`, `MAILPATH` with `?msg`, `MAILCHECK=0` + touched file), `TMOUT`, login shell (`argv[0]="-sh"`, `-l`, `ENV`, `~/.profile`), `command_not_found_handle`, `set -o ignoreeof`, `PS2`, `PS4` + `set -x`, all `ash_main` CLI flag combinations and invalid option errors.
3. **`tests/cov-ash-parser-expander-builtins.sh`:**
   - `brace_word` & `brace_find_group`: nested braces, `{1..5}`, `{5..1..2}`, `{01..04}`, `{a..e}`, `{e..a..2}`, escaped/quoted braces, malformed/unclosed braces, empty items `{,a,}`.
   - `expmeta` internal globbing: `*`, `?`, `[a-z]`, `[!0-9]`, `[:digit:]`, escaped chars, dotfiles, trailing `/`, nested dirs, unreadable dir (`chmod 000`), non-matching literal fallback.
   - `copynode` & `calcsize`: define and call functions containing every `union node` variant (`NCMD`, `NPIPE`, `NREDIR`, `NBACKGND`, `NSUBSHELL`, `NAND`, `NOR`, `NSEMI`, `NIF`, `NWHILE`, `NUNTIL`, `NFOR`, `NCASE`, `NCLIST`, `NDEFUN`, `NARG`, all redirect node types, `NNOT`).
   - `readtoken1` / `parse_command` / `simplecmd`: nested `$(...)` with `case` and comments, nested backticks, `$'...'` ANSI-C escapes (`\a\b\e\f\n\r\t\v\\\'\"\xHH\NNN\cX`), multiple heredocs per line, line continuations, recursive & trailing-space aliases, syntax error recovery paths.
   - `subevalvar` / `evalvar` / `varvalue` / `ifsbreakup` / `rmescapes` / `scanright`: every POSIX & bash parameter expansion form, negative substrings, `${v/#p/r}`, `${v/%p/r}`, `$*`/`$@` with custom/empty IFS, special params (`$#`, `$?`, `$-`, `$$`, `$!`, `$0`, `${10}`, `$LINENO`, `$PPID`, `$FUNCNAME`, `$PIPESTATUS`).
   - `openredirect` / `expredir` / `shellexec` / `find_command`: all redirect operators (`<`, `>`, `>|`, `>>`, `<>`, `<&`, `>&`, `&-`, `&>`, `&>>`, `<<<`), high fds (`>=10`), `noclobber`, `EBADF`/`EACCES`/`EISDIR`/`ENOENT`/`ENOEXEC` (script without `#!`), empty/dot `PATH`.
   - Every builtin's options & error paths (`getopts`, `cd`/`pwd`/`CDPATH`, `hash`, `type`, `command -p/-v/-V`, `export`/`readonly`/`local`, `unset -v/-f`, `trap`, `eval`, `exec`, `.`, `shift`, `return`/`break`/`continue`, `set -o/+o`, `umask -S`/symbolic/octal, `times`, `help`, `printf`, `echo`, `test`/`[`/`[[`, `let`, `kill`).

---

### Wave 4 — `src/shell/hush.c` to ≥95% Gate / 100% Reachable (6,541 Executable Lines)
Create two suites mirroring Wave 3:
1. **`tests/cov-hush-interactive-jobs.sh` (via `pty_driver.py`):**
   - `init_line_editing`, `show_prompt_and_get_stdin`, `setup_prompt_string`, `hush_command_name`, `reinit_unicode_for_hush`.
   - `builtin_fg_bg`, `parse_jobspec`, `remove_job_from_table`, `process_wait_result`, `builtin_jobs`, `builtin_wait`, `builtin_kill`, `check_and_run_traps` (trapped signals during wait, EXIT trap, subshell trap reset, ignored signals).
2. **`tests/cov-hush-parser-expander-builtins.sh`:**
   - Parser/lexer: `parse_stream`, `parse_dollar`, `parse_dollar_squote`, `parse_group`, `add_till_closing_bracket`, `add_till_double_quote`, `add_till_single_quote_dquoted`, `add_squirrel_closed`, `i_peek2`, `fetch_till_str`, `setup_heredoc`, `word_matches_alias`, `done_word`, `done_pipe`, `o_addqblock`, `encode_string`.
   - Expander: `expand_one_var`, `expand_vars_to_list`, `encode_then_append_var_plusminus`, `encode_then_expand_vararg`, `glob_brace`, `set_local_var`, `unset_func`.
   - Builtins & exec: `hush_main` all flags, `run_list`, `run_pipe`, `setup_redirects`, `xdup_CLOEXEC_and_close`, `pseudo_exec_argv`, `find_in_PATH`, `helper_export_local`, `builtin_exec`, `builtin_exit`, `builtin_trap`, `builtin_type`, `builtin_command`, `builtin_alias`/`unalias`, `builtin_source`, `builtin_unset`, `builtin_readonly`, `builtin_getopts`, `builtin_read`, `builtin_ulimit`, `builtin_umask`, `builtin_cd`, `builtin_pwd`, `builtin_set`, `builtin_shift`, `builtin_times`, `builtin_help`, `builtin_history`, `builtin_break`/`continue`/`return`, `builtin_eval`, `builtin_echo`/`printf`/`test`/`[`/`[[`.

---

### Wave 5 — Syscall Fault Injection, Tail-Closure & Dual-Platform (Host + Docker) Coverage
1. **Run `scripts/shell-uncovered.py`** after Waves 1–4 and close all remaining `[TESTABLE]` and `[LIMIT/ENV]` clusters in `tests/cov-shell-edge-cases.sh` (`ulimit -n` low-fd `EMFILE`, `EPIPE`, `chmod 000`, `ELOOP`, deep nesting, long identifiers/lines).
2. **Build coverage-only syscall fault-injection hook (`scripts/coverage-fault-hook.c`, linked only when `COVERAGE=1`):**
   - Controlled strictly by env vars (no-op unless set), e.g.:
     - `BB_FAULT_SYSCALL=pipe:1:EMFILE` (fail the 1st `pipe()` call with `EMFILE`)
     - `BB_FAULT_SYSCALL=fork:1:EAGAIN` (fail `fork()` with `EAGAIN`)
     - `BB_FAULT_SYSCALL=dup:1:EMFILE`, `dup2:1:EBADF`, `fcntl:1:EBADF`
     - `BB_FAULT_SYSCALL=open:2:EACCES`, `read:1:EIO`, `write:1:ENOSPC`
     - `BB_FAULT_SYSCALL=tcgetattr:1:ENOTTY`, `tcsetpgrp:1:EPERM`, `ioctl:1:ENOTTY`
     - `BB_FAULT_SYSCALL=setrlimit:1:EPERM`, `getrlimit:1:EINVAL`, `stat:1:EACCES`
   - Create `tests/cov-shell-fault-inject.sh` to deterministically drive kernel/syscall failure paths across `ash.c`, `hush.c`, `shell_common.c`, `cttyhack.c`, and `lineedit.c` with **zero changes to `src/`**.
3. **Dual-platform execution (Host Darwin + Docker Linux):**
   - Run `./scripts/coverage-shell.sh` on host (`darwin-arm64`) — covers Darwin-specific paths (`_NSGetExecutablePath`, Darwin `cttyhack`, Darwin `RLIMIT_*`, macOS PTY/termios).
   - Run `./scripts/coverage-shell-docker.sh` inside `linux/arm64` Docker container — covers Linux-specific paths (`/proc/self/exe`, Linux `cttyhack` sysfs/`VT_GETSTATE`/`!console[0]`, Linux `RLIMIT_NICE`/`RLIMIT_MSGQUEUE`/etc.).
   - Cross-check both reports so every `[PLATFORM-SPECIFIC]` exclusion on Darwin is proven covered on Linux (and vice versa).
4. **Finalize `tests/cov-shell-exclusions.json`:**
   - Every remaining uncovered line must be verified as `[PLATFORM-SPECIFIC]`, `[COMPILE-DEAD]`, or `[PROVEN-DEAD]`.

---

### Wave 6 — Gate Lock-In & Release Verification
1. **Verify hard 95% gate + 100% reachable target on BOTH platforms:**
   - Host: `./scripts/coverage-shell.sh --exclusions tests/cov-shell-exclusions.json --fail-under 95` (aiming for ≥95% raw and 100% reachable).
   - Docker: `./scripts/coverage-shell-docker.sh --exclusions tests/cov-shell-exclusions.json --fail-under 95`.
2. **Verify zero flakes, zero stray processes, and clean release builds:**
   - `./build.sh darwin-arm64` and `./build.sh linux-arm64`
   - `./test.sh dist/darwin-arm64/bin/busybox`
   - `./tests/pty.sh dist/darwin-arm64/bin/busybox`
   - `./tests/ash-nofork.sh dist/darwin-arm64/bin/busybox`
   - `./tests/patch-reconstruct.sh`
   - `./dist/darwin-arm64/bin/busybox patchcheck -d patches`
3. **Record final verified report** (Host Darwin + Docker Linux side-by-side table: Baseline → Post-Wave-0 → Final Raw % → Final Reachable %, lines/regions/functions/branches).

---

## 5. Phase 2 Blueprint — Scaling to 100% Across the Rest of BusyBox

Once the shell component clears the 95% gate / 100% reachable target and the shared infrastructure (`coverage-exit-hook.c`, `coverage-fault-hook.c`, `pty_driver.py`, `shell-uncovered.py` generalized to any component, exclusions ledger, and dual-platform Host + Docker runners) is proven, roll the exact same wave structure across the remaining directories in ROI order:

1. **Tier 1 Custom `busybox-static` Applets** (53 files, ~29.3k LOC) — our own code; 95% gate / 100% reachable target.
2. **`editors/`** (`vi.c`, `awk.c`, `sed.c`, `ed.c`, `diff.c`, `patch.c`) — reuse `pty_driver.py` to drive `vi.c` (5k LOC) cleanly.
3. **`miscutils/`** (`bc.c`, `less.c`, agent applets) — reuse `pty_driver.py` for `less.c` (2.2k LOC).
4. **`coreutils/` + `findutils/` + `archival/`** — flag/error matrices, fault injection, and synthetic archive fixtures (`.tar.*`, `.deb`, `.rpm`, `.cpio`, `.zip`).
5. **`libbb/`** — shared core routines (close remaining error paths via `coverage-fault-hook.c`).
6. **`networking/`** — loopback `httpd`/`wget`/`tls*`/`ssl_client`/`nc`/`ftpd`/`tftpd`/`inetd`/`telnetd` + fault-injected socket/TLS error paths.
7. **`util-linux/`, `procps/`, and remaining small directories** — synthetic disk/fs images (`fdisk`, `blkid`, `mkswap`), scoped child processes, and Docker Linux coverage for `/proc` & Linux-only applets.

---

## 6. Expected Deliverables (Phase 1)

1. `scripts/coverage-exit-hook.c` — updated with `execve()` profile flush + `vfork`→`fork` child flushing.
2. `scripts/coverage-fault-hook.c` — coverage-only env-gated syscall fault-injection interposer (`COVERAGE=1` only).
3. `scripts/coverage-shell.sh` & `scripts/coverage-shell-docker.sh` — fast dual-platform (host `darwin-arm64` + Docker `linux-arm64`) shell coverage runners with `--fail-under 95` gate and `--exclusions` reporting.
4. `scripts/shell-uncovered.py` — uncovered cluster analyzer & `ENABLE_*` / platform dead-code classifier.
5. `tests/helpers/pty_driver.py` — deterministic stdlib Python PTY driver (`ECHO|ICANON` intact, `TIOCSWINSZ`, marker sync).
6. Modular shell coverage suites:
   - `tests/cov-shell-core-libs.sh` (`random.c`, `match.c`, `cttyhack.c`, `math.c`, `shell_common.c`)
   - `tests/cov-shell-lineedit-full.sh` (`libbb/lineedit.c` via `ash -i` and `hush -i`)
   - `tests/cov-ash-custom.sh`, `tests/cov-ash-interactive-jobs.sh`, `tests/cov-ash-parser-expander-builtins.sh`
   - `tests/cov-hush-interactive-jobs.sh`, `tests/cov-hush-parser-expander-builtins.sh`
   - `tests/cov-shell-edge-cases.sh`, `tests/cov-shell-fault-inject.sh`
7. `tests/cov-shell-exclusions.json` — machine-verified ledger of `[PLATFORM-SPECIFIC]`, `[COMPILE-DEAD]`, and `[PROVEN-DEAD]` lines.
