---
title: "D0=a: the hook-language family is complete; four refusals stand; coverage re-measured"
kind: "decision"
summary: "D0 answered \"push it as far as it goes\": the hook-language family is complete, rust/docker/try-repo/Dolt stay refused by name, and the stale coverage table is re-measured (bd 41/120, prek 11/14)."
tags: [decision, prek, bd, coverage, refused, plan]
created: "2026-12-23T01:41:55.847Z"
updated: "2026-12-23T01:41:55.847Z"
---
D0 was answered **a — push it as far as it goes** — so `rust`, `docker`, `try-repo` and the Dolt daemon stay refused by name, each with a stated reason, and D1–D4 are closed. The hook-language family is complete: `system`, `script`, `fail`, `pygrep`, `busybox-syntax`, `python` (venv per dependency set), `node` (`node_modules` + `NODE_PATH`), `lua` (embedded compiler), `golang` (private `GOBIN`). The plan's coverage table was twelve rounds stale and is now re-measured.

## Measured after twelve rounds

```text
$ BB=build/darwin-arm64/busybox bash tests/subset-coverage.sh
gh            8/43
prek         11/14     (was 7/14 at patch 0195)
bd           41/120    (was 18/120)
shellcheck    5/8
shellcheck!   1/1      without the sidecar it exits non-zero and says why
```

`bd` moved 18 → 41 because the verbs an agent types were added in a deliberate order rather than by chasing the upstream list: `create`, `list`, `show`, `update`, `close`, `reopen`, `note`, `assign`, `link`, `label`, `todo`, `dep`, `ready`, `blocked`, `q`, `search`, `query`, `stats`, `export`, `import`, `sync`, `gate`, `merge-slot`, `provenance`, `doctor`, `heartbeat`, `reclaim`, `orphans`, `batch`, `comment`, `comments`, `state`, `set-state`, `unclaim`, `children`, `edit`, `delete`, `priority`, `tag`, `history`, `orphans`.

What remains missing in `bd` is the **server side** of beads — `admin`, `ado`, `backup`, `compact`, `config`, `conflicts`, `context`, `cook`, `federation`, `kv`, `migrate`, `serve`, `sql`, `swarm`, `sync` against Dolt. That is a database service wearing a CLI; a patch does not close it, and a static file-backed tracker should not pretend to.

`prek` at 11/14 leaves `exec` (run a command inside a hook's environment), `try-repo` (network clone) and `util`.

```mermaid
flowchart LR
    A["D0 = push as far as it goes"] --> B["languages: system, script, fail, pygrep,<br/>busybox-syntax, python, node, lua, golang"]
    A --> C["refused by name: rust, docker,<br/>try-repo, Dolt daemon"]
    A --> D["bd: 41/120 verbs, no server"]
    D --> E["needs a daemon, not a patch"]
```

## What this decision means for the next round

Nothing in this family should be invented further. The only work with a measurement behind it is differential behaviour: same input into `busybox prek` and upstream `prek`, same files into `busybox shellcheck` and upstream, and compare output rather than command names. `tests/subset-coverage.sh` counts surface; a parity test would count truth.
