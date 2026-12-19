---
title: "Four more readers blocked on a tree-chosen FIFO: lua require, log, duckdb, mark"
kind: "gotcha"
summary: "lua `require`, `log`, `duckdb` and `mark` blocked on FIFOs the tree chose; each blocks in a different layer, so each fix is at a different call site."
tags: [fifo, liveness, lua, run, duckdb, mark, dos]
created: "2026-12-18T02:59:01.891Z"
updated: "2026-12-18T02:59:01.891Z"
---
Four more readers besides `grep -r` and `plan` blocked forever on a FIFO the tree chose, and each needed a different fix because the blocking `open()` sat in a different layer. Measured on this port; `tests/security-boundaries.sh` section H now pins all of them under a hard timeout.

```text
caller names the path  -> read whatever it is   (cat fifo, wc fifo block: POSIX, on purpose)
tree chooses the path  -> untrusted:
   lua require("m")        package.searchers[2] -> fopen()      -> lstat + S_ISREG searcher
   log -D DIR RUN          read_all() open() then fstat()       -> O_NONBLOCK|O_NOFOLLOW + S_ISREG
   duckdb DB "<sql>"       header-sniff open()                  -> stat() first (follows links) + O_NONBLOCK
   mark (inside a run)     open(O_APPEND) on a FIFO             -> O_NOFOLLOW|O_NONBLOCK
```

## What blocked, and where the fix belongs

| command | blocked in | fix |
| --- | --- | --- |
| `lua -e 'require("fifomod")'` with `./fifomod.lua` a FIFO | stock Lua `luaL_loadfilex` → `fopen()` inside the `package.searchers[2]` file searcher | a C searcher (`bb_lua_safe_searcher` in `miscutils/lua_applet.c`, installed after `luaL_openlibs`) that walks `package.path`, `lstat`s each candidate, loads only `S_ISREG` |
| `log -D DIR RUN`, `--meta`, `--verify` with `DIR/RUN/meta` a FIFO | `read_all()` in `coreutils/run.c`: `open(O_RDONLY)` then `fstat()` *after*, so the open blocks first | `O_RDONLY\|O_NONBLOCK\|O_NOFOLLOW`, `fstat`, require `S_ISREG`, cap 256 MB |
| `duckdb FIFO "select 1"` | the header-sniff `open(db_path, O_RDONLY)` in `miscutils/duckdb_applet.c` | `stat()` first (follows symlinks, so a symlinked DB still works), refuse non-`S_ISREG`, sniff open `O_NONBLOCK` + `fstat` re-check. `O_NOFOLLOW` alone is wrong: it makes the check skip for a symlink |
| `mark` in a run whose marks file is a FIFO | `open(..., O_WRONLY\|O_CREAT\|O_APPEND)` in `miscutils/mark.c` | add `O_NOFOLLOW\|O_NONBLOCK` — a write blocks on an unread FIFO too |

## The rule this extends

- The distinction is **who chose the path**, not whether it is a FIFO. A caller-named path is read whatever it is; a path the tree chose — a module through `package.path`, a run dir under `-D .`, a state file — is untrusted.
- Prefer `stat()` over `lstat()` when the semantic object is the file (symlink to a real database is legitimate); use `lstat()` when the object must be exactly that inode (module loader, artifact).
- `O_NONBLOCK` is a no-op on a regular file, so pass it on every defensive open.

## Proving it

Section H of `tests/security-boundaries.sh` builds one tree with a FIFO, a `/dev/zero` symlink, a FIFO `meta` and a FIFO module, then runs `grep -r`, `rg`, `peek`, `log`, `lua` and `duckdb` through `timeout 6`; a timeout is a failure by construction, so a regression fails instead of hanging CI. Section G is the exit-status counterpart.
