---
title: "lua --api: the binary describes its own Lua surface (and the shell's agent options)"
kind: "architecture"
summary: "Patch 0224 adds a compiled-in registry of every bb.* binding behind `lua --api` (text or --format json) and the bb.api() Lua function, puts a truthful sh row in --caps --tools for the agent options ash takes, and enforces registry-vs-live-table parity with a reflection test."
tags: [lua, api, registry, discoverability, tools, ash, agents, patch-0224]
created: "2026-12-26T06:00:00.000Z"
updated: "2026-12-26T06:00:00.000Z"
---

Before patch 0224 the binary under-sold its own API in three ways: `lua --help` listed
~20 of 69 bindings, `--caps --tools` omitted the `--server` flag from the lua row
entirely, and the shell's agent surface (`sh --format json -c '...'` returning a full
run envelope with a budget object) was invisible — no `sh` row in `--tools`, nothing in
`ash --help`. An agent that discovers tools by asking the binary had no way to reach
any of it.

One registry, three readers:

- `src/miscutils/lua_applet.c` gains `struct bb_api_ent {name, kind, sig, summary}` and
  a `bb_api[]` table — 69 entries: 42 functions, 26 kernel/bus tables, 1 value
  (`bb.null`). Entries sit behind the same `#ifdef BB_VENDOR_*` / `#if ENABLE_MCAST`
  gates as `bb_funcs[]` itself, so the list never claims a binding this build lacks.
- `lua --api` prints it (text by default, `--format json` for one
  `{"schema":1,"count":N,"bindings":[...]}` object). Bad `--format` is exit 2;
  `--api` runs before the Lua state is created, so it beats `-e`.
- `bb.api()` returns the same registry to scripts as `{n=N, {name=, kind=, sig=, doc=}}`,
  mirroring the `bb.tools()` convention.
- The `--help` listing of bb functions is replaced by a pointer to `--api` — one source
  of truth instead of a hand-maintained 20-line subset.

The honesty mechanism is the reflection test (in `tests/lua-helpers.sh`): it walks
`pairs(bb)` at runtime and compares against the registry, failing on any live binding
missing from the registry, any registry entry with no live binding, and any kind
mismatch. Adding a `bb.*` function without a registry entry cannot pass the suite.
Platform-conditional sub-tables (CAN, L2, ...) are listed from the Darwin truth; if a
Linux or Windows build registers a different set, the same test fails there and the
entry gets its gate — that is the intended maintenance loop.

The shell half: `ash` has silently accepted `--timeout`, `--format`, `--max-bytes`,
`--capture-limit`, `--timestamps`, `--stamp-ns`, `--pty*`, `--brief` since patch 0138
(they are peeled off `argv` and dispatched through `run`, which is why the JSON output
is a run envelope — budget object included). Patch 0224 adds the truthful `sh` row to
`--caps --tools` (`"budget":true`, `"next":"run_id"`, exit codes `0/1/2/3/127`) and
documents all ten options in `ash --help` under an explicit "Agent options" heading.

Binary cost: zero bytes (8,723,904 before and after — the registry landed in
alignment slack).
