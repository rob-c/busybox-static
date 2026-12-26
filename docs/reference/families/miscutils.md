---
title: "miscutils — the agent belt"
kind: "architecture"
summary: "This is where this fork's own tools live: supervision, capture and read-back, structured queries, the security engines (`redteam`, `blueteam`), the profiler and the terminal contract."
tags: [miscutils, applets, reference]
---


# miscutils — the agent belt

**Why the family exists.** This is where this fork's own tools live: supervision, capture and read-back, structured queries, the security engines (`redteam`, `blueteam`), the profiler and the terminal contract.

**How they are built.** Each applet is registered by annotations in its own source, links only the shared components it needs, and honours the same contract: bounded output, honest exit codes, `-F` formats, and a regular-file-only rule for anything it reads from a tree.

`151` applet name(s) below, `77` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`adjtimex`](#adjtimex) — Read or set kernel time variables. See adjtimex(2)
- [`ascii`](#ascii) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`asn1`](#asn1) — Dump a DER/BER TLV tree
- [`ast`](#ast) — Queries the syntax tree of a file with tree-sitter: `def` for definitions, `refs` for references, `callers`, `
- [`ast-grep`](#ast-grep) — `sg`/`ast-grep`: structural search and rewrite over a tree using tree-sitter patterns, so `$A == null` matches
- [`bat`](#bat) — Prints files with syntax highlighting, line numbers, a gutter and a pager-free bounded view.
- [`bbconfig`](#bbconfig) — Print the config file used by busybox build
- [`bc`](#bc) — Arbitrary precision calculator
- [`bd`](#bd) — init | create TITLE [OPTS] | list [OPTS] | show ID | update ID [OPTS]
- [`beep`](#beep) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`bench`](#bench) — Times a command N times with warmup discarded, and reports the distribution (min, median, p95, max) as text or
- [`bininfo`](#bininfo) — Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
- [`blueteam`](#blueteam) — The defensive mirror: `audit` evaluates hardening controls, `baseline`/`verify` record and compare files, suid
- [`box`](#box) — `box` with `jail`/`ns` aliases: runs a command inside a constrained environment — namespace and mount isolatio
- [`brief`](#brief) — Reduces line-oriented output to a bounded view that keeps every byte it shows: repeated-record folding with co
- [`bt`](#bt) — scan [-t SEC] [--le|--classic] | traffic|sniff -r PCAP|-i HCI|-|-w OUT [-D]
- [`buildinfo`](#buildinfo) — Report the toolchain and module provenance of an executable
- [`bus`](#bus) — {caps|list|send|recv|xfer|ctl|tap|replay} [OPTS] [URI] [ARGS...]
- [`cert`](#cert) — Inspects a certificate or chain: subject, issuer, validity, SANs, key type and size, and the days remaining.
- [`chat`](#chat) — EXPECT [SEND [EXPECT [SEND]]...]
- [`check`](#check) — Runs a table of test cases from a file or stdin: `-f FILE`, `-v` to show the output of failing cases, `--list`
- [`checkpoint`](#checkpoint) — Content-addressed file snapshots under DIR (default .busybox-agent)
- [`clip`](#clip) — Moves text between stdin/stdout and the clipboard of the terminal the user is actually sitting at: `copy` (std
- [`codec`](#codec) — Encodes and decodes base64/base32/hex/URL/HTML entities, with streaming input.
- [`codestat`](#codestat) — Smaller sibling of `scc`: per-language totals with a machine-readable output.
- [`conspy`](#conspy) — A text-mode VNC like program for Linux virtual consoles.
- [`crond`](#crond) — IF_FEATURE_CROND_D(
- [`crontab`](#crontab) — FILE	Replace crontab by FILE ('-': stdin)
- [`csv`](#csv) — Reads CSV as JSON, queries columns, and writes CSV back with correct quoting.
- [`ctraudit`](#ctraudit) — Audit container, jail, or sandbox isolation posture (read-only)
- [`dc`](#dc) — IF_FEATURE_DC_BIG("[-x] ")"[-eSCRIPT]... [-fFILE]... [FILE]...
- [`demangle`](#demangle) — Demangle Itanium C++, Rust and Go symbols (stdin if no arg)
- [`devfsd`](#devfsd) — mntpnt [-v]" IF_DEVFSD_FG_NP("[-fg][-np]")
- [`devmem`](#devmem) — ADDRESS [WIDTH [VALUE]]
- [`diffstat`](#diffstat) — Summarises a unified diff: files, added and removed lines, per file and total.
- [`difft`](#difft) — A structural diff that compares syntax trees, so reformatting does not obscure a semantic change.
- [`doctor`](#doctor) — Checks this binary's own environment: which applets are present, which managed tools resolve on PATH, whether 
- [`dotenv`](#dotenv) — Reads, validates and exports `.env` files, and can print them as JSON or shell.
- [`duckdb`](#duckdb) — Runs analytical SQL over Parquet, CSV and JSON through the embedded engine, distinguishing `:memory:` from a f
- [`elf`](#elf) — Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
- [`elfinfo`](#elfinfo) — Inspect ELF or Mach-O binary hardening, interpreter, NEEDED libs & RPATH
- [`entropy`](#entropy) — Per-block Shannon entropy (0.00-8.00 bits/byte)
- [`fbsplash`](#fbsplash) — BAR_LEFT,BAR_TOP,BAR_WIDTH,BAR_HEIGHT
- [`fd`](#fd) — `fd [PATTERN] [PATH]`: find files by name or regex, with `--type`, `--ext`, `--depth`, `--hidden`, `--follow`,
- [`file`](#file) — Identifies a file's type from its content: magic bytes, text vs binary, archive and container formats, and a g
- [`files`](#files) — Enumerates files under a tree with filters (name, extension, size, depth) and JSON output.
- [`flash_eraseall`](#flash-eraseall) — Erase an MTD device
- [`flash_lock`](#flash-lock) — MTD_DEVICE OFFSET SECTORS
- [`flash_unlock`](#flash-unlock) — MTD_DEVICE
- [`flashcp`](#flashcp) — Copy FILE to MTD device
- [`fswatch`](#fswatch) — Waits for file events under a path and prints them; the primitive behind "wait until this appears".
- [`fzf`](#fzf) — A fuzzy filter over stdin with `--filter`, `--select-1`, and a non-interactive mode for scripts.
- [`getfattr`](#getfattr) — Get extended attributes
- [`git`](#git) — A safe subset of git for inspection and small writes: `status`, `log`, `diff`, `show`, `blame`, `grep`, and re
- [`gron`](#gron) — Flattens JSON into `path = value` lines, and reconstructs it (`--ungron`).
- [`hdparm`](#hdparm) — IF_FEATURE_HDPARM_HDIO_GETSET_DMA(
- [`hexedit`](#hexedit) — FILE
- [`i2cdetect`](#i2cdetect) — Detect I2C chips
- [`i2cdump`](#i2cdump) — Examine I2C registers
- [`i2cget`](#i2cget) — Read from I2C/SMBus chip registers
- [`i2cset`](#i2cset) — Set I2C registers
- [`i2ctransfer`](#i2ctransfer) — Read/write I2C data in one transfer
- [`index`](#index) — Builds and queries a persistent index of a tree: definitions, imports and references, so later queries are loo
- [`inotifyd`](#inotifyd) — PROG FILE1[:MASK]...
- [`ipc`](#ipc) — {send|recv|listen|shm-get|shm-set|dbus-call|xpc-call} [OPTS] TARGET [ARGS]
- [`jail`](#jail) — Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)
- [`job`](#job) — Starts a command that must outlive one call and keeps the handle: `start` (with `--interactive` to keep stdin 
- [`jq`](#jq) — Command-line JSON processor (libjq 1.7.1 + PCRE2)
- [`just`](#just) — A `just`-compatible task runner: lists and runs recipes from a `justfile`, including dependencies and paramete
- [`kevent`](#kevent) — Stream unified kernel hotplug, network route/link, and filesystem events
- [`less`](#less) — N" IF_FEATURE_LESS_TRUNCATE("S") IF_FEATURE_LESS_RAW("R") "h~] [FILE]...
- [`lsscsi`](#lsscsi) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`lua`](#lua) — Runs a Lua 5.4 script or expression with the toolbelt exposed as a `bb` table — JSON, PCRE2, SQLite, tree-sitt
- [`lz4`](#lz4) — Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)
- [`lz4cat`](#lz4cat) — Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)
- [`macho`](#macho) — Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
- [`makedevs`](#makedevs) — NAME TYPE MAJOR MINOR FIRST LAST [s]
- [`man`](#man) — Display manual page
- [`mark`](#mark) — Names a moment in the current run's timeline. Inside `run` (`BUSYBOX_RUN_DIR` set) it appends `<microseconds> 
- [`microcom`](#microcom) — A minimal serial terminal for a device file: baud, parity, and a raw mode that passes bytes through.
- [`mim`](#mim) — Run a script from a Makefile-like specification file
- [`mlr`](#mlr) — Miller-style record operations: `cut`, `head`, `sort`, `stats1`, `put` with a small DSL, over CSV/JSON/TSV.
- [`mt`](#mt) — Control magnetic tape drive operation
- [`mtr`](#mtr) — Multi-round network path tracer with per-hop RTT, loss %, and ECMP tree
- [`nanddump`](#nanddump) — Dump MTD_DEVICE
- [`nandwrite`](#nandwrite) — Write to MTD_DEVICE
- [`ninja`](#ninja) — A `ninja`-compatible build runner over `build.ninja`: targets, `-j`, and the `-t` tool mode.
- [`ns`](#ns) — Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)
- [`oci`](#oci) — inspect|layers|audit [--ca FILE] [-k] [-J] OCI_DIR|URL
- [`openssl`](#openssl) — SUBCMD [ARGS...]
- [`outline`](#outline) — Lists a file's definitions with `line`, `end_line`, byte offset and a version: `-f text|json`, `-k KIND`, `-q 
- [`partprobe`](#partprobe) — DEVICE...
- [`patchcheck`](#patchcheck) — Validates every `*.patch` in a directory: that the numbering has no gaps, that each patch applies cleanly, and
- [`pbcopy`](#pbcopy) — The macOS spelling of `clip copy`: reads stdin to the clipboard. On a Mac it is the native pbcopy; here it is 
- [`pbpaste`](#pbpaste) — The macOS spelling of `clip paste`: writes the clipboard to stdout.
- [`pe`](#pe) — Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
- [`plan`](#plan) — Turns a described multi-step task into a checklist an agent can execute and update, keeping the plan in a file
- [`prek`](#prek) — install [-t TYPE] | uninstall [-t TYPE] | run [HOOK|--all-files|--files F...]
- [`prof`](#prof) — `prof` (alias `profile`): pokes, profiles and examines running and guest-launched programs. `top` for a proces
- [`profile`](#profile) — Cross-platform profiler, flame graph, memory & benchmark toolkit
- [`proto`](#proto) — Decode a protobuf message without its schema
- [`raidautorun`](#raidautorun) — DEVICE
- [`readahead`](#readahead) — Preload FILEs to RAM
- [`redteam`](#redteam) — The offensive posture engine: modules for recon, privesc, config and exposure plus `harden`, `harvest`, `persi
- [`rfkill`](#rfkill) — COMMAND [INDEX|TYPE]
- [`rg`](#rg) — `rg PATTERN [PATH]`: recursive regex search with context, globs, type filters, `--json`, `--count`, `--files-w
- [`runlevel`](#runlevel) — Find the current and previous system runlevel
- [`rx`](#rx) — FILE
- [`scc`](#scc) — Counts source lines, comments and blanks per language, with a total and a ratio.
- [`sd`](#sd) — A replacement tool with `sd FROM TO [FILES]`, literal by default, `-p` for preview and no in-place edit by def
- [`search`](#search) — A single search entry point over a tree with the same result shape as `rg`: pattern or regex, path filters, an
- [`secscan`](#secscan) — Audit files, directories, or /proc/*/environ for leaked secrets (redacted)
- [`seedrng`](#seedrng) — Seed the kernel RNG from seed files
- [`semver`](#semver) — Parses, compares and bumps semantic versions, including ranges and prerelease ordering.
- [`serial`](#serial) — {list|send|recv|xfer|pins|break} [PORT] [OPTS]
- [`setfattr`](#setfattr) — Set extended attributes
- [`setserial`](#setserial) — Print or set serial port parameters
- [`sg`](#sg) — Structural AST code search, YAML rule scan, and rewrite (53 languages)
- [`shellcheck`](#shellcheck) — Static analysis linter for shell scripts (`shellcheck`)
- [`snappy`](#snappy) — Decompress Snappy data (raw block or framed) to stdout
- [`snapshot`](#snapshot) — Hashes a tree into a snapshot (`-d DIR`, `-o FILE`, `.gitignore` honoured, `--format json`) or diffs two saved
- [`sqlite`](#sqlite) — Runs SQL against a database file or `:memory:`, with output as a table, CSV or JSON.
- [`sqlite3`](#sqlite3) — Run SQL queries or inspect an embedded SQLite 3 database
- [`strace`](#strace) — (-p PID[,PID...] | -r FILE | PROG [ARGS])
- [`strings`](#strings) — Display printable strings in a binary file
- [`syntax`](#syntax) — Verify that scripts parse before they are run
- [`term`](#term) — Reports the session this process is attached to: class (`none`, `dumb`, `xterm`, `screen`, `tmux`, `vt`, `othe
- [`time`](#time) — Measures one command: wall clock, user and system CPU, peak RSS, and the exit status, in a form a script can r
- [`tree`](#tree) — Prints a directory tree with depth, pattern and size limits, in text or JSON.
- [`ts`](#ts) — Prefixes each line of stdin with an elapsed-time or wall-clock stamp.
- [`ttysize`](#ttysize) — Print dimensions of stdin tty, or 80x24
- [`tun`](#tun) — {info|tap|send|recv} [IFNAME] [OPTS]
- [`ubiattach`](#ubiattach) — Attach MTD device to UBI
- [`ubidetach`](#ubidetach) — Detach MTD device from UBI
- [`ubimkvol`](#ubimkvol) — Create UBI volume
- [`ubirename`](#ubirename) — UBI_DEVICE OLD_VOLNAME NEW_VOLNAME [OLD2 NEW2]...
- [`ubirmvol`](#ubirmvol) — Remove UBI volume
- [`ubirsvol`](#ubirsvol) — Resize UBI volume
- [`ubiupdatevol`](#ubiupdatevol) — Update UBI volume
- [`unlz4`](#unlz4) — Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)
- [`unsnappy`](#unsnappy) — Decompress Snappy data (raw block or framed) to stdout
- [`volname`](#volname) — Show CD volume name of the DEVICE (default /dev/cdrom)
- [`waitfor`](#waitfor) — Blocks until a condition holds — a file exists, a line appears in a log, a port answers — or a timeout expires
- [`watchdog`](#watchdog) — Periodically write to watchdog device DEV
- [`why`](#why) — Explains one error id or code: what it means, where it comes from, what to do.
- [`wifi`](#wifi) — Debug a Wi-Fi association from both sides, on the host and on the air. `ap` enumerates BSSIDs from a capture; 
- [`xml`](#xml) — Query, convert and edit XML, with namespaces and attributes addressable.
- [`yq`](#yq) — A yq-compatible path query and edit tool for YAML and JSON.
- [`zdiff`](#zdiff) — Compare possibly compressed files
- [`zgrep`](#zgrep) — Search possibly compressed files for PATTERN
- [`zless`](#zless) — View possibly compressed files with less

## `adjtimex`

| | |
|---|---|
| source | `src/miscutils/adjtimex.c` |
| ownership | stock busybox |
| config | `ADJTIMEX` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Read or set kernel time variables. See adjtimex(2)

```
[-q] [-o OFS] [-f FREQ] [-p TCONST] [-t TICK]
Read or set kernel time variables. See adjtimex(2)


-q	Quiet
-o OFF	Time offset, microseconds
-f FREQ	Frequency adjust, integer kernel units (65536 is 1ppm)
-t TICK	Microseconds per tick, usually 10000
(positive -t or -f values make clock run faster)
-p TCONST
```

**How it does it.** The implementation is `src/miscutils/adjtimex.c` (176 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ascii`

| | |
|---|---|
| source | `src/miscutils/ascii.c` |
| ownership | stock busybox |
| config | `ASCII` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/miscutils/ascii.c` (51 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `asn1`

| | |
|---|---|
| source | `src/miscutils/asn1.c` |
| ownership | stock busybox |
| config | `ASN1` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Dump a DER/BER TLV tree

```
[-d DEPTH] [-F text|json] [FILE]
Dump a DER/BER TLV tree
-d DEPTH	Max nesting depth (default 16)
-F FMT		text (default) or json
-x		Include full value bytes (default: first 32)
Exit: 0 parsed, 1 not DER/BER or unreadable, 2 usage
```

**How it does it.** The implementation is `src/miscutils/asn1.c` (330 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `ast`, `ast-grep`, `bat`.

## `ast`

| | |
|---|---|
| source | `src/miscutils/ast.c` |
| ownership | this fork |
| config | `AST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0043-tier-b-ast-index-lua-sqlite-outline.patch`, `0074-ts-langs-53-registry.patch`, `0077-ts-langs-unified-symbols.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch` |
| in this build | yes |

**What it does.** Queries the syntax tree of a file with tree-sitter: `def` for definitions, `refs` for references, `callers`, `imports`, `callees`, `match` for a structural pattern, plus `--format json`.

```
def|query|diff|dump|langs [OPTIONS] ARGS...
Tree-sitter structural code analysis across 14 languages


Subcommands:
def FILE SYMBOL [-F text|json]	Extract exact symbol definition + version
query SEXP [-G GLOB] [--no-ignore] [-m N] [-B N] [-F text|json] [PATH...]
Run a tree-sitter S-expression query
diff OLD NEW [-F text|json]	Structural symbol diff (added/removed/modified)
dump FILE [-F text|json]	Print tree-sitter S-expression AST
langs				List supported languages and extensions
Exit: 0 ok, 1 not found / error, 2 usage
```

**How it does it.** Loads the language grammar for the file's extension from the vendored tree-sitter build (`ts_langs.h` maps extensions to grammars), parses once, and walks the tree with the query the subcommand builds. Nothing is compiled or executed.

Shared components: `json_write.h`, `ts_langs.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Text search cannot tell a definition from a call site. A real parse can, which is the difference between "this name appears here" and "this function is defined here and called from those four places".

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/discoveries/a-lazy-universal-pair-cuts-the-launch-floor-by-18-percent.md`](../../discoveries/a-lazy-universal-pair-cuts-the-launch-floor-by-18-percent.md). Links the same components as `asn1`, `ast-grep`, `bat`.

## `ast-grep`

| | |
|---|---|
| source | `src/miscutils/ast_grep_applet.c` |
| ownership | this fork |
| config | `AST_GREP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0071-llm-tools-wave-c-difft-ast-grep.patch`, `0080-llm-applets-deep-parity.patch`, `0178-linux-and-windows-grammar-sidecar.patch` |
| in this build | yes |

**What it does.** `sg`/`ast-grep`: structural search and rewrite over a tree using tree-sitter patterns, so `$A == null` matches the expression rather than the characters.

```
[run|scan] [-p PATTERN] [--rule FILE|DIR] [-c sgconfig.yml] [-r REWRITE] [-l LANG] [-A/-B/-C N] [-U] [--json] [PATH...]
Structural AST code search, YAML rule scan, and rewrite (53 languages)


-p, --pattern PAT	AST pattern with $VAR, $_, $$$ARGS metavariables
--rule FILE|DIR		YAML rule file or directory of .yml rules
-c, --config FILE	Project sgconfig.yml (ruleDirs)
-r, --rewrite STR	Replacement template using captured $VAR / $$$ARGS
-l, --lang LANG		Language (53 languages supported)
-A/-B/-C N		Context lines after/before/around each match
-U, --update-all	Apply rewrites in place (atomic)
--json			Output matches as JSON array
```

**How it does it.** Parses each candidate file with the grammar for its extension and matches the pattern's tree against it, with metavariables bound during matching; rewrites are applied through the same atomic replacement path as `replace`.

Shared components: `json_write.h`, `simd_search.h`, `ts_langs.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Formatting and naming drift break text patterns constantly. Matching on structure survives reformatting, which is what makes a codemod reliable across a repository.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md`](../../discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md), [`docs/gotchas/outline-c-function-recall-measured-against-ast-grep.md`](../../gotchas/outline-c-function-recall-measured-against-ast-grep.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/fastwalk-bb-tree.md`](../../reference/components/fastwalk-bb-tree.md), [`docs/reference/components/simd-search.md`](../../reference/components/simd-search.md). Links the same components as `asn1`, `ast`, `bat`.

## `bat`

| | |
|---|---|
| source | `src/miscutils/bat_applet.c` |
| ownership | this fork |
| config | `BAT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0069-llm-tools-wave-a-gron-sd-bat-fzf-scc.patch`, `0080-llm-applets-deep-parity.patch`, `0083-security-hardening-patchapply-run-job-bat-git-rg.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0153-refuse-non-regular-inputs.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** Prints files with syntax highlighting, line numbers, a gutter and a pager-free bounded view.

```
[-pnA] [-r A:B] [-H N] [-l LANG] [--style=S] [--wrap=character] [--terminal-width N] [--color=WHEN] [FILE...]
Display files with line numbers, headers, ranges, git gutter, and syntax color


-p, --plain		Show plain style (repeat -pp for raw)
-n, --number		Show line numbers only
-A, --show-all		Show non-printable characters
-r, --line-range N:M	Only print lines N through M (repeatable)
-H, --highlight-line N	Highlight line N (or N:M)
-l, --language LANG	Override syntax language
--style=STYLE		plain, numbers, header, grid, changes, full, auto
--wrap=MODE		never, auto, character
--terminal-width N	Wrap width (default 80 when --wrap=character)
--color=WHEN		never, always, auto
```

**How it does it.** Detects the language from the extension and path with the vendored grammar list, highlights line by line, and honours `--line-range` so a large file is read by range rather than wholly.

Shared components: `json_write.h`, `ts_langs.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Highlighting is not decoration: structure you can see is structure you can review, and a bounded range keeps a 20 000-line file from eating the context window.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`, `3`, `4`, `5`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md`](../../discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md), [`docs/discoveries/the-bash-wrapper-costs-10-ms-per-call-and-what-buys-it-back.md`](../../discoveries/the-bash-wrapper-costs-10-ms-per-call-and-what-buys-it-back.md), [`docs/gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md`](../../gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md), [`docs/instructions/four-easy-latency-wins-with-the-command-that-shows-each.md`](../../instructions/four-easy-latency-wins-with-the-command-that-shows-each.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `bbconfig`

| | |
|---|---|
| source | `src/miscutils/bbconfig.c` |
| ownership | stock busybox |
| config | `BBCONFIG` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Print the config file used by busybox build

```
Print the config file used by busybox build
```

**How it does it.** The implementation is `src/miscutils/bbconfig.c` (55 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `bc`

| | |
|---|---|
| source | `src/miscutils/bc.c` |
| ownership | this fork |
| config | `BC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch` |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Arbitrary precision calculator

```
[-sqlw] [FILE]...
Arbitrary precision calculator
```

**How it does it.** The implementation is `src/miscutils/bc.c` (7601 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `6`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `bd`

| | |
|---|---|
| source | `src/miscutils/bd.c` |
| ownership | stock busybox |
| config | `BD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/parity-bd.sh` |
| in this build | yes |

**What it does.** init | create TITLE [OPTS] | list [OPTS] | show ID | update ID [OPTS]

```
init | create TITLE [OPTS] | list [OPTS] | show ID | update ID [OPTS]
 | close ID [--reason R] | dep add|rm CHILD PARENT | ready | blocked
 | stats | export [-o FILE] | import FILE | sync | --caps
Local issue tracker over .beads/issues.jsonl
init		Create .beads/ and .beads/config
create TITLE	-t type (bug|feature|task|chore|epic), -p prio 0-4,
-a assignee, -d desc, -l label (repeatable)
list		-s status, -t type, -a assignee, -n limit, -J JSON
show ID		Full record as text, or JSON with -J
update ID	--title, --desc, -s status, -p prio, -a assignee,
--notes, -l label
close ID	Status closed, closed_at set, --reason recorded
dep add CHILD PARENT	CHILD is blocked by PARENT (--type related)
dep rm CHILD PARENT	Drop the dependency
ready		Open issues whose blockers are all closed
blocked		Open issues with at least one open blocker
stats		Counts per status and type
export		JSONL to stdout, or to -o FILE
import FILE	Merge JSONL (ids are kept; duplicates refused)
sync		Sort and atomically rewrite issues.jsonl
--caps		JSON: what this build supports and what it does not
Exit: 0 ok, 1 a finding (missing id, cycle, duplicate), 2 usage
```

**How it does it.** The implementation is `src/miscutils/bd.c` (2078 lines); it reaches the operating system through fork(2), waitpid(2), libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bd-event-log-and-prek-init-with-syntax-hook.md`](../../architecture/bd-event-log-and-prek-init-with-syntax-hook.md), [`docs/architecture/bd-interop-with-a-beads-jsonl-export.md`](../../architecture/bd-interop-with-a-beads-jsonl-export.md), [`docs/architecture/bd-leases-batch-and-prek-builtins-round-three.md`](../../architecture/bd-leases-batch-and-prek-builtins-round-three.md), [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/owned-find-prog-prek-gc-and-slot-guard.md`](../../architecture/owned-find-prog-prek-gc-and-slot-guard.md), [`docs/architecture/prek-builds-a-venv-and-bd-gates-block-ready.md`](../../architecture/prek-builds-a-venv-and-bd-gates-block-ready.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `beep`

| | |
|---|---|
| source | `src/miscutils/beep.c` |
| ownership | stock busybox |
| config | `BEEP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
-f FREQ -l LEN -d DELAY -r COUNT -n
	-f	Frequency in Hz
-l	Length in ms
-d	Delay in ms
-r	Repetitions
-n	Start new tone
```

**How it does it.** The implementation is `src/miscutils/beep.c` (151 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `bench`

| | |
|---|---|
| source | `src/miscutils/bench.c` |
| ownership | this fork |
| config | `BENCH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0012-agent-ops-bench.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-agent-utils.sh` |
| in this build | yes |

**What it does.** Times a command N times with warmup discarded, and reports the distribution (min, median, p95, max) as text or schema-1 JSON.

```
[-n N] [-w N] [--format json] [--] CMD...
Time CMD N times


-n N	Runs (default 5)
-w N	Warmup runs to discard (default 1)
--format json	Structured output (schema 1)
```

**How it does it.** Runs the command with the supervision primitives, keeps every sample, and sorts them; `-w` discards the first runs so page-cache and JIT effects do not own the result.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1). JSON it emits declares schema 1.

**Why that is useful.** A single timing is noise. A distribution with warmup removed is the smallest honest measurement, and JSON output makes a regression a comparison instead of an argument.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `bininfo`

| | |
|---|---|
| source | `src/miscutils/bininfo.c` |
| ownership | stock busybox |
| config | `BININFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Dump the structure of an ELF, PE or Mach-O file (format auto-detected)

```
[-hSsdna] [-F text|json] [-m BYTES] FILE
Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
-h	Header
-S	Sections (name, addr, off, size, flags)
-s	Symbols (demangle with `demangle')
-d	Dynamic entries / imports / load commands
-n	Notes / build metadata
-a	Audit: PIE, W+X, stripped, entry, overlay, section entropy
-l N	At most N entries per view (default 4096)
-F FMT	text (default) or json
-m BYTES	Read at most BYTES of the file (default 512M)
Exit: 0 parsed, 1 unrecognised or structurally broken, 2 usage
```

**How it does it.** The implementation is `src/miscutils/bininfo.c` (1151 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `blueteam`

| | |
|---|---|
| source | `src/miscutils/blueteam.c` |
| ownership | this fork |
| config | `BLUETEAM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0157-blueteam-defensive-mirror.patch`, `0175-blueteam-v2-secrets-cloud-hunt-triage.patch` |
| tests | `tests/blueteam-v2.sh`, `tests/blueteam.sh`, `tests/redteam.sh` |
| in this build | yes |

**What it does.** The defensive mirror: `audit` evaluates hardening controls, `baseline`/`verify` record and compare files, suids, sysctls and listeners, `ioc` hunts the artefacts red-team chains leave, `harden` prints a remediation script, `report`/`diff`/`explain`/`watch`/`attest`/`fleet` cover the rest. Every control carries `mirrors=` — the red-team finding it answers.

```
[-JqpD] [-s SEV] [-b FILE] [-w CTL[,CTL]] [--only CTL] [--root DIR] MODE
Check hardening, prove it, and diff the host against a baseline
audit		Evaluate every hardening control (default)
baseline	Write a baseline of files, sysctls and listeners
verify		Compare the host to a baseline (needs -b FILE)
ioc		Hunt artefacts the red-team chains leave behind
harden		Print a remediation script for current failures
(-x applies the safe chmod/sysctl fixes, -u replays --ledger)
report		Human report: failing controls, evidence, fixes, waivers
diff OLD NEW	Compare two baselines without touching the host
explain CTL	Why one control exists: check, evidence, refs, fix
watch		Re-evaluate and print only what changed (-i, -n)
attest FILE	Verify the HMAC sidecar of a report (--key)
fleet HOSTS	Audit a comma-separated host list over ssh
coverage PACK	Which redteam checks a blueteam control answers
hunt RULES	Hunt host/root against YARA-lite/Sigma-lite rules
triage [DIR]	Collect SHA-256 manifested IR bundle (host/procs/net/ioc)
-J,--json	JSON report
-F,--format FMT	text (default), json, ndjson, html, sarif, csv, prom
-q,--quiet	One line per control
-p,--prove	Verify controls actively (read-back, sshd -T, connect)
-D,--deep	Wider file coverage
-s,--severity SEV	info, low, med, high, crit (default info)
--fail-on SEV	Exit 3 at or above SEV (default high)
--only LIST	Comma separated control modules, see -L
-L,--list	List modules
-o,--out FILE	Write the report to FILE instead of stdout
-b,--baseline FILE	Baseline file to write or verify
-w,--waive LIST	Controls to accept as risk (comma separated)
--waivers FILE	Waiver lines: 'CTL-ID [until=YYYY-MM-DD] reason'
-c,--profile F	Only controls carrying a framework ref (cis, nist,
pci, iso, all)
-e,--evidence DIR	Write one file per open control
-S,--sign KEY	HMAC-SHA256 the baseline with KEY
-K,--key KEY	Verify the baseline MAC before trusting it
-a,--any-host	Accept a baseline recorded on another host
-C,--policy FILE	Severity/level/disable overrides, same file as waivers
-l,--level N	1 = baseline controls, 2 = baseline + strict (default 2)
-T,--state FILE	Record ctl states and mark new/fixed/regressed next run
-x,--apply	Apply the reversible fixes (needs -M)
-u,--undo	Replay the ledger in reverse
-M,--ledger FILE	Record of what was applied, for --undo
-I,--include DIR	Also hash every file under DIR into the baseline
-V,--min-coverage N	Fail when fewer than N%% of controls could be evaluated
-A,--max-age DAYS	Fail a baseline older than DAYS (verify)
-R,--sign-report KEY	Write FILE.hmac beside -o FILE
policy line: ignore=/prefix[,/prefix]  paths excluded from drift
policy line: min-score=N  fail with CTL-SCORE-GATE when index < N
-i,--interval S	watch: seconds between passes (default 5)
-n,--iterations N	watch: stop after N passes (0 = forever)
--allow-ports LIST	Ports that are expected to listen (audit)
--root DIR	Read local state from DIR (fixture / offline image)
```

**How it does it.** The same finding engine as `redteam` with inverted controls, plus a TSV baseline (boring on purpose, so `diff(1)` works), inline HMAC signing, waivers with expiry dates, and a policy file. `UNKNOWN` is a first-class state: no auditd, no procfs in an image, or an unreadable file is reported with its reason rather than as a pass.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (2), `__linux__` (10), `__APPLE__/darwin` (4), `__FreeBSD__` (3). JSON it emits declares schema 1.

**Why that is useful.** Two reports that read as one document are worth more than two good reports: the defender can see which of their controls answer which of the attacker's findings, and the attacker can read the same mapping backwards.

**How it fails.** Exit codes the source returns: `0`, `1`, `10`, `2`, `3`, `6`, `62`, `63`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/blueteam-counters-for-redteam-ctr-exp-unix-and-harden-families.md`](../../architecture/blueteam-counters-for-redteam-ctr-exp-unix-and-harden-families.md), [`docs/architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md`](../../architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md), [`docs/architecture/blueteam-scoring-signed-baselines-and-sarif.md`](../../architecture/blueteam-scoring-signed-baselines-and-sarif.md), [`docs/discoveries/coverage-stands-at-87-7-and-two-suites-were-silently-skipped.md`](../../discoveries/coverage-stands-at-87-7-and-two-suites-were-silently-skipped.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `box`

| | |
|---|---|
| source | `src/miscutils/box_applet.c` |
| ownership | this fork |
| config | `BOX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch`, `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch` |
| tests | `tests/box-parity.sh`, `tests/security-boundaries.sh`, `tests/wg-box-http.sh` |
| in this build | yes |

**What it does.** `box` with `jail`/`ns` aliases: runs a command inside a constrained environment — namespace and mount isolation on Linux, a Seatbelt profile on macOS — with fs, network, and resource limits.

```
[-D ROOT] [--json] describe|list|ps|export|diff|create|set|exec|run|stop|destroy [ARGS...]
Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)


Inspect:
describe [--host | NAME | PID]	Describe host caps, box, or running PID
list [--all]			List managed boxes (or + host jails/namespaces)
ps NAME				List live processes inside box NAME
export NAME			Print portable JSON spec for NAME
diff NAME1 NAME2		Compare policies of two boxes
Manage:
create NAME [FLAGS | -f SPEC]	Create a named persistent box
set NAME [FLAGS]		Alter policy, paths, net, hostname, or limits
exec NAME [--cwd D] [--env K=V] -- CMD...
run [FLAGS] -- CMD...		Ephemeral one-shot create + exec + destroy
stop NAME [--signal SIG]	Stop running processes in NAME
destroy|rm NAME [--force]	Tear down and remove NAME
Policy flags:
--root DIR			Root / workspace directory
--trust DIR			RO above/outside DIR, RW at and below DIR
--rw SRC[:DST]			Allow read-write path (repeatable)
--ro SRC[:DST]			Allow read-only path (repeatable)
--deny PATH			Explicitly deny path access (repeatable)
--tmpfs DST			Mount tmpfs at DST (Linux)
--net none|loopback|host|vnet	Network policy (default: none)
--proxy-port PORT		Allow ONLY outbound loopback:PORT under --net none
--proxy-sock PATH		Bridge isolated netns loopback to AF_UNIX proxy socket
--hostname NAME			Box hostname (Linux/FreeBSD)
--ns LIST			Linux namespaces (mnt,pid,net,uts,ipc,user,cgroup)
--mem SIZE --pids N --nofile N --cpu-sec N --cpus N
--env K=V --clean-env --cwd DIR --user UID[:GID] --persist --strict-fs
-D, --dir ROOT			State root (default $TMPDIR/busybox-box-<uid>)
--json, -F json|text		Output format
```

**How it does it.** On Linux: `clone(2)` with namespace flags, then mounts and `pivot_root`; on macOS: `sandbox_init` with a generated SBPL profile. The profile is derived from the requested flags, and `--strict-fs` denies by default.

Shared components: `json_write.h`, `json_read.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (4), `__FreeBSD__` (2). JSON it emits declares schema 1.

**Why that is useful.** Untrusted work — a build, a fetched script, a failing test — needs a boundary that does not depend on the program's good behaviour, and the same flag set has to mean the same thing on both platforms.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/discoveries/seatbelt-rule-precedence-is-shape-not-order.md`](../../discoveries/seatbelt-rule-precedence-is-shape-not-order.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `brief`

| | |
|---|---|
| source | `src/miscutils/brief.c` |
| ownership | this fork |
| config | `BRIEF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0014-brief.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-edit-peek-brief.sh` |
| in this build | yes |

**What it does.** Reduces line-oriented output to a bounded view that keeps every byte it shows: repeated-record folding with counts (`-d`), digit-masked grouping (`-s`), grouping by field (`-c`), top-N by count (`-t`), a minimum count (`-m`), include/exclude filters (`-o`/`-x`), a custom record separator (`-R`), and `--brief-json` for a schema-1 payload.

```
[-dsq] [-c LIST] [-t N] [-m N] [-o STR] [-x STR] [-R STR]
 [-k STR] [-f LIST] [-i SEP] [-S SEP] [-B BYTES] [-n N] [-a N]
Reduce line-oriented output to a bounded view, preserving every byte shown
-d	Group identical records and count them
-s	Group records equal after masking digits (implies -d)
-c LIST	Group by these fields (1,3-4) and show them
-t N	Order groups by count, highest first (implies -d)
-m N	Show only groups seen at least N times (implies -d)
-o STR	Show only records containing STR (repeatable, OR)
-x STR	Drop records containing STR (repeatable, OR)
-R STR	A record starts at each line containing literal STR (or ERE with -E)
-E, --regex	Treat -o, -x, -k and -R patterns as POSIX ERE regexes
--strip-ansi	Strip ANSI escape codes before matching and grouping
--head-tail	When budget cuts, keep 75% head and 25% tail of records
-q	Bare records: no "Nx " and no "+ " prefix
-k STR	Keep records containing STR verbatim, never merged
-f LIST	Show only these 1-based fields (1,3-4); input may be reformatted
-i SEP	Field separators for -f/-c (default: space and tab)
-S SEP	Join -f fields with SEP (default: one space)
-B N	Output budget in bytes (default 8000)
-n N	Maximum distinct records kept (default 2000)
-a N	Samples shown per group, 1-8 (default 1)
-F, --format FMT	text (default) or json (schema 1)
A group prints as "Nx <first line>"; further -a samples print
with a "+ " prefix so they cannot be read as repeats.
A record is one line, or - with -R - every line up to the next
match, so a commit, a test failure or a stack trace is one record.
Records are shown whole or not at all: the budget never cuts one.
Grouping is on the original record, so -f can never merge two
records that differ only outside the shown fields. -c groups on
the projected record instead, which is what makes it an aggregate.
Records are bytes: an embedded NUL is kept, not treated as a line
break, and the marker reports nul=<n> when any record held one.
-o and -x are the selection: "brief -o error -o warning" is the
failures of any tool, without a format registry. Combined with -c
and -t it counts instead of listing: -o error -c 1 -t 10 is the ten
files with the most errors. -i : makes that work on colon-delimited
output such as grep -n or a compiler diagnostic.
The marker carries in_bytes and bytes, so the saving of every call
is measurable without a ledger file.
-F json returns the same numbers plus a summary sentence, hints
naming the flag that would change the answer, a reason in
truncated_by, and one object per group whose line carries the
record itself - no count prefix, no trailing newline.
```

**How it does it.** Streams lines once, maintaining a small map of normalised records to counts, and emits a head, a tail and the ranked middle under a byte budget (`-B`). Normalisation is what makes it work on build logs: `-s` masks digits so `fetched 41 of 900` and `fetched 42 of 900` fold together, which is where the signal is.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** A 100 000-line log has maybe thirty distinct lines in it. Folding is lossless in the sense that matters — the shape survives, the volume does not — and it is the difference between an agent that can see a failure and one that drowns in it.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `bt`

| | |
|---|---|
| source | `src/miscutils/bt.c` |
| ownership | stock busybox |
| config | `BT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/bt.sh` |
| in this build | yes |

**What it does.** scan [-t SEC] [--le|--classic] | traffic|sniff -r PCAP|-i HCI|-|-w OUT [-D]

```
[-J] list|devices|map|doctor|cos COD|addr MAC|cf
scan [-t SEC] [--le|--classic] | traffic|sniff -r PCAP|-i HCI|-|-w OUT [-D]
Bluetooth controllers, devices, topology and HCI traffic
list		Controllers: address, name, powered, discoverable, links
devices		Every paired or recently seen device: address, name,
class of device, flags, RSSI, source
scan		Discover what is in range now (classic inquiry + LE)
map		Topology tree: controller -> device -> services
traffic		Decode HCI: commands, events, ACL, L2CAP CIDs, LE
advertising reports, per-device counters
sniff		Capture as it arrives and write pcapng: a live HCI
monitor socket, or a record stream on stdin (-i -)
doctor		Findings: stuck links, weak RSSI, paired but never
connected, duplicate names on different addresses
cos COD		Decode a class of device (hex or decimal)
addr MAC	Normalise an address, say public or random LE
cf		Which Darwin frameworks this build can load
-J,--json	JSON (schema 1 for list/devices/scan/map, 2 for traffic)
-a,--all	Include recently seen devices, not only paired ones
-r,--read FILE	Capture to decode (pcap or pcapng)
-i,--iface DEV	Controller (hciN) for a live monitor socket, or a path;
'-' reads framed monitor records on stdin
-t,--timeout SEC	Scan/listen duration (default 8)
-n,--count N	Stop after N packets (traffic)
-w,--write FILE	Write the traffic back out as pcapng
-f,--filter ADDR	Only this address (or a MAC prefix)
-F,--format FMT	text (default) or json
-L,--le		LE scan only
-C,--classic	Classic inquiry only
-D,--decode	One line per packet, not only the summary
-q,--quiet	Summary only: no device table, no per-packet lines
Exit: 0 nothing wrong, 1 a finding (doctor), 2 usage error
```

**How it does it.** The implementation is `src/miscutils/bt.c` (1348 lines); it reaches the operating system through dlopen(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__APPLE__/darwin` (9). JSON it emits declares schema 1, 2.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bt-one-model-three-backends-and-what-each-layer-refuses-to-claim.md`](../../architecture/bt-one-model-three-backends-and-what-each-layer-refuses-to-claim.md), [`docs/gotchas/a-zero-argument-call-to-a-bash-function-defined-in-an-if-block.md`](../../gotchas/a-zero-argument-call-to-a-bash-function-defined-in-an-if-block.md), [`docs/gotchas/default-y-does-not-build-an-applet-here-build-sh-s-extra-config.md`](../../gotchas/default-y-does-not-build-an-applet-here-build-sh-s-extra-config.md), [`docs/gotchas/linking-iokit-into-busybox-and-the-four-traps-on-the-way.md`](../../gotchas/linking-iokit-into-busybox-and-the-four-traps-on-the-way.md), [`docs/instructions/btsnoop-is-what-btmon-and-packetlogger-write-the-layout-and-the.md`](../../instructions/btsnoop-is-what-btmon-and-packetlogger-write-the-layout-and-the.md), [`docs/instructions/capture-bluetooth-hci-from-anywhere-i-reads-a-monitor-record.md`](../../instructions/capture-bluetooth-hci-from-anywhere-i-reads-a-monitor-record.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `buildinfo`

| | |
|---|---|
| source | `src/miscutils/buildinfo.c` |
| ownership | stock busybox |
| config | `BUILDINFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Report the toolchain and module provenance of an executable

```
[-F text|json] FILE
Report the toolchain and module provenance of an executable
-F FMT	text (default) or json
Exit: 0 found something, 1 nothing known, 2 usage
```

**How it does it.** The implementation is `src/miscutils/buildinfo.c` (371 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `bus`

| | |
|---|---|
| source | `src/miscutils/bus_applet.c` |
| ownership | stock busybox |
| config | `BUS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** {caps|list|send|recv|xfer|ctl|tap|replay} [OPTS] [URI] [ARGS...]

```
{caps|list|send|recv|xfer|ctl|tap|replay} [OPTS] [URI] [ARGS...]
Cross-platform hardware, network, and kernel bus tool


caps [-J]                      Show bus & kernel capability table
list [SCHEME] [-J]             Enumerate bus devices/endpoints
send URI [-x HEX|-s STR] [-t MS] [--tap FILE] [-J]
recv URI [-n LEN] [-c CNT] [-t MS] [-x] [--tap FILE] [-J]
xfer URI [-x HEX|-s STR] [-r RXLEN] [-t MS] [--tap FILE] [-J]
ctl  URI CMD [ARG] [-J]        Run bus control command
tap  URI [-w FILE.pcapng|-L FILE.ndjson] [-c CNT] [-t MS] [-x] [-J]
replay FILE [DEST_URI] [-J]    Inspect or replay PCAP-NG/NDJSON capture
```

**How it does it.** The implementation is `src/miscutils/bus_applet.c` (598 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `cert`

| | |
|---|---|
| source | `src/miscutils/cert.c` |
| ownership | this fork |
| config | `CERT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0182-netaddr-and-networking-debug-suite.patch` |
| tests | `tests/cov-tls.sh`, `tests/netdebug-suite.sh` |
| in this build | yes |

**What it does.** Inspects a certificate or chain: subject, issuer, validity, SANs, key type and size, and the days remaining.

```
inspect|verify|audit [OPTIONS] TARGET
Inspect, verify, or audit X.509 certificates and TLS endpoints


inspect [-F text|json] [--sni HOST] [--connect H:P] [--alpn P]
[--ca CA.pem] [--cert C.pem --key K.pem] [--starttls smtp|postgres]
FILE|HOST[:PORT]
verify --ca CA.pem [-F text|json] CERT	Verify CERT against CA bundle
audit [--warn-days N] [--check-mtls] [--matrix] [--ca CA.pem]
[--sni HOST] [--connect H:P] [-F text|json] HOST[:PORT]
Exit: 0 ok/valid, 1 error/invalid/findings, 2 usage
```

**How it does it.** Parses the DER/PEM with the vendored TLS stack's ASN.1 reader and prints the fields; no network access is needed.

Shared components: `json_write.h`, `bb_tls.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Expiry is the most common certificate incident, and it is answerable from a file.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/instructions/discover-lan-devices-with-busybox-tree-scan-b-r-arp-an-is-empty.md`](../../instructions/discover-lan-devices-with-busybox-tree-scan-b-r-arp-an-is-empty.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/tls.md`](../../reference/components/tls.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `chat`

| | |
|---|---|
| source | `src/miscutils/chat.c` |
| ownership | stock busybox |
| config | `CHAT` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** EXPECT [SEND [EXPECT [SEND]]...]

```
EXPECT [SEND [EXPECT [SEND]]...]
Useful for interacting with a modem connected to stdin/stdout.

A script consists of "expect-send" argument pairs.

Example:

chat '' ATZ OK ATD123456 CONNECT '' ogin: pppuser word: ppppass '~'
```

**How it does it.** The implementation is `src/miscutils/chat.c` (530 lines); it reaches the operating system through poll(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `check`

| | |
|---|---|
| source | `src/miscutils/check.c` |
| ownership | this fork |
| config | `CHECKTBL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0017-check-tabular-runner.patch`, `0045-check-stdin-and-leak-fix.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/llm-support.sh`, `tests/security-boundaries.sh` |
| in this build | yes |

**What it does.** Runs a table of test cases from a file or stdin: `-f FILE`, `-v` to show the output of failing cases, `--list` to print case names without running, `--only NAME` for one case, `--format json` for a schema-1 result.

```
[-f FILE] [-v] [--list] [--only NAME] [-B N] [--after NAME] [--format json]
Run test cases from FILE (default: stdin)


-f FILE	Case table
-v	Show output of failing cases
--list	Print case names, run nothing
--only NAME	Run just this case
-B, --max-output-bytes N	Report budget (default 65536)
-A, --after NAME	Resume after the case named NAME (from a truncated report)
--format json	Structured output (schema 1)
```

**How it does it.** Each case is a row describing a command and its expectation; the runner executes them in order with the same supervision primitives as `run`, and reports the first mismatches rather than a wall of output.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1). JSON it emits declares schema 1.

**Why that is useful.** A behaviour suite written as data can be reviewed, extended and diffed by whoever owns the tool, and it runs in one process instead of a shell script per assertion.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `checkpoint`

| | |
|---|---|
| source | `src/miscutils/checkpoint.c` |
| ownership | this fork |
| config | `CHECKPOINT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Content-addressed file snapshots under DIR (default .busybox-agent)

```
[-d DIR] save PATH... | list | restore PATH [--version H|--tag T] [--dry-run] | diff PATH
Content-addressed file snapshots under DIR (default .busybox-agent)
-d, --dir DIR	Store directory (default .busybox-agent)
--tag T		Label this save / select this tag
--version H	Restore this sha256 instead of the latest
--dry-run	restore: report, write nothing
--format FMT	text (default) or json
```

**How it does it.** The implementation is `src/miscutils/checkpoint.c` (518 lines); it reaches the operating system through flock(2), SHA-256, libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/decisions/llm-support-next-wave-safety-verbs-before-new-applets-13-kb-of.md`](../../decisions/llm-support-next-wave-safety-verbs-before-new-applets-13-kb-of.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `clip`

| | |
|---|---|
| source | `src/miscutils/clip.c` |
| ownership | this fork |
| config | `CLIP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0170-clip-term-terminal-contract.patch` |
| tests | `tests/tty-clip.sh` |
| in this build | yes |

**What it does.** Moves text between stdin/stdout and the clipboard of the terminal the user is actually sitting at: `copy` (stdin), `paste` (to stdout), `copy-file FILE`, plus `info` and `list`. Backends: OSC 52, tmux buffers, GNU screen registers, and the native pbcopy/pbpaste, wl-copy, xclip/xsel tools. `pbcopy` and `pbpaste` are aliases, so a script written for macOS works unchanged.

```
[-Jqn] [-v VIA] [-s SEL] [-m N] {copy|paste|copy-file FILE|info|list}
Move text between stdin/stdout and the clipboard of the terminal you use
copy		stdin -> clipboard
paste		clipboard -> stdout
copy-file FILE	FILE -> clipboard
info		What kind of session this is, and which backend would be used
list		Every backend, and whether it is available here
-J,--json	Schema-1 output for info and list
-q,--quiet	No diagnostic line on stderr
-n,--dry-run	Print what would be written or run; touch nothing
-v,--via NAME	Force a backend: osc52, tmux, screen, pbcopy,
wl-copy, xclip, xsel
-s,--sel SEL	clipboard (default) or primary (X11 only)
-m,--max N	Refuse a payload larger than N bytes (default 100000)
OSC 52 is the channel that crosses ssh: the text lands on the terminal
in front of you, not on the host you are logged in to.
```

**How it does it.** It detects the session first (`bb_tty.h`: which fds are terminals, TERM class, $TMUX/$STY/$SSH_TTY/$SSH_CONNECTION, truecolor, window size) and then picks a backend by session shape, not by what happens to be installed: a multiplexer's own buffer first (it works whatever the terminal supports), then — inside a multiplexer or over ssh without a forwarded display — OSC 52, then the native tools, with OSC 52 as the last resort. The escape goes to /dev/tty rather than stdout, so `cmd | clip copy` leaves the pipe clean; under tmux it is wrapped in DCS passthrough (`ESC P tmux; … ESC \`) because a bare OSC 52 is dropped by tmux before 3.3. base64 is written without line breaks because the payload must be a single token.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (4). JSON it emits declares schema 1.

**Why that is useful.** The clipboard lives on the client, in one of six places, and a program cannot tell which by looking. Over ssh the only channel that crosses the wire is OSC 52; inside tmux the only channel that works regardless of the terminal is tmux's buffer; on a local desktop the native tool is the real clipboard. Choosing wrong is silent — the text simply never arrives — so every choice is reported, and a native backend that cannot reach a display falls back to the escape with a message rather than failing.

**How it fails.** Exit codes the source returns: `0`, `1`. OSC 52 is write-only: terminals do not answer the read query, so `paste` uses a native tool and says so when there is none. A screen register cannot be read back either — paste there with C-a ].

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md`](../../instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `codec`

| | |
|---|---|
| source | `src/miscutils/codec.c` |
| ownership | this fork |
| config | `CODEC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0039-tier3-coding-agent-applets.patch`, `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch` |
| tests | `tests/cov-data-formats.sh` |
| in this build | yes |

**What it does.** Encodes and decodes base64/base32/hex/URL/HTML entities, with streaming input.

```
url-encode|url-decode|url-parse|b64url-encode|b64url-decode|jwt|hmac [ARGS...]
Developer encoding, URL, JWT and HMAC utilities
url-encode [STR]		Percent-encode STR or stdin
url-decode [STR]		Percent-decode STR or stdin
url-parse URL [-F json]		Parse scheme/host/port/path/query/params
b64url-encode [STR]		Base64url encode (unpadded)
b64url-decode [STR]		Base64url decode
jwt [TOKEN] [-F json]		Decode JWT header/payload and check exp
jwt-verify [--secret S|--key PEM] TOKEN	Verify JWT (HS256/RS256/ES256)
hmac -a ALGO -k KEY [STR]	HMAC hex digest (sha256|sha512|sha1)
-d auto [STR]			Peel layered encodings/compression (repeatable)
xor [-n N] [STR]		Single-byte XOR key search with scoring
hex-decode | hex-encode [STR]	Hex to/from bytes
```

**How it does it.** Table-driven conversion over a bounded buffer, so a stream is transformed without loading it.

Shared components: `json_write.h`, `json_read.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Every triage session needs one of these, and reaching for `python3 -c` to get base64 is a dependency and a security review.

**How it fails.** Exit codes the source returns: `0`, `1`, `62`, `63`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `codestat`

| | |
|---|---|
| source | `src/miscutils/codestat.c` |
| ownership | this fork |
| config | `CODESTAT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch` |
| in this build | yes |

**What it does.** Smaller sibling of `scc`: per-language totals with a machine-readable output.

```
[--no-ignore] [-F text|json] [DIR...]
Count files, code, comment, and blank lines by language


--no-ignore	Do not apply .gitignore rules
-F, --format FMT	text (default) or json
```

**How it does it.** The same detection and counting, narrower output.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** When only the totals are wanted, a smaller answer is a better one.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md`](../../discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md), [`docs/gotchas/bench-docker-guest-measure-a-b-in-one-container-or-the-numbers.md`](../../gotchas/bench-docker-guest-measure-a-b-in-one-container-or-the-numbers.md), [`docs/instructions/security-adversarial-suite-is-the-boundary-gate.md`](../../instructions/security-adversarial-suite-is-the-boundary-gate.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `conspy`

| | |
|---|---|
| source | `src/miscutils/conspy.c` |
| ownership | stock busybox |
| config | `CONSPY` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** A text-mode VNC like program for Linux virtual consoles.

```
[-vcsndfFQ] [-x COL] [-y LINE] [CONSOLE_NO]
A text-mode VNC like program for Linux virtual consoles.
To exit, quickly press ESC 3 times.
-v	Don't send keystrokes to the console
-c	Create missing /dev/{tty,vcsa}N
-s	Open a SHELL session
-n	Black & white
-d	Dump console to stdout
-f	Follow cursor
-F	Assume console is on a framebuffer device
-Q	Disable exit on ESC-ESC-ESC
-x COL	Starting column
-y LINE	Starting line
```

**How it does it.** The implementation is `src/miscutils/conspy.c` (573 lines); it reaches the operating system through vfork(2), fork(2), exec(2), poll(2), ioctl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `crond`

| | |
|---|---|
| source | `src/miscutils/crond.c` |
| ownership | this fork |
| config | `CROND` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | no |

**What it does.** IF_FEATURE_CROND_D(

```
[-fbS] [-l N] " IF_FEATURE_CROND_D("[-d N] ") "[-L LOGFILE] [-c DIR]
	-f	Foreground
-b	Background (default)
-S	Log to syslog (default)
-l N	Set log level. Most verbose 0, default 8
IF_FEATURE_CROND_D(

-d N	Set log level, log to stderr
)

-L FILE	Log to FILE
-c DIR	Cron dir. Default:"CONFIG_FEATURE_CROND_DIR"/crontabs
```

**How it does it.** The implementation is `src/miscutils/crond.c` (1177 lines); it reaches the operating system through vfork(2), fork(2), exec(2), readdir(3), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `crontab`

| | |
|---|---|
| source | `src/miscutils/crontab.c` |
| ownership | this fork |
| config | `CRONTAB` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_REQUIRE |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | no |

**What it does.** FILE	Replace crontab by FILE ('-': stdin)

```
[-c DIR] [-u USER] [-ler]|[FILE]
	-c	Crontab directory
-u	User
-l	List crontab
-e	Edit crontab
-r	Delete crontab
FILE	Replace crontab by FILE ('-': stdin)
```

**How it does it.** The implementation is `src/miscutils/crontab.c` (231 lines); it reaches the operating system through vfork(2), fork(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `csv`

| | |
|---|---|
| source | `src/miscutils/csv.c` |
| ownership | this fork |
| config | `CSV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/cov-data-formats.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Reads CSV as JSON, queries columns, and writes CSV back with correct quoting.

```
[-d CHAR] [--header] [--columns LIST] [-f FMT] [FILE]
Parse CSV and print rows
-d CHAR		Delimiter (default ,)
-H, --header	First row is the header (JSON keys)
-c, --columns LIST	1-based indices or header names, comma separated
-f, --format FMT	text (TSV, default) or json (NDJSON)
```

**How it does it.** A two-state (in-quotes/out-of-quotes) splitter that follows RFC 4180 including doubled quotes, feeding the same value model.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** CSV looks trivial and is not: a naive split on commas corrupts every field that contains one, and `bb_csv_write_field` exists so the output side does not either.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md`](../../instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `ctraudit`

| | |
|---|---|
| source | `src/miscutils/ctraudit.c` |
| ownership | this fork |
| config | `CTRAUDIT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Audit container, jail, or sandbox isolation posture (read-only)

```
[-J] [-f PROC_DIR] [--probe-seccomp] [--scan-suid DIR]
Audit container, jail, or sandbox isolation posture (read-only)


-J			Emit JSON report
-f PROC_DIR		Read Linux procfs files from fixture DIR
--probe-seccomp		Safely probe sensitive syscalls in child (Linux)
--scan-suid DIR		Scan DIR for SUID/SGID/file-cap binaries
```

**How it does it.** The implementation is `src/miscutils/ctraudit.c` (489 lines); it reaches the operating system through fork(2), sysctlbyname(3), /proc, readdir(3), waitpid(2), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (5), `__APPLE__/darwin` (7), `__FreeBSD__` (4). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/gotchas/a-new-applet-needs-oldconfig-and-a-fresh-applet-tables.md`](../../gotchas/a-new-applet-needs-oldconfig-and-a-fresh-applet-tables.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `dc`

| | |
|---|---|
| source | `src/miscutils/bc.c` |
| ownership | this fork |
| config | `BC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch` |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_DC_BIG("[-x] ")"[-eSCRIPT]... [-fFILE]... [FILE]...

```
IF_FEATURE_DC_BIG("[-x] ")"[-eSCRIPT]... [-fFILE]... [FILE]...
Tiny RPN calculator. Operations:
Arithmetic: + - * / % ^
IF_FEATURE_DC_BIG(

~ - divide with remainder
| - modular exponentiation
v - square root
```

**How it does it.** The implementation is `src/miscutils/bc.c` (7601 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `6`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/dc-lives-in-bc-c-and-now-matches-linux-mkpasswd-s-fix-does-not.md`](../../gotchas/dc-lives-in-bc-c-and-now-matches-linux-mkpasswd-s-fix-does-not.md), [`docs/gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md`](../../gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md), [`docs/gotchas/mkpasswd-needs-the-algo-set-after-oldconfig-dc-is-not-built.md`](../../gotchas/mkpasswd-needs-the-algo-set-after-oldconfig-dc-is-not-built.md), [`docs/gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md`](../../gotchas/parity-dead-ends-opterr-does-not-silence-dc-usage-edits-may-not.md), [`docs/gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md`](../../gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md), [`docs/instructions/arch-reports-aarch64-on-darwin-the-usage-text-is-cached.md`](../../instructions/arch-reports-aarch64-on-darwin-the-usage-text-is-cached.md).

## `demangle`

| | |
|---|---|
| source | `src/miscutils/demangle.c` |
| ownership | stock busybox |
| config | `DEMANGLE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Demangle Itanium C++, Rust and Go symbols (stdin if no arg)

```
[-q] [SYMBOL...]
Demangle Itanium C++, Rust and Go symbols (stdin if no arg)
-q	Print only symbols that changed
Exit: 0 ok, 1 nothing could be read
```

**How it does it.** The implementation is `src/miscutils/demangle.c` (603 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/demangle-has-no-rust-v0-and-tree-scan-has-no-suite.md`](../../discoveries/demangle-has-no-rust-v0-and-tree-scan-has-no-suite.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `devfsd`

| | |
|---|---|
| source | `src/miscutils/devfsd.c` |
| ownership | stock busybox |
| config | `DEVFSD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** mntpnt [-v]" IF_DEVFSD_FG_NP("[-fg][-np]")

```
mntpnt [-v]" IF_DEVFSD_FG_NP("[-fg][-np]")


Manage devfs permissions and old device name symlinks


mntpnt	The mount point where devfs is mounted
-v	Print the protocol version numbers for devfsd
and the kernel-side protocol version and exit
IF_DEVFSD_FG_NP(

-fg	Run in foreground
-np	Exit after parsing the configuration file
and processing synthetic REGISTER events,
don't poll for events
)
```

**How it does it.** The implementation is `src/miscutils/devfsd.c` (1870 lines); it reaches the operating system through ioctl(2), regcomp(3), /proc, readdir(3), setpgid(2), sigaction(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `10`, `11`, `12`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `devmem`

| | |
|---|---|
| source | `src/miscutils/devmem.c` |
| ownership | stock busybox |
| config | `DEVMEM` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** ADDRESS [WIDTH [VALUE]]

```
ADDRESS [WIDTH [VALUE]]
Read/write from physical address


ADDRESS	Address to act upon
WIDTH	Width (8/16/...)
VALUE	Data to be written
```

**How it does it.** The implementation is `src/miscutils/devmem.c` (173 lines); it reaches the operating system through mmap(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `diffstat`

| | |
|---|---|
| source | `src/miscutils/diffstat.c` |
| ownership | this fork |
| config | `DIFFSTAT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0037-tier1-run-log-edit-fixes.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-edit-peek-brief.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Summarises a unified diff: files, added and removed lines, per file and total.

```
[-H] [-f FMT] [FILE]
Count added/removed lines per file (or per hunk) in a unified diff
-H, --hunks		Emit per-hunk ranges, counts and headers
-f, --format FMT	text (default), json or ndjson
```

**How it does it.** Scans for `---`/`+++` headers and counts `+`/`-` lines within each hunk, treating `+++`/`---` as headers rather than content.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** The shape of a change is often all that is needed to decide whether to read it.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/decisions/llm-support-next-wave-safety-verbs-before-new-applets-13-kb-of.md`](../../decisions/llm-support-next-wave-safety-verbs-before-new-applets-13-kb-of.md), [`docs/instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md`](../../instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `difft`

| | |
|---|---|
| source | `src/miscutils/difft_applet.c` |
| ownership | this fork |
| config | `DIFFT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0071-llm-tools-wave-c-difft-ast-grep.patch`, `0080-llm-applets-deep-parity.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** A structural diff that compares syntax trees, so reformatting does not obscure a semantic change.

```
[--display inline|side-by-side|json] [--width N] [--color=WHEN] [--exit-code] [--check-only] [-C N] [--binary] OLD NEW
Structural AST-aware diff across 14 languages (files or directories)


--display MODE		inline (default), side-by-side, json
--width N		Terminal width for side-by-side (default 120)
--color=WHEN		auto, always, never
--exit-code		Exit 1 when syntactic changes exist
--check-only		Report only whether files differ syntactically
--skip-unchanged	Emit nothing for syntactically identical files
--check-comments	Treat comment changes as syntactic changes
--binary		Byte-level diff: hunks as @0xOFF -N +M, no parsing
--context N		Context lines around hunks (default 3)
--override GLOB:LANG	Override language for matching paths
```

**How it does it.** Parses both sides with tree-sitter and aligns nodes by structure; the text diff is the fallback when a grammar is missing.

Shared components: `json_write.h`, `ts_langs.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Reviewing a change that is 90% whitespace is a waste of the reviewer's attention, and structural diff removes it.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md`](../../discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/four-easy-latency-wins-with-the-command-that-shows-each.md`](../../instructions/four-easy-latency-wins-with-the-command-that-shows-each.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `doctor`

| | |
|---|---|
| source | `src/miscutils/doctor.c` |
| ownership | this fork |
| config | `DOCTOR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0008-agent-ops-run.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0124-multi-libc-glibc-musl-caps-and-nslookup.patch`, `0126-win32-single-binary-support.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/bt.sh` |
| in this build | yes |

**What it does.** Checks this binary's own environment: which applets are present, which managed tools resolve on PATH, whether the platform features the toolbelt expects are available, and ends with an ok/not-ok verdict.

```
[-bp] [-d TOOL,TOOL...] [-F FMT]
Report the runtime environment without dumping secrets
-b, --build	Also report toolchain and tree layout
-p, --project	Probe project manifests, VCS, runtimes and disk space
-d, --deps LIST	Comma-separated tools to locate
-F, --format FMT	text (default) or json
```

**How it does it.** Probes the running binary and the environment (PATH, temp dir, /proc or sysctl availability, PTY support) and reports each item with the evidence it used.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (2), `__linux__` (2), `__APPLE__/darwin` (5), `__FreeBSD__` (3). JSON it emits declares schema 1.

**Why that is useful.** A toolbelt that silently degrades is worse than one that refuses. Naming what is missing, before the work starts, is cheaper than debugging the symptom later.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bt-one-model-three-backends-and-what-each-layer-refuses-to-claim.md`](../../architecture/bt-one-model-three-backends-and-what-each-layer-refuses-to-claim.md), [`docs/architecture/debugging-a-wi-fi-association-from-the-files-the-kernel-already.md`](../../architecture/debugging-a-wi-fi-association-from-the-files-the-kernel-already.md), [`docs/architecture/nanosecond-dmesg-stamps-41-ns-resolution-on-both-platforms-and.md`](../../architecture/nanosecond-dmesg-stamps-41-ns-resolution-on-both-platforms-and.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `dotenv`

| | |
|---|---|
| source | `src/miscutils/dotenv.c` |
| ownership | this fork |
| config | `DOTENV` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0039-tier3-coding-agent-applets.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-data-formats.sh` |
| in this build | yes |

**What it does.** Reads, validates and exports `.env` files, and can print them as JSON or shell.

```
[-f FILE] [-g KEY] [-krc] [--ini] [--set KEY=VAL] [--delete KEY] [-F FMT]
Safely inspect or edit .env / .ini files (no shell execution)
-f, --file FILE		Input file (default .env, or '-' for stdin)
-g, --get KEY		Read value for KEY (or section.key with --ini)
-k, --keys-only		Print key names only (never print values)
-r, --redact		Mask values as *** (with length)
-c, --check		Validate syntax only
--ini			Parse [section] INI syntax
--set KEY=VAL		Set or add KEY=VAL atomically
--delete KEY		Remove KEY atomically
-F, --format FMT	text (default) or json
```

**How it does it.** A parser for the shell-compatible subset (quotes, escapes, comments, `export`), with a strict mode that reports the first malformed line.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Config that a shell will source must be parsed the way the shell will parse it; anything else is a guess.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `duckdb`

| | |
|---|---|
| source | `src/miscutils/duckdb_applet.c` |
| ownership | this fork |
| config | `DUCKDB` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0078-curl-and-duckdb-applets.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch` |
| in this build | yes |

**What it does.** Runs analytical SQL over Parquet, CSV and JSON through the embedded engine, distinguishing `:memory:` from a file argument.

```
[DB] [-c SQL]... [-f FILE] [-readonly] [-box|-markdown|-json|-jsonlines|-csv|-tsv|-list] [-noheader]
Run analytical SQL queries over local CSV/TSV/JSON/NDJSON/SQLite files


-c SQL		Execute SQL statement (repeatable)
-f FILE		Read SQL from FILE
-readonly	Open DB read-only
-box		Unicode box table output (default)
-markdown	Markdown table output
-json		JSON array output
-jsonlines	NDJSON output
-csv,-tsv	CSV / TSV output
-list,-table	Pipe-separated / ASCII table output
-noheader	Suppress header row
-bail		Stop on first SQL error
-version	Print version
```

**How it does it.** Uses the embedded DuckDB C API; the `:memory:` case is detected explicitly so a database file is never created from a SQL string.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Analytical queries over files are a common need in triage and reporting, and doing them in-process removes a dependency on a Python data stack.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md`](../../discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md), [`docs/gotchas/four-more-readers-blocked-on-a-tree-chosen-fifo.md`](../../gotchas/four-more-readers-blocked-on-a-tree-chosen-fifo.md), [`docs/instructions/one-binary-plan-now-records-subset-absorptions.md`](../../instructions/one-binary-plan-now-records-subset-absorptions.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `elf`

| | |
|---|---|
| source | `src/miscutils/bininfo.c` |
| ownership | stock busybox |
| config | `BININFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Dump the structure of an ELF, PE or Mach-O file (format auto-detected)

```
[-hSsdna] [-F text|json] [-m BYTES] FILE
Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
-h	Header
-S	Sections (name, addr, off, size, flags)
-s	Symbols (demangle with `demangle')
-d	Dynamic entries / imports / load commands
-n	Notes / build metadata
-a	Audit: PIE, W+X, stripped, entry, overlay, section entropy
-l N	At most N entries per view (default 4096)
-F FMT	text (default) or json
-m BYTES	Read at most BYTES of the file (default 512M)
Exit: 0 parsed, 1 unrecognised or structurally broken, 2 usage
```

**How it does it.** The implementation is `src/miscutils/bininfo.c` (1151 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `elfinfo`

| | |
|---|---|
| source | `src/miscutils/elfinfo.c` |
| ownership | stock busybox |
| config | `ELFINFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Inspect ELF or Mach-O binary hardening, interpreter, NEEDED libs & RPATH

```
[-J] FILE...
Inspect ELF or Mach-O binary hardening, interpreter, NEEDED libs & RPATH


-J	Emit JSON lines
```

**How it does it.** The implementation is `src/miscutils/elfinfo.c` (391 lines); it reaches the operating system through mmap(2), libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `entropy`

| | |
|---|---|
| source | `src/miscutils/entropy.c` |
| ownership | stock busybox |
| config | `ENTROPY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Per-block Shannon entropy (0.00-8.00 bits/byte)

```
[-b BLOCK] [-m MAXBLOCKS] [-F text|json|csv] [-q] [FILE]
Per-block Shannon entropy (0.00-8.00 bits/byte)
-b BLOCK	Block size in bytes (default 4096)
-m N		Emit at most N blocks (default 256)
-F FMT		text (default), json or csv
-q		Summary line only
Exit: 0 read, 1 unreadable, 2 usage
```

**How it does it.** The implementation is `src/miscutils/entropy.c` (215 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `fbsplash`

| | |
|---|---|
| source | `src/miscutils/fbsplash.c` |
| ownership | stock busybox |
| config | `FBSPLASH` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** BAR_LEFT,BAR_TOP,BAR_WIDTH,BAR_HEIGHT

```
-s IMGFILE [-c] [-d DEV] [-i INIFILE] [-f CMD]
	-s	Image
-c	Hide cursor
-d	Framebuffer device (default /dev/fb0)
-i	Config file (var=value):
BAR_LEFT,BAR_TOP,BAR_WIDTH,BAR_HEIGHT
BAR_R,BAR_G,BAR_B,IMG_LEFT,IMG_TOP
-f	Control pipe (else exit after drawing image)
commands: 'NN' (% for progress bar) or 'exit'
```

**How it does it.** The implementation is `src/miscutils/fbsplash.c` (569 lines); it reaches the operating system through ioctl(2), mmap(2), /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `fd`

| | |
|---|---|
| source | `src/miscutils/fd_applet.c` |
| ownership | this fork |
| config | `FD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** `fd [PATTERN] [PATH]`: find files by name or regex, with `--type`, `--ext`, `--depth`, `--hidden`, `--follow`, `--exec`, and JSON output.

```
[-HigFpLa10q] [-t TYPE]... [-e EXT]... [-E GLOB]... [-S SIZE]... [-d N]

       [--min-depth N] [--changed-within T] [--changed-before T]

       [--max-results N] [-j N] [--] [PATTERN] [PATH...]
Find entries in the filesystem (fd-compatible)
-H,--hidden	Include hidden entries
-I,-u,--no-ignore	Ignore nothing (implies --hidden); -uu, -uuu widen further
--no-require-git	Honour .gitignore outside a repository
-i,--ignore-case	Case-insensitive match
-s,--case-sensitive	Case-sensitive match
-g,--glob	PATTERN is a glob
-F,--fixed-strings	PATTERN is a literal substring
--exact	PATTERN must match the whole name
--and PAT	Additional required pattern (repeatable)
-p,--full-path	Match against the absolute path
-a,--absolute-path	Print absolute paths
-0,--print0	NUL separated output
-l,--list-details	Run 'ls -l' on the results
-t,--type TYPE	f/d/l/x/e/s/p/b/c (repeatable)
-e,--extension EXT	Extension filter (repeatable)
-E,--exclude GLOB	Exclude matching entries (repeatable)
-S,--size [+-]N[bkmgt|ki|mi|gi|ti]	Size filter (repeatable)
--changed-within T	Newer than T (10h, 2d, YYYY-MM-DD, @epoch)
--changed-before T	Older than T
-d,--max-depth N	Depth limit
--min-depth N	Minimum depth
--max-results N	Stop after N results (0 = unlimited); -1 means 1
-L,--follow	Follow symlinks
--prune	Report matching directories without descending
--one-file-system	Stay on one filesystem
--strip-cwd-prefix[=when]	Drop the leading ./
-C,--base-directory DIR	chdir first
--search-path DIR	Alternative to the positional PATH
--ignore-file PATH	Extra gitignore file
-q,--quiet	Print nothing; exit 0 if a match exists
-j,--threads N	Worker hint (the walk is one pass)
-x,--exec CMD...	Run CMD per result
-X,--exec-batch CMD...	Run CMD once with every result
--batch-size N	Arguments per -X command
-c,--color WHEN	never|auto|always
Exit: 0, or 1 with -q when nothing matched
```

**How it does it.** Walks the tree in parallel and matches names as it goes; `--exec` batches results into one child rather than one per file.

Shared components: `gitignore.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** A fast, filtered `find` that does not need a GNU userland, which matters on the platforms this binary ships to.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md`](../../architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md). Links the same components as `files`, `fswatch`, `rg`.

## `file`

| | |
|---|---|
| source | `src/miscutils/file.c` |
| ownership | this fork |
| config | `FILE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Identifies a file's type from its content: magic bytes, text vs binary, archive and container formats, and a guessed language for source.

```
[-b] [--mime] [-f FMT] FILE...
Identify FILEs from their magic bytes
-b, --brief	Print only the type
--mime		Print the MIME type instead of the description
-f, --format FMT	text (default) or json
```

**How it does it.** A magic table plus a text/binary heuristic on a bounded prefix.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Extensions lie, especially in an incident; the first classification has to come from the bytes.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md`](../../instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md), [`docs/instructions/redteam-rule-packs-formats-and-scope.md`](../../instructions/redteam-rule-packs-formats-and-scope.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `files`

| | |
|---|---|
| source | `src/miscutils/files.c` |
| ownership | this fork |
| config | `FILES` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0053-virtiofs-dirwalk-buffers-and-sqlite.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Enumerates files under a tree with filters (name, extension, size, depth) and JSON output.

```
[-seLv] [-B N] [--glob PAT] [--exclude PAT] [--type f|d|l]
 [--max-depth N] [--changed-since T] [--after PATH] [--no-ignore] [DIR...]
List files as records (text, json object, or ndjson)
-G, --glob PAT	Only paths matching PAT
-X, --exclude PAT	Skip paths matching PAT
-t, --type T	Only f (file), d (dir) or l (symlink)
-m, --max-depth N	Descend at most N levels (default: all)
-c, --changed-since T	Only entries with mtime >= T (epoch, @epoch, YYYY-MM-DD)
-s, --sha256	Include sha256 for regular files
-e, --eol	Include line endings for regular files
-L, --follow	Follow symlinks to directories
-v, --include-vcs	Include .git/.hg/.svn (skipped by default)
--no-ignore	Do not apply .gitignore rules
-A, --after PATH	Resume after PATH (from a truncated result)
-B, --max-bytes N	Output budget (default 65536)
-f, --format FMT	text (default), json or ndjson
```

**How it does it.** The shared parallel walker with `.gitignore` handling from `gitignore.h`, so the set matches what a checkout actually owns.

Shared components: `json_write.h`, `gitignore.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Every batch operation needs the same answer to "which files are in scope"; centralising it keeps ignore rules and symlink policy consistent.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/architecture/prek-exec-util-and-bd-reporting.md`](../../architecture/prek-exec-util-and-bd-reporting.md), [`docs/architecture/prek-reports-declared-deps-and-bd-gates.md`](../../architecture/prek-reports-declared-deps-and-bd-gates.md), [`docs/architecture/prek-try-repo-runs-hooks-completing-the-command-set.md`](../../architecture/prek-try-repo-runs-hooks-completing-the-command-set.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `flash_eraseall`

| | |
|---|---|
| source | `src/miscutils/flash_eraseall.c` |
| ownership | stock busybox |
| config | `FLASH_ERASEALL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Erase an MTD device

```
[-jNq] MTD_DEVICE
Erase an MTD device


-j	Format the device for jffs2
-N	Don't skip bad blocks
-q	Don't display progress messages
```

**How it does it.** The implementation is `src/miscutils/flash_eraseall.c` (218 lines); it reaches the operating system through ioctl(2), CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `flash_lock`

| | |
|---|---|
| source | `src/miscutils/flash_lock_unlock.c` |
| ownership | stock busybox |
| config | `FLASH_LOCK` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** MTD_DEVICE OFFSET SECTORS

```
MTD_DEVICE OFFSET SECTORS
Lock part or all of an MTD device. If SECTORS is -1, then all sectors

will be locked, regardless of the value of OFFSET
```

**How it does it.** The implementation is `src/miscutils/flash_lock_unlock.c` (103 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `flash_unlock`

| | |
|---|---|
| source | `src/miscutils/flash_lock_unlock.c` |
| ownership | stock busybox |
| config | `FLASH_LOCK` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** MTD_DEVICE

```
MTD_DEVICE
Unlock an MTD device
```

**How it does it.** The implementation is `src/miscutils/flash_lock_unlock.c` (103 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `flashcp`

| | |
|---|---|
| source | `src/miscutils/flashcp.c` |
| ownership | stock busybox |
| config | `FLASHCP` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Copy FILE to MTD device

```
[-v] FILE MTD_DEVICE
Copy FILE to MTD device


-v	Verbose
```

**How it does it.** The implementation is `src/miscutils/flashcp.c` (170 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `fswatch`

| | |
|---|---|
| source | `src/miscutils/fswatch.c` |
| ownership | this fork |
| config | `FSWATCH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-embedded-net-sys.sh` |
| in this build | yes |

**What it does.** Waits for file events under a path and prints them; the primitive behind "wait until this appears".

```
[-r] [--once] [--no-ignore] [-T SECS] [-F FMT] PATH...
Watch files or directories for changes (kqueue on macOS, inotify on Linux)


-r, --recursive	Watch subdirectories recursively
--once		Exit after the first event
--no-ignore	Do not skip .gitignore paths
-T, --timeout S	Exit 3 after S seconds with no event (0 = forever)
-F, --format FMT	text (default) or json (NDJSON)
Exit: 0 event(s) seen, 1 error, 2 usage, 3 timeout
```

**How it does it.** Uses the platform's own notification API where there is one (inotify on Linux, FSEvents/kqueue on Darwin) and falls back to bounded polling elsewhere, with the same output shape either way.

Shared components: `json_write.h`, `gitignore.h`. Platform conditionals: `_WIN32` (2), `__linux__` (3), `__APPLE__/darwin` (3), `__FreeBSD__` (3). JSON it emits declares schema 1.

**Why that is useful.** Polling in a loop is the usual alternative and it either misses events or burns a core. One tool that knows the platform API keeps both costs down.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `fzf`

| | |
|---|---|
| source | `src/miscutils/fzf_applet.c` |
| ownership | this fork |
| config | `FZF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0069-llm-tools-wave-a-gron-sd-bat-fzf-scc.patch`, `0080-llm-applets-deep-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** A fuzzy filter over stdin with `--filter`, `--select-1`, and a non-interactive mode for scripts.

```
-f QUERY [-e] [-i|+i] [-d DELIM] [--nth N] [--with-nth N] [--ansi] [--tac] [--no-sort] [--read0] [--print0]
Fuzzy filter lines from stdin (batch/LLM mode)


-f, --filter=STR	Filter mode (prints ranked matches)
-e, --exact		Enable exact-match mode
-i / +i			Case-insensitive / case-sensitive (default: smart-case)
-d, --delimiter=STR	Field delimiter (default: whitespace)
--nth=RANGE		Limit search scope to selected fields (e.g. 2, 1..2, -1)
--with-nth=RANGE	Transform displayed output to selected fields
--ansi			Strip ANSI color codes while matching
--tac / --no-sort	Reverse input / keep original order
--read0 / --print0	NUL-delimited input / output
--scheme=SCHEME		default, path, or history
--tiebreak=CRI		length, begin, index
```

**How it does it.** Scores candidates by subsequence match with bonuses for word boundaries, then returns the best matches in order.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Fuzzy selection is how humans pick from a list; having it as a filter makes the same choice available to a script.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`, `3`, `4`, `5`, `6`, `7`, `8`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `getfattr`

| | |
|---|---|
| source | `src/miscutils/getfattr.c` |
| ownership | stock busybox |
| config | `GETFATTR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | no |

**What it does.** Get extended attributes

```
[-h] {-d|-n ATTR} FILE...



Get extended attributes
-h		Do not follow symlinks
-d		Dump all attributes
-n ATTR		Get attribute ATTR
```

**How it does it.** The implementation is `src/miscutils/getfattr.c` (195 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `git`

| | |
|---|---|
| source | `src/miscutils/git_applet.c` |
| ownership | this fork |
| config | `GIT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0075-git-applet-and-lua-bindings.patch`, `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0085-http-tls-error-codes-git-ca-and-tar-symlink-replace.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch` |
| tests | `tests/cov-dirs-small-90b.sh`, `tests/cov-git-deep2.sh`, `tests/cov-git-read-deep.sh`, `tests/cov-wave1-surgical.sh`, `tests/cov-wave3-surgical.sh`, `tests/git-parity.sh`, `tests/llm-tools-parity.sh`, `tests/patch-reconstruct.sh`, `tests/rg-fd-parity.sh`, `tests/security-adversarial.sh` |
| in this build | yes |

**What it does.** A safe subset of git for inspection and small writes: `status`, `log`, `diff`, `show`, `blame`, `grep`, and repository checks — with hooks suppressed and foreign-owned repos refused.

```
[-C DIR] [-c K=V] [--git-dir=D] [--work-tree=D] [--json] SUBCMD [ARGS...]
Lightweight Git client backed by embedded libgit2 1.9.7


Read:  status diff log show rev-parse branch tag ls-files blame
config remote merge-base describe check-ignore grep cat-file
rev-list reflog shortlog for-each-ref format-patch
Write: init add rm mv commit checkout switch restore reset stash
apply merge cherry-pick rebase worktree submodule clean archive
update-ref symbolic-ref hash-object fsck
Net:   clone fetch ls-remote pull push (HTTPS/HTTP/SSH/file://)
-C DIR		Run as if started in DIR
-c K=V		Pass configuration override
--json		Emit structured JSON (read commands)
--version	Print version
```

**How it does it.** Reads the object store and refs directly for inspection; anything that would run repository code (hooks, aliases) is disabled, and a repo owned by another user is refused unless explicitly allowed.

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (1).

**Why that is useful.** Reading a repo should never execute what is in it. That single rule is why this applet exists next to the real git.

**How it fails.** Exit codes the source returns: `0`, `1`, `128`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/bd-event-log-and-prek-init-with-syntax-hook.md`](../../architecture/bd-event-log-and-prek-init-with-syntax-hook.md), [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md). Links the same components as `cert`, `openssl`, `waitfor`.

## `gron`

| | |
|---|---|
| source | `src/miscutils/gron_applet.c` |
| ownership | this fork |
| config | `GRON` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0069-llm-tools-wave-a-gron-sd-bat-fzf-scc.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch`, `0153-refuse-non-regular-inputs.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** Flattens JSON into `path = value` lines, and reconstructs it (`--ungron`).

```
[-u] [-m|-c] [-s] [-v] [-j] [FILE]
Transform JSON to/from discrete greppable assignments


-u, --ungron		Reverse: turn gron output back into JSON
-m, --monochrome	Disable color output
-c, --colorize		Enable color output
-s, --stream		Treat each line as a separate JSON value
-v, --values		Print values only
-j, --json		Represent gron output as JSON stream
```

**How it does it.** Walks the parsed document and emits one assignment per leaf, so the result is greppable, diffable and line-oriented.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** `grep` on JSON does not work; after `gron` it does, and the reconstruction step makes the round trip trustworthy.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/instructions/security-adversarial-suite-is-the-boundary-gate.md`](../../instructions/security-adversarial-suite-is-the-boundary-gate.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md), [`docs/reference/concepts/safety-rules.md`](../../reference/concepts/safety-rules.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `hdparm`

| | |
|---|---|
| source | `src/miscutils/hdparm.c` |
| ownership | stock busybox |
| config | `HDPARM` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_HDPARM_HDIO_GETSET_DMA(

```
[OPTIONS] [DEVICE]
	-a	Get/set fs readahead
-A	Set drive read-lookahead flag (0/1)
-b	Get/set bus state (0 == off, 1 == on, 2 == tristate)
-B	Set Advanced Power Management setting (1-255)
-c	Get/set IDE 32-bit IO setting
-C	Check IDE power mode status
IF_FEATURE_HDPARM_HDIO_GETSET_DMA(

-d	Get/set using_dma flag")

-D	Enable/disable drive defect-mgmt
-f	Flush buffer cache for device on exit
-g	Display drive geometry
-h	Display terse usage information
IF_FEATURE_HDPARM_GET_IDENTITY(

-i	Display drive identification")
IF_FEATURE_HDPARM_GET_IDENTITY(

-I	Detailed/current information directly from drive")

-k	Get/set keep_settings_over_reset flag (0/1)
-K	Set drive keep_features_over_reset flag (0/1)
-L	Set drive doorlock (0/1) (removable harddisks only)
-m	Get/set multiple sector count
-n	Get/set ignore-write-errors flag (0/1)
-p	Set PIO mode on IDE interface chipset (0,1,2,3,4,...)
-P	Set drive prefetch count
```

**How it does it.** The implementation is `src/miscutils/hdparm.c` (2201 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `hexedit`

| | |
|---|---|
| source | `src/miscutils/hexedit.c` |
| ownership | stock busybox |
| config | `HEXEDIT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** FILE

```
FILE
Edit FILE in hexadecimal
```

**How it does it.** The implementation is `src/miscutils/hexedit.c` (460 lines); it reaches the operating system through mmap(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `i2cdetect`

| | |
|---|---|
| source | `src/miscutils/i2c_tools.c` |
| ownership | stock busybox |
| config | `I2CGET` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Detect I2C chips

```
-l | -F I2CBUS | [-ya] [-q|-r] I2CBUS [FIRST LAST]
Detect I2C chips
-l	List installed buses
-F BUS#	List functionalities on this bus
-y	Disable interactive mode
-a	Force scanning of non-regular addresses
-q	Use smbus quick write commands for probing (default)
-r	Use smbus read byte commands for probing
FIRST and LAST limit probing range
```

**How it does it.** The implementation is `src/miscutils/i2c_tools.c` (1543 lines); it reaches the operating system through ioctl(2), /proc, readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `i2cdump`

| | |
|---|---|
| source | `src/miscutils/i2c_tools.c` |
| ownership | stock busybox |
| config | `I2CGET` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Examine I2C registers

```
[-fy] [-r FIRST-LAST] BUS ADDR [MODE]
Examine I2C registers
I2CBUS	I2C bus number
ADDRESS	0x03-0x77
MODE is:
b	Byte (default)
w	Word
W	Word on even register addresses
i	I2C block
s	SMBus block
c	Consecutive byte
Append p for SMBus PEC
-f	Force access
-y	Disable interactive mode
-r	Limit the number of registers being accessed
```

**How it does it.** The implementation is `src/miscutils/i2c_tools.c` (1543 lines); it reaches the operating system through ioctl(2), /proc, readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `i2cget`

| | |
|---|---|
| source | `src/miscutils/i2c_tools.c` |
| ownership | stock busybox |
| config | `I2CGET` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Read from I2C/SMBus chip registers

```
[-fy] BUS CHIP-ADDRESS [DATA-ADDRESS [MODE]]
Read from I2C/SMBus chip registers
I2CBUS	I2C bus number
ADDRESS	0x03-0x77
MODE is:
b	Read byte data (default)
w	Read word data
c	Write byte/read byte
Append p for SMBus PEC
-f	Force access
-y	Disable interactive mode
```

**How it does it.** The implementation is `src/miscutils/i2c_tools.c` (1543 lines); it reaches the operating system through ioctl(2), /proc, readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `i2cset`

| | |
|---|---|
| source | `src/miscutils/i2c_tools.c` |
| ownership | stock busybox |
| config | `I2CGET` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Set I2C registers

```
[-fy] [-m MASK] BUS CHIP-ADDRESS DATA-ADDRESS [VALUE] ... [MODE]
Set I2C registers
I2CBUS	I2C bus number
ADDRESS	0x03-0x77
MODE is:
c	Byte, no value
b	Byte data (default)
w	Word data
i	I2C block data
s	SMBus block data
Append p for SMBus PEC
-f	Force access
-y	Disable interactive mode
-r	Read back and compare the result
-m MASK	Mask specifying which bits to write
```

**How it does it.** The implementation is `src/miscutils/i2c_tools.c` (1543 lines); it reaches the operating system through ioctl(2), /proc, readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `i2ctransfer`

| | |
|---|---|
| source | `src/miscutils/i2c_tools.c` |
| ownership | stock busybox |
| config | `I2CGET` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Read/write I2C data in one transfer

```
[-fay] I2CBUS { rLENGTH[@ADDR] | wLENGTH[@ADDR] DATA...}...
Read/write I2C data in one transfer
-f	Force access to busy addresses
-a	Force access to non-regular addresses
-y	Disable interactive mode
```

**How it does it.** The implementation is `src/miscutils/i2c_tools.c` (1543 lines); it reaches the operating system through ioctl(2), /proc, readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `index`

| | |
|---|---|
| source | `src/miscutils/index_applet.c` |
| ownership | this fork |
| config | `INDEX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0043-tier-b-ast-index-lua-sqlite-outline.patch`, `0051-darwin-codegen-vendor-opt-and-sqlite-pragmas.patch`, `0053-virtiofs-dirwalk-buffers-and-sqlite.patch`, `0074-ts-langs-53-registry.patch`, `0077-ts-langs-unified-symbols.patch`, `0126-win32-single-binary-support.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/cov-code-ast-index.sh` |
| in this build | yes |

**What it does.** Builds and queries a persistent index of a tree: definitions, imports and references, so later queries are lookups instead of walks.

```
[-d DB] build|sym|search|stats [OPTIONS] [ARGS...]
Incremental SQLite FTS5 + tree-sitter workspace code index


-d, --db FILE		Index path (default .bb-index.sqlite)
Subcommands:
build [--no-ignore] [-F json] [DIR]	Build/update index
sym NAME [-k KIND] [-m N] [-F json]	Lookup symbol definitions
search QUERY [-m N] [-F json]		FTS5 full-text search
stats [-F json]				Show index statistics
```

**How it does it.** Walks the tree once, parses each file with tree-sitter, and writes a compact record per definition with its path, byte offset, kind and name; queries read the index and return the same fields as `outline`.

Shared components: `json_write.h`, `ts_langs.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** On a large tree the walk dominates every question. Paying it once turns "where is this defined" from seconds into milliseconds, which is what makes the tool usable inside a loop.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/discoveries/a-lazy-universal-pair-cuts-the-launch-floor-by-18-percent.md`](../../discoveries/a-lazy-universal-pair-cuts-the-launch-floor-by-18-percent.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `inotifyd`

| | |
|---|---|
| source | `src/miscutils/inotifyd.c` |
| ownership | stock busybox |
| config | `INOTIFYD` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** PROG FILE1[:MASK]...

```
PROG FILE1[:MASK]...
Run PROG on filesystem changes.
When a filesystem event matching MASK occurs on FILEn,
PROG ACTUAL_EVENTS FILEn [SUBFILE] is run.
If PROG is -, events are sent to stdout.
Events:
a	File is accessed
c	File is modified
e	Metadata changed
w	Writable file is closed
0	Unwritable file is closed
r	File is opened
D	File is deleted
M	File is moved
u	Backing fs is unmounted
o	Event queue overflowed
x	File can't be watched anymore
If watching a directory:
y	Subfile is moved into dir
m	Subfile is moved out of dir
n	Subfile is created
d	Subfile is deleted
inotifyd waits for PROG to exit.
When x event happens for all FILEs, inotifyd exits.
```

**How it does it.** The implementation is `src/miscutils/inotifyd.c` (224 lines); it reaches the operating system through poll(2), inotify(7), ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ipc`

| | |
|---|---|
| source | `src/miscutils/bus_applet.c` |
| ownership | stock busybox |
| config | `BUS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/prof-v3.sh` |
| in this build | yes |

**What it does.** {send|recv|listen|shm-get|shm-set|dbus-call|xpc-call} [OPTS] TARGET [ARGS]

```
{send|recv|listen|shm-get|shm-set|dbus-call|xpc-call} [OPTS] TARGET [ARGS]
Portable local IPC (AF_UNIX/NamedPipe), shared memory, D-Bus, and XPC
```

**How it does it.** The implementation is `src/miscutils/bus_applet.c` (598 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `jail`

| | |
|---|---|
| source | `src/miscutils/box_applet.c` |
| ownership | this fork |
| config | `BOX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch`, `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch` |
| tests | `tests/box-parity.sh` |
| in this build | yes |

**What it does.** Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)

```
[-D ROOT] [--json] describe|list|ps|export|diff|create|set|exec|run|stop|destroy [ARGS...]
Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)


Inspect:
describe [--host | NAME | PID]	Describe host caps, box, or running PID
list [--all]			List managed boxes (or + host jails/namespaces)
ps NAME				List live processes inside box NAME
export NAME			Print portable JSON spec for NAME
diff NAME1 NAME2		Compare policies of two boxes
Manage:
create NAME [FLAGS | -f SPEC]	Create a named persistent box
set NAME [FLAGS]		Alter policy, paths, net, hostname, or limits
exec NAME [--cwd D] [--env K=V] -- CMD...
run [FLAGS] -- CMD...		Ephemeral one-shot create + exec + destroy
stop NAME [--signal SIG]	Stop running processes in NAME
destroy|rm NAME [--force]	Tear down and remove NAME
Policy flags:
--root DIR			Root / workspace directory
--trust DIR			RO above/outside DIR, RW at and below DIR
--rw SRC[:DST]			Allow read-write path (repeatable)
--ro SRC[:DST]			Allow read-only path (repeatable)
--deny PATH			Explicitly deny path access (repeatable)
--tmpfs DST			Mount tmpfs at DST (Linux)
--net none|loopback|host|vnet	Network policy (default: none)
--proxy-port PORT		Allow ONLY outbound loopback:PORT under --net none
--proxy-sock PATH		Bridge isolated netns loopback to AF_UNIX proxy socket
--hostname NAME			Box hostname (Linux/FreeBSD)
--ns LIST			Linux namespaces (mnt,pid,net,uts,ipc,user,cgroup)
--mem SIZE --pids N --nofile N --cpu-sec N --cpus N
--env K=V --clean-env --cwd DIR --user UID[:GID] --persist --strict-fs
-D, --dir ROOT			State root (default $TMPDIR/busybox-box-<uid>)
--json, -F json|text		Output format
```

**How it does it.** The implementation is `src/miscutils/box_applet.c` (1687 lines); it reaches the operating system through fork(2), poll(2), /proc, readdir(3), waitpid(2), kill(2), libbb JSON writer.

Shared components: `json_write.h`, `json_read.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (4), `__FreeBSD__` (2). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/bb-box.md`](../../reference/components/bb-box.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `job`

| | |
|---|---|
| source | `src/miscutils/job.c` |
| ownership | this fork |
| config | `JOB` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch`, `0083-security-hardening-patchapply-run-job-bat-git-rg.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/cov-run-log-job.sh` |
| in this build | yes |

**What it does.** Starts a command that must outlive one call and keeps the handle: `start` (with `--interactive` to keep stdin open), `status` (new output only, plus liveness), `send` (stdin text, `eof`, a signal, or a `COLSxROWS` resize), `stop` (whole process group), `list`. `wait_for` and `wait_regex` return the moment a pattern appears.

```
[-D ROOT] start|status|send|stop|list [ARGS...]
Manage detached background jobs with captured streams and control sockets


Subcommands:
start [-s|--shell] [--wait-for STR]... [--wait-regex ERE] [--wait-s N] [--cwd DIR] [--timeout SECS] [--pty] [-F FMT] -- CMD...
status ID [--wait-for STR]... [--wait-regex ERE] [--wait-s N] [--from-byte N] [--from-stderr-byte N] [-B N] [-F FMT]
send ID [--eof] [TEXT]
stop ID [--signal SIG] [-F FMT]
list [-F FMT]
-D, --dir ROOT	Job state root (default $TMPDIR/busybox-jobs)
Exit: 0 ok, 1 error/exited without match, 2 usage, 3 wait timeout
```

**How it does it.** Each job is a detached `busybox run` under its own session; the control surface is the run directory, so `status` reads only the bytes appended since the last read and `send` writes into the child's stdin. `procinfo` supplies the CPU-time delta and socket list that tell an idle job from a hung one.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (8), `__linux__` (5), `__APPLE__/darwin` (5), `__FreeBSD__` (5). JSON it emits declares schema 1.

**Why that is useful.** A dev server, a REPL or a debugger cannot be expressed as "run and wait" — it has to be started, poked, and later killed. Turning that into a named handle with a log means the harness keeps no state of its own and a job survives the call that started it.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/gotchas/bench-docker-guest-measure-a-b-in-one-container-or-the-numbers.md`](../../gotchas/bench-docker-guest-measure-a-b-in-one-container-or-the-numbers.md), [`docs/gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md`](../../gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `jq`

| | |
|---|---|
| source | `src/miscutils/jq_applet.c` |
| ownership | this fork |
| config | `JQ` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0070-llm-tools-wave-b-jq-yq-ninja.patch`, `0080-llm-applets-deep-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/bt.sh` |
| in this build | yes |

**What it does.** Command-line JSON processor (libjq 1.7.1 + PCRE2)

```
[OPTIONS] FILTER [FILES...]
Command-line JSON processor (libjq 1.7.1 + PCRE2)


-r		Raw string output
-c		Compact output
-s		Slurp inputs into an array
-n		Null input
-e		Set exit status based on output
-S		Sort object keys
-f FILE		Read filter from FILE
--arg K V	Set $K to string V
--argjson K V	Set $K to JSON value V
```

**How it does it.** The implementation is `src/miscutils/jq_applet.c` (79 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md).

## `just`

| | |
|---|---|
| source | `src/miscutils/just_applet.c` |
| ownership | this fork |
| config | `JUST` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0072-llm-tools-wave-d-just-mlr.patch`, `0080-llm-applets-deep-parity.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| in this build | yes |

**What it does.** A `just`-compatible task runner: lists and runs recipes from a `justfile`, including dependencies and parameters.

```
[-f FILE] [-d DIR] [-l|--list] [--summary] [-n|--dry-run] [--show R] [--evaluate [V]] [--set K V] [RECIPE [ARGS...]]
Run recipes from a justfile


-f, --justfile FILE	Use FILE as justfile
-d, --working-directory DIR	Set working directory
-l, --list		List available recipes
--summary		List recipe names on one line
-n, --dry-run		Print commands without running them
--show RECIPE		Show recipe definition
--evaluate [VAR]	Evaluate and print variables
--set VAR VAL		Override variable VAR with VAL
-q, --quiet		Suppress command echoing
```

**How it does it.** Parses the justfile and executes recipes through the supervised shell, with dependency ordering resolved before execution.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (2).

**Why that is useful.** Build and dev recipes already exist in a justfile in most projects; running them without installing `just` keeps the toolbelt self-sufficient.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `kevent`

| | |
|---|---|
| source | `src/miscutils/bus_applet.c` |
| ownership | stock busybox |
| config | `BUS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Stream unified kernel hotplug, network route/link, and filesystem events

```
[-J] [-c COUNT] [-t MS] [--only dev|net|fs] [--path PATH]
Stream unified kernel hotplug, network route/link, and filesystem events
```

**How it does it.** The implementation is `src/miscutils/bus_applet.c` (598 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/darwin-run-reap-uses-kqueue-and-the-deferred-reaper-needs-a.md`](../../gotchas/darwin-run-reap-uses-kqueue-and-the-deferred-reaper-needs-a.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `less`

| | |
|---|---|
| source | `src/miscutils/less.c` |
| ownership | stock busybox |
| config | `LESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-editors-vi-awk-sed.sh`, `tests/cov-pty-interactive.sh` |
| in this build | yes |

**What it does.** N" IF_FEATURE_LESS_TRUNCATE("S") IF_FEATURE_LESS_RAW("R") "h~] [FILE]...

```
[-EF" IF_FEATURE_LESS_REGEXP("I")IF_FEATURE_LESS_FLAGS("Mm")
N" IF_FEATURE_LESS_TRUNCATE("S") IF_FEATURE_LESS_RAW("R") "h~] [FILE]...
View FILE (or stdin) one screenful at a time


-E	Quit once the end of a file is reached
-F	Quit if entire file fits on first screen
IF_FEATURE_LESS_REGEXP(

-I	Ignore case in all searches
)
IF_FEATURE_LESS_FLAGS(

-M,-m	Display status line with line numbers
and percentage through the file
)

-N	Prefix line number to each line
IF_FEATURE_LESS_TRUNCATE(

-S	Truncate long lines
)
IF_FEATURE_LESS_RAW(

-R	Remove color escape codes in input
)

-~	Suppress ~s displayed past EOF
```

**How it does it.** The implementation is `src/miscutils/less.c` (2193 lines); it reaches the operating system through poll(2), regcomp(3), /proc, fcntl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md`](../../gotchas/four-ways-a-coverage-measurement-silently-reports-nothing.md), [`docs/instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md`](../../instructions/binary-viewers-in-this-build-hd-hexdump-xxd-od-strings-and-peek.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `lsscsi`

| | |
|---|---|
| source | `src/miscutils/lsscsi.c` |
| ownership | stock busybox |
| config | `LSSCSI` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/miscutils/lsscsi.c` (123 lines); it reaches the operating system through readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md`](../../instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md), [`docs/instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md`](../../instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md), [`docs/instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md`](../../instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `lua`

| | |
|---|---|
| source | `src/miscutils/lua_applet.c` |
| ownership | this fork |
| config | `LUA` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0043-tier-b-ast-index-lua-sqlite-outline.patch`, `0051-darwin-codegen-vendor-opt-and-sqlite-pragmas.patch`, `0074-ts-langs-53-registry.patch`, `0075-git-applet-and-lua-bindings.patch`, `0126-win32-single-binary-support.patch`, `0184-multicast-debug-craft-and-service-suite.patch` |
| tests | `tests/agent-ops.sh`, `tests/lua-helpers.sh` |
| in this build | yes |

**What it does.** Runs a Lua 5.4 script or expression with the toolbelt exposed as a `bb` table — JSON, PCRE2, SQLite, tree-sitter, zstd, hashing, atomic writes — and a `--server` mode that keeps a interpreter resident.

```
[-e CODE] [-l MOD] [-v] [--api] [--format FMT] [--server] [SCRIPT [ARGS...]]
Run Lua 5.4 code with built-in bb helpers


-e CODE	Execute string CODE (repeatable)
-l MOD	Require module MOD into global MOD
-v	Print Lua version and exit
--api	Print the whole bb.* binding surface and exit (text)
--format FMT	--api output format: text (default) or json
--server Persistent NDJSON stdio coprocess (one JSON request/response per line)
Built-in 'bb' table: JSON/CSV/SQLite/jq/PCRE2/tree-sitter/libgit2/zstd,
kernel and bus access (bb.sys, bb.gpio, bb.i2c, bb.usb, bb.net, bb.raw, ...),
and a bridge to every applet in this binary (bb.applet).
'busybox lua --api' prints every binding with its signature;
add --format json for machine-readable output.
```

**How it does it.** Links the vendored Lua and registers the C helpers as module functions; `--server` accepts scripts over a socket/pipe and returns a serialised result per request, so repeated calls skip interpreter start-up.

Shared components: `json_write.h`, `json_read.h`, `simd_search.h`, `ts_langs.h`, `bb_http.h`. Platform conditionals: `_WIN32` (6), `__linux__` (1), `__APPLE__/darwin` (1). JSON it emits declares schema 1.

**Why that is useful.** It is the escape hatch from the fixed applet list: anything the belt does not do yet can be composed from the same primitives, in a language that starts in microseconds and has no dependency to install.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/lua-api-registry.md`](../../architecture/lua-api-registry.md), [`docs/architecture/lua-helpers-that-make-it-the-default-analysis-language.md`](../../architecture/lua-helpers-that-make-it-the-default-analysis-language.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `lz4`

| | |
|---|---|
| source | `src/miscutils/lz4_applet.c` |
| ownership | stock busybox |
| config | `LZ4` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)

```
[-dc] [FILE]
Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)
-d	Decompress (default)
-c	Write to stdout (default)
Exit: 0 ok, 1 bad input, 2 usage
```

**How it does it.** The implementation is `src/miscutils/lz4_applet.c` (238 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `lz4cat`

| | |
|---|---|
| source | `src/miscutils/lz4_applet.c` |
| ownership | stock busybox |
| config | `LZ4` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)

```
[-dc] [FILE]
Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)
-d	Decompress (default)
-c	Write to stdout (default)
Exit: 0 ok, 1 bad input, 2 usage
```

**How it does it.** The implementation is `src/miscutils/lz4_applet.c` (238 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `macho`

| | |
|---|---|
| source | `src/miscutils/bininfo.c` |
| ownership | stock busybox |
| config | `BININFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Dump the structure of an ELF, PE or Mach-O file (format auto-detected)

```
[-hSsdna] [-F text|json] [-m BYTES] FILE
Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
-h	Header
-S	Sections (name, addr, off, size, flags)
-s	Symbols (demangle with `demangle')
-d	Dynamic entries / imports / load commands
-n	Notes / build metadata
-a	Audit: PIE, W+X, stripped, entry, overlay, section entropy
-l N	At most N entries per view (default 4096)
-F FMT	text (default) or json
-m BYTES	Read at most BYTES of the file (default 512M)
Exit: 0 parsed, 1 unrecognised or structurally broken, 2 usage
```

**How it does it.** The implementation is `src/miscutils/bininfo.c` (1151 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `makedevs`

| | |
|---|---|
| source | `src/miscutils/makedevs.c` |
| ownership | stock busybox |
| config | `MAKEDEVS` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** NAME TYPE MAJOR MINOR FIRST LAST [s]

```
NAME TYPE MAJOR MINOR FIRST LAST [s]
Create a range of block or character special files
TYPE is:
b	Block device
c	Character device
f	FIFO, MAJOR and MINOR are ignored
FIRST..LAST specify numbers appended to NAME.
If 's' is the last argument, the base device is created as well.
Examples:
makedevs /dev/ttyS c 4 66 2 63   ->  ttyS2-ttyS63
makedevs /dev/hda b 3 0 0 8 s    ->  hda,hda1-hda8
[-d device_table] rootdir
Create a range of special files as specified in a device table.

Device table entries take the form of:

<name> <type> <mode> <uid> <gid> <major> <minor> <start> <inc> <count>

Where name is the file name, type can be one of:

	f	Regular file

	d	Directory

	c	Character device

	b	Block device

	p	Fifo (named pipe)

uid is the user id for the target file, gid is the group id for the

target file. The rest of the entries (major, minor, etc) apply to

to device special files. A '-' may be used for blank entries.
```

**How it does it.** The implementation is `src/miscutils/makedevs.c` (311 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `man`

| | |
|---|---|
| source | `src/miscutils/man.c` |
| ownership | stock busybox |
| config | `MAN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Display manual page

```
[-aw] [SECTION] MANPAGE[.SECTION]...
Display manual page


-a	Display all pages
-w	Show page locations
$COLUMNS overrides output width
```

**How it does it.** The implementation is `src/miscutils/man.c` (407 lines); it reaches the operating system through pipe(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `mark`

| | |
|---|---|
| source | `src/miscutils/mark.c` |
| ownership | this fork |
| config | `MARK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0022-mark-outline-patchapply.patch` |
| tests | `tests/new-applets.sh`, `tests/platform-probe.sh`, `tests/surface-2k.sh` |
| in this build | yes |

**What it does.** Names a moment in the current run's timeline. Inside `run` (`BUSYBOX_RUN_DIR` set) it appends `<microseconds> <name>` to `<run>/marks`, readable with `log RUN --marks`; outside a run it prints.

```
NAME
Name this moment in the current run's timeline
Inside 'run' (BUSYBOX_RUN_DIR set) the mark is appended to
<run>/marks as '<microseconds> <name>'; read it with
'log RUN --marks'. Outside a run it is printed to stdout.
Exit: 0 recorded, 2 usage error
```

**How it does it.** One line, one file, no clock of its own: the timestamp comes from the same monotonic clock the run's timeline uses, so a mark and a log line sort together.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Correlating "the test started failing here" with the log needs a mark that shares the run's clock; a second timestamp source would drift against it.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md`](../../architecture/the-next-layer-of-agent-tooling-finishes-the-timeline-channel.md), [`docs/discoveries/help-text-comes-from-the-c-s-usage-comments-and-darwin-s.md`](../../discoveries/help-text-comes-from-the-c-s-usage-comments-and-darwin-s.md).

## `microcom`

| | |
|---|---|
| source | `src/miscutils/microcom.c` |
| ownership | this fork |
| config | `MICROCOM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| tests | `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** A minimal serial terminal for a device file: baud, parity, and a raw mode that passes bytes through.

```
[-d DELAY_MS] [-t TIMEOUT_MS ] [-s SPEED] [-X] TTY
Copy bytes from stdin to TTY and from TTY to stdout


-d DELAY	Wait up to DELAY ms for TTY output before sending
every next byte to it
-t TIMEOUT	Exit if both stdin and TTY are silent for TIMEOUT ms
-s SPEED	Set serial line to SPEED
-X		Disable special meaning of NUL and Ctrl-X from stdin
```

**How it does it.** Configures the tty with termios and shuttles bytes between the device and stdin/stdout without line discipline.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Talking to a board over a serial port is still the only way into some hardware, and a shell cannot do it without echoing everything.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `mim`

| | |
|---|---|
| source | `src/miscutils/mim.c` |
| ownership | stock busybox |
| config | `MIM` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Run a script from a Makefile-like specification file

```
[-f FILE] [SHELL_OPTIONS] [TARGET] ...
Run a script from a Makefile-like specification file


-f FILE		Spec file (default Mimfile)
```

**How it does it.** The implementation is `src/miscutils/mim.c` (15 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/instructions/reference-docs-generated-verified-and-gated.md`](../../instructions/reference-docs-generated-verified-and-gated.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `mlr`

| | |
|---|---|
| source | `src/miscutils/mlr_applet.c` |
| ownership | this fork |
| config | `MLR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0072-llm-tools-wave-d-just-mlr.patch`, `0080-llm-applets-deep-parity.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0153-refuse-non-regular-inputs.patch` |
| in this build | yes |

**What it does.** Miller-style record operations: `cut`, `head`, `sort`, `stats1`, `put` with a small DSL, over CSV/JSON/TSV.

```
[--csv|--tsv|--json|--jsonl|--c2j|--j2c|--c2p|--c2m] VERB [OPTS] [then VERB ...] [FILES...]
Process CSV/TSV/JSON/JSONL/DKVP record streams


Formats: --csv, --tsv, --json, --jsonl, --dkvp, --iFMT, --oFMT (--opprint, --omd)
Shorthands: --c2j, --j2c, --c2p, --c2m, --c2t, --t2c, --t2j, --j2t
Verbs: cat, head, tail, tac, cut, sort, uniq, count, stats1, filter, put, join,
rename, reorder, top, sample, step, histogram
```

**How it does it.** A record stream reader feeds a transform pipeline; the `put` DSL is evaluated by a small interpreter in the applet.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Most log and metric shaping is a handful of record operations; Miller's vocabulary is already the right one, and embedding it means no separate binary.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md), [`docs/rules/a-file-in-the-tree-may-be-a-fifo-never-open-it-blindly.md`](../../rules/a-file-in-the-tree-may-be-a-fifo-never-open-it-blindly.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `mt`

| | |
|---|---|
| source | `src/miscutils/mt.c` |
| ownership | stock busybox |
| config | `MT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Control magnetic tape drive operation

```
[-f DEVICE] OPCODE VALUE
Control magnetic tape drive operation



Opcodes:



bsf bsfm bsr bss datacompression drvbuffer eof eom erase

fsf fsfm fsr fss load lock mkpart nop offline ras1 ras2

ras3 reset retension rewind rewoffline seek setblk setdensity

setpart tell unload unlock weof wset
```

**How it does it.** The implementation is `src/miscutils/mt.c` (163 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `mtr`

| | |
|---|---|
| source | `src/miscutils/tree_trace.c` |
| ownership | this fork |
| config | `—` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch`, `0182-netaddr-and-networking-debug-suite.patch` |
| tests | `tests/netdebug-suite.sh` |
| in this build | yes |

**What it does.** Multi-round network path tracer with per-hop RTT, loss %, and ECMP tree

```
[-c ROUNDS] [-m MAX_HOPS] [-w MS] [-r] [-J] HOST...
Multi-round network path tracer with per-hop RTT, loss %, and ECMP tree


-c N	Probe rounds per hop (default 5)
-m N	Max TTL / hops (default 30)
-w MS	Per-probe timeout in ms (default 1000)
-r	Reverse-DNS hop addresses
-J	Emit JSON
```

**How it does it.** The implementation is `src/miscutils/tree_trace.c` (881 lines); it reaches the operating system through poll(2), getaddrinfo(3), inet_pton(3), /proc, clock_gettime(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2), `__linux__` (4), `__APPLE__/darwin` (2), `__FreeBSD__` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `nanddump`

| | |
|---|---|
| source | `src/miscutils/nandwrite.c` |
| ownership | stock busybox |
| config | `NANDWRITE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Dump MTD_DEVICE

```
[-no]" IF_LONG_OPTS(" [--bb padbad|skipbad]") " [-s ADDR] [-l LEN] [-f FILE] MTD_DEVICE
Dump MTD_DEVICE


-n	Read without ecc
-o	Dump oob data
-s ADDR	Start address
-l LEN	Length
-f FILE	Dump to file ('-' for stdout)
IF_LONG_OPTS(

--bb METHOD
skipbad: skip bad blocks
padbad: substitute bad blocks by 0xff (default)
)
```

**How it does it.** The implementation is `src/miscutils/nandwrite.c` (284 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `nandwrite`

| | |
|---|---|
| source | `src/miscutils/nandwrite.c` |
| ownership | stock busybox |
| config | `NANDWRITE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Write to MTD_DEVICE

```
[-np] [-s ADDR] MTD_DEVICE [FILE]
Write to MTD_DEVICE


-n	Write without ecc
-p	Pad to page size
-s ADDR	Start address
```

**How it does it.** The implementation is `src/miscutils/nandwrite.c` (284 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ninja`

| | |
|---|---|
| source | `src/miscutils/ninja_applet.c` |
| ownership | this fork |
| config | `NINJA` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0070-llm-tools-wave-b-jq-yq-ninja.patch` |
| in this build | yes |

**What it does.** A `ninja`-compatible build runner over `build.ninja`: targets, `-j`, and the `-t` tool mode.

```
[-C DIR] [-f FILE] [-j N] [-k N] [-nv] [-t TOOL] [TARGETS...]
Ninja-compatible build tool (samurai 1.2)


-C DIR		Change to DIR before doing anything
-f FILE		Specify build file (default: build.ninja)
-j N		Run N jobs in parallel
-k N		Keep going until N jobs fail
-n		Dry run
-v		Show all command lines while building
-t TOOL		Run a subtool (clean, compdb, commands, deps, graph, query, targets)
```

**How it does it.** Parses the manifest, builds the dependency graph, and schedules edges with a job pool, comparing command lines and timestamps for staleness.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Reproducing a build's decisions without the build tool is the difference between auditing a build and trusting it.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ns`

| | |
|---|---|
| source | `src/miscutils/box_applet.c` |
| ownership | this fork |
| config | `BOX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch`, `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch` |
| tests | `tests/box-parity.sh` |
| in this build | yes |

**What it does.** Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)

```
[-D ROOT] [--json] describe|list|ps|export|diff|create|set|exec|run|stop|destroy [ARGS...]
Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns)


Inspect:
describe [--host | NAME | PID]	Describe host caps, box, or running PID
list [--all]			List managed boxes (or + host jails/namespaces)
ps NAME				List live processes inside box NAME
export NAME			Print portable JSON spec for NAME
diff NAME1 NAME2		Compare policies of two boxes
Manage:
create NAME [FLAGS | -f SPEC]	Create a named persistent box
set NAME [FLAGS]		Alter policy, paths, net, hostname, or limits
exec NAME [--cwd D] [--env K=V] -- CMD...
run [FLAGS] -- CMD...		Ephemeral one-shot create + exec + destroy
stop NAME [--signal SIG]	Stop running processes in NAME
destroy|rm NAME [--force]	Tear down and remove NAME
Policy flags:
--root DIR			Root / workspace directory
--trust DIR			RO above/outside DIR, RW at and below DIR
--rw SRC[:DST]			Allow read-write path (repeatable)
--ro SRC[:DST]			Allow read-only path (repeatable)
--deny PATH			Explicitly deny path access (repeatable)
--tmpfs DST			Mount tmpfs at DST (Linux)
--net none|loopback|host|vnet	Network policy (default: none)
--proxy-port PORT		Allow ONLY outbound loopback:PORT under --net none
--proxy-sock PATH		Bridge isolated netns loopback to AF_UNIX proxy socket
--hostname NAME			Box hostname (Linux/FreeBSD)
--ns LIST			Linux namespaces (mnt,pid,net,uts,ipc,user,cgroup)
--mem SIZE --pids N --nofile N --cpu-sec N --cpus N
--env K=V --clean-env --cwd DIR --user UID[:GID] --persist --strict-fs
-D, --dir ROOT			State root (default $TMPDIR/busybox-box-<uid>)
--json, -F json|text		Output format
```

**How it does it.** The implementation is `src/miscutils/box_applet.c` (1687 lines); it reaches the operating system through fork(2), poll(2), /proc, readdir(3), waitpid(2), kill(2), libbb JSON writer.

Shared components: `json_write.h`, `json_read.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (4), `__FreeBSD__` (2). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md`](../../instructions/coreutils-parity-gnu-date-strings-cut-complement-seq-f-ln-r.md), [`docs/instructions/ns-stamps-implemented-and-verified-on-darwin-container-and-the.md`](../../instructions/ns-stamps-implemented-and-verified-on-darwin-container-and-the.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/bb-box.md`](../../reference/components/bb-box.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `oci`

| | |
|---|---|
| source | `src/miscutils/oci.c` |
| ownership | this fork |
| config | `OCI` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| tests | `tests/security-boundaries.sh` |
| in this build | yes |

**What it does.** inspect|layers|audit [--ca FILE] [-k] [-J] OCI_DIR|URL

```
inspect|layers|audit [--ca FILE] [-k] [-J] OCI_DIR|URL
Inspect or security-audit OCI image layouts and v2 registries


inspect REF	Show architecture, OS, user, entrypoint, env & layers
layers REF	List manifest layer digests and sizes
audit REF	Flag root user and secret-like env vars
REF: local OCI layout dir OR http(s)://host[:port]/repo:tag
-k, --ca FILE, -J	TLS insecure, CA bundle, JSON output
```

**How it does it.** The implementation is `src/miscutils/oci.c` (300 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`, `json_read.h`, `bb_http.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/a-regular-file-check-refused-dev-stdin-when-stdin-is-a-pipe.md`](../../gotchas/a-regular-file-check-refused-dev-stdin-when-stdin-is-a-pipe.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `openssl`

| | |
|---|---|
| source | `src/miscutils/openssl_applet.c` |
| ownership | stock busybox |
| config | `OPENSSL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** SUBCMD [ARGS...]

```
SUBCMD [ARGS...]
OpenSSL-compatible shim backed by embedded Mbed TLS 3.6.3


version				Print compatibility version
rand [-hex|-base64] N		Generate N random bytes
dgst [-sha256|-sha512|-sha1|-md5] [FILE...]
enc -base64 [-d] [-A]		Base64 encode/decode
x509 -in FILE [-noout] [-text|-subject|-issuer|-dates|-enddate]
s_client -connect H:P [-servername SNI] [-CAfile F] [-alpn P] [-cert C -key K] [-showcerts] [-brief]
```

**How it does it.** The implementation is `src/miscutils/openssl_applet.c` (339 lines); it reaches the operating system through Mbed TLS.

Shared components: `bb_tls.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md`](../../decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/instructions/how-the-ssh-client-keeps-secrets-off-disk.md`](../../instructions/how-the-ssh-client-keeps-secrets-off-disk.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md). Links the same components as `cert`, `git`, `waitfor`.

## `outline`

| | |
|---|---|
| source | `src/miscutils/outline.c` |
| ownership | this fork |
| config | `OUTLINE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0022-mark-outline-patchapply.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0043-tier-b-ast-index-lua-sqlite-outline.patch`, `0074-ts-langs-53-registry.patch`, `0077-ts-langs-unified-symbols.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0153-refuse-non-regular-inputs.patch` |
| in this build | yes |

**What it does.** Lists a file's definitions with `line`, `end_line`, byte offset and a version: `-f text|json`, `-k KIND`, `-q NAME`, `--imports`, and `--no-ast` to fall back to a line heuristic.

```
[-f FMT] [-k KIND] [-q NAME] [--imports] [--no-ast] FILE...
List definitions with line, end_line, byte offset and version
-f, --format FMT	text (default) or json
-k, --kind KIND		Only definitions of kind KIND
-q, --query NAME	Only definitions whose name contains NAME
-I, --imports		Include imports/includes/requires
--no-ast		Use line heuristic instead of tree-sitter AST
Exit: 0 ok, 1 unreadable file, 2 usage error
```

**How it does it.** Parses with tree-sitter when a grammar exists for the extension and emits the definition nodes; `--no-ast` uses indentation and keyword heuristics, so an unknown language still yields a usable map. Exit 0 ok, 1 unreadable, 2 usage.

Shared components: `json_write.h`, `json_read.h`, `ts_langs.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Reading a 4 000-line file to find one function is the most common waste in review. An outline with byte offsets lets the next read be a byte range instead of a whole file.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `partprobe`

| | |
|---|---|
| source | `src/miscutils/partprobe.c` |
| ownership | stock busybox |
| config | `PARTPROBE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** DEVICE...

```
DEVICE...
Ask kernel to rescan partition table
```

**How it does it.** The implementation is `src/miscutils/partprobe.c` (55 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `patchcheck`

| | |
|---|---|
| source | `src/miscutils/patchcheck.c` |
| ownership | this fork |
| config | `PATCHCHECK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0011-agent-ops-patchcheck.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| in this build | yes |

**What it does.** Validates every `*.patch` in a directory: that the numbering has no gaps, that each patch applies cleanly, and `--format json` for a machine-readable verdict.

```
[-d DIR] [--format json]
Check every *.patch in DIR (default: patches)


-d DIR	Patch directory
--format json	Structured output (schema 1)
```

**How it does it.** Sorts the patches by their leading number, checks the sequence, and runs `git apply --check` per file against the tree.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** A patch series is the deliverable in this repo; a gap in the numbers or a patch that no longer applies is a broken release, and this turns that into a one-line check.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `pbcopy`

| | |
|---|---|
| source | `src/miscutils/clip.c` |
| ownership | this fork |
| config | `CLIP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0170-clip-term-terminal-contract.patch` |
| in this build | yes |

**What it does.** The macOS spelling of `clip copy`: reads stdin to the clipboard. On a Mac it is the native pbcopy; here it is the same applet under another name, so a script that already uses pbcopy keeps working on Linux, over ssh and inside tmux.

```
[-Jqn] [-v VIA] [-s SEL] [-m N] {copy|paste|copy-file FILE|info|list}
Move text between stdin/stdout and the clipboard of the terminal you use
copy		stdin -> clipboard
paste		clipboard -> stdout
copy-file FILE	FILE -> clipboard
info		What kind of session this is, and which backend would be used
list		Every backend, and whether it is available here
-J,--json	Schema-1 output for info and list
-q,--quiet	No diagnostic line on stderr
-n,--dry-run	Print what would be written or run; touch nothing
-v,--via NAME	Force a backend: osc52, tmux, screen, pbcopy,
wl-copy, xclip, xsel
-s,--sel SEL	clipboard (default) or primary (X11 only)
-m,--max N	Refuse a payload larger than N bytes (default 100000)
OSC 52 is the channel that crosses ssh: the text lands on the terminal
in front of you, not on the host you are logged in to.
```

**How it does it.** It is `APPLET_ODDNAME(pbcopy, clip, …)`: the applet name *is* the command, so no subcommand is needed and no wrapper script is required.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (4). JSON it emits declares schema 1.

**Why that is useful.** Agents and humans already reach for pbcopy/pbpaste. Meeting them where they are costs two annotation lines and avoids a compatibility shim in every script.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md`](../../instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `pbpaste`

| | |
|---|---|
| source | `src/miscutils/clip.c` |
| ownership | this fork |
| config | `CLIP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0170-clip-term-terminal-contract.patch` |
| in this build | yes |

**What it does.** The macOS spelling of `clip paste`: writes the clipboard to stdout.

```
[-Jqn] [-v VIA] [-s SEL] [-m N] {copy|paste|copy-file FILE|info|list}
Move text between stdin/stdout and the clipboard of the terminal you use
copy		stdin -> clipboard
paste		clipboard -> stdout
copy-file FILE	FILE -> clipboard
info		What kind of session this is, and which backend would be used
list		Every backend, and whether it is available here
-J,--json	Schema-1 output for info and list
-q,--quiet	No diagnostic line on stderr
-n,--dry-run	Print what would be written or run; touch nothing
-v,--via NAME	Force a backend: osc52, tmux, screen, pbcopy,
wl-copy, xclip, xsel
-s,--sel SEL	clipboard (default) or primary (X11 only)
-m,--max N	Refuse a payload larger than N bytes (default 100000)
OSC 52 is the channel that crosses ssh: the text lands on the terminal
in front of you, not on the host you are logged in to.
```

**How it does it.** Same applet, name-as-command dispatch; the backend chain is the paste chain (native tools, tmux save-buffer), with OSC 52 excluded because a terminal does not answer the read query.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (4). JSON it emits declares schema 1.

**Why that is useful.** A paste that works over ssh, in tmux and on a desktop with one name is one less branch in every script that copies something out of a session.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md`](../../instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `pe`

| | |
|---|---|
| source | `src/miscutils/bininfo.c` |
| ownership | stock busybox |
| config | `BININFO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Dump the structure of an ELF, PE or Mach-O file (format auto-detected)

```
[-hSsdna] [-F text|json] [-m BYTES] FILE
Dump the structure of an ELF, PE or Mach-O file (format auto-detected)
-h	Header
-S	Sections (name, addr, off, size, flags)
-s	Symbols (demangle with `demangle')
-d	Dynamic entries / imports / load commands
-n	Notes / build metadata
-a	Audit: PIE, W+X, stripped, entry, overlay, section entropy
-l N	At most N entries per view (default 4096)
-F FMT	text (default) or json
-m BYTES	Read at most BYTES of the file (default 512M)
Exit: 0 parsed, 1 unrecognised or structurally broken, 2 usage
```

**How it does it.** The implementation is `src/miscutils/bininfo.c` (1151 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `plan`

| | |
|---|---|
| source | `src/miscutils/plan.c` |
| ownership | this fork |
| config | `PLAN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0152-httpd-head-grep-fifo-and-plan-liveness.patch` |
| tests | `tests/liveness-no-block.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Turns a described multi-step task into a checklist an agent can execute and update, keeping the plan in a file beside the work.

```
[-p FILE] add TEXT... | next | done ID[,ID] | list [--status S] | status
Persistent task state, atomic under a lock
-p, --plan FILE	State file (default .busybox-agent/plan.tsv)
-S, --status S	For list: todo, doing or done
-f, --format FMT	text (default) or json
```

**How it does it.** Parses a compact plan format into items with state, persists it under the project, and prints or updates the current view; the state file is the source of truth across turns.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Long work fails by losing the thread, not by lacking capability. An explicit, persisted checklist makes progress visible and makes a skipped step a visible omission instead of an invisible one.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md), [`docs/gotchas/four-more-readers-blocked-on-a-tree-chosen-fifo.md`](../../gotchas/four-more-readers-blocked-on-a-tree-chosen-fifo.md), [`docs/instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md`](../../instructions/llm-support-applets-and-verbs-discovery-retrieval-recovery.md), [`docs/instructions/the-coverage-loop-one-suite-in-seconds-and-where-the-gap-is.md`](../../instructions/the-coverage-loop-one-suite-in-seconds-and-where-the-gap-is.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `prek`

| | |
|---|---|
| source | `src/miscutils/prek.c` |
| ownership | stock busybox |
| config | `PREK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/parity-prek.sh`, `tests/syntax.sh` |
| in this build | yes |

**What it does.** install [-t TYPE] | uninstall [-t TYPE] | run [HOOK|--all-files|--files F...]

```
install [-t TYPE] | uninstall [-t TYPE] | run [HOOK|--all-files|--files F...]
 | hook-impl --hook-type TYPE [--all-files] | validate-config
 | sample-config | clean | gc | autoupdate | --caps
Pre-commit compatible hook runner for language: system and script
install		Write .git/hooks/TYPE calling `prek hook-impl`
-t TYPE		Hook type (default pre-commit)
uninstall	Remove the hook this applet wrote
run		Run hooks; default file set is the staged diff
--all-files	Every tracked file
--files F...	Exactly these files
--check-syntax	Verify bash/python/lua syntax first; do not run hooks
if a selected file does not parse
hook-impl	What the installed hook calls
validate-config	Parse .pre-commit-config.yaml, report refusals
sample-config	Print a minimal working config
clean		Remove .prek/ cache state
gc		Same, plus a size report
autoupdate	Report revs; never rewrites without network
--caps		JSON: supported and refused hook languages
Exit: 0 all hooks passed, 1 a hook failed, 2 usage or config error
```

**How it does it.** The implementation is `src/miscutils/prek.c` (2153 lines); it reaches the operating system through fork(2), exec(2), pipe(2), regcomp(3), PCRE2, /proc, readdir(3), waitpid(2), libbb JSON writer.

Shared components: `json_write.h`, `json_read.h`. Platform conditionals: `_WIN32` (5), `__linux__` (1), `__APPLE__/darwin` (1). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bd-event-log-and-prek-init-with-syntax-hook.md`](../../architecture/bd-event-log-and-prek-init-with-syntax-hook.md), [`docs/architecture/bd-leases-batch-and-prek-builtins-round-three.md`](../../architecture/bd-leases-batch-and-prek-builtins-round-three.md), [`docs/architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md`](../../architecture/busybox-bd-and-prek-cover-a-subset-of-the-standalone-tools.md), [`docs/architecture/owned-find-prog-prek-gc-and-slot-guard.md`](../../architecture/owned-find-prog-prek-gc-and-slot-guard.md), [`docs/architecture/prek-builds-a-venv-and-bd-gates-block-ready.md`](../../architecture/prek-builds-a-venv-and-bd-gates-block-ready.md), [`docs/architecture/prek-dep-keyed-envs-node-modules-and-bd-merge-slot.md`](../../architecture/prek-dep-keyed-envs-node-modules-and-bd-merge-slot.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `prof`

| | |
|---|---|
| source | `src/miscutils/prof_applet.c` |
| ownership | this fork |
| config | `PROF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0159-prof-kernel-counters-heatmaps-and-flame.patch`, `0173-prof-v2-v3-profiler-suite.patch` |
| tests | `tests/prof-enhanced.sh`, `tests/prof-v2.sh`, `tests/prof-v3.sh` |
| in this build | yes |

**What it does.** `prof` (alias `profile`): pokes, profiles and examines running and guest-launched programs. `top` for a process table from kernel counters, `heat` for a per-core (or per-row) CPU heat map, `gpu` for GPU busy and memory, `stat` for one process, `flame` for where the time goes.

```
[-i MS] [-s SECS] [-n N] [-F FMT] [-o FILE] CMD [ARGS...]
Cross-platform profiler, flame graph, memory & benchmark toolkit
Commands:
top		Process table (--sort cpu|rss|io|threads|faults, -g/-X PAT)
heat		Heat map: per core (default), or per thread of -p/-- CMD
gpu		GPU busy% and memory (one shot, or a heat row with -s)
flame		On-CPU call-stack flame graph (text/tree/svg/html/pprof/chrome/speedscope)
offcpu		Off-CPU / wait-channel flame graph (blocked/sleeping time)
record		Record folded stacks + metadata to -o FILE (add -w for offcpu)
report FILE	Analyze/render a .prof/folded file (-I invert, -g/-X/-m filter)
merge A B...	Merge multiple .prof/folded profiles into one
diff A B	Differential profile / red-blue SVG/HTML (-M PCT CI gate)
mem		Memory/RSS/fault time-series, leak rate & VMA map
io		I/O read/write throughput, FD-leak rate & open file/socket map
sched		Scheduler contention, CSW/preemption, thread balance & locks (alias: lock)
hw		Hardware PMU counters: cycles, instructions, IPC, cache, energy (pmu/ipc)
doctor		Automated USE-Method full-stack bottleneck triage (diagnose/audit)
capture		Full-stack capture -> unified text/json/interactive HTML dashboard (bundle)
watch		Live threshold monitor & auto-snapshotter on breach (alias: guard)
bench -- CMD	N-way benchmark (A ::: B ::: C), histogram, Welch t-test, md/csv/json
stat		Process rusage, HW IPC/energy, faults, csw, I/O, FDs, threads
Options:
-p PID		Target an existing process instead of launching one
-T		Follow entire process tree (root + all descendants)
-i MS		Sample interval in ms (default 50)
-s SECS		Duration in seconds (default 3, 0 = until Ctrl-C)
-n N		Max rows for top/report/io/sched (default 20)
-c CPU		Only this core in a CPU heat map
-F FMT		text|ansi|tree|json|svg|html|pprof|collapsed|speedscope|chrome|md|csv
-o FILE		Write output to FILE instead of stdout
-g PAT		Include only stacks/processes matching PAT
-X PAT		Exclude stacks/processes matching PAT
-m PCT		Prune cold stacks below PCT% of total samples
-S KEY		Sort key for top: cpu (default), rss, io, threads, faults
-r N		Iteration count for bench (default 5)
-W N		Warmup runs to discard before timing in bench (default 0)
-M PCT		CI regression gate: fail bench/diff if regression > PCT%
-I		Invert stacks bottom-up (leaf->root) in flame/offcpu/report/merge
-w		Record off-CPU wait channels (for record)
-C PCT		Watch: alert when CPU% > PCT (--max-cpu)
-R MB		Watch: alert when RSS > MB MiB (--max-rss)
-D N		Watch: alert when open FDs > N (--max-fds)
-K N		Watch: alert when CSW/s > N (--max-csw)
-O DIR		Watch: dump forensic JSON snapshots into DIR (--on-trigger)
-q		Quiet (no header/legend lines)
Exit: 0 ok, 1 nothing sampled / kernel refused / gate or watch triggered, 2 usage
```

**How it does it.** Four platform backends behind one ops table in `bb_prof.h`: `host_processor_info`, `proc_taskinfo`/`proc_pid_rusage`, `task_for_pid`+`thread_get_state` and IOKit on macOS; `/proc/stat`, `/proc/PID/stat` and DRM sysfs on Linux; `kern.cp_time` on BSD; `GetSystemTimes`/PDH on Windows. Counters are cumulative nanoseconds, so the applet differences two samples and divides by the measured window. Where the kernel refuses PC sampling (`task_for_pid` without root, `perf_event_paranoid`) it says so and names the fix.

Shared components: `bb_prof.h`, `json_write.h`. Platform conditionals: `__APPLE__/darwin` (4). JSON it emits declares schema 1.

**Why that is useful.** Every number it reports is a difference of two counters the kernel already keeps, which is why it needs no privilege, no debugger and no build flags on the target — and why the heat maps work on a production box where nothing can be instrumented.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/instructions/prof-one-interface-over-kernel-cpu-and-gpu-counters.md`](../../instructions/prof-one-interface-over-kernel-cpu-and-gpu-counters.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/README.md`](../../reference/components/README.md), [`docs/reference/components/bb-prof.md`](../../reference/components/bb-prof.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `profile`

| | |
|---|---|
| source | `src/miscutils/prof_applet.c` |
| ownership | this fork |
| config | `PROF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0159-prof-kernel-counters-heatmaps-and-flame.patch`, `0173-prof-v2-v3-profiler-suite.patch` |
| in this build | yes |

**What it does.** Cross-platform profiler, flame graph, memory & benchmark toolkit

```
[-i MS] [-s SECS] [-n N] [-F FMT] [-o FILE] CMD [ARGS...]
Cross-platform profiler, flame graph, memory & benchmark toolkit
Commands:
top		Process table (--sort cpu|rss|io|threads|faults, -g/-X PAT)
heat		Heat map: per core (default), or per thread of -p/-- CMD
gpu		GPU busy% and memory (one shot, or a heat row with -s)
flame		On-CPU call-stack flame graph (text/tree/svg/html/pprof/chrome/speedscope)
offcpu		Off-CPU / wait-channel flame graph (blocked/sleeping time)
record		Record folded stacks + metadata to -o FILE (add -w for offcpu)
report FILE	Analyze/render a .prof/folded file (-I invert, -g/-X/-m filter)
merge A B...	Merge multiple .prof/folded profiles into one
diff A B	Differential profile / red-blue SVG/HTML (-M PCT CI gate)
mem		Memory/RSS/fault time-series, leak rate & VMA map
io		I/O read/write throughput, FD-leak rate & open file/socket map
sched		Scheduler contention, CSW/preemption, thread balance & locks (alias: lock)
hw		Hardware PMU counters: cycles, instructions, IPC, cache, energy (pmu/ipc)
doctor		Automated USE-Method full-stack bottleneck triage (diagnose/audit)
capture		Full-stack capture -> unified text/json/interactive HTML dashboard (bundle)
watch		Live threshold monitor & auto-snapshotter on breach (alias: guard)
bench -- CMD	N-way benchmark (A ::: B ::: C), histogram, Welch t-test, md/csv/json
stat		Process rusage, HW IPC/energy, faults, csw, I/O, FDs, threads
Options:
-p PID		Target an existing process instead of launching one
-T		Follow entire process tree (root + all descendants)
-i MS		Sample interval in ms (default 50)
-s SECS		Duration in seconds (default 3, 0 = until Ctrl-C)
-n N		Max rows for top/report/io/sched (default 20)
-c CPU		Only this core in a CPU heat map
-F FMT		text|ansi|tree|json|svg|html|pprof|collapsed|speedscope|chrome|md|csv
-o FILE		Write output to FILE instead of stdout
-g PAT		Include only stacks/processes matching PAT
-X PAT		Exclude stacks/processes matching PAT
-m PCT		Prune cold stacks below PCT% of total samples
-S KEY		Sort key for top: cpu (default), rss, io, threads, faults
-r N		Iteration count for bench (default 5)
-W N		Warmup runs to discard before timing in bench (default 0)
-M PCT		CI regression gate: fail bench/diff if regression > PCT%
-I		Invert stacks bottom-up (leaf->root) in flame/offcpu/report/merge
-w		Record off-CPU wait channels (for record)
-C PCT		Watch: alert when CPU% > PCT (--max-cpu)
-R MB		Watch: alert when RSS > MB MiB (--max-rss)
-D N		Watch: alert when open FDs > N (--max-fds)
-K N		Watch: alert when CSW/s > N (--max-csw)
-O DIR		Watch: dump forensic JSON snapshots into DIR (--on-trigger)
-q		Quiet (no header/legend lines)
Exit: 0 ok, 1 nothing sampled / kernel refused / gate or watch triggered, 2 usage
```

**How it does it.** The implementation is `src/miscutils/prof_applet.c` (4314 lines); it reaches the operating system through fork(2), waitpid(2), setpgid(2), kill(2), sigaction(2), PDH counters, libbb JSON writer.

Shared components: `bb_prof.h`, `json_write.h`. Platform conditionals: `__APPLE__/darwin` (4). JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/prof-one-interface-over-kernel-cpu-and-gpu-counters.md`](../../instructions/prof-one-interface-over-kernel-cpu-and-gpu-counters.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `proto`

| | |
|---|---|
| source | `src/miscutils/proto.c` |
| ownership | this fork |
| config | `PROTO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Decode a protobuf message without its schema

```
[-d DEPTH] [-F text|json] [FILE]
Decode a protobuf message without its schema
-d DEPTH	Max recursion depth (default 8)
-F FMT		text (default) or json
-s		Treat LEN payloads as strings only (no recursion)
Exit: 0 decoded, 1 not protobuf, 2 usage
```

**How it does it.** The implementation is `src/miscutils/proto.c` (298 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/instructions/outline-and-patchapply-second-pass-fixes.md`](../../instructions/outline-and-patchapply-second-pass-fixes.md), [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `raidautorun`

| | |
|---|---|
| source | `src/miscutils/raidautorun.c` |
| ownership | stock busybox |
| config | `RAIDAUTORUN` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** DEVICE

```
DEVICE
Tell the kernel to automatically search and start RAID arrays
```

**How it does it.** The implementation is `src/miscutils/raidautorun.c` (38 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `readahead`

| | |
|---|---|
| source | `src/miscutils/readahead.c` |
| ownership | this fork |
| config | `READAHEAD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh`, `tests/cov-util-linux-procps.sh` |
| in this build | yes |

**What it does.** Preload FILEs to RAM

```
[FILE]...
Preload FILEs to RAM
```

**How it does it.** The implementation is `src/miscutils/readahead.c` (87 lines); it reaches the operating system through fcntl(2).

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `redteam`

| | |
|---|---|
| source | `src/miscutils/redteam.c` |
| ownership | this fork |
| config | `REDTEAM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0154-redteam-offensive-posture-engine.patch`, `0158-redteam-rule-packs-reports-and-scope.patch`, `0160-redteam-hardening-plugins-parallel-and-scoring.patch`, `0161-redteam-harvest-persist-container-and-image-sweep.patch`, `0162-redteam-remote-targets-packages-coverage-and-dot.patch`, `0163-redteam-state-drift-receipts-and-merge.patch`, `0164-redteam-engagement-bundle-triage-and-html.patch`, `0165-redteam-listeners-logs-and-one-platform-gate.patch`, `0166-redteam-fleet-parallel-udp-and-baseline-regressions.patch`, `0167-redteam-opsec-counter-measures.patch`, `0168-redteam-defender-baseline-and-waivers.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/redteam.sh` |
| in this build | yes |

**What it does.** The offensive posture engine: modules for recon, privesc, config and exposure plus `harden`, `harvest`, `persist`, `container`, `packages`, `net`, `logs`, `opsec` and user rule packs. Findings carry a state that says how much is proven (`OPEN`, `CONFIRMED`, `PROVEN`, `REFUTED`), a 0-10 score and a triage queue.

```
[-JqpDanu] [-s SEV] [-F FMT] [-w PACK] [-X CMD] MODE
Find, rank and prove privilege escalation, config abuse and exposure,
with user-authored rule packs, plugins and machine-readable reports
MODES
recon		Identity, users, groups, kernel, services, mounts
privesc		SUID/SGID, caps, sudo, pkexec, cron, PATH, sockets, NFS, units
config		Permissions, sshd, secrets, daemons, sudoers, mounts
harden		PAM, polkit, ld.so, cron/apt/systemd hooks, sysctl, SIP, TCC
harvest		Secrets on disk, redacted to a mask and a sha256
persist		Persistence already installed: keys, hooks, agents
container	Runtime, capabilities, mounts, and the way out
packages	Package versions, end of life, and who owns a setuid bit
net		Listeners and their owning binary, from /proc
logs		Who logged in, what failed, which accounts were made
expose		Network exposure (needs --hosts/--targets); unauth proofs
all		Every local module (default)
chains		Copy-paste escalation chains from confirmed findings
engage		Everything, plus the chains and the engagement bundle
<module>	Any name from -L works as a mode: `redteam harden`
OUTPUT
-F,--format FMT	text, table, json, ndjson, sarif, junit, csv, md, dot
-J,--json	Same as -F json
-M,--template FILE	Render FILE ({{field}}, {{#findings}}...{{/findings}})
-o,--out FILE	Write the report to FILE instead of stdout
-q,--quiet	One line per finding
-k,--collect DIR	Case directory: notes, artifacts, state snapshot, receipt
-B,--chains-out FILE[#sh|json|md]	Export the chains as a plan
-Q,--baseline FILE	A findings report (new/known/fixed), a state snapshot
(drift), a case timeline (chain integrity), a blueteam
baseline (their coverage and blind spots) or their waivers
-s,--severity SEV	info, low, med, high, crit (default info)
-f,--fail-on SEV|score:N|now|new	Exit 3 on that severity, score, queue or
baseline delta
WHAT RUNS
-m,--only LIST	Module subset; an entry prefixed ! is excluded, see -L
-L,--list	List modules (and the rule count)
-l,--list-rules	List every rule pack entry runnable here
-w,--rules PATH	Rule pack file or directory (comma separated)
-V,--vars k=v[,k=v]	Substitute @k@ inside packs
-t,--tags LIST	Only rules carrying one of these tags
-i,--ids LIST	Only these rule ids (globs and prefixes allowed)
-x,--exclude LIST	Never run these rule ids
-X,--plugin CMD|NAME=CMD	Run a program that reports findings as JSON lines
-u,--no-builtin	Skip the compiled-in credential-exposure pack
-n,--dry-run	Print the plan, touch nothing
-p,--prove	Verify findings, and authorise rules that run commands
-D,--deep	Wider directory and file coverage
WHERE
-r,--root DIR	Read local state from DIR (fixture / offline image)
-H,--hosts LIST	expose targets: host, a.b.c.d/nn, a.b.c.5-20
-G,--targets FILE	Target list, '-' for stdin; host, a.b.c.0/24, a.b.c.5-20,
unix:PATH, ssh:user@host, exec:CMD, report:FILE, file:DIR, #tags
-P,--ports LIST	22,2375,8000-8100, web|db|k8s|infra|ci|all, or udp:53
(udp:PORT=raw|dns|snmp|ntp to parse the answer)
-E,--scope LIST	Only touch these hosts; an entry prefixed ! is a deny
-T,--timeout MS	Connect and probe timeout (default 700)
-R,--rate N	Connects per second (default 20)
-j,--jobs N	Keep N connects, or N remote scans, in flight (default 1)
PROFILES
-c,--profile FILE[#SECTION]	Defaults from FILE (key=value, [section])
A pack block is: check ID with title/category/severity/tags/cwe/attck/
platform, when preconditions, evidence matchers (exists, mode, owner, read,
contains, regex, env, cmd, unix, tcp, glob, not), prove steps and hint.
include PATH pulls another pack in. -p is what lets a rule run a command.
```

**How it does it.** Modules read the local state directly (files, `/proc`, `/etc`, package databases) and `-p` runs the harmless half of a payload to prove a finding: a SUID shell asked for its euid, an `O_WRONLY` open, a connect, a protocol handshake. Rule packs add checks at run time through a block DSL; plugins inject findings as JSON lines; `ssh:`/`exec:` targets run the same engine elsewhere and merge the results with a host label. Reports come out as text, table, JSON, NDJSON, SARIF, JUnit, CSV, Markdown, HTML or Graphviz.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (4), `__linux__` (6), `__APPLE__/darwin` (7), `__FreeBSD__` (2). JSON it emits declares schema 1, 2, 3.

**Why that is useful.** A finding that cannot be proved is a guess, and a guess in a client report is a liability. Keeping the evidence state beside the finding — and refusing to print stacks it could not sample — is what makes the output usable in an engagement and in CI.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`, `3`, `4`, `48`, `5`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/blueteam-counters-for-redteam-ctr-exp-unix-and-harden-families.md`](../../architecture/blueteam-counters-for-redteam-ctr-exp-unix-and-harden-families.md), [`docs/architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md`](../../architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md), [`docs/gotchas/cross-target-compile-is-the-only-way-to-see-the-win32-half.md`](../../gotchas/cross-target-compile-is-the-only-way-to-see-the-win32-half.md), [`docs/instructions/redteam-applet-proving-model-and-root-fixtures.md`](../../instructions/redteam-applet-proving-model-and-root-fixtures.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `rfkill`

| | |
|---|---|
| source | `src/miscutils/rfkill.c` |
| ownership | stock busybox |
| config | `RFKILL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** COMMAND [INDEX|TYPE]

```
COMMAND [INDEX|TYPE]
Enable/disable wireless devices


Commands:
list [INDEX|TYPE]	List current state
block INDEX|TYPE	Disable device
unblock INDEX|TYPE	Enable device
TYPE: all, wlan(wifi), bluetooth, uwb(ultrawideband),
wimax, wwan, gps, fm
```

**How it does it.** The implementation is `src/miscutils/rfkill.c` (148 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `rg`

| | |
|---|---|
| source | `src/miscutils/rg_applet.c` |
| ownership | this fork |
| config | `RG` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0081-rg-passthru-and-braced-replace.patch`, `0083-security-hardening-patchapply-run-job-bat-git-rg.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** `rg PATTERN [PATH]`: recursive regex search with context, globs, type filters, `--json`, `--count`, `--files-with-matches`.

```
[-FiSwsxvlqHabNo0] [-e PAT]... [-f FILE]... [-g GLOB]... [-t TYPE]...

       [-A N] [-B N] [-C N] [-m N] [-j N] [-d N] [-r STR] [--json]

       [--files] [--stats] [--vimgrep] [--] PATTERN [PATH...]
Search files for PATTERN (ripgrep-compatible)
-F,--fixed-strings	PATTERN is literal
-i,--ignore-case	Case-insensitive
-s,--case-sensitive	Case-sensitive
-S,--smart-case	Case-insensitive unless PATTERN has an uppercase letter
-w,--word-regexp	Whole words only
-x,--line-regexp	Whole lines only
-v,--invert-match	Lines that do not match
-e,--regexp PAT	Add a pattern (repeatable)
-f,--file FILE	Read patterns from FILE (repeatable)
-P,--pcre2	Perl-compatible regex (PCRE2)
-U,--multiline	Patterns may span lines
-n,-N,--line-number,--no-line-number	Line numbers
--column	Column numbers (1-based)
-b,--byte-offset	Byte offsets
-H,-I,--with-filename,--no-filename	File name field
-l,--files-with-matches	Only paths with a match
--files-without-match	Only paths without a match
-c,--count,--count-matches	Counts instead of lines
-o,--only-matching	Only the matched text
-r,--replace STR	Replacement ($0..$9) used when printing
-q,--quiet	No output; exit 0 on the first match
--files	List searchable files
--json	NDJSON begin/match/context/end/summary events
--heading,--no-heading	Group matches under the path
--color=never|auto|always	ANSI highlighting
-0,--null	NUL after file names
--max-columns N	Elide lines longer than N bytes
--stats	Summary after the results
--vimgrep	path:line:column:text
-A,-B,-C N	Context lines (--after-context, --before-context, --context)
-m,--max-count N	Stop after N matching lines per file
-g,--glob PAT,--iglob PAT	Include/exclude ('!' negates)
-t,--type TYPE,-T,--type-not TYPE	Language type filters
--type-add SPEC,--type-list	Extend or print the type table
--hidden	Search dot files
-u,-uu,-uuu	Ignore nothing / + hidden / + binary
--no-ignore,--no-ignore-vcs,--no-ignore-parent,--no-ignore-global
--ignore-file PATH	Extra gitignore file
-L,--follow	Follow symlinks
-d,--max-depth N	Depth limit
--max-filesize SIZE	Skip files larger than SIZE (K/M/G)
-a,--text,--binary	Search binary files
--one-file-system	Stay on one filesystem
--sort path|modified,--sortr	Deterministic order
-j,--threads N	Worker hint (one deterministic pass)
-z,--search-zip	Decompress .gz/.bz2/.xz/.zst before searching
Exit: 0 match, 1 no match, 2 error
```

**How it does it.** Walks in parallel and searches with the vendored matcher and the SIMD literal prefilter, so a literal pattern skips the regex engine entirely.

Shared components: `json_write.h`, `simd_search.h`, `gitignore.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Search is the most-executed operation in an agent loop; the prefilter is what makes it fast enough to do inside every step.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/decisions/brief-beats-a-format-registry-with-six-primitives.md`](../../decisions/brief-beats-a-format-registry-with-six-primitives.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `runlevel`

| | |
|---|---|
| source | `src/miscutils/runlevel.c` |
| ownership | this fork |
| config | `RUNLEVEL` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0015-runlevel-stderr.patch` |
| in this build | no |

**What it does.** Find the current and previous system runlevel

```
[FILE]
Find the current and previous system runlevel



If no utmp FILE exists or if no runlevel record can be found,

print "unknown"
```

**How it does it.** The implementation is `src/miscutils/runlevel.c` (71 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md`](../../discoveries/stream-sweep-found-runlevel-and-two-sweep-traps.md), [`docs/instructions/error-ids-put-the-id-on-stdout-and-the-message-on-stderr.md`](../../instructions/error-ids-put-the-id-on-stdout-and-the-message-on-stderr.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `rx`

| | |
|---|---|
| source | `src/miscutils/rx.c` |
| ownership | stock busybox |
| config | `RX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** FILE

```
FILE
Receive a file using the xmodem protocol
```

**How it does it.** The implementation is `src/miscutils/rx.c` (284 lines); it reaches the operating system through termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `scc`

| | |
|---|---|
| source | `src/miscutils/scc_applet.c` |
| ownership | this fork |
| config | `SCC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0069-llm-tools-wave-a-gron-sd-bat-fzf-scc.patch`, `0080-llm-applets-deep-parity.patch`, `0151-box-network-jail-and-undeclared-exec-hardening.patch` |
| in this build | yes |

**What it does.** Counts source lines, comments and blanks per language, with a total and a ratio.

```
[-f tabular|wide|json|csv] [--by-file] [--no-gitignore] [--no-cocomo] [--no-duplicates] [-i EXT] [-M DIR] [PATH...]
Count lines of code, comments, blanks, complexity & COCOMO by language


-f, --format FMT	tabular (default), wide, json, csv
--by-file		Include per-file breakdown
--no-gitignore		Do not apply .gitignore rules
--no-complexity		Skip complexity calculation
--no-cocomo		Omit COCOMO cost/schedule estimate
--no-duplicates		Skip SHA-256 duplicate file detection
-i, --include-ext EXT	Comma-separated extension whitelist
-M, --exclude-dir DIR	Exclude directory name
-s, --sort KEY		files, lines, blanks, comments, code, complexity, name
```

**How it does it.** Detects languages by extension and shebang, then scans with state machines per comment style rather than a full parse.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** A size-and-mix view of a tree is the fastest way to see what a repository actually is, and it exits non-zero when it could not read a file so the number is never silently partial.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/instructions/security-adversarial-suite-is-the-boundary-gate.md`](../../instructions/security-adversarial-suite-is-the-boundary-gate.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/fastwalk-bb-tree.md`](../../reference/components/fastwalk-bb-tree.md), [`docs/reference/components/simd-search.md`](../../reference/components/simd-search.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `sd`

| | |
|---|---|
| source | `src/miscutils/sd_applet.c` |
| ownership | this fork |
| config | `SD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0069-llm-tools-wave-a-gron-sd-bat-fzf-scc.patch`, `0153-refuse-non-regular-inputs.patch` |
| in this build | yes |

**What it does.** A replacement tool with `sd FROM TO [FILES]`, literal by default, `-p` for preview and no in-place edit by default.

```
[-p] [-F] [-f FLAGS] [-n N] FIND REPLACE [FILES...]
Intuitive find & replace


-p, --preview		Print result to stdout without modifying files
-F, --fixed-strings	Treat FIND and REPLACE as literal strings
-f, --flags FLAGS	Regex flags: c(case) i(icase) m(multiline) s(dotall) w(word) e(no-ml)
-n, --max-replacements N	Limit replacements per file
```

**How it does it.** Reads whole files (refusing non-regular inputs through the shared regular-file open), replaces, and writes atomically.

Shared components: `json_write.h`, `simd_search.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** It is the one-liner replacement that does not need escaping gymnastics, and refuses the file types that would hang it.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md`](../../discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `search`

| | |
|---|---|
| source | `src/miscutils/search.c` |
| ownership | this fork |
| config | `SEARCH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0032-llm-support-applets.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0051-darwin-codegen-vendor-opt-and-sqlite-pragmas.patch`, `0053-virtiofs-dirwalk-buffers-and-sqlite.patch`, `0126-win32-single-binary-support.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/cov-code-ast-index.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** A single search entry point over a tree with the same result shape as `rg`: pattern or regex, path filters, and JSON output.

```
[-FPilc] [-C N] [--glob PAT] [--replace STR [--dry-run]] [--max-matches N] [--max-bytes N] [-A PATH:LINE] [-f FMT] PATTERN [PATH...]
Search (or guardedly replace across) files for PATTERN (POSIX ERE unless -F or -P)
-F	PATTERN is literal
-P	PATTERN is Perl-compatible regex (PCRE2, supports $1 captures in --replace)
-i	Ignore case
-l	Only print paths with a match
-c	Only print a count per file
-C N	Print N context lines
-G, --glob PAT	Only search paths matching PAT
-X, --exclude PAT	Skip paths matching PAT
--replace STR	Replace all matches with STR (atomic per-file write)
--dry-run	With --replace, report changes without writing files
--no-ignore	Do not apply .gitignore rules
-m, --max-matches N	Stop after N matches (default 1000)
-B, --max-bytes N	Output budget (default 65536)
-A, --after PATH:LINE	Resume after this file and line (from a truncated report)
-f, --format FMT	text (default) or json (NDJSON)
Exit: 0 match, 1 no match, 2 usage
```

**How it does it.** Walks with the shared parallel walker (`parwalk.h`) and matches with the SIMD search kernels in `simd_search.h`, falling back to libc on platforms without them.

Shared components: `json_write.h`, `gitignore.h`. Platform conditionals: `_WIN32` (1). JSON it emits declares schema 1.

**Why that is useful.** One result schema for every search keeps downstream tooling simple, and the SIMD path is what makes a full-tree grep finish inside a tool call.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md`](../../decisions/hook-language-family-complete-rust-docker-tryrepo-dolt-refused.md), [`docs/decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md`](../../decisions/llm-support-fix-discovery-caps-why-before-adding-retrieval.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `secscan`

| | |
|---|---|
| source | `src/miscutils/secscan.c` |
| ownership | this fork |
| config | `SECSCAN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Audit files, directories, or /proc/*/environ for leaked secrets (redacted)

```
[-J] [--proc-env] [-m MAX_BYTES] [PATH...]
Audit files, directories, or /proc/*/environ for leaked secrets (redacted)


-J		Emit JSON lines
--proc-env	Also scan readable /proc/*/environ entries (Linux)
-m MAX_BYTES	Skip files larger than MAX_BYTES (default 2097152)
```

**How it does it.** The implementation is `src/miscutils/secscan.c` (259 lines); it reaches the operating system through /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `seedrng`

| | |
|---|---|
| source | `src/miscutils/seedrng.c` |
| ownership | stock busybox |
| config | `SEEDRNG` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Seed the kernel RNG from seed files

```
[-d DIR] [-n]
Seed the kernel RNG from seed files
-d DIR	Use seed files in DIR (default: /var/lib/seedrng)
-n	Do not credit randomness, even if creditable
```

**How it does it.** The implementation is `src/miscutils/seedrng.c` (262 lines); it reaches the operating system through poll(2), ioctl(2), /proc, flock(2), clock_gettime(2), SHA-256.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `semver`

| | |
|---|---|
| source | `src/miscutils/semver.c` |
| ownership | this fork |
| config | `SEMVER` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0039-tier3-coding-agent-applets.patch` |
| tests | `tests/cov-data-formats.sh` |
| in this build | yes |

**What it does.** Parses, compares and bumps semantic versions, including ranges and prerelease ordering.

```
parse VER | compare A B | sort [-r] [VER...] | satisfies VER RANGE [-F FMT]
SemVer 2.0.0 parse, compare, sort and range check
parse VER [-F json]		Parse major/minor/patch/prerelease/build
compare A B [-F json]		Print -1, 0 or 1
sort [-r] [VER...]		Sort versions (args or stdin)
satisfies VER RANGE [-F json]	Exit 0 if VER satisfies RANGE, 1 otherwise
```

**How it does it.** A real semver parser with prerelease precedence, not a string comparison.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Version comparison by string is a classic bug source (`1.10 < 1.9`); the tool exists so scripts do not repeat it.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `serial`

| | |
|---|---|
| source | `src/miscutils/bus_applet.c` |
| ownership | stock busybox |
| config | `BUS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** {list|send|recv|xfer|pins|break} [PORT] [OPTS]

```
{list|send|recv|xfer|pins|break} [PORT] [OPTS]
Cross-platform serial/UART bus tool (wrapper over serial://)
```

**How it does it.** The implementation is `src/miscutils/bus_applet.c` (598 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `setfattr`

| | |
|---|---|
| source | `src/miscutils/setfattr.c` |
| ownership | stock busybox |
| config | `SETFATTR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | no |

**What it does.** Set extended attributes

```
[-h] -n|-x ATTR [-v VALUE] FILE...
Set extended attributes
-h		Do not follow symlinks
-x ATTR		Remove attribute ATTR
-n ATTR		Set attribute ATTR to VALUE
-v VALUE	(default: empty)
```

**How it does it.** The implementation is `src/miscutils/setfattr.c` (68 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `setserial`

| | |
|---|---|
| source | `src/miscutils/setserial.c` |
| ownership | stock busybox |
| config | `SETSERIAL` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Print or set serial port parameters

```
[-abGvz] { DEVICE [PARAMETER [ARG]]... | -g DEVICE... }
Print or set serial port parameters
"	-a	Print all
"	-b	Print summary
"	-G	Print as setserial PARAMETERs
"	-v	Verbose
"	-z	Zero out serial flags before setting
"	-g	All args are device names
"PARAMETERs: (* = takes ARG, ^ = can be turned off by preceding ^)
"	*port, *irq, *divisor, *uart, *baud_base, *close_delay, *closing_wait,
"	^fourport, ^auto_irq, ^skip_test, ^sak, ^session_lockout, ^pgrp_lockout,
"	^callout_nohup, ^split_termios, ^hup_notify, ^low_latency, autoconfig,
"	spd_normal, spd_hi, spd_vhi, spd_shi, spd_warp, spd_cust
"ARG for uart:
"	unknown, 8250, 16450, 16550, 16550A, Cirrus, 16650, 16650V2, 16750,
"	16950, 16954, 16654, 16850, RSA, NS16550A, XSCALE, RM9000, OCTEON, AR7,
"	U6_16550A
```

**How it does it.** The implementation is `src/miscutils/setserial.c` (761 lines); it reaches the operating system through ioctl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `sg`

| | |
|---|---|
| source | `src/miscutils/ast_grep_applet.c` |
| ownership | this fork |
| config | `AST_GREP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0071-llm-tools-wave-c-difft-ast-grep.patch`, `0080-llm-applets-deep-parity.patch`, `0178-linux-and-windows-grammar-sidecar.patch` |
| in this build | yes |

**What it does.** Structural AST code search, YAML rule scan, and rewrite (53 languages)

```
[run|scan] [-p PATTERN] [--rule FILE|DIR] [-c sgconfig.yml] [-r REWRITE] [-l LANG] [-A/-B/-C N] [-U] [--json] [PATH...]
Structural AST code search, YAML rule scan, and rewrite (53 languages)


-p, --pattern PAT	AST pattern with $VAR, $_, $$$ARGS metavariables
--rule FILE|DIR		YAML rule file or directory of .yml rules
-c, --config FILE	Project sgconfig.yml (ruleDirs)
-r, --rewrite STR	Replacement template using captured $VAR / $$$ARGS
-l, --lang LANG		Language (53 languages supported)
-A/-B/-C N		Context lines after/before/around each match
-U, --update-all	Apply rewrites in place (atomic)
--json			Output matches as JSON array
```

**How it does it.** The implementation is `src/miscutils/ast_grep_applet.c` (1103 lines); it reaches the operating system through PCRE2, tree-sitter, readdir(3), libbb JSON writer, SIMD search.

Shared components: `json_write.h`, `simd_search.h`, `ts_langs.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/a-lazy-universal-pair-cuts-the-launch-floor-by-18-percent.md`](../../discoveries/a-lazy-universal-pair-cuts-the-launch-floor-by-18-percent.md), [`docs/discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md`](../../discoveries/a-ts-lazy-build-ships-two-files-and-the-payload-is-unchanged.md), [`docs/instructions/four-easy-latency-wins-with-the-command-that-shows-each.md`](../../instructions/four-easy-latency-wins-with-the-command-that-shows-each.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/tree-sitter.md`](../../reference/components/tree-sitter.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `shellcheck`

| | |
|---|---|
| source | `src/miscutils/shellcheck.c` |
| ownership | stock busybox |
| config | `SHELLCHECK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Static analysis linter for shell scripts (`shellcheck`)

```
[-s SHELL] [-S SEV] [-e CODES] [-i CODES] [-f FMT] [-x] FILES...
Static analysis linter for shell scripts (`shellcheck`)


Options:
-s, --shell=DIALECT	Dialect: sh, bash, dash, ksh
-S, --severity=LEVEL	Minimum severity: error, warning, info, style
-e, --exclude=CODES	Exclude comma-separated SC codes (e.g. SC2086,2034)
-i, --include=CODES	Include only listed SC codes
-f, --format=FMT	Output: tty (default), gcc, json, json1, quiet, diff
-C, --color=WHEN	auto, always, never
-x, --external-sources	Follow sourced files (accepted for parity)
-V, --version		Print version
```

**How it does it.** The implementation is `src/miscutils/shellcheck.c` (908 lines); it reaches the operating system through tree-sitter, libbb JSON writer.

Shared components: `json_write.h`, `ts_langs.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/bd-parity-reached-and-the-skip-reason-that-was-wrong.md`](../../discoveries/bd-parity-reached-and-the-skip-reason-that-was-wrong.md), [`docs/discoveries/prek-parity-reached-after-git-diff-fixes.md`](../../discoveries/prek-parity-reached-after-git-diff-fixes.md), [`docs/discoveries/sc2046-depends-on-the-dialect-and-wider-fixtures.md`](../../discoveries/sc2046-depends-on-the-dialect-and-wider-fixtures.md), [`docs/discoveries/shellcheck-sc2035-and-gh-behaviour-parity.md`](../../discoveries/shellcheck-sc2035-and-gh-behaviour-parity.md), [`docs/discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md`](../../discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md), [`docs/instructions/one-binary-plan-now-records-subset-absorptions.md`](../../instructions/one-binary-plan-now-records-subset-absorptions.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `snappy`

| | |
|---|---|
| source | `src/miscutils/snappy_applet.c` |
| ownership | stock busybox |
| config | `SNAPPY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress Snappy data (raw block or framed) to stdout

```
[-d] [FILE]
Decompress Snappy data (raw block or framed) to stdout
Exit: 0 ok, 1 bad input, 2 usage
```

**How it does it.** The implementation is `src/miscutils/snappy_applet.c` (207 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `snapshot`

| | |
|---|---|
| source | `src/miscutils/snapshot.c` |
| ownership | this fork |
| config | `SNAPSHOT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0013-agent-ops-snapshot.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0138-four-platform-test-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| in this build | yes |

**What it does.** Hashes a tree into a snapshot (`-d DIR`, `-o FILE`, `.gitignore` honoured, `--format json`) or diffs two saved snapshots (`--diff A B`).

```
[-d DIR] [-o FILE] [--diff A B] [--no-ignore] [--format json]
Hash a tree, or diff two saved snapshots


-d DIR	Tree to walk (default: .)
-o FILE	Write the snapshot to FILE instead of stdout
--diff A B	Compare two snapshot files
--no-ignore	Do not apply .gitignore rules
--format json	Structured output (schema 1)
```

**How it does it.** Walks with the shared walker, hashing content and recording mode and size per file, so a diff is a set comparison of path to (mode, size, hash) rather than a re-walk.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Two snapshots taken before and after a build or an install answer "what did that change" without trusting timestamps or process output.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `sqlite`

| | |
|---|---|
| source | `src/miscutils/sqlite_applet.c` |
| ownership | this fork |
| config | `SQLITE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0043-tier-b-ast-index-lua-sqlite-outline.patch`, `0051-darwin-codegen-vendor-opt-and-sqlite-pragmas.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0153-refuse-non-regular-inputs.patch` |
| tests | `tests/cov-embedded-net-sys.sh` |
| in this build | yes |

**What it does.** Runs SQL against a database file or `:memory:`, with output as a table, CSV or JSON.

```
[-r] [--tables|--schema] [--import TBL=FILE]... [-f FILE] [-B BYTES] [--max-rows N] [-F FMT] DB [SQL]
Run SQL queries or inspect an embedded SQLite 3 database


-r, --readonly		Open DB read-only
--tables		List tables and views
--schema		Show CREATE DDL statements
--import TBL=FILE	Load CSV/TSV/JSON/NDJSON into table TBL (repeatable)
-f, --file FILE		Read SQL from FILE (- for stdin)
-B, --max-bytes N	Output byte budget (default 65536, 0=unlimited)
--max-rows N		Max rows returned (default 1000, 0=unlimited)
-F, --format FMT	text (default), json, ndjson, csv
Exit: 0 ok, 1 error, 2 usage
```

**How it does it.** Calls the vendored SQLite 3 directly (no shell, no `sqlite3` binary) and binds results to the requested output format.

Shared components: `json_write.h`, `json_read.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 0, 1, 7.

**Why that is useful.** Querying a database that is already on disk needs no server and no client package; the same binary that finds the file can read it.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`, `4`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/output-budget-ceiling.md`](../../architecture/output-budget-ceiling.md), [`docs/discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md`](../../discoveries/what-llms-actually-run-65-of-commands-are-busybox-today-and-90.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `sqlite3`

| | |
|---|---|
| source | `src/miscutils/sqlite_applet.c` |
| ownership | this fork |
| config | `SQLITE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0043-tier-b-ast-index-lua-sqlite-outline.patch`, `0051-darwin-codegen-vendor-opt-and-sqlite-pragmas.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0153-refuse-non-regular-inputs.patch` |
| in this build | yes |

**What it does.** Run SQL queries or inspect an embedded SQLite 3 database

```
[-r] [--tables|--schema] [--import TBL=FILE]... [-f FILE] [-B BYTES] [--max-rows N] [-F FMT] DB [SQL]
Run SQL queries or inspect an embedded SQLite 3 database


-r, --readonly		Open DB read-only
--tables		List tables and views
--schema		Show CREATE DDL statements
--import TBL=FILE	Load CSV/TSV/JSON/NDJSON into table TBL (repeatable)
-f, --file FILE		Read SQL from FILE (- for stdin)
-B, --max-bytes N	Output byte budget (default 65536, 0=unlimited)
--max-rows N		Max rows returned (default 1000, 0=unlimited)
-F, --format FMT	text (default), json, ndjson, csv
Exit: 0 ok, 1 error, 2 usage
```

**How it does it.** The implementation is `src/miscutils/sqlite_applet.c` (750 lines); it reaches the operating system through mmap(2), SQLite 3, libbb JSON writer.

Shared components: `json_write.h`, `json_read.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 0, 1, 7.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `2`, `4`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `strace`

| | |
|---|---|
| source | `src/miscutils/strace.c` |
| ownership | this fork |
| config | `STRACE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0172-strace-ptrace-cross-platform.patch` |
| tests | `tests/strace-ptrace.sh` |
| in this build | yes |

**What it does.** (-p PID[,PID...] | -r FILE | PROG [ARGS])

```
[-fcCyzZTJ] [-t|-tt|-ttt] [-s N] [-o FILE] [-e EXPR] [-P PATH]

	[-d SEC] [--gen-seccomp] [--fault SC[:error=E][:when=N]]

	(-p PID[,PID...] | -r FILE | PROG [ARGS])
Trace system calls, signals, FDs, sockets, and seccomp traps


-f		Follow child processes and threads
-c / -C		Summary table only (-c) or trace + summary (-C)
-J, --json	Output events or summary as JSON/NDJSON
-o FILE		Write trace output to FILE
-t / -tt / -ttt	Wall-clock timestamp (sec / usec / epoch.usec)
-T		Show time spent in each syscall (<sec.usec>)
-y		Decode file descriptor paths & sockets
-s N		Max string/buffer length to display (default 64)
-e EXPR		Filter: trace=[!][%]cat|name,... or status=failed|successful
-z / -Z		Show only successful (-z) or failed (-Z) syscalls
-P PATH		Show only syscalls touching PATH
-p PID[,...]	Attach to running process PID(s)
-d SEC		Auto-detach after SEC seconds (with -p)
-r FILE		Analyze/summarize a saved strace log (all OSes)
--gen-seccomp	Emit an OCI seccomp JSON allowlist from traced calls
--fault SPEC	Inject errno on SYSCALL[:error=ERRNO][:when=N]
```

**How it does it.** The implementation is `src/miscutils/strace.c` (2055 lines); it reaches the operating system through fork(2), pipe(2), kqueue(2), inet_pton(3), proc_pidinfo(3), /proc, fcntl(2), waitpid(2), kill(2), sigaction(2), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (7), `__APPLE__/darwin` (30), `__FreeBSD__` (7).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/the-linux-session-runs-in-a-seccomp-sandbox.md`](../../architecture/the-linux-session-runs-in-a-seccomp-sandbox.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `strings`

| | |
|---|---|
| source | `src/miscutils/strings.c` |
| ownership | stock busybox |
| config | `STRINGS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Display printable strings in a binary file

```
[-afou] [-t o|d|x|j] [-e s|l|b] [-n LEN] [-X] [FILE]...
Display printable strings in a binary file
```

**How it does it.** The implementation is `src/miscutils/strings.c` (318 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md`](../../discoveries/subset-coverage-numbers-and-the-shellcheck-silent-pass-fix.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `syntax`

| | |
|---|---|
| source | `src/miscutils/syntax.c` |
| ownership | stock busybox |
| config | `SYNTAX` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Verify that scripts parse before they are run

```
[-l bash|python|lua] [-J] FILE... | --caps
Verify that scripts parse before they are run
-l LANG		Force the language instead of extension/shebang
-		Read one script from stdin (needs -l)
-r,--recursive	Expand directory arguments into script files
--staged	Check the files a commit would carry (git diff --cached)
-q		Only report files that do not parse
-J		JSON schema 1
--caps		Which engines this build has
Exit: 0 all parsed, 1 a syntax error, 2 usage, 3 could not check
```

**How it does it.** The implementation is `src/miscutils/syntax.c` (819 lines); it reaches the operating system through fork(2), pipe(2), Lua 5.4, tree-sitter, readdir(3), waitpid(2), libbb JSON writer.

Shared components: `json_write.h`, `ts_langs.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bd-event-log-and-prek-init-with-syntax-hook.md`](../../architecture/bd-event-log-and-prek-init-with-syntax-hook.md), [`docs/architecture/bd-leases-batch-and-prek-builtins-round-three.md`](../../architecture/bd-leases-batch-and-prek-builtins-round-three.md), [`docs/architecture/prek-runs-python-node-lua-without-a-venv.md`](../../architecture/prek-runs-python-node-lua-without-a-venv.md), [`docs/architecture/prek-try-repo-runs-hooks-completing-the-command-set.md`](../../architecture/prek-try-repo-runs-hooks-completing-the-command-set.md), [`docs/architecture/syntax-check-exact-engines-with-grammar-fallback.md`](../../architecture/syntax-check-exact-engines-with-grammar-fallback.md), [`docs/discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md`](../../discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `term`

| | |
|---|---|
| source | `src/miscutils/term.c` |
| ownership | this fork |
| config | `TERM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0170-clip-term-terminal-contract.patch` |
| tests | `tests/tty-clip.sh` |
| in this build | yes |

**What it does.** Reports the session this process is attached to: class (`none`, `dumb`, `xterm`, `screen`, `tmux`, `vt`, `other`), whether each of stdin/stdout/stderr is a terminal, $TERM and $TERM_PROGRAM, window size, truecolor, whether OSC 52 is worth attempting, and the tmux pane / screen session / ssh connection. `-J` is schema-1 JSON, `-c` prints only the class, `-s` only the size; exit 1 when no terminal is attached.

```
[-J] [-c] [-s]
Describe the terminal this process is attached to
-J,--json	Schema-1 JSON
-c,--class	Print only the class: none, dumb, xterm, screen, tmux, vt, other
-s,--size	Print only the window size as COLSxROWS
Exit: 0 a terminal is attached, 1 none is
```

**How it does it.** Everything comes from three fstat calls and a handful of environment variables (`bb_tty_detect`): $TMUX wins over a screen-ish $TERM because tmux sets TERM=screen-* on older builds; $STY yields the session name; $SSH_TTY/$SSH_CONNECTION/$SSH_CLIENT mean ssh. Nothing is asked of the terminal, because a query can hang and a harness cannot tell a slow terminal from an unsupported one.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** A program that behaves differently in a terminal than in a pipe, or differently over ssh than locally, needs an answer it can act on and a test can assert. Inferring it from $TERM alone is how tools end up emitting escape sequences into a dumb terminal or refusing to colour a perfectly capable one.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md`](../../instructions/terminal-contract-ssh-tmux-screen-and-the-clipboard.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `time`

| | |
|---|---|
| source | `src/miscutils/time.c` |
| ownership | this fork |
| config | `TIME` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Measures one command: wall clock, user and system CPU, peak RSS, and the exit status, in a form a script can read.

```
[-vpa] [-o FILE] PROG ARGS
Run PROG, display resource usage when it exits


-v	Verbose
-p	POSIX output format
-f FMT	Custom format
-o FILE	Write result to FILE
-a	Append (else overwrite)
```

**How it does it.** Forks with `wait4(2)` so the child's rusage comes back with the status, and times the wait with a monotonic clock rather than `gettimeofday`, so an NTP step cannot produce a negative duration.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Shell `time` writes to stderr in a human format and loses the child's rusage on some shells. A machine-readable measurement is what lets a benchmark be compared rather than eyeballed.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md`](../../instructions/applet-behavior-500-sh-500-more-checks-bashisms-gnu-extensions.md), [`docs/instructions/bench-times-a-command-n-times.md`](../../instructions/bench-times-a-command-n-times.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `tree`

| | |
|---|---|
| source | `src/miscutils/tree.c` |
| ownership | this fork |
| config | `TREE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh`, `tests/tree-hw.sh`, `tests/tree-modes.sh`, `tests/tree-proc-color.sh`, `tests/tree-scan.sh`, `tests/tree-trace.sh`, `tests/wg-proxy-wrap.sh` |
| in this build | yes |

**What it does.** Prints a directory tree with depth, pattern and size limits, in text or JSON.

```
[-adflJ] [-L DEPTH] [-I PAT] [--gitignore] [--noreport] [--format FMT] [DIR...]

tree --svc|--jail|--cgroup|--container|--net|--groups|--dev|--mounts [-a] [-L DEPTH] [-J]

tree --proc [--deleted] [-a] [-L DEPTH] [-J] [PID|PATTERN...]

tree --perms [--detail] [-L DEPTH] [-J] [PATH...]

tree --structs [stat|dirent|statvfs|tm] [-J]

tree --scan|--ports|--trace [-p SPEC] [-t MS] [-C N] [-BUra] [--proxy SPEC|--wg CONF] [-L DEPTH] [-J] [HOST|CIDR...]
List contents of directories in a tree-like format
-a		All files (including dotfiles); in --ports/--scan show all
-d		List directories only
-f		Print full path prefix for each file
-l		Follow symlinks to directories
-L DEPTH	Max display depth of the directory tree
-I PAT		Exclude entries matching PAT (|-separated globs)
--gitignore	Skip entries matched by .gitignore
--noreport	Omit the summary line
--color[=WHEN]	Colorize output: off|auto|always|rgb|16 (env: BB_COLOR)
--no-color	Disable colorized output
-J, -F json	Emit JSON tree
Non-filesystem trees (one mode at a time):
--svc		Enabled services: the process tree, with uid/gid/boundary
--jail		Security boundaries: namespaces, jails, Seatbelt, chroot
--cgroup	Cgroup v2 hierarchy and limits (launchd domains on macOS,
jails on FreeBSD)
--container	Container processes, their host rootfs and mounts
--net		Network devices grouped by class, with addresses
--groups	Permission groups from /etc/group and /etc/passwd, plus
each process's supplementary group set
--perms		Permission numbers and metadata per file, recursively
(octal, symbolic, uid:gid; --detail adds the decomposition)
--structs [NAME]	Field layout of struct stat|statvfs|dirent|tm
--detail	With --perms: type/bits/numeric/times/flags per entry
--caps		Linux capabilities per process (refuses where the OS
has none: FreeBSD jails, Darwin Seatbelt)
--dev		Hardware & storage device tree with OS drivers and addresses
(aliases: --devices, --hw)
--mounts	Mount tree with backing storage devices, drivers and addresses
(aliases: --mount, --mnt)
--scan [TARGET]	Scan subnet(s)/host(s) (or local subnets if omitted) for
live hosts (ARP + TCP probe) and open ports
(aliases: --hosts, --subnet)
--ports [TARGET] List local listening ports (with PID/process) when no
target is given, or scan open ports on TARGET(s)
(alias: --listen)
--trace HOST...	Traceroute path tree to HOST(s) showing hops, ECMP forks,
RTT and loss (aliases: --route, --path)
--proc [PAT...]	Process tree with open/held files, sockets & deleted files;
highlights running deleted executables in red
(aliases: --procfs, --fds, --lsof, --open-files)
--deleted	With --proc: only processes with deleted exe or deleted files
Scan options (for --scan and --ports):
-p SPEC		Ports: list/ranges (e.g. 22,80,443,8000-8020), 'top', 'all'
-t MS		Per-probe connect timeout in ms (default 300 subnet / 1000 host)
-C N		Max concurrent probes (default 128, max 512)
-B		Banner grab & service fingerprint on open ports
-U		Include UDP port probing
-r		Reverse DNS (PTR) lookup for discovered hosts
--proxy SPEC	Scan through SOCKS5 proxy (HOST:PORT or socks5://...; default $WG_PROXY)
--wg FILE	Auto-connect WireGuard .conf and scan through encrypted tunnel
```

**How it does it.** Walks depth-first with a bounded depth and an ignore set, keeping a single post-order pass so the totals are computed while printing rather than in a second walk.

Shared components: `json_write.h`, `gitignore.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** The shape of a tree is the cheapest orientation there is, and JSON output makes it a difference between two checkouts instead of a screenshot.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/discoveries/demangle-has-no-rust-v0-and-tree-scan-has-no-suite.md`](../../discoveries/demangle-has-no-rust-v0-and-tree-scan-has-no-suite.md), [`docs/discoveries/stale-sshd-listeners-on-0-0-0-0-with-random-ports-are-pi-s.md`](../../discoveries/stale-sshd-listeners-on-0-0-0-0-with-random-ports-are-pi-s.md), [`docs/gotchas/patch-series-has-two-path-eras.md`](../../gotchas/patch-series-has-two-path-eras.md), [`docs/gotchas/tests-are-untracked-and-prof-sym-is-the-zero-percent-file.md`](../../gotchas/tests-are-untracked-and-prof-sym-is-the-zero-percent-file.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `ts`

| | |
|---|---|
| source | `src/miscutils/ts.c` |
| ownership | this fork |
| config | `TS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Prefixes each line of stdin with an elapsed-time or wall-clock stamp.

```
[-is] [STRFTIME]
Pipe stdin to stdout, add timestamp to each line


-s	Time since start
-i	Time since previous line
```

**How it does it.** Reads line by line, stamps on read, and flushes per line so a piped child's timing is visible rather than batched at exit.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** It is the thirty-year-old answer to "which line was slow", and it still beats guessing from a log that has no times in it.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ttysize`

| | |
|---|---|
| source | `src/miscutils/ttysize.c` |
| ownership | stock busybox |
| config | `TTYSIZE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Print dimensions of stdin tty, or 80x24

```
[w] [h]
Print dimensions of stdin tty, or 80x24
```

**How it does it.** The implementation is `src/miscutils/ttysize.c` (65 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/lua-nofork-applets-in-process-58us-per-call.md`](../../architecture/lua-nofork-applets-in-process-58us-per-call.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `tun`

| | |
|---|---|
| source | `src/miscutils/bus_applet.c` |
| ownership | stock busybox |
| config | `BUS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** {info|tap|send|recv} [IFNAME] [OPTS]

```
{info|tap|send|recv} [IFNAME] [OPTS]
Portable TUN/TAP virtual packet bus (Linux tun, Darwin utun, BSD, Wintun)
```

**How it does it.** The implementation is `src/miscutils/bus_applet.c` (598 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `ubiattach`

| | |
|---|---|
| source | `src/miscutils/ubi_tools.c` |
| ownership | stock busybox |
| config | `UBIATTACH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Attach MTD device to UBI

```
-m MTD_NUM [-d UBI_NUM] [-O VID_HDR_OFF] UBI_CTRL_DEV
Attach MTD device to UBI


-m MTD_NUM	MTD device number to attach
-d UBI_NUM	UBI device number to assign
-O VID_HDR_OFF	VID header offset
```

**How it does it.** The implementation is `src/miscutils/ubi_tools.c` (361 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ubidetach`

| | |
|---|---|
| source | `src/miscutils/ubi_tools.c` |
| ownership | stock busybox |
| config | `UBIATTACH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Detach MTD device from UBI

```
-d UBI_NUM UBI_CTRL_DEV
Detach MTD device from UBI


-d UBI_NUM	UBI device number
```

**How it does it.** The implementation is `src/miscutils/ubi_tools.c` (361 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ubimkvol`

| | |
|---|---|
| source | `src/miscutils/ubi_tools.c` |
| ownership | stock busybox |
| config | `UBIATTACH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Create UBI volume

```
-N NAME [-s SIZE | -m] UBI_DEVICE
Create UBI volume


-a ALIGNMENT	Volume alignment (default 1)
-m		Set volume size to maximum available
-n VOLID	Volume ID. If not specified,
assigned automatically
-N NAME		Volume name
-s SIZE		Size in bytes
-t TYPE		Volume type (static|dynamic)
```

**How it does it.** The implementation is `src/miscutils/ubi_tools.c` (361 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ubirename`

| | |
|---|---|
| source | `src/miscutils/ubirename.c` |
| ownership | stock busybox |
| config | `UBIRENAME` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** UBI_DEVICE OLD_VOLNAME NEW_VOLNAME [OLD2 NEW2]...

```
UBI_DEVICE OLD_VOLNAME NEW_VOLNAME [OLD2 NEW2]...
Rename UBI volumes on UBI_DEVICE
```

**How it does it.** The implementation is `src/miscutils/ubirename.c` (97 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ubirmvol`

| | |
|---|---|
| source | `src/miscutils/ubi_tools.c` |
| ownership | stock busybox |
| config | `UBIATTACH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Remove UBI volume

```
-n VOLID | -N VOLNAME UBI_DEVICE
Remove UBI volume


-n VOLID	Volume ID
-N VOLNAME	Volume name
```

**How it does it.** The implementation is `src/miscutils/ubi_tools.c` (361 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ubirsvol`

| | |
|---|---|
| source | `src/miscutils/ubi_tools.c` |
| ownership | stock busybox |
| config | `UBIATTACH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Resize UBI volume

```
-n VOLID -s SIZE UBI_DEVICE
Resize UBI volume


-n VOLID	Volume ID
-s SIZE		Size in bytes
```

**How it does it.** The implementation is `src/miscutils/ubi_tools.c` (361 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `ubiupdatevol`

| | |
|---|---|
| source | `src/miscutils/ubi_tools.c` |
| ownership | stock busybox |
| config | `UBIATTACH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Update UBI volume

```
-t UBI_DEVICE | [-s SIZE] UBI_DEVICE IMG_FILE
Update UBI volume


-t	Truncate to zero size
-s SIZE	Size in bytes to resize to
```

**How it does it.** The implementation is `src/miscutils/ubi_tools.c` (361 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `unlz4`

| | |
|---|---|
| source | `src/miscutils/lz4_applet.c` |
| ownership | stock busybox |
| config | `LZ4` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)

```
[-dc] [FILE]
Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases)
-d	Decompress (default)
-c	Write to stdout (default)
Exit: 0 ok, 1 bad input, 2 usage
```

**How it does it.** The implementation is `src/miscutils/lz4_applet.c` (238 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/the-re-toolbelt-applets-and-how-to-verify-them.md`](../../instructions/the-re-toolbelt-applets-and-how-to-verify-them.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `unsnappy`

| | |
|---|---|
| source | `src/miscutils/snappy_applet.c` |
| ownership | stock busybox |
| config | `SNAPPY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress Snappy data (raw block or framed) to stdout

```
[-d] [FILE]
Decompress Snappy data (raw block or framed) to stdout
Exit: 0 ok, 1 bad input, 2 usage
```

**How it does it.** The implementation is `src/miscutils/snappy_applet.c` (207 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `volname`

| | |
|---|---|
| source | `src/miscutils/volname.c` |
| ownership | stock busybox |
| config | `VOLNAME` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh` |
| in this build | yes |

**What it does.** Show CD volume name of the DEVICE (default /dev/cdrom)

```
[DEVICE]
Show CD volume name of the DEVICE (default /dev/cdrom)
```

**How it does it.** The implementation is `src/miscutils/volname.c` (69 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `waitfor`

| | |
|---|---|
| source | `src/miscutils/waitfor.c` |
| ownership | this fork |
| config | `WAITFOR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0006-agent-ops-core.patch`, `0038-tier2-agent-applet-upgrades-and-zip.patch`, `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| in this build | yes |

**What it does.** Blocks until a condition holds — a file exists, a line appears in a log, a port answers — or a timeout expires, and says which.

```
[-T SECS] {--file PATH | --tcp HOST:PORT | --unix PATH | --http URL | --glob PAT | --exec CMD | --file-match PATH --literal STR}
Wait until a readiness condition holds, or the deadline expires
-f, --file PATH		Wait for PATH to exist
-t, --tcp HOST:PORT	Wait for a TCP connect to succeed
-u, --unix PATH		Wait for a unix socket to accept
-H, --http URL		Wait for an HTTP/HTTPS status (in-tree TLS)
-G, --glob PATTERN	Wait for a path matching PATTERN to exist
-x, --exec CMD		Wait until CMD exits 0
--file-match PATH	Wait for --literal STR to appear in PATH
--literal STR		Literal text to match in --file-match PATH
-e, --expect CODE	Expected HTTP status (default 200)
-T, --timeout SECS	Overall deadline (default 20)
-i, --interval MS	Initial poll interval (default 20)
-F, --format FMT	text (default) or json
Exit: 0 ready, 3 timeout/cancelled, 1 invalid input, 2 usage error
A TCP connect proves the port accepts connections, not that the
application behind it is ready.
```

**How it does it.** Polls the named condition with a fixed small interval under a deadline, so a caller gets one exit code instead of writing the retry loop again.

Shared components: `json_write.h`, `bb_tls.h`. Platform conditionals: `_WIN32` (1). JSON it emits declares schema 1.

**Why that is useful.** Every harness eventually needs "wait for readiness"; having it once, with an honest timeout, removes a class of flaky sleeps.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/gotchas/bb-busybox-exec-path-is-proc-self-exe-even-on-darwin.md`](../../gotchas/bb-busybox-exec-path-is-proc-self-exe-even-on-darwin.md), [`docs/gotchas/waitfor-exec-predicate-and-the-xmove-fd-double-redirect.md`](../../gotchas/waitfor-exec-predicate-and-the-xmove-fd-double-redirect.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `watchdog`

| | |
|---|---|
| source | `src/miscutils/watchdog.c` |
| ownership | stock busybox |
| config | `WATCHDOG` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Periodically write to watchdog device DEV

```
[-t N[ms]] [-T N[ms]] [-F] DEV
Periodically write to watchdog device DEV


-T N	Reboot after N seconds if not reset (default 60)
-t N	Reset every N seconds (default 30)
-F	Run in foreground
Use 500ms to specify period in milliseconds
```

**How it does it.** The implementation is `src/miscutils/watchdog.c` (165 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `why`

| | |
|---|---|
| source | `src/miscutils/why.c` |
| ownership | this fork |
| config | `WHY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0009-agent-ops-why.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/llm-support.sh` |
| in this build | yes |

**What it does.** Explains one error id or code: what it means, where it comes from, what to do.

```
[-C FILE] [-p FILE] APPLET...
Say whether APPLET is in this binary and which file decided that
-C, --config FILE	.config to read (default .config)
-p, --prune FILE	prune list to read (default prune/darwin-off.txt)
-F, --format FMT	text (default) or json
```

**How it does it.** Looks the id up in the tree's own error catalogue (`error_ids.h`) and prints the entry with its context and remediation.

Shared components: `json_write.h`. Platform conditionals: `__APPLE__/darwin` (2). JSON it emits declares schema 1.

**Why that is useful.** An error id that only exists in a log is a dead end; the catalogue makes the id carry its own explanation.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `wifi`

| | |
|---|---|
| source | `src/miscutils/wifi.c` |
| ownership | stock busybox |
| config | `WIFI` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/wifi.sh` |
| in this build | yes |

**What it does.** Debug a Wi-Fi association from both sides, on the host and on the air. `ap` enumerates BSSIDs from a capture; `detect` reads the same capture for deauth floods, ARP spoofing, a second DHCP server, an evil twin and open/WEP/TKIP/WPS/no-PMF networks; `doctor` checks the live link (lease, gateway, gateway MAC, DNS, reserved-name hijack, captive portal, MTU, latency); `frame` builds deauth/disassoc/probe/beacon bytes for a test or an injector; `link` prints the live link with the reason and Apple80211 selector return code for every field it cannot read; `selftest` sweeps Apple80211Get selectors 1..32 so private-API numbers are discovered rather than guessed; `watch -M SEC` samples the link and calls a BSSID change a roam, reporting min/mean/max RSSI and weak-sample counts; `survey -r PCAP` aggregates the beacons by channel (APs, best dBm, beacon count, SSIDs, the 2.4/5/6 GHz split) and flags APs off the 1/6/11 plan; `diagnose` runs media, association, address, lease, gateway ARP, DNS and portal in dependency order and prints one verdict; `scan` asks the private Apple80211Scan for a live BSS list and reports the refusal code when the build or a sandbox declines; `monitor -w CAP` prints the privilege/bpf/media/apple80211/monitor-mode ladder that says whether this host can capture 802.11 at all, and captures to CAP only when every rung is present; `cf` reports which Darwin framework symbols this build can see.

```
[-J] ap|detect -r PCAP | doctor [-i IF] | frame KIND [OPTS] |
link [-i IF] | selftest [-i IF] | watch -M SEC [-T MS] | cf |
survey -r PCAP | diagnose [-i IF] | scan [-i IF] | monitor -w CAP [-M SEC]
Access-point facts, link-layer detection and AP health
ap -r PCAP	Every BSSID a beacon or probe response reveals:
SSID, channel, RSN/WPA, ciphers, PMF, WPS, vendor, signal
detect -r PCAP	Deauth/disassoc floods, ARP spoofing, a second DHCP
server, an evil twin, open/WEP/TKIP/no-PMF networks
doctor		Lease, gateway, DNS, captive portal, MTU and latency of
the association this host is on
frame KIND	Build an 802.11 frame as hex: deauth, disassoc,
probe, beacon
link		The live link: media, association, SSID, BSSID, channel,
RSSI, noise, SNR, rate, IPv4, gateway, DNS -- with the
reason and selector return code for every field it cannot read
selftest	Which Apple80211Get selectors answer on this macOS build
(private numbers move between releases: this finds them)
watch -M SEC	Sample the link for SEC seconds; a BSSID change is a roam,
then min/mean/max RSSI and how many samples were below -75 dBm
survey -r PCAP	Channel plan: BSSIDs and best signal per channel, the
2.4/5/6 GHz split, and which APs sit off the 1/6/11 plan
diagnose	The checks in dependency order (media, association,
address, gateway, DNS, portal) and one verdict
scan		Live BSS list from Apple80211Scan, if this macOS has it
monitor -w CAP	Can this host capture 802.11?  Prints the privilege/bpf/media/
framework/monitor-mode ladder; with every rung present it
captures to CAP for -M seconds (needs root and a monitor-mode radio)
cf		Which Darwin framework symbols this build can see
-r,--read FILE	Capture to read (pcap: DLT 105, 127 or 1)
-i,--iface IF	Interface for doctor, and for frame --inject
-J,--json	JSON (schema 1 for captures, schema 2 for link/watch)
-M,--watch SEC	Seconds to sample (watch), or to capture (monitor)
-w,--write FILE	Capture file for monitor
-T,--interval MS	Milliseconds between samples (watch)
-q,--quiet	Only the findings, no table
-g,--gateway IP	Gateway address, for ARP-change detection
--bssid MAC	Target BSSID for frame
--sta MAC	Target station for frame
--reason N	Deauth reason code (default 7)
--ssid NAME	SSID for beacon
--channel N	Channel for beacon
--inject	Send the frame on -i (needs root and a monitor iface)
-F,--format FMT	text (default) or json
Exit: 0 nothing wrong, 1 a finding, 2 usage error
```

**How it does it.** A small pcap reader (both byte orders, µs and ns, DLT 105/127/1) feeds an 802.11 parser with strict length checks per IE: RSN (id 48) is decoded into group/pairwise ciphers and AKM suites (PSK, 802.1X, SAE) plus the PMF capability bits, the WPA/WPS vendor IE by OUI and type, DS parameter for the channel, radiotap for dBm. `detect` keeps per-BSSID deauth counters, an ARP IP→MAC map (a second MAC for an address is a spoofer), the DHCP server identifiers from BOOTREPLY option 54 (more than one is a rogue server), and an SSID→BSSID map for twins. `doctor` reads the lease file, the default route ([/proc/net/route] or a Darwin PF_ROUTE dump), the ARP table, `/etc/resolv.conf`, then does a real DNS query, a reserved-name query, an HTTP 204 canary and TCP handshakes; every probe is bounded by a timeout and an unanswered probe is UNKNOWN, never OK. On Darwin the live half is layered: `SIOCGIFMEDIA` for media and up/down, the SystemConfiguration dynamic store (`State:/Network/Interface/<if>/AirPort`, CFData SSID/BSSID, CFNumber channel) for the association, and Apple80211's generic `Get(handle, selector, buf, len)` for RSSI/noise/rate/power -- all three reached through dlopen()'d, symbol-probed frameworks, so a missing symbol is one more UNKNOWN with its return code. `watch` polls `link` and records BSSID changes.

Shared components: `json_write.h`, `darwin_lazy.h`. Platform conditionals: `_WIN32` (2), `__linux__` (13), `__APPLE__/darwin` (46), `__FreeBSD__` (8). JSON it emits declares schema 1, 2.

**Why that is useful.** A Wi-Fi problem is almost never the radio: it is a lease with no router, a DNS server that answers everything (a portal), an MTU that swallows large packets, a second DHCP server, or a twin BSSID with weaker security. Those are L2/L3 facts, and they can be read from a capture and from the files the kernel already keeps — which means the tool works on a laptop with no monitor mode, no root and no vendor utilities, and the parts that do need privileges say so instead of guessing.

**How it fails.** Exit codes the source returns: `0`, `1`, `24`, `26`, `5`, `6`. Capture files are pcap only (DLT 105, 127 or 1): a pcapng needs `tcpdump -r`/`-w` first. Live radio facts come from the driver: on Linux from `/proc/net/wireless`, on Darwin from the private Apple80211 framework, whose selectors are probed per build and whose per-field getters no longer exist (only the generic Get/Set selector API remains). An idle radio reports SSID as one 0x00 byte and BSSID as 02:00:00:00:00:00; both are placeholders and print as UNKNOWN/--:--. A failed Apple80211Get leaves its length untouched, so a refused field is reported with its rc and no length. `--inject` needs root and a monitor interface on Linux; elsewhere the frame is printed for another tool to send. `wifi link` on Linux was compiled but not exercised on a Linux host in this tree's test suite. Monitor mode on Darwin has no BSD interface at all: enabling it needs a private Apple80211Set selector (whose named helpers SetMonitorMode/Sniff/SetChannel/VirtualInterfaceCreate are absent on macOS 27) plus root for /dev/bpf*, which is why `wifi monitor` reports the ladder instead of assuming. `wifi scan` needs Apple80211Scan, which is resolved as an optional symbol (never in a required set) and is absent or refused on many installs: the verb then says so with the return code rather than printing an empty list, and `wifi ap -r CAP` on a capture remains the way to inventory the air.

**Where it fits.** Notes that use it as a command: [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/architecture/darwin-frameworks-are-dlopened-and-probed-never-linked.md`](../../architecture/darwin-frameworks-are-dlopened-and-probed-never-linked.md), [`docs/architecture/debugging-a-wi-fi-association-from-the-files-the-kernel-already.md`](../../architecture/debugging-a-wi-fi-association-from-the-files-the-kernel-already.md), [`docs/architecture/wifi-link-selftest-and-watch-on-darwin-with-no-airport.md`](../../architecture/wifi-link-selftest-and-watch-on-darwin-with-no-airport.md), [`docs/architecture/wifi-survey-diagnose-and-live-scan-on-darwin.md`](../../architecture/wifi-survey-diagnose-and-live-scan-on-darwin.md), [`docs/discoveries/darwin-monitor-mode-is-private-only-measured.md`](../../discoveries/darwin-monitor-mode-is-private-only-measured.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `xml`

| | |
|---|---|
| source | `src/miscutils/xml_applet.c` |
| ownership | this fork |
| config | `XML` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0153-refuse-non-regular-inputs.patch` |
| tests | `tests/cov-data-formats.sh` |
| in this build | yes |

**What it does.** Query, convert and edit XML, with namespaces and attributes addressable.

```
[-f FILE] [--html] [-s SELECTOR] [--attr NAME] [--text] [-c] [-F FMT]
Query XML or HTML documents with CSS selectors or XPath-lite


-f FILE		Read FILE (default: stdin)
--html		Forgiving HTML5 mode (void tags, case-insensitive tags)
-s, --select Q	CSS selector ('tag#id.cls[k=v] child > direct') or XPath ('//tag[@k=v]')
--attr NAME	Print value of attribute NAME from matched elements
--text		Print inner text of matched elements
-c		Validate / parse only
-F, --format FMT	text (default) or json
Exit: 0 match/ok, 1 no match/error, 2 usage
```

**How it does it.** A streaming parser builds the shared value model with attributes as members; serialisation preserves the document's declared encoding.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** XML still owns enterprise and Java configuration, and the byte-preserving write is what makes scripted edits safe there.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/bb-applet-gives-lua-every-tool-in-the-binary.md`](../../architecture/bb-applet-gives-lua-every-tool-in-the-binary.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/json.md`](../../reference/components/json.md), [`docs/reference/families/coreutils.md`](../../reference/families/coreutils.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `yq`

| | |
|---|---|
| source | `src/miscutils/yq_applet.c` |
| ownership | this fork |
| config | `YQ` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0070-llm-tools-wave-b-jq-yq-ninja.patch`, `0080-llm-applets-deep-parity.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0153-refuse-non-regular-inputs.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** A yq-compatible path query and edit tool for YAML and JSON.

```
[-rcnesij] [-p yaml|json|toml|csv|tsv] [-o yaml|json|toml|csv|tsv|props] [eval|eval-all] FILTER [FILE...]
Query and transform YAML/JSON/TOML/CSV/TSV documents with jq expressions


-r		Raw string output
-c		Compact JSON output
-j, -o json	Output JSON
-o FMT		Output format: yaml, json, toml, csv, tsv, props
-p FMT		Input format: yaml, json, toml, csv, tsv
-i		Edit first file in place (preserves comments for simple leaf edits)
-s		Slurp all documents into an array
-n		Null input
-e		Exit status 1 if result is false/null
```

**How it does it.** Shares the value model and the path evaluator with `json`, with YAML-specific scalar handling.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** It means a script that used yq keeps working inside this binary, with no Python or Go runtime to carry.

**How it fails.** Exit codes the source returns: `0`, `1`, `3`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/json.md`](../../reference/components/json.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md), [`docs/reference/concepts/harness-integration.md`](../../reference/concepts/harness-integration.md). Links the same components as `asn1`, `ast`, `ast-grep`.

## `zdiff`

| | |
|---|---|
| source | `src/miscutils/ztools.c` |
| ownership | this fork |
| config | `ZTOOLS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| in this build | yes |

**What it does.** Compare possibly compressed files

```
[DIFF_OPTIONS] FILE1 FILE2
Compare possibly compressed files
```

**How it does it.** The implementation is `src/miscutils/ztools.c` (176 lines); it reaches the operating system through fork(2), pipe(2), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `zgrep`

| | |
|---|---|
| source | `src/miscutils/ztools.c` |
| ownership | this fork |
| config | `ZTOOLS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| in this build | yes |

**What it does.** Search possibly compressed files for PATTERN

```
[OPTIONS] PATTERN [FILE...]
Search possibly compressed files for PATTERN
```

**How it does it.** The implementation is `src/miscutils/ztools.c` (176 lines); it reaches the operating system through fork(2), pipe(2), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).

## `zless`

| | |
|---|---|
| source | `src/miscutils/ztools.c` |
| ownership | this fork |
| config | `ZTOOLS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0126-win32-single-binary-support.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| in this build | yes |

**What it does.** View possibly compressed files with less

```
[FILE...]
View possibly compressed files with less
```

**How it does it.** The implementation is `src/miscutils/ztools.c` (176 lines); it reaches the operating system through fork(2), pipe(2), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/miscutils.md`](../../reference/families/miscutils.md).
