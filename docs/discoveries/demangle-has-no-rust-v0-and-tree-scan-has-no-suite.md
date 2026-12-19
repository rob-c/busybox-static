---
title: "Two coverage gaps that are feature gaps: Rust v0 mangling, and `tree --scan`"
kind: "discovery"
summary: "`demangle` leaves Rust v0 (`_RNv…`) untouched while its usage claims Rust, and `tree_scan.c` is 0% because no suite drives `tree --scan`; both are testable gaps, not dead lines."
tags: [coverage, demangle, tree, rust, tests]
created: "2026-12-19T15:03:56.635Z"
updated: "2026-12-19T15:03:56.635Z"
---
Two gaps found while working the coverage worklist are not missing tests: `demangle` does not implement Rust's v0 mangling, and nothing drives `tree --scan`, so 1,326 lines of `tree_scan.c` sit at 0%.

## `demangle` claims Rust, implements only the legacy mangling

Usage says "Demangle Itanium C++, Rust and Go symbols". Legacy Rust (`_ZN4core3fmt…17h<hash>E`) demangles; v0 (`_RNvNtCs1234_5crate3foo3bar`, what rustc has emitted since 1.59 for many items) comes back unchanged:

```
$ busybox demangle '_RNvNtCs1234_5crate3foo3bar' '_ZN4core3fmt3num3imp7fmt_u6417h9e0d5e4c6d1e2f3aE'
_RNvNtCs1234_5crate3foo3bar
core::fmt::num::imp::fmt_u64
```

`demangle.c` sits at 61% (179 missed lines) and a large part of that is the unmatched `_R` path: the tests cannot cover an encoding that is not implemented, so the ledger would carry those lines as "testable" forever. Either implement v0 or say "legacy Rust" in the usage text.

## Correction: `tree --scan` does have suites

An earlier version of this note claimed `miscutils/tree_scan.c` was at 0.00% and that nothing ran `tree --scan`. That was wrong: the gate reports `tree_scan.c 372 missing 71.95%`, and `tests/tree-scan.sh`, `tests/tree-modes.sh` and `tests/tree-trace.sh` all exercise those modes. The only file the gate reports at 0% is `include/prof_sym.h` (506 lines), the symbol resolver included by the `prof_*` backends, whose lines are reached only when sampling runs — on Darwin that needs privileges.

```mermaid
flowchart LR
    A["gate worklist"] --> B{"why is this line uncovered?"}
    B -->|suite skipped for +x| C["fix the mode bit<br/>(blueteam, redteam: +1,786 lines)"]
    B -->|feature missing| D["implement it<br/>(demangle Rust v0)"]
    B -->|no suite drives the mode| E["write the suite<br/>(tree --scan: 1,326 lines)"]
    B -->|unreachable here| F["ledger: platform / compile-dead / proven-dead"]
```

Both belong in the ledger review as `testable`, and the first one is also a documentation bug: a tool that says it demangles Rust and silently leaves half of Rust's symbols alone is worse than one that says "Itanium C++ and legacy Rust".
