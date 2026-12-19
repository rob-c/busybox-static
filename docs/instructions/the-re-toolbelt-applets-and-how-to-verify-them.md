---
title: "The RE toolbelt: applets, flags and how to verify them"
kind: "instruction"
summary: "Ten RE applets plus six extended tools, with an 80-assertion suite passing on Darwin, Linux (container) and FreeBSD (VM); the Windows target builds with all ten."
tags: [reverse-engineering, entropy, bininfo, demangle, asn1, proto, buildinfo, lz4]
created: "2026-12-18T12:21:22.662Z"
updated: "2026-12-18T12:41:35.995Z"
---
Ten applets and six extended tools cover the reverse-engineering and de-obfuscation gap, the same 80-assertion suite passes on Darwin, in a Linux container and inside a FreeBSD VM, and the Windows target builds with all ten present.

```text
Darwin   bash tests/re-toolkit.sh build/verify/busybox                     -> 80 passed, 0 failed
Linux    docker run --platform linux/arm64 alpine:3 bash tests/re-toolkit.sh \
             ./dist/linux-arm64/bin/busybox                               -> 80 passed, 0 failed
FreeBSD  scripts/freebsd-vm.sh run '...'                                   -> 10 applet names, difft/demangle/lua all correct
Windows  ./build.sh windows-amd64                                         -> rc=0, all 10 in the exe (not executed: no wine)
```

## The toolbelt

`entropy` (`-b/-m/-F text|json|csv`), `bininfo` + `elf`/`pe`/`macho` aliases (`-h -S -s -d -n -a`, fat Mach-O, `schema:1`), `demangle` (Itanium/Rust/Go), `asn1` (DER/BER), `proto` (unknown-field protobuf), `buildinfo` (Go module/ldflags/CGO, rustc, `.comment`), `lz4` (`unlz4`/`lz4cat`), `snappy` (raw block + framed), `file -O/--scan` and `-f json`, `strings -e s|l|b / -u / -X / -t j`, `codec -d auto` / `xor` / `hex-*`, `difft --binary`, `ar t -J`, Lua `bb.hex_* / b64_* / entropy`, `sniff -r` reading pcapng.

## One option-bit trap worth remembering

`ar`'s command validation was `t = opt / FIRST_CMD` over the whole option word, so adding `-J` at bit 6 made it read as a second command and print usage. The mask must be the command bits only: `(opt & (CMD_PRINT|CMD_LIST|CMD_EXTRACT|CMD_INSERT)) / FIRST_CMD` — and `CMD_INSERT` is 0 when `FEATURE_AR_CREATE` is off. The same shape applies to any applet that derives a command from an option bitfield.

## What is not there, and why

No disassembler, decompiler, debugger/emulator or YARA engine (see the decision doc). Everything else on the plan is implemented and pinned by `tests/re-toolkit.sh`.
