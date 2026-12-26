---
title: "coreutils — the everyday filters"
kind: "architecture"
summary: "These are the commands every script and every agent already assumes: read, transform, copy, list. Their contract matters more than their features, because everything else is written on top of them."
tags: [coreutils, applets, reference]
---


# coreutils — the everyday filters

**Why the family exists.** These are the commands every script and every agent already assumes: read, transform, copy, list. Their contract matters more than their features, because everything else is written on top of them.

**How they are built.** Line- or byte-oriented, bounded by default, with options parsed by libbb's getopt so a rejected option exits 2 rather than doing something partial. Where this fork changed one (ls, tar, grep, sed, find), the change is a safety rule applied at the point where the tool touches a tree-chosen path.

`106` applet name(s) below, `34` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`[`](#[) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`[[`](#[[) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`arch`](#arch) — Print system architecture
- [`base32`](#base32) — Base32 encode or decode FILE to standard output
- [`base64`](#base64) — Base64 encode or decode FILE to standard output
- [`basename`](#basename) — FILE [SUFFIX] | -a FILE... | -s SUFFIX FILE...
- [`cat`](#cat) — #else
- [`chgrp`](#chgrp) — Change the group membership of FILEs to GROUP
- [`chmod`](#chmod) — MODE is octal number (bit pattern sstrwxrwxrwx) or [ugoa]{+|-|=}[rwxXst]
- [`chown`](#chown) — Change the owner and/or group of FILEs to USER and/or GRP
- [`chroot`](#chroot) — NEWROOT [PROG ARGS]
- [`cksum`](#cksum) — FILE...
- [`comm`](#comm) — Compare FILE1 with FILE2
- [`cp`](#cp) — or: cp [-arPLHpfinlsu] SOURCE... { -t DIRECTORY | DIRECTORY }
- [`crc32`](#crc32) — FILE...
- [`cut`](#cut) — {-b|c LIST | -f"IF_FEATURE_CUT_REGEX("|F")" LIST [-d SEP] [-s]} [-D] [-O SEP] [FILE]...
- [`date`](#date) — Display time (using +FMT), or set time
- [`dd`](#dd) — IF_FEATURE_DD_IBS_OBS(
- [`df`](#df) — IF_FEATURE_HUMAN_READABLE("mh")
- [`dirname`](#dirname) — FILENAME
- [`dos2unix`](#dos2unix) — Convert FILE in-place from DOS to Unix format.
- [`du`](#du) — Summarize disk space used for FILEs (or directories)
- [`echo`](#echo) — IF_FEATURE_FANCY_ECHO("[-neE] ") "[ARG]...
- [`env`](#env) — Print current environment or run PROG after setting up environment
- [`expand`](#expand) — Convert tabs to spaces, writing to stdout
- [`expr`](#expr) — EXPRESSION
- [`factor`](#factor) — Print prime factors
- [`false`](#false) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`fold`](#fold) — Wrap input lines in FILEs (or stdin), writing to stdout
- [`fsync`](#fsync) — Write all buffered blocks in FILEs to disk
- [`groups`](#groups) — Print the groups USER is in
- [`head`](#head) — Print first 10 lines of FILEs (or stdin).
- [`hostid`](#hostid) — Print out a unique 32-bit identifier for the machine
- [`id`](#id) — Print information about USER or the current user
- [`install`](#install) — Copy files and set attributes
- [`join`](#join) — Join FILE1 and FILE2, writing to stdout
- [`json`](#json) — Query and edit JSON: `-g PATH` for a value, `-k`/`-t`/`-n` for keys/type/length, `-c` to validate, `--gron`/`-
- [`link`](#link) — FILE LINK
- [`ln`](#ln) — Create a link LINK or DIR/TARGET to the specified TARGET(s)
- [`log`](#log) — Reads back a captured run: `--lines`, `--match`, `--context`, `--stream stdout|stderr|timeline`, `--meta` for 
- [`logname`](#logname) — Print the name of the current user
- [`ls`](#ls) — Busybox `ls`, patched here: the option set and output formats the belt expects.
- [`md5sum`](#md5sum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
- [`mkdir`](#mkdir) — Create DIRECTORY
- [`mkfifo`](#mkfifo) — Create named pipe
- [`mknod`](#mknod) — Create a special file (block, character, or pipe)
- [`mktemp`](#mktemp) — Create a temporary file with name based on TEMPLATE and print its name.
- [`mv`](#mv) — or: mv [-fin] SOURCE... { -t DIRECTORY | DIRECTORY }
- [`nice`](#nice) — Change scheduling priority, run PROG
- [`nl`](#nl) — Write FILEs to standard output with line numbers added
- [`nohup`](#nohup) — PROG ARGS
- [`nproc`](#nproc) — "IF_LONG_OPTS("[--all] [--ignore=N]")
- [`od`](#od) — Print FILE (or stdin) unambiguously, as octal bytes by default
- [`paste`](#paste) — Paste lines from each input file, separated with tab
- [`peek`](#peek) — Reads a file with numbered lines, an explicit byte budget, and the file's sha256 taken from the same bytes tha
- [`printenv`](#printenv) — Print environment VARIABLEs.
- [`printf`](#printf) — FORMAT [ARG]...
- [`pwd`](#pwd) — Print the full filename of the current working directory
- [`readlink`](#readlink) — IF_FEATURE_READLINK_FOLLOW("[-fnv] ")
- [`realpath`](#realpath) — Print absolute pathnames of FILEs
- [`rm`](#rm) — Remove (unlink) FILEs
- [`rmdir`](#rmdir) — Remove DIRECTORY if it is empty
- [`run`](#run) — Runs one program under supervision: stdout and stderr captured separately, a deadline, a kill-after grace, an 
- [`seq`](#seq) — Print numbers from FIRST to LAST, in steps of INC.
- [`sha1sum`](#sha1sum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
- [`sha256sum`](#sha256sum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
- [`sha384sum`](#sha384sum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
- [`sha3sum`](#sha3sum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[-a BITS] [FILE]...
- [`sha512sum`](#sha512sum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
- [`shasum`](#shasum) — IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
- [`shred`](#shred) — Overwrite/delete FILEs
- [`shuf`](#shuf) — Randomly permute lines
- [`sleep`](#sleep) — IF_FEATURE_FANCY_SLEEP("[") "N" IF_FEATURE_FANCY_SLEEP("]...")
- [`sort`](#sort) — IF_FEATURE_SORT_BIG("ghMcszbdfiokt] [-o FILE] [-k START[.OFS][OPTS][,END[.OFS][OPTS]] [-t CHAR")
- [`split`](#split) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`stat`](#stat) — Display file
- [`stty`](#stty) — Without arguments, prints baud rate, line discipline,
- [`sum`](#sum) — Checksum and count the blocks in a file
- [`sync`](#sync) — "IF_FEATURE_SYNC_FANCY("[-df] [FILE]...")
- [`tac`](#tac) — Concatenate FILEs and print them in reverse
- [`tail`](#tail) — Print last 10 lines of FILEs (or stdin) to.
- [`tee`](#tee) — Copy stdin to each FILE, and also to stdout
- [`test`](#test) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`timeout`](#timeout) — Run PROG. Send SIG to it if it is not gone in SECS seconds.
- [`toml`](#toml) — Query, convert and edit TOML documents.
- [`touch`](#touch) — IF_FEATURE_TOUCH_SUSV3(" [-d DATE] [-t DATE] [-r FILE]")
- [`tr`](#tr) — Translate, squeeze, or delete characters from stdin, writing to stdout
- [`true`](#true) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`truncate`](#truncate) — Truncate FILEs to SIZE
- [`tsort`](#tsort) — Topological sort
- [`tty`](#tty) — " IF_INCLUDE_SUSv2("[-s]")
- [`uname`](#uname) — Print system information
- [`unexpand`](#unexpand) — Convert spaces to tabs, writing to stdout
- [`uniq`](#uniq) — Discard duplicate lines
- [`unix2dos`](#unix2dos) — Convert FILE in-place from Unix to DOS format.
- [`unlink`](#unlink) — FILE
- [`users`](#users) — Print the users currently logged on
- [`usleep`](#usleep) — N
- [`uudecode`](#uudecode) — Uudecode a file
- [`uuencode`](#uuencode) — Uuencode FILE (or stdin) to stdout
- [`w`](#w) — Show who is logged on
- [`wc`](#wc) — Count lines, words, and bytes for FILEs (or stdin)
- [`who`](#who) — Show who is logged on
- [`whoami`](#whoami) — Print the user name associated with the current effective user id
- [`yaml`](#yaml) — Query, convert and edit YAML documents, including multi-document streams.
- [`yes`](#yes) — Repeatedly print a line with STRING, or 'y'

## `[`

| | |
|---|---|
| source | `src/coreutils/test.c` |
| ownership | this fork |
| config | `TEST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0079-ash-regex-rematch-arrays-mapfile.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/coreutils/test.c` (1050 lines); it reaches the operating system through regcomp(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/bd-leases-batch-and-prek-builtins-round-three.md`](../../architecture/bd-leases-batch-and-prek-builtins-round-three.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md`](../../architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md), [`docs/discoveries/copying-over-ssh-beat-scp-on-every-case-once-the-digest-stopped.md`](../../discoveries/copying-over-ssh-beat-scp-on-every-case-once-the-digest-stopped.md).

## `[[`

| | |
|---|---|
| source | `src/coreutils/test.c` |
| ownership | this fork |
| config | `TEST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0079-ash-regex-rematch-arrays-mapfile.patch` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/coreutils/test.c` (1050 lines); it reaches the operating system through regcomp(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/instructions/agent-ops-test-suite-what-it-covers-and-what-still-fails.md`](../../instructions/agent-ops-test-suite-what-it-covers-and-what-still-fails.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `arch`

| | |
|---|---|
| source | `src/coreutils/uname.c` |
| ownership | this fork |
| config | `UNAME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Print system architecture

```
Print system architecture
```

**How it does it.** The implementation is `src/coreutils/uname.c` (231 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__linux__` (1), `__APPLE__/darwin` (2), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/gitignore-means-nothing-outside-a-repo-per-directory-loading.md`](../../discoveries/gitignore-means-nothing-outside-a-repo-per-directory-loading.md), [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md`](../../gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md).

## `base32`

| | |
|---|---|
| source | `src/coreutils/uudecode.c` |
| ownership | stock busybox |
| config | `UUDECODE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Base32 encode or decode FILE to standard output

```
[-d] [-w COL] [FILE]
Base32 encode or decode FILE to standard output


-d	Decode data
-w COL	Wrap lines at COL (default 76, 0 disables)
```

**How it does it.** The implementation is `src/coreutils/uudecode.c` (421 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/base64-wrap-cost-is-not-the-printf-or-the-buffer-size.md`](../../gotchas/base64-wrap-cost-is-not-the-printf-or-the-buffer-size.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `base64`

| | |
|---|---|
| source | `src/coreutils/uudecode.c` |
| ownership | stock busybox |
| config | `UUDECODE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Base64 encode or decode FILE to standard output

```
[-d] [-w COL] [FILE]
Base64 encode or decode FILE to standard output


-d	Decode data
-w COL	Wrap lines at COL (default 76, 0 disables)
```

**How it does it.** The implementation is `src/coreutils/uudecode.c` (421 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md`](../../discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/a-bench-row-whose-native-side-exits-nonzero-measures-nothing.md`](../../gotchas/a-bench-row-whose-native-side-exits-nonzero-measures-nothing.md), [`docs/gotchas/a-frozen-verification-tree-needs-root-src-and-prune-or-build-sh.md`](../../gotchas/a-frozen-verification-tree-needs-root-src-and-prune-or-build-sh.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md).

## `basename`

| | |
|---|---|
| source | `src/coreutils/basename.c` |
| ownership | stock busybox |
| config | `BASENAME` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/ash-nofork.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FILE [SUFFIX] | -a FILE... | -s SUFFIX FILE...

```
FILE [SUFFIX] | -a FILE... | -s SUFFIX FILE...
Strip directory path and SUFFIX from FILE


-a		All arguments are FILEs
-s SUFFIX	Remove SUFFIX (implies -a)
```

**How it does it.** The implementation is `src/coreutils/basename.c` (92 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md`](../../decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `cat`

| | |
|---|---|
| source | `src/coreutils/cat.c` |
| ownership | stock busybox |
| config | `CAT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/agent-ops-sweep.sh`, `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-dirs-small-90b.sh`, `tests/cov-net-90.sh`, `tests/cov-top-getty-bc-man.sh`, `tests/perf-0.9.0.sh`, `tests/streams.sh` |
| in this build | yes |

**What it does.** #else

```
[-" IF_FEATURE_CATN("nb") IF_FEATURE_CATV("vteA") "] [FILE]...
#else
[FILE]...
#endif


Print FILEs to stdout

IF_FEATURE_CATN(

-n	Number output lines
-b	Number nonempty lines
)
IF_FEATURE_CATV(

-v	Show nonprinting characters as ^x or M-x
-t	...and tabs as ^I
-e	...and end lines with $
-A	Same as -vte
)
```

**How it does it.** The implementation is `src/coreutils/cat.c` (217 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/gunzip-bit-buffer-batching-needs-a-64-bit-accumulator-first.md`](../../decisions/gunzip-bit-buffer-batching-needs-a-64-bit-accumulator-first.md), [`docs/discoveries/copying-over-ssh-beat-scp-on-every-case-once-the-digest-stopped.md`](../../discoveries/copying-over-ssh-beat-scp-on-every-case-once-the-digest-stopped.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/discoveries/the-copy-bottleneck-was-the-cipher-hardware-aes-detection-put.md`](../../discoveries/the-copy-bottleneck-was-the-cipher-hardware-aes-detection-put.md).

## `chgrp`

| | |
|---|---|
| source | `src/coreutils/chgrp.c` |
| ownership | stock busybox |
| config | `CHGRP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Change the group membership of FILEs to GROUP

```
[-Rh"IF_DESKTOP("LHPcvf")"]... GROUP FILE...
Change the group membership of FILEs to GROUP
-h	Affect symlinks instead of symlink targets
IF_DESKTOP(

-L	Traverse all symlinks to directories
-H	Traverse symlinks on command line only
-P	Don't traverse symlinks (default)
)
```

**How it does it.** The implementation is `src/coreutils/chgrp.c` (66 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `chmod`

| | |
|---|---|
| source | `src/coreutils/chmod.c` |
| ownership | stock busybox |
| config | `CHMOD` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** MODE is octal number (bit pattern sstrwxrwxrwx) or [ugoa]{+|-|=}[rwxXst]

```
[-R"IF_DESKTOP("cvf")"] MODE[,MODE]... FILE...
MODE is octal number (bit pattern sstrwxrwxrwx) or [ugoa]{+|-|=}[rwxXst]
```

**How it does it.** The implementation is `src/coreutils/chmod.c` (194 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/discoveries/coverage-stands-at-87-7-and-two-suites-were-silently-skipped.md`](../../discoveries/coverage-stands-at-87-7-and-two-suites-were-silently-skipped.md), [`docs/gotchas/github-release-assets-lose-the-executable-bit-on-download.md`](../../gotchas/github-release-assets-lose-the-executable-bit-on-download.md), [`docs/gotchas/run-hands-the-record-to-the-process-it-records.md`](../../gotchas/run-hands-the-record-to-the-process-it-records.md), [`docs/gotchas/verifying-a-public-release-needs-curl-l-gh-can-t-prove-it.md`](../../gotchas/verifying-a-public-release-needs-curl-l-gh-can-t-prove-it.md), [`docs/instructions/blueteam-reversible-remediation-ledger-and-fix-families.md`](../../instructions/blueteam-reversible-remediation-ledger-and-fix-families.md).

## `chown`

| | |
|---|---|
| source | `src/coreutils/chown.c` |
| ownership | stock busybox |
| config | `CHOWN` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Change the owner and/or group of FILEs to USER and/or GRP

```
[-Rh"IF_DESKTOP("LHPcvf")"]... USER[:[GRP]] FILE...
Change the owner and/or group of FILEs to USER and/or GRP
-h	Affect symlinks instead of symlink targets
IF_DESKTOP(

-L	Traverse all symlinks to directories
-H	Traverse symlinks on command line only
-P	Don't traverse symlinks (default)
)
```

**How it does it.** The implementation is `src/coreutils/chown.c` (235 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `chroot`

| | |
|---|---|
| source | `src/coreutils/chroot.c` |
| ownership | stock busybox |
| config | `CHROOT` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** NEWROOT [PROG ARGS]

```
NEWROOT [PROG ARGS]
Run PROG with root directory set to NEWROOT
```

**How it does it.** The implementation is `src/coreutils/chroot.c` (55 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `cksum`

| | |
|---|---|
| source | `src/coreutils/cksum.c` |
| ownership | stock busybox |
| config | `CKSUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FILE...

```
FILE...
Calculate CRC32 checksum of FILEs
```

**How it does it.** The implementation is `src/coreutils/cksum.c` (106 lines); it reaches the operating system through CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `comm`

| | |
|---|---|
| source | `src/coreutils/comm.c` |
| ownership | stock busybox |
| config | `COMM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Compare FILE1 with FILE2

```
[-123] FILE1 FILE2
Compare FILE1 with FILE2


-1	Suppress lines unique to FILE1
-2	Suppress lines unique to FILE2
-3	Suppress lines common to both files
```

**How it does it.** The implementation is `src/coreutils/comm.c` (117 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/decisions/darwin-process-matching-argv-not-comm.md`](../../decisions/darwin-process-matching-argv-not-comm.md), [`docs/discoveries/rosetta-reports-the-interpreter-as-comm-so-pidof-misses-scripts.md`](../../discoveries/rosetta-reports-the-interpreter-as-comm-so-pidof-misses-scripts.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md).

## `cp`

| | |
|---|---|
| source | `src/coreutils/cp.c` |
| ownership | stock busybox |
| config | `CP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-wave2-surgical.sh` |
| in this build | yes |

**What it does.** or: cp [-arPLHpfinlsu] SOURCE... { -t DIRECTORY | DIRECTORY }

```
[-arPLHpfinlsTu] SOURCE DEST

or: cp [-arPLHpfinlsu] SOURCE... { -t DIRECTORY | DIRECTORY }
Copy SOURCEs to DEST


-a	Same as -dpR
IF_SELINUX(

-c	Preserve security context
)

-R,-r	Recurse
-d,-P	Preserve symlinks (default if -R)
-L	Follow all symlinks
-H	Follow symlinks on command line
-p	Preserve file attributes if possible
-f	Overwrite
-i	Prompt before overwrite
-n	Don't overwrite
-l,-s	Create (sym)links
-T	Refuse to copy if DEST is a directory
-t DIR	Copy all SOURCEs into DIR
-u	Copy only newer files
```

**How it does it.** The implementation is `src/coreutils/cp.c` (314 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md`](../../discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md), [`docs/gotchas/a-copied-build-dir-still-builds-the-original.md`](../../gotchas/a-copied-build-dir-still-builds-the-original.md), [`docs/gotchas/patch-bases-come-from-the-applied-series-not-a-hand.md`](../../gotchas/patch-bases-come-from-the-applied-series-not-a-hand.md), [`docs/instructions/blueteam-reversible-remediation-ledger-and-fix-families.md`](../../instructions/blueteam-reversible-remediation-ledger-and-fix-families.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `crc32`

| | |
|---|---|
| source | `src/coreutils/cksum.c` |
| ownership | stock busybox |
| config | `CKSUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FILE...

```
FILE...
Calculate CRC32 checksum of FILEs
```

**How it does it.** The implementation is `src/coreutils/cksum.c` (106 lines); it reaches the operating system through CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/instructions/crc32-on-arm64-is-eight-bytes-per-instruction-and-the-gzip-gap.md`](../../instructions/crc32-on-arm64-is-eight-bytes-per-instruction-and-the-gzip-gap.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `cut`

| | |
|---|---|
| source | `src/coreutils/cut.c` |
| ownership | this fork |
| config | `CUT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0026-cut-complement.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** {-b|c LIST | -f"IF_FEATURE_CUT_REGEX("|F")" LIST [-d SEP] [-s]} [-D] [-O SEP] [FILE]...

```
{-b|c LIST | -f"IF_FEATURE_CUT_REGEX("|F")" LIST [-d SEP] [-s]} [-D] [-O SEP] [FILE]...
Print selected fields from FILEs to stdout


-b LIST	Output only bytes from LIST
-c LIST	Output only characters from LIST
IF_FEATURE_CUT_REGEX(

-d SEP	Input field delimiter (default -f TAB, -F run of whitespace)
) IF_NOT_FEATURE_CUT_REGEX(

-d SEP	Input field delimiter (default TAB)
)

-f LIST	Print only these fields (-d is single char)
IF_FEATURE_CUT_REGEX(

-F LIST	Print only these fields (-d is regex)
)

-s	Drop lines with no delimiter (else print them in full)
-D	Don't sort ranges; line without delimiters has one field
IF_LONG_OPTS(

--output-delimiter SEP	Output field delimeter
--complement	Complement the set of selected bytes, characters or fields
) IF_NOT_LONG_OPTS(
IF_FEATURE_CUT_REGEX(

-O SEP	Output field delimeter (default = -d for -f, one space for -F)
) IF_NOT_FEATURE_CUT_REGEX(

-O SEP	Output field delimeter (default = -d)
)
)

-n	Ignored
```

**How it does it.** The implementation is `src/coreutils/cut.c` (491 lines); it reaches the operating system through regcomp(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/for-shrinking-a-string-set-aggregation-beats-token-minimization.md`](../../discoveries/for-shrinking-a-string-set-aggregation-beats-token-minimization.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `date`

| | |
|---|---|
| source | `src/coreutils/date.c` |
| ownership | this fork |
| config | `DATE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0025-date-gnu-style-dates.patch`, `0126-win32-single-binary-support.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/applet-behavior-500.sh`, `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/parity-shellcheck.sh`, `tests/subset-coverage.sh` |
| in this build | yes |

**What it does.** Display time (using +FMT), or set time

```
[OPTIONS] [+FMT] [[-s] TIME]
Display time (using +FMT), or set time


-u		Work in UTC (don't convert to local time)
[-s] TIME	Set time to TIME
-d TIME		Display TIME, not 'now'
-f FILE		Read dates from FILE, one per line
IF_FEATURE_DATE_ISOFMT(

-D FMT		FMT (strptime format) for -s/-d TIME conversion
```

**How it does it.** The implementation is `src/coreutils/date.c` (833 lines); it reaches the operating system through clock_gettime(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/five-shellcheck-rules-and-a-known-gap-ledger.md`](../../discoveries/five-shellcheck-rules-and-a-known-gap-ledger.md), [`docs/gotchas/docs-lookup-and-docs-record-can-fail-in-session.md`](../../gotchas/docs-lookup-and-docs-record-can-fail-in-session.md), [`docs/instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md`](../../instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md).

## `dd`

| | |
|---|---|
| source | `src/coreutils/dd.c` |
| ownership | this fork |
| config | `DD` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0031-dd-status-progress.patch` |
| tests | `tests/cov-95-libbb.sh`, `tests/cov-archival-coreutils.sh`, `tests/reverse-ssh.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_DD_IBS_OBS(

```
[if=FILE] [of=FILE] [" IF_FEATURE_DD_IBS_OBS("ibs=N obs=N/") "bs=N] [count=N] [skip=N] [seek=N]
IF_FEATURE_DD_IBS_OBS(
	[conv=notrunc|noerror|sync|fsync]

	[iflag=skip_bytes|count_bytes|fullblock|direct] [oflag=seek_bytes|append|direct]
)


Copy a file with converting and formatting


if=FILE		Read from FILE instead of stdin
of=FILE		Write to FILE instead of stdout
bs=N		Read and write N bytes at a time
IF_FEATURE_DD_IBS_OBS(

ibs=N		Read N bytes at a time
)
IF_FEATURE_DD_IBS_OBS(

obs=N		Write N bytes at a time
)

count=N		Copy only N input blocks
skip=N		Skip N input blocks
seek=N		Skip N output blocks
IF_FEATURE_DD_IBS_OBS(

conv=notrunc	Don't truncate output file
conv=noerror	Continue after read errors
conv=sync	Pad blocks with zeros
conv=fsync	Physically write data out before finishing
conv=swab	Swap every pair of bytes
iflag=skip_bytes	skip=N is in bytes
iflag=count_bytes	count=N is in bytes
oflag=seek_bytes	seek=N is in bytes
iflag=direct	O_DIRECT input
oflag=direct	O_DIRECT output
iflag=fullblock	Read full blocks
oflag=append	Open output in append mode
)
IF_FEATURE_DD_STATUS(

status=noxfer	Suppress rate output
status=progress	Print transfer progress every second
status=none	Suppress all output
)



N may be suffixed by c (1), w (2), b (512), kB (1000), k (1024), MB, M, GB, G
```

**How it does it.** The implementation is `src/coreutils/dd.c` (718 lines); it reaches the operating system through mmap(2), fcntl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md`](../../decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `df`

| | |
|---|---|
| source | `src/coreutils/df.c` |
| ownership | this fork |
| config | `DF` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_HUMAN_READABLE("mh")

```
[-Pk
IF_FEATURE_HUMAN_READABLE("mh")
T
IF_FEATURE_DF_FANCY("ai] [-B SIZE")
] [-t TYPE] [FILESYSTEM]...
Print filesystem usage statistics


-P	POSIX output format
-k	1024-byte blocks (default)
IF_FEATURE_HUMAN_READABLE(

-m	1M-byte blocks
-h	Human readable (e.g. 1K 243M 2G)
)

-T	Print filesystem type
-t TYPE	Print only mounts of this type
IF_FEATURE_DF_FANCY(

-a	Show all filesystems
-i	Inodes
-B SIZE	Blocksize
)
```

**How it does it.** The implementation is `src/coreutils/df.c` (399 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/lsblk-on-darwin-iokit-iomedia-plus-the-existing-getmntinfo-layer.md`](../../discoveries/lsblk-on-darwin-iokit-iomedia-plus-the-existing-getmntinfo-layer.md), [`docs/discoveries/mount-and-umount-on-darwin-listing-works-because-libbb-already.md`](../../discoveries/mount-and-umount-on-darwin-listing-works-because-libbb-already.md), [`docs/gotchas/darwin-df-ignores-its-path-because-apfs-firmlinks-share-st-dev.md`](../../gotchas/darwin-df-ignores-its-path-because-apfs-firmlinks-share-st-dev.md).

## `dirname`

| | |
|---|---|
| source | `src/coreutils/dirname.c` |
| ownership | stock busybox |
| config | `DIRNAME` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FILENAME

```
FILENAME
Strip non-directory suffix from FILENAME
```

**How it does it.** The implementation is `src/coreutils/dirname.c` (43 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `dos2unix`

| | |
|---|---|
| source | `src/coreutils/dos2unix.c` |
| ownership | stock busybox |
| config | `DOS2UNIX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Convert FILE in-place from DOS to Unix format.

```
[-ud] [FILE]
Convert FILE in-place from DOS to Unix format.

When no file is given, use stdin/stdout.


-u	dos2unix
-d	unix2dos
```

**How it does it.** The implementation is `src/coreutils/dos2unix.c` (137 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `du`

| | |
|---|---|
| source | `src/coreutils/du.c` |
| ownership | this fork |
| config | `DU` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Summarize disk space used for FILEs (or directories)

```
[-aHLdclsx" IF_FEATURE_HUMAN_READABLE("hm") "k] [FILE]...
Summarize disk space used for FILEs (or directories)


-a	Show file sizes too
-b	Apparent size (including holes)
-L	Follow all symlinks
-H	Follow symlinks on command line
-d N	Limit output to directories (and files with -a) of depth < N
-c	Show grand total
-l	Count sizes many times if hard linked
-s	Display only a total for each argument
-x	Skip directories on different filesystems
IF_FEATURE_HUMAN_READABLE(

-h	Sizes in human readable format (e.g., 1K 243M 2G)
-m	Sizes in megabytes
)

-k	Sizes in kilobytes" IF_FEATURE_DU_DEFAULT_BLOCKSIZE_1K(" (default)")
IF_NOT_FEATURE_DU_DEFAULT_BLOCKSIZE_1K(

Default unit is 512 bytes
)
```

**How it does it.** The implementation is `src/coreutils/du.c` (319 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `echo`

| | |
|---|---|
| source | `src/coreutils/echo.c` |
| ownership | stock busybox |
| config | `ECHO` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/applet-behavior-500.sh`, `tests/ash-nofork.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-libbb-90.sh`, `tests/cov-net-90.sh`, `tests/cov-net-90b.sh`, `tests/cov-net-deep.sh`, `tests/cov-net-git-http.sh`, `tests/cov-shell-builtins.sh`, `tests/cov-tail-sweep-1.sh`, `tests/cov-toolbelt-exact.sh`, `tests/llm-tools-parity.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_FANCY_ECHO("[-neE] ") "[ARG]...

```
IF_FEATURE_FANCY_ECHO("[-neE] ") "[ARG]...
Print ARGs to stdout
IF_FEATURE_FANCY_ECHO( 
-n	No trailing newline
-e	Interpret backslash escapes (\	=tab etc)
-E	Don't interpret backslash escapes (default)
)
```

**How it does it.** The implementation is `src/coreutils/echo.c` (351 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md`](../../architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md`](../../decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/discoveries/darwin-clock-monotonic-is-1-µs-quantised-only-monotonic-raw.md`](../../discoveries/darwin-clock-monotonic-is-1-µs-quantised-only-monotonic-raw.md), [`docs/discoveries/five-shellcheck-rules-and-a-known-gap-ledger.md`](../../discoveries/five-shellcheck-rules-and-a-known-gap-ledger.md).

## `env`

| | |
|---|---|
| source | `src/coreutils/env.c` |
| ownership | this fork |
| config | `ENV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-coreutils-90.sh` |
| in this build | yes |

**What it does.** Print current environment or run PROG after setting up environment

```
[-i0] [-u NAME]... [-] [NAME=VALUE]... [PROG ARGS]
Print current environment or run PROG after setting up environment


-, -i	Start with empty environment
-0	NUL terminated output
-u NAME	Remove variable from environment
-C DIR	Change to DIR before running PROG
```

**How it does it.** The implementation is `src/coreutils/env.c` (189 lines); it reaches the operating system through exec(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/metadata-that-helps-a-model-understand-what-ran-exit-kind-and.md`](../../decisions/metadata-that-helps-a-model-understand-what-ran-exit-kind-and.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md`](../../instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md), [`docs/instructions/redteam-rule-packs-formats-and-scope.md`](../../instructions/redteam-rule-packs-formats-and-scope.md).

## `expand`

| | |
|---|---|
| source | `src/coreutils/expand.c` |
| ownership | stock busybox |
| config | `EXPAND` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Convert tabs to spaces, writing to stdout

```
[-i] [-t N] [FILE]...
Convert tabs to spaces, writing to stdout


-i	Don't convert tabs after non blanks
-t	Tabstops every N chars
```

**How it does it.** The implementation is `src/coreutils/expand.c` (253 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `expr`

| | |
|---|---|
| source | `src/coreutils/expr.c` |
| ownership | stock busybox |
| config | `EXPR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** EXPRESSION

```
EXPRESSION
Print the value of EXPRESSION



EXPRESSION may be:

	ARG1 | ARG2	ARG1 if it is neither null nor 0, otherwise ARG2

	ARG1 & ARG2	ARG1 if neither argument is null or 0, otherwise 0

	ARG1 < ARG2	1 if ARG1 is less than ARG2, else 0. Similarly:

	ARG1 <= ARG2

	ARG1 = ARG2

	ARG1 != ARG2

	ARG1 >= ARG2

	ARG1 > ARG2

	ARG1 + ARG2	Sum of ARG1 and ARG2. Similarly:

	ARG1 - ARG2

	ARG1 * ARG2

	ARG1 / ARG2

	ARG1 % ARG2

	STRING : REGEXP		Anchored pattern match of REGEXP in STRING

	match STRING REGEXP	Same as STRING : REGEXP

	substr STRING POS LEN	Substring of STRING, POS counts from 1

	index STRING CHARS	Index in STRING where any CHARS is found, or 0

	length STRING		Length of STRING

	quote TOKEN		Interpret TOKEN as a string, even if

				it is a keyword like 'match' or an

				operator like '/'

	(EXPRESSION)		Value of EXPRESSION



Beware that many operators need to be escaped or quoted for shells.

Comparisons are arithmetic if both ARGs are numbers, else

lexicographical. Pattern matches return the string matched between

\\( and \\) or null; if \\( and \\) are not used, they return the number

of characters matched or 0.
```

**How it does it.** The implementation is `src/coreutils/expr.c` (559 lines); it reaches the operating system through regcomp(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `factor`

| | |
|---|---|
| source | `src/coreutils/factor.c` |
| ownership | stock busybox |
| config | `FACTOR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print prime factors

```
[NUMBER]...
Print prime factors
```

**How it does it.** The implementation is `src/coreutils/factor.c` (273 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `false`

| | |
|---|---|
| source | `src/coreutils/false.c` |
| ownership | stock busybox |
| config | `FALSE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/agent-ops-sweep.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-dirs-small-90b.sh`, `tests/cov-wave3-surgical.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/coreutils/false.c` (38 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/architecture/prek-reports-declared-deps-and-bd-gates.md`](../../architecture/prek-reports-declared-deps-and-bd-gates.md), [`docs/discoveries/darwin-monitor-mode-is-private-only-measured.md`](../../discoveries/darwin-monitor-mode-is-private-only-measured.md), [`docs/gotchas/cross-platform-checks-found-no-in-busybox-grep-a-memset-that.md`](../../gotchas/cross-platform-checks-found-no-in-busybox-grep-a-memset-that.md), [`docs/instructions/spawn-uses-posix-spawnp-on-darwin-for-xargs-find-exec-tar-watch.md`](../../instructions/spawn-uses-posix-spawnp-on-darwin-for-xargs-find-exec-tar-watch.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `fold`

| | |
|---|---|
| source | `src/coreutils/fold.c` |
| ownership | stock busybox |
| config | `FOLD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Wrap input lines in FILEs (or stdin), writing to stdout

```
[-bs] [-w WIDTH] [FILE]...
Wrap input lines in FILEs (or stdin), writing to stdout


-b	Count bytes rather than columns
-s	Break at spaces
-w	Use WIDTH columns instead of 80
```

**How it does it.** The implementation is `src/coreutils/fold.c` (186 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `fsync`

| | |
|---|---|
| source | `src/coreutils/sync.c` |
| ownership | stock busybox |
| config | `SYNC` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Write all buffered blocks in FILEs to disk

```
[-d] FILE...
Write all buffered blocks in FILEs to disk


-d	Avoid syncing metadata
```

**How it does it.** The implementation is `src/coreutils/sync.c` (140 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `groups`

| | |
|---|---|
| source | `src/coreutils/id.c` |
| ownership | stock busybox |
| config | `ID` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print the groups USER is in

```
[USER]
Print the groups USER is in
```

**How it does it.** The implementation is `src/coreutils/id.c` (270 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md`](../../instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `head`

| | |
|---|---|
| source | `src/coreutils/head.c` |
| ownership | this fork |
| config | `HEAD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0003-gnu-long-options.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Print first 10 lines of FILEs (or stdin).

```
[OPTIONS] [FILE]...
Print first 10 lines of FILEs (or stdin).

With more than one FILE, precede each with a filename header.


-n N[bkm]	Print first N lines
IF_FEATURE_FANCY_HEAD(

-n -N[bkm]	Print all except N last lines
-c [-]N[bkm]	Print first N bytes
)

(b:*512 k:*1024 m:*1024^2)
IF_FEATURE_FANCY_HEAD(

-q		Never print headers
-v		Always print headers
)
```

**How it does it.** The implementation is `src/coreutils/head.c` (304 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md`](../../gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md), [`docs/instructions/adding-a-gnu-long-option-one-table-row-three-traps.md`](../../instructions/adding-a-gnu-long-option-one-table-row-three-traps.md), [`docs/instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md`](../../instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md).

## `hostid`

| | |
|---|---|
| source | `src/coreutils/hostid.c` |
| ownership | stock busybox |
| config | `HOSTID` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print out a unique 32-bit identifier for the machine

```
Print out a unique 32-bit identifier for the machine
```

**How it does it.** The implementation is `src/coreutils/hostid.c` (42 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `id`

| | |
|---|---|
| source | `src/coreutils/id.c` |
| ownership | stock busybox |
| config | `ID` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print information about USER or the current user

```
[-ugGnr"IF_SELINUX("Z")"] [USER]
Print information about USER or the current user

IF_SELINUX(

-Z	Security context
)

-u	User ID
-g	Group ID
-G	Supplementary group IDs
-n	Print names instead of numbers
-r	Print real ID instead of effective ID
```

**How it does it.** The implementation is `src/coreutils/id.c` (270 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/darwin-needs-reuseport-on-both-sockets-for-a-udp-double-bind.md`](../../gotchas/darwin-needs-reuseport-on-both-sockets-for-a-udp-double-bind.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md`](../../instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md), [`docs/instructions/redteam-hardening-module-plugins-and-the-32-option-budget.md`](../../instructions/redteam-hardening-module-plugins-and-the-32-option-budget.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `install`

| | |
|---|---|
| source | `src/coreutils/install.c` |
| ownership | stock busybox |
| config | `INSTALL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Copy files and set attributes

```
[-cdDsp] [-o USER] [-g GRP] [-m MODE] [-t DIR] [SOURCE]... DEST
Copy files and set attributes


-c	Just copy (default)
-d	Create directories
-D	Create leading target directories
-s	Strip symbol table
-p	Preserve date
-o USER	Set ownership
-g GRP	Set group ownership
-m MODE	Set permissions
-t DIR	Install to DIR
IF_SELINUX(

-Z	Set security context
)
```

**How it does it.** The implementation is `src/coreutils/install.c` (272 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/instructions/reference-docs-generated-verified-and-gated.md`](../../instructions/reference-docs-generated-verified-and-gated.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `join`

| | |
|---|---|
| source | `src/coreutils/join.c` |
| ownership | stock busybox |
| config | `JOIN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Join FILE1 and FILE2, writing to stdout

```
[-a 1|2 | -v 1|2] [-e STR] [-o LIST] [-t SEP_CHAR] [-1 NUM] [-2 NUM] FILE1 FILE2
Join FILE1 and FILE2, writing to stdout


-a 1|2	Also write unpaired lines from FILE1/2
-v 1|2	Only write unpaired lines from FILE1/2
-e STR	Replace empty fields with STR
-o LIST	Write the fields in LIST
-t CHAR	Use a different field separator
-1 NUM	Join on field NUM from FILE1
-2 NUM	Join on field NUM from FILE2
LIST is a space or comma separated list of 1/2.FIELD or 0 (the join field)
```

**How it does it.** The implementation is `src/coreutils/join.c` (546 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `json`

| | |
|---|---|
| source | `src/coreutils/json.c` |
| ownership | this fork |
| config | `JSON` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0010-agent-ops-json.patch`, `0037-tier1-run-log-edit-fixes.patch`, `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch` |
| in this build | yes |

**What it does.** Query and edit JSON: `-g PATH` for a value, `-k`/`-t`/`-n` for keys/type/length, `-c` to validate, `--gron`/`--ungron` for greppable flattening, and `--set`/`--delete` with `--dry-run` for in-place edits.

```
[-f FILE] [-g PATH] [-k] [-t] [-n] [-c] [--gron|--ungron] [--set|--delete --value V] [--format json]
Query a JSON document


-f FILE	Read FILE (default: stdin)
-g PATH	Print the value at .a.b[2]
-k	With -g, list an object's keys
-t	With -g, print the type
-n	With -g, print the length or element count
-c	Validate only; print nothing on success
--gron		Flatten JSON into greppable path = value lines
--ungron	Reconstruct JSON from gron path = value lines
--set		Write: set .path to --value STR or --json-value JSON
--delete	Write: remove the member at .path
--dry-run	With --set/--delete, print the document, write nothing
--format json	Structured output (schema 1)
Writing is guarded: the document is parsed first, a missing parent
aborts with NOT_FOUND, and the file is replaced by temp+rename.
```

**How it does it.** Parses with the vendored jq-compatible reader, evaluates the path expression, and for writes re-serialises the document through the atomic write path so a failed edit cannot truncate the file.

Shared components: `json_write.h`, `json_read.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Most JSON work is a path lookup or a one-field change. Doing that without a parser library, and safely for writes, removes the usual `sed`-on-JSON accident.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md). Links the same components as `log`, `peek`, `run`.

## `link`

| | |
|---|---|
| source | `src/coreutils/link.c` |
| ownership | stock busybox |
| config | `LINK` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FILE LINK

```
FILE LINK
Create hard LINK to FILE
```

**How it does it.** The implementation is `src/coreutils/link.c` (39 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/architecture/syntax-check-exact-engines-with-grammar-fallback.md`](../../architecture/syntax-check-exact-engines-with-grammar-fallback.md), [`docs/decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md`](../../decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md), [`docs/discoveries/ip-on-darwin-one-kconfig-gate-plus-getifaddrs-and-net-rt-dump.md`](../../discoveries/ip-on-darwin-one-kconfig-gate-plus-getifaddrs-and-net-rt-dump.md), [`docs/discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md`](../../discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md), [`docs/gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md`](../../gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md).

## `ln`

| | |
|---|---|
| source | `src/coreutils/ln.c` |
| ownership | this fork |
| config | `LN` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0029-ln-relative.patch`, `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Create a link LINK or DIR/TARGET to the specified TARGET(s)

```
[-sfnbrtv] [-S SUF] TARGET... LINK|DIR
Create a link LINK or DIR/TARGET to the specified TARGET(s)


-s	Make symlinks instead of hardlinks
-f	Remove existing destinations
-n	Don't dereference symlinks - treat like normal file
-b	Make a backup of the target (if exists) before link operation
-S SUF	Use suffix instead of ~ when making backup files
-T	Treat LINK as a file, not DIR
-r	Create symlinks relative to the link location
-v	Verbose
```

**How it does it.** The implementation is `src/coreutils/ln.c` (328 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/rosetta-reports-the-interpreter-as-comm-so-pidof-misses-scripts.md`](../../discoveries/rosetta-reports-the-interpreter-as-comm-so-pidof-misses-scripts.md), [`docs/gotchas/darwin-pgrep-is-built-but-x-never-matches-argv-is-pre-joined.md`](../../gotchas/darwin-pgrep-is-built-but-x-never-matches-argv-is-pre-joined.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/instructions/testing-the-linux-binaries-containers-and-utm-vms.md`](../../instructions/testing-the-linux-binaries-containers-and-utm-vms.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `log`

| | |
|---|---|
| source | `src/coreutils/run.c` |
| ownership | this fork |
| config | `RUN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0008-agent-ops-run.patch`, `0023-idle-deadline-counts-cpu.patch`, `0037-tier1-run-log-edit-fixes.patch`, `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0053-virtiofs-dirwalk-buffers-and-sqlite.patch`, `0083-security-hardening-patchapply-run-job-bat-git-rg.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0138-four-platform-test-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0150-run-validate-numeric-options.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch`, `0170-clip-term-terminal-contract.patch` |
| tests | `tests/cov-git-read-deep.sh` |
| in this build | yes |

**What it does.** Reads back a captured run: `--lines`, `--match`, `--context`, `--stream stdout|stderr|timeline`, `--meta` for the metadata, `--max-bytes` for a budget, and the run id as the only argument.

```
[-D DIR] RUN [OPTIONS]
Print part of a captured run's output
-l, --lines A:B		Line range, 1-based inclusive
-m, --match STR		Lines containing STR (literal)
-c, --context N		Context around matches (default 3)
-s, --stream WHICH	stdout (default), stderr, timeline or both
-M, --meta		Print the run metadata only
--diff R1:R2	Compare the stdout of two runs
--diff-timeline R1:R2	Compare two runs by shape (lines, gaps, duration)
-S, --since SECS	Timeline from this offset
-U, --until SECS	Timeline up to this offset
-G, --around-gap SECS	The widest silences (see --limit)
-N, --limit N		How many gaps --around-gap reports (default 3)
-P, --sample N		First N and last N lines of a stream
-Z, --summary		One-line digest: lines, gaps, stderr, exit
-K, --marks		Named events recorded by 'mark' (see mark --help)
--follow		Wait for new bytes, --wait-for match, or run exit
--from-byte N		Start --follow at byte offset N
--wait-for STR		With --follow, return when literal STR appears
-V, --verify		Re-hash a run's artifacts and compare them with
the digests recorded at the end of the run
(exit 1 on any difference; no RUN = every run)
--timeout SECS		With --follow, max seconds to wait (default 20)
-B, --max-bytes N	Output budget (default 12000)
-D, --dir PATH		Artifact root
-F, --format FMT	text (default) or json
```

**How it does it.** The run directory holds the two streams as separate files plus a metadata file; `log` re-reads them by offset and interleaves them by timestamp when `--stream timeline` is asked for. Nothing is re-executed, so querying a run is as cheap as reading a file and always describes the run that actually happened.

Shared components: `json_write.h`, `gitignore.h`. Platform conditionals: `_WIN32` (13), `__linux__` (7), `__APPLE__/darwin` (10), `__FreeBSD__` (5). JSON it emits declares schema 1.

**Why that is useful.** A test harness, an agent or a person needs to ask a different question of the same output an hour later. Re-running to answer it is both slow and dishonest — the second run is a different run.

**How it fails.** Exit codes the source returns: `0`, `1`, `126`, `2`, `3`, `5`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md`](../../architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md). Links the same components as `json`, `peek`, `run`.

## `logname`

| | |
|---|---|
| source | `src/coreutils/logname.c` |
| ownership | stock busybox |
| config | `LOGNAME` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print the name of the current user

```
Print the name of the current user
```

**How it does it.** The implementation is `src/coreutils/logname.c` (60 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `ls`

| | |
|---|---|
| source | `src/coreutils/ls.c` |
| ownership | this fork |
| config | `LS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0003-gnu-long-options.patch`, `0126-win32-single-binary-support.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh`, `tests/tree-proc-color.sh` |
| in this build | yes |

**What it does.** Busybox `ls`, patched here: the option set and output formats the belt expects.

```
[-1AaCxd
IF_FEATURE_LS_FOLLOWLINKS("LH")
IF_FEATURE_LS_RECURSIVE("R")
IF_FEATURE_LS_FILETYPES("Fp") "lins
IF_FEATURE_HUMAN_READABLE("h")
IF_FEATURE_LS_SORTFILES("rSXv")
IF_FEATURE_LS_TIMESTAMPS("ctu")
IF_SELINUX("kZ") "]
IF_FEATURE_LS_WIDTH(" [-w WIDTH]") " [FILE]...
List directory contents


-1	One column output
-a	Include names starting with .
-A	Like -a, but exclude . and ..
```

**How it does it.** Directory read with `readdir`/`stat`, sorted per the options, formatted per the output mode.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** It is the universal file listing; the fork's changes align its quoting and timestamps with what scripts expect.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/README.md`](../../README.md), [`docs/decisions/brief-beats-a-format-registry-with-six-primitives.md`](../../decisions/brief-beats-a-format-registry-with-six-primitives.md), [`docs/discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md`](../../discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md`](../../discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md).

## `md5sum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " MD5 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `mkdir`

| | |
|---|---|
| source | `src/coreutils/mkdir.c` |
| ownership | stock busybox |
| config | `MKDIR` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Create DIRECTORY

```
[-m MODE] [-p] DIRECTORY...
Create DIRECTORY


-m MODE	Mode
-p	No error if exists; make parent directories as needed
IF_SELINUX(

-Z	Set security context
)
```

**How it does it.** The implementation is `src/coreutils/mkdir.c` (103 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md`](../../discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md), [`docs/gotchas/a-test-server-outliving-its-bash-call.md`](../../gotchas/a-test-server-outliving-its-bash-call.md), [`docs/gotchas/concurrent-runs-share-an-artifact-id-unless-mkdir-claims-it.md`](../../gotchas/concurrent-runs-share-an-artifact-id-unless-mkdir-claims-it.md), [`docs/gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md`](../../gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md).

## `mkfifo`

| | |
|---|---|
| source | `src/coreutils/mkfifo.c` |
| ownership | stock busybox |
| config | `MKFIFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Create named pipe

```
[-m MODE] " IF_SELINUX("[-Z] ") "NAME
Create named pipe


-m MODE	Mode (default a=rw)
IF_SELINUX(

-Z	Set security context
)
```

**How it does it.** The implementation is `src/coreutils/mkfifo.c` (58 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md`](../../gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `mknod`

| | |
|---|---|
| source | `src/coreutils/mknod.c` |
| ownership | stock busybox |
| config | `MKNOD` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Create a special file (block, character, or pipe)

```
[-m MODE] " IF_SELINUX("[-Z] ") "NAME TYPE [MAJOR MINOR]
Create a special file (block, character, or pipe)


-m MODE	Creation mode (default a=rw)
IF_SELINUX(

-Z	Set security context
)

TYPE:
b	Block device
c or u	Character device
p	Named pipe (MAJOR MINOR must be omitted)
```

**How it does it.** The implementation is `src/coreutils/mknod.c` (88 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (1).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md`](../../gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `mktemp`

| | |
|---|---|
| source | `src/coreutils/mktemp.c` |
| ownership | this fork |
| config | `MKTEMP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Create a temporary file with name based on TEMPLATE and print its name.

```
[-dt] [-p DIR] [TEMPLATE]
Create a temporary file with name based on TEMPLATE and print its name.

TEMPLATE must end with XXXXXX (e.g. [/dir/]nameXXXXXX).

Without TEMPLATE, -t tmp.XXXXXX is assumed.


-d	Make directory, not file
-q	Fail silently on errors
-t	Prepend base directory name to TEMPLATE
-p DIR	Use DIR as a base directory (implies -t)
-u	Do not create anything; print a name
--suffix=SUF	Append SUF to the name
Base directory is: -p DIR, else $TMPDIR, else /tmp
```

**How it does it.** The implementation is `src/coreutils/mktemp.c` (146 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/test-harness.md`](../../reference/components/test-harness.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `mv`

| | |
|---|---|
| source | `src/coreutils/mv.c` |
| ownership | stock busybox |
| config | `MV` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** or: mv [-fin] SOURCE... { -t DIRECTORY | DIRECTORY }

```
[-finT] SOURCE DEST

or: mv [-fin] SOURCE... { -t DIRECTORY | DIRECTORY }
Rename SOURCE to DEST, or move SOURCEs to DIRECTORY


-f	Don't prompt before overwriting
-i	Interactive, prompt before overwrite
-n	Don't overwrite an existing file
-T	Refuse to move if DEST is a directory
-t DIR	Move all SOURCEs into DIR
```

**How it does it.** The implementation is `src/coreutils/mv.c` (191 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/gen-build-files-from-the-repo-root-writes-an-empty-applets-h.md`](../../gotchas/gen-build-files-from-the-repo-root-writes-an-empty-applets-h.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `nice`

| | |
|---|---|
| source | `src/coreutils/nice.c` |
| ownership | stock busybox |
| config | `NICE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Change scheduling priority, run PROG

```
[-n ADJUST] [PROG ARGS]
Change scheduling priority, run PROG


-n ADJUST	Adjust priority by ADJUST
```

**How it does it.** The implementation is `src/coreutils/nice.c` (68 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `nl`

| | |
|---|---|
| source | `src/coreutils/nl.c` |
| ownership | stock busybox |
| config | `NL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Write FILEs to standard output with line numbers added

```
[OPTIONS] [FILE]...
Write FILEs to standard output with line numbers added


-b STYLE	Which lines to number - a: all, t: nonempty, n: none
```

**How it does it.** The implementation is `src/coreutils/nl.c` (83 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `nohup`

| | |
|---|---|
| source | `src/coreutils/nohup.c` |
| ownership | stock busybox |
| config | `NOHUP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** PROG ARGS

```
PROG ARGS
Run PROG immune to hangups, with output to a non-tty
```

**How it does it.** The implementation is `src/coreutils/nohup.c` (98 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md`](../../instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `nproc`

| | |
|---|---|
| source | `src/coreutils/nproc.c` |
| ownership | stock busybox |
| config | `NPROC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** "IF_LONG_OPTS("[--all] [--ignore=N]")

```
"IF_LONG_OPTS("[--all] [--ignore=N]")


Print number of available CPUs
IF_LONG_OPTS(



--all		Number of installed CPUs
--ignore=N	Exclude N CPUs
)
```

**How it does it.** The implementation is `src/coreutils/nproc.c` (72 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `od`

| | |
|---|---|
| source | `src/coreutils/od.c` |
| ownership | stock busybox |
| config | `OD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh`, `tests/cov-wave2-surgical.sh` |
| in this build | yes |

**What it does.** Print FILE (or stdin) unambiguously, as octal bytes by default

```
[-abcdeFfhiloxsv] [FILE]
Print FILE (or stdin) unambiguously, as octal bytes by default
#endif
```

**How it does it.** The implementation is `src/coreutils/od.c` (266 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `dump.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md`](../../decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/instructions/xxd-the-advertised-surface-is-byte-exact-s-at-exactly-eof-used.md`](../../instructions/xxd-the-advertised-surface-is-byte-exact-s-at-exactly-eof-used.md).

## `paste`

| | |
|---|---|
| source | `src/coreutils/paste.c` |
| ownership | stock busybox |
| config | `PASTE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Paste lines from each input file, separated with tab

```
[-d LIST] [-s] [FILE]...
Paste lines from each input file, separated with tab


-d LIST	Use delimiters from LIST, not tab
-s      Serial: one file at a time
```

**How it does it.** The implementation is `src/coreutils/paste.c` (152 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `peek`

| | |
|---|---|
| source | `src/coreutils/peek.c` |
| ownership | this fork |
| config | `PEEK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0006-agent-ops-core.patch`, `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch`, `0153-refuse-non-regular-inputs.patch` |
| tests | `tests/llm-support.sh`, `tests/security-boundaries.sh` |
| in this build | yes |

**What it does.** Reads a file with numbered lines, an explicit byte budget, and the file's sha256 taken from the same bytes that were printed. `lines=A:B|A:+N|A|:B`, `around=<literal>` (with `context`, or asymmetric `before`/`after`), `regex=true`, `from_byte` to continue where a truncated read stopped.

```
[OPTIONS] FILE...
Print numbered lines of FILE with an explicit byte budget
-l, --lines RANGE	Lines (1-based): A:B, A:+N, A, :B (repeatable)
-a, --around STRING	Print windows around each literal STRING match
-c, --context N|B:A	Context lines for -a (default 10; or BEFORE:AFTER)
-b, --before N		Lines before each -a match (overrides -c)
-A, --after N		Lines after each -a match (overrides -c)
-r, --regex		Treat -a as a POSIX extended regex
-F, --from-byte N	Start at byte offset N (continuation)
-B, --max-bytes N	Byte budget for content (default 16384)
-M, --max-file-bytes N	Refuse files larger than N bytes (default 33554432)
-R, --request FILE	Batch request (JSON)
-p, --preview		Hex preview of binary files
-e, --eol		Report line endings (lf, crlf, mixed, none)
--diff HASH		Exit 1 unless FILE still hashes to HASH (sha256:HEX)
--follow SECS	Tail FILE from --from-byte for SECS seconds (1..86400)
-f, --format FMT	Output format: text (default) or json
Exit: 0 ok, 1 operation failed, 2 usage error
truncated=true" comes with next=--from-byte N; nothing is skipped.
```

**How it does it.** Opens the file, hashes exactly the byte range it returns, and reports `next` as a byte offset when the budget cuts the view, so nothing is skipped and a second call continues rather than restarts. Binary files are reported, not dumped.

Shared components: `json_write.h`, `json_read.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Reading a file to edit it needs three things at once: the lines, a guarantee about which version you saw, and a bound on how much comes back. The hash is what makes a later `replace` refuse a file that changed underneath the edit.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md). Links the same components as `json`, `log`, `run`.

## `printenv`

| | |
|---|---|
| source | `src/coreutils/printenv.c` |
| ownership | stock busybox |
| config | `PRINTENV` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/ash-nofork.sh`, `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print environment VARIABLEs.

```
[VARIABLE]...
Print environment VARIABLEs.

If no VARIABLE specified, print all.
```

**How it does it.** The implementation is `src/coreutils/printenv.c` (59 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `printf`

| | |
|---|---|
| source | `src/coreutils/printf.c` |
| ownership | this fork |
| config | `PRINTF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FORMAT [ARG]...

```
FORMAT [ARG]...
Format and print ARG(s) according to FORMAT (a-la C printf)
```

**How it does it.** The implementation is `src/coreutils/printf.c` (480 lines); it reaches the operating system through fcntl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/decisions/darwin-builds-drop-oz-for-o2-mcpu-apple-m1-and-pcre2-jit-needs.md`](../../decisions/darwin-builds-drop-oz-for-o2-mcpu-apple-m1-and-pcre2-jit-needs.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md).

## `pwd`

| | |
|---|---|
| source | `src/coreutils/pwd.c` |
| ownership | stock busybox |
| config | `PWD` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print the full filename of the current working directory

```
Print the full filename of the current working directory
```

**How it does it.** The implementation is `src/coreutils/pwd.c` (93 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/gotchas/fail-open-options-and-the-wedge-nothing-unwedges.md`](../../gotchas/fail-open-options-and-the-wedge-nothing-unwedges.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `readlink`

| | |
|---|---|
| source | `src/coreutils/readlink.c` |
| ownership | stock busybox |
| config | `READLINK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_READLINK_FOLLOW("[-fnv] ")

```
IF_FEATURE_READLINK_FOLLOW("[-fnv] ")
IF_NOT_FEATURE_READLINK_FOLLOW("[-n] ")
FILE
Display the value of a symlink" 
-n	Don't add newline
IF_FEATURE_READLINK_FOLLOW(

-f	Canonicalize by following all symlinks
-v	Verbose
)
```

**How it does it.** The implementation is `src/coreutils/readlink.c` (94 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/gotchas/four-applet-quirks-found-by-applet-behavior-250.md`](../../gotchas/four-applet-quirks-found-by-applet-behavior-250.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/instructions/blueteam-proofs-without-mutation-and-socket-to-binary-mapping.md`](../../instructions/blueteam-proofs-without-mutation-and-socket-to-binary-mapping.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `realpath`

| | |
|---|---|
| source | `src/coreutils/realpath.c` |
| ownership | this fork |
| config | `REALPATH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Print absolute pathnames of FILEs

```
[-em] [--relative-to=DIR] FILE...
Print absolute pathnames of FILEs
-e	All path components must exist
-m	Resolve as far as possible, missing components allowed
--relative-to=DIR	Print paths relative to DIR
```

**How it does it.** The implementation is `src/coreutils/realpath.c` (213 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/gotchas/four-applet-quirks-found-by-applet-behavior-250.md`](../../gotchas/four-applet-quirks-found-by-applet-behavior-250.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `rm`

| | |
|---|---|
| source | `src/coreutils/rm.c` |
| ownership | stock busybox |
| config | `RM` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Remove (unlink) FILEs

```
[-irf] FILE...
Remove (unlink) FILEs


-i	Always prompt before removing
-f	Never prompt
-R,-r	Recurse
```

**How it does it.** The implementation is `src/coreutils/rm.c` (76 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md`](../../gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md), [`docs/gotchas/gen-build-files-from-the-repo-root-writes-an-empty-applets-h.md`](../../gotchas/gen-build-files-from-the-repo-root-writes-an-empty-applets-h.md), [`docs/gotchas/run-hands-the-record-to-the-process-it-records.md`](../../gotchas/run-hands-the-record-to-the-process-it-records.md), [`docs/gotchas/unzip-l-lies-about-zip64-sizes-new-applets-need-the-build-dir.md`](../../gotchas/unzip-l-lies-about-zip64-sizes-new-applets-need-the-build-dir.md), [`docs/instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md`](../../instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md), [`docs/instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md`](../../instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md).

## `rmdir`

| | |
|---|---|
| source | `src/coreutils/rmdir.c` |
| ownership | stock busybox |
| config | `RMDIR` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Remove DIRECTORY if it is empty

```
[-p] DIRECTORY...
Remove DIRECTORY if it is empty


-p	Include parents
IF_LONG_OPTS(

--ignore-fail-on-non-empty
)
```

**How it does it.** The implementation is `src/coreutils/rmdir.c` (95 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/gotchas/plugin-reported-busybox-defects-prune-unzip-and-a-withdrawn.md`](../../gotchas/plugin-reported-busybox-defects-prune-unzip-and-a-withdrawn.md), [`docs/instructions/run-prune-keeps-only-the-newest-n-runs.md`](../../instructions/run-prune-keeps-only-the-newest-n-runs.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `run`

| | |
|---|---|
| source | `src/coreutils/run.c` |
| ownership | this fork |
| config | `RUN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0008-agent-ops-run.patch`, `0023-idle-deadline-counts-cpu.patch`, `0037-tier1-run-log-edit-fixes.patch`, `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0053-virtiofs-dirwalk-buffers-and-sqlite.patch`, `0083-security-hardening-patchapply-run-job-bat-git-rg.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0138-four-platform-test-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0150-run-validate-numeric-options.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch`, `0170-clip-term-terminal-contract.patch` |
| tests | `tests/cov-editors-vi-awk-sed.sh`, `tests/cov-pty-interactive.sh`, `tests/cov-run-log-job.sh`, `tests/cov-shell-lineedit.sh`, `tests/cov-sweep.sh`, `tests/llm-tools-parity.sh`, `tests/pty.sh`, `tests/reaper.sh`, `tests/timeout-resilience.sh`, `tests/tty-clip.sh`, `tests/wg-proxy-wrap.sh`, `tests/wrapper-signals.sh` |
| in this build | yes |

**What it does.** Runs one program under supervision: stdout and stderr captured separately, a deadline, a kill-after grace, an idle-timeout, and a bounded view of what came out (tail, head, or both) plus a machine-readable summary. `log` is its read-back half: same binary, same artifact directory, so a run that happened ten minutes ago can be queried without re-running it.

```
[OPTIONS] -- PROG ARGS...
Run PROG, capture stdout/stderr separately, print a bounded view
-T, --timeout SECS	Kill the process group after SECS
-k, --kill-after SECS	Grace period before SIGKILL (default 2)
-W, --idle-timeout SECS	Kill after SECS with no output and no local
process-group CPU (does not see Docker daemon,
remote SSH/HTTP servers, or detached daemons)
-J, --jsonl		Emit one JSON object per line, as it arrives
--jsonl-chunks		With --jsonl, also flush partial lines on idle
-B, --max-bytes N	View budget (default 12000)
-C, --capture-limit N	Captured bytes per stream (default 64 MiB)
-D, --dir PATH		Artifact root (default $TMPDIR/busybox-run)
--run-dir PATH		Write artifacts directly into PATH
--ready-file FILE	Atomically write run/dir/pgid once started
--ctl PATH		0600 control FIFO (stdin/stdin_raw/eof/sig/resize)
-d, --cwd DIR		Working directory for the child
-s, --shell		Run the rest through sh -c
-i, --stdin FILE	Feed FILE as the child's stdin
--no-stdin		Redirect child stdin to /dev/null (even under --pty)
-P, --pgid		Print the child's process group id
-e, --env NAME=VALUE	Set NAME for the child (repeatable)
-I, --error-ids	Child gets BUSYBOX_ERROR_IDS=1: ids to stdout,
messages to stderr, and "codes" in --format json
-r, --prune N		Keep only the newest N runs
--prune-age SECS	Only prune runs older than SECS
--reap-escaped		Kill what the guest detached into its own session
(by default such processes are named in the record, not killed)
-q, --quiet		Print the captured streams only, no summary
-j, --brief-json	Emit brief's JSON (schema 1) as the body
-n, --stamp-ns	Stamp with 9 digits instead of 6 (the clock is ns)
--stamp MODE		Timestamp format: us (default), ns, ms, or compact
--compact-header	Emit a single-line summary header
-x, --effects		Report files created, changed or removed
under the run's cwd (bounded)
-t, --timestamps	Prefix every line with its time and stream,
in one interleaved stream (dmesg style)
-Y, --pty		Give the child a new pty as its controlling
terminal (0,1,2 on the slave, stderr merged)
--pty-raw		--pty, but with the line discipline raw
--pty-split		--pty, but stderr keeps its own pipe
--pty-size COLSxROWS	Terminal size for the pty (pinned; default: the
parent's terminal, else 80x24)
-b, --brief WHICH	Reduce the view through brief -d:
stdout (default), stderr or both
-F, --format FMT	text (default) or json
Exit: the child's status when it exits on its own, 3 when this
wrapper timed out or was cancelled, 1 when the command could not
be started. `log RUN' prints the bytes this view left out.
```

**How it does it.** Forks the program into its own process group (`setpgid`), reads both pipes with `poll()` on a deadline clock, and writes each stream to a file under a per-run directory (`BUSYBOX_RUN_DIR`), so the child never blocks on a full pipe and the parent never buffers the whole output in memory. A watchdog kills the group with SIGTERM then SIGKILL after `--kill-after`; a `--pty` mode puts stdout on a pseudo-terminal so line-buffered children (and colour) behave as they would by hand. When stdin is empty the child sees end-of-file immediately, which is what makes it safe to run inside a harness that has no keyboard.

Shared components: `json_write.h`, `gitignore.h`. Platform conditionals: `_WIN32` (13), `__linux__` (7), `__APPLE__/darwin` (10), `__FreeBSD__` (5). JSON it emits declares schema 1.

**Why that is useful.** Every other tool in this belt assumes a supervised child: `brief` shrinks what `run` captured, `log` reads it back, `job` keeps it alive, `check` asserts on it. Capturing on disk rather than in a pipe means a 400 MB build log costs disk, not memory, and a crash still leaves the evidence.

**How it fails.** Exit codes the source returns: `0`, `1`, `126`, `2`, `3`, `5`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md). Links the same components as `json`, `log`, `peek`.

## `seq`

| | |
|---|---|
| source | `src/coreutils/seq.c` |
| ownership | this fork |
| config | `SEQ` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0027-seq-format.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Print numbers from FIRST to LAST, in steps of INC.

```
[-w] [-f FMT] [-s SEP] [FIRST [INC]] LAST
Print numbers from FIRST to LAST, in steps of INC.

FIRST, INC default to 1.


-w	Pad with leading zeros
-f FMT	printf(3) format for each number (one % directive)
-s SEP	String separator
```

**How it does it.** The implementation is `src/coreutils/seq.c` (191 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/instructions/agent-ops-test-suite-what-it-covers-and-what-still-fails.md`](../../instructions/agent-ops-test-suite-what-it-covers-and-what-still-fails.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `sha1sum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " SHA1 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `sha256sum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " SHA256 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/the-agy-cache-binary-is-not-an-abi-baseline-it-gets-overwritten.md`](../../gotchas/the-agy-cache-binary-is-not-an-abi-baseline-it-gets-overwritten.md), [`docs/instructions/bench-darwin-sh-measures-launch-latency-without-a-fork-in-the.md`](../../instructions/bench-darwin-sh-measures-launch-latency-without-a-fork-in-the.md).

## `sha384sum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " SHA384 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `sha3sum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[-a BITS] [FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[-a BITS] [FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " SHA3 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)

-a BITS	224 (default), 256, 384, 512
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/four-applet-quirks-found-by-applet-behavior-250.md`](../../gotchas/four-applet-quirks-found-by-applet-behavior-250.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `sha512sum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " SHA512 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `shasum`

| | |
|---|---|
| source | `src/coreutils/md5_sha1_sum.c` |
| ownership | stock busybox |
| config | `MD5SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...

```
IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]...
Print" IF_FEATURE_MD5_SHA1_SUM_CHECK(" or check") " SHA256 checksums
IF_FEATURE_MD5_SHA1_SUM_CHECK( 
-c	Check sums against list in FILEs
-s	Don't output anything, status code shows success
-w	Warn about improperly formatted checksum lines
)
```

**How it does it.** The implementation is `src/coreutils/md5_sha1_sum.c` (401 lines); it reaches the operating system through SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md`](../../decisions/alias-names-belong-in-the-plan-as-wave-0-one-applet-line-and.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md), [`docs/discoveries/gitignored-artifacts-still-upload-as-release-assets-repo-is.md`](../../discoveries/gitignored-artifacts-still-upload-as-release-assets-repo-is.md), [`docs/discoveries/the-bash-wrapper-costs-10-ms-per-call-and-what-buys-it-back.md`](../../discoveries/the-bash-wrapper-costs-10-ms-per-call-and-what-buys-it-back.md), [`docs/gotchas/darwin-hides-clock-monotonic-raw-so-ns-stamps-fell-back-to-1us.md`](../../gotchas/darwin-hides-clock-monotonic-raw-so-ns-stamps-fell-back-to-1us.md), [`docs/instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md`](../../instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md).

## `shred`

| | |
|---|---|
| source | `src/coreutils/shred.c` |
| ownership | stock busybox |
| config | `SHRED` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Overwrite/delete FILEs

```
[-fuz] [-n N] [-s SIZE] FILE...
Overwrite/delete FILEs


-f	Chmod to ensure writability
-s SIZE	Size to write
-n N	Overwrite N times (default 3)
-z	Final overwrite with zeros
-u	Remove file
```

**How it does it.** The implementation is `src/coreutils/shred.c` (111 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `shuf`

| | |
|---|---|
| source | `src/coreutils/shuf.c` |
| ownership | stock busybox |
| config | `SHUF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Randomly permute lines

```
[-n NUM] [-o FILE] [-z] [FILE | -e [ARG...] | -i L-H]
Randomly permute lines


-n NUM	Output at most NUM lines
-o FILE	Write to FILE, not standard output
-z	NUL terminated output
-e	Treat ARGs as lines
-i L-H	Treat numbers L-H as lines
```

**How it does it.** The implementation is `src/coreutils/shuf.c` (221 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `sleep`

| | |
|---|---|
| source | `src/coreutils/sleep.c` |
| ownership | stock busybox |
| config | `SLEEP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/agent-ops-sweep.sh`, `tests/agent-ops.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-util-linux-procps.sh`, `tests/strace-ptrace.sh`, `tests/timeout-resilience-matrix.sh`, `tests/timeout-resilience.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_FANCY_SLEEP("[") "N" IF_FEATURE_FANCY_SLEEP("]...")

```
IF_FEATURE_FANCY_SLEEP("[") "N" IF_FEATURE_FANCY_SLEEP("]...")


IF_NOT_FEATURE_FANCY_SLEEP("Pause for N seconds")
IF_FEATURE_FANCY_SLEEP(
Pause for a time equal to the total of the args given, where each arg can

have an optional suffix of (s)econds, (m)inutes, (h)ours, or (d)ays")
```

**How it does it.** The implementation is `src/coreutils/sleep.c` (103 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/top-on-darwin-memory-from-three-counters-and-why-stat-shows-r.md`](../../discoveries/top-on-darwin-memory-from-three-counters-and-why-stat-shows-r.md), [`docs/gotchas/darwin-pgrep-is-built-but-x-never-matches-argv-is-pre-joined.md`](../../gotchas/darwin-pgrep-is-built-but-x-never-matches-argv-is-pre-joined.md), [`docs/gotchas/fail-open-options-and-the-wedge-nothing-unwedges.md`](../../gotchas/fail-open-options-and-the-wedge-nothing-unwedges.md), [`docs/gotchas/four-applet-quirks-found-by-applet-behavior-250.md`](../../gotchas/four-applet-quirks-found-by-applet-behavior-250.md), [`docs/gotchas/fuser-on-darwin-plus-two-traps-a-comment-containing-and-self.md`](../../gotchas/fuser-on-darwin-plus-two-traps-a-comment-containing-and-self.md).

## `sort`

| | |
|---|---|
| source | `src/coreutils/sort.c` |
| ownership | this fork |
| config | `SORT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0003-gnu-long-options.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-run-log-job.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_SORT_BIG("ghMcszbdfiokt] [-o FILE] [-k START[.OFS][OPTS][,END[.OFS][OPTS]] [-t CHAR")

```
[-nru
IF_FEATURE_SORT_BIG("ghMcszbdfiokt] [-o FILE] [-k START[.OFS][OPTS][,END[.OFS][OPTS]] [-t CHAR")
] [FILE]...
Sort lines of text

IF_FEATURE_SORT_BIG(

-o FILE	Output to FILE
-c	Check whether input is sorted
-b	Ignore leading blanks
-f	Ignore case
-i	Ignore unprintable characters
-d	Dictionary order (blank or alphanumeric only)
)
```

**How it does it.** The implementation is `src/coreutils/sort.c` (689 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md), [`docs/discoveries/the-linux-macos-behaviour-gaps-hide-in-have-undefs-and-off-by.md`](../../discoveries/the-linux-macos-behaviour-gaps-hide-in-have-undefs-and-off-by.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `split`

| | |
|---|---|
| source | `src/coreutils/split.c` |
| ownership | this fork |
| config | `SPLIT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[OPTIONS] [INPUT [PREFIX]]
	-b N[k|m]	Split by N (kilo|mega)bytes
-l N		Split by N lines
-a N		Use N letters as suffix
-d  		Use numeric, not alphabetic, suffixes
```

**How it does it.** The implementation is `src/coreutils/split.c` (186 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `stat`

| | |
|---|---|
| source | `src/coreutils/stat.c` |
| ownership | this fork |
| config | `STAT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0002-darwin-port.patch`, `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Display file

```
[-lt"IF_FEATURE_STAT_FILESYSTEM("f")"] "IF_FEATURE_STAT_FORMAT("[-c FMT] ")"FILE...
Display file
IF_FEATURE_STAT_FILESYSTEM(" (default) or filesystem")
 status

IF_FEATURE_STAT_FORMAT(

-c FMT	Use the specified format
)
IF_FEATURE_STAT_FILESYSTEM(

-f	Display filesystem status
)

-L	Follow links
-t	Terse display
IF_SELINUX(

-Z	Print security context
)
IF_FEATURE_STAT_FORMAT(

FMT sequences"IF_FEATURE_STAT_FILESYSTEM(" for files")":

 %a	Access rights in octal

 %A	Access rights in human readable form

 %b	Number of blocks allocated (see %B)

 %B	Size in bytes of each block reported by %b

 %d	Device number in decimal

 %D	Device number in hex

 %f	Raw mode in hex

 %F	File type

 %g	Group ID

 %G	Group name

 %h	Number of hard links

 %i	Inode number

 %n	File name

 %N	File name, with -> TARGET if symlink

 %o	I/O block size

 %s	Total size in bytes

 %t	Major device type in hex

 %T	Minor device type in hex

 %u	User ID

 %U	User name

 %x	Time of last access

 %X	Time of last access as seconds since Epoch

 %y	Time of last modification

 %Y	Time of last modification as seconds since Epoch

 %z	Time of last change

 %Z	Time of last change as seconds since Epoch

IF_FEATURE_STAT_FILESYSTEM(

FMT sequences for file systems:

 %a	Free blocks available to non-superuser

 %b	Total data blocks

 %c	Total file nodes

 %d	Free file nodes

 %f	Free blocks

IF_SELINUX(
 %C	Security context in selinux

)
 %i	File System ID in hex

 %l	Maximum length of filenames

 %n	File name

 %s	Block size (for faster transfer)

 %S	Fundamental block size (for block counts)

 %t	Type in hex

 %T	Type in human readable form
)
)
```

**How it does it.** The implementation is `src/coreutils/stat.c` (841 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (5), `__APPLE__/darwin` (2), `__FreeBSD__` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bd-leases-batch-and-prek-builtins-round-three.md`](../../architecture/bd-leases-batch-and-prek-builtins-round-three.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md).

## `stty`

| | |
|---|---|
| source | `src/coreutils/stty.c` |
| ownership | stock busybox |
| config | `STTY` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-pty-interactive.sh`, `tests/cov-stty-sv.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Without arguments, prints baud rate, line discipline,

```
[-a|g] [-F DEVICE] [SETTING]...
Without arguments, prints baud rate, line discipline,

and deviations from stty sane


-F DEVICE	Open device instead of stdin
-a		Print all current settings in human-readable form
-g		Print in stty-readable form
[SETTING]	See manpage
```

**How it does it.** The implementation is `src/coreutils/stty.c` (1560 lines); it reaches the operating system through ioctl(2), termios(3).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (3).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md`](../../architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md), [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md`](../../gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md), [`docs/instructions/coverage-runs-measured-with-xcrun-and-gated-by-scripts-coverage.md`](../../instructions/coverage-runs-measured-with-xcrun-and-gated-by-scripts-coverage.md), [`docs/instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md`](../../instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md), [`docs/instructions/the-pty-suite-100-checks-four-targets-100-100-or-it-is-a.md`](../../instructions/the-pty-suite-100-checks-four-targets-100-100-or-it-is-a.md).

## `sum`

| | |
|---|---|
| source | `src/coreutils/sum.c` |
| ownership | stock busybox |
| config | `SUM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Checksum and count the blocks in a file

```
[-rs] [FILE]...
Checksum and count the blocks in a file


-r	Use BSD sum algorithm (1K blocks)
-s	Use System V sum algorithm (512byte blocks)
```

**How it does it.** The implementation is `src/coreutils/sum.c` (118 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `sync`

| | |
|---|---|
| source | `src/coreutils/sync.c` |
| ownership | stock busybox |
| config | `SYNC` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** "IF_FEATURE_SYNC_FANCY("[-df] [FILE]...")

```
"IF_FEATURE_SYNC_FANCY("[-df] [FILE]...")


IF_NOT_FEATURE_SYNC_FANCY(
Write all buffered blocks to disk
)
IF_FEATURE_SYNC_FANCY(
Write all buffered blocks (in FILEs) to disk
-d	Avoid syncing metadata
-f	Sync filesystems underlying FILEs
)
```

**How it does it.** The implementation is `src/coreutils/sync.c` (140 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md`](../../decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md), [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `tac`

| | |
|---|---|
| source | `src/coreutils/tac.c` |
| ownership | stock busybox |
| config | `TAC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Concatenate FILEs and print them in reverse

```
[FILE]...
Concatenate FILEs and print them in reverse
```

**How it does it.** The implementation is `src/coreutils/tac.c` (117 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `tail`

| | |
|---|---|
| source | `src/coreutils/tail.c` |
| ownership | stock busybox |
| config | `TAIL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print last 10 lines of FILEs (or stdin) to.

```
[OPTIONS] [FILE]...
Print last 10 lines of FILEs (or stdin) to.

With more than one FILE, precede each with a filename header.


-c [+]N[bkm]	Print last N bytes
-n N[bkm]	Print last N lines
-n +N[bkm]	Start on Nth line and print the rest
(b:*512 k:*1024 m:*1024^2)
IF_FEATURE_FANCY_TAIL(

-q		Never print headers
-v		Always print headers
)

-f		Print data as file grows
IF_FEATURE_FANCY_TAIL(

-F		Same as -f, but keep retrying
-s SECONDS	Wait SECONDS between reads with -f
)
```

**How it does it.** The implementation is `src/coreutils/tail.c` (421 lines); it reaches the operating system through /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/a-nonzero-exit-is-not-a-hang-test-watchdog-sigkills-create.md`](../../gotchas/a-nonzero-exit-is-not-a-hang-test-watchdog-sigkills-create.md), [`docs/gotchas/run-release-suites-detached-to-a-file-agent-ops-deep-now-takes.md`](../../gotchas/run-release-suites-detached-to-a-file-agent-ops-deep-now-takes.md), [`docs/instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md`](../../instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md), [`docs/instructions/peek-follow-is-a-bounded-tail-f.md`](../../instructions/peek-follow-is-a-bounded-tail-f.md).

## `tee`

| | |
|---|---|
| source | `src/coreutils/tee.c` |
| ownership | stock busybox |
| config | `TEE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Copy stdin to each FILE, and also to stdout

```
[-ai] [FILE]...
Copy stdin to each FILE, and also to stdout


-a	Append to the given FILEs, don't overwrite
-i	Ignore interrupt signals (SIGINT)
```

**How it does it.** The implementation is `src/coreutils/tee.c` (153 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `test`

| | |
|---|---|
| source | `src/coreutils/test.c` |
| ownership | this fork |
| config | `TEST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0079-ash-regex-rematch-arrays-mapfile.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/coreutils/test.c` (1050 lines); it reaches the operating system through regcomp(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md`](../../discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md), [`docs/instructions/reference-docs-generated-verified-and-gated.md`](../../instructions/reference-docs-generated-verified-and-gated.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `timeout`

| | |
|---|---|
| source | `src/coreutils/timeout.c` |
| ownership | this fork |
| config | `TIMEOUT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/applet-behavior-250.sh`, `tests/cov-agent-utils.sh`, `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-editors-vi-awk-sed.sh`, `tests/cov-gap-fill.sh`, `tests/cov-pty-interactive.sh`, `tests/cov-util-linux-procps.sh`, `tests/pty.sh`, `tests/streams.sh` |
| in this build | yes |

**What it does.** Run PROG. Send SIG to it if it is not gone in SECS seconds.

```
[-s SIG] [-k KILL_SECS] SECS PROG ARGS
Run PROG. Send SIG to it if it is not gone in SECS seconds.

Default SIG: TERM.
If it still exists in KILL_SECS seconds, send KILL.
```

**How it does it.** The implementation is `src/coreutils/timeout.c` (196 lines); it reaches the operating system through vfork(2), fork(2), waitpid(2), kill(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `124`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/the-linux-session-runs-in-a-seccomp-sandbox.md`](../../architecture/the-linux-session-runs-in-a-seccomp-sandbox.md), [`docs/decisions/agent-features-plan-lives-at-repo-root-and-reserves-patch-0006.md`](../../decisions/agent-features-plan-lives-at-repo-root-and-reserves-patch-0006.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/bd-ready-json-and-why-bd-parity-skips.md`](../../discoveries/bd-ready-json-and-why-bd-parity-skips.md).

## `toml`

| | |
|---|---|
| source | `src/coreutils/toml.c` |
| ownership | this fork |
| config | `TOML` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0039-tier3-coding-agent-applets.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0153-refuse-non-regular-inputs.patch` |
| tests | `tests/cov-data-formats.sh` |
| in this build | yes |

**What it does.** Query, convert and edit TOML documents.

```
[-f FILE] [-g PATH] [-k] [-t] [-n] [-c] [--set --value V|--raw V] [--delete] [--dry-run] [-F FMT]
Query, validate, convert, or edit a TOML document
-f, --file FILE		Input file (default: stdin)
-g, --get PATH		Select value at .a.b[0] (or a.b)
-k, --keys		List keys of selected table
-t, --type		Print type of selected value
-n, --length		Print length/element count
-c, --check		Validate syntax only
--set			Set PATH to --value STR or --raw TOML_VAL
--value STR		String value for --set
--raw VAL		Raw TOML literal for --set (int/bool/array)
--delete		Remove key at PATH
--dry-run		With --set/--delete, print result without writing
-F, --format FMT	text (default) or json
```

**How it does it.** A parser in the applet produces the shared value model; writes go through the atomic path.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** TOML is where most modern tool configuration lives; editing it by hand in a script is the usual way to corrupt it.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/json.md`](../../reference/components/json.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md). Links the same components as `json`, `log`, `peek`.

## `touch`

| | |
|---|---|
| source | `src/coreutils/touch.c` |
| ownership | this fork |
| config | `TOUCH` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_TOUCH_SUSV3(" [-d DATE] [-t DATE] [-r FILE]")

```
[-ch" IF_FEATURE_TOUCH_SUSV3("am") "]
IF_FEATURE_TOUCH_SUSV3(" [-d DATE] [-t DATE] [-r FILE]")
 FILE...
Update mtime of FILEs


-c	Don't create files
-h	Don't follow links
IF_FEATURE_TOUCH_SUSV3(

-a	Change only atime
-m	Change only mtime
-d DT	Date/time to use
-t DT	Date/time to use
-r FILE	Use FILE's date/time
)
```

**How it does it.** The implementation is `src/coreutils/touch.c` (198 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/instructions/grammar-subset-build-isolation-and-the-name-table-fix.md`](../../instructions/grammar-subset-build-isolation-and-the-name-table-fix.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `tr`

| | |
|---|---|
| source | `src/coreutils/tr.c` |
| ownership | stock busybox |
| config | `TR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/perf-0.9.0.sh` |
| in this build | yes |

**What it does.** Translate, squeeze, or delete characters from stdin, writing to stdout

```
[-cds] STRING1 [STRING2]
Translate, squeeze, or delete characters from stdin, writing to stdout


-c	Take complement of STRING1
-d	Delete input characters coded STRING1
-s	Squeeze multiple output characters of STRING2 into one character
```

**How it does it.** The implementation is `src/coreutils/tr.c` (364 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/decisions/three-optimisations-that-were-verified-identical-measured-and.md`](../../decisions/three-optimisations-that-were-verified-identical-measured-and.md), [`docs/discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md`](../../discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md), [`docs/discoveries/for-shrinking-a-string-set-aggregation-beats-token-minimization.md`](../../discoveries/for-shrinking-a-string-set-aggregation-beats-token-minimization.md), [`docs/discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md`](../../discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md), [`docs/gotchas/a-bench-row-whose-native-side-exits-nonzero-measures-nothing.md`](../../gotchas/a-bench-row-whose-native-side-exits-nonzero-measures-nothing.md).

## `true`

| | |
|---|---|
| source | `src/coreutils/true.c` |
| ownership | stock busybox |
| config | `TRUE` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/agent-ops-sweep.sh`, `tests/ash-nofork.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-dirs-small-90b.sh`, `tests/cov-net-90.sh`, `tests/cov-net-90b.sh`, `tests/cov-tail-sweep-2.sh`, `tests/cov-util-linux-procps.sh`, `tests/strace-ptrace.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/coreutils/true.c` (38 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md`](../../discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md).

## `truncate`

| | |
|---|---|
| source | `src/coreutils/truncate.c` |
| ownership | stock busybox |
| config | `TRUNCATE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Truncate FILEs to SIZE

```
[-c] -s SIZE FILE...
Truncate FILEs to SIZE


-c	Do not create files
-s SIZE
```

**How it does it.** The implementation is `src/coreutils/truncate.c` (86 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `tsort`

| | |
|---|---|
| source | `src/coreutils/tsort.c` |
| ownership | stock busybox |
| config | `TSORT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh` |
| in this build | yes |

**What it does.** Topological sort

```
[FILE]
Topological sort
```

**How it does it.** The implementation is `src/coreutils/tsort.c` (202 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `tty`

| | |
|---|---|
| source | `src/coreutils/tty.c` |
| ownership | stock busybox |
| config | `TTY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh`, `tests/ssh-client.sh` |
| in this build | yes |

**What it does.** " IF_INCLUDE_SUSv2("[-s]")

```
" IF_INCLUDE_SUSv2("[-s]")


Print file name of stdin's terminal
IF_INCLUDE_SUSv2( 
-s	Print nothing, only return exit status
)
```

**How it does it.** The implementation is `src/coreutils/tty.c` (66 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md`](../../architecture/how-run-pty-gives-a-guest-a-controlling-terminal.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/instructions/one-binary-plan-now-records-subset-absorptions.md`](../../instructions/one-binary-plan-now-records-subset-absorptions.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `uname`

| | |
|---|---|
| source | `src/coreutils/uname.c` |
| ownership | this fork |
| config | `UNAME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0126-win32-single-binary-support.patch` |
| tests | `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/managed-dropins.sh` |
| in this build | yes |

**What it does.** Print system information

```
[-amnrspvio]
Print system information


-a	Print all
-m	Machine (hardware) type
-n	Hostname
-r	Kernel release
-s	Kernel name (default)
-p	Processor type
-v	Kernel version
-i	Hardware platform
-o	OS name
```

**How it does it.** The implementation is `src/coreutils/uname.c` (231 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__linux__` (1), `__APPLE__/darwin` (2), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/gotchas/github-release-assets-lose-the-executable-bit-on-download.md`](../../gotchas/github-release-assets-lose-the-executable-bit-on-download.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md).

## `unexpand`

| | |
|---|---|
| source | `src/coreutils/expand.c` |
| ownership | stock busybox |
| config | `EXPAND` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Convert spaces to tabs, writing to stdout

```
[-fa][-t N] [FILE]...
Convert spaces to tabs, writing to stdout


-a	Convert all blanks
-f	Convert only leading blanks
-t N	Tabstops every N chars
```

**How it does it.** The implementation is `src/coreutils/expand.c` (253 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `uniq`

| | |
|---|---|
| source | `src/coreutils/uniq.c` |
| ownership | this fork |
| config | `UNIQ` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0030-uniq-all-duplicates.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Discard duplicate lines

```
[-cduDiz] [-f,s,w N] [FILE [OUTFILE]]
Discard duplicate lines


-c	Prefix lines by the number of occurrences
-d	Only print duplicate lines
-D	Print all duplicate lines
-u	Only print unique lines
-i	Ignore case
-z	NUL terminated output
-f N	Skip first N fields
-s N	Skip first N chars (after any skipped fields)
-w N	Compare N characters in line
```

**How it does it.** The implementation is `src/coreutils/uniq.c` (173 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `unix2dos`

| | |
|---|---|
| source | `src/coreutils/dos2unix.c` |
| ownership | stock busybox |
| config | `DOS2UNIX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Convert FILE in-place from Unix to DOS format.

```
[-ud] [FILE]
Convert FILE in-place from Unix to DOS format.

When no file is given, use stdin/stdout.


-u	dos2unix
-d	unix2dos
```

**How it does it.** The implementation is `src/coreutils/dos2unix.c` (137 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `unlink`

| | |
|---|---|
| source | `src/coreutils/unlink.c` |
| ownership | stock busybox |
| config | `UNLINK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** FILE

```
FILE
Delete FILE by calling unlink()
```

**How it does it.** The implementation is `src/coreutils/unlink.c` (33 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/instructions/run-prune-keeps-only-the-newest-n-runs.md`](../../instructions/run-prune-keeps-only-the-newest-n-runs.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `users`

| | |
|---|---|
| source | `src/coreutils/who.c` |
| ownership | this fork |
| config | `WHO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | no |

**What it does.** Print the users currently logged on

```
Print the users currently logged on
```

**How it does it.** The implementation is `src/coreutils/who.c` (195 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `usleep`

| | |
|---|---|
| source | `src/coreutils/usleep.c` |
| ownership | stock busybox |
| config | `USLEEP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/ash-nofork.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** N

```
N
Pause for N microseconds
```

**How it does it.** The implementation is `src/coreutils/usleep.c` (51 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md`](../../discoveries/ash-self-exec-nofork-runs-our-own-applets-in-process.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `uudecode`

| | |
|---|---|
| source | `src/coreutils/uudecode.c` |
| ownership | stock busybox |
| config | `UUDECODE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Uudecode a file

```
[-o OUTFILE] [INFILE]
Uudecode a file

Finds OUTFILE in uuencoded source unless -o is given
```

**How it does it.** The implementation is `src/coreutils/uudecode.c` (421 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `uuencode`

| | |
|---|---|
| source | `src/coreutils/uuencode.c` |
| ownership | stock busybox |
| config | `UUENCODE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Uuencode FILE (or stdin) to stdout

```
[-m] [FILE] STORED_FILENAME
Uuencode FILE (or stdin) to stdout


-m	Use base64 encoding per RFC1521
```

**How it does it.** The implementation is `src/coreutils/uuencode.c` (82 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/base64-wrap-cost-is-not-the-printf-or-the-buffer-size.md`](../../gotchas/base64-wrap-cost-is-not-the-printf-or-the-buffer-size.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `w`

| | |
|---|---|
| source | `src/coreutils/who.c` |
| ownership | this fork |
| config | `WHO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | no |

**What it does.** Show who is logged on

```
Show who is logged on
```

**How it does it.** The implementation is `src/coreutils/who.c` (195 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/gunzip-costs-3-4x-native-in-cpu-and-the-refill-copy-and.md`](../../decisions/gunzip-costs-3-4x-native-in-cpu-and-the-refill-copy-and.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/vi-c-only-implements-s-d-w-q-set-so-it-cannot-cover-the-editor.md`](../../discoveries/vi-c-only-implements-s-d-w-q-set-so-it-cannot-cover-the-editor.md), [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `wc`

| | |
|---|---|
| source | `src/coreutils/wc.c` |
| ownership | stock busybox |
| config | `WC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/ash-nofork.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/reverse-ssh.sh` |
| in this build | yes |

**What it does.** Count lines, words, and bytes for FILEs (or stdin)

```
[-c"IF_UNICODE_SUPPORT("m")"lwL] [FILE]...
Count lines, words, and bytes for FILEs (or stdin)


-c	Count bytes
IF_UNICODE_SUPPORT(

-m	Count characters
)

-l	Count newlines
-w	Count words
-L	Print longest line length
```

**How it does it.** The implementation is `src/coreutils/wc.c` (345 lines); it reaches the operating system through SIMD search.

Shared components: `simd_search.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md`](../../decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md), [`docs/discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md`](../../discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md).

## `who`

| | |
|---|---|
| source | `src/coreutils/who.c` |
| ownership | this fork |
| config | `WHO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | no |

**What it does.** Show who is logged on

```
[-aH]
Show who is logged on


-a	Show all
-H	Print column headers
```

**How it does it.** The implementation is `src/coreutils/who.c` (195 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `whoami`

| | |
|---|---|
| source | `src/coreutils/whoami.c` |
| ownership | stock busybox |
| config | `WHOAMI` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Print the user name associated with the current effective user id

```
Print the user name associated with the current effective user id
```

**How it does it.** The implementation is `src/coreutils/whoami.c` (39 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md).

## `yaml`

| | |
|---|---|
| source | `src/coreutils/yaml_applet.c` |
| ownership | this fork |
| config | `YAML` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0153-refuse-non-regular-inputs.patch` |
| tests | `tests/security-boundaries.sh` |
| in this build | yes |

**What it does.** Query, convert and edit YAML documents, including multi-document streams.

```
[-f FILE] [--doc N] [-g PATH] [-k] [-t] [-n] [-c] [--set|--delete --value V] [--dry-run] [-F FMT]
Query, validate, convert, or edit a YAML document


-f FILE		Read FILE (default: stdin)
--doc N		Select 0-based document index in multi-doc stream (default 0)
-g PATH		Query value at .a.b[0]
-k		List mapping keys
-t		Print value type
-n		Print length / element count
-c		Validate only
--set		Set PATH to --value STR (atomic temp+rename)
--delete	Delete mapping key at PATH
--dry-run	Print updated YAML without writing
-F, --format FMT	text (default) or json
Exit: 0 ok, 1 error/not found, 2 usage
```

**How it does it.** Parses with vendored libyaml into the same value model as `json`/`toml`/`xml`, so a path expression works across formats.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** One path grammar for every config format means the tool does not have to be learned four times.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/gotchas/a-regular-file-check-refused-dev-stdin-when-stdin-is-a-pipe.md`](../../gotchas/a-regular-file-check-refused-dev-stdin-when-stdin-is-a-pipe.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md). Links the same components as `json`, `log`, `peek`.

## `yes`

| | |
|---|---|
| source | `src/coreutils/yes.c` |
| ownership | this fork |
| config | `YES` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/streams.sh` |
| in this build | yes |

**What it does.** Repeatedly print a line with STRING, or 'y'

```
[STRING]
Repeatedly print a line with STRING, or 'y'
```

**How it does it.** The implementation is `src/coreutils/yes.c` (57 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/gotchas/new-applet-needs-gen-build-files-not-just-a-c-file.md`](../../gotchas/new-applet-needs-gen-build-files-not-just-a-c-file.md), [`docs/gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md`](../../gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md), [`docs/instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md`](../../instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md).
