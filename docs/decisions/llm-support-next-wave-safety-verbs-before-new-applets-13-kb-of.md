---
title: "LLM support, next wave: safety verbs before new applets (13 KB of budget left)"
kind: "decision"
summary: "Next LLM-support wave with 13.4 KB of budget left: check --timeout/--jobs first, then search --after and ignore-file support, json verbs, checkpoint gc, run --reap, and peek byte accounting."
tags: [llm, agents, roadmap, budget, check, search]
created: "2026-11-29T00:01:46.311Z"
updated: "2026-11-29T00:01:46.311Z"
---
The implemented LLM-support set (24 tools in `--caps --tools`) leaves about 13.4 KB of the 5 % binary budget: darwin-arm64 is 973,472 bytes against a 986,866-byte ceiling. The next wave should therefore be small, safety-first verbs on existing tools rather than new applets, and the two hard gaps found by inspection are that `check` has no per-case deadline (a hung case hangs the whole verification loop) and that `search` cannot resume a budget-truncated result (`--max-matches/--max-bytes` stop, but there is no `--after`).

## Ranked next additions

- `check --timeout SECS` and `--jobs N` (~2 KB): kill a case that exceeds the deadline (report `status:"timeout"`), run independent cases in parallel. This is the only item that protects an unattended loop from hanging forever.
- `search --after PATH:LINE` (~1 KB): a continuation cursor, so a truncated result is resumable like `files --after` and `peek --from-byte`.
- `.gitignore`-lite for `search` and `files` (~2.5 KB shared): read ignore patterns from the repo root and skip `node_modules`/`build` noise without the caller enumerating excludes.
- `json --keys`, `--length`, `--has PATH`, `--slurp` (~1.5 KB): NDJSON to array and cheap assertions, reusing `libbb/json_read.c`.
- `checkpoint gc [--keep N|--older-than S]` (~1 KB): the store otherwise grows forever.
- `peek --bytes A:B` and counting only content in `shown_bytes` (~1 KB): today `shown_bytes` includes the `N | ` prefix while `next=--from-byte` is content-relative, which invites an off-by-four in a caller's arithmetic.
- `run --reap R` (~1.2 KB): kill the recorded process group of an abandoned run; `--prune` only deletes finished artifacts.

## Rejected, unchanged

MCP server, daemons, token counting, embeddings/AST, watchers, JSON Schema, YAML/TOML, a `jq` clone, `git`/`make`, sandboxing, `run --retry`, and a second diff summariser (`diffstat` exists). `sh -n` already validates scripts; that is a docs note, not an applet.

```mermaid
flowchart LR
  B["budget: 13.4 KB left"] --> S["safety: check --timeout"]
  S --> R["retrieval: search --after, ignore files"]
  R --> D["data: json verbs"]
  D --> H["housekeeping: checkpoint gc, run --reap"]
  H --> P["polish: peek byte accounting"]
```
