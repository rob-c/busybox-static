---
title: "Darwin had unlocked stdio turned off, so every byte of I/O took a mutex"
kind: "discovery"
summary: "platform.h undef'd HAVE_UNLOCKED_STDIO for __APPLE__, costing ~25 ns per byte; re-enabling it took sed on a 4 MB line from 117.4 to 41.4 ms and explains eleven apparently-unrelated slow applets."
tags: [darwin, stdio, latency, port, sed, platform]
created: "2026-12-11T03:46:23.662Z"
updated: "2026-12-11T03:46:23.662Z"
---
`src/include/platform.h` undefines `HAVE_UNLOCKED_STDIO` for `__APPLE__`, which turns every `getc`/`putc`/`fgetc`/`fputc` in the toolkit into the locked variant — a pthread mutex per byte, ~25 ns on Apple silicon. Darwin does declare `getc_unlocked`, `putc_unlocked`, `getchar_unlocked` and `putchar_unlocked` (POSIX.1-2001, in `<stdio.h>` with no feature macro) and busybox is one thread per process, so the macros are safe: re-enabling them took `sed -n 1p` on a single 4 MB line from 117.4 to 41.4 ms and `sed s///g` from 78.4 to 26.2 ms.

## What has to stay off

`HAVE_UNLOCKED_LINE_OPS` must remain undefined: it covers `fgets_unlocked`, `fputs_unlocked`, `fread_unlocked`, `fwrite_unlocked`, which are glibc extensions Darwin's libc does not declare. Enabling it fails the build. The split is exactly "byte-level macros yes, line/block-level no".

## Why it looked like applet bugs

Before this, the cost appeared in whichever loop ran per byte, so it looked like eleven unrelated problems: `tr` at 2.4x the system tr, `sed` at 4.25x on one long line, `wc -w` at 4.55x, `base64 -d` at 15x, `xxd` at 1.44x, the shared line reader (`xmalloc_fgetline`, used by 53 files) at ~110 ms for 4 MB. Several of those got block paths first (patches 0087, 0097, 0099) and each one measured ~15x faster afterwards — the same root cause presenting once per loop. If a Darwin applet is uniformly slow per byte and fast when rewritten to read blocks, check this define before profiling anything else.

```mermaid
flowchart LR
  A["per-byte loop in an applet"] --> B{"HAVE_UNLOCKED_STDIO on Darwin?"}
  B -->|"no (upstream default)"| C["getc() takes a mutex per byte: ~25 ns"]
  B -->|"yes (patch 0100)"| D["getc_unlocked: ~2 ns"]
  C --> E["looks like 11 unrelated applet bugs"]
  D --> F["block paths then buy little, which is the tell"]
```
