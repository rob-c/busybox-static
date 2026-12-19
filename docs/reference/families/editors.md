---
title: "editors — text and in-place editing"
kind: "architecture"
summary: "An agent edits files constantly, and a half-written file is worse than a failed edit."
tags: [editors, applets, reference]
---


# editors — text and in-place editing

**Why the family exists.** An agent edits files constantly, and a half-written file is worse than a failed edit.

**How they are built.** Whole-file or line-oriented transforms; in-place edits go through a temporary file and `rename`, so a crash never leaves a truncated original. `writefile` and `replace` are the programmatic pair, `sed`/`vi`/`awk` the familiar ones.

`10` applet name(s) below, `7` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`awk`](#awk) — Busybox `awk`, patched for the fields the belt relies on.
- [`cmp`](#cmp) — Compare FILE1 with FILE2 (or stdin)
- [`diff`](#diff) — Compare files line by line and output the differences between them.
- [`ed`](#ed) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`patch`](#patch) — IF_LONG_OPTS(
- [`patchapply`](#patchapply) — Apply a unified diff, verifying every hunk first
- [`replace`](#replace) — Exact or regex replacement in one file or several atomically: `edits:[{old,new,expect|all|regex}]`, `files:[{p
- [`sed`](#sed) — Busybox `sed`, patched here: the full script language with `-i` in-place editing.
- [`vi`](#vi) — Busybox `vi`, present so a minimal image can still edit.
- [`writefile`](#writefile) — Creates or overwrites a file atomically with preconditions: `must_not_exist`, a `sha256` version guard, `mkdir

## `awk`

| | |
|---|---|
| source | `src/editors/awk.c` |
| ownership | this fork |
| config | `AWK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0016-awk-error-diagnostics.patch`, `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-editors-vi-awk-sed.sh`, `tests/perf-0.9.0.sh` |
| in this build | yes |

**What it does.** Busybox `awk`, patched for the fields the belt relies on.

```
[OPTIONS] [AWK_PROGRAM] [FILE]...
	-v VAR=VAL	Set variable
-F SEP		Use SEP as field separator
-f/-E FILE	Read program from FILE
IF_FEATURE_AWK_GNU_EXTENSIONS(

-e AWK_PROGRAM
)
```

**How it does it.** The one-true-awk implementation with busybox's libc bindings.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Field-oriented text processing in one pass, with no dependency on a separate awk.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/launch-cost-is-dyld-fixups-not-bytes-but-fork-costs-bytes.md`](../../discoveries/launch-cost-is-dyld-fixups-not-bytes-but-fork-costs-bytes.md), [`docs/discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md`](../../discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md), [`docs/gotchas/a-bench-row-whose-native-side-exits-nonzero-measures-nothing.md`](../../gotchas/a-bench-row-whose-native-side-exits-nonzero-measures-nothing.md), [`docs/gotchas/a-usage-error-emitted-two-error-ids.md`](../../gotchas/a-usage-error-emitted-two-error-ids.md), [`docs/gotchas/darwin-getopt-reset-needs-optind-1-and-optreset-1.md`](../../gotchas/darwin-getopt-reset-needs-optind-1-and-optreset-1.md).

## `cmp`

| | |
|---|---|
| source | `src/editors/cmp.c` |
| ownership | stock busybox |
| config | `CMP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/brief.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/xxd.sh` |
| in this build | yes |

**What it does.** Compare FILE1 with FILE2 (or stdin)

```
[-l|s] [-n NUM] FILE1 [FILE2" IF_DESKTOP(" [SKIP1 [SKIP2]]") "]
Compare FILE1 with FILE2 (or stdin)


-l	Show decimal offset and octal byte value for differing bytes,
don't stop on first mismatch
-s	Quiet
-n NUM	Compare at most NUM bytes
```

**How it does it.** The implementation is `src/editors/cmp.c` (241 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/a-frozen-verification-tree-needs-root-src-and-prune-or-build-sh.md`](../../gotchas/a-frozen-verification-tree-needs-root-src-and-prune-or-build-sh.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/gotchas/duplicate-json-key-non-executable-suites-and-missing-cmp-four.md`](../../gotchas/duplicate-json-key-non-executable-suites-and-missing-cmp-four.md), [`docs/gotchas/xmalloc-fgetline-splits-records-at-nul-and-loses-the-byte.md`](../../gotchas/xmalloc-fgetline-splits-records-at-nul-and-loses-the-byte.md).

## `diff`

| | |
|---|---|
| source | `src/editors/diff.c` |
| ownership | this fork |
| config | `DIFF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-editors-vi-awk-sed.sh`, `tests/git-cross-platform.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Compare files line by line and output the differences between them.

```
[-abBdiNqrTstw] [-L LABEL] [-S FILE] [-U LINES] FILE1 FILE2
Compare files line by line and output the differences between them.

This implementation supports unified diffs only.


-a	Treat all files as text
-b	Ignore changes in the amount of whitespace
-B	Ignore changes whose lines are all blank
-d	Try hard to find a smaller set of changes
-i	Ignore case differences
-L	Use LABEL instead of the filename in the unified header
-N	Treat absent files as empty
-q	Output only whether files differ
-r	Recurse
IF_LONG_OPTS(

--no-dereference Don't follow symlinks
)

-S	Start with FILE when comparing directories
-T	Make tabs line up by prefixing a tab when necessary
-s	Report when two files are the same
-t	Expand tabs to spaces in output
-U	Output LINES lines of context
-w	Ignore all whitespace
```

**How it does it.** The implementation is `src/editors/diff.c` (1194 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md`](../../discoveries/readable-compression-in-busybox-is-fork-bound-and-the-good.md), [`docs/gotchas/new-patch-on-an-owned-file-diff-against-the-applied-series-not.md`](../../gotchas/new-patch-on-an-owned-file-diff-against-the-applied-series-not.md), [`docs/gotchas/patch-bases-come-from-the-applied-series-not-a-hand.md`](../../gotchas/patch-bases-come-from-the-applied-series-not-a-hand.md).

## `ed`

| | |
|---|---|
| source | `src/editors/ed.c` |
| ownership | stock busybox |
| config | `ED` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-editors-vi-awk-sed.sh`, `tests/cov-pty-interactive.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-p PROMPT] [-s] [FILE]
```

**How it does it.** The implementation is `src/editors/ed.c` (1030 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/the-ssh-session-runs-in-a-seatbelt-sandbox.md`](../../architecture/the-ssh-session-runs-in-a-seatbelt-sandbox.md), [`docs/decisions/gunzip-costs-3-4x-native-in-cpu-and-the-refill-copy-and.md`](../../decisions/gunzip-costs-3-4x-native-in-cpu-and-the-refill-copy-and.md), [`docs/gotchas/darwin-needs-reuseport-on-both-sockets-for-a-udp-double-bind.md`](../../gotchas/darwin-needs-reuseport-on-both-sockets-for-a-udp-double-bind.md), [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md`](../../instructions/cutting-0-7-0-86-assets-results-outside-the-repo-and-the-probe.md), [`docs/instructions/darwin-launch-cost-is-image-size-so-grammars-move-to-a-dlopen.md`](../../instructions/darwin-launch-cost-is-image-size-so-grammars-move-to-a-dlopen.md).

## `patch`

| | |
|---|---|
| source | `src/editors/patch.c` |
| ownership | stock busybox |
| config | `PATCH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-editors-vi-awk-sed.sh` |
| in this build | yes |

**What it does.** IF_LONG_OPTS(

```
[-RNE] [-p N] [-i DIFF] [ORIGFILE [PATCHFILE]]
	-p N	Strip N leading components from file names
-i DIFF	Read DIFF instead of stdin
-R	Reverse patch
-N	Ignore already applied patches
-E	Remove output files if they become empty
IF_LONG_OPTS(

--dry-run	Don't actually change files
)
```

**How it does it.** The implementation is `src/editors/patch.c` (641 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/cross-platform-checks-found-no-in-busybox-grep-a-memset-that.md`](../../gotchas/cross-platform-checks-found-no-in-busybox-grep-a-memset-that.md), [`docs/gotchas/four-traps-a-python-newline-in-c-source-checkout-reverting-the.md`](../../gotchas/four-traps-a-python-newline-in-c-source-checkout-reverting-the.md), [`docs/gotchas/new-patch-on-an-owned-file-diff-against-the-applied-series-not.md`](../../gotchas/new-patch-on-an-owned-file-diff-against-the-applied-series-not.md), [`docs/gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md`](../../gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md), [`docs/instructions/fixing-a-duplicate-patch-number-means-shifting-the-tail-and-the.md`](../../instructions/fixing-a-duplicate-patch-number-means-shifting-the-tail-and-the.md), [`docs/instructions/verify-the-patch-series-in-a-frozen-tree-not-the-shared-checkout.md`](../../instructions/verify-the-patch-series-in-a-frozen-tree-not-the-shared-checkout.md).

## `patchapply`

| | |
|---|---|
| source | `src/editors/patchapply.c` |
| ownership | this fork |
| config | `PATCHAPPLY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0022-mark-outline-patchapply.patch`, `0037-tier1-run-log-edit-fixes.patch`, `0083-security-hardening-patchapply-run-job-bat-git-rg.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| in this build | yes |

**What it does.** Apply a unified diff, verifying every hunk first

```
[-nR] [-p N] [-c PATH=HASH]... [FILE.patch]
Apply a unified diff, verifying every hunk first
-n, --dry-run		Report what would change, write nothing
-p, --strip N		Strip N leading path components (default 1)
-R, --reverse		Reverse-apply the patch
-c, --sha256 PATH=HASH	Refuse unless PATH still hashes to HASH
-F, --format FMT	text (default) or json
Reads FILE.patch, or stdin when it is '-' or absent.
Every hunk is checked against the file as it is; one mismatch
aborts the whole patch. Files are replaced by temp+rename.
Exit: 0 applied, 1 refused or failed, 2 usage error
```

**How it does it.** The implementation is `src/editors/patchapply.c` (601 lines); it reaches the operating system through flock(2), fcntl(2), libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md`](../../architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md), [`docs/gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md`](../../gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md). Links the same components as `replace`, `writefile`.

## `replace`

| | |
|---|---|
| source | `src/editors/replace.c` |
| ownership | this fork |
| config | `REPLACE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0007-agent-ops-edit.patch`, `0037-tier1-run-log-edit-fixes.patch`, `0126-win32-single-binary-support.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0153-refuse-non-regular-inputs.patch` |
| tests | `tests/agent-ops-sweep.sh`, `tests/bugfix-0.8.2.sh`, `tests/cov-edit-peek-brief.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Exact or regex replacement in one file or several atomically: `edits:[{old,new,expect|all|regex}]`, `files:[{path,edits,sha256}]`, `dry_run` for a bounded diff, `follow` to edit through a symlink, `rebase` to drop a stale hash guard.

```
[OPTIONS] FILE --old STR --new STR
Replace exact occurrences and write atomically, or change nothing
-o, --old STR		Text to replace (literal unless -r)
-n, --new STR		Replacement text (\\1..$9 groups under -r)
--old-file FILE		Read --old text verbatim from FILE
--new-file FILE		Read --new text verbatim from FILE
-x, --expect N|all	Required match count (default 1; -1 or all = all)
--all			Replace all occurrences (requires >= 1 match)
-S, --sha256 HEX	Require this content version first
-r, --regex		Treat --old as a POSIX extended regex
-L, --follow		Allow editing through a symlink
--backup SUF	Save the original as PATHSUF before writing
--lines A:B	Replace lines A..B (needs --with or --with-file)
--delete-lines A:B	Delete lines A..B
--with STR	Replacement text for --lines
--with-file FILE	Replacement text read from FILE for --lines
--insert-before STR	Insert --text immediately before the first STR
--insert-after STR	Insert --text immediately after the first STR
--text STR	Text for --insert-before/--insert-after
-N, --dry-run		Print the diff, change nothing
-B, --max-diff-bytes N	Cap the printed diff (default 4096)
-R, --request FILE	Batch edits (JSON)
-F, --format FMT	text (default) or json
Exit: 0 changed or dry-run ok, 1 refused (not found, ambiguous,
stale or conflicting), 2 usage error, 3 timeout
The file is never modified unless every edit validates. flock()
coordinates cooperating writers only - not an external editor.
```

**How it does it.** Every edit is matched against the original text before anything is written (the expected match count is a parameter, not a hope), then the whole batch is committed together, so an edit that would not apply leaves every file as it was.

Shared components: `json_write.h`, `json_read.h`. Platform conditionals: `_WIN32` (1). JSON it emits declares schema 1.

**Why that is useful.** Most editing failures are silent: a pattern that matched twice, a file that changed since it was read, a second edit in the same batch that no longer applies. Making the counts explicit and the batch transactional converts all three into a refusal.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md`](../../architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md). Links the same components as `patchapply`, `writefile`.

## `sed`

| | |
|---|---|
| source | `src/editors/sed.c` |
| ownership | this fork |
| config | `SED` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0056-ash-ev-exit-self-exec-and-sed-early-exit.patch` |
| tests | `tests/ash-nofork.sh`, `tests/cov-editors-vi-awk-sed.sh`, `tests/perf-0.9.0.sh` |
| in this build | yes |

**What it does.** Busybox `sed`, patched here: the full script language with `-i` in-place editing.

```
[-i[SFX]] [-nrE] [-f FILE]... [-e CMD]... [FILE]...

or: sed [-i[SFX]] [-nrE] CMD [FILE]...
	-e CMD	Add CMD to sed commands to be executed
-f FILE	Add FILE contents to sed commands to be executed
-i[SFX]	Edit files in-place (otherwise write to stdout)
Optionally back files up, appending SFX
-n	Suppress automatic printing of pattern space
-r,-E	Use extended regex syntax
If no -e or -f, the first non-option argument is the sed command string.
Remaining arguments are input files (stdin if none).
```

**How it does it.** A compiled sed program applied line by line, with in-place edits going through a temporary file and rename.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** It is the standard text transform, and the fork's atomic in-place path is what stops a crash from truncating the file.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/agent-features-plan-lives-at-repo-root-and-reserves-patch-0006.md`](../../decisions/agent-features-plan-lives-at-repo-root-and-reserves-patch-0006.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md`](../../discoveries/ash-nofork-is-not-just-a-config-flag-it-needs-sh-standalone.md), [`docs/discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md`](../../discoveries/darwin-had-unlocked-stdio-turned-off-so-every-byte-io-took-a.md), [`docs/discoveries/darwin-latency-attribution-and-the-native-comparison-table.md`](../../discoveries/darwin-latency-attribution-and-the-native-comparison-table.md).

## `vi`

| | |
|---|---|
| source | `src/editors/vi.c` |
| ownership | this fork |
| config | `VI` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch` |
| tests | `tests/cov-editors-vi-awk-sed.sh`, `tests/cov-editors-vi-ex.sh`, `tests/cov-pty-interactive.sh` |
| in this build | yes |

**What it does.** Busybox `vi`, present so a minimal image can still edit.

```
IF_FEATURE_VI_COLON("[-c CMD] ")IF_FEATURE_VI_READONLY("[-R] ")"[-H] [FILE]...
Edit FILE

IF_FEATURE_VI_COLON(

-c CMD	Initial command to run ($EXINIT and ~/.exrc also available)
)
IF_FEATURE_VI_READONLY(

-R	Read-only
)

-H	List available features
```

**How it does it.** The busybox editor with the fork's terminal handling.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Recovery needs an editor that is already there.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/discoveries/vi-c-only-implements-s-d-w-q-set-so-it-cannot-cover-the-editor.md`](../../discoveries/vi-c-only-implements-s-d-w-q-set-so-it-cannot-cover-the-editor.md), [`docs/gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md`](../../gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md), [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `writefile`

| | |
|---|---|
| source | `src/editors/writefile.c` |
| ownership | this fork |
| config | `WRITEFILE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0037-tier1-run-log-edit-fixes.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0153-refuse-non-regular-inputs.patch` |
| in this build | yes |

**What it does.** Creates or overwrites a file atomically with preconditions: `must_not_exist`, a `sha256` version guard, `mkdir` for parents, `mode`, and `dry_run` to validate and return the hash without writing.

```
PATH [-c STR | -i FILE] [-x] [-S HASH] [-p] [-m MODE] [-n] [-L] [-F FMT]
Atomically write PATH from --content, --from FILE, or stdin
-c, --content STR	Literal content to write
-i, --from FILE		Read content from FILE ('-' for stdin)
-x, --must-not-exist	Refuse if PATH already exists (ALREADY_EXISTS)
-S, --sha256 HASH	Refuse unless current file matches HASH (STALE_INPUT)
-p, --mkdir		Create parent directories if needed
-m, --mode OCTAL	File mode (default: preserve or 0644)
-n, --dry-run		Validate preconditions and hash, write nothing
-L, --follow		Allow writing through a symlink
-F, --format FMT	text (default) or json
Exit: 0 ok, 1 refused or error, 2 usage
```

**How it does it.** Writes to a temporary file in the same directory, then `rename(2)` over the target — atomic on POSIX — after checking the guards, so a failed precondition leaves the original untouched and a partial write is never visible.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1). JSON it emits declares schema 1.

**Why that is useful.** A whole-file write is the one edit that can destroy work if it lands half-way. Atomic rename plus a version guard turns it into an all-or-nothing operation that a second writer cannot corrupt.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md`](../../discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/editors.md`](../../reference/families/editors.md), [`docs/rules/a-file-in-the-tree-may-be-a-fifo-never-open-it-blindly.md`](../../rules/a-file-in-the-tree-may-be-a-fifo-never-open-it-blindly.md). Links the same components as `patchapply`, `replace`.
