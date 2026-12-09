---
title: "The gitignore ignore-chain needs scopes, not pops, at a nested .git"
kind: "gotcha"
summary: "A nested repo must start a fresh gitignore rule *scope* (bb_gi2_set_scope) rather than popping the stack, and the ancestor chain must stop at the repo root — popping hides the parent's rules from later siblings."
tags: [rg, fd, gitignore, walk, nested-repo, ignore-scope]
created: "2026-12-09T11:23:47.252Z"
updated: "2026-12-09T11:23:47.252Z"
---
While building `rg`/`fd` on the shared walker, two ignore bugs cost most of the debugging time. Both are in the shape of the rule stack, not in any pattern matcher.

The stack loads in ascending precedence: user level (VCS defaults, `$XDG_CONFIG_HOME/git/ignore`), then the ancestor chain floored at the repository root, then each directory as the walk descends. A later rule wins, so precedence is load order.

## A nested repo needs a scope, not a pop

First attempt: on entering a directory that contains `.git`, `bb_gi2_pop(gi, global_mark)` to discard the ancestor chain. That is wrong twice over. The pop destroys the *parent's* rules, so the walk's later siblings lose them (`node_modules/` stopped being ignored after a nested repo was visited); and a child directory's exit pops back to the parent's mark, which unloads the parent's own `.gitignore` too.

The working model is a scope id per rule (`struct gi_rule.scope`). Rules load with the current scope; `bb_gi2_match_scoped()` ignores rules whose scope is neither 0 (user level) nor the walker's current scope. Entering a nested repo takes a fresh id; leaving restores the parent's id because the scope is a function parameter, not walker state.

## The ancestor chain must stop at the repo root

`bb_gi2_load_parents(gi, root, require_git, names)` finds the nearest directory containing `.git` and loads only the directories *between* it and the search root. Loading everything above it makes a `.gitignore` in `$HOME` apply to every repo below. When the search root is itself the repo root, nothing above it loads; when there is no `.git` anywhere, nothing loads unless `--no-require-git`.

```mermaid
flowchart TD
  U["user level rules (scope 0)<br/>.git, .hg, .svn, XDG git/ignore"]
  A["ancestor chain, floored at the repo root<br/>(scope 1)"]
  R["search root's .gitignore/.ignore/.rgignore<br/>(scope 1)"]
  D["each directory as the walk enters it"]
  N["nested .git -> new scope id<br/>ancestor and parent rules stop applying"]
  U --> A --> R --> D --> N
```

## Test shape that catches both

A fixture with a `*.log` rule in the outer repo, a `leaf.txt` rule in a nested repo made by `git init`, and one ignored file *inside* the nested repo. `tests/rg-fd-parity.sh` builds exactly that and diffs against upstream `rg`/`fd`; the two bugs above show up as one missing and one extra line.
