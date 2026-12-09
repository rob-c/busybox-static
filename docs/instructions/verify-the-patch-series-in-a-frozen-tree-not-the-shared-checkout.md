---
title: "Verify the patch series in a frozen tree, not the shared checkout"
kind: "instruction"
summary: "When patch-reconstruct reports differing files, check whether any patch owns them; prove the series in a frozen archive-plus-patches tree built outside the shared checkout."
tags: [patches, verification, frozen-tree, docker, workflow]
created: "2026-12-09T10:31:12.531Z"
updated: "2026-12-09T10:31:12.531Z"
---
When `tests/patch-reconstruct.sh` reports differing files, the first question is whose files they are: a second session editing `src/` makes the in-tree check fail on files no patch of yours owns, and the way to tell is to grep the patch series for that path. The reliable check is a frozen tree — pristine upstream plus the whole series, built and tested outside the shared checkout — which is also the only way to prove the series is self-sufficient.

## Telling "my patches are broken" from "the tree moved"

```sh
# which patch owns the file reconstruct complained about?
rg -n "^--- a/libbb/gitignore.c|^\+\+\+ b/libbb/gitignore.c" patches/006*.patch
```

No hit means no patch of yours touches it, so the delta belongs to whoever is editing the tree. On 2026-12-09 that was `include/gitignore.h`, `libbb/gitignore.c` and `libbb/appletlib.c` — another session mid-edit — while every file the fast-grep patches own (`findutils/grep.c`, `miscutils/search.c`, `miscutils/lua_applet.c`, `libbb/Kbuild.src` and six new files) reconstructed exactly.

## The frozen-tree proof

```sh
D=/Users/rcurrie/src/busybox-static
rm -rf /tmp/frozen && mkdir -p /tmp/frozen/src
git -C $D/src archive HEAD | tar -x -C /tmp/frozen/src
cd /tmp/frozen/src && for p in $D/patches/*.patch; do
	patch -p1 -N --no-backup-if-mismatch < "$p" >/dev/null 2>&1 || true
done
cp $D/build.sh $D/VERSION /tmp/frozen/
cp -R $D/scripts $D/prune /tmp/frozen/          # build.sh needs prune/apply-off.sh
cp -Rc $D/vendor /tmp/frozen/vendor             # APFS clone: vendor is ~1 GB
rm -rf /tmp/frozen/vendor/build
cd /tmp/frozen && ./build.sh darwin-arm64 && ./build.sh linux-arm64
bash $D/tests/grep-simd-parity.sh /tmp/frozen/dist/darwin-arm64/bin/busybox
```

`patch -N` exits non-zero for hunks that are already applied, so `|| true` and a count of non-zero exits (16 of 64 was normal here) rather than a hard failure. For Linux, run the same suites in a container so they exercise the musl build: `docker run --rm --platform linux/arm64 -v /tmp/frozen:/w -v $D/tests:/t:ro debian:bookworm-slim bash -c 'bash /t/grep-simd-parity.sh /w/dist/linux-arm64/bin/busybox'`.

```mermaid
flowchart LR
  A["patch-reconstruct: N differing"] --> B{"does any patch own that path?"}
  B -->|no| C["another session's edit: ignore, build frozen tree"]
  B -->|yes| D["your series is wrong: re-cut the patch"]
  C --> E["/tmp/frozen: archive + all patches + vendor clone"]
  E --> F["build darwin + linux, run suites, patchcheck"]
```
