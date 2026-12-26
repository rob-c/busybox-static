---
kind: gotcha
title: pack-release.sh ships whatever is in dist/ — stale binaries ship as fresh
tags: [release, pack-release, dist, frozen-tree, freebsd]
date: 2026-12-26
---

`pack-release.sh` packs every `dist/<target>/` directory that exists. It does
not know which targets the current release's `build-all.sh` actually built, so
a `dist/freebsd-arm64` left behind by another session three days ago is packed
and checksummed as if it were this release's.

At the v0.12.0 cut (2026-12-26) this nearly shipped: `build-all.sh`'s default
target set excludes freebsd, but `dist/freebsd-amd64` (Dec 19) and
`dist/freebsd-arm64` (Dec 26, overnight session) were sitting in the tree. The
first `pack-release.sh` run packed them; the NOTES.md asset table is what made
it visible (freebsd rows present). Both were then rebuilt from the frozen tree
with `./build-all.sh freebsd-amd64 freebsd-arm64` (~7 min) and re-packed.

## The rule

Before `pack-release.sh`, make the dist tree match the release claim exactly:

1. List the targets this release ships (the asset table you intend to publish).
2. Build all of them from the frozen tree — `build-all.sh` with the explicit
   target list if the default set differs (default excludes freebsd).
3. `rm -rf dist/<target>` for anything in `dist/` you did NOT build this
   release, or audit every binary's mtime against the last src edit.
4. Only then run `pack-release.sh`, and diff its asset listing against the
   intended table before `gh release create`.

A stale asset is worse than a missing one: the checksum is computed over the
stale bytes, so `shasum -c` passes and the corruption is invisible after
download — the binary and the source tarball silently disagree, which is the
GPLv2 correspondence failure the runbook exists to prevent.

## Spotting it

- `ls -la dist/*/bin/busybox` — any mtime older than this session's build is a
  stale candidate.
- The NOTES.md asset table: a row for a target you never built is the tell.
- `git status` does not help; `dist/` is untracked.
