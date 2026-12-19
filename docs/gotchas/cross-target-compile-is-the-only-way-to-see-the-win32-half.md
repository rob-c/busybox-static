---
title: "Cross-target compile is the only way to see the `_WIN32` half of an applet"
kind: "gotcha"
summary: "A Darwin-only syntax check hides every `_WIN32` error: compile the applet's object in the windows objtree. A POSIX-only module's body must be inside `#if RT_POSIX`, not just its caller — and the windows target currently also fails on ethtool's `ifaddrs.h` and http's `bb_win32_write`."
tags: [applets, windows, portability, compile, redteam, rt_posix]
created: "2026-12-18T10:55:39.887Z"
updated: "2026-12-18T10:55:39.887Z"
---
A review pass on the `redteam` applet compiled it for targets it had never been compiled for, and found one real bug in it plus two pre-existing Windows-port breakages elsewhere in the tree.

## The bug review found in redteam

`rt_scan_suid()` called `rt_walk()`, which is inside `#if RT_POSIX`, but `rt_scan_suid()` itself was outside that guard. Darwin and Linux never noticed; `zig cc -target x86_64-windows-gnu` reported `call to undeclared function 'rt_walk'` at the two call sites. The fix is the pattern this file already used elsewhere: the *body* of a POSIX-only module must sit inside `#if RT_POSIX`, not just the call from `mod_*`. The same review pass guarded `rt_sgid_group_sev` (needs `struct group`/`getgrgid`), `mod_groups` (needs `getgroups`) and `mod_sockets` (needs `S_ISSOCK` and `AF_UNIX`).

Lesson: `clang -fsyntax-only` with the Darwin objtree only ever compiles the Darwin branches. A cross-target object build is the only way to see the `_WIN32` half of a multi-platform applet:

```sh
rm -f build/windows-amd64/miscutils/<applet>.o
./build.sh windows-amd64 2>&1 | grep -E "fatal error|error:"
ls -l build/windows-amd64/miscutils/<applet>.o    # object exists => the applet compiles
```

## What the windows target cannot do today (not redteam)

With the ethtool applet enabled, `src/networking/ethtool.c:38` fails on `#include <ifaddrs.h>` (MinGW has no ifaddrs). With `WITH_NET_TOOLS=0` it gets further and `src/networking/http.c:468,688` fails on `no member named 'bb_win32_write' in 'struct bb_http_sink'`. Both predate the red-team work; `dist/windows-amd64/bin/busybox.exe` is from before those applets landed. So a Windows *binary* cannot be produced from this tree until those two are fixed, while any new applet's object can still be compiled and checked.

```mermaid
flowchart LR
    A["applet .c<br/>#if RT_POSIX / _WIN32"] --> B["darwin objtree clang<br/>sees only Darwin"]
    A --> C["linux zig cc<br/>sees __linux__"]
    A --> D["windows objtree zig cc<br/>sees _WIN32"]
    D --> E{"object built?"}
    E -->|no| F["guard the BODY,<br/>not just the caller"]
    E -->|yes| G["target link<br/>may still fail elsewhere"]
```
