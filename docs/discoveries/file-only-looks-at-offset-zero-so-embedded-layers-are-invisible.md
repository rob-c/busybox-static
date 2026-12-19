---
title: "`file` only looks at offset zero, so embedded layers are invisible"
kind: "discovery"
summary: "`file` inspects byte 0 only: a gzip magic at offset 12 reports `data`, and no applet scans offsets, transcodes strings or reads pcapng."
tags: [reverse-engineering, file, binwalk, entropy, strings, iconv, pcapng]
created: "2026-12-18T11:53:35.556Z"
updated: "2026-12-18T11:53:35.556Z"
---
`file` inspects byte 0 only, so any container at a non-zero offset is reported as `data`; that is the largest hole in the RE surface and no applet fills it. Measured on `build/verify/busybox` (373 applets).

```text
$ printf 'JUNKJUNKJUNK\x1f\x8b\x08\x00' > /tmp/emb.bin    # gzip magic at offset 12
$ busybox file /tmp/emb.bin
/tmp/emb.bin: data                                        # nothing looked past 0
$ busybox --list | grep -qx base85   -> no   (ascii85 too)
$ busybox --list | grep -qx iconv    -> no   (no transcoding anywhere)
$ busybox --list | grep -qx brotli   -> no
$ busybox sniff -r FILE              -> pcap only, no pcapng
```

## What that means for triage

Firmware and dropper work begins with "where does each layer start": `hsqs` (squashfs), `0x27051956` (uImage), the ext2 superblock, an lzma stream, a deflate run, a `cpio` newc header. The existing `file` + `entropy` + `codec` trio cannot answer it, because `file` looks at offset 0, `entropy` reports *high entropy* without naming it, and `codec -d auto` does not exist yet (`busybox codec -d` -> `unknown subcommand`).

## What to add, in value order

1. **`file -O/--scan`**: run the existing compiled-in probe table at every offset with a rolling window; `-J` emits `[{"off":4194304,"kind":"lzma"}]`. Reuses the table, no new dependency, and it is the single highest-value item because it turns an unknown blob into a layer map.
2. **Container table for the same scan**: squashfs (`hsqs`/`sqsh`), cramfs, ubifs, jffs2, ext2/3/4 superblock, vfat, uImage/FIT/DTB, Android `boot.img`, `cpio` newc. `blkid` only knows devices; nothing knows a filesystem inside a file.
3. **Overlay/trailing-data report** in `file -J` and `elf -a`: `file_size - last_section_end`, `bytes after the last PT_LOAD`, `bytes after LC_CODE_SIGNATURE`. One subtraction per format, and a classic dropper tell.
4. **`buildinfo`**: Go `.go.buildinfo` (module path, main package, `-ldflags`, Go version, `CGO_ENABLED`), Rust `rustc` version and panic strategy, ELF `.comment` toolchain string. ~250 LOC, and it names most modern samples in one shot.
5. **Transcode for strings**: `strings -e l` *finds* UTF-16 but nothing converts it — there is no `iconv` in the binary. `strings -e l -c utf8` plus BOM/Latin-1/GBK detection is what makes a non-ASCII sample readable.
6. **`sniff -r` pcapng** (SHB/IDB/EPB) plus `-J` decoded fields, since protocol RE currently gets pcap-only text.

## The check that catches regressions in all of it

A parser added here must be tested against a real oracle, not hand-written expectations: `elf -J` versus `readelf -h -S -s`, `otool -l` for Mach-O, `objdump -p` for PE, diffed field-by-field on the system binaries already on the host. And run every parser under `box run --net none --strict-fs -- CMD` when the input is untrusted, which is what that sandbox exists for.
