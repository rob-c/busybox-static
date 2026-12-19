---
title: "A frozen verification tree needs $ROOT/src and prune/, or build.sh exits 2 silently"
kind: "gotcha"
summary: "build.sh needs $ROOT/src plus prune/; getting it wrong exits 2 with no message because defconfig dies silently and the next grep fails — here is the recipe that builds clean."
tags: [build, frozen-tree, verification, gotcha, gplv2]
created: "2026-12-11T11:04:38.578Z"
updated: "2026-12-11T11:04:38.578Z"
---
`build.sh` sets `SRC="$ROOT/src"`, so a frozen verification tree must be `<root>/src/<busybox sources>` plus `<root>/{build.sh,VERSION,vendor,prune}`. Flattening the sources into the tree root, or omitting `prune/`, fails with a misleading **exit 2 and no error message**: `make -C $ROOT/src ... defconfig >/dev/null 2>&1` dies inside the `if [[ ! -f "$BUILD/.config" ]]` body (under `set -e`), so no `.config` appears, and the next `set_cfg`'s `grep -qE ... "$BUILD/.config"` exits with grep's status 2 — "No such file". Omitting `prune/` instead prints `./build.sh: line 482: .../prune/apply-off.sh: No such file or directory`.

## The working recipe

```
ROOT=/tmp/final2
mkdir -p $ROOT/src
git -C src archive HEAD | tar -x -C $ROOT/src        # sources land in $ROOT/src
cd $ROOT/src && for p in $REPO/patches/*.patch; do
        patch -p1 -N --no-backup-if-mismatch < "$p" >/dev/null 2>&1 || true
done
cd $ROOT && cp $REPO/build.sh $REPO/VERSION .
cp -Rc $REPO/vendor . && rm -rf vendor/build
cp -Rc $REPO/prune .
TS_LAZY=1 ./build.sh darwin-arm64
```

Verified 2026-12-11: rc=0, `dist/darwin-arm64/bin/busybox` 6,481,264 bytes + `libbb_grammars.dylib` 56,510,168 bytes, and that binary reproduces the shipped behaviour (`cmp` 15 MB 7.40 ms vs Darwin 26.50; `gunzip` 15 MB 9.66 vs 4.83; `base64 -d` 3 MB 4.00 ms; gzip/base64 round trips; coreutils-parity 88/0, cov-archival-coreutils 7/0, muscle-memory-parity 77/0). The frozen tree is the only way to check that `patches/` reconstructs a *buildable* tree, which GPLv2 redistribution also depends on.

```mermaid
flowchart TD
  A["frozen tree"] --> B{"sources at ROOT/src?"}
  B -->|no| C["make defconfig fails silently under set -e"]
  C --> D["no .config"]
  D --> E["set_cfg grep exits 2, no message"]
  B -->|yes| F{"prune/ copied?"}
  F -->|no| G["line 482: prune/apply-off.sh not found"]
  F -->|yes| H["rc=0, 6.48 MB binary + grammars dylib"]
```
