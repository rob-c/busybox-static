---
title: "Plan docs' patch-numbering and inventory claims go stale"
kind: "gotcha"
summary: "Root *-PLAN.md docs that say \"target patches start at 00NN\" or \"already in tree: N things\" go stale and can cause patch-number collisions — keep the dated line and add a dated landed-note naming the command that proved it."
tags: [docs, plans, patch-numbering, stale, maintenance]
created: "2026-12-15T15:07:24.681Z"
updated: "2026-12-15T15:07:24.681Z"
---
The plan docs in the repo root (`*-PLAN.md`, `FAST-GREP-STRATEGY.md`, `GAP-CLOSURE-PLAN.md`, …) carry two kinds of claims that age differently. Their analysis and numbers are dated records — leave them. But two specific shapes go from true to actively misleading, and both bit during the 2026-12-15 doc sweep:

## The two stale shapes

1. **Forward-looking patch-numbering claims** — "`0001`–`0083` are landed, target patches below start at `0084`" (MUSCLE-MEMORY-PARITY-PLAN.md), "target patches start at `0112`" (NAMESPACE-JAIL-PLAN.md). Read today, they invite patch-number collisions: 0145 patches exist. Fix: keep the dated line, add a `> **Landed (date):** …` note right below saying what shipped where and that nothing in the plan is still a target.
2. **"Already in tree:" / "currently returns 0" inventory claims** — "tree-sitter (14 languages)" in ONE-BINARY-LLM-PLAN.md:42, "outline returns 0 definitions on Haskell/SQL/…" in GAP-CLOSURE-PLAN.md. Fix the same way: date a correction note above the paragraph rather than rewriting the record.

## Verify before you date a correction

The GAP-CLOSURE note only says "closed for `outline`" because I ran it: `busybox outline` on a Haskell module returned 3 definitions, on SQL 2, and `grep -c 'strcmp(lang' src/miscutils/outline.c` returned 0 — the hardcoded 14-language list is gone. `index` and `ast def` I did not re-verify, so the note tells the next reader to check before quoting the stale paragraph. Never mark a plan item landed on the strength of the patch list alone — the binary is the arbiter.

```text
plan doc ages two ways
                                        ┌─ dated analysis ──> leave it, it is history
  *-PLAN.md written at patch 0083 ──────┤
                                        └─ forward claims ─┬─ "targets start at 0084"
                                                            └─ "already in tree: 14 langs"
                                     goes stale silently ───> date a Landed-note beside it,
                                                            naming the command that proved it
```
