---
title: "tar extracts through an existing symlink; unzip strips ../ and refuses it"
kind: "gotcha"
summary: "busybox tar writes through a pre-existing symlink (two archives, exit 0, file lands outside the tree); unzip guards both ../ and symlink members, tar does neither, and tar cannot re-extract its own symlink archive."
tags: [tar, unzip, symlink, traversal, security, upstream]
created: "2026-12-09T13:09:28.585Z"
updated: "2026-12-09T13:09:28.585Z"
---
`busybox tar -x` writes through a symlink that already exists in the extraction directory. Two archives, no warning, exit 0:

```sh
# A.tar: one member, a symlink   d -> /tmp/t2/outside
busybox tar -xf A.tar          # rc=0, d is now a symlink out of the tree
# B.tar: one member             d/escaped.txt
busybox tar -xf B.tar          # rc=0, and /tmp/t2/outside/escaped.txt appeared
```

This is upstream busybox behaviour, unchanged by any local patch (`archival/tar.c` is stock apart from the `--zstd` pre-scan). The realistic trigger is not exotic: a working tree that already contains a symlink (`build -> ../out`, a `node_modules` link) plus any archive member under that name.

## The same test against `unzip` passes

- `../` members: `unzip: removing leading '../' from member names` — stripped, nothing escapes.
- A symlink member followed by a file through it: the symlink is refused (`can't create symlink 'd' … File exists`) and the file lands inside a real directory `d`. Safe, though for the wrong-sounding reason.

So the asymmetry is real: unzip has both guards, tar has neither.

## Two smaller tar defects found by the same test

1. **A symlink member is not created if a directory of that name exists**, and tar exits 1 — GNU tar replaces it, so `tar -xf` of the same archive twice is not idempotent here.
2. Second extraction then fails with `can't remove old file d: Operation not permitted` — tar tries `unlink()` on a directory instead of `rmdir()`/replace.

```text
tar -xf A.tar   ->  d -> /outside            (exit 0)
tar -xf B.tar   ->  writes /outside/escaped.txt (exit 0, silent)
unzip sym.zip   ->  "removing leading '../'" and symlink refused (safe)
```

## Verified fine in the same sweep

`gzip -dc`, `xz -dc`, `bzip2 -dc`, `lzma -dc` on truncated and lying-CRC/ISIZE streams: no crash, no hang. `tar` strips `../` and absolute member names. `unzip` on a zip with a lying uncompressed size: no crash. 1,500+ hostile-input and hostile-argument runs (empty, 64 NULs, 4 KB of `/dev/urandom`, 2 MB single-line, 500k-line, 5,000-deep JSON, 20,000-deep XML, YAML alias bomb, 400-digit numeric options) produced **no** signal and no timeout.
