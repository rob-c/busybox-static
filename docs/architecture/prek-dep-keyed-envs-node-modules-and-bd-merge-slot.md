---
title: "Dependency-keyed envs, node_modules hooks, and a bd merge-slot"
kind: "architecture"
summary: "`prek` keys envs by dependency set and builds `node_modules` for node hooks; `bd merge-slot` enforces one owner at a time — and a static-buffer bug in the program finder was caught by the node test."
tags: [prek, bd, venv, node_modules, merge-slot, static-buffer]
created: "2026-12-23T01:02:24.405Z"
updated: "2026-12-23T01:02:24.405Z"
---
`prek` environments are now keyed by the dependency set (so changing `additional_dependencies` builds a new one instead of silently reusing a stale venv), `language: node` hooks get a private `node_modules` with `NODE_PATH` set, and `bd` has a `merge-slot` that enforces one owner at a time.

## prek

```text
$ prek run
node-dep   note     node_modules .prek/envs/node-dep-node-6ef212/node_modules (left-pad)
node-dep   note     no isolated environment: using /opt/homebrew/bin/node
node-dep   PASSED   1 file(s), exit 0
```

- **Environment key**: `envs/<hook-id>-<djb2 of the dependency string>` — measured by changing `["six"]` to `["six","packaging"]` and getting a second directory. The old marker was keyed by hook id alone and would have reused a venv missing the new package.
- **node**: `npm install --silent --no-audit --no-fund --prefix .prek/envs/<id>-node-<hash> <deps>` then `NODE_PATH` in the child, so `require('left-pad')` works. No npm or a failed install → the previous honest note, `additional_dependencies NOT installed (<reason>)`.

## bd merge-slot

```text
$ BD_OWNER=alice bd merge-slot acquire   → acquired by alice
$ BD_OWNER=bob   bd merge-slot acquire   → held by alice (0s old): not acquired   exit 1
$ BD_OWNER=bob   bd merge-slot acquire --force → acquired by bob
$ BD_OWNER=bob   bd merge-slot release   → released
```

One owner at a time, a stale lease (`--stale SECS`, default 1800) so a dead worker cannot hold it forever, `--force` to take it, and every change recorded through `bd_event`.

## The bug worth remembering

`bb_syntax_find_prog()` returns a **`static char[]`**. Resolving `node` and then `npm` inside one hook left the first pointer aimed at `…/npm`, so the hook ran *npm* with the hook's own arguments (`Unknown command: "a.js"`). `prek` now copies the result into a local buffer immediately. `syntax.c` is safe only because it never holds two results at once — that is an accident, not a design, and the next caller may not be so lucky.

```mermaid
flowchart TD
    A["hook + additional_dependencies"] --> B{"language"}
    B -->|python| C["envs/&lt;id&gt;-&lt;h&gt; via python3 -m venv + pip"]
    B -->|node| D["envs/&lt;id&gt;-node-&lt;h&gt; via npm install, NODE_PATH"]
    B -->|lua| E["embedded Lua, no deps mechanism"]
    C -->|ok| F["run inside it"]
    D -->|ok| F
    C -->|fail| G["fallback: system interpreter + reason"]
    D -->|fail| G
```

Tests: `tests/syntax.sh` 93 checks (was 86), `tests/prek-bd.sh` 48. Patch `0205`. Remaining gaps: `lua` has no dependency mechanism at all (worth stating in `--caps`), a rebuild leaves the old environment directory behind (only `prek clean` removes it), and `merge-slot` is advisory — nothing forces a worker to hold it before merging.
