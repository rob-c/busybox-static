---
title: "Darwin GETOPT_RESET() must set optind = 1, optreset = 1 (not optind = 0)"
kind: "gotcha"
summary: "BusyBox's GETOPT_RESET() used optind = 0 (glibc/musl convention), which leaves Apple BSD getopt() at index 0 so in-process applets like awk parse argv[0] as the program and fail; on __APPLE__, GETOPT_RESET() must be (optind = 1, optreset = 1)."
tags: [darwin, getopt, ash, nofork, ev-exit, awk, patch-0056, gotcha]
created: "2026-12-09T00:35:00.000Z"
updated: "2026-12-09T00:35:00.000Z"
---
In `src/include/libbb.h`, BusyBox defined `GETOPT_RESET()` as `(optind = 0)`. That works on glibc and musl (where `optind = 0` re-initializes the GNU scanner and advances to `argv[1]`), so every Linux build and every applet that uses `getopt32()` (which wraps `getopt_long`) looked fine.

On macOS (`__APPLE__`), Apple's BSD `getopt()` treats `optind = 0` literally as index `0` instead of resetting, and requires `optreset = 1` with `optind = 1`.

## How it surfaces

When `ash` dispatches a non-NOFORK applet in-process on `EV_EXIT` (`patches/0056`), `ash` itself has already parsed `-c` via `getopt()`, then calls `GETOPT_RESET()` before `run_applet_no_and_exit()`. `awk` calls plain `getopt()` directly (`editors/awk.c`), so with `optind = 0` it read `argv[0]` (`"awk"`) as the awk program and `argv[1]` (`"END{print NR}"`) as an input filename:

```text
$ busybox sh -c "busybox awk 'END{print NR}' in.txt"
awk: END{print NR}: No such file or directory
```

## The fix

In `src/include/libbb.h` (`patches/0056`):

```c
#if defined(__APPLE__)
# define GETOPT_RESET() (optind = 1, optreset = 1)
#else
# define GETOPT_RESET() (optind = 0)
#endif
```

And reset `option_mask32 = 0` alongside `GETOPT_RESET()` before calling `run_applet_no_and_exit()` in `shell/ash.c`.
