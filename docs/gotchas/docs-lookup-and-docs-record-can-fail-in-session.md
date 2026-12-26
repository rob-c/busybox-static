---
title: "docs_lookup and docs_record can fail in-session — write and mine docs/ by hand"
kind: "gotcha"
summary: "Both pi docs tools errored with \"Cannot read properties of undefined (reading 'replace')\" on every call shape; docs/ itself was intact, so read it with rg and write doc files directly."
tags: ["docs_lookup", "docs_record", "pi", "docs", "rg", "fallback", "tool-bug"]
created: "2026-12-26T03:39:05Z"
updated: "2026-12-26T03:39:05Z"
---

During the session that launched the agent-first audit (2026-12-26), both pi docs tools errored on every call shape: `docs_lookup({kind:"rule"})`, `docs_lookup({query:"agent-first low latency design"})`, `docs_lookup()` with no arguments, and `docs_record({kind:"gotcha", ...})` each returned `Cannot read properties of undefined (reading 'replace')` and produced nothing. The docs/ tree itself was intact — the 437-doc index was injected into the session correctly — so this was the tool layer failing, not lost or corrupted data.

## What to do instead

- **Reads:** search the markdown directly with `rg -l -i '<keyword>' docs/` and then read the hits. The index that `docs_lookup` would print is already injected into the session prompt, so the kind breakdown (rules/instructions/gotchas/discoveries/decisions/architecture) is known without calling it.
- **Writes:** create the doc file by hand with the write tool, matching the existing front-matter exactly — `title`, `kind`, `summary`, `tags`, `created`, `updated` between `---` fences, then the body with a plain paragraph first and at least one `## ` section. Copy the shape from a recent doc in the target directory and take the timestamp from `date +%Y-%m-%dT%H:%M:%SZ`.
- **Layout:** `docs/{architecture,decisions,discoveries,gotchas,instructions,reference}/` plus top-level `docs/CAPABILITIES-VS-STOCK.md`, `docs/APPLETS-AND-RECIPES.md`, `docs/README.md`. Rule docs live in `docs/rules/`.
- Docs without a `kind:` front-matter never appear in lookup results anyway (`docs/reference/components/*.md` and its siblings); `rg` is the only way to find those regardless of whether `docs_lookup` is healthy.
