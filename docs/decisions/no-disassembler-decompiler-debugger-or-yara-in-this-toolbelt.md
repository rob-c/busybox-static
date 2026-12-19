---
title: "No disassembler, decompiler, debugger or YARA in this toolbelt"
kind: "decision"
summary: "Rejected a disassembler, decompiler, debugger/emulator and YARA engine for this toolbelt; accepted small in-process format parsers instead."
tags: [reverse-engineering, scope, disassembler, yara, ptrace]
created: "2026-12-18T11:42:43.708Z"
updated: "2026-12-18T11:42:43.708Z"
---
Capabilities were proposed for reverse-engineering support and four of them were explicitly rejected: a disassembler, a decompiler, a debugger/emulator, and a YARA-style rule engine. The reason is not effort but that each would be a worse version of a tool that already has a maintainer, and each fights the process model this port is built on.

```text
asked for                     verdict   replaced by (in-process, fuzzable)
disassembler / decompiler  -> reject    elf -s + demangle + strings + codec -d auto
debugger / ptrace / emu    -> reject    box/ssh sandboxes deny fork+exec by design
YARA rule engine           -> reject    grep -P + strings -X + xxd -r --patch
full PE linker / .NET / JVM-> reject    file -J + elf/macho/pe structural walker
magic database dependency  -> reject    extend the compiled-in probe table in file.c
```

## What was rejected, and why

- **Disassembler / decompiler.** A partial x86/ARM decoder without an IR, without control-flow recovery and without a C emitter answers none of the questions that make RE expensive ("what does this function do"), while consuming the maintenance budget of every other applet. `elf -s` + `demangle` + `strings` covers naming and structure.
- **Debugger, ptrace, emulator.** A single-shot applet has no process-supervision model, and the `box`/`ssh` sandboxes deliberately deny the syscalls involved (no fork, no exec, no new file opens after auth). Adding ptrace would punch a hole in exactly the hardening this repo spent effort building.
- **YARA.** A rule language is a product surface: parsing, chaining, includes, module imports and a community whose rules must stay compatible. Byte-pattern hunting is covered by `grep -P`, `strings -X` and `xxd -r --patch`.
- **Magic database.** `file` is a compiled-in probe table, which is what keeps it fast and dependency-free on a static musl build; extend the table, don't adopt `/usr/share/misc/magic`.

## What was accepted instead

Small parsers that answer "what is this, and what is inside it": `file` format detection, an `entropy` map, `strings -e/-X`, `codec -d auto`/`codec xor`, `xxd -r --patch`, an `elf`/`macho` walker, `demangle`, `asn1`, `proto`, `difft --binary`, and enabling `ar`. Each is bounded, in-process (no helper spawn), `schema:1` JSON, and fuzzable — the properties the rest of this binary already guarantees.
