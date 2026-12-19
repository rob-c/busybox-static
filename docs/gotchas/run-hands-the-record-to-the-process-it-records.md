---
title: "`run` handed the record to the process it recorded: rewrite and delete were silent"
kind: "gotcha"
summary: "The `run` artifact dir was exported to the guest, which could rewrite or delete its own record with exit 0; the guest now gets a side channel and artifacts are digest-verified."
tags: [run, audit, tamper, log, capture]
created: "2026-12-17T17:39:58.614Z"
updated: "2026-12-17T17:39:58.614Z"
---
`run` used to hand the recorded process the path of its own record directory and never check it afterwards, so a command could rewrite or delete its own audit trail. Now the guest only gets a side-channel dir, the artifacts are verified at finish, and `log --verify` re-hashes them later.

## What was exploitable

The wrapper exported `BUSYBOX_RUN_DIR=<run dir>`, where `stdout`, `stderr` and `meta` live, and the view printed afterwards was read back from those files. Measured, all with exit 0 and `capture_complete=true`:

- `printf 'INNOCENT\n' > "$BUSYBOX_RUN_DIR/stdout"` rewrote the beginning of the recorded output, and the view showed the rewrite.
- `rm -rf "$BUSYBOX_RUN_DIR"` deleted the record; the summary then printed an empty `--- stdout ---` with no warning at all.
- Same uid, so no mode bit can stop it: `chmod 0700` on the dir does not help, because the child is the same user.

## The fix, in three parts

```text
run R7/
├── stdout, stderr, meta, timeline   <- written by the wrapper only
└── ch/                              <- the ONLY dir named to the guest
    ├── cwd, pipestatus              <- written by ash / the caller's trap
    └── marks                        <- written by `mark`
```

1. The guest is told `BUSYBOX_RUN_DIR=<run dir>/ch` and never learns where the artifacts are. `log --marks` falls back to the old location for old run dirs.
2. `art_verify()` at finish compares each artifact's size against the bytes the wrapper counted writing, `pread`s the first 256 bytes it kept in memory, and `lstat`s the path (a rename swap leaves the fd on the old inode). A mismatch prints `artifacts_tampered=true` plus a `RECORD ALTERED` line in the text view, `"artifacts_ok":false` in JSON.
3. `meta` now carries `out_sha256`, `err_sha256` and `artifacts_ok`, and `log --verify` (whole run dir, or one RUN) re-hashes the files and compares. That is the durable half: an equal-size rewrite of the middle is invisible at finish but not afterwards.

## What is still possible

A same-uid process that finds `<run dir>` by walking up from `ch/` can still tamper *during* the run; the size check catches most of it and the digest catches the rest, but only as detection, never prevention. Do not describe `run`'s artifacts as tamper-proof — describe them as tamper-evident.
