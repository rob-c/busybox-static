---
title: "findutils — walking and searching a tree"
kind: "architecture"
summary: "Every batch operation is a walk plus a predicate, and a walk that blocks or escapes the tree is the most common way a tool hangs or writes somewhere it should not."
tags: [findutils, applets, reference]
---


# findutils — walking and searching a tree

**Why the family exists.** Every batch operation is a walk plus a predicate, and a walk that blocks or escapes the tree is the most common way a tool hangs or writes somewhere it should not.

**How they are built.** A shared walker (fastwalk) with depth, symlink and ignore policy, predates and actions evaluated as the tree is walked, and non-regular files refused through the shared regular-file open.

`5` applet name(s) below, `5` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`egrep`](#egrep) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`fgrep`](#fgrep) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`find`](#find) — Busybox `find`, patched here: expression grammar with predicates and actions, plus the fork's hardening agains
- [`grep`](#grep) — Busybox `grep`, patched here: BRE/ERE, context, recursion, and the fork's SIMD prefilter and regular-file disc
- [`xargs`](#xargs) — Run PROG on every item given by stdin

## `egrep`

| | |
|---|---|
| source | `src/findutils/grep.c` |
| ownership | this fork |
| config | `GREP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0138-four-platform-test-parity.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0152-httpd-head-grep-fifo-and-plan-liveness.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/findutils/grep.c` (1855 lines); it reaches the operating system through regcomp(3), PCRE2, SIMD search.

Shared components: `simd_search.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/findutils.md`](../../reference/families/findutils.md). Links the same components as `fgrep`, `grep`.

## `fgrep`

| | |
|---|---|
| source | `src/findutils/grep.c` |
| ownership | this fork |
| config | `GREP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0138-four-platform-test-parity.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0152-httpd-head-grep-fifo-and-plan-liveness.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/findutils/grep.c` (1855 lines); it reaches the operating system through regcomp(3), PCRE2, SIMD search.

Shared components: `simd_search.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/findutils.md`](../../reference/families/findutils.md). Links the same components as `egrep`, `grep`.

## `find`

| | |
|---|---|
| source | `src/findutils/find.c` |
| ownership | this fork |
| config | `FIND` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0126-win32-single-binary-support.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Busybox `find`, patched here: expression grammar with predicates and actions, plus the fork's hardening against FIFO and device inputs.

```
[-HL] [PATH]... [OPTIONS] [ACTIONS]
Search for files and perform actions on them.

First failed action stops processing of current file.

Defaults: PATH is current directory, action is '-print'


-L,-follow	Follow symlinks
-H		...on command line only
IF_FEATURE_FIND_XDEV(

-xdev		Don't descend directories on other filesystems
)
IF_FEATURE_FIND_MAXDEPTH(

-maxdepth N	Descend at most N levels. -maxdepth 0 applies
actions to command line arguments only
-mindepth N	Don't act on first N levels
)
IF_FEATURE_FIND_DEPTH(

-depth		Act on directory *after* traversing it
)



Actions:
IF_FEATURE_FIND_PAREN(

( ACTIONS )	Group actions for -o / -a
)
IF_FEATURE_FIND_NOT(

! ACT		Invert ACT's success/failure
)

ACT1 [-a] ACT2	If ACT1 fails, stop, else do ACT2
ACT1 -o ACT2	If ACT1 succeeds, stop, else do ACT2
Note: -a has higher priority than -o
-name PATTERN	Match file name (w/o directory name) to PATTERN
-iname PATTERN	Case insensitive -name
IF_FEATURE_FIND_PATH(

-path PATTERN	Match path to PATTERN
-ipath PATTERN	Case insensitive -path
)
IF_FEATURE_FIND_REGEX(

-regex PATTERN	Match path to regex PATTERN
)
IF_FEATURE_FIND_TYPE(

-type X		File type is X (one of: f,d,l,b,c,s,p)
)
IF_FEATURE_FIND_EXECUTABLE(

-executable	File is executable
)
IF_FEATURE_FIND_PERM(

-perm MASK	At least one mask bit (+MASK), all bits (-MASK),
or exactly MASK bits are set in file's mode
)
IF_FEATURE_FIND_MTIME(

-mtime DAYS	mtime is greater than (+N), less than (-N),
or exactly N days in the past
)
IF_FEATURE_FIND_ATIME(

-atime DAYS	atime +N/-N/N days in the past
)
IF_FEATURE_FIND_CTIME(

-ctime DAYS	ctime +N/-N/N days in the past
)
IF_FEATURE_FIND_MMIN(

-mmin MINS	mtime is greater than (+N), less than (-N),
or exactly N minutes in the past
)
IF_FEATURE_FIND_AMIN(

-amin MINS	atime +N/-N/N minutes in the past
)
IF_FEATURE_FIND_CMIN(

-cmin MINS	ctime +N/-N/N minutes in the past
)
IF_FEATURE_FIND_NEWER(

-newer FILE	mtime is more recent than FILE's
)
IF_FEATURE_FIND_INUM(

-inum N		File has inode number N
)
IF_FEATURE_FIND_SAMEFILE(

-samefile FILE	File is same as FILE
)
IF_FEATURE_FIND_USER(

-user NAME/ID	File is owned by given user
)
IF_FEATURE_FIND_GROUP(

-group NAME/ID	File is owned by given group
)
IF_FEATURE_FIND_SIZE(

-size N[bck]	File size is N (c:bytes,k:kbytes,b:512 bytes(def.))
+/-N: file size is bigger/smaller than N
)
IF_FEATURE_FIND_LINKS(

-links N	Number of links is greater than (+N), less than (-N),
or exactly N
)
IF_FEATURE_FIND_CONTEXT(

-context CTX	File has specified security context
)
IF_FEATURE_FIND_EMPTY(

-empty		Match empty file/directory
)
IF_FEATURE_FIND_PRUNE(

-prune		If current file is directory, don't descend into it
)

If none of the following actions is specified, -print is assumed
-print		Print file name
IF_FEATURE_FIND_PRINT0(

-print0		Print file name, NUL terminated
)
IF_FEATURE_FIND_EXEC(

-exec CMD ARG ;	Run CMD with all instances of {} replaced by
file name. Fails if CMD exits with nonzero
)
IF_FEATURE_FIND_EXEC_PLUS(

-exec CMD ARG + Run CMD with {} replaced by list of file names
)
IF_FEATURE_FIND_EXEC_OK(

-ok CMD ARG ;   Prompt and run CMD with {} replaced
)
IF_FEATURE_FIND_DELETE(

-delete		Delete current file/directory. Turns on -depth option
)
IF_FEATURE_FIND_QUIT(

-quit		Exit
)
```

**How it does it.** A predicate tree evaluated as the tree is walked; the fork routes candidate reads through the shared regular-file open so a named pipe cannot block the walk.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** `find` is the most-executed tool on a host and the easiest way to hang a harness: a `-fprint` on a FIFO blocks forever, which is why the input checks live in libbb.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/agent-features-plan-lives-at-repo-root-and-reserves-patch-0006.md`](../../decisions/agent-features-plan-lives-at-repo-root-and-reserves-patch-0006.md), [`docs/discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md`](../../discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md), [`docs/discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md`](../../discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/gotchas/mkpasswd-needs-the-algo-set-after-oldconfig-dc-is-not-built.md`](../../gotchas/mkpasswd-needs-the-algo-set-after-oldconfig-dc-is-not-built.md).

