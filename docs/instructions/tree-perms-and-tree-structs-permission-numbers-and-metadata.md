---
title: "tree --perms and --structs: permission numbers and file metadata structs"
kind: "instruction"
summary: "`tree --perms` shows octal/symbolic modes and metadata per file (with `--detail` the full decomposition); `tree --structs` prints struct stat/dirent/statvfs/tm in memory order with padding named."
tags: [tree, perms, permissions, octal, structs, stat, dirent, padding]
created: "2026-12-19T01:47:32.967Z"
updated: "2026-12-19T01:47:32.967Z"
---
Two modes make the numbers behind a file visible: `tree --perms` prints every entry's octal mode, symbolic form and owner:group (with `--detail` the decomposition), and `tree --structs` prints the field layout of `struct stat`, `dirent`, `statvfs` or `tm` in memory order with the padding holes named.

```text
$ tree --perms -L 1 /tmp/permt
perms  [octal mode, symbolic form, owner:group]
└── .
    ├── noperm   [0000 d--------- 504:0]
    ├── sticky   [1777 drwxrwxrwt 504:0]
    ├── plain    [4755 -rwsr-xr-x 504:0]
    ├── pipe1    [0644 prw-r--r-- 504:0]
    ├── link1    [0755 lrwxr-xr-x 504:0 -> plain]
    └── setg     [2775 drwxrwsr-x 504:20]
```

`--detail` hangs nine groups under each entry: `type` (with the raw `S_IFMT` value), `special bits` (setuid/setgid/sticky, each showing the constant it decodes from), `classes` (three chars and the digit each), `numeric` (octal, decimal, hex, type bits), `owner` (uid/gid with names), `size` (bytes, blksize, blocks, nlink), `device` (major:minor for device nodes only), `times` (mtime/atime/ctime/birthtime plus the raw epoch), and on BSD `flags` (uchg, uappnd, schg, hidden…). `identity` closes it with dev and ino.

```text
$ tree --structs stat
struct stat  [sizeof=144 bytes, 15 fields, listed in memory order]
├── st_dev  [off=0 size=4 dev_t]
├── st_mode  [off=4 size=2 mode_t]
├── st_nlink  [off=6 size=2 nlink_t]
├── st_ino  [off=8 size=8 ino_t]
├── st_uid  [off=16 size=4 uid_t]
├── st_gid  [off=20 size=4 gid_t]
├── st_rdev  [off=24 size=4 dev_t]
├── ...  [off=28 size=4 (padding)]
...
```

## Rules this file follows

- **Append, never renumber.** `TREE_MODE_PERMS` and `TREE_MODE_STRUCTS` were appended after `TREE_MODE_CAPS`; four files switch on those constants.
- **`-L` bounds directory recursion only.** The renderer is given `INT_MAX` so an entry's decomposition can never be cut in half; passing the user's `-L` through silently produced a root-only tree.
- A path that cannot be `lstat`ed becomes a `stat failed: …` node, not a silent skip; `--structs nosuchstruct` exits 2 with the valid names.
- `--structs` refuses on Windows (`struct stat` there has neither `st_blksize` nor `st_blocks`, and mingw's `dirent` differs); the tables themselves are `#if !defined(_WIN32)` so the object still compiles for `x86_64-windows-gnu`.
- Every value comes from the platform you are standing on: `struct stat` is 144 bytes on Darwin, 128 on linux-arm64, 224 on FreeBSD, and the padding rows differ with it. That divergence is the useful part.

Tested by `tests/tree-modes.sh` (69 assertions on Darwin, 70 in Alpine): octal/symbolic/uid:gid regexes, setuid `s`, setgid `s`, sticky `t`, `0000 d---------`, FIFO and symlink shapes, decomposition not cut by `-L`, missing path loud, struct field offsets monotonically increasing, all four struct names, unknown name exit 2, JSON valid.
