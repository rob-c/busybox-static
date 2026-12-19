# darwin_lazy

## What it does

`src/include/darwin_lazy.h` gives a Darwin applet access to CoreFoundation,
IOKit and the other frameworks without a `-framework` flag on the link line:
`bb_darwin_lazy_init()` resolves the symbols with `dlopen`/`dlsym` on first use,
`bb_cfstr_cached()` builds a `CFString` from a C string and caches it.

## How it does it

The header declares the handful of symbols an applet needs as function pointers
(`bb_dl_*`), resolves them from `/System/Library/Frameworks/...` at first call,
and returns a failure the applet can report if the framework is absent. String
conversion goes through a small cache because `CFStringCreateWithCString` is the
expensive part of every IOKit query.

Three traps are encoded in the header's contract: a framework must not appear as
two link tokens (`-Wl,-framework,IOKit` is one argument, `-framework IOKit` is
two), `<locale.h>` must be included before `libbb.h` or the `setlocale` macro eats
the CoreFoundation prototype, and `CFSTR` is only valid for string literals — a
runtime path needs `bb_cfstr_cached`.

## Why that's useful

The `-pure` Darwin build is libSystem-only on purpose: it runs where the
frameworks are unavailable or unwanted, and it stays loadable on a locked-down
host. Lazy binding gives the same binary the GPU counters and the sandbox on a
normal Mac without giving up that contract — the capability is discovered at
runtime, not demanded at link time.
