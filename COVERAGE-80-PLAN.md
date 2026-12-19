# Plan: 80% line coverage for `busybox-static` (darwin-arm64 gate)

> **Target:** `./scripts/coverage.sh --all --fail-under 80` passes.
> **Measured 2026-12-09 (final):** **72.38%** (84,710 of 117,042 lines),
> regions 70.95%, functions 81.09%. The gate fails by **8,924 lines**.
>
> Baseline before this pass was 71.99% (84,258 lines) with the same `--all`
> suite set. This pass added **452 lines** with five new suites and a widened
> pty-driven suite. `tests/cov-editors-vi-ex.sh` is green on its own (40 checks)
> but failed inside the measured run (a `$d` in a test name expanded under
> `set -u`), so its ~30 lines are not in the 72.38%.

**Since that measurement (2026-12-15):** the tree grew again — SSH client/server, the
Windows and FreeBSD ports, `fetch`, `sniff`/`proxy`, `box`, and the incident-response kit
(`iperf`, `ndp`, `mdns`, `conntrack`, `dig +trace`), all in-tree. The 72.38% figure is a
point-in-time snapshot of a smaller binary; re-run `./scripts/coverage.sh --all` before
quoting a current number, and expect the denominator to have moved.

## 1. Where the lines are

Per-directory missed lines from the same report (117,042 total, 32,348 missed):

| directory | missed | note |
| --- | ---: | --- |
| `networking/` | ~9,100 | tls, httpd, telnetd, inetd, tftp, ftpd, wget, ip, netstat, ping |
| `shell/` | ~1,930 | ash 1,159 + hush 773, both already ~88% |
| `libbb/` | ~1,700 | lineedit 1,355 of it |
| `editors/` | ~1,600 | vi 1,268, ed 309 |
| `miscutils/` | ~2,500 | less 462, bc 537, plus small applets |
| `archival/` | ~1,500 | dpkg 1,203 (unreachable, see §3) |
| `procps/` | ~1,900 | top 388, mpstat 260, netstat 324, nmeter 591 (unreachable) |
| `util-linux/`, `runit/`, rest | ~2,000 | mount 407, sv 416 (unreachable) |

## 2. What this pass covered, and what it learned

Four new suites (`cov-archival-dpkg`, `cov-net-telnetd-inetd`, `cov-net-files`,
`cov-procps-net`) plus a widened key/option matrix in `cov-pty-interactive`.
Measured per file, before → after:

| file | before | after |
| --- | ---: | ---: |
| `miscutils/less.c` | 42.7% | **61.2%** (+221 lines) |
| `archival/dpkg_deb.c` | low | **97.1%** (+64 lines) |
| `networking/wget.c` | 59.8% | **62.8%** (+26 lines) |
| `networking/telnetd.c` | 7.3% | 8.9% |
| `editors/ed.c`, `networking/inetd.c` | — | +5, +1 |
| `editors/vi.c` via `vi -c` (ex commands) | 58.1% | 28.4% alone — see the note below |
| `libbb/lineedit.c`, `coreutils/stty.c`, `procps/top.c`, `networking/ip.c`, `networking/ping.c`, `procps/mpstat.c` | — | **0** |

**`vi -c` is a dead end for coverage.** Probed command by command: this vi's ex
parser implements `s`, `d`, `w`, `q` and `set` only; `:y :put :j :m :t :g :v :co
:k :u :f :=`, bare line addresses, search addresses and ranged `:w` are accepted
and change nothing (`docs/discoveries/vi-c-only-implements-s-d-w-q-set-so-it-cannot-cover-the-editor.md`).
The 1,268 missing `vi.c` lines are the screen editor, reachable only with pty
keystroke groups.

**The zeros are the lesson: flags in a loop buy nothing.** `stty` parses its
settings in a table-driven loop, so 40 more settings cover the same lines as 4;
`top -b -n1`, `netstat -a/-t/-u` and `ip addr` each enter one branch and stay
there. Only *new branches* add lines: an error path, a second protocol command,
a different codec, a config file.

**pty sessions need their keys to land.** The widened `vi` and `ash -i` key
matrices added exactly nothing: the baseline for both comes from the upstream
`vi.tests` and from the existing short session, and a long queued key sequence
desynchronises before it reaches the editing loops. Driving them further means
one key-group per session (small `drive` calls) so each group is observable.

## 3. Unreachable on Darwin — 2,672 lines, 2.3 points

`archival/dpkg.c` 1,203 (hardcoded `/var/lib/dpkg/status`, needs root),
`procps/nmeter.c` 591 (`/proc`), `networking/tls_sp_c32.c` 462 (32-bit backend),
`runit/sv.c` 416 (`sv`/`runsv` not applets). See
`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`.
So 80% overall means **81.9% of the 114,370 reachable lines**.

## 4. The worklist, biggest reachable pool first

Each row is a suite, not a flag sweep. Line counts are current missed lines.

1. **`networking/tls.c` 623 + `tls_pstm.c` 335** — handshake variants against a local `python3 ssl` server: TLS 1.2 and 1.3, cipher lists, client certificates, expired/wrong-host certs, truncated records, session reuse.
2. **`editors/vi.c` 1,268** — one `drive` per command group: ex commands (`:g`, `:%s`, `:r`, `:w !cmd`), macros (`q`/`@`), registers (`"a`), undo/redo, marks, digraphs, visual-mode operators.
3. **`libbb/lineedit.c` 1,355** — history file load/save, completion internals for commands/paths/variables, vi-mode editing, kill ring, multi-line continuation, `set -o emacs/vi` switching.
4. **`miscutils/bc.c` 537** — the upstream `bc.tests` cover the calculator; the gaps are `bc -l` maths library, scale/ibase/obase edge cases, `read()`, `define`/`auto`.
5. **`networking/tftp.c` 377 + `ftpd.c` 357** — tftpd is inetd-only and `udpsvd` fails on Darwin (EAFNOSUPPORT), so these need a Linux container run; ftpd needs a password-free `-a USER` path or a fully scripted login over `nc`.
6. **`util-linux/mount.c` 407, `procps/top.c` 388, `netstat.c` 324, `ip.c` 349, `ping.c` 322, `miscutils/less.c` 462** — the certificate-of-reachability cases: mount needs root for anything but listing; the procps ones need `/proc` (Darwin uses sysctl, so the sysctl branch is what is missing); less needs its follow mode (`-F`), tag files and command-line sub-shell.
7. **`shell/ash.c` 1,159 + `hush.c` 773 at ~88%** — diminishing; the remaining lines are job control, `ulimit`, trap edge cases, and the `--` option surface.

## 5. Method

Use `docs/instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md`:
run the suite with `LLVM_PROFILE_FILE` in a private directory and read that
suite's numbers with `xcrun llvm-cov report` in seconds, then one full
`--all --fail-under 80` run per batch (about 25 minutes).

Check reachability before writing anything: is the applet in
`busybox --list`, is the path hardcoded, does it need `/proc` or root
(`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`).

## 6. Honest estimate

436 lines this pass came from two suites that entered new branches (less's
option matrix, dpkg's archive parsers). At roughly 200-400 reachable lines per
well-aimed suite, the remaining 8,940 lines is 25-40 suites, or about 20-40
hours of test writing — not a single session. The list in §4 is ordered so the
first five items (≈3,000 lines) move the number from 72.4% to ~75% and the
whole list lands near 79-80% before the unreachable 2.3 points are accounted for.
