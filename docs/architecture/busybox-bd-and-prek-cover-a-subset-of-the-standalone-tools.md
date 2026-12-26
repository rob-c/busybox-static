---
title: "`busybox bd` and `prek` cover a subset; gate the provider switch on the repo's config"
kind: "architecture"
summary: "`busybox bd` and `busybox prek` are advertised in `--caps` and cover a real subset — JSONL issues, system/script hooks — so a provider switch must gate on the repo's config, not on the applet existing."
tags: [bd, prek, provider-switch, pi-managed-tools, caps, applet]
created: "2026-12-21T17:52:17.212Z"
updated: "2026-12-21T17:52:17.212Z"
---
`busybox bd` and `busybox prek` now exist as advertised capabilities (`busybox --caps`, JSON `features`), each honest about its subset through its own `--caps`: `bd` is a local JSONL issue tracker with the beads verb surface, `prek` runs `language: system|script` hooks. Neither replaces the upstream binary wholesale — `bd` has no Dolt sync daemon and `prek` builds no Python/Node/Docker environments — so a provider switch must gate on the *config in the repo*, not on the applet existing.

## What each covers

- **`bd`** — `.beads/issues.jsonl` (one JSON object per line) + `.beads/config` (`prefix=`). Verbs: `init`, `create`, `list [-s status] [-t type] [-a assignee] [-n N] [-J]`, `show ID [-J]`, `update ID`, `close ID --reason`, `dep add|rm CHILD PARENT [--type blocks|related]` with **cycle refusal**, `ready`, `blocked`, `stats`, `export [-o FILE]`, `import FILE` (duplicate ids refused, counted), `sync` (sort by id, atomic temp+rename, so a git diff is one line per changed issue), `--caps`. Refused in JSON: `dolt-sync-daemon`, `multi-writer-lock`, `web-ui`, `issue-comments`, `sql-query`.
- **`prek`** — `.pre-commit-config.yaml` subset parser (repos, hooks, id, entry, language, files, exclude, args, pass_filenames, always_run, stages; comments and quoted scalars; anything else is reported with a line number). Verbs: `install [-t TYPE]`, `uninstall [-t TYPE]`, `hook-impl --hook-type TYPE`, `run [HOOK] [--all-files] [--files F...]`, `validate-config`, `sample-config`, `clean`, `gc`, `autoupdate` (report-only), `--caps`. Refused in JSON: `language:python|node|rust|golang|docker|lua`, `try-repo`, `autoupdate-with-network`.

## Rules the implementations keep

- **No bare-name spawning.** `git` is looked up in a fixed list of absolute paths (`/usr/bin/git`, `/bin/git`, `/usr/local/bin/git`, `/opt/homebrew/bin/git`, `/opt/local/bin/git`) or `PREK_GIT`; a hook's `entry` program is resolved the same way. A repo-local `./git` or `./true` can never win.
- **A refusal is a failure.** A hook with an unsupported language prints `REFUSED … needs a runtime this build does not host` and makes the run exit 1; `validate-config` exits 1 whenever it refuses anything. Nothing is silently skipped.
- **Exit codes are the contract.** `0` all ran; `1` a hook failed or was refused; `2` usage, unknown command, or a dependency cycle.
- **One writer, atomic writes.** `bd` writes `issues.jsonl.tmp` then renames, and sorts by id on the way out.

```mermaid
flowchart TD
    P["busybox --caps (JSON features)"] --> G{"provider switch:<br/>is 'bd'/'prek' advertised?"}
    G -->|no| U[keep the upstream binary]
    G -->|yes| C["checkbox: read the repo's own config"]
    C -->|bd: .beads exists| L[link busybox -> bd]
    C -->|prek: every hook is system/script| L
    C -->|prek: a python/node hook present| U
    L --> R["toolLine: busybox applet"]
```

## Bugs the tests caught

- `bd create` printed the id of whichever issue the sort moved into that slot: `store_write()` qsorts the array, so a `struct bd_issue *` taken before it is stale. Print from a copy.
- `prek run --files b.py` ran nothing: the option pass consumed `b.py` as a file, then a second positional scan turned it into a hook name. One pass, and only unclaimed positionals name hooks.
- Two test expectations were wrong, not the code: a dependency cycle exits **2** (usage-class refusal), and `validate-config` exits **1** when it refuses a hook. The exit codes are documented in the usage text so the next reader does not "fix" them.

## How to decide whether to drop the binaries

Run `bd --caps` and `prek --caps` on the target, then look at the repository: `bd` is safe to drop where `.beads/` is a plain JSONL store and nothing uses the Dolt daemon; `prek` is safe to drop where `.pre-commit-config.yaml` contains only `language: system` or `script` hooks — `prek validate-config` answers that with an exit code, so it can be a gate rather than a guess.
