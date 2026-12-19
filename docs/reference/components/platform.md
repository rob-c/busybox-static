# platform and sysinfo_compat

## What it does

`src/include/platform.h` is busybox's platform layer (the one that decides whether
`off_t` is 64-bit, whether `O_NOFOLLOW` exists, whether `strcasecmp` is spelled
`_stricmp`). `src/include/sysinfo_compat.h` adds the system-information structs
and calls the four targets do not agree on — load average, memory, CPU count —
so an applet can ask once and get an answer on every target.

## How it does it

`platform.h` is macro surgery over the compiler's own feature claims; the fork's
changes are the `_WIN32` path (mingw-w64 with the native APIs where POSIX
provides them) and the Apple-specific bits. `sysinfo_compat.h` picks the
mechanism per target: `sysctl(3)` on Darwin/BSD, `sysinfo(2)`/`/proc` on Linux,
`GlobalMemoryStatusEx`/`GetNativeSystemInfo` on Windows.

## Why that's useful

Four targets is four times the chance that a `#ifdef` is wrong somewhere nobody
compiles. Putting the divergence in one header means an applet is written once,
and a cross-target build is the test: the fork's rule is that both halves of
every platform conditional get compiled on every change, because a
Darwin-only syntax check hides every `_WIN32` error.
