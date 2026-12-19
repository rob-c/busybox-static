---
title: "A lazy universal pair cuts the launch floor by 18%"
kind: "discovery"
summary: "Ship the lazy universal pair: mklipo.sh now lipo's and signs libbb_grammars.dylib, taking the image from 125 MB to 13.5 MB and launch from 4.69 to 3.83 ms (6-applet sh -c 38.4 to 32.7 ms)."
tags: [launch, lipo, ts-lazy, darwin, install, latency]
created: "2026-12-11T17:29:32.052Z"
updated: "2026-12-11T17:29:32.052Z"
---
The largest remaining latency term on this machine was the image: `~/.pi/agent/bin/busybox` was a 125 MB universal non-lazy build, and every applet invocation pays for the pages it touches before `main` runs. A lazy universal pair — 13.5 MB binary plus a 112 MB `libbb_grammars.dylib` that is only dlopen'd by grammar features — took `busybox true` from 4.693 to **3.830 ms** and a 6-applet `sh -c` (what pi pays per bash call) from 38.365 to **32.670 ms**, an 18% and 15% cut for code that did not change.

## What blocked it, and the fix

`mklipo.sh` lipo'd `bin/busybox` and nothing else, so a `TS_LAZY=1` pair could not be released as a unit: the grammars live in `lib/libbb_grammars.dylib` and a universal binary needs a universal dylib (arm64's dylib does not load on x86_64). It now lipo's and signs the dylib as well, fails the build on a bad signature instead of `|| true`-ing past it, and warns when only one slice has a dylib.

```
TS_LAZY=1 ./build.sh darwin-arm64 && TS_LAZY=1 ./build.sh darwin-amd64
./mklipo.sh            # dist/darwin-universal/{bin/busybox,lib/libbb_grammars.dylib}
codesign --verify dist/darwin-universal/bin/busybox      # must be OK before installing
```

## Install layout matters

`ts_langs.c` looks for `BB_GRAMMARS`, then `libbb_grammars.dylib` beside the executable, then `../lib/libbb_grammars.dylib`. Installed as `<prefix>/bin/busybox` + `<prefix>/lib/libbb_grammars.dylib` both features keep working; a bare binary copied elsewhere loses `sg`/`ast`/`index` silently. Re-sign both files after copying (`codesign --force --sign -`), or arm64 kills the image.

```mermaid
flowchart LR
  A["build.sh TS_LAZY=0 per arch"] --> B["62.8 MB slice each"]
  B --> C["mklipo: 125 MB universal, launch 4.69 ms"]
  D["build.sh TS_LAZY=1 per arch"] --> E["6.4 MB slice + 56 MB dylib"]
  E --> F["mklipo: 13.5 MB universal + 112 MB universal dylib"]
  F --> G["launch 3.83 ms; dylib only mapped when grammars are used"]
```
