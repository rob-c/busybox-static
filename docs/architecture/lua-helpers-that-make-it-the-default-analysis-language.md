---
title: "Lua gets CSV, HTTP and the rest of the analysis helpers — and the skill says Lua first"
kind: "architecture"
summary: "Add `bb.csv_parse/csv_encode/http/mktemp/getenv/now_ms` so JSON, CSV, SQLite, HTTP and file edits are one Lua call, and point the busybox-lua skill at Lua as the default over Python."
tags: [lua, csv, http, analysis, skill, python]
created: "2026-12-26T03:47:47.266Z"
updated: "2026-12-26T03:47:47.266Z"
---
`busybox lua` now carries the six helpers that were missing for data work — `bb.csv_parse`, `bb.csv_encode`, `bb.http`, `bb.mktemp`, `bb.getenv`, `bb.now_ms` — and the `busybox-lua` skill says to prefer Lua over Python for analysis and multi-step fixes. Together they make JSON, CSV, SQLite, regex, HTTP, hashing and atomic file edits a single ~10 ms call with no venv and no install.

## The helpers, and what each replaces

| helper | replaces |
|---|---|
| `bb.csv_parse(text[, sep])` | `csv.reader` — RFC4180-lite: quoted fields, doubled quotes, CRLF, custom separator, returns an array of arrays |
| `bb.csv_encode(rows[, sep])` | `csv.writer` — quotes only when a field needs it |
| `bb.http(url[, opts])` | `requests` / `curl \| python -c` — `{method, headers={}, body, insecure, timeout_ms}` → `{status, body}` or `{status=0, error="timeout"}` |
| `bb.mktemp([prefix])` | `tempfile.mkstemp` |
| `bb.getenv(name[, default])` | `os.environ.get` |
| `bb.now_ms()` | `time.monotonic()` in ms, for timings and soak loops |

`bb.http` never raises for a transport failure: the error is a field in the returned table, because "no answer" is a result a script must be able to branch on. It is only compiled in when Mbed TLS is (`BB_VENDOR_MBEDTLS`).

```lua
local rows = bb.csv_parse(bb.readfile("survey.csv"))
local header = table.remove(rows, 1)
local by_channel = {}
for _, r in ipairs(rows) do by_channel[r[1]] = (by_channel[r[1]] or 0) + 1 end
print(bb.csv_encode({header, {"6", by_channel["6"] or 0}}))
```

## Three traps, all found by the tests

- **The spare row table was returned instead of the result.** `l_bb_csv_parse` left the empty trailing row on the stack, so `return 1` handed back that table and the parse read as "0 rows". The fix pops it before returning.
- **`bb_http_do_one` takes an absolute deadline, not a timeout.** Passing `timeout_ms` directly made every request expire at once.
- **The epoch must be busybox's `monotonic_us()`, not `clock_gettime(CLOCK_MONOTONIC)`** — they differ on Darwin, and the first `bb.http` call timed out against a server that answered `nc` fine.

Also worth keeping: the test's httpd port is chosen at runtime. A fixed port collided with a listener left by an earlier run, which served 404 from a deleted directory and looked exactly like a `bb.http` defect.

## The guidance side

The companion edit to `skills/busybox-lua/SKILL.md` (pi-managed-tools) now leads with "default scripting language for analysis and multi-step fixes", lists the new helpers in a table against their Python equivalents, adds two worked recipes (CSV aggregation, a local HTTP probe), and states where Python still wins: numpy/pandas-scale numerics, anything needing a package that is not embedded, and existing Python that must stay Python.

```mermaid
flowchart LR
    A["task: read, transform, report, fix"] --> B{"needs numpy/pandas<br/>or an unembedded package?"}
    B -->|no| C["busybox_lua: bb.glob/grep/json/csv/sqlite/pcre/http/writefile<br/>one call, no install"]
    B -->|yes| D["Python with a venv"]
```

Tests: `tests/lua-helpers.sh` 12 checks; `tests/syntax.sh` 125; `tests/prek-bd.sh` 48. Patch `0220`.
