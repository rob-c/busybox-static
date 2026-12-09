---
title: "PCRE2's JIT needs three things, and two of them are in config.h"
kind: "gotcha"
summary: "Turning on PCRE2's JIT needs SUPPORT_JIT, SLJIT_PROT_EXECUTABLE_ALLOCATOR in config.h and secure_getenv→getenv for Darwin, or the first search -P segfaults."
tags: [pcre2, sljit, jit, darwin, vendor, search]
created: "2026-12-09T10:29:50.741Z"
updated: "2026-12-09T10:29:50.741Z"
---
Enabling PCRE2's JIT in this project is three things, and missing any one of them crashes the binary on the first `search -P`: `SUPPORT_JIT` in `config.h`, `SLJIT_PROT_EXECUTABLE_ALLOCATOR` in `config.h` (Apple Silicon has no writable-executable memory without MAP_JIT), and `secure_getenv` rewritten to `getenv` in sljit's POSIX allocator source, because Darwin has no such symbol. `search -P` over 400k lines: 4.11 ms with the JIT, 5.06 ms with the interpreter.

## The three pieces

- **Both flags belong in `config.h`, not on the compiler command line.** `build-vendor.sh` used to pass `-DSUPPORT_JIT` per file. That leaves `pcre2.h` (which `search.c` includes without `HAVE_CONFIG_H`) disagreeing with the objects, and the first `pcre2_match()` dies with `EXC_BAD_ACCESS (code=1, address=0x18)` in an unnamed PCRE2/JIT frame — no error message, no fallback.
- **`SLJIT_PROT_EXECUTABLE_ALLOCATOR` is what makes it work on arm64 macOS.** Without it sljit allocates executable memory the ordinary way, which the platform refuses; this was the actual cause of the segfault, not the header mismatch alone.
- **sljit's protected allocator calls `secure_getenv("TMPDIR")`,** declared under `#ifndef _GNU_SOURCE`. Darwin has neither the function nor `_GNU_SOURCE` semantics, so the call fails to link (or crashes if it links to something else). `fetch-vendor.sh` rewrites that one call to `getenv()` after copying the tree; the value only picks the directory for the temporary JIT file.

## Where this lives

`vendor/fetch-vendor.sh` does all three when `deps/sljit` exists in the pcre2 tarball; `vendor/build-vendor.sh` only *reports* whether the JIT is on. `vendor/pcre2/deps/sljit` is 1.7 MB and gitignored, like the other vendor trees, so a fresh clone gets it from the same fetch that already downloads pcre2.

```mermaid
flowchart LR
  A["pcre2-10.45.tar.gz"] --> B["deps/sljit -> vendor/pcre2/deps"]
  B --> C["config.h: SUPPORT_JIT + SLJIT_PROT_EXECUTABLE_ALLOCATOR"]
  B --> D["sljit: secure_getenv -> getenv"]
  C --> E["pcre2_jit_compile() in search.c"]
  D --> E
  E --> F["search -P on the JIT, interpreter fallback if compile fails"]
```

Re-check after any vendor change: `./build.sh darwin-arm64 && dist/darwin-arm64/bin/busybox search -P 'a.*a' file` must print matches, and `tests/grep-simd-parity.sh` / `search-parallel.sh` / `bb-grep-lua.sh` must stay green — they are the suites that exercise `-P` through `search` and `bb.pcre_match`.
