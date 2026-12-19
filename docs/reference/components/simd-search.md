# simd_search

## What it does

`src/include/simd_search.h` provides literal search primitives that every
searching applet uses:

```c
int         bb_simd_engine(void);            /* which kernel is live */
const char *bb_simd_engine_name(void);       /* "neon", "sse2", "swar", … */
const void *bb_memmem_simd(hay, hlen, needle, nlen);
const void *bb_memmem_ci_simd(hay, hlen, needle, nlen);
struct bb_mset *bb_mset_new(patterns, lens, count, icase);  /* many at once */
```

## How it does it

`bb_memmem_simd` is a SIMD first-byte scan plus a verified compare: NEON on
arm64, SSE2 on x86-64, and a SWAR word-at-a-time fallback that works on any
32/64-bit target (including the `_WIN32` build). `bb_mset` is the multi-pattern
form — a set of literals matched in one pass — which is what `rg` uses to skip
the regex engine when the pattern has a literal core.

The engine is selected once at start-up (`bb_simd_engine`) and named, so a
benchmark can say which kernel produced the number instead of assuming.

## Why that's useful

Search is the most-executed operation in an agent loop: `rg`, `grep`, `fd`, `scc`,
`harvest`, `ast-grep` and `git grep` all spend most of their time looking for a
literal. Skipping the regex engine when a literal is enough is the difference
between a full-tree search finishing inside one tool call and not. The named
engine exists because "fast on my machine" is not a measurement.
