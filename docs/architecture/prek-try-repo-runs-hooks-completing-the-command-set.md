---
title: "`prek try-repo` runs a hook repository — 14/14 commands by name"
kind: "architecture"
summary: "`prek try-repo` clones or uses a local hook repo, synthesises a config from `.pre-commit-hooks.yaml` and runs the hooks — completing `prek` at 14/14 commands by name, with the early-dispatch fix applied structurally."
tags: [prek, try-repo, manifest, dispatch, coverage]
created: "2026-12-23T02:31:00.318Z"
updated: "2026-12-23T02:31:00.318Z"
---
`prek try-repo` is implemented and it **runs** the hooks rather than listing them, which closes the last command gap in `prek`: 14 of 14 upstream commands by name, with `rust`, `docker` and network `autoupdate` the only refusals left.

## What try-repo does

```text
$ prek try-repo ./hookrepo
try-repo: using local path ./hookrepo
no-todo                  system           sh -c 'grep -n TODO "$@" >/dev/null && exit 1 || exit 0' --
bad.md:1:x TODO here
no-todo                  FAILED   2 file(s), exit 1
shellcheck-lite          system           bash -n
try-repo: 2 hook(s) in the manifest, 1 failed, 0 ran                       exit 1
```

- A **local path** is used in place; anything else is `git clone --depth 1` with git from an absolute system directory — the no-bare-name rule holds, so a repository-local `./git` cannot be cloned with.
- `.pre-commit-hooks.yaml` is re-indented into a synthesised config and handed to the existing repos/hooks parser, so there is no second YAML dialect to drift.
- Selected hooks (or all of them) get the manifest's `entry`/`language`/`files` and are executed through the same `run_hook()` as `prek run`, with exit 1 if any of them fails.
- A hook whose language this build cannot host is reported **REFUSED**, not skipped — the same contract as everywhere else.

## The recurring bug shape

Again: `try-repo` was dispatched *after* the generic option pass, so its positional arguments were rejected as `unexpected argument 'no-todo'`. Same for `exec` and `util` in patch 0209. Those three are now in a single early-dispatch group that runs before option parsing, which is the structural fix rather than a third patch to the same class.

```mermaid
flowchart TD
    A["prek <cmd>"] --> B{"cmd in exec|util|try-repo?"}
    B -->|yes| C["dispatch before option parsing<br/>(own positionals)"]
    B -->|no| D["generic option pass, then dispatch"]
    C --> E["hooks, config, environments"]
    D --> E
```

## Where the numbers stand

- `prek`: **14/14** upstream commands by name; languages `system`, `script`, `fail`, `pygrep`, `busybox-syntax`, `python` (venv), `node` (node_modules), `lua` (embedded), `golang` (GOBIN); refusals `rust`, `docker`, network `autoupdate`.
- `bd`: 41/120, the remainder being beads' server side (`admin`, `ado`, `backup`, `compact`, `serve`, `sql`, Dolt sync).
- `syntax`: exact python/bash/lua verdicts, `-r`, `--staged`, `-q`, and the `busybox-syntax` hook.

Tests: `tests/syntax.sh` 120 checks (was 114), `tests/prek-bd.sh` 48. Patch `0210`.
