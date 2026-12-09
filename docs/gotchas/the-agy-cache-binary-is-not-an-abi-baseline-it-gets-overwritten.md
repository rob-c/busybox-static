---
title: "The agy cache copy is not a stable A/B baseline: it can be replaced mid-session"
kind: "gotcha"
summary: "The agy cache copy of busybox gets replaced in place, so an A/B against it can silently compare one binary with itself; pin the release asset instead."
tags: [bench, ab-testing, release-assets, gh, baseline]
created: "2026-12-09T01:55:11.723Z"
updated: "2026-12-09T01:55:11.723Z"
---
Comparing a new build against `~/.cache/agy-managed-tools/bin/busybox` looks free and is a trap: in one session that file was replaced by the new build at 01:29 while the A/B was being set up, so both arms measured the same binary and every difference collapsed to +-2% noise — which reads exactly like "the new build changed nothing". The give-away is byte-identical size, identical `--caps`, identical dylib and initializer counts, and a suite board that matches check for check.

## Pin the baseline to an immutable artifact

```sh
gh release download v0.8.2 -R rob-c/busybox-static \
  -p 'busybox-static-*-darwin-universal*' --clobber
mkdir -p /tmp/pibbx/old082 && cp busybox-static-*-darwin-universal /tmp/pibbx/old082/busybox
sha256sum /tmp/pibbx/old082/busybox     # ae73b7a5... for 0.8.2
```

Two things that bite even then: a copy must be named `busybox` (multicall dispatches on argv[0], so `bbx-0.8.2 peek` dies with "applet not found"), and the banner has to be read from the copy about to be measured, not from an `ls -la` taken an hour earlier.

## How to tell the arms apart

`sha256sum` both files immediately before and after the run, and check the arms differ on something structural — 0.8.2 has 311 applets and no `lua --server`; 0.9.0 has 310 and does.

```mermaid
flowchart TB
  A["baseline: ~/.cache/agy-managed-tools/bin/busybox"] --> B["overwritten by the new install mid-session"]
  B --> C["A/B measures one binary twice"]
  C --> D["+-2% on every row, read as 'no change'"]
  E["baseline: gh release download v0.8.2 asset"] --> F["sha256 pinned, read-only"]
  F --> G["real deltas: 2x on run, 24x on in-shell applet loops"]
```
