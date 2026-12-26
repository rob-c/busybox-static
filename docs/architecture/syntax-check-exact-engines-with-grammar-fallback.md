---
title: "`syntax` verifies bash, python and lua before a hook runs — exact first, grammar as fallback"
kind: "architecture"
summary: "Use `busybox syntax` (and `prek run --check-syntax`) to verify bash/python/lua before running: exact via the installed interpreter or embedded Lua, tree-sitter only as a labelled fallback."
tags: [syntax, lua, python, bash, prek, bd, tree-sitter, exit-codes]
created: "2026-12-22T23:47:06.289Z"
updated: "2026-12-22T23:47:06.289Z"
---
`busybox syntax` answers "does this parse?" for the three languages this fleet scripts in, and `prek run --check-syntax` reuses the same engine so a hook never receives a file that does not parse. Exact checks come from the real tool when one is installed; the tree-sitter grammar is only the fallback, and the verdict says which engine produced it.

## The three engines

| Language | Engine | Exact? |
|---|---|---|
| lua | the embedded Lua 5.4 compiler (`luaL_loadbuffer`/`luaL_loadfile`) | yes — it is the same compiler that would run the script |
| bash | an installed `bash`/`sh` with `-n`, resolved from `/bin`, `/usr/bin`, `/usr/local/bin`, `/opt/homebrew/bin` or `$SYNTAX_SH` | yes for that shell |
| python | an installed `python3` running `ast.parse`, same directory list or `$SYNTAX_PYTHON` | yes for syntax |
| any | `tree-sitter-bash` / `tree-sitter-python`, when no interpreter is found | no — grammar-level, labelled as such |

Exit codes: `0` everything parsed, `1` a syntax error, `2` usage, `3` nothing could be checked. `-J` is schema-1 JSON with per-file `state`, `engine`, `line`, `col`, `message`; `-l LANG -` reads stdin (spooled to a temp file, because the checker's own stdin is not ours); `--caps` lists the engines.

```text
$ busybox syntax bad.sh good.py
error   bash     bad.sh:4:0  bad.sh: line 4: syntax error: unexpected end of file
ok      python   good.py
2 file(s): 1 error(s), 0 could not be checked                          exit 1
```

## Why not grammar-only

`tree-sitter` recovers from errors and can return a tree with no `ERROR` node for input the interpreter rejects — measured: `def f(:` and an unterminated `if … then` both parsed "ok" through the grammar, and both are syntax errors to `python3 -c 'ast.parse'` and `bash -n`. A linter that reports a broken file as clean is worse than no linter, so the exact checker is tried first and the grammar is what happens when nothing is installed.

## Integration points

- `prek run --check-syntax` checks the selected file set before any hook and exits 1 with `hooks not run` when a file fails.
- The engine is `bb_syntax_check()` in `src/miscutils/syntax.c`, exported with `FAST_FUNC` so `prek` links the same object (`lib-$(CONFIG_PREK) += syntax.o`).

## Two build facts this ran into

- **The objdir keeps a copy of each `Kbuild`.** A new `lib-…` line in `src/<dir>/Kbuild` is invisible until it is also copied into `build/<target>/<dir>/Kbuild` and the archive rebuilt — otherwise the link fails with `_bb_syntax_check not found` while the source looks correct.
- **A brand-new shared object was not picked up at all** in this tree (`lib-y += syntax_check.o` and `lib-$(CONFIG_X) += syntax_check.o` both ignored for a file that did not previously exist). Consolidating the engine into `syntax.o` — an object the build already archives — sidesteps it entirely, which is why the shared code lives in the applet's own translation unit rather than `libbb`.

## bd and prek verbs added

- `bd`: `note`, `assign`, `priority`, `label`/`tag`, `link`, `delete` (also drops references so `ready` never points at a ghost), `children`, `todo`.
- `prek`: `--check-syntax`, which is the only new flag this round.

`tests/syntax.sh` asserts 31 behaviours: all three languages, the shebang path, stdin, JSON validity, the unknown-language exit code 3, `prek --check-syntax` refusing a broken staged file and allowing a fixed one, and each new bd verb round-tripping through `bd show -J`.
