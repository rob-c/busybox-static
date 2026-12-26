---
title: "`prek` runs python, node and lua hooks without a virtualenv — and says so every time"
kind: "architecture"
summary: "`prek` runs python/node/lua hooks with a system interpreter (lua via the embedded compiler) and prints \"no isolated environment\" per hook; rust/golang/docker stay refused and `--caps` lists the trade."
tags: [prek, python, node, lua, hook-environment, caps]
created: "2026-12-23T00:24:19.151Z"
updated: "2026-12-23T00:24:19.151Z"
---
`prek` now runs `language: python`, `language: node` and `language: lua` hooks — with the interpreter the machine has, never a per-hook virtualenv — and prints that difference on every hook it runs. `rust`, `golang` and `docker` stay refused by name, and `prek --caps` reports the trade under a new `no_isolation` array.

## The behaviour

```text
$ prek run
py-check    note     no isolated environment: using /usr/bin/python3
py-check    FAILED   2 file(s), exit 1
lua-check   note     no isolated environment: using /.../busybox
lua-check   PASSED   2 file(s), exit 0
```

- `python` → `python3`, `node` → `node`, `lua` → `lua`, each resolved from `/usr/bin`, `/bin`, `/usr/local/bin`, `/opt/homebrew/bin`, `/opt/local/bin` — absolute paths only, so a repository-local `./python3` can never win.
- **No system `lua`: the hook runs through this binary's embedded Lua 5.4** (`busybox lua SCRIPT …`), the same compiler `syntax` uses, so a Lua hook needs nothing installed.
- An `entry` beginning with `python`/`node`/`lua` has that word replaced by the resolved interpreter; a bare script file is handed to it.
- `rust`, `golang`, `docker` remain `REFUSED … needs a runtime this build does not host` and the run exits 1 — a toolchain or a daemon is not something to fake.

```mermaid
flowchart TD
    A["hook language"] -->|system / script| B["exec entry (absolute path)"]
    A -->|python / node / lua| C{"system interpreter found?"}
    C -->|yes| D["note: no isolated environment<br/>exec interpreter"]
    C -->|no, lua| E["busybox lua SCRIPT ..."]
    C -->|no| F["REFUSED, exit 1"]
    A -->|rust / golang / docker| F
    A -->|busybox-syntax| G["bb_syntax_check in-process"]
```

## What this costs, said plainly

Upstream buys reproducibility with a venv per hook: pinned versions, `additional_dependencies`, no contamination from the machine. This build buys "the hook runs, and you are told what it is not". A test that passes here can fail on a machine with a different interpreter version — that is the trade, and the per-run note exists so nobody has to guess which mode they got.

## Bug caught by the suite

`prek --caps` emitted **invalid JSON** after the first edit (a missing `]` before the new `language:python` entries). The suites parse every caps document, so it failed immediately rather than shipping a broken provider contract. Repaired, and the caps now carry `supported` (includes python/node/lua), `refused` (rust/golang/docker/try-repo/network-autoupdate) and `no_isolation` (python/node/lua).

Tests: `tests/prek-bd.sh` 48 checks (was 46 — the refusal assertions moved to a `rust` hook), `tests/syntax.sh` 70 (was 65). Patch `0202`.