## `grep`

| | |
|---|---|
| source | `src/findutils/grep.c` |
| ownership | this fork |
| config | `GREP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0138-four-platform-test-parity.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0152-httpd-head-grep-fifo-and-plan-liveness.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/agent-ops.sh`, `tests/ash-nofork.sh`, `tests/bt.sh`, `tests/cov-96-libbb.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-util-linux-procps.sh`, `tests/liveness-no-block.sh`, `tests/perf-0.9.0.sh` |
| in this build | yes |

**What it does.** Busybox `grep`, patched here: BRE/ERE, context, recursion, and the fork's SIMD prefilter and regular-file discipline.

```
[-HhnlLoqvsrRiwFE
IF_EXTRA_COMPAT("z")
] [-m N] 
IF_FEATURE_GREP_CONTEXT("[-A|B|C N] ")
{ PATTERN | -e PATTERN... | -f FILE... } [FILE]...
Search for PATTERN in FILEs (or stdin)


-H	Add 'filename:' prefix
-h	Do not add 'filename:' prefix
-n	Add 'line_no:' prefix
-l	Show only names of files that match
-L	Show only names of files that don't match
-c	Show only count of matching lines
-o	Show only the matching part of line
-q	Quiet. Return 0 if PATTERN is found, 1 otherwise
-s	Suppress open and read errors
-r	Recurse
-R	Recurse and dereference symlinks
-v	Select non-matching lines
-i	Ignore case
-w	Match whole words only
-x	Match whole lines only
-F	PATTERN is a literal (not regexp)
-E	PATTERN is an extended regexp
IF_EXTRA_COMPAT(

-z	NUL terminated input
)

-m N	Match up to N times per file
IF_FEATURE_GREP_CONTEXT(

-A N	Print N lines of trailing context
-B N	Print N lines of leading context
-C N	Same as '-A N -B N'
)

-e PTRN	Pattern to match
-f FILE	Read pattern from file
```

