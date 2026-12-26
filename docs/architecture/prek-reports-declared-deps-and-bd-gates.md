---
title: "`prek` reports declared dependencies; `bd` gains gates and a markdown export"
kind: "architecture"
summary: "`prek` now prints `additional_dependencies` as not-installed and warns on `minimum_pre_commit_version`; `bd` gained gate add/rm/list, label rm and a markdown export."
tags: [prek, bd, additional-dependencies, gates, json, stdout]
created: "2026-12-23T00:31:38.968Z"
updated: "2026-12-23T00:31:38.968Z"
---
`prek` no longer accepts `additional_dependencies` and `minimum_pre_commit_version` and then ignores them: the first is parsed per hook and printed on every run as *not installed*, the second is compared against the version this build reports. `bd` gained external gates, label removal and a markdown export.

## prek

```text
$ prek run
py-deps   note     no isolated environment: using /usr/bin/python3
py-deps   note     additional_dependencies NOT installed: requests rich
py-deps   PASSED   1 file(s), exit 0
$ prek list --json
{"id":"py-deps","language":"python","supported":true,"isolated":false,
 "additional_dependencies":"requests rich", …}
```

- A config with `minimum_pre_commit_version: 3.0.0` now says so on **stderr**: `config requires pre-commit >= 3.0.0, this build reports 0.6.2`. It is a warning, not a refusal, because a newer key is usually ignorable — but silence was the wrong default.
- `prek list --json` per hook: `language`, `entry`, `files`, `supported`, `isolated` (`false` for python/node/lua), `additional_dependencies`.

## bd

- **`gate add|rm|list`** — an external condition (a review, a deploy window) kept as a `gate:<name>` label, so it lives in the store and in the JSON rather than in someone's memory.
- **`label rm ID LABEL`**.
- **`export --format md`** — a report table (`| id | status | prio | type | title |`), for a PR description or a weekly note.

## The bug class, third occurrence

A diagnostic printed to **stdout** made a `--json` mode unparsable: `prek list --json` was preceded by the version-requirement line, so `json.load` failed at column 1. The rule worth keeping: any diagnostic goes to stderr, and every suite parses the JSON documents it provokes — that is what caught all three occurrences (caps JSON in 0202, this one, and the survey brace in 0188).

```mermaid
flowchart LR
    A[config parse] --> B{additional_dependencies?}
    B -->|yes| C["record + print NOT installed"]
    B -->|no| D[run]
    A --> E{minimum_pre_commit_version?}
    E -->|"> reported"| F["warn on stderr"]
    E -->|ok| D
    C --> D
```

Tests: `tests/syntax.sh` 81 checks (was 70), `tests/prek-bd.sh` 48. Patch `0203`. Still not implemented: a real virtualenv (so a hook needing `requests` fails at import and the note is the explanation), `gate` semantics that influence `ready` (a gated issue is still "ready"; only the label records it), and `bd export --format md` does no grouping.
