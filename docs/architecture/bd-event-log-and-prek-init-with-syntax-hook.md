---
title: "`bd` provenance and doctor, `prek init` with a syntax hook, `syntax --staged`"
kind: "architecture"
summary: "`bd` gained an append-only event log and a doctor that gates CI; `prek` gained init/prepare-hooks/self and a `language: busybox-syntax` hook; `syntax` gained --staged and -q."
tags: [bd, prek, syntax, provenance, hooks, staged]
created: "2026-12-23T00:03:35.753Z"
updated: "2026-12-23T00:03:35.753Z"
---
Round two of `bd`/`prek` and two additions to `syntax`: `bd` now keeps an append-only event log and can audit its own store, `prek` can initialise a repository and run the syntax engine as a hook, and `syntax --staged` checks exactly the files a commit would carry.

## What was added

- **`bd provenance [ID]`** — `.beads/events.jsonl`, one JSON line per mutation (`create`, `update`, `close`, `set-state`, `unclaim`). An append-only trail is the one thing a file store can offer that a database cannot undo.
- **`bd doctor`** — duplicate ids, dangling deps, self deps, untitled rows, cycles; exits non-zero when the store needs repair, so it can be a CI gate.
- **`bd state` / `bd set-state`** — state kept as `state:<name>` labels, listable across the store.
- **`bd unclaim`, `bd comments`, `bd edit`** — release an in-progress issue, list comments, and a non-interactive edit (no `$EDITOR`).
- **`bd --caps` now lists all 39 verbs.** A stale caps list is worse than none: the provider switch acts on it.
- **`prek init`** — writes `.pre-commit-config.yaml` (only if absent) with a `language: busybox-syntax` hook and installs the git hook.
- **`prek prepare-hooks`** — the honest answer: no environments to prepare, plus a list of the hooks that *would* need one.
- **`prek self`** — version, binary path, resolved git, cache dir, supported languages.
- **`language: busybox-syntax`** — a hook that runs `bb_syntax_check()` in-process over that hook's file selection, using the same engine and the same `file:line:col` formatting as the standalone applet.
- **`syntax --staged`** — the index, via `git diff --cached --name-only --diff-filter=ACMR` with git resolved from absolute system dirs only; **`-q`** reports only failures.

```mermaid
flowchart TD
    A["prek run"] --> B{"hook language"}
    B -->|busybox-syntax| C["bb_syntax_check() over selected files"]
    B -->|system/script| D["exec entry (absolute path)"]
    B -->|python/node/...| E["REFUSED, run exits 1"]
    C -->|error| F["SYNTAX file:line:col, FAILED"]
    F --> G["exit 1, hooks after it do not run"]
    H["syntax --staged"] --> C
```

## The trap that bit twice

`store_write()` sorts the issue array, so a `struct bd_issue *` taken before it points at whichever record the qsort moved into that slot. `bd create` printed a wrong id in the first round; in this one it logged **another issue's title** into the event. The fix both times is the same: copy the fields you need before writing.

## How to use it

```sh
busybox prek init                  # config + hook, safe to run twice
busybox syntax --staged            # what the commit will carry, before it does
busybox bd doctor                  # store integrity, non-zero when broken
busybox bd provenance bd-1a2b3c    # the audit trail for one issue
busybox prek prepare-hooks         # what this binary cannot prepare, by name
```

`tests/syntax.sh` is 49 checks (was 31); `tests/prek-bd.sh` stays 46/46. Patch `0200` also carries a concurrent session's `prek` refactor (`hook_uses_builtin`, colour, dry-run) that was in the working tree when the delta was taken — the patch is the file delta from post-0199, and its header says so.
