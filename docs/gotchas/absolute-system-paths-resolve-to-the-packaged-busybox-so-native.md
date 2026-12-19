---
title: "Five /usr/bin names are busybox on this box — verify each native baseline by behaviour"
kind: "gotcha"
summary: "Five names under /usr/bin are a locally lipo'd busybox (accepts `-w 0`, rejects `-b`, prints the BusyBox banner) while every other /usr/bin tool is genuine Darwin — verify each baseline with `--help` before quoting a ratio."
tags: []
created: "2026-12-11T02:53:30.300Z"
updated: "2026-12-11T02:59:04.111Z"
---
On this Mac, `/usr/bin/{b64encode,b64decode,base64,uuencode,uudecode}` are one inode — 218,112 bytes, a 3-slice fat Mach-O — that **accepts `-w 0` and rejects `-b` with a `BusyBox v1.39.0.git` banner**, i.e. a locally lipo'd busybox from this project sitting where Apple's `b64encode` family belongs. Every other `/usr/bin` tool probed (`wc`, `sed`, `grep`, `sort`, `cmp`, `tr`, `od`, `xxd`, `seq`, `nl`, `comm`, `paste`, `split`, `gzip`, `find`, `ls`, `du`, `stat`) answers with BSD usage text and is genuine Darwin. Any native baseline that names one of those five paths is therefore busybox against itself.

## Identity has to be tested by behaviour, not by the file

`strings -a /usr/bin/base64 | grep BusyBox` finds nothing and `codesign -dv` reports `com.apple.b64encode` on that same file, while running it prints the busybox banner. Two probes that cost one exec each and cannot be fooled:

- `<tool> --help 2>&1 | grep -c 'BusyBox v'` — non-zero means not a baseline.
- A busybox-only flag: `/usr/bin/base64 -w 0 f` succeeds on busybox and errors on BSD (`-b num` is the BSD spelling of the same option).

`scripts/bench-applets.sh` must therefore print a "native verified" column, and any row whose baseline fails the probe gets dropped rather than reported. The one measurement that survives with a real reference is `base64 -d` (3 MB): `/usr/bin/openssl base64 -d` 40.2 ms, busybox before 84.4 ms, after the bulk decoder **7.08 ms**.

```mermaid
flowchart LR
  A["native path in a bench table"] --> B{"--help mentions BusyBox v?"}
  B -->|yes| C["drop the row: no Darwin baseline on this box"]
  B -->|no| D["quote the ratio"]
```

## Why this mattered

The contaminated rows looked like impossible wins (`base64` 15 MB "native" in 2.14 ms, below the 2.17 ms launch floor of `/usr/bin/true`). A ratio faster than the process-launch floor is the tell that the tool never did the work you asked for.
