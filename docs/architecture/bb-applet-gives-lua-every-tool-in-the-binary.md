---
title: "Lua reaches every tool in the build: `bb.applet`, `bb.tools`, `bb.version`"
kind: "architecture"
summary: "`bb.applet()` runs any of the 426 applets in the binary from Lua, `bb.tools()` lists them, `bb.version()` reports the build — with native `bb.*` bindings kept for the hot libraries."
tags: [lua, bb.applet, integration, applets, tools]
created: "2026-12-26T04:24:45.786Z"
updated: "2026-12-26T04:24:45.786Z"
---
`bb.applet(name, args[, opts])`, `bb.tools()` and `bb.version()` give Lua access to every tool in the binary — all 426 applets — without a helper per tool, while the ~64 native `bb.*` bindings stay the fast path for the hot libraries.

## The three functions

```lua
local t = bb.tools()                 -- {rg=true, sqlite=true, ..., n=426}
local r = bb.applet("semver", {"compare", "1.2.3", "1.10.0"})
-- r.status == 0, r.stdout == "-1\n"
local h = bb.applet("sha256sum", {}, {stdin = "abc"})
-- r.stdout starts ba7816bf8f01
local bad = bb.applet("nosuchapplet")   -- status 127, stderr holds the message
print(bb.version())                   -- 1.39.0.git
```

- `args` is a table or a `"a b c"` string; `opts` is `{stdin, timeout_ms, cwd}`; the return is the same shape `bb.run` uses (`status`, `stdout`, `stderr`, and `error="timeout"` when the budget expires).
- `argv[0]` is this executable (resolved through `_NSGetExecutablePath` / `/proc/self/exe`) and `argv[1]` the applet name, so no shell is involved and nothing is quoted.
- `bb.tools()` reads the generated `applet_names` table busybox itself uses for `--list`, so it can never disagree with the binary.

## What that covers

Everything the build embeds and exposes: `json`/`yaml`/`toml`/`xml`, `sqlite`, `rg`/`fd`/`grep`/`search`, `ast`/`outline`/`index`, `semver`/`codec`/`cert`, `ports`/`procinfo`/`netstat`, `dnsq`/`sntp`/`nc`/`http`/`curl`, `sniff`/`proxy`/`catch`, `wifi`, `redteam`, `blueteam`, `prof`, `tree --scan`, `patchapply`, `checkpoint`, `plan`, `snapshot` — and future applets without touching Lua. The native bindings (`sqlite_query`, `treesitter_sexp`, `pcre_*`, `jq`, `git_open`, `zstd_*`, `http`, `csv_*`, `mcast_*`, `gpio`/`i2c`/`spi`/`usb`/`hid`/`nvme`/`scsi`/`serial`/`tun`/`dbus`/`xpc`) remain where a subprocess would be wasteful.

`bb.run` and `bb.applet` now share one `lua_capture` core (fork, pipes, `select` loop, timeout kill, wait), so they cannot drift on stream handling or deadlines.

```mermaid
flowchart LR
    A["Lua script"] --> B["bb.* native bindings<br/>(sqlite, tree-sitter, pcre2, jq, git2, http, zstd)"]
    A --> C["bb.applet(name, args)<br/>any of 426 applets, no shell"]
    C --> D["argv[0]=this binary, argv[1]=applet"]
    A --> E["bb.run(argv)<br/>external programs"]
    F["bb.tools()"] --> C
```

## Notes from the build

- Two missing closing braces in `ast.c` and `job.c` (another session's in-flight edit) broke the whole tree at `ast.c:684`; repaired so the build could be verified, and included in this patch.
- The API is `bb.applet(name, args)`, not `bb.applet({name, ...})`: the first argument is the applet name; a table there is rejected with a Lua argument error.

Tests: `tests/lua-helpers.sh` 29 checks (bb.tools count and membership, bb.version, bb.applet with semver compare, sha256sum over stdin, unknown applet → 127 with stderr, `--help` passthrough). `tests/syntax.sh` 125, `tests/prek-bd.sh` 48. Patch `0222`.
