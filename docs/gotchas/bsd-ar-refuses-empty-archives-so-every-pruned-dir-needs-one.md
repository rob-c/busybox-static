---
title: "BSD ar refuses empty archives, so every pruned directory needs one applet"
kind: "gotcha"
summary: "A pruned objdir with an empty source directory fails to archive on Darwin because BSD ar refuses empty archives; keep one applet per directory and build via ./build.sh."
tags: [build, ar, darwin, prune, allnoconfig, concurrency]
created: "2026-12-20T18:51:12.295Z"
updated: "2026-12-20T18:51:12.295Z"
---
Darwin's `/usr/bin/ar` (BSD ar) refuses to create an archive with no members and prints its usage instead, so a busybox objdir in which any directory ends up with zero objects fails with `make[2]: *** [archival/built-in.o] Error 1` — and the only visible clue is `ar -r [-abciuTLsv] position archive file ...` in the middle of the build log. Every prune list in this tree therefore has to leave at least one enabled applet per source directory.

## How it presents

```text
  LD      archival/libarchive/built-in.o
	ar -r [-abciuTLsv] position archive file ...
	ar -t [-TLsv] archive [file ...]
make[2]: *** [archival/libarchive/built-in.o] Error 1
make[1]: *** [archival] Error 2
```

`ar rcs /tmp/t.a some.o` works fine on the same host, so the tool is not broken — it is the *empty* archive that is refused. The same config builds elsewhere because the directory is non-empty there.

## What to do

- Never build this tree from `allnoconfig` or a hand-trimmed config without checking that every directory under `src/` keeps one applet: `archival` and `console-tools` are the two that empty out first.
- For an isolated verification objdir (e.g. `/tmp/vbuild`) the fastest fix is to enable one applet per otherwise-empty directory (`CONFIG_GZIP=y` for `archival`, `CONFIG_CLEAR=y` for `console-tools`) and to copy a *known-good* `.config` from `build/darwin-arm64/.config` rather than starting from `defconfig`.
- `build.sh`'s `prune/*.txt` lists already satisfy this: after pruning, run `./build.sh <target>` rather than `make -C src O=...` directly, because only the script also sets the cross `CC`/`AR` and re-keys the config.

## Separately: `ar` on PATH

`ar --version` prints the BSD usage text on this host, so a failing archive step looks like a broken `ar` binary when it is really the empty-member case. Check `ar rcs /tmp/t.a <one .o>` before concluding the toolchain is damaged.

## A note on concurrent writers

Several agents can be editing `src/` at once; when a full build fails, read the *first* error rather than the last — a foreign in-flight file (`miscutils/bt.c`, `networking/wg.c`, an `o` referencing `bb_pktfix_*`) will mask a clean change of your own. `make -C src O=<objdir> miscutils/<yours>.o` proves your own translation unit without linking the world.
