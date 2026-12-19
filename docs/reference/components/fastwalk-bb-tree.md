# fastwalk and bb_tree

## What it does

`src/include/fastwalk.h` is the tree walker every applet that touches many files
uses: `bb_fw_walk(root, opts, ops, user)` with an entry callback, a depth limit,
symlink policy, an ignore set, and a shared budget. `src/include/bb_tree.h` is
the scan result model: `struct tnode` with children, notes and per-node data,
plus `bb_tn_new`/`bb_tn_add`/`bb_tn_note`/`bb_tn_free`.

## How it does it

`bb_fw_walk` uses `openat`/`fstatat` relative to a directory descriptor, which
keeps paths short, avoids `PATH_MAX` limits on deep trees, and makes symlink
handling explicit (`O_NOFOLLOW` where the policy says so). Entries are handed to
the callback with a `struct fw_entry` that carries the name, the stat result and
the depth, so the caller never re-`stat`s.

`bb_tree` is a plain node tree with a label, a note buffer and space for
per-node data; `tree` renders it, `prof` and the scan applets fill it. Notes are
formatted lazily through `bb_tn_note` so a large tree does not pay for strings it
will never print.

## Why that's useful

Two different problems, one walker. The first is correctness: a recursive
`opendir`/`readdir` walk that builds full paths is where deep trees blow up, and
where a symlink loop becomes a hang. The second is reuse: because the ignore
rules, depth limits and budget live in one place, `snapshot`, `files`, `search`,
`scc`, `tree` and `ast-grep` all treat the same tree the same way — a gitignore
rule means the same thing in all of them.
