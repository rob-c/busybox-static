---
title: "Golang hook environments and `bd sync --via git` complete the family"
kind: "architecture"
summary: "`language: golang` runs with a private GOBIN prepended to PATH; `bd sync --via git` commits the store with an absolute git — and the language/env family is now complete, with rust/docker/try-repo/Dolt refused for concrete reasons."
tags: [prek, bd, golang, gobin, git-sync, caps]
created: "2026-12-23T01:33:43.635Z"
updated: "2026-12-23T01:33:43.635Z"
---
`language: golang` hooks now run with a private `GOBIN` under `.prek/envs/`, and `bd sync --via git` commits the `.beads/` store — the two items that were still "refused because they need a subsystem" and did not actually need one.

## prek: golang

```text
$ prek run
go-lint                  PASSED   1 file(s), exit 0
```

- With `additional_dependencies`: `go install <deps>` with `GOBIN=.prek/envs/<id>-go-<dep-hash>`, then that bin dir is prepended to the child's `PATH`.
- A bare `entry` program is also looked up in `GOBIN`, because a hook whose tool only exists after `go install` otherwise fails with "not in a system directory" — measured, that lookup was the difference between working and not.
- No `go` in a system directory → the honest fallback note with the reason, as with python and node.
- `--caps` moved `language:golang` from `refused` to `supported`; `rust`, `docker`, `try-repo` and network `autoupdate` remain refused.

## bd: sync via git

```text
$ bd sync --via git --message "bd: first sync"
synced .beads via git (add 0, commit 0)
$ git log --name-only -1
.beads/config  .beads/events.jsonl  .beads/issues.jsonl
```

`git add .beads` then `git commit -m MSG -- .beads`, with git resolved from absolute system directories only (the no-bare-name rule), and both exit codes reported so a "nothing to commit" is visible rather than silent. This is beads' git story without Dolt, and it is what a repository actually needs: the JSONL store versioned alongside the code.

```mermaid
flowchart LR
    A["language: golang + deps"] --> B["go install, GOBIN=.prek/envs/&lt;id&gt;-go-&lt;h&gt;"]
    B --> C["PATH=GOBIN:$PATH for the child"]
    C --> D["entry resolved from GOBIN when bare"]
    E["bd sync --via git"] --> F["git add .beads"]
    F --> G["git commit -m MSG -- .beads"]
```

## This family is now complete

Every language a static C binary can plausibly run, it runs: `system`, `script`, `fail`, `pygrep`, `busybox-syntax`, `python` (venv), `node` (node_modules + `NODE_PATH`), `lua` (embedded), `golang` (GOBIN). Every one of them states whether it is isolated and what it could not install. `bd` covers 52 verbs including leases, gates, merge-slot, provenance, doctor, batch and git sync.

What stays refused, and why it is not laziness: `rust` (needs a toolchain and a crate registry), `docker` (needs a daemon and an image), `try-repo` (needs a network clone into a temp hook environment), and `bd`'s Dolt daemon (a database server, not a file). Each is a subsystem, not an extension, and none of them can be verified on a machine that lacks it.

Tests: `tests/syntax.sh` 103 checks (was 98), `tests/prek-bd.sh` 48. Patch `0207`.
