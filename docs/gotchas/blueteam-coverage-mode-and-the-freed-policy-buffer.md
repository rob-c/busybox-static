---
title: "`blueteam` coverage mode, and the freed policy buffer that only musl noticed"
kind: "gotcha"
summary: "Policy values that outlive the parser must be xstrdup'd — aliasing the freed buffer worked on macOS and broke on musl; `coverage PACK` maps redteam check ids to controls and flags the gaps."
tags: [blueteam, coverage, policy, dangling-pointer, manifest, fleet]
created: "2026-12-19T03:53:52.045Z"
updated: "2026-12-19T03:53:52.045Z"
---
`blueteam coverage PACK` closes the purple-team loop: it parses a redteam rule pack and reports, per check, whether a blue-team control answers it. Fleet gained redteam-style `scope=`/`deny=` rails and the evidence directory gained a hashed manifest.

## A pointer into a freed policy buffer is not a setting

`bt_load_policy` reads the file into `buf`, walks lines in place, and frees `buf` at the end. Storing `g_scope = key + 6` therefore left a dangling pointer that happened to work on macOS and failed on musl/Linux — the fleet scope test passed on one platform and reported three failures on the other, with no compiler warning (`const char *` aliasing a freed `char *` is legal C). Every directive that outlives the parser must `xstrdup`.

## Coverage is a mapping table plus a parser

`bt_cover_file()` only looks for `check <ID>` lines (the pack's block opener) and ignores the rest of the DSL; `bt_cover_for()` matches the id against a prefix table of redteam families. Uncovered checks become `CTL-COVERAGE-GAP` (MED) with "add a counter control, or accept the gap explicitly" — the point is to make the decision visible, not to fail the build.

```mermaid
flowchart LR
    A["pack.rules<br/>check ID … end"] --> B["bt_cover_file"]
    B --> C{"bt_cover_for(id)"}
    C -->|prefix in table| D["CTL-COVERAGE-RULE (INFO)"]
    C -->|no match| E["CTL-COVERAGE-GAP (MED)"]
    B --> F["CTL-COVERAGE-SUMMARY: n/m covered"]
```

## Custody: hash what you hand over

`manifest.json` carries host, platform, index, coverage, open count and `{control, sha256, bytes}` per evidence file, computed with `bb_sha256_hex` over the exact bytes written. A directory of text files without hashes is a claim; with hashes it is a record.
