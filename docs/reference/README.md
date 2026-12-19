---
title: "Reference — every applet, component and concept"
kind: "instruction"
summary: "The front door to the reference set: 566 applet names in 22 family pages, 19 components, 7 concepts, each answered as what it does, how it does it, why that is useful, how it fails and where it fits."
tags: [reference, applets, components, concepts, docs]
---

# Reference

Documentation for everything in this tree, in a shape the documentation index can
actually see. Each item answers the same questions in the same order:

| question | what the page says |
|---|---|
| **What it does** | the observable surface: the applet's own usage text, options, formats, exit codes |
| **How it does it** | the mechanism: the syscalls and APIs the source reaches, the shared components it links, how the platforms split |
| **Why that is useful** | the reason the surface is shaped that way, and the trap it avoids |
| **How it fails** | what an error looks like here, and what it never does silently |
| **Where it fits** | the notes that use it, and the siblings that share its components |

## What is in here

| directory | contents | start with |
|---|---|---|
| [`INDEX.md`](INDEX.md) | every family, component and concept in one table | the table |
| [`families/`](families/miscutils.md) | **22 pages, one per source directory**, each a whole document: why the family exists, how its applets are built, then a section per applet with all five questions | [`families/miscutils.md`](families/miscutils.md) (the agent belt), [`families/coreutils.md`](families/coreutils.md) |
| [`applets/README.md`](applets/README.md) | the flat index: one row per applet name, with family, one-line description and fork ownership | the table |
| [`components/`](components/README.md) | the 19 shared pieces: libbb additions, JSON, SIMD search, tree-sitter, darwin_lazy, TLS, HTTP, the walker, the build system, the patch series, the tests, coverage | [`components/libbb-agent-additions.md`](components/libbb-agent-additions.md) |
| [`concepts/`](concepts/README.md) | the 7 contracts that cross applet boundaries: exit codes and formats, schemas, safety rules, the proving model, harness integration, the platform matrix, extension points | [`concepts/safety-rules.md`](concepts/safety-rules.md) |

**566 applet names, 101 of them this fork's**, across 22 family pages; 397 are built
into the Darwin binary and each section's header says whether this build has it.

## Why one page per family, not one per applet

A page per applet was the first version, and it broke the documentation index: 566
files pushed `docs/` past the indexer's 800-file budget, which silently stopped it
before the curated notes — the opposite of making things findable. Twenty-two family
pages hold the same content (the whole per-applet section, all five questions),
stay searchable (`docs_lookup({query: "clip"})` finds the section inside
`families/miscutils.md`), and leave the index room for the 368 curated notes that
carry the measurements.

## How this set is produced

Nothing in the generated pages is invented. Usage text, config help, the API
vocabulary in *How it does it*, JSON schema numbers, platform guards, the patch
list, the covering tests and the related notes are read out of the tree by
`scripts/gen-reference-docs.py`; the judgement — *why* a tool exists, what it is
for, and what its family means — comes from `scripts/reference-notes.json`, which is
hand-written and reviewed like code.

```sh
python3 scripts/gen-reference-docs.py           # rewrite families/ and the indexes
python3 scripts/gen-reference-docs.py --check   # the completeness gate, writes nothing
```

The gate asserts four things: every applet the built binary can run has a section in
its family page, every family page exists and carries front matter, every applet the
source declares is documented exactly once, and `docs/` stays small enough (422
files) that the index never truncates.

## Where the rest of the documentation lives

| tree | question it answers |
|---|---|
| `docs/rules/` | what must never be done |
| `docs/gotchas/` | what bit someone, with the measurement |
| `docs/instructions/` | how to do a class of work here |
| `docs/decisions/` | the choice that was made and the option rejected |
| `docs/discoveries/` | the thing that does not behave as its name suggests |
| `docs/architecture/` | how the pieces fit together |
| `APPLETS-AND-RECIPES.md` | a cookbook: commands for each family of applet |
| `CAPABILITIES-VS-STOCK.md` | what this binary does that upstream busybox does not |

## Limits, stated

A generated *How it does it* for a stock applet summarises the APIs the file reaches;
it is not a walkthrough of its algorithm, and where the fork changed that applet the
patch list in the header is the precise record. Capability notes describe the Darwin
build measured here, with cross-target rows coming from the source's own guards and
[the platform matrix](concepts/platform-matrix.md) saying which are implemented rather
than planned. A page describes the code at the commit that generated it: the patch
list is what makes an out-of-date page detectable, since `--check` proves coverage,
not freshness.
