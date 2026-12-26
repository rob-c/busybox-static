---
title: "`bb.run` and a per-request deadline: Lua at 27 ms cold, 18 µs warm, and unable to hang a turn"
kind: "architecture"
summary: "`bb.run` replaces bash pipelines (separate stdout/stderr, exit status, timeout, absolute-path resolution) and `--server` gains a per-request deadline; measured 27 ms cold vs 38 ms bash / 65 ms Python, 18 µs per server round trip."
tags: [lua, bb.run, server, timeout, latency, reliability]
created: "2026-12-26T04:04:38.863Z"
updated: "2026-12-26T04:04:38.863Z"
---
`busybox lua` now has the three properties that decide whether a model reaches for it: it starts faster than bash and Python, a server round trip is microseconds, and a runaway script cannot hold a turn. `bb.run` is the primitive a bash pipeline is replaced with.

## Measured on this machine (30 runs each, median wall time per invocation)

```text
busybox lua -e ''      27.1 ms    (min 20.9)
bash -c true           38.5 ms
python3 -c pass        65.3 ms
--server round trip    18 us median, 6 us min, 66 us max
```

Per call Lua is 1.4× faster than bash and 2.4× faster than Python; through `--server` a request is ~1,500× cheaper than spawning Python. That is the latency argument in three lines.

## Reliability: a per-request deadline

```text
$ echo '{"id":1,"code":"while true do end","timeout_ms":250}' | busybox lua --server
{"id":1,"ok":false,"error":"timeout: script exceeded the request budget (250 ms)..."}
$ echo '{"id":2,"code":"return 1+1"}' | ...
{"id":2,"ok":true,"result":2}
```

Every request gets an instruction-count deadline (`lua_sethook(LUA_MASKCOUNT, 10000)`), default 30 s, overridable per request. A runaway `while true do end` is aborted and **the server survives it** — the next request answers correctly. Errors already carried a `debug.traceback`; that is asserted too.

## Better than bash: `bb.run`

```lua
local r = bb.run({"sh", "-c", "echo o; echo e >&2; exit 3"})
-- r.status == 3, r.stdout == "o\n", r.stderr == "e\n"
```

Table or `"prog args"` string; the program resolves from fixed system directories only, so a repo-local `./prog` is never executed; `opts={stdin, timeout_ms, cwd}`; a timeout kills the child and returns `{status=-1, error="timeout"}`. Stdout and stderr are drained separately through a `select` loop, so a chatty child cannot deadlock on a full pipe.

```mermaid
flowchart LR
    A["complex task"] --> B["busybox_lua (one call)"]
    B --> C["bb.glob/grep -> bb.json/csv/sqlite -> bb.run -> bb.writefile"]
    C --> D["27 ms cold, 18 us warm"]
    E["bash pipeline"] --> F["38 ms + a process per stage + quoting"]
    G["python3 script"] --> H["65 ms + venv + version drift"]
```

## Two bugs found while building it

- **`json_read` keeps numbers as literal text in `->str`, there is no `->num`.** Reading `timeout_ms` had to go through `strtod`.
- **`luaL_error` goes through `lua_pushfstring`, which has no `%llu`** — the timeout message came back as `invalid option '%l' to 'lua_pushfstring'`. Format with `snprintf` first.

Tests: `tests/lua-helpers.sh` 12 → 23 checks (bb.run status/stdout/stderr/timeout/unknown-program; six `--server` checks: runaway aborted within budget, error names the timeout, alive after an abort, traceback present, globals do not leak, helpers per request). `tests/syntax.sh` 125, `tests/prek-bd.sh` 48. Patch `0221`.
