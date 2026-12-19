---
title: "xxd formats its own lines, because hexdump's printer costs a printf per byte"
kind: "instruction"
summary: "xxd went 180.0 to 116.7 ms on 100k lines by formatting the plain layout itself; the exact width rules and the 144-combination byte-diff that proves it are here."
tags: [xxd, hexdump, latency, darwin, format]
created: "2026-12-12T02:23:09.797Z"
updated: "2026-12-12T02:23:09.797Z"
---
`xxd` was 1.44× slower than the system `xxd` because it does not format anything itself: `xxd_main` builds a format string (`"%u/1 \"%02x\""` etc.) and hands it to `bb_dump`'s generic printer, which parses the spec and calls `printf` once per byte. The plain layout is completely determined by its width rules, so patch 0106 formats it in one buffer: **180.0 → 116.7 ms on 100k lines**, now ahead of Darwin's 125.6 ms.

## The layout, exactly

`%08x: ` + two hex chars per byte, one space after every `group` bytes (default 2), pad with spaces to a fixed hex width of `2*cols + ceil(cols/group) - 1`, then **two** spaces, then one character per byte (printable ASCII as itself, everything else `.`), then `\\n`. A short final line pads the hex field so the ASCII column stays aligned; a `group` that divides `cols` gets no trailing separator, which the padding hides anyway.

`-a`, `-i`, `-p`, `-r`, `-o`, `-s` change the layout and keep the generic engine; `-c`, `-g`, `-u` and `-l` are handled by the fast path.

## Two bugs the verification caught

- `-l N` mismatched on every fixture: the loop read a full `cols` line and only checked the limit afterwards. Clamping the *read* fixed it.
- The first draft had no separator rule for a partial last line — the reference emits a trailing space that the padding absorbs, so no separator after the last present byte is right.

Verify by byte-comparison against the previous binary over 9 fixtures × 16 flag sets (empty, 1/6/16/17/33 bytes, 256 KB random, 100k lines, a file with NUL/0x7f/0x80/0xff, `-c 0/1/8/32`, `-g 1/3/4/16`, `-u`, `-l 0/7/16/100/whole`, stdin and pipe). A formatter that is "obviously right" is not; the diff is the proof.

```mermaid
flowchart LR
  A["xxd FILE"] --> B{"layout-changing flag (-a -i -p -r -o -s)?"}
  B -->|yes| C["bb_dump generic printer: parse + printf per byte"]
  B -->|no| D["xxd_plain: one sprintf + table hex + full_write"]
  D --> E["180.0 -> 116.7 ms; byte-identical to C on 144 combinations"]
```
