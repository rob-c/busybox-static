---
title: "Five traps in the fast-grep layer: Kbuild comments, movemask, buffer growth, stdio flushes, BRE metacharacters"
kind: "gotcha"
summary: "Fast-grep work trips on Kbuild's `#`-only comments, movemask's bit-7 semantics, one-shot buffer doubling, fwrite+fflush cost, and BRE's literal ( ) { } + ? |."
tags: [grep, simd, kbuild, bench, tests, patch-series]
created: "2026-12-09T10:06:10.496Z"
updated: "2026-12-09T10:06:10.496Z"
---
The four fast-grep patches (0060–0063) are in and the series still reconstructs exactly, but getting there turned up five traps worth knowing before touching grep, search or any SIMD path again. All are cheap to re-check and expensive to discover twice.

## The five

- **`libbb/Kbuild.src` takes `#` comments only.** A `/* ... */` line above a `lib-y +=` entry stops the build with `Kbuild:148: *** missing separator`, which reads like a make syntax bug rather than a comment-style one.
- **`_mm_movemask_epi8` reports bit 7 of each byte, not "byte != 0".** Using it as a "did any lane match" test silently only ever fires for bucket 7 of a Teddy table, so 7 of 8 needles are never found. Compare against zero first: `_mm_movemask_epi8(_mm_cmpeq_epi8(x, zero)) != 0xFFFF`.
- **A staging buffer must grow until it fits, not double once.** `cap = cap ? cap*2 : 8192` wrote a 300 KB line past an 8 KB buffer; the corrupted bytes only showed up as a diff at byte 8193 in the parity test. Loop while `cap < need`.
- **`fwrite()` + `fflush()` per 64 KB block cost ~2.7 ms each here** (25 MB of grep output went from 909 ms to 15 ms once staging switched to one `full_write(fd, buf, len)` per block). If a write path looks syscall-bound, count the flushes before optimising the scanner.
- **In BRE, `( ) { } + ? |` are ordinary characters.** A regex automaton that treats them as metacharacters in both modes agrees with `regexec()` on ERE and disagrees on BRE — `[abc]|ab` became "match the class" instead of "match the five literal bytes". The differential test found it; a code review would not have.

## How to re-verify after any change here

```sh
./build.sh darwin-arm64
./tests/grep-simd-parity.sh dist/darwin-arm64/bin/busybox   # 56 cases, fast vs BB_GREP_NOFAST=1
./tests/search-parallel.sh dist/darwin-arm64/bin/busybox    # 14 cases, parallel vs BB_SEARCH_NOFORK=1
./scripts/bench-grep.sh dist/darwin-arm64/bin/busybox       # rg / fast / reference, three arms
bash tests/patch-reconstruct.sh                             # files differing: 0
```

```mermaid
flowchart LR
  A["new SIMD / scanner code"] --> B["standalone fuzz vs memmem/regexec"]
  B --> C["grep-simd-parity: fast vs slow"]
  C --> D["search-parallel: parallel vs sequential"]
  D --> E["bench-grep: rg vs fast vs reference"]
  E --> F["patchcheck + patch-reconstruct"]
```
