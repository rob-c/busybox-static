---
title: "Patch bases come from the applied series, not a hand-reconstructed file"
kind: "gotcha"
summary: "Generate a new patch by diffing against `git -C src archive HEAD` plus every earlier patch applied, not against the current file or a hand-edited copy — otherwise patch-reconstruct fails on a file nobody touched."
tags: [patches, patch-reconstruct, workflow, git]
created: "2026-12-08T21:44:18.240Z"
updated: "2026-12-08T21:44:18.240Z"
---
Regenerating a patch after editing `src/` is only correct if the patch's base is *what the earlier patches leave behind*, not the working file you happen to have snapshotted. Both ways of getting it wrong bit this session: `patches/0051` was generated against a file that had never been snapshotted at all (`diff` returned nothing, so a whole edit silently vanished from the series and `tests/patch-reconstruct.sh` failed on `miscutils/lua_applet.c`), and `patches/0052`'s base was reconstructed by hand-deleting the added lines, which left one blank line off and failed the same way.

```text
src HEAD ──git archive──► /tmp/bb-series/tree
                             │  patch -p1 for every patches/*.patch
                             ▼
                     "the applied series"  ◄── the ONLY correct diff base
                             │ diff -u --label a/<path> --label b/<path>
                             ▼
                     patches/005X-<topic>.patch
                             │
                    patchcheck bad=0 + tests/patch-reconstruct.sh == 0
```

## The reliable recipe

```sh
rm -rf /tmp/bb-series && mkdir -p /tmp/bb-series/tree
git -C src archive HEAD | tar -x -C /tmp/bb-series/tree
cd /tmp/bb-series/tree
for p in /path/to/patches/*.patch; do patch -p1 -N --no-backup-if-mismatch < "$p"; done
diff -u --label a/libbb/foo.c --label b/libbb/foo.c \
     /tmp/bb-series/tree/libbb/foo.c src/libbb/foo.c
```

- Build the patch from that base **plus** the header lines the series uses (`diff --git a/… b/…`, and `new file mode 100644` with `--- /dev/null` for added files), then verify with `dist/darwin-arm64/bin/busybox patchcheck -d patches` (`bad=0`) **and** `./tests/patch-reconstruct.sh` (`files differing: 0`).
- Snapshot the files you are about to edit into `/tmp/bb-base-005X/` *first*, and check the snapshot exists — a `cp` with one missing source argument still succeeds for the rest.
- Re-run the export+apply before each wave: the tree moves under you (another agent added patches during this session), and a stale base fails exactly like a wrong one.
