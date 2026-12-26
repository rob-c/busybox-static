---
title: "`bd ready -J`/`blocked -J` added; bd parity skips for a measured reason"
kind: "discovery"
summary: "`bd ready -J` and `blocked -J` now exist (the parity harness asked for them); the bd parity suite reports SKIP because upstream bd's embedded Dolt will not start here, and every upstream call is deadline-wrapped."
tags: [bd, parity, json, dolt, harness, timeout]
created: "2026-12-23T03:03:50.749Z"
updated: "2026-12-23T03:03:50.749Z"
---
Writing a parity harness for `bd` found a hole in `bd` before it could compare anything: the harness asked `bd ready -J` for a machine-readable answer and there was none. Both `ready` and `blocked` now emit schema-1 JSON. The harness itself then had to learn a harder lesson — upstream `bd` cannot start in this environment, and a parity suite must say so instead of hanging.

## The bd hole

```text
$ bd ready -J
{"schema":1,"applet":"bd","command":"ready","issues":[
  {"id":"bd-24c855","status":"open","priority":1,"title":"alpha issue"}]}
$ bd blocked -J
{"schema":1,"applet":"bd","command":"blocked","issues":[...]}
```

`--caps` lists `ready -J` and `blocked -J`. Without them the only machine-readable view of the queue was `list -J` plus re-deriving readiness by hand — which is exactly what a caller should not have to do.

## Upstream bd cannot run here

`bd init` creates `.beads/embeddeddolt/` and a **gate lock**; in this sandbox the embedded Dolt did not come up within 25 seconds, so the upstream side of every comparison was empty. Two consequences:

- `tests/parity-bd.sh` now wraps **every upstream call in `timeout 25`** and reports `SKIP … upstream bd did not start here` with the reason. The first version hung for 120 s until the watchdog killed it — a parity harness that hangs is worse than one that does not exist.
- The comparison it would make is still worth having, and is written: issue count after two creates, ready count after closing the blocker, the closed issue's status, and the exit code for an unknown id. Ids are never compared, because each store generates its own prefix.

```mermaid
flowchart TD
    A["parity-bd.sh"] --> B{"upstream bd init within 25s?"}
    B -->|no| C["SKIP + reason<br/>(embedded Dolt, gate lock)"]
    B -->|yes| D["same sequence on both"]
    D --> E["issues / ready_after_close /<br/>closed_status / bad_id_rc"]
    E --> F{"agree?"}
    F -->|no| G["DIFFER line"]
```

## Measured

```text
syntax: 123 passed, 0 failed
prek-bd: 48 passed, 0 failed
parity-prek: 7 agreed, 0 differed
parity-bd: SKIP (upstream Dolt did not start), 0 compared
```

The honest position: `prek` has behavioural parity on seven observables; `bd` has a harness written against the right observables but no measurement yet, because the reference implementation needs a database daemon that this environment will not start. Claiming parity for `bd` without running both sides would be the one thing every round so far has refused to do.
