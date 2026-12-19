# Concepts

The contracts that hold across every applet. An applet is correct when it
honours these; a harness can rely on them without reading a single source file.

| concept | the contract |
|---|---|
| [exit codes and formats](exit-codes-formats.md) | 0 ok, 1 failed, 2 usage, 3 "findings at or above the threshold" |
| [schemas](schemas.md) | schema 1 JSON, NDJSON, brief-json, SARIF, JUnit, CSV, Markdown, HTML, DOT |
| [safety rules](safety-rules.md) | regular files only, never exit 0 after doing nothing, never spawn what argv does not show |
| [the proving model](proving-model.md) | OPEN / CONFIRMED / PROVEN / REFUTED and the blueteam mirror |
| [harness integration](harness-integration.md) | what a coding agent may assume, and what it must check |
| [platform matrix](platform-matrix.md) | what each of the four targets actually implements |
| [extension points](extensions.md) | profiles, rule packs, plugins, applets, skills — and why five |
