---
title: "The reference set: generated from source, gated both ways"
kind: "instruction"
summary: "`docs/reference/` holds 591 generated pages (562 applets, 19 components, 8 concepts) each answering what/how/why; `scripts/gen-reference-docs.py --check` gates completeness in both directions, and the hand-written judgement lives in `scripts/reference-notes.json`."
tags: [docs, reference, generator, applets, components, concepts]
created: "2026-12-19T15:06:06.567Z"
updated: "2026-12-19T15:06:06.567Z"
---
`docs/reference/` is a generated, verified documentation set for every item in the tree: 562 applet pages, 19 component pages and 7 concept pages, each answering **what it does**, **how it does it** and **why that's useful** in that order. The facts are extracted from the source; only the judgement is hand-written, in `scripts/reference-notes.json`.

```mermaid
flowchart LR
  A["src/**/*.c<br/>//config: //applet: //kbuild: //usage:"] --> G["scripts/gen-reference-docs.py"]
  B["patches/*.patch<br/>(touched files + titles)"] --> G
  C["tests/*.sh, docs/**/*.md<br/>(name used as a command)"] --> G
  D["scripts/reference-notes.json<br/>hand-written why/how"] --> G
  G --> E["docs/reference/applets/<name>.md<br/>562 pages"]
  G --> F["docs/reference/INDEX.md<br/>one row per applet"]
  H["--check"] --> I["every runnable applet has a page<br/>every page has a source"]
```

## What a page contains

A header table (`source`, `ownership: this fork | stock busybox`, `config`, `install dir`, `fork patches`, `tests`, `runnable here`), then the three sections, then links to every `docs/` note that uses the applet **as a command**. That last rule matters: a bare word match makes `run` and `test` match 120 files, so the matcher requires `busybox X`, `$BB X`, `bb X`, `X --flag` or `` `X` ``.

## Two things the generator taught me

- **`APPLET(name,l,s)` and `APPLET_ODDNAME(name,main,l,s,help)` do not have the same argument positions.** Reading `parts[4]` unconditionally looked up a help name of `BB_DIR_USR_BIN` for every plain applet, so 400 pages had no usage text and no error to say why. `APPLET_SCRIPTED` was missing from the alternation entirely, which left `mim` and `nologin` without pages — the completeness gate is what caught it.
- **The gate is the point.** `--check` asserts both directions (a runnable applet without a page, a page without a source), so the set cannot silently go stale when an applet is added or removed.

## Regenerating

```sh
python3 scripts/gen-reference-docs.py           # rewrite applets/ + INDEX.md
python3 scripts/gen-reference-docs.py --check   # completeness gate, no writes
```

A full run is ~2.5 minutes (it greps 173 test suites and 362 notes per applet); `--check` reuses that work. The generated tree is 132k words across 592 files with 3,328 relative links, all verified to resolve.

## Where it sits

`docs/reference/` answers *per item*. The other trees answer *per question*: `docs/rules/` what must never happen, `docs/gotchas/` what bit someone, `docs/instructions/` how to do a class of work, `docs/architecture/` how the pieces fit. `APPLETS-AND-RECIPES.md` is the cookbook; the reference is the dictionary.
