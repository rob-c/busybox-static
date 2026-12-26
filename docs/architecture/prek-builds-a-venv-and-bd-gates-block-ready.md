---
title: "`prek` builds a virtualenv for declared deps; `bd` gates block `ready`"
kind: "architecture"
summary: "`prek` creates `.prek/envs/<id>` with `python3 -m venv` + `pip install` for declared dependencies and runs the hook inside it (falling back with a stated reason); a `bd gate:` label now blocks `ready`."
tags: [prek, venv, bd, gate, isolation, ready]
created: "2026-12-23T00:38:18.987Z"
updated: "2026-12-23T00:38:18.987Z"
---
`prek` now builds a real virtualenv when a `language: python` hook declares `additional_dependencies`, and runs the hook inside it — so the note is `isolated environment .prek/envs/<hook-id> (requests rich)` rather than "not installed". A `bd gate:` label now actually blocks `ready`, which is what a gate means.

## prek: isolation without a package manager of its own

```text
$ prek run
py-deps   note     isolated environment .prek/envs/py-deps (requests rich)
py-deps   PASSED   1 file(s), exit 0
$ ls .prek/envs/py-deps
bin  include  lib  pyvenv.cfg  .complete
```

The steps are the system python's own: `python3 -m venv .prek/envs/<hook-id>`, then `<env>/bin/python -m pip install --quiet <deps…>`, then a `.complete` marker so a later run reuses it. The interpreter is resolved from absolute system directories only; the environment is keyed by hook id, so `prek clean` discards it.

**Failure is a fallback, not a lie:** no `python3`, no `pip`, no network → the hook runs on the system interpreter and the output says `no isolated environment (<reason>)` plus `additional_dependencies NOT installed: …`. The earlier behaviour is now the fallback rather than the default.

## bd: a gate blocks readiness

`has_open_blocker()` now treats any `gate:` label as an open blocker, so a gated issue is excluded from `ready`, appears in `blocked`, and `ready` names the gate it waits on. `bd gate rm` restores readiness. Before this, a gate was a label nobody consulted — recording a condition in the store while the queue still offered the work.

```mermaid
flowchart TD
    A["hook: language python + additional_dependencies"] --> B{"python3 found?"}
    B -->|no| F["fallback: system interpreter<br/>'additional_dependencies NOT installed'"]
    B -->|yes| C{"venv + pip install ok?"}
    C -->|no| F
    C -->|yes| D["marker written, hook runs in .prek/envs/&lt;id&gt;"]
    E["issue with gate: label"] --> G["has_open_blocker → 1"]
    G --> H["excluded from ready, listed in blocked"]
```

## What the tests do with a networked feature

`tests/syntax.sh` accepts **either** outcome for the venv — built or fallen back — but requires that the run states which one happened, so the suite passes on a machine with no network and still catches a silent skip. The gate assertions are deterministic: gated → not ready, gate rm → ready.

Tests: `tests/syntax.sh` 86 checks (was 81), `tests/prek-bd.sh` 48. Patch `0204`. Limits left: `node`/`lua` hooks get no environment (no npm/pip equivalent invoked), a stale venv is never rebuilt when `additional_dependencies` change (the marker is keyed by hook id only), and `prek clean` is the only way to discard one.
