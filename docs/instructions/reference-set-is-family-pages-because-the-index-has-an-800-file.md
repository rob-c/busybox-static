---
title: "The reference set is family pages, because the docs index has an 800-file budget"
kind: "instruction"
summary: "The reference is 22 family pages (566 applet sections) plus 19 components and 7 concepts; a per-applet file layout exceeded the docs index's 800-file budget and hid curated notes, and `--check` now gates coverage and file count."
tags: [reference, docs, index, generator, applets, families]
created: "2026-12-19T19:20:39.562Z"
updated: "2026-12-19T19:20:39.562Z"
---
The reference set now lives in 22 **family pages** instead of 566 per-applet files, because the per-applet layout broke the documentation index: `docs/` had reached 965 files against the indexer's 800-file budget, so the walk stopped inside `docs/reference/` and truncated the curated notes. After the change `docs/` holds 422 files, 392 of them indexed, and every applet section is still searchable.

```mermaid
flowchart LR
  S["src/*/*.c<br/>annotations, APIs, guards"] --> G["scripts/gen-reference-docs.py"]
  P["patches/*.patch"] --> G
  N["scripts/reference-notes.json<br/>101 curated notes + 16 family essays"] --> G
  G --> F["docs/reference/families/<dir>.md<br/>22 pages, 566 applet sections"]
  G --> I["applets/README.md · INDEX.md"]
  F -->|"one indexed doc each"| X["docs index (cap 800)"]
  G --> C["--check: coverage, front matter,<br/>docs/ file budget"]
```

## The five questions every section answers

`What it does` (usage text and exit codes), `How it does it` (the APIs the source reaches, the shared components, the platform split), `Why that is useful` (curated, or an honest "stock busybox, here are the patches that changed it"), `How it fails` (generated from the return codes and the `bb_error_msg_and_die`/`-F` paths), and `Where it fits` (the notes that use it as a command, plus siblings that link the same headers).

## Three defects this round fixed

- **The index budget.** 566 generated files consumed the indexer's 800-file allowance and pushed curated docs out. The gate now fails above 700 files under `docs/` and reports the indexed count on every run.
- **`_example_usage` leakage.** The usage extractor stopped at the first non-`//usage:` line, so an applet with `NOUSAGE_STR` dragged the *next* applet's example block into its own. It now stops at the next `#define`, and a placeholder yields no block at all.
- **Nonsense "shares components with".** Every applet links `libbb.h`, so the sibling list named half the family. It now counts only real headers and lists at most three.

## Regenerating and gating

```sh
python3 scripts/gen-reference-docs.py           # ~2-4 min: rewrites families/ + indexes
python3 scripts/gen-reference-docs.py --check   # applet names, family pages, front matter, file budget
```

Current: `applet names documented: 566 in 22 family pages`, `applets the binary can run: 397`, `files under docs/: 422, with front matter: 392 (index cap 800)`.