**How it does it.** Line-oriented matching with a literal prefilter before the regex engine, and configurable treatment of named pipes.

Shared components: `simd_search.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Search is the hot path of every agent step; the prefilter is what makes it cheap, and the FIFO policy is what keeps it from hanging.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/decisions/brief-beats-a-format-registry-with-six-primitives.md`](../../decisions/brief-beats-a-format-registry-with-six-primitives.md). Links the same components as `egrep`, `fgrep`.

## `xargs`

| | |
|---|---|
| source | `src/findutils/xargs.c` |
| ownership | this fork |
| config | `XARGS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Run PROG on every item given by stdin

```
[OPTIONS] [PROG ARGS]
Run PROG on every item given by stdin

IF_FEATURE_XARGS_SUPPORT_ZERO_TERM(

-0	NUL terminated input
)
IF_FEATURE_XARGS_SUPPORT_ARGS_FILE(

-a FILE	Read from FILE instead of stdin
)

-o	Reopen stdin as /dev/tty
-r	Don't run command if input is empty
-t	Print the command on stderr before execution
IF_FEATURE_XARGS_SUPPORT_CONFIRMATION(

-p	Ask user whether to run each command
)

-E STR,-e[STR]	STR stops input processing
IF_FEATURE_XARGS_SUPPORT_REPL_STR(

-I STR	Replace STR within PROG ARGS with input line
)

-n N	Pass no more than N args to PROG
-s N	Pass command line of no more than N bytes
IF_FEATURE_XARGS_SUPPORT_PARALLEL(

-P N	Run up to N PROGs in parallel
)
IF_FEATURE_XARGS_SUPPORT_TERMOPT(

-x	Exit if size is exceeded
)
```

**How it does it.** The implementation is `src/findutils/xargs.c` (828 lines); it reaches the operating system through waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md`](../../decisions/rejected-feature-sh-standalone-prefer-applets-are-slower-here.md), [`docs/discoveries/launch-cost-is-dyld-fixups-not-bytes-but-fork-costs-bytes.md`](../../discoveries/launch-cost-is-dyld-fixups-not-bytes-but-fork-costs-bytes.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/instructions/spawn-uses-posix-spawnp-on-darwin-for-xargs-find-exec-tar-watch.md`](../../instructions/spawn-uses-posix-spawnp-on-darwin-for-xargs-find-exec-tar-watch.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).
