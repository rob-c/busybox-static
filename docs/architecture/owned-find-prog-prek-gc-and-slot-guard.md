---
title: "Owned `find_prog`, `prek gc`, and `bd close --require-slot`"
kind: "architecture"
summary: "The interpreter finder now returns owned memory (removing the static-buffer hazard), `prek gc` removes stale environments recursively, and `bd close --require-slot` enforces the merge slot."
tags: [prek, bd, gc, merge-slot, static-buffer, lua]
created: "2026-12-23T01:14:01.337Z"
updated: "2026-12-23T01:14:01.337Z"
---
`bb_syntax_find_prog()` returns a malloced string now instead of a `static char[]` — the hazard that made a node hook run `npm` is removed rather than avoided at call sites. `prek gc` collects environment directories the config no longer needs, and `bd close --require-slot` is the one place where the merge slot stops being advisory.

## The finder, fixed at the source

```c
char *FAST_FUNC bb_syntax_find_prog(const char *const *dirs, const char *name);
```

Two lookups in a row used to return the same buffer, so resolving `node` and then `npm` left the first pointer aimed at `…/npm`. Callers are now owners and free the result; `syntax.c` and `prek.c` were updated at all seven call sites.

## prek gc

```text
$ prek gc
1 environment(s) kept, 1 removed
$ ls .prek/envs
py-deps-88aa19            # the one the current additional_dependencies hash needs
```

- Keeps `envs/<hook-id>-<dep-hash>` entries a current hook would use, removes the rest.
- Removal is **recursive** — a venv is `bin/ lib/ include/ pyvenv.cfg`, and a one-level unlink left the tree behind (`rmdir: Directory not empty`, measured).
- `--caps` now carries `no_dependency_mechanism: ["language:lua"]`: a Lua hook runs, but there is nothing to install into it, and that is now stated rather than implied.

## bd close --require-slot

```text
$ BD_OWNER=bob bd close bd-2efc83 --require-slot
refusing to close bd-2efc83: --require-slot and the slot is free              exit 1
$ BD_OWNER=alice bd merge-slot acquire && BD_OWNER=alice bd close bd-2efc83 --require-slot
bd-2efc83 closed                                                             exit 0
```

Plus `bd list --label L` (also `-l`), which filters over ordinary labels and over the `gate:`/`state:` ones.

## Worth keeping from this round

Splicing the recursive remover with a scripted edit cost a round of unbalanced braces — the compiler caught it before any test ran, which is the argument for compiling after every structural edit rather than after a batch. The gc test asserts both the kept-count line and that the current environment survives, so a "collect everything" regression cannot pass.

Tests: `tests/syntax.sh` 98 checks (was 93), `tests/prek-bd.sh` 48. Patch `0206`.
