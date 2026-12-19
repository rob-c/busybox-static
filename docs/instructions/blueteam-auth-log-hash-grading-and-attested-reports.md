---
title: "`blueteam` auth-log window, hash grading and attested reports"
kind: "instruction"
summary: "Syslog timestamps need a year correction before the 24h window; grade shadow hashes by family and count; sign the report after closing it, and treat a missing sidecar as a failure."
tags: [blueteam, authlog, shadow, hashes, attest, hmac]
created: "2026-12-19T01:36:04.008Z"
updated: "2026-12-19T01:36:04.008Z"
---
`blueteam` now reads what happened (auth log), grades how passwords are stored (shadow hash families), names obsolete network services, and can attest a report it signed. Two of those needed care: syslog timestamps have no year, and an attestation is only as good as the bytes it covers.

## Syslog timestamps carry no year

`bt_syslog_time()` parses `"Dec 18 01:02:03"`, fills in the *current* year with `localtime`, and subtracts a year when the result lands in the future — the January-reads-December case. The 24-hour window is then a plain subtraction from `time(NULL)`. Without the year correction a log written on 31 December silently drops out of the window on 1 January.

## Hash families, in severity order

`CTL-SHADOW-HASH` grades the whole file rather than the worst line: DES (`13` characters, no `$`) is CRIT because it is effectively reversible on a laptop; `$1$` MD5 is HIGH; `$y$`, `$7$`, `$2*`, `$5$`, `$6$` are accepted; a locked or empty field is left to `CTL-EMPTY-PW` rather than double-counted. Report the *count* per family — "3 MD5 hashes" tells an operator how much rotation is left.

## Attestation covers exactly the file

`-R KEY` computes HMAC-SHA256 over the bytes of `-o FILE` **after** it is closed (the same flush-before-read rule as baselines) and writes `FILE.hmac`; `attest FILE --key K` recomputes and compares. `CTL-ATTEST-MISSING` when the sidecar is absent, `CTL-ATTEST-TAMPERED` when it disagrees — a missing sidecar must not read as a pass.

```mermaid
flowchart LR
    A["audit -o run.json -R KEY"] --> B["run.json written + closed"]
    B --> C["HMAC-SHA256(KEY, bytes)"]
    C --> D["run.json.hmac"]
    D --> E["attest run.json --key KEY"]
    E -->|match| F["CTL-ATTEST-TAMPERED PASS"]
    E -->|mismatch| G["CTL-ATTEST-TAMPERED FAIL (CRIT)"]
    E -->|no sidecar| H["CTL-ATTEST-MISSING (HIGH)"]
```

## Legacy units are matched by prefix, then checked

`legacy` compares directory entries against `telnet.socket`, `rsh`, `tftp`… using `strncmp` on the name *and* requiring the next character to be `\0`, `.` or `@`, so `telnetd` matches while `rsh-backup` does not. A bare `strstr` on directory entries would flag half the filesystem.
