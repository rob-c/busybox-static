# tree-sitter and ts_langs

## What it does

53 language grammars are vendored and linked in, and `src/include/ts_langs.h`
maps an extension (and, where it matters, a filename) to the right grammar, so
`ast`, `ast-grep`/`sg`, `outline`, `index`, `difft` and `codestat` parse source
without a per-language code path.

## How it does it

`vendor/treesitter/` holds the runtime plus the grammars; `vendor/grammar-manifest.txt`
and `vendor/download-grammars.sh` record exactly which upstream revision each one
came from, and `vendor/checksums.sha256` pins the download. The grammars are
compiled into the binary (or a dylib in the Darwin one-dylib layout), and
`ts_langs.h` is the only place that knows the mapping, so adding a language is a
table row plus a vendored directory.

`BB_TS_CORE_ONLY` and `BB_TS_LAZY` are build knobs: core-only drops grammars for
a small binary; lazy loads a grammar on first use, which is how the Darwin build
keeps start-up cheap with all 53 present.

## Why that's useful

A structural question — where is this defined, where is it called, what does this
diff actually change — cannot be answered by text matching, and a per-language
parser would be a second project. Vendoring the grammars turns "supports C, Go,
Python, Rust, TypeScript, …" into a table, and pinning their revisions is what
keeps a build reproducible.
