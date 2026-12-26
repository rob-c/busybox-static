---
title: "`prek exec`/`util`, `bd stats -J`/csv/since — and three argv bugs"
kind: "architecture"
summary: "`prek exec` runs a command inside a hook's prepared environment and `util env` reports it; `bd stats -J`, `export --format csv` and `list --since` give machine-readable reporting — with three argument-plumbing bugs fixed."
tags: [prek, exec, util, bd, csv, stats, argv]
created: "2026-12-23T02:08:42.084Z"
updated: "2026-12-23T02:08:42.084Z"
---
`prek exec` and `prek util` close the last two command gaps that did not need a subsystem, and `bd` gained the machine-readable reporting an agent needs (`stats -J`, `export --format csv`, `list --since`). Three authentication-style bugs came out of the tests, all in argument plumbing.

## prek exec / util

```text
$ prek util env py-deps
hook      py-deps
language  python
entry     python3 -c "import sys; sys.exit(0)"
venv      .prek/envs/py-deps-88aa19/bin/python
$ prek exec py-deps -- python3 -c "import sys; print(sys.prefix)"
# prints the venv prefix, not the system one
```

`exec` builds exactly the environment `run` would: the venv's `bin` on `PATH` with `VIRTUAL_ENV` set, `NODE_PATH` for node, a private `GOBIN` for golang, and `PREK_HOOK_ID` exported so a command can tell which hook it is standing in for. `util list` / `util env HOOK` answer the same question without running anything.

`prek list --json` now carries `files`, `supported`, `isolated` and `additional_dependencies` — the previous `{id, repo, language, entry}` could be listed but not acted on.

## bd reporting

```text
$ bd stats -J
{"schema":1,"applet":"bd","command":"stats","total":2,"open":2,"in_progress":0,"closed":0,"blocked":0}
$ bd export --format csv
id,status,priority,type,assignee,title
bd-24c855,open,2,task,,"one"
$ bd list --since 2999-01-01     → 0 issue(s)
```

`--since` compares `updated_at` lexically, which is exact for the ISO-8601 strings the store writes.

## Three bugs of one shape

All three were **plumbing, not logic**, and each was silent until a test asserted an observable outcome:

1. `exec` and `util` were dispatched *after* the generic option pass, so their second positional was rejected (`unexpected argument 'py-deps'`).
2. Inside `exec`, `argv[1]` was read where `argv[0]` held the hook id — the same off-by-one the prek arg parser had in patch 0188.
3. `py_venv_for()` returns `…/bin/python`, and the `PATH` prefix was built from that *file*, so `.prek/envs/…/bin/python/bin` was prepended and the venv was never used. Only `python3 -c 'sys.prefix'` inside `exec` revealed it; the hook itself had passed because the system interpreter could run it too.

```mermaid
flowchart LR
    A["prek exec HOOK -- CMD"] --> B["resolve hook, build env if deps"]
    B --> C["PATH=venv/bin:$PATH, VIRTUAL_ENV"]
    B --> D["NODE_PATH / GOBIN"]
    C --> E["execvp CMD"]
    D --> E
    E --> F["exit code passed through"]
```

Tests: `tests/syntax.sh` 114 checks (was 103), `tests/prek-bd.sh` 48. Patch `0209`. Still refused by decision (D0=a): rust, docker, try-repo, Dolt.
