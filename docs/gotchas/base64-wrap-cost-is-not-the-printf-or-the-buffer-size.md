---
title: "base64's wrap cost is not the printf or the buffer size"
kind: "gotcha"
summary: "base64 was 637 ms on 15 MB; a 61 KB buffer and memcpy wrapping only reach 613 ms, so the 2.8 µs-per-line cost sits elsewhere and needs dtrace to attribute."
tags: [base64, latency, uuencode, darwin, profile]
created: "2026-12-09T15:37:27.255Z"
updated: "2026-12-09T15:37:27.255Z"
---
`base64` in this tree read 480 bytes at a time and wrapped with one `printf("%.*s")` per 76-byte line. On a 15 MB file that is 637 ms against native's 1.8 ms. Enlarging the read buffer to 61 KB (a multiple of 3 and 5, so base64 and base32 both align) and replacing the per-line `printf` with a `memcpy` into a 96 KB output buffer gives 613 ms — a 10% change, which means **neither the buffer nor the printf was the dominant cost**, and the honest next step needs a symbolicated profile rather than another guess.

## What is measured

| workload | before | after | native |
| --- | ---: | ---: | ---: |
| `base64 -w 0` 15 MB | 65.2 ms | **55.7 ms** | 1.72 ms |
| `base64` 15 MB (wrap 76) | 683 ms | 613 ms | 1.82 ms |
| `base64` 1 MB (wrap 76) | — | 30.4 ms | ~0.15 ms |

`-w 0` and the wrapped path differ only by the wrap loop: 15 chunks (`-w 1000000`) = 72 ms, 197k chunks (`-w 76`) = 613 ms, i.e. **2.8 us per 76-byte line**, which no `memcpy` explains. The loop as written does one `memcpy(wrap+wlen, p, chunk)` and one byte store per line, so the cost is somewhere else in that path; a `sample` of the process landed in the calling shell, and attributing it properly needs `dtrace` (root) or a debug build with markers.

## What did ship

- Read buffer 480 B → 61 KB, wrap buffer 96 KB with one `fwrite` per block, and the classic `uuencode`/`base64` output is byte-identical to `/usr/bin/base64` at `-w 0/1/4/76/100/1000000` and `-d`; a 15 MB encode/decode round-trip is exact.
- A trailing-newline bug spotted while writing it (output gained a `\n` when the final line ended exactly on the wrap boundary) is fixed and covered by the `-w 4`/`-w 1` comparisons.

## Traps for the next session

- `uuencode FILE` with **one** argument reads *stdin* and writes `FILE` — it truncates the file you thought you were encoding. Two arguments are `INFILE OUTFILE`. A test that encodes a file in place silently destroys it.
- Measure with `build/bench-driver`, not a pipeline: `base64 f | head` gets SIGPIPE and looks like a hang.
- `baseNUM_main` lives in `coreutils/uudecode.c` (odd name, `APPLET_ODDNAME(base64, baseNUM, …)`), and it is the applet that builds both `base64` and `base32`.

```mermaid
flowchart LR
  A["base64 15 MB = 613 ms"] --> B["read 480 B -> 61 KB: -10%"]
  B --> C["wrap printf -> memcpy: -10% total"]
  C --> D["2.8 us per line remains"]
  D --> E["needs symbolicated profile (dtrace/root)"]
  A --> F["encoder 3 B -> 4 stores: 280 MB/s vs native 8 GB/s"]
```
