---
title: "xxd: the advertised surface is byte-exact; -s at exactly EOF used to re-dump the file"
kind: "instruction"
summary: "xxd matches vim on -r -i -ps -g -c -l -s -o -u; -s at exact EOF used to re-dump the file (patch 0024), and -u/-s ±N/IN OUT landed in 0028. Re-check with tests/xxd.sh --ref /usr/bin/xxd (85 checks, 11 gaps)."
tags: [xxd, hexdump, dump, skip, conformance, testing, uppercase]
created: "2026-11-28T18:34:17.792Z"
updated: "2026-11-28T19:24:45.788Z"
---
Every build of this tree carries `xxd` (`CONFIG_XXD=y`, symlink in `usr/bin/`, not `bin/`) and its advertised surface — `-r -i -ps -g -c -l -s -o -u` over a file or stdin, with an optional output file — is byte-identical to vim's xxd (2025-08-24) across all seven targets. One defect lived in the shared dump engine, and one applet patch closed four gaps: `-s N` with N exactly equal to the file size dumped the file a second time (patch `0024`), and `-u`, `-s +N`, `-s -N`, `-r -s -N` and `xxd IN OUT` were missing (patch `0028`).

## The exact-EOF bug

`do_skip()` in `src/libbb/dump.c` handles `dump_skip >= st_size` for a regular file by subtracting `st_size` and returning without seeking. When the subtraction left zero, `next()` saw `dump_skip == 0` and reported "ready", so `fread` read the file from offset 0 and printed it with the address already advanced to `st_size`. Reproduced with `printf '0123456789ABCDEF' > f16; xxd -s 16 f16` → the whole file at address `00000010`. `-s 17` (past EOF) was already empty, which is why this survived.

The fix makes `do_skip()` return whether it consumed the whole file, and `next()` then `continue`s to the next file instead of returning 1. With no next file, `next()` returns 0 and nothing is dumped. `hexdump -s` and `hd -s` had the same defect and are fixed by the same change; they now print only the final offset line, as they already did for a skip past EOF. `od -j` has its own guard and is unchanged.

```mermaid
flowchart TD
  A["-s N, regular file"] --> B{"N >= st_size?"}
  B -->|no| C["fseeko(N), dump from N"]
  B -->|yes| D["dump_skip -= st_size; address += st_size"]
  D --> E{"dump_skip == 0?"}
  E -->|no| F["next file, apply the rest"]
  E -->|"before fix: fell through"| G["fread from 0 -- file dumped twice"]
  E -->|"after fix: continue"| H["next file, or nothing at all"]
```

## What 0028 added

- `-u` builds the dump formats with `%02X`; under `-i` the prefix follows vim and becomes `0X` as well.
- `-s +N` strips the sign (a lone `+` is absolute, as in vim).
- `-s -N` stats the input (or stdin, which must be a regular file) and starts `max(0, size-N)` bytes before EOF; a pipe is a hard error, as in vim.
- `-r -s -N` peels the sign before `BB_STRTOOFF` (which rejects `-`) and subtracts N from the dump's addresses; underflow still errors at the first address.
- `xxd IN OUT` freopens stdout; `argv[1]` is cleared so the outfile is not also read as a second input. Three names remain a usage error.

## Verification

`tests/xxd.sh BINARY` is 85 self-contained checks: dump goldens for every option, upper case, reverse round-trips, fixed dumps with gaps / descending offsets / CRLF / tabs / an ASCII column that looks like hex, `-s` at the EOF edge and from EOF on files and stdin, the outfile form, and the error paths. `--ref /usr/bin/xxd` adds a differential matrix (122 checks). The pre-`0024` binary fails the four exact-EOF checks and passes the rest, which is the evidence that the rest of the surface was already exact.

Cross-target: a 45-probe normalised sweep is identical on darwin-arm64, darwin-amd64, both `-pure` builds, darwin-universal, linux-arm64 and linux-amd64 (qemu); upstream `src/testsuite/xxd.tests` passes 10/10 on each; the `hexdump`/`od` suites are 42 PASS / 0 FAIL / 7 SKIP with `OPTIONFLAGS` from the build config, identical before and after.

## Known gaps, reported as GAP by the suite

- vim-only options this applet never had: `-b -e -E -d -C -v` (and 2025's `-n NAME`, `-R WHEN`).
- `-a` is accepted and ignored: autoskip (`*` for NUL runs) is not implemented, and `-r` cannot read a `*` line.
- `-r` is stricter than vim: a blank line, `*`, or junk text is a fatal "invalid number", where vim ignores it.
- `-i` keeps a trailing comma on the last byte (valid C; vim 2025 drops it), and prints the `unsigned char x[] = {` header before opening the file, so a failed `-i` leaves a half-written `.c` on stdout.
- Reading a directory prints the error but exits 0 (`od` and vim exit non-zero); this matches GNU hexdump's behaviour and is left alone.
