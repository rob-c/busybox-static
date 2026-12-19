---
title: "Update the reference layer, not the dated records"
kind: "instruction"
summary: "When the code moves, re-measure and update the reference docs (README, CAPABILITIES, RECIPES, contract, index) — never rewrite the dated per-round notes, and never carry forward a number you did not just count."
tags: [docs, reference, stale, counts, index, maintenance]
created: "2026-12-15T14:59:20.463Z"
updated: "2026-12-15T14:59:20.463Z"
---
The project's docs have two strata, and they age differently. The per-round notes under `docs/{rules,architecture,decisions,instructions,gotchas,discoveries}/` are dated records — their internal suite counts ("net-tools 67/0/1 at the time") are history and must not be rewritten. The reference layer — `README.md`, `docs/CAPABILITIES-VS-STOCK.md`, `docs/APPLETS-AND-RECIPES.md`, `BUSYBOX-CONTRACT.md`, `AGENT-FEATURES.md`, `docs/README.md` (the index), `RELEASING.md` — claims to describe the present, so it drifts every time the code moves and must be re-measured, not estimated.

## What this pass corrected

After the 0.10.0 release plus the SSH/IR/fetch rounds, every measured number in the reference layer was two generations stale: patches "84 (0001–0084)" vs. 145 on disk; applets "477/329/459/310" vs. measured 503 (linux-arm64 in-container `--list`), 356 (darwin `--list`), 351 (darwin-pure, built and counted); "`--caps` features 84/64" vs. the 56 the binary actually prints; "14 tree-sitter languages" vs. 53; "52/68 test suites" vs. 169 files in `tests/`; "170+ engineering notes" vs. 305. The only correct method was to measure each one (`busybox --list | wc -l`, parse `--caps`, `ls patches/ | wc -l`, `ls tests/`) before writing it.

## How to keep the index honest

`docs/README.md` is a generated artifact: every indexed note carries `title`/`kind`/`summary` front matter, so the whole per-kind section list can be rebuilt from front matter in one script (skip the flagship guides — they live in Core guides). The two flagship guides also got front matter (`kind: architecture` for CAPABILITIES, `kind: instruction` for RECIPES) so the lookup index sees them too.

## One dated stamp stays

`BUSYBOX-CONTRACT.md`'s "verified against the 0.9.0 tree" line is a statement about a past capture, so it stays; the current state goes in a note right after it (what grew, and that the plugin's everyday `run`/`peek`/`replace` calls exercise the fields against the current binary). Same rule as the round notes: never falsify a dated claim to make it look current — date the new claim instead.

```text
code moves ──> two doc strata age differently

  dated records (per-round notes)        reference layer (README, CAPABILITIES,
    keep their old numbers — they         RECIPES, CONTRACT, AGENT-FEATURES,
    are snapshots of when written    ──>   docs/README index, RELEASING)
                                           re-measure: --list | wc -l, --caps,
                                           ls patches/ | wc -l, ls tests/ — then write
```
