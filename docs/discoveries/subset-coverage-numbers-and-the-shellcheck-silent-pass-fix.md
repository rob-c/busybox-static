---
title: "Subset coverage is now a number — and shellcheck was silently passing without its grammar"
kind: "discovery"
summary: "Measure the four subsets with tests/subset-coverage.sh (gh 8/43, prek 7/14, bd 18/120, shellcheck 5/8) — and note that shellcheck silently exited 0 without its grammar sidecar until it was fixed to exit 2."
tags: [shellcheck, gh, bd, prek, coverage, treesitter, exit-codes]
created: "2026-12-22T23:10:14.834Z"
updated: "2026-12-22T23:10:14.834Z"
---
The four "absorbed as subset" applets now have numbers instead of a category: `gh` 8/43 commands, `prek` 7/14, `bd` 18/120, `shellcheck` 5/8 codes on a differential corpus. Measuring them exposed a real defect — `shellcheck` exited **0** with no findings when the tree-sitter sidecar was missing, which is indistinguishable from a clean script — and that is fixed.

## The measurement, and how to re-run it

```sh
BB=build/darwin-arm64/busybox bash tests/subset-coverage.sh         # table
BB=build/darwin-arm64/busybox bash tests/subset-coverage.sh --json  # schema 1
```

It reads the upstream binary's own `--help` listing (looked up in `$UPSTREAM_DIR`, default `~/.pi/agent/bin`) against our applet's `--caps`, and prints covered/total with the missing names. A missing upstream binary reports *unknown*, never full coverage.

`shellcheck` is counted differently and the reason matters: the upstream binary is a stripped Haskell build where `SCxxxx` is not a literal string, so `strings | grep -oE 'SC[0-9]{4}'` found 3 codes and produced a meaningless ratio. The harness runs both binaries over a small corpus and compares the codes each reports. That corpus run is also what revealed the silent-pass bug.

## The defect and its fix

```text
$ busybox shellcheck -f gcc a.sh                    # no sidecar: no output, exit 0  ← was
shellcheck: bash grammar unavailable (libbb_grammars sidecar not found; set
BB_GRAMMARS=/path/libbb_grammars.dylib)                                         exit 2
$ BB_GRAMMARS=~/.../libbb_grammars.dylib busybox shellcheck -f gcc a.sh
a.sh:3:6: info: Double quote to prevent globbing and word splitting. [SC2086]   exit 1
```

The AST rules are most of what this applet checks, and the grammar is loaded from next to the binary or `BB_GRAMMARS`; without it only the lexical pass ran, and it found nothing on a script with four real defects. Exit **2** now means "could not analyse", deliberately distinct from 1 ("findings") and 0 ("clean"), so a missing sidecar can never look like a passing lint.

```mermaid
flowchart TD
    A["shellcheck FILE"] --> B{"bb_ts_resolve_lang('bash')"}
    B -->|grammar| C["AST pass + lexical pass"]
    B -->|NULL| D["degraded: stderr reason"]
    C --> E{"findings?"}
    E -->|yes| F["print, exit 1"]
    E -->|no| G["exit 0"]
    D --> H["still print lexical findings, exit 2"]
```

## What the numbers say about the plan

- **`bd` at 18/120 is the weakest claim** of the four: the missing commands include the workflow verbs an agent leans on (`assign`, `note`, `link`, `label`, `todo`). It is a local issue file with beads syntax, not beads; the 138 MB saving is real only where the JSONL core is enough.
- **`prek` at 7/14 is fine**: the missing half is environment management (`exec`, `prepare-hooks`, `try-repo`, `update`) that this binary deliberately does not do.
- **A ratio is a floor, not parity**: `gh pr merge` existing in both says nothing about accepted flags; `SC2086` from both says nothing about identical line and column. Only same-input/same-output differential tests answer that, which is governance invariant 3.

Wire the same probe into the provider switch: `<applet> --caps` for the surface, the upstream binary's `--help` for the denominator, and a corpus run for behaviour.
