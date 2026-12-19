---
title: "A file in the tree may be a FIFO — never open it blindly"
kind: "rule"
summary: "Never fopen() a tree-chosen path: grep -r and 21 of 39 applets blocked forever on a FIFO and plan spun to 600 MB on /dev/zero. Walks skip non-regular files; agent applets refuse them via bb_open_read_regular(); classic filters keep POSIX blocking."
tags: [liveness, fifo, grep, plan, writefile, dos, peek, json]
created: "2026-12-18T00:26:41.940Z"
updated: "2026-12-18T02:57:08.280Z"
---
A file in the working tree can be a FIFO, a device or an endless stream, and any applet that opens it must decide up front. Three shipped hangs came from `fopen()`/`open()` on a path the tree chose: `grep -r` blocked on the first FIFO it met in a walk, `plan` blocked on a FIFO plan file or spun to 600 MB on `/dev/zero`, and **21 of 39 probed applets blocked forever when a FIFO was named on the command line** (`peek p.fifo`, `json -f p.fifo`, `writefile p.fifo`, `jq`, `bat`, `yq`, `mlr`, `replace`, `sd`, `outline`, `check`, …).

## The rule

- **Recursive walks read regular files only.** Skip `S_ISFIFO`, `S_ISSOCK`, `S_ISCHR`, `S_ISBLK` entries with a message; a path the *user named* is still read whatever it is (`grep x /dev/null` must keep working).
- **State files inside the tree are untrusted.** Open `O_RDONLY|O_NONBLOCK|O_NOFOLLOW`, `fstat`, require `S_ISREG`, cap the size, refuse loudly.
- **Agent applets refuse a non-regular input too.** `bb_open_read_regular()` (libbb) is the one helper: `O_NONBLOCK` so a FIFO is refused in microseconds, `S_ISREG` required, `ENOENT` left alone for the caller, one message naming the reason. It is wired into `xmalloc_open_read_close()` (so `json`, `vi`'s `EXINIT`, `run`, `lsblk`, `/etc/services` all inherit it) and into `peek`, `writefile`, `replace`, `sd`, `yaml`, `toml`, `xml`, `gron`, `outline`, `sqlite --import`, `bat`, `yq`, `mlr`.
- **Classic filters keep POSIX behaviour.** `cat`, `sed`, `awk`, `od`, `hexdump`, `strings`, `diff`, `cmp` still block on a named FIFO, because a pipeline depends on it. `jq` still blocks too: it is the vendored upstream CLI and its file open is inside that code.
- **A writer must not replace a FIFO with a file.** `writefile` now refuses a target that exists and is not regular/symlink ("target is not a regular file") instead of renaming over a pipe another process may be using.

```mermaid
flowchart TD
  A["path handed to an applet"] --> B{"named on the command line?"}
  B -->|"no: found by a walk"| D{"S_ISREG?"}
  D -->|no| E["skip + one message"]
  D -->|yes| F["read"]
  B -->|"yes, agent applet"| G["bb_open_read_regular: O_NONBLOCK + S_ISREG"]
  G -->|"regular"| F
  G -->|"FIFO / device"| H["refuse in µs: 'refusing to read non-regular file'"]
  B -->|"yes, classic filter"| I["block like cat (POSIX)"]
  J["state file in the tree"] --> K["O_RDONLY|O_NONBLOCK|O_NOFOLLOW + size cap"]
```

## How to prove a fix

`tests/liveness-no-block.sh` (37 checks, < 1 s) builds a tree with a FIFO and a symlink to it, then runs `grep -r/-R/-l/-c`, `rg`, `fd`, `files`, `scc`, `codestat`, `search`, `tar -cf`, `diff -r`, `plan list/next` against a FIFO / `/dev/zero` symlink, and the 14 named-FIFO refusals — each under a hard `timeout`, so a block is a failure by construction. It also asserts `writefile` still replaces a regular file and leaves the FIFO a FIFO.

Implementation notes: `grep` has two walk paths and BOTH needed the guard. `plan`'s `load()` uses `open()+fdopen()` now. And in a test suite, an undefined `x()` resolves to `/opt/X11/bin/x`, which waits for a display — define the helper or the suite hangs.
