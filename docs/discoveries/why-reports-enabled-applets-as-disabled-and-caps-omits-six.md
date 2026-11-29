---
title: "`why` reports enabled applets as disabled, and `--caps` omits six shipped tools"
kind: "discovery"
summary: "`busybox why` says \"disabled\" for enabled applets and \"unknown\" for patch-added ones, and `--caps` omits why/check/snapshot/patchcheck/bench/column; use --list, .config, prune/ and build.sh instead."
tags: [why, caps, discovery, agents, build-config]
created: "2026-11-28T20:28:13.609Z"
updated: "2026-11-28T20:28:13.609Z"
---
In this build (0.6.x, patches through 0031), the two commands an agent uses to discover capability both mislead: `busybox why` answers "disabled" for applets that are enabled and "unknown" for every applet the patch series added, and `busybox --caps --format json` advertises 20 features but omits `why`, `check`, `snapshot`, `patchcheck`, `bench` and `column`. Do not trust either when deciding what the binary can do.

## Reproduce

- `busybox --list | grep -x ls` prints `ls`, and `grep '^CONFIG_LS=' build/darwin-arm64/.config` prints `CONFIG_LS=y` — yet `busybox why ls` prints `disabled ls` / `symbol=CONFIG_LS` / `config: (no LS entry in .config)`. It is reading the wrong `.config` (or none) and has no applet→CONFIG map for patched applets.
- `busybox why peek` prints `unknown peek`; `peek` is compiled in (patch 0006).
- `busybox --caps --format json | grep -o '"features":\[[^]]*\]'` shows the 20-name list without `why`, `check`, `snapshot`, `patchcheck`, `bench`, `column`, although all six run.

## What to trust instead

- `busybox --list` for presence, `busybox <applet> --help` for options, and the build inputs for absence: `build/<target>/.config`, `prune/darwin-off.txt`, and the `EXTRA_CONFIG` array in `build.sh`.
- `peek --help` is current: `-l RANGE` (single range only, no `5:9,40:60`), `-a/-c/-r`, `-F` continuation, `-B` byte budget, `-M` size cap, `-R` batch JSON, `-p` preview, `-f/--format`. There is no `--diff HASH` yet.

```mermaid
flowchart LR
  Q["agent asks: does this binary have X?"] --> W["busybox why X"]
  Q --> C["busybox --caps"]
  W --> L["wrong: 'disabled'/'unknown'"]
  C --> M["partial: 20 of 26 features"]
  Q --> T["trusted: --list, .config, prune/, build.sh"]
```

## Fix direction

- `why`: compile the applet→`CONFIG_*` map in (or read the build's `.config`) and answer enabled / disabled / not-built with the file:line that disabled it.
- `--caps`: derive `features` from `ENABLE_*` macros rather than a hand list, add the six missing applets, and emit a per-agent-applet `tools` manifest (usage line, exit codes, schema version) for a skill/MCP layer to consume.
