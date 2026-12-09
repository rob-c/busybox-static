---
title: "`vi -c` only implements s, d, w, q and set, so it cannot cover the editor"
kind: "discovery"
summary: "This busybox vi's ex parser only implements s, d, w, q and set; :g :y :m :t :u :r and ranged :w are accepted no-ops, so vi.c needs pty keystrokes, not -c commands."
tags: [vi, coverage, ex-commands, pty]
created: "2026-12-09T12:46:26.051Z"
updated: "2026-12-09T12:46:26.051Z"
---
`vi -c CMD` looks like a way to cover `editors/vi.c` without a pty, and it is not: this busybox vi implements only `s`, `d`, `w`, `q` and `set` in the ex parser. Everything else — `:y`, `:put`, `:j`, `:m`, `:t`, `:g`, `:v`, `:co`, `:k`, `:u`, `:f`, `:=`, a bare line address, a search address, `:r file`, ranged `:w` — is accepted and changes nothing, so a suite written against real vi semantics fails and a suite written against these semantics asserts no-ops.

## What was probed

`printf 'alpha\nbeta\ngamma\ndelta\nepsilon\n' > p.txt; busybox vi -c '<cmd>' -c 'wq' p.txt </dev/null` then read the file:

| command | effect |
| --- | --- |
| `2s/beta/BETA/`, `%s/a/A/g`, `1,2s/a/X/` | works |
| `2d`, `1,2d`, `$d` | works |
| `:w out`, `:wq`, `:q`, `:q!` | works |
| `set nu` … `set showmode` (any option) | accepted, nothing observable |
| `:y`, `:put`, `:j`, `:m`, `:t`, `:g/a/d`, `:v/a/d`, `:co`, `:k a`, `:u`, `:f`, `:=`, `3`, `/gamma/`, `:r file` | **no effect** |
| `:s/\(a\)\(l\)/\2\1/` | accepted, line unchanged (no back-reference support) |

A bare `s/x/y/` acts on the current line (`vi file` starts on line 1), which is correct vi behaviour and the first thing a new suite gets wrong.

## Where that leaves the file

`vi.c` is 3,025 lines and 1,268 of them are missed; the reachable remainder is the *screen* editor — normal-mode operators, redraw, scrolling, search highlighting — which needs pty keystrokes fed in small groups (one `drive` per group, asserted after each), not one long queued sequence. `tests/cov-editors-vi-ex.sh` keeps the ex subset that does work (about 35 checks, `vi.c` at 28% on its own) and asserts survival for the rest, so it stays green and still covers the parser.

```mermaid
flowchart LR
  A["want vi.c coverage"] --> B{"vi -c reaches it?"}
  B -->|":s :d :w :q :set"| C["covered: tests/cov-editors-vi-ex.sh"]
  B -->|":g :y :m :t :u :r ranges"| D["accepted, no effect: nothing to assert"]
  B -->|"normal-mode operators, redraw, search"| E["pty keystroke groups only"]
```
