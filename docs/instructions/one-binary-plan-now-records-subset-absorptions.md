---
title: "ONE-BINARY-LLM-PLAN.md now records the four subset absorptions and the four that stay"
kind: "instruction"
summary: "Update ONE-BINARY-LLM-PLAN.md from measurements before editing it: tiers 0–3 are shipped, four tier-4 tools are subsets (each with `--caps`), four stay standalone — and escape `|` inside table cells."
tags: [plan, absorption, caps, shellcheck, gh, prek, bd, markdown]
created: "2026-12-22T23:02:34.275Z"
updated: "2026-12-22T23:02:34.275Z"
---
`ONE-BINARY-LLM-PLAN.md` now describes what the tree actually ships: tiers 0–3 are absorbed, four of the original tier-4 eight are absorbed as *subsets*, and only `duckdb`, `ruff`, `uv`, `mise` remain standalone. Patch `0197-plan-post-subset-reality.patch` carries the edit and `patchcheck` accepts it (`checked=197 bad=0`).

## What changed in the plan, and why

- **Scorecard split into three rows.** `4a` = absorbed as a subset (`shellcheck`, `gh`, patch 0196), `4b` = absorbed in part (`prek`, `bd`, patches 0195+0196), `4c` = keep standalone (`duckdb`, `ruff`, `uv`, `mise`). The old single tier-4 row claimed eight tools stay external, which was already false.
- **Bottom line recomputed from measurements**: 14 fully absorbed (~217 MB, ~530 KB added); 4 subsets worth up to 224 MB more (76 MB `shellcheck`+`gh`, 148 MB `prek`+`bd`), *conditional on the repository not needing what each `--caps` refuses*; 4 standalone.
- **New §5.2** documents the two applets added by patch 0196 from their own `--caps`: `shellcheck` (`sh|bash|dash|ksh`, `-S`/`-e`/`-i`, formats `tty`/`gcc`/`json`/`json1`/`quiet`/`diff`, engine `treesitter-bash+lexical`, directives `disable`/`shell`) and `gh` (`auth`/`api`/`pr`/`issue`/`release`/`run`/`repo`/`search`, `--json`/`--jq`/`-R`, refusing `browser-oauth`, `graphql-extensions`, `codespace`, `copilot`).
- **§5.1 gained the 0196 verbs**: `bd` `--version`, `q`, `reopen`, `comment`, `search`/`query`, `graph`, `--readonly`, RGB; `prek` `--version`, `list`, `validate-manifest`, `cache`, `language: fail`, `pygrep`, nine built-in hooks, Win32 guards.
- **Roadmap** gained `Wave E.1 (Shipped)` and `Wave F (Residual, not planned)`; **governance** now names `CONFIG_BD`, `CONFIG_PREK`, `CONFIG_SHELLCHECK`, `CONFIG_GH` in the `--caps` invariant and adds two rules: a partial absorption must report its own gaps in JSON from the applet itself, and a refusal is `exit 1`, never a pass.
- **Status line under the premise** records that `busybox --list` answers `yes` for all fourteen tier 0–3 names today, so the original size estimates stay auditable instead of reading as current fact.

## Two traps in editing this file

- **A bare `|` inside a table cell splits it.** `language: system|script` renders as two cells and the row shifts; every one is now escaped `\|`. Verify with a per-table cell-count check — all four tables report a single count.
- **The plan is a tracked file, so an edit needs a patch like anything else**: `git diff -- ONE-BINARY-LLM-PLAN.md` piped into `patches/0197-…` with a prose header, then `git apply --check -R` to prove the patch is exactly the working-tree delta.

```mermaid
flowchart LR
    T0["tiers 0-3 (14 applets)"] --> S["absorbed, all 14 answer --list yes"]
    T4["tier 4 (8 tools)"] --> A["4a subset: shellcheck, gh"]
    T4 --> B["4b in part: prek, bd"]
    T4 --> C["4c standalone: duckdb, ruff, uv, mise"]
    A --> G["provider reads <applet> --caps"]
    B --> G
    C --> U["stays upstream, unconditionally"]
```

## What the plan still does not have

A per-applet coverage *number* — "shellcheck implements N of upstream's M rules" would be better than a list of families, and the same for `gh`'s REST endpoint coverage. Both are measurable (`shellcheck --list-rules` against `--caps`), and neither is done.
