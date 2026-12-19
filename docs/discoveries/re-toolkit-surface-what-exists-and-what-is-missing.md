---
title: "RE toolkit surface: what already exists and what is missing"
kind: "discovery"
summary: "Measured inventory of the RE-relevant applets: `file` names neither a PE nor anything past offset 0, `ar` is config-off, Lua cannot reach xz/gzip/bzip2, and there is no entropy, ELF walker or byte-patch."
tags: [reverse-engineering, file, elf, ar, entropy, strings, lua, xxd]
created: "2026-12-18T11:42:32.164Z"
updated: "2026-12-18T11:54:45.079Z"
---
The toolbelt already contains almost every container parser and decompressor an RE workflow needs, but nothing that names or walks an executable, and the scripting layer cannot reach three of the five decompressors. Measured on `build/verify/busybox` (373 applets).

```text
present   xxd (-p,-i,-r,-s,-o,-c,-g; `xxd -r -p` roundtrips)  hexdump  od  peek  cmp
          gzip bzip2 xz/unxz lzma/unlzma zstd/unzstd lzop unzip
          base64 base32 uuencode/uudecode  codec(url,b64url,jwt,hmac)
          strings (-n,-t x|d|o,-f)   file (magic strings only, offset 0 only)
          sqlite(FTS5) jq yq mlr gron json yaml toml xml  ast/outline/index (tree-sitter)
          sniff (pcap only)  diff/difft/patch/patchcheck  openssl(dgst,x509,enc -base64)
absent    ar (config off)  lz4  snappy  asn1/DER dump  demangle  elf/macho/pe walker
          entropy  base85/ascii85  iconv/transcode  brotli  offset signature scan
```

## What the measurements showed

- `file` on `printf 'MZ\x90\x00'` reports **`data`** — a PE is unrecognised; `file` is a compiled-in magic table, not a magic database. It also inspects **offset 0 only**: a gzip magic at offset 12 reports `data`, so no applet maps the layers inside a firmware image.
- `lua`'s `bb` table is `git_open glob grep grep_file jq json_decode json_encode null pcre_gsub pcre_match readfile search sha256 sqlite_query treesitter_sexp writefile zstd_compress zstd_decompress` — **no xz, gzip, bzip2, lzma, base64 or hex binding**, so a Lua one-liner cannot peel a gzip layer even though `gunzip` ships in the same binary.
- `ar` is **not enabled in this target** (`# CONFIG_AR is not set` in `build/verify/.config`), so `.a`, `.deb`, `.rpm` and most firmware images cannot be listed. `src/archival/ar.c` (8716 bytes) already exists: `scripts/config --enable AR` (or edit the `.config` line), `yes "" | make -C src O=$PWD/build/verify oldconfig`, rebuild -> `ar` appears in `--list` with `x|p|t`. Creating archives needs `FEATURE_AR_CREATE=y` as well (upstream default n). It is a config change, not a `prune/` edit and not new code.
- `xxd` has no targeted byte replacement: `-r` converts a whole hexdump back, but there is no "replace these 4 bytes, require a unique match", which is the binary analogue of the `replace` applet the repo already relies on.
- `codec` covers URL/base64url/JWT; there is no layered "peel whatever this is" mode (`codec -d` -> `unknown subcommand`) and no xor-key search, which is the most common obfuscation pair in droppers.
- `openssl` is a shim over embedded Mbed TLS (version, rand, dgst, enc -base64, x509, s_client) — no `asn1parse` (it answers `subcommand 'asn1parse' is not supported`, rc=2), so a DER blob that is not an X.509 cert cannot be dumped.

## The order that pays best

1. enable `ar` in the config (above), 2. `file` PE/ELF/Mach-O/packed detection + `-J` + `-O/--scan` at arbitrary offsets, 3. an `entropy` map, 4. `strings -e s|l|b` (UTF-16) and `-X` (decode embedded base64/hex), 5. `codec -d auto` + `codec xor`, 6. `xxd -r --patch`, 7. an `elf` walker (header/sections/symbols/dynamic/notes, `-F json`), 8. a `demangle` for Itanium/Rust/Go, 9. `asn1` and an unknown-field `proto` walker, 10. `difft --binary`; then `buildinfo` (Go `.go.buildinfo`, Rust/`rustc`, ELF `.comment`), a `pe` walker (imports/exports/`.rsrc`/Rich/TLS callbacks), and pcapng read in `sniff`.

Every one of those must be born compliant with the rules already in this repo: `bb_open_read_regular()` for tree-chosen paths (POSIX blocking stays for a named path), never exit 0 after an error, no bare-name helper spawn (`elf` parses in-process rather than calling `readelf`), bounded output with `truncated=true`, and entry into the ASan/UBSan corpus — ELF/Mach-O/PE/ASN.1/protobuf are attacker-supplied-file parsers, which is exactly the surface this port keeps hardening. Test each parser against a real oracle (`readelf -h -S -s`, `otool -l`, `objdump -p`) and run it under `box run --net none --strict-fs -- CMD` when the input is untrusted.
