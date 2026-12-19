---
title: "CRC32 on arm64 is eight bytes per instruction; the gzip gap is the stored-block copy"
kind: "instruction"
summary: "Use __crc32d/__crc32b behind a polynomial check: gzip of zeros went 65.1 to 27.5 ms (faster than native), and the remaining random-data gap is inflate's stored-block copy, not the checksum."
tags: [crc32, arm64, gzip, gunzip, latency, darwin]
created: "2026-12-11T03:46:34.940Z"
updated: "2026-12-11T03:46:34.940Z"
---
`crc32_block_endian0()` in `src/libbb/crc32.c` is one serially-dependent table lookup per byte, and on arm64 clang exposes the ARMv8 CRC32 instructions through `<arm_acle.h>` (`__crc32d` for 8 bytes, `__crc32b` for the tail) with the same reflected polynomial as zlib's `0xedb88320`. Guarding the new path on `crc_table[1] == 0x77073096` keeps any caller-supplied table on the table code, which is what `zip` does when it builds its own.

| 15 MB | darwin | table | instructions |
| --- | ---: | ---: | ---: |
| `gzip -6 -c` zeros | 36.9 ms | 65.1 ms | **27.5 ms** |
| `gunzip -c` zeros | 6.6 ms | 79.1 ms | **41.2 ms** |
| `gunzip -c` random | 6.8 ms | 102.0 ms | **68.7 ms** |
| `gzip -6 -c` random | 268.7 ms | 571.6 ms | 535.4 ms |

Compressible data now beats native `gzip`. Incompressible data barely moves, which locates the next gap: `gzip -1`/`-6`/`-9` all cost 573/572/571 ms on random data, so it is not match searching — deflate emits stored blocks and inflate copies them through a per-byte window loop.

## Verification

Compressed streams byte-identical to the previous build (`gzip -6` of random and of zeros), `crc32` applet identical (`baf74d27` over 15 MB), zip/unzip round-trip intact, archival and coreutils parity suites green.

```mermaid
flowchart TD
  A["gzip -c random 15MB: 535 ms"] --> B{"level changes it?"}
  B -->|"-1 = -6 = -9"| C["no: not match searching"]
  C --> D["deflate emits stored blocks"]
  D --> E["inflate copies each stored block byte-by-byte through the window"]
  E --> F["next fix: memcpy with window wraparound in the stored-block state machine"]
```
