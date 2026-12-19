---
title: "gzip skips the search inside incompressible runs by tallying literals"
kind: "instruction"
summary: "Arm a literal-only path after flush_block stores a block: gzip on 15 MB random went 509.7 to 146.1 ms (1.87× faster than Darwin) with byte-identical output for compressible data and +5 bytes on random."
tags: [gzip, deflate, latency, darwin, incompressible]
created: "2026-12-12T03:26:47.652Z"
updated: "2026-12-12T03:26:47.652Z"
---
For incompressible input, busybox `gzip` ran every position through the hash insert and `longest_match` even though `flush_block` was about to store the block anyway: 15 MB of random data cost 509.7 ms against the system gzip's 272.8. Patch 0108 arms a flag when `flush_block` stores a block and a 4 KB probe of what follows looks uniform, then tallies the next 32 KB as plain literals with no hash insert and no search. Result: **146.1 ms, 1.87× faster than Darwin**, where it used to be 1.87× slower.

## The safe shape, after three crashes

Three attempts that jumped the window and `memcpy`'d stored blocks all faulted, each for a different invariant:

1. A stored block needs `send_bits((STORED_BLOCK << 1) + eof, 3)` before `copy_block` — without the 3-bit type header the stream is garbage.
2. After jumping `strstart`, `INSERT_STRING` reads `window[strstart+2]`; a 32 KB jump can leave `strstart` within two bytes of the 64 KB end (SIGBUS).
3. `fill_window_if_needed()` is `if (lookahead < MIN_LOOKAHEAD) fill_window()` — after a jump the lookahead can still be large, so the window never slides and the insertion bound above is violated.

Tallying literals one byte at a time touches none of it: `strstart` advances by one, `fill_window_if_needed()` runs as before, and the only state that goes stale is `ins_h`, which costs at worst one missed match.

## What to verify

Compressed output is byte-identical for text, JSON, zeros, PCM and photo data at `-1/-6/-9`; random and mixed differ byte-wise with identical size except 15 MB random at **+5 bytes (+0.000%)**; all 24 combinations decode back to their source. Suites: coreutils-parity 88/0, cov-archival-coreutils 7/0, cov-data-formats 147/0, cov-agent-utils 101/0, muscle-memory-parity 77/0, security-adversarial 49/0, git-parity 61/0.

```mermaid
flowchart LR
  A["flush_block stored a block"] --> B["probe next 4 KB: uniform?"]
  B -->|no| C["normal search resumes"]
  B -->|yes| D["gz_skip_literals = 32 KB"]
  D --> E["tally literals, no INSERT_STRING, no longest_match"]
  E --> F["stored block again -> re-arm"]
  F --> G["509.7 -> 146.1 ms on 15 MB random"]
```
