---
title: "Darwin launch cost is image size, so the grammars move to a dlopen()ed library"
kind: "instruction"
summary: "Measure launch cost as image size (8 µs/MB plus fixups); TS_LAZY=1 moves 53 tree-sitter grammars into a dlopen'd library, 62.8→6.4 MB and 4.36→3.61 ms p50."
tags: [latency, darwin, tree-sitter, dlopen, bench, startup]
created: "2026-12-09T14:41:25.677Z"
updated: "2026-12-09T14:41:25.677Z"
---
On darwin-arm64 the launch cost of this binary is its **image size**, not its code: busybox's own init is 24 µs and dyld+libSystem is 0.40 ms, but a 53-grammar build is 62.8 MB and every `busybox <applet>` pays for it. `TS_LAZY=1` moves the tree-sitter grammars into a `dlopen()`ed library and takes the binary to 6.4 MB and `busybox true` from 4.36 to 3.61 ms p50 (-17%).

## The measurement that decides where to spend effort

`build/bench-driver`, 150 runs after 25 warmups, floor `/usr/bin/true` ~1.8 ms:

| binary | size | `true` p50 | what it isolates |
| --- | ---: | ---: | --- |
| 16 KB stub (`int main(){return 0;}`) | 0.02 MB | 2.23 ms | dyld + libSystem = +0.40 over floor |
| grammars linked (`TS_LAZY=0`) | 62.8 MB | 4.36 ms | the default 0.10.0 image |
| grammars lazy (`TS_LAZY=1`) | 6.4 MB | 3.61 ms | grammars out of `__TEXT` |
| core-only build (14 grammars) | 17.5 MB | 4.06 ms | fewer tables |
| core + 45 MB *inert* const | 65 MB | 4.41 ms | raw bytes: +0.35 ms |
| 53 grammars linked | 62.8 MB | 4.68 ms | +0.27 ms more than inert |

So: **size costs 8 µs per MB, and pointer-bearing tables cost another ~6 µs per MB** in dyld fixups. Page faults barely move (312 stub vs 343 busybox), and `lbb_prepare` + dispatch measured 10 + 14 µs with a clock trace, so there is nothing to win in C.

## Turning it on

```sh
TS_LAZY=1 ./build.sh darwin-arm64
ls dist/darwin-arm64/lib/libbb_grammars.dylib     # installed beside bin/
BB_GRAMMARS=/path/to/libbb_grammars.dylib busybox ast def f.c main   # or point at it
```

The registry (`src/libbb/ts_langs.c`, patch 0085) keeps its public shape: `bb_ts_lang_at/by_name/by_path` return a resolved *copy* whose `fn` comes from `dlsym("tree_sitter_<name>")`, so every caller still runs `l->fn()` unchanged. Search order is `$BB_GRAMMARS`, then the binary's own directory, then `../lib`. With the library missing, languages resolve to a stub returning NULL and `ast`/`outline` report "unsupported language" instead of crashing.

```mermaid
flowchart LR
  A["busybox true / peek / grep"] -->|no grammar touched| B["6.4 MB image, 3.6 ms"]
  C["busybox ast / outline / bat / sg"] --> D["dlopen ../lib/libbb_grammars.dylib"]
  D --> E["dlsym tree_sitter_<lang>"]
  E --> F["parse as before"]
```

`runtime/build` note: the vendor stamp key includes `TS_LAZY`, so flipping the flag forces a vendor rebuild; without it the archive keeps the old objects.
