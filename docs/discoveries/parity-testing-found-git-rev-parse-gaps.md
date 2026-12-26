---
title: "Parity testing found `git rev-parse` gaps that break upstream prek"
kind: "discovery"
summary: "Comparing upstream `prek` with `busybox prek` exposed two git-applet defects — no `--git-path` and wrong argv-order output — that block any tool shelling to git; `git diff -z` is the next gap."
tags: [parity, prek, git, rev-parse, git-path, harness]
created: "2026-12-23T02:40:03.232Z"
updated: "2026-12-23T02:40:03.232Z"
---
Parity testing started, and it found two real defects in this tree's `git` applet within minutes — both of which block any tool that shells to git from PATH, upstream `prek` included. `tests/parity-prek.sh` runs upstream `prek` and `busybox prek` over one fixture and compares exit status and hook reporting.

## What parity found

```text
error: Command `/…/busybox-applets/git rev-parse --absolute-git-dir --git-common-dir
       --git-path hooks --show-toplevel` exited with an error:
git: '--git-path' is not supported by busybox git (use system git)
```

1. **`git rev-parse --git-path <name>` was refused.** Upstream `prek` calls it on every invocation, so with busybox git on PATH it could not run at all. Implemented: `$GIT_DIR/<name>`, absolute paths passed through.
2. **rev-parse printed answers in a fixed order**, not argv order — so the four-value call above produced four values in the wrong sequence, and any tool parsing positionally would read the toplevel as the git dir. Answers are now emitted in the order asked for, measured both ways round.

After the fix, with a shim putting this build's git first on PATH, upstream `prek` gets past rev-parse and then needs:

```text
git diff --name-status -z --no-renames --no-relative --no-ext-diff --ignore-submodules
git: '-z' is not supported by busybox git (use system git)
```

That is the next concrete gap — `-z` for `diff` (`ls-files` already has it) — and it is recorded rather than guessed.

## The harness

- One fixture repo, three hooks: passing, failing (filtered to `stages: [manual]`), and file-filtered.
- Compares exit status and whether each binary reports the hook, plus `validate-config` and the hook ids from `list --json`.
- Reports **SKIP** when upstream is absent, because "could not compare" is not parity.

```mermaid
flowchart LR
    A["fixture repo"] --> B["upstream prek"]
    A --> C["busybox prek"]
    B --> D["exit status, hooks reported"]
    C --> D
    D --> E{"same?"}
    E -->|no| F["DIFFER line"]
    E -->|yes| G["agreed"]
```

## Why this matters more than another verb

Twelve rounds measured *surface*: which commands exist. This measures *behaviour*, and the first run showed the difference is not academic — a missing `--git-path` made a released tool fail entirely. The same class of bug is invisible to a coverage ratio.

Tests: `tests/syntax.sh` 120, `tests/prek-bd.sh` 48, `tests/parity-prek.sh` 7 comparisons (0 agreed, 7 differed until both binaries see the same git — the harness is honest about which side failed). Patch `0211`.
