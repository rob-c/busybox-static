---
title: "Cutting 0.13.0: 504 assets, and the tag push that did not land"
kind: "instruction"
summary: "Release 0.13.0 cut: 19m build-all + 4m freebsd, 504 assets, suites green; push the tag alone and verify with ls-remote — a piped `git push origin main v0.13.0` pushed main but silently left the tag behind."
tags: [release, pack-release, gh, git-tag, build-all]
created: "2026-12-28T10:18:49.574Z"
updated: "2026-12-28T10:18:49.574Z"
---
Cutting 0.13.0 took a 19m22s `build-all.sh` (8 targets + lipo) plus 3m45s for the two freebsd targets, produced 504 assets in `release/v1.39.0-aac079e/`, and hit one silent trap: `git push origin main v0.13.0` pushed main but the tag did not land, so `gh release create` showed an `untagged-…` URL until the tag was pushed separately.

```mermaid
flowchart LR
  A["VERSION 0.13.0 + CHANGELOG<br/>commit cd8aca7"] --> B["rm -rf dist<br/>./build-all.sh (19m)"]
  B --> C["./build-all.sh freebsd-amd64 freebsd-arm64 (4m)"]
  C --> D["suites: test.sh 238, lua 49, syntax 125, prek-bd 48, wifi 129, patchcheck 226"]
  D --> E["./pack-release.sh → 504 files"]
  E --> F["insert What's new into NOTES.md"]
  F --> G["git tag -a v0.13.0; push tag ALONE; verify ls-remote"]
  G --> H["gh release create v0.13.0 --draft → 504 assets → edit --draft=false --latest"]
```

## What to do for the next cut

- `rm -rf dist` first (the stale-dist gotcha): `build-all.sh` builds 8 targets and lipo; freebsd is NOT in the default set, so follow with `./build-all.sh freebsd-amd64 freebsd-arm64` (it does not touch the lipo output).
- Run suites on `dist/darwin-arm64/bin/busybox`: `test.sh` 238, `tests/lua-helpers.sh` 49, `tests/syntax.sh` 125, `tests/prek-bd.sh` 48, `tests/wifi.sh` 129, `patchcheck -d patches` checked=226 bad=0.
- `./pack-release.sh` recreates `release/v1.39.0-aac079e/` from scratch (504 files = 226 patches ×2 + binaries/grammars/configs/src/vendor tar + SHA256SUMS + NOTES.md; 251 SHA256SUMS entries all OK).
- Insert `## What's new in v0.13.0 …` into `NOTES.md` before `## Licences` by hand — pack-release does not read CHANGELOG.
- Push the tag by itself, then verify: `git ls-remote --tags origin | grep v0.13`. Piping `git push origin main v0.13.0` through `tail` lost the tag (main landed, tag did not, exit status was tail's).
- `gh release create v0.13.0 --draft` prints an `untagged-<id>` URL even when the tag exists; `gh release view --json tagName,isDraft` shows `v0.13.0`/true, 504 assets. Then `gh release edit v0.13.0 --draft=false --latest` and check `gh release list --limit 3` shows Latest.
- Asset download check: `gh release download … -p '<asset>' -p '<asset>.sha256'` → `shasum -a 256 -c` OK; the downloaded binary is ~50 KB smaller than `dist/...` because pack-release re-codesigns it (`codesign -s - --force`); its `--version` timestamp matches the build.
- After upload: `sh --timeout 1 -c 'sleep 3'` exits 3, and `lua -e 'for i=1,500 do bb.applet("basename",{"x"}) end'` prints ok (patch 0226 live in the asset).
