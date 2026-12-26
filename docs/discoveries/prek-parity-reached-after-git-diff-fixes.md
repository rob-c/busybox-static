---
title: "Parity reached: preamble prek agrees with upstream 7/7 after three git fixes"
kind: "discovery"
summary: "`tests/parity-prek.sh` now reports 7 agreed / 0 differed after fixing `git diff --raw -z --diff-filter`, rev-parse argv order and `prek validate-config` — and the harness itself had two bugs that looked like product differences."
tags: [parity, prek, git, diff-filter, raw, harness]
created: "2026-12-23T02:55:18.965Z"
updated: "2026-12-23T02:55:18.965Z"
---
Parity is reached on the measured surface: `tests/parity-prek.sh` now reports **7 agreed, 0 differed** between upstream `prek` and `busybox prek`. Getting there took three fixes in the `git` applet and one in `prek`, all found by running the two binaries against the same repository.

## What parity found this round

With `rev-parse` fixed, upstream prek asked for the next call and exposed the diff side:

```text
git diff --raw --no-renames --no-relative -z --diff-filter=d --cached
```

- **`-z`** now terminates name and raw records with NUL in git's exact layout: `A\0path\0`, `R100\0old\0new\0`, `:000000 100644 <oid> <oid> A\0path\0`.
- **`--raw`** emits the colon-prefixed record.
- **`--diff-filter`** follows git's semantics — uppercase includes, lowercase excludes. The first cut inverted it and produced no output at all, which is the kind of bug that a "does the flag exist" check never finds.
- `--no-renames`, `--no-relative`, `--no-ext-diff`, `--ignore-submodules` are accepted because those are already the only behaviours here.
- **`prek validate-config`** in a directory with no config now prints `warning: no .pre-commit-config.yaml to check` and exits 0 like upstream; dying with status 2 made the command unusable in a plain directory.

## The harness had bugs too

Two, both mine, and both instructive:

1. It **appended a hook to a finished YAML**, so both binaries saw an invalid config — the comparison measured the parser, not the run.
2. It compared **`list --json`**, a flag upstream 0.6.2 does not have.

A harness that invents the other side's contract produces differences that belong to the harness. The corrected version uses plain `list` on both sides and builds each fixture from scratch.

```mermaid
flowchart TD
    A["prek run"] --> B["busybox git rev-parse --git-path"]
    B --> C["busybox git diff --raw -z --diff-filter=d"]
    C --> D{"records match git's layout?"}
    D -->|no| E["upstream prek: 'Failed to collect files'"]
    D -->|yes| F["hooks run, 7/7 comparisons agree"]
```

## Measured

```text
syntax: 120 passed, 0 failed
prek-bd: 48 passed, 0 failed
parity-prek: 7 agreed, 0 differed
```

Seven comparisons: a passing hook (exit status and reporting), a file-filtered hook (exit and reporting), a failing hook's exit status, `validate-config`'s exit status, and the hook-id listing from `list`.

This is the first evidence that `busybox prek` behaves like `prek` rather than merely offering the same verbs — and the mechanism that got there (run both, compare outcomes) is reusable for `bd`, `shellcheck` and `gh`.
