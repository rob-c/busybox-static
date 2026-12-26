---
title: "Verify an applet without a full link: the single-applet harness"
kind: "instruction"
summary: "When `./build.sh` fails to link because of a concurrent session's edits to the shared untracked `src/`, build `tests/bt-harness.sh` (applet objects + existing `libbb/lib.a`) and run `tests/bt.sh` against `/tmp/bin/bt` instead."
tags: [tests, build, harness, concurrent, libbb, patchcheck]
created: "2026-12-20T19:25:17.221Z"
updated: "2026-12-20T19:25:17.221Z"
---
`src/` is untracked in this repository and shared with concurrent work, so a full `./build.sh <target>` can fail to link for reasons that have nothing to do with the applet you are adding. `tests/bt-harness.sh` exists to keep verifying anyway: it compiles just the applet's objects against the finished objtree's `libbb/lib.a` and stubs the applet mains it does not need.

```text
build/{target}/libbb/lib.a        already built by any earlier successful build
build/{target}/miscutils/*.o      the applet's own objects, built by make
/tmp/bin/bt                       a one-applet binary tests/bt.sh accepts
```

## The procedure

```bash
./tests/bt-harness.sh                     # builds /tmp/bin/bt from build/darwin-arm64
bash tests/bt.sh /tmp/bin/bt              # 87 checks, no radio needed
bash tests/bt.sh dist/darwin-arm64/bin/busybox   # the real thing, when the link works
```

`tests/bt.sh` detects which it was given: when `"$BB" --list` works it prefixes every invocation with `bt`, otherwise it calls the binary directly.

## Why the link breaks, and how to tell

The symptom seen while writing `bt`: `ld: symbol(s) not found` for `_bb_bus_send`, `_bb_hex_to_bytes`, `_bb_kprop_get`, `_bb_l2_compile_bpf` — referenced by `sniff.o`/`sysctl.o` but undefined because `src/libbb/bb_kbus_core.c` was mid-rewrite by another session (its source temporarily read `ssize_t FAST_FUNC nbb_bus_handle *h, ...`). Nothing in the new applet referenced those symbols.

Checks that separate the two cases in one command each:

```bash
rg -n 'error:' /tmp/bld.log | rg -v Overlong     # kconfig "Overlong line" is pre-existing noise
rg -n 'undefined|symbol\(s\) not found' /tmp/bld.log
git -C src status --short | head                 # src/ has its own git repo; M entries are someone's in-flight work
```

If the undefined symbols come from objects you did not touch, use the harness and re-run the full build later. A pristine build from `git -C src archive HEAD` is *not* a substitute: the darwin shims (mntent.h, `st_mtim`, `__bswap16`) live in uncommitted working-tree state, so HEAD does not build for darwin at all.
