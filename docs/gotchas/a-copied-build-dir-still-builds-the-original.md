---
title: "A copied build dir still builds the original: KERNELOUTPUT is absolute"
kind: "gotcha"
summary: "`cp -a build/darwin-arm64 build/verify` keeps `KERNELOUTPUT` pointing at the original, so the copy never rebuilds; delete the Makefile and re-run `make -C src O=... oldconfig`."
tags: [build, darwin, make, llvm-ar, tree-sitter]
created: "2026-12-17T17:40:14.349Z"
updated: "2026-12-17T17:40:14.349Z"
---
Copying `build/darwin-arm64` to get a private build dir silently builds the *original* dir: the generated `Makefile` records `KERNELOUTPUT := /abs/path/build/darwin-arm64`, so `make -C build/verify` re-runs in the shared tree and your copy stays stale. Regenerate the Makefile first.

## Working recipe

```sh
cd /Users/rcurrie/src/busybox-static
cp -a build/darwin-arm64 build/verify
rm -f build/verify/Makefile
make -C src O=$PWD/build/verify oldconfig </dev/null    # regenerates Makefile with the new O=
grep KERNELOUTPUT build/verify/Makefile                 # must show build/verify
make -C build/verify -j8 AR=/opt/homebrew/opt/llvm@22/bin/llvm-ar \
     STRIP=/opt/homebrew/opt/llvm@22/bin/llvm-strip busybox
```

## Traps seen while doing this

- Two makes in one `O=` dir fail with `ld: open() failed, errno=17 (File exists) for 'applets/usage_pod'` or `make[1]: *** wait: No child processes`. That is contention, not a code error — another session can be building the same target.
- `AR` must be llvm-ar (Apple's `ar` refuses empty archives) and `STRIP` must be llvm-strip (`/usr/bin/strip` rejects `--remove-section`). Bare `make` in the build dir fails on both.
- A binary built without the vendored tree-sitter archives answers `ast: unsupported language for 'x.py'` for every language. That is a link artefact, not an applet bug; the real build comes from `./build.sh darwin-arm64`.
- `make` in the source tree also regenerates `include/applet_tables.h` and `include/usage_compressed.h`; a stale applet_tables tool can drop an applet from the binary.
