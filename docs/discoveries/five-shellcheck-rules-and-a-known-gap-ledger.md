---
title: "Five shellcheck rules added; SC2116 is a named known gap"
kind: "discovery"
summary: "`busybox shellcheck` now implements SC2068/2005/2064/3054 and flags SC2086 in tests; SC2116 needs value tracking and is recorded as a named known gap rather than a red or hidden difference."
tags: [shellcheck, parity, sc2116, known-gaps, fixtures, ts_node_type]
created: "2026-12-23T15:12:37.777Z"
updated: "2026-12-23T15:12:37.777Z"
---
`busybox shellcheck` implements SC2068, SC2005, SC2064 and SC3054, and reports SC2086 inside a `[ … ]` test (only `$#`, `$?`, `$$`, `$!` are exempt there). SC2116 is deliberately absent: it needs the variable's value, not the shape of the command, and a text-only attempt fired on correct code.

## The rules, and the case that distinguishes them

| Code | Case | Note |
|---|---|---|
| SC2068 | `${arr[@]}` unquoted | different rule from SC2086; the array case must not be reported as word splitting |
| SC2005 | `echo $(date)` | useless echo of a command substitution |
| SC2064 | `trap "rm -f $tmp" EXIT` | double quotes expand at trap definition, not at signal time |
| SC3054 | array references under `-s sh` | POSIX has no arrays; emitted with SC2068 |
| SC2086 | `if [ -z $1 ]` | the test context does not exempt ordinary variables |

## The gap, named

```text
KNOWN  backtick-nest.sh: codes    upstream [SC2006 SC2116] busybox [SC2006]
```

Upstream fires SC2116 for `` x=`echo hi`; echo "$x" `` but not for `` now=`date`; echo "$now" `` — it is tracking what the variable holds, so a shape-only check cannot reproduce it. `tests/parity-shellcheck.sh` carries a `known_gap()` list keyed by fixture, prints those as `KNOWN`, and exits 0 only when `differed` is zero. A red suite nobody reads and a hidden difference are both worse than a named gap.

## Two implementation traps

- **A node's text is not its type.** `node_text(child) == "string"` never matches: the text is `"rm -f $tmp"`, the type is `string`. Two rules silently fired on nothing until the comparison used `ts_node_type()`.
- **A rule that fires on correct code costs more than a missing one.** The reverted SC2116 heuristic produced three false positives across unrelated fixtures — worse than no rule, because it makes the tool wrong on files that are fine.

```mermaid
flowchart LR
    A["corpus: arrays, trap,<br/>cmd-subst, ls loop, backticks"] --> B["upstream vs busybox"]
    B --> C{"agree?"}
    C -->|yes| D["agreed: 137"]
    C -->|"no, on the known list"| E["KNOWN: 3, with the reason"]
    C -->|no, new| F["DIFFER: must be 0"]
```

## Measured

```text
parity-shellcheck: 137 agreed, 3 known gaps, 0 differed
parity-prek:       10 agreed, 0 differed
parity-bd:          6 agreed, 0 differed
parity-gh:         20 agreed, 0 differed
syntax:           125 passed, 0 failed
prek-bd:           48 passed, 0 failed
```

Value-tracking rules (SC2116 and its relatives) and the rest of upstream's rule families need either a small dataflow pass or their own fixtures. Every fixture added so far has found roughly one defect, which is why the corpus is the thing worth growing.
