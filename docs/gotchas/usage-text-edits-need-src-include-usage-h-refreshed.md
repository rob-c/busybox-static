---
title: "A //usage: edit is invisible until src/include/usage.h is refreshed"
kind: "gotcha"
summary: "`//usage:` edits are invisible until `src/include/usage.h` (srctree, untracked) is refreshed — the build only regenerates the objtree copy the compressor does not read."
tags: [build, usage, help, srctree, generated]
created: "2026-12-19T01:47:28.051Z"
updated: "2026-12-19T01:47:28.051Z"
---
Editing a `//usage:` block in this tree changes nothing you can see, because the text the binary prints is generated from **`src/include/usage.h`**, an untracked file that lives in the *source* tree here rather than only in the build directory. `make` regenerates `build/<target>/include/usage.h` from the sources but leaves `src/include/usage.h` alone, and that stale copy is what the compression step feeds on.

## Symptom and fix

```text
$ grep '--perms' build/verify/include/usage.h | wc -l    # 2  (generated, correct)
$ grep '--perms' src/include/usage.h | wc -l            # 0  (stale, in srctree)
$ build/verify/busybox tree --help | grep perms         # nothing printed
```

```sh
# after any //usage: edit, do both:
cp build/verify/include/usage.h src/include/usage.h
rm -f build/verify/include/usage_compressed.h build/verify/applets/applets.o
make -C build/verify busybox
```

## Why the usual answer is misleading

- `busybox --help` decompresses a zlib blob, so `strings busybox | grep <new text>` finds nothing even when the usage table is correct — you cannot check it that way.
- `src/include/usage.h` is git-ignored (the whole `src/` tree is untracked in this repo; only 417 files at the top level are tracked), so nothing warns you that a generated artifact is stale, and a fresh clone starts without it (the first build creates it).
- `applets/usage` writes into `$(objtree)/include/usage.h`; the *compressor* reads `$(srctree)/include/usage.h`. Two files, same name, one updated, one not.
