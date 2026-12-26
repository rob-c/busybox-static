---
title: "SC2046 is dialect-dependent; wider fixtures bring parity to 70/10/6/20"
kind: "discovery"
summary: "`-s sh` requires SC2046 in `local x=$(cmd)` while bash does not; fixed conditionally, and three more parity fixtures bring shellcheck to 70/70 and prek/bd to 10 and 6."
tags: [shellcheck, sc2046, dialect, parity, fixtures, prek, bd]
created: "2026-12-23T14:53:04.088Z"
updated: "2026-12-23T14:53:04.088Z"
---
The fifth shellcheck surface found a rule that depends on the dialect: under `-s sh`, `local out=$(date)` must report **SC2046** as well as SC2155/SC3043, while bash reports only SC2155. The first attempt emitted SC2046 everywhere and broke two bash surfaces; the second makes it conditional, which is what upstream does. A rule is not a rule until the dialect is part of it.

## The defect and its two attempts

```text
DIFFER local-assign.sh -s sh: codes      upstream [SC2046 SC2155 SC3043] busybox [SC2155 SC3043]
DIFFER local-assign.sh -S warning: codes upstream [SC2155]              busybox [SC2046 SC2155]   ← after the first fix
DIFFER local-assign.sh -e SC2086: codes  upstream [SC2155]              busybox [SC2046 SC2155]   ← same
```

The suppression logic for SC2046 inside a command substitution now reads:

```c
int in_decl = has_ancestor(n, "declaration_command");
int suppress = has_ancestor(n, "string") || has_ancestor(n, "for_statement")
        || (in_decl ? !is_posix : has_ancestor(n, "variable_assignment"));
```

That is the whole difference: in a declaration, SC2046 only exists in POSIX mode.

## Fixtures added this round

| Harness | New cases | Result |
|---|---|---|
| `parity-shellcheck.sh` | a fifth surface `-s sh` on all 7 files | **70 agreed** |
| `parity-prek.sh` | `exclude:` keeps a file out of the failing hook, `pass_filenames: false` still runs, `--all-files` | **10 agreed** |
| `parity-bd.sh` | `reopen` returns an issue to open, closed list empty afterwards | **6 agreed** |

Nothing else differed — which is the useful news. Three rounds of fixes held under five surfaces and thirteen comparisons rather than the two they were originally written for.

```mermaid
flowchart TD
    A["7 files"] --> B["default"]
    A --> C["-S warning"]
    A --> D["-e SC2086"]
    A --> C2["-s sh"]
    A --> E["-f json1"]
    B --> F["upstream vs busybox"]
    C --> F
    D --> F
    C2 --> F
    E --> F
    F --> G["SC2046 in declarations:<br/>POSIX only"]
```

## Measured

```text
syntax:            125 passed, 0 failed
prek-bd:            48 passed, 0 failed
parity-prek:       10 agreed, 0 differed
parity-bd:          6 agreed, 0 differed
parity-shellcheck: 70 agreed, 0 differed
parity-gh:         20 agreed, 0 differed
```

The remaining honest gap: each harness covers the cases it contains. `shellcheck`'s other rule families, `gh`'s authenticated paths and `prek`'s environment-building modes have no fixtures yet, and every fixture added so far has found about one defect — which is the argument for continuing this way rather than counting verbs.
