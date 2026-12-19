---
title: "A bench row whose native side exits non-zero measures nothing"
kind: "gotcha"
summary: "Four ways a sweep row measured nothing (BSD base64 -i, BSD tr has no file operand, unquoted awk, UTF-8 locale aborting on binary); settled `tr` is 10.5x faster, not 27x and not slower."
tags: []
created: "2026-12-11T17:39:30.436Z"
updated: "2026-12-12T16:07:28.783Z"
---
`scripts/bench-applets.sh` runs each side once and refuses to time anything that exits non-zero, because a native tool given the wrong spelling exits in a couple of milliseconds having done nothing — and that reads as a spectacular win. Three separate occurrences in this repo, two of which produced published numbers: BSD `base64` takes `-i FILE` (a bare filename exits 2), BSD `tr` takes **no file operand at all** (it reads stdin), and an unquoted `awk 'END{print NR}'` word-split into two arguments and exited 2. A fourth was subtler: `/usr/bin/tr` in a UTF-8 locale aborts on the first invalid byte, so on a binary fixture it finishes in 9 ms instead of translating.

## Settled numbers for the rows that were wrong

| row, 15 MB text, `LC_ALL=C`, output to null | ours | system tool | |
| --- | ---: | ---: | --- |
| `tr a-z A-Z`, both via `sh -c` with a redirect | **40.2–71.3 ms** | 750.9–1052.2 ms (BSD tr) | 10.5–26× faster (load-dependent) |
| `tr a-z A-Z`, file operand | usage error (ours and BSD) | — | not a measurement |
| `tr a-z A-Z`, UTF-8 locale, binary fixture | — | 9 ms (aborts on invalid byte) | not a measurement |
| pure copy for reference (`cat`) | 5.7 ms | 9.6 ms | — |

So `tr` is about 10× faster than the system tool, not 27× and not slower: the 27× reading came from a loaded machine, and the "2.6× slower" readings came from rows where one side exited on a usage error.

## Rules this produced

- The guard is `rc == 0`, never `rc <= 1`. If a row legitimately exits 1 (grep with no match), change the fixture so it matches.
- A native tool needs its own spelling; `tr` and `base64` read stdin only, so those rows must go through `/bin/sh -c` with a redirect for both sides, and our own binary needs the explicit `$BB` inside the shell or the shell resolves the system tool for both.
- Export `LC_ALL=C`: a UTF-8 locale makes BSD tools abort on binary fixtures and manufactures a fast "native" number.
- Quote awk programs: `'END{print NR}'`.
- A ratio that beats the process-launch floor is not a win, it is a command that never ran.

```mermaid
flowchart TD
  A["row: ours vs native"] --> B{"both exit 0, LC_ALL=C?"}
  B -->|no| C["NATIVE-FAILED / aborted: nothing measured"]
  C --> D["fix spelling: stdin vs file operand, quote awk, text fixture"]
  B -->|yes| E["time it"]
  D --> E
  E --> F["tr 10.5x, base64 -d 41x, cmp 3.3x, xxd 1.08x faster than Darwin"]
```
