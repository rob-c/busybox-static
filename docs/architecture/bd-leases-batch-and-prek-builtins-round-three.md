---
title: "`bd` leases and batch, four more builtin hooks, and `syntax -r`"
kind: "architecture"
summary: "`bd` gained heartbeat/reclaim/orphans/history/batch and `list --sort`; `prek` gained check-symlinks, forbidden-files, fix-byte-order-marker and check-toml; `syntax -r` walks a tree."
tags: [bd, prek, syntax, builtin-hooks, leases, batch]
created: "2026-12-23T00:16:59.899Z"
updated: "2026-12-23T00:16:59.899Z"
---
`bd` now models leases and bulk work (heartbeat, reclaim, orphans, history, batch, `list --sort`), `prek` gained five builtin hooks that need no runtime, and `syntax -r` walks a checkout instead of a single file. All three answer the same question from different directions: what needs fixing before this runs.

## bd

- **`heartbeat ID`** — bump `updated_at` and move `open` → `in_progress`. A lease is the only cheap way to say "a worker owns this right now" in a file store.
- **`reclaim [--older-than SECS]`** — `in_progress` back to `open` and clear the assignee, so a dead worker's issue does not look permanently taken.
- **`orphans`** — open issues with no dependencies and nothing depending on them: the work nobody has sequenced.
- **`history ID`** — the per-issue slice of `.beads/events.jsonl` (alias of `provenance`).
- **`batch`** — NDJSON ops on stdin (`{"op":"create","title":…}`, `{"op":"close","id":…,"text":…}`, `{"op":"note","id":…,"text":…}`), one process for many mutations, `N applied, M rejected`, exit 1 on any rejection.
- **`list --sort id|priority|updated`**.

## prek builtins (no runtime required)

| id | catches |
|---|---|
| `check-symlinks` | a symlink whose target does not resolve |
| `forbidden-files` | `.DS_Store`, `.orig`, `.rej`, `.swp`, `.swo`, `.pyc`, and paths under `__pycache__/` or `.egg-info/` |
| `fix-byte-order-marker` | a UTF-8 BOM (strips it; honours `--dry-run`) |
| `check-toml` | unbalanced `[`/`{` and an unterminated string, with a line number |

## Two bugs the tests caught

- **`check-symlinks` could never fire.** `run_builtin_on_file()` opened with `if (stat(path, &st) != 0 || !S_ISREG(st.st_mode)) return 0;` — and a broken symlink is exactly a failed `stat`. The name-based and link-based checks now run *before* that gate.
- **`syntax -r .` only looked one level deep** and missed `./sub/b.py`. It now does a bounded depth-first walk with a 64-entry stack, so nested scripts are checked.

```text
$ busybox syntax -r .
ok      lua      ./c.lua
ok      bash     ./a.sh
error   python   ./sub/b.py:1:0  ./sub/b.py:1: invalid syntax
3 file(s): 1 error(s), 0 could not be checked                            exit 1
$ printf '{"op":"create","title":"via batch"}\n{"op":"nope"}\n' | busybox bd batch
bd-4dac61
2 applied, 1 rejected                                                    exit 1
```

Tests: `tests/syntax.sh` 65 checks (was 49), `tests/prek-bd.sh` 46/46. Patch `0201`. Still absent by design: no per-hook language environments (`language: python` stays REFUSED), no Dolt sync, no `gate`/`merge-slot` workflows.
