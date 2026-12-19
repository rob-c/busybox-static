---
title: "The Windows target is broken by unguarded mingw networking code"
kind: "gotcha"
summary: "The Windows build fails in http.c (bb_win32_write), sniff.c (if_indextoname) and revterm.c (rt_bridge); strace and ethtool are fixed and three netlink applets pruned."
tags: [windows, mingw, build, ethtool, strace, prune]
created: "2026-12-18T12:21:34.369Z"
updated: "2026-12-18T12:21:34.369Z"
---
`./build.sh windows-amd64` fails in this tree for reasons unrelated to the RE toolbelt: three networking files carry no mingw guard. Two blockers on the same path are already fixed and three netlink-only applets are pruned; the rest is a Win32 refactor in flight.

## What fails, and where

```text
src/networking/http.c     no member named 'bb_win32_write' in 'struct bb_http_sink'
src/networking/sniff.c    call to undeclared function 'if_indextoname'
src/networking/revterm.c  conflicting types for 'rt_bridge'
```

`http.c` and `revterm.c` expect a `bb_http_sink`/`rt_bridge` shape the mingw build does not have yet; `if_indextoname` has no mingw implementation in `libbb/win32_compat.c`.

## What is already handled

- `src/miscutils/strace.c`: `localtime_r(&tv.tv_sec, ...)` passes a `long *` where mingw's `time_t` is 64-bit — it must go through a `time_t`.
- `src/networking/ethtool.c`: the non-Linux branch includes `ifaddrs.h`; `#if defined(_WIN32)` answers with a stub that compiles and refuses (`rc=1`, "not supported on this platform") instead of exiting 0.
- `prune/windows-off.txt`: `CONFIG_MDNS`, `CONFIG_NETMAP`, `CONFIG_NDP` (netlink/ifaddrs only; the first two landed after the last Windows release). The format is one bare `CONFIG_*` name per line — `CONFIG_X=n` is silently ignored by `prune/apply-off.sh`.

## How to check the target

```sh
./build.sh windows-amd64 2>&1 | grep -E "error:" | grep -v Config.in
```

Until `http.c`/`sniff.c`/`revterm.c` are guarded the Windows binary cannot be produced, so the RE applets are verified on Darwin, Linux and FreeBSD only: `dist/linux-arm64/bin/busybox --list` and the FreeBSD build both carry all eight.
