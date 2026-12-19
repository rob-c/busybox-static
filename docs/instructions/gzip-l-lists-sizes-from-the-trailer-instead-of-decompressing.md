---
title: "gzip -l lists sizes from the trailer instead of decompressing"
kind: "instruction"
summary: "gzip/gunzip -l reads the 4-byte ISIZE trailer field and prints the gzip table (sizes, ratio, name, totals); listed sizes are asserted against the real decompressed length, and the suite takes its binary as $1, not $BB."
tags: [gzip, gunzip, list, trailer, feature, tests]
created: "2026-12-12T21:40:56.360Z"
updated: "2026-12-12T21:40:56.360Z"
---
`gzip -l` / `gunzip -l` were missing from this build; they now print the gzip-style table — compressed size, uncompressed size, ratio, name with `.gz`/`.tgz` stripped, plus a totals row — from the **ISIZE field of the trailer**, the last four bytes of the stream. Listing is a `lseek(-8, SEEK_END)` and an 8-byte read: it answers "how big is this archive" without decompressing anything, which matters when the alternative is expanding 200 MB to count bytes.

## What the implementation had to get right

- The option belongs to `gunzip_main` in `archival/bbunzip.c` (that is where `-d`/`-t` live), and `archival/gzip.c` only has to accept `-l` and delegate to it.
- Option bits are positional: with `BBUNPK_OPTSTR "cfkvq"` then `"dtln"`, `l` is bit 7 and `n` is bit 8 — `"dtnl"` puts `l` on bit 8 and collides with the existing `BBUNPK_OPT_LIST = 1 << 7`. The string must read `"dtln"`.
- `gzip.c`'s level parsing shifts the option word by `BBUNPK_OPTSTRLEN + 3 + 1` once `l` joins `d`/`t`; leaving it at `+ 2` misparses `-1..-9`.
- Multi-member files report the **last** member's ISIZE — gzip does the same — and the usage text says so.
- Stdin cannot be listed (no seek to the trailer) and says so plainly.

## How it is verified

`tests/cov-archival-coreutils.sh` gained eight checks that compare the listed sizes against `gunzip -c FILE | wc -c` rather than against a hardcoded number, plus the header, the name stripping, the totals row, the multi-member caveat and a missing-file exit status. 16 passed, 0 failed.

A trap worth recording: that suite takes the binary as **`$1`**, not from `$BB`, so `BB=... bash tests/cov-archival-coreutils.sh` silently tests `dist/darwin-arm64/bin/busybox` instead of the build under review — which is how an early run of these checks "failed" against a binary that had never heard of `-l`.

```mermaid\nflowchart LR\n  A[\"gzip -l FILE\"] --> B{\"regular file?\"}\n  B -->|no| C[\"error: not a seekable gzip file\"]\n  B -->|yes| D[\"lseek -8 from end, read CRC+ISIZE\"]\n  D --> E[\"print compressed, uncompressed, ratio, name\"]\n  E --> F[\"totals row when more than one file\"]\n```\n\nThe `-l` flag also finishes a functional gap noted while measuring gunzip: the applet set had no way to answer \"how big does this expand to\" except by expanding it.",
  "kind": "instruction", "slug": "gzip-l-lists-sizes-from-the-trailer-instead-of-decompressing", "summary": "gzip/gunzip -l reads the 4-byte ISIZE trailer field and prints the gzip table (sizes, ratio, name, totals); listed sizes are asserted against the real decompressed length, and the suite takes its binary as $1, not $BB.", "tags": ["gzip", "gunzip", "list", "trailer", "feature", "tests"], "title": "gzip -l lists sizes from the trailer instead of decompressing"
}
