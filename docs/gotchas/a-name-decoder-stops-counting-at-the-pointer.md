---
title: "A DNS name decoder stops counting consumed bytes at the pointer"
kind: "gotcha"
summary: "In a hand-rolled DNS name decoder, bytes consumed must stop at the first compression pointer — counting the pointer-target labels inflates the span and makes every compressed name fail the record-boundary check."
tags: [dns, compression, parser, mdns, names]
created: "2026-12-15T00:56:58.382Z"
updated: "2026-12-15T00:56:58.382Z"
---
A hand-rolled DNS name decoder must stop counting "bytes consumed" at the first compression pointer. The consumed count is what the caller uses to advance to the next record, so it has to be the wire bytes of THIS record's name field — the labels reached by following the pointer belong to the target record, not this one. Counting them inflates consumed, the caller's record-boundary check (`off + used + 10 > len`) then rejects every compressed name, and the parser silently prints nothing while every hand-trace of the bytes looks correct.

## What happens

The `mdns` decoder walked `c0 0c` (pointer to offset 12) and kept adding the target's labels to `consumed`: a 2-byte compressed owner reported 32 bytes consumed. The answer loop rejected the record and the good-path corpus failed with "no answers" — while the raw-exchange debug showed a byte-perfect reply being ignored. The fix is a `via_ptr` flag: pointer hops add 2 to consumed and set the flag; every later label add and the terminal byte are skipped from the count while still decoding into the output buffer.

## What to do

When following a compression pointer: add the 2 pointer bytes to consumed, mark `via_ptr = 1`, and from then on decode labels into the output but never touch consumed. Keep the pointer-hop cap and the label-length bounds — a lying reply must fail the decode, not loop or overrun.

```text
record at 46:  c0 0c | 00 0c | ... | 00 0c | <18 bytes of labels>
               owner  type        rdlen   rdata

consumed must be 2 (the pointer), NOT 2 + 30 (the labels at offset 12):
  next record = 46 + 2 + 10 = 58      (correct)
  with the bug  = 46 + 32 + 10 = 88 > len -> break (silent nothing)
```
