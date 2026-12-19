---
title: "A TS_LAZY build ships two files, and the payload is unchanged"
kind: "discovery"
summary: "TS_LAZY=1 emits bin/busybox plus lib/libbb_grammars.dylib (+115 KB total); without it ast exits 2, sg now errors instead of segfaulting, and index silently yields symbols=0."
tags: [darwin, tree-sitter, release, packaging, lazy, crash]
created: "2026-12-09T15:41:38.187Z"
updated: "2026-12-09T15:47:14.457Z"
---
A `TS_LAZY=1` build emits **two** artifacts per target: `dist/<target>/bin/busybox` (6,398,272 bytes) and `dist/<target>/lib/libbb_grammars.dylib` (56,510,168 bytes) — 62,908,440 bytes in total against the single-file default's 62,793,488, i.e. **+115 KB, not a size win**. What shrinks is the image mapped per invocation (6.4 MB instead of 62.8 MB), which is the 15–17% launch win and the ~15% `sh -c` win.

## Blast radius when the second file is missing

Verified by copying the binary alone into an empty directory:

| applet | without the dylib | with it |
| --- | --- | --- |
| `ast def/query/diff/dump` | `ast: unsupported language for 't.c'`, exit 2 | works |
| `sg` / `ast-grep` | `no grammars loaded (… install libbb_grammars.dylib beside the binary or set BB_GRAMMARS)` — **segfaulted before patch 0089** | works |
| `index build` | succeeds with `symbols=0` (silent tree-sitter-less index) | `symbols=2` |
| `outline`, `codestat`, `bat --diff`, `difft` | work (own scanners/lexers; `difft` falls back to `Text`) | works |

Search order is `$BB_GRAMMARS`, then the binary's own directory, then `../lib/` — the dylib beside the binary is enough, verified from a directory holding just `busybox` + `libbb_grammars.dylib`.

## The crash this turned up (patch 0089)

`bb_ts_lang_by_name/by_path` handed back a row whose `fn` was a stub, so `sg` passed a NULL `TSLanguage` into tree-sitter and died with SIGSEGV (rc=139) instead of reporting an unsupported language. Fixed on both sides: the registry leaves `fn` NULL *and* refuses to hand out such a row, and the four unguarded `->fn()` dereferences (`ast_grep_applet.c` ×3, `difft_applet.c` ×1) check it. `sg` with no grammars now exits 1 with that message; `ast langs` still lists all 53 names without loading anything.

```mermaid
flowchart LR
  A["TS_LAZY=1"] --> B["bin/busybox 6.4 MB"]
  A --> C["lib/libbb_grammars.dylib 56.5 MB"]
  B --> D{"dylib findable?"}
  D -->|"yes: BB_GRAMMARS, same dir, ../lib"| E["ast, sg, index, bat parse"]
  D -->|no| F["ast exit 2, sg exit 1 with a message, index symbols=0"]
```

## Packaging state

- `build-all.sh` does **not** pass `TS_LAZY`, so releases stay single-file by default.
- `pack-release.sh` has an (uncommitted) block that installs the dylib as a second asset `<P>-<target>.grammars.dylib`.
- `mklipo.sh` has no grammars handling: a *universal* lazy build would produce `dist/darwin-universal/bin/busybox` with no matching universal dylib, so universal + lazy is unsupported until mklipo lipos it too.
- `patches/` has two files numbered `0076` (`appletlib-list-single-write`, `ts-langs-unified-symbols`), which is the `bad=1` that `patchcheck` reports; that collision is not from the lazy-grammar patches.
