---
title: "Wider fixtures found two more gh defects; shellcheck parity now 56/56"
kind: "discovery"
summary: "Widening the parity fixtures (shellcheck ×4 surfaces, gh ×20 offline cases) found `gh search repos` printing half the columns and `api` printing an empty failure reason — now 56 and 20 agreements."
tags: [parity, shellcheck, gh, fixtures, search, diagnostics]
created: "2026-12-23T14:37:46.427Z"
updated: "2026-12-23T14:37:46.427Z"
---
Broadening the parity fixtures found two more `gh` defects, and produced the largest single parity number so far: **shellcheck 56 agreed / 0 differed** across seven files and four flag surfaces. The lesson from two rounds ago holds — the fixtures are where the defects are, not the verb list.

## What the broader fixtures found

- **`gh search repos` printed two columns; upstream prints four.** Name and description only, while the JSON object carries `visibility` and `pushed_at`. The row is now `name  description<TAB>visibility<TAB>pushed_at`, matching what a person scanning results actually needs.
- **`gh api` a transport failure printed `api failed: ` with an empty reason** because `bb_http_last_error()` can be empty. It now says `transport error (no response)`. A diagnostic with no information in it is the defect this project keeps finding in itself: plausible-looking output, nothing behind it.

## Fixture surfaces, and why each earns its place

| Harness | Coverage |
|---|---|
| `tests/parity-shellcheck.sh` | 7 files × 4 surfaces — default, `-S warning` (severity floor), `-e SC2086` (exclusion), `-f json1` (machine format) → **56 agreed** |
| `tests/parity-gh.sh` | **20 agreed** — version, unknown command, `api` with and without credentials, every repo-scoped command (`pr`/`issue`/`release`/`run`/`repo`) without credentials, `api --jq`, `search` |
| `tests/parity-prek.sh` | 7 agreed — three hook classes, validate-config, hook-id listing |
| `tests/parity-bd.sh` | 4 agreed — issue count, ready-after-close, closed status, unknown-id exit |

`search` needed a corrected assertion: GitHub allows it unauthenticated, so both binaries legitimately exit 0. The check now compares *agreement* on the status and the row count instead of asserting failure — a harness should not require the other side to be broken.

```mermaid
flowchart TD
    A["one fixture"] --> B["four surfaces:<br/>default, -S, -e, -f json1"]
    B --> C["upstream vs busybox"]
    C --> D{"exit + code set agree?"}
    D -->|no| E["DIFFER, then fix the applet"]
    D -->|yes| F["counted"]
    E --> G["SC2035 added, gh columns added"]
```

## Measured

```text
syntax: 125 passed, 0 failed
prek-bd: 48 passed, 0 failed
parity-prek: 7 agreed, 0 differed
parity-bd: SKIP this run (upstream bd init exceeded 25s under load)
parity-shellcheck: 56 agreed, 0 differed
parity-gh: 20 agreed, 0 differed
```

`parity-bd` skipping under load is the harness behaving correctly: it reports "could not compare" rather than a pass, which is the distinction the whole parity effort exists to preserve.
