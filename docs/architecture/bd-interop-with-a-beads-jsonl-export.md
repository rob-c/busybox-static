---
title: "`bd` round-trips with a beads JSONL export in both directions"
kind: "architecture"
summary: "`busybox bd import` reads beads' `issue_type`/`owner`/`_type` names and `bd export --compat beads` writes them, so a store round-trips to a real beads repo in both directions (10/10 parity)."
tags: [bd, interop, beads, jsonl, export, import]
created: "2026-12-23T17:00:13.806Z"
updated: "2026-12-23T17:00:13.806Z"
---
`busybox bd` can now read a real beads export and write one: the importer accepts both field spellings (`issue_type`/`type`, `owner`/`assignee`, ignoring `_type`), and `bd export --compat beads` emits what upstream imports without complaint. The round trip is measured in both directions.

## The mismatch, and both directions

| | upstream writes | this store wrote |
|---|---|---|
| kind | `_type: "issue"` | absent |
| issue type | `issue_type` | `type` |
| assignee | `owner` | `assignee` |

```text
$ bd export            # upstream, 2 issues
$ busybox bd import up.jsonl
imported 2, refused 0 duplicate(s)
$ busybox bd list
up-96t  open  p1  bug  upstream issue one     ← type and owner survived
up-cxd  open  p2  task upstream issue two
$ busybox bd export --compat beads
{"_type":"issue","id":"up-96t","title":"upstream issue one",…,"issue_type":"bug","owner":"rob.currie@ed.ac.uk",…}
$ bd import bb.jsonl    # upstream, same 2 titles
Imported 2 issues from bb.jsonl
```

- The importer needs no preprocessing: either spelling is understood, and `_type` is ignored rather than required.
- `--compat beads` changes only the *names*, not the values, so a store written by this build can be handed to a beads repository and back without a translation step.

## What the four new parity checks assert

1. the exported line count arrives intact in this store,
2. the issue type survives the field mapping (`bug`, not the default `task`),
3. the compat export actually uses beads' names (`_type`, `issue_type`),
4. upstream imports this build's export with the same count.

```mermaid
flowchart LR
    A["beads repo"] -->|bd export| B["JSONL: _type, issue_type, owner"]
    B --> C["busybox bd import<br/>either spelling"]
    C --> D["this store: type, assignee"]
    D -->|bd export --compat beads| E["JSONL: _type, issue_type, owner"]
    E --> F["beads repo: bd import"]
```

## Measured

```text
parity-bd:        10 agreed, 0 differed
parity-prek:      10 agreed, 0 differed
parity-shellcheck: 137 agreed, 3 known gaps, 0 differed
syntax:          125 passed, 0 failed
prek-bd:          48 passed, 0 failed
```

Interop is the property that makes a replacement usable at all: without it, the 41-verb surface is unusable against a repository that already has a `.beads/` directory written by the real tool. The remaining difference is the store format itself — embedded Dolt versus JSONL — which no field mapping closes.
