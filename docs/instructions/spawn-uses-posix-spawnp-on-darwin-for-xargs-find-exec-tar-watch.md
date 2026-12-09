---
title: "spawn() uses posix_spawnp on Darwin for xargs/find -exec/tar/watch"
kind: "instruction"
summary: "On Darwin `spawn()` in libbb/vfork_daemon_rexec.c uses posix_spawnp with no file actions and errno from the return code; xargs/find -exec/tar/watch/timeout all go through it, and xargs must still return 123 on a failed child."
tags: [spawn, posix_spawn, vfork, darwin, xargs]
created: "2026-12-08T21:43:56.604Z"
updated: "2026-12-08T21:43:56.604Z"
---
`spawn()` in `src/libbb/vfork_daemon_rexec.c` is the one call site behind `xargs`, `find -exec`, `tar`, `watch`, `timeout` and the shell's external commands, and on Darwin it now uses `posix_spawnp()` instead of `vfork()`+`execvp()`. `vfork()` is deprecated there, `fork()` copies the page tables of a 15 MB process, and `posix_spawnp()` takes the same in-kernel path as launchd — PATH search included, which is what `execvp` was doing.

```text
xargs / find -exec / tar / watch / timeout / ash external cmd
        └─ spawn(argv)                      src/libbb/vfork_daemon_rexec.c
             ├─ __APPLE__  → posix_spawnp(&pid, argv[0], NULL, &attr, argv, environ)
             │                  rc != 0 → errno = rc; return -1     (xspawn() message path)
             └─ otherwise  → vfork() + BB_EXECVP()                  (Linux / nommu, unchanged)
```

## Doing it without changing behaviour

- Keep `fflush_all()` first: stdio buffers belong to the parent and the child inherits the descriptors.
- Pass `NULL` for the file actions — the child must inherit everything exactly as after `vfork` — and `posix_spawnattr_setflags(&attr, 0)` so the signal state is inherited rather than reset.
- `posix_spawn` returns an errno-shaped status, not -1: `if (rc != 0) { errno = rc; return -1; }` keeps `xspawn()`'s "can't execute" path working.
- Wrap the block in `#if defined(__APPLE__) … #else … #endif` and leave the `vfork()` implementation untouched for Linux, where it is the cheaper primitive and busybox relies on it for nommu.
- `#include <spawn.h>` and `extern char **environ;` go inside the `__APPLE__` branch next to the function (this file includes `busybox.h`, not `libbb.h`).

## Checking it

- `printf 'a\nb\nc\n' | busybox xargs -n1 echo` prints three lines; `busybox find . -name x -exec busybox echo FOUND {} \;` runs; `printf 'x\n' | busybox xargs -I{} busybox echo got {}` prints `got x`.
- `busybox xargs -n1 busybox false < /dev/null; echo $?` must be **123** — xargs' documented "some invocation exited 1-125", which proves the child's status still travels back.
- `./test.sh dist/darwin-arm64/bin/busybox` (201 checks) and `./build.sh linux-arm64` (must still build; the vfork path is untouched).
