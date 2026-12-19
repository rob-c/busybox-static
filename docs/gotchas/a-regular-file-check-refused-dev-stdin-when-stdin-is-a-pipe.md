---
title: "A regular-file check refused /dev/stdin when stdin is a pipe"
kind: "gotcha"
summary: "Wiring bb_open_read_regular into xmalloc_open_read_close refused /dev/stdin when stdin is a pipe; exempt descriptor aliases and keep S_ISREG for real paths."
tags: [fifo, dev-stdin, xmalloc_open_read_close, oci, regression, liveness]
created: "2026-12-18T03:28:10.867Z"
updated: "2026-12-18T03:28:10.867Z"
---
Putting `bb_open_read_regular()` behind `xmalloc_open_read_close()` closed the FIFO hangs in one stroke, and immediately broke the POSIX way of naming an open descriptor: with stdin a pipe, `/dev/stdin` **is** a FIFO, so `peek /dev/stdin`, `yaml /dev/stdin` and `check -f /dev/stdin` started refusing. That is the trade a shared helper always makes; the fix is to exempt descriptor aliases, not to drop the check.

```text
cmd | peek /dev/stdin      -> fstat(/dev/stdin) is a FIFO  -> refused (regression)
         |
         v
bb_path_names_open_fd(): /dev/stdin, /dev/stdout, /dev/stderr,
                         /dev/fd/N, /proc/self/fd/N with fcntl(N, F_GETFD) != -1
         |
         +--> descriptor alias: allowed, type is the caller's business
         +--> anything else:     S_ISREG required, refuse in microseconds
```

## The regression, measured

```
$ printf '{"a":1}\n' | busybox peek /dev/stdin
peek: refusing to read non-regular file '/dev/stdin'          # after the helper landed
$ printf '{"a":1}\n' | busybox peek /dev/stdin
/dev/stdin lines=1-1 version=sha256:…                          # after the alias exemption
```

The same shape hit `yaml /dev/stdin` and `check -f /dev/stdin`; `json` was unaffected because it reads stdin through its own path. A *real* FIFO must still be refused (`peek p.fifo` -> `rc=1` in microseconds), and it is.

## The rule

- Exempt every path that names an already-open descriptor: `/dev/stdin`, `/dev/stdout`, `/dev/stderr`, `/dev/fd/N`, `/proc/self/fd/N`, and verify with `fcntl(N, F_GETFD)` so a *text* file called `3` in `/dev/fd` cannot fabricate one.
- Keep `S_ISREG` for everything else: a tree can ship a FIFO, and a symlink to `/dev/zero` is an endless read.
- When you harden a function used by fifteen applets, test the *named* cases too, not just the tree-chosen one: `xmalloc_open_read_close` is also `/etc/services`, `/proc/cmdline`, `.git/HEAD`, `EXINIT` and every `--file` flag.

## And the new applet is part of the class

`oci inspect <layout>` blocked forever when a blob inside the layout was a FIFO — the layout directory is tree-chosen, so a repository can ship exactly that. Fixed by routing its `read_file_str()` through `bb_open_read_regular()` (measured: refuse in µs instead of a 2 s kill). A new applet inherits the class until it is given the helper; `tests/security-boundaries.sh` H12 pins this one.
