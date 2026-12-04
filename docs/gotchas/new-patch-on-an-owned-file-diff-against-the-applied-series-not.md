---
title: "New patch on an owned file: diff against the applied series, not the index"
kind: "gotcha"
summary: "A new patch touching a file an earlier patch owns must be diffed against the applied series (git archive + patch -p1), not the index or HEAD; verify with patchcheck and patch-reconstruct."
tags: [patches, git, reconstruct, patchcheck, workflow]
created: "2026-11-29T13:08:13.962Z"
updated: "2026-11-29T13:08:13.962Z"
---
When a new patch has to touch a file an earlier patch already modifies (`libbb/appletlib.c` is owned by 0004/0006/0023, `editors/replace.c` by 0007, `util-linux/hexdump.c` by 0004), neither `git -C src diff -- FILE` nor `git -C src diff HEAD -- FILE` produces a patch that applies after the series. The index is the staged series state, not the state the series produces, so the first returns your delta against stale context and `patch` rejects it (reconstruct then reports 1–3 differing files); the second re-includes the earlier patches' own hunks.

## The procedure that works

- Export the base: `git -C src archive HEAD | tar -x -C /tmp/base`.
- Apply every earlier patch in order: `for p in patches/*.patch; do patch -p1 -N --no-backup-if-mismatch < "$p"; done` (skip the one you are writing), exactly as `tests/patch-reconstruct.sh` does.
- For each owned file: `diff -u --label "a/$f" --label "b/$f" "/tmp/base/$f" "src/$f"`, concatenate the hunks into `patches/NNNN-name.patch`.
- Verify with `busybox patchcheck -d patches` (expect `bad=0`) and `tests/patch-reconstruct.sh` (expect `files differing: 0`).
- New files need `git -C src add -N miscutils/new.c` first, otherwise `git diff` omits them entirely.
- Check the number before naming: `ls patches/ | sort | tail -3`. A concurrent session added `0034-passwd-default-parity.patch` mid-run and the next patch had to become `0035`.

## Why the shortcuts fail

- Worktree-vs-index (`git diff`) is only correct when the index equals the applied series; after a delta patch is written but not staged, it does not.
- HEAD-vs-worktree (`git diff HEAD`) is correct only for files no earlier patch touches (e.g. `0024` + `libbb/dump.c`, `0028` + `util-linux/hexdump_xxd.c`).
- `git apply` is stricter than the project's `patch -p1 -N`: a hunk that is already applied aborts the file under `git apply` but is skipped under `patch -N`. Test with the same tool the reconstruction uses.

```mermaid
flowchart LR
  A["git archive HEAD"] --> B["apply patches 1..N with patch -p1 -N"]
  B --> C["diff -u base/file src/file"]
  C --> D["patches/NNNN-new.patch"]
  D --> E["patchcheck: bad=0"]
  E --> F["patch-reconstruct: 0 differing"]
```
