---
title: "The patch series has two path eras and src is a shallow clone: reconstruction is partial"
kind: "gotcha"
summary: "Patches before 0179 use busybox-tree paths (a/coreutils/...), patches from 0179 on use repo-root paths (a/src/...); a regen base must apply each at its own level, and since src is a depth-1 clone of current upstream, ~56 patches land only partially — verify per-file, not per-series."
tags: [patches, regen, base, shallow-clone, path-eras, reconstruction]
created: "2026-12-26T05:30:00.000Z"
updated: "2026-12-26T05:30:00.000Z"
---
Generating a patch the way `scripts/regen-parity-patch.sh` does — export `src` HEAD, apply every earlier patch with `patch -p1`, overlay your files, `git diff --cached` — silently produces a wrong base today, for two compounding reasons. Measure them before trusting any regenerated diff.

## Two path eras

Patches up to ~0178 diff against the busybox tree itself (`a/archival/rpm.c`, `a/coreutils/run.c`). From 0179 on they diff against the repo root (`a/src/miscutils/wifi.c`, later `a/tests/...`, `a/ONE-BINARY-LLM-PLAN.md`). One base directory cannot serve both: applied uniformly with `-p1`, an `a/src/...` patch tries to create `$BASE/src/...` and fails wholesale (that is why 0179–0222 all "fail" against the parity-style base), and root-file patches land in the wrong place. The fix in `scripts/regen-budget-patch.sh`: apply a patch at the repo root when it contains `^diff --git a/src/`, otherwise inside `src/`.

## src is a shallow clone of current upstream

`src/.git` has exactly one commit (`git log --all` shows one line), so the tree the series was originally built against is unrecoverable from this repo. `patch -f` forces the chain onto current upstream HEAD with ~56 non-zero exits and ~80 `.rej` files across 83 files; the reconstruction is approximate. Consequence: a regen overlay diff for a shared file (run.c, appletlib.c, http.c) absorbs everything the base was missing — earlier patches' rejected hunks plus any unserialized in-flight work — so the generated patch is a correct *base+patch == tree* statement, but not a reviewable "only my changes" diff. The self-verify (`cmp` each file byte-for-byte after re-applying onto a fresh base) is what makes it trustworthy; do not skip it, and do not read the per-file hunk counts as authorship.

## What to do

- Regenerating any post-0178 patch: use the two-level base in `scripts/regen-budget-patch.sh` (it handles both eras and pulls root files like `test.sh` from the outer repo's HEAD, since no patch carries their pre-change state).
- Regenerating a patch N+1 whose base applies an earlier root-file patch N (like 0223, which carries `test.sh`, `tests/agent-ops.sh`, `README.md`): seed those root files from the outer repo's HEAD **before** the patch loop, so N's context hunks apply. Without the seed, N rejects against the empty file and the N+1 patch silently absorbs all of N as whole-file rewrites (measured: `test.sh` came out as +428 lines instead of +13). The `|| : >"$f"` fallback in the seed list hides the failure if the target directory is missing — `mkdir -p` every parent first (cost: `docs/README.md` seeded empty once).
- If a patch must contain only its own hunks, filter with markers like `regen-parity-patch.sh`'s GRAFT mechanism and accept that the series then no longer reconstructs those files.
- A true fix (re-cloning the historical upstream base, or regenerating the whole series from the current tree) is an operator-level decision; until then, per-file verification is the only guarantee available.
