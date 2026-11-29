---
title: "Cutting 0.7.0: 86 assets, results outside the repo, and the probe-file comparator"
kind: "instruction"
summary: "How 0.7.0 was cut: build-all (~11 min), suites nohup'd with results outside the repo, 86 assets from 33 patches, draft → verify count → `--draft=false --latest`; `platform-diff.sh` takes two probe files."
tags: [release, pack-release, gh, docker, suites]
created: "2026-11-29T03:15:42.721Z"
updated: "2026-11-29T03:15:42.721Z"
---
Release 0.7.0 shipped 86 assets from a 33-patch series, and the two traps were suite output written inside the repo (my own `rm -f tmp-lin*.txt` deleted the Linux results) and `platform-diff.sh` taking two probe files, not a binary.

```mermaid
flowchart LR
  A["build-all.sh"] --> B["suites: nohup, results to /tmp"]
  B --> C["VERSION + CHANGELOG 0.7.0"]
  C --> D["pack-release.sh → 86 files"]
  D --> E["gh release create --draft v0.7.0"]
  E --> F["verify 86 assets"]
  F --> G["gh release edit --draft=false --latest"]
```

## Steps that produced v0.7.0

1. `./build-all.sh` — 11 min under load, 6 targets + lipo, prints `done: <path>` per target and leaves 7 binaries in `dist/*/bin/busybox`.
2. Suites, each `nohup`ed with output to `/tmp`, polled with `tail`:
   - darwin: `./tests/$t.sh dist/darwin-arm64/bin/busybox`
   - linux: `docker run --rm -v "$PWD:/w:ro" -v /tmp/linout:/out almalinux:9 bash /out/run.sh`, with the script itself placed **inside the mounted output dir** — `/w:ro` cannot be written and the host `/tmp` is not visible unless mounted.
3. `python3` to set `VERSION` to `0.7.0` and rename `## Unreleased` → `## 0.7.0 — <date>`; the release body is the CHANGELOG section plus `NOTES.md` from `## Licences` onward, with the two `| ? |` arch cells replaced by `x86_64` and `aarch64`.
4. `./pack-release.sh` → `release/v1.39.0-aac079e/`, 86 files, `SHA256SUMS` 42 lines, `shasum -a 256 -c` all OK. Its printed `gh release create v1.39.0-aac079e` line is the **upstream** tag — use the project tag instead.
5. `gh release create v0.7.0 --draft … release/v1.39.0-aac079e/*` → verify `gh release view v0.7.0 --json assets --jq '.assets|length'` is 86, then `gh release edit v0.7.0 --draft=false --latest`.

`gh release view --json isLatest` is not a field; check Latest with `gh release list --limit 3`.

`platform-diff.sh` is not a per-binary suite: run `tests/platform-probe.sh` on each platform and pass the two probe files.

## Current surface

Darwin 286 applets, Linux 434 after this release (previously 276 / 424).
