---
title: "archival — archives and packages"
kind: "architecture"
summary: "Archives are the most common delivery vehicle for an attack and the most common way to move an artefact, so extraction is the place where a path can escape the destination."
tags: [archival, applets, reference]
---


# archival — archives and packages

**Why the family exists.** Archives are the most common delivery vehicle for an attack and the most common way to move an artefact, so extraction is the place where a path can escape the destination.

**How they are built.** Streaming readers with member-path validation against the destination root: a `../` member, an absolute member or a symlink chain that leaves the tree is refused at extraction, not discovered later.

`29` applet name(s) below, `10` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`ar`](#ar) — x|p|t"IF_FEATURE_AR_CREATE("|r")" [-ov] ARCHIVE [FILE]...
- [`bunzip2`](#bunzip2) — Decompress FILEs (or stdin)
- [`bzcat`](#bzcat) — Decompress to stdout
- [`bzip2`](#bzip2) — Compress FILEs (or stdin) with bzip2 algorithm
- [`cpio`](#cpio) — Extract (-i) or list (-t) files from a cpio archive on stdin
- [`dpkg`](#dpkg) — IF_LONG_OPTS("-i|P|r|--unpack|--configure [--force-OPT]")IF_NOT_LONG_OPTS("-i|P|r|u|C [-F OPT]")" PACKAGE | -x
- [`dpkg-deb`](#dpkg-deb) — Perform actions on Debian packages (.deb)
- [`gunzip`](#gunzip) — Decompress FILEs (or stdin)
- [`gzcat`](#gzcat) — Decompress to stdout
- [`gzip`](#gzip) — Compress FILEs (or stdin)
- [`lzcat`](#lzcat) — Decompress to stdout
- [`lzma`](#lzma) — Decompress FILEs (or stdin)
- [`lzop`](#lzop) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`lzopcat`](#lzopcat) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`rpm`](#rpm) — Manipulate RPM packages
- [`rpm2cpio`](#rpm2cpio) — PACKAGE.rpm
- [`tar`](#tar) — Busybox `tar`, patched here: create/extract/list with the fork's archive-safety checks.
- [`uncompress`](#uncompress) — Decompress FILEs (or stdin)
- [`unlzma`](#unlzma) — Decompress FILEs (or stdin)
- [`unlzop`](#unlzop) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`unxz`](#unxz) — Decompress FILEs (or stdin)
- [`unzip`](#unzip) — Busybox `unzip`, patched here: extract and list ZIP archives.
- [`unzstd`](#unzstd) — Decompress Zstandard (.zst) files
- [`xz`](#xz) — Decompress FILEs (or stdin)
- [`xzcat`](#xzcat) — Decompress to stdout
- [`zcat`](#zcat) — Decompress to stdout
- [`zip`](#zip) — Create a ZIP archive
- [`zstd`](#zstd) — `zstd`/`unzstd`/`zstdcat`: compress and decompress with levels, streaming, and a size bound.
- [`zstdcat`](#zstdcat) — Decompress Zstandard (.zst) files to standard output

## `ar`

| | |
|---|---|
| source | `src/archival/ar.c` |
| ownership | stock busybox |
| config | `AR` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** x|p|t"IF_FEATURE_AR_CREATE("|r")" [-ov] ARCHIVE [FILE]...

```
x|p|t"IF_FEATURE_AR_CREATE("|r")" [-ov] ARCHIVE [FILE]...
Extract or list FILEs from an ar archive"IF_FEATURE_AR_CREATE(", or create it")
x	Extract
p	Extract to stdout
t	List
IF_FEATURE_AR_CREATE(

r	Create
)

-o	Restore mtime
-v	Verbose
```

**How it does it.** The implementation is `src/archival/ar.c` (332 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/gotchas/a-copied-build-dir-still-builds-the-original.md`](../../gotchas/a-copied-build-dir-still-builds-the-original.md).

## `bunzip2`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
[-cfk] [FILE]...
Decompress FILEs (or stdin)


-c	Write to stdout
-f	Force
-k	Keep input files
-t	Test integrity
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `bzcat`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress to stdout

```
[FILE]...
Decompress to stdout
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `bzip2`

| | |
|---|---|
| source | `src/archival/bzip2.c` |
| ownership | stock busybox |
| config | `BZIP2` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Compress FILEs (or stdin) with bzip2 algorithm

```
[-cfk" IF_FEATURE_BZIP2_DECOMPRESS("dt") "123456789] [FILE]...
Compress FILEs (or stdin) with bzip2 algorithm


-1..9	Compression level
IF_FEATURE_BZIP2_DECOMPRESS(

-d	Decompress
)

-c	Write to stdout
-f	Force
-k	Keep input files
IF_FEATURE_BZIP2_DECOMPRESS(

-t	Test integrity
)
```

**How it does it.** The implementation is `src/archival/bzip2.c` (247 lines); it reaches the operating system through mmap(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md`](../../gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `cpio`

| | |
|---|---|
| source | `src/archival/cpio.c` |
| ownership | this fork |
| config | `CPIO` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh`, `tests/security-boundaries.sh` |
| in this build | yes |

**What it does.** Extract (-i) or list (-t) files from a cpio archive on stdin

```
[-dmvu] [-F FILE] [-R USER[:GRP]]" IF_FEATURE_CPIO_O(" [-H newc]")
 [-ti"IF_FEATURE_CPIO_O("o")"]" IF_FEATURE_CPIO_P(" [-p DIR]")
 [EXTR_FILE]...
Extract (-i) or list (-t) files from a cpio archive on stdin
IF_FEATURE_CPIO_O(", or
take file list from stdin and create an archive (-o)
IF_FEATURE_CPIO_P(" or copy files (-p)")
)



Main operation mode:
-t	List
-i	Extract EXTR_FILEs (or all)
IF_FEATURE_CPIO_O(

-o	Create (requires -H newc)
)
IF_FEATURE_CPIO_P(

-p DIR	Copy files to DIR
)

Options:
IF_FEATURE_CPIO_O(

-H newc	Archive format
)

-d	Make leading directories
-m	Restore mtime
-v	Verbose
-u	Overwrite
-F FILE	Input (-t,-i,-p) or output (-o) file
-R USER[:GRP]	Set owner of created files
-L	Dereference symlinks
-0	NUL terminated input
IF_FEATURE_CPIO_IGNORE_DEVNO(

--ignore-devno
)
IF_FEATURE_CPIO_RENUMBER_INODES(

--renumber-inodes
)
```

**How it does it.** The implementation is `src/archival/cpio.c` (612 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md`](../../gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md), [`docs/instructions/security-adversarial-suite-is-the-boundary-gate.md`](../../instructions/security-adversarial-suite-is-the-boundary-gate.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `dpkg`

| | |
|---|---|
| source | `src/archival/dpkg.c` |
| ownership | this fork |
| config | `DPKG` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0107-fix-dpkg-hash-and-nmeter-argv.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-archival-dpkg.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** IF_LONG_OPTS("-i|P|r|--unpack|--configure [--force-OPT]")IF_NOT_LONG_OPTS("-i|P|r|u|C [-F OPT]")" PACKAGE | -x|X PACKAGE DIR | -l [PATTERN]

```
IF_LONG_OPTS("-i|P|r|--unpack|--configure [--force-OPT]")IF_NOT_LONG_OPTS("-i|P|r|u|C [-F OPT]")" PACKAGE | -x|X PACKAGE DIR | -l [PATTERN]
Manage Debian packages

IF_LONG_OPTS(

-i,--install	Install PACKAGE.deb
-P,--purge	Purge all files of PACKAGE
-r,--remove	Remove all but configuration files of PACKAGE
--unpack	Unpack PACKAGE.deb relative to /, don't configure
--configure	Configure unpacked PACKAGE
-x,--extract	Extract PACKAGE.deb files into DIR
-X,--vextract	Verbose extract of PACKAGE.deb files into DIR
--force-depends	Ignore dependency problems
--force-confnew	Overwrite existing config files when installing
--force-confold	Keep old config files when installing
-l,--list	List installed packages
)
IF_NOT_LONG_OPTS(

-i		Install PACKAGE.deb
-P		Purge all files of PACKAGE
-r		Remove all but configuration files of PACKAGE
-u		Unpack PACKAGE.deb relative to /, don't configure
-C		Configure unpacked PACKAGE
-x		Extract PACKAGE.deb files into DIR
-X		Verbose extract of PACKAGE.deb files into DIR
-F depends	Ignore dependency problems
-F confnew	Overwrite existing config files when installing
-F confold	Keep old config files when installing
-l		List installed packages
)
```

**How it does it.** The implementation is `src/archival/dpkg.c` (2041 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md`](../../gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md), [`docs/instructions/security-adversarial-suite-is-the-boundary-gate.md`](../../instructions/security-adversarial-suite-is-the-boundary-gate.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `dpkg-deb`

| | |
|---|---|
| source | `src/archival/dpkg_deb.c` |
| ownership | stock busybox |
| config | `DPKG_DEB` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Perform actions on Debian packages (.deb)

```
[-cefxX] FILE [DIR]
Perform actions on Debian packages (.deb)


-c	List files
-f	Print control fields
-e	Extract control files to DIR (default: ./DEBIAN)
-x	Extract files to DIR (no default)
-X	Verbose extract
```

**How it does it.** The implementation is `src/archival/dpkg_deb.c` (134 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/instructions/coverage-runs-measured-with-xcrun-and-gated-by-scripts-coverage.md`](../../instructions/coverage-runs-measured-with-xcrun-and-gated-by-scripts-coverage.md), [`docs/instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md`](../../instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `gunzip`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
[-cfkt] [FILE]...
Decompress FILEs (or stdin)


-c	Write to stdout
-f	Force
-k	Keep input files
-t	Test integrity
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/gunzip-bit-buffer-batching-needs-a-64-bit-accumulator-first.md`](../../decisions/gunzip-bit-buffer-batching-needs-a-64-bit-accumulator-first.md), [`docs/decisions/gunzip-costs-3-4x-native-in-cpu-and-the-refill-copy-and.md`](../../decisions/gunzip-costs-3-4x-native-in-cpu-and-the-refill-copy-and.md), [`docs/decisions/gunzip-decode-is-86-percent-of-its-cpu-and-the-64-bit-port.md`](../../decisions/gunzip-decode-is-86-percent-of-its-cpu-and-the-64-bit-port.md), [`docs/decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md`](../../decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md), [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md).

## `gzcat`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress to stdout

```
[FILE]...
Decompress to stdout
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `gzip`

| | |
|---|---|
| source | `src/archival/gzip.c` |
| ownership | stock busybox |
| config | `GZIP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Compress FILEs (or stdin)

```
[-cfk" IF_FEATURE_GZIP_DECOMPRESS("dtl") IF_FEATURE_GZIP_LEVELS("123456789") "] [FILE]...
Compress FILEs (or stdin)

IF_FEATURE_GZIP_LEVELS(

-1..9	Compression level
)
IF_FEATURE_GZIP_DECOMPRESS(

-d	Decompress
)

-c	Write to stdout
-f	Force
-k	Keep input files
IF_FEATURE_GZIP_DECOMPRESS(

-t	Test integrity
)
```

**How it does it.** The implementation is `src/archival/gzip.c` (2354 lines); it reaches the operating system through CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md`](../../discoveries/the-applet-sweep-found-cmp-base64-sed-and-wc-as-the-remaining.md), [`docs/gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md`](../../gotchas/absolute-system-paths-resolve-to-the-packaged-busybox-so-native.md), [`docs/gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md`](../../gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md), [`docs/instructions/crc32-on-arm64-is-eight-bytes-per-instruction-and-the-gzip-gap.md`](../../instructions/crc32-on-arm64-is-eight-bytes-per-instruction-and-the-gzip-gap.md), [`docs/instructions/gzip-gunzip-both-copied-stored-bytes-one-at-a-time.md`](../../instructions/gzip-gunzip-both-copied-stored-bytes-one-at-a-time.md), [`docs/instructions/gzip-l-lists-sizes-from-the-trailer-instead-of-decompressing.md`](../../instructions/gzip-l-lists-sizes-from-the-trailer-instead-of-decompressing.md).

## `lzcat`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Decompress to stdout

```
[FILE]...
Decompress to stdout
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `lzma`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
-d [-cfk] [FILE]...
Decompress FILEs (or stdin)


-d	Decompress
-c	Write to stdout
-f	Force
-k	Keep input files
-t	Test integrity
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/four-applet-quirks-found-by-applet-behavior-250.md`](../../gotchas/four-applet-quirks-found-by-applet-behavior-250.md), [`docs/gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md`](../../gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `lzop`

| | |
|---|---|
| source | `src/archival/lzop.c` |
| ownership | stock busybox |
| config | `LZOP` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-cfUvd123456789CF] [FILE]...
	-1..9	Compression level
-d	Decompress
-c	Write to stdout
-f	Force
-U	Delete input files
```

**How it does it.** The implementation is `src/archival/lzop.c` (1156 lines); it reaches the operating system through CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `14`, `15`, `16`, `2`, `3`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `lzopcat`

| | |
|---|---|
| source | `src/archival/lzop.c` |
| ownership | stock busybox |
| config | `LZOP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-vF] [FILE]...
	-v	Verbose
-F	Don't verify checksum
```

**How it does it.** The implementation is `src/archival/lzop.c` (1156 lines); it reaches the operating system through CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `14`, `15`, `16`, `2`, `3`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `rpm`

| | |
|---|---|
| source | `src/archival/rpm.c` |
| ownership | this fork |
| config | `RPM` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0001-fix-aarch64-build-rpm-pagesize.patch` |
| tests | `tests/cov-crypto-archives.sh`, `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Manipulate RPM packages

```
-i PACKAGE.rpm; rpm -qp[ildc] PACKAGE.rpm
Manipulate RPM packages


Commands:
-i	Install package
-qp	Query package
-qpi	Show information
-qpl	List contents
-qpd	List documents
-qpc	List config files
```

**How it does it.** The implementation is `src/archival/rpm.c` (620 lines); it reaches the operating system through mmap(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `rpm2cpio`

| | |
|---|---|
| source | `src/archival/rpm.c` |
| ownership | this fork |
| config | `RPM` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0001-fix-aarch64-build-rpm-pagesize.patch` |
| tests | `tests/cov-crypto-archives.sh`, `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** PACKAGE.rpm

```
PACKAGE.rpm
Output a cpio archive of the rpm file
```

**How it does it.** The implementation is `src/archival/rpm.c` (620 lines); it reaches the operating system through mmap(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md`](../../gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `tar`

| | |
|---|---|
| source | `src/archival/tar.c` |
| ownership | this fork |
| config | `TAR` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch` |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-gap-fill.sh` |
| in this build | yes |

**What it does.** Busybox `tar`, patched here: create/extract/list with the fork's archive-safety checks.

```
IF_FEATURE_TAR_CREATE("c|") "x|t [-
IF_FEATURE_SEAMLESS_Z("Z")
IF_FEATURE_SEAMLESS_GZ("z")
IF_FEATURE_SEAMLESS_XZ("J")
IF_FEATURE_SEAMLESS_BZ2("j")
a
IF_FEATURE_TAR_CREATE("h")
IF_FEATURE_TAR_NOPRESERVE_TIME("m")
vokO] 
[-f TARFILE] [-C DIR] 
IF_FEATURE_TAR_FROM("[-T FILE] [-X FILE] "IF_FEATURE_TAR_LONG_OPTIONS("[LONGOPT]... "))
[FILE]...
IF_FEATURE_TAR_CREATE("Create, extract, ")
IF_NOT_FEATURE_TAR_CREATE("Extract ")
or list files from a tar file
IF_FEATURE_TAR_CREATE(

c	Create
)

x	Extract
t	List
-f FILE	Name of TARFILE ('-' for stdin/out)
-C DIR	Change to DIR before operation
-v	Verbose
-O	Extract to stdout
IF_FEATURE_TAR_NOPRESERVE_TIME(

-m	Don't restore mtime
)

-o	Don't restore user:group
```

**How it does it.** Streaming archive reader/writer; extraction validates member paths against the destination so a `../` member cannot escape it.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Archives are the most common delivery vehicle for an attack; path validation at extraction is the only point where it can be enforced reliably.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md`](../../discoveries/leak-audit-four-fixes-in-this-tree-and-the-upstream-exit-time.md), [`docs/discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md`](../../discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md), [`docs/gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md`](../../gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md).

## `uncompress`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
[-cf] [FILE]...
Decompress FILEs (or stdin)


-c	Write to stdout
-f	Overwrite
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `unlzma`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
[-cfk] [FILE]...
Decompress FILEs (or stdin)


-c	Write to stdout
-f	Force
-k	Keep input files
-t	Test integrity
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `unlzop`

| | |
|---|---|
| source | `src/archival/lzop.c` |
| ownership | stock busybox |
| config | `LZOP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

```
[-cfUvF] [FILE]...
	-c	Write to stdout
-f	Force
-U	Delete input files
```

**How it does it.** The implementation is `src/archival/lzop.c` (1156 lines); it reaches the operating system through CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `14`, `15`, `16`, `2`, `3`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `unxz`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
[-cfk] [FILE]...
Decompress FILEs (or stdin)


-c	Write to stdout
-f	Force
-k	Keep input files
-t	Test integrity
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `unzip`

| | |
|---|---|
| source | `src/archival/unzip.c` |
| ownership | this fork |
| config | `UNZIP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-gap-fill.sh`, `tests/cov-sweep.sh`, `tests/security-boundaries.sh` |
| in this build | yes |

**What it does.** Busybox `unzip`, patched here: extract and list ZIP archives.

```
[-lnojpqK] FILE[.zip] [FILE]... [-x FILE]... [-d DIR]
Extract FILEs from ZIP archive


-l	List contents (with -q for short form)
-n	Never overwrite files (default: ask)
-o	Overwrite
-j	Do not restore paths
-p	Write to stdout
-t	Test
-q	Quiet
-K	Do not clear SUID bit
-x FILE	Exclude FILEs
-d DIR	Extract into DIR
```

**How it does it.** Central-directory parse, then streaming decompression per member with the same path validation as `tar`.

Shared components: only `libbb.h`. Platform conditionals: `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** The same escape risk exists in ZIP, and the same rule applies.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/contract-separates-shipped-shapes-from-proposals.md`](../../architecture/contract-separates-shipped-shapes-from-proposals.md), [`docs/decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md`](../../decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md), [`docs/discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md`](../../discoveries/what-agent-written-shell-hits-in-this-binary-no-brace-expansion.md), [`docs/gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md`](../../gotchas/cpio-restored-setuid-from-an-archive-when-unzip-stripped-it.md).

## `unzstd`

| | |
|---|---|
| source | `src/archival/zstd_applet.c` |
| ownership | this fork |
| config | `ZSTD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress Zstandard (.zst) files

```
[-cfkq] [-o OUT] [--rm] [FILE...]
Decompress Zstandard (.zst) files
```

**How it does it.** The implementation is `src/archival/zstd_applet.c` (417 lines); it reaches the operating system through Zstandard.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `xz`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/applet-behavior-500.sh`, `tests/cov-agent-utils.sh`, `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh`, `tests/cov-sweep.sh` |
| in this build | yes |

**What it does.** Decompress FILEs (or stdin)

```
-d [-cfk] [FILE]...
Decompress FILEs (or stdin)


-d	Decompress
-c	Write to stdout
-f	Force
-k	Keep input files
-t	Test integrity
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/four-applet-quirks-found-by-applet-behavior-250.md`](../../gotchas/four-applet-quirks-found-by-applet-behavior-250.md), [`docs/gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md`](../../gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `xzcat`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress to stdout

```
[FILE]...
Decompress to stdout
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `zcat`

| | |
|---|---|
| source | `src/archival/bbunzip.c` |
| ownership | stock busybox |
| config | `UNCOMPRESS` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress to stdout

```
[FILE]...
Decompress to stdout
```

**How it does it.** The implementation is `src/archival/bbunzip.c` (679 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md`](../../decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md), [`docs/instructions/gzip-gunzip-both-copied-stored-bytes-one-at-a-time.md`](../../instructions/gzip-gunzip-both-copied-stored-bytes-one-at-a-time.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `zip`

| | |
|---|---|
| source | `src/archival/zip.c` |
| ownership | this fork |
| config | `ZIP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0038-tier2-agent-applet-upgrades-and-zip.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Create a ZIP archive

```
[-rqj0-9] ARCHIVE.zip FILE...
Create a ZIP archive
-r	Recurse into directories
-q	Quiet mode
-j	Junk (do not record) directory names
-0	Store only (no compression)
-1..-9	Deflate compression (default)
```

**How it does it.** The implementation is `src/archival/zip.c` (461 lines); it reaches the operating system through readdir(3), CRC-32.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md`](../../decisions/the-64-bit-inflate-port-is-correct-and-slower-so-the-fills-were.md), [`docs/instructions/crc32-on-arm64-is-eight-bytes-per-instruction-and-the-gzip-gap.md`](../../instructions/crc32-on-arm64-is-eight-bytes-per-instruction-and-the-gzip-gap.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `zstd`

| | |
|---|---|
| source | `src/archival/zstd_applet.c` |
| ownership | this fork |
| config | `ZSTD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch` |
| tests | `tests/cov-archival-coreutils.sh`, `tests/cov-crypto-archives.sh` |
| in this build | yes |

**What it does.** `zstd`/`unzstd`/`zstdcat`: compress and decompress with levels, streaming, and a size bound.

```
[-dcfkq] [-1..-19] [-o OUT] [--rm] [FILE...]
Compress or decompress Zstandard (.zst) streams


-d, --decompress	Decompress
-c, --stdout		Write to standard output
-f, --force		Overwrite output file
-k, --keep		Keep input file (default)
--rm			Remove input file after success
-o FILE			Output path
-q, --quiet		Suppress non-error messages
-1..-19			Compression level (default 3)
```

**How it does it.** Uses the vendored Zstandard library directly, with a dictionary-free frame and a streaming API that never buffers a whole file.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Artefacts in triage are often compressed; a decompressor inside the binary keeps an offline box self-sufficient.

**How it fails.** Exit codes the source returns: `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md`](../../discoveries/package-extraction-rpm2cpio-cpio-dpkg-deb-and-no-ar.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).

## `zstdcat`

| | |
|---|---|
| source | `src/archival/zstd_applet.c` |
| ownership | this fork |
| config | `ZSTD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0040-tier4-embedded-lua-sqlite-zstd-and-caps.patch`, `0042-tier-a-run-ctl-brief-job-tar-zstd-peek.patch` |
| tests | `tests/cov-archival-coreutils.sh` |
| in this build | yes |

**What it does.** Decompress Zstandard (.zst) files to standard output

```
[FILE...]
Decompress Zstandard (.zst) files to standard output
```

**How it does it.** The implementation is `src/archival/zstd_applet.c` (417 lines); it reaches the operating system through Zstandard.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/vendor.md`](../../reference/components/vendor.md), [`docs/reference/families/archival.md`](../../reference/families/archival.md).
