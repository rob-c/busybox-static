---
title: "`blueteam` cert validity, audit-rule coverage, and the separator-before-number rule"
kind: "instruction"
summary: "Certificate validity is found by scanning DER for a back-to-back UTCTime pair and converted with days-from-civil; coverage controls must list what is missing, and every scalar parse must skip the separator first."
tags: [blueteam, certificates, auditd, sudoers, parsing, coverage]
created: "2026-12-19T01:17:20.788Z"
updated: "2026-12-19T01:17:20.788Z"
---
`blueteam` gained four audit modules that host-hardening suites normally get from a second product — certificate validity, audit-rule coverage, sudo defaults, and scheduling policy — plus kernel taint. Two details decide whether they work at all: how a certificate's validity field is found, and how a "coverage" control is phrased.

## Certificate validity without an ASN.1 parser

`bt_pem_to_der()` inlines the base64 decode; `bt_cert_times()` scans the DER for the only place two `UTCTime`(0x17)/`GeneralizedTime`(0x18) values sit back to back — the validity sequence — and reads them as notBefore/notAfter. `bt_epoch()` converts with the days-from-civil formula, so no `timegm`, no timezone, and it compiles for MinGW. Two guards that matter: skip symlinks in `/etc/ssl/certs` (they all point at the same bundle) and cap the scan (`seen < 40`), or a cert store becomes a startup cost.

## A coverage control must name what is missing

`CTL-AUDIT-RULES` is one control, but its evidence is `"4/6 rule families present; missing: sshd_config, privilege escalation"`. A boolean "audit is configured" is what the weak tools do; the operator needs the list. Same shape for `CTL-LOG-RETAIN` (`num_logs`/`max_log_file` values) and `CTL-SUDO-TIMEOUT` (the parsed number).

## Parsing pitfall

`strstr(buf, "timestamp_timeout") + 17` lands on `=`, so `strtol` reads 0 and a 30-minute timeout looks like a perfect 0-minute one — the control passed for the wrong reason until the test asserted the printed value. Skip `=`/space/tab before every scalar parse.

```mermaid
flowchart LR
    A["PEM in /etc/ssl/certs"] --> B["base64 → DER"]
    B --> C{"0x17/0x18 pair<br/>back to back?"}
    C -->|yes| D["notAfter → epoch"]
    D --> E["EXPIRED / EXPIRING / OK"]
    C -->|no| F["UNKNOWN (never a pass)"]
```
