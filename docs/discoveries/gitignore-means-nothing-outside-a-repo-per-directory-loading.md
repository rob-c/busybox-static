---
title: ".gitignore means nothing outside a repo — per-directory loading must be gated too"
kind: "discovery"
summary: "rg and fd ignore .gitignore entirely outside a git repo, and --no-ignore-vcs drops it inside one; libbb/fastwalk.c filters the per-directory name list via bb_gi2_repo_at() so a repo-less tree lists files upstream lists."
tags: [rg, fd, gitignore, require-git, fastwalk, parity]
created: "2026-12-09T11:34:00.347Z"
updated: "2026-12-09T11:34:00.347Z"
---
Both `rg` and `fd` refuse to honour `.gitignore` outside a git repository: with no `.git` anywhere above the search root, `skip.txt` listed in `./.gitignore` is still reported. The first implementation honoured per-directory `.gitignore` unconditionally and only treated the *ancestor chain* as repo-gated, so it silently dropped files that upstream lists. The parity fixture hid it because it always ran inside `git init`'d directories; it surfaced only when the fixture was built under `arch -x86_64`, where `git init` did not run.

## The rule

- `.gitignore` files load only when `require_git` is off or a `.git` exists at or above the search root.
- `.ignore` and `.rgignore`/`.fdignore` always load — they are not VCS files.
- `--no-require-git` (fd) and `--no-ignore-vcs` (both) drop `.gitignore` from the per-directory name list even inside a repo.

`libbb/fastwalk.c` decides this once per walk: `bb_gi2_repo_at(root_abs)` walks up looking for `.git`, and `dot_names_without_vcs()` filters `.gitignore` out of the caller's list when it is not applicable.

```mermaid
flowchart TD
  R["bb_fw_walk(root)"] --> Q{"require_git?"}
  Q -->|no| A["keep caller's dot_names"]
  Q -->|yes| G{"bb_gi2_repo_at(root)?"}
  G -->|yes| A
  G -->|no| F["dot_names_without_vcs()<br/>.gitignore dropped,<br/>.ignore/.rgignore kept"]
  A --> D["walk_dir: load names per directory"]
  F --> D
```

## Where it is tested

`tests/rg-fd-parity.sh` builds `$T/outside` with a `.gitignore` naming a file present there, and runs `fd '' ../outside`, `rg --files ../outside`, `rg --no-ignore-vcs --files ../outside` plus `fd --no-require-git` against upstream. Five cases, all previously one line short.
