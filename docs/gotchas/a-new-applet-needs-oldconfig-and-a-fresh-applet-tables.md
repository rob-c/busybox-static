---
title: "A new applet needs `oldconfig` and a fresh applet_tables, or it is silently not in the binary"
kind: "gotcha"
summary: "A copied build dir fails silentoldconfig when the tree gains a config symbol, and its stale applet_tables silently drops the new applet from --list."
tags: [build, kconfig, applet-tables, verify, stale-binary]
created: "2026-12-18T02:59:15.671Z"
updated: "2026-12-18T02:59:15.671Z"
---
`make -C build/verify busybox` can fail on `silentoldconfig` with a bare `make[4]: *** [silentoldconfig] Error 1` when the tree gained a config symbol since the build dir's `.config` was written — and a stale applet_tables host tool then silently drops the new applet from `--list` even though `.config` says `=y`.

```text
tree gains Config.src symbol
        |
        v
make -C build/verify busybox
        |--> silentoldconfig reads stdin (EOF here) --> Error 1
        |
   fix: yes "" | make -C src O=$PWD/build/verify oldconfig
        |
        v
.config: CONFIG_CTRAUDIT=y      but --list lacks ctraudit
        |
   cause: build/verify/applets/applet_tables predates the applet's annotations
   fix:   rm build/<target>/applets/{applet_tables,..} + include/applet_tables.h, rebuild
          (or build that target from scratch with ./build.sh)
```

## What it looks like

```
$ make -C build/verify -j8 ... busybox
  ctraudit (read-only container/jail/sandbox posture auditor) (CTRAUDIT) [Y/n/?] (NEW)
make[4]: *** [silentoldconfig] Error 1
```
`silentoldconfig` with stdin at EOF cannot answer the `(NEW)` prompt. `build/verify` is a copy of `build/darwin-arm64`, so its config predates any symbol added since the copy.

## What to do

```sh
cd /Users/rcurrie/src/busybox-static
yes "" | make -C src O=$PWD/build/verify oldconfig     # accepts defaults for new symbols only
make -C build/verify -j8 AR=/opt/homebrew/opt/llvm@22/bin/llvm-ar \
     STRIP=/opt/homebrew/opt/llvm@22/bin/llvm-strip busybox
grep -x ctraudit <(build/verify/busybox --list) || echo "still not built: stale applet_tables"
```

## Why this bites during an audit

A liveness test that passed in 0.6 s hung for 120 s against the stale binary, then passed 37/37 five times after a rebuild. Every measurement in a verification pass is only as good as the timestamp of the binary: rebuild first, then compare.
