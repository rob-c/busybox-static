---
title: "`blueteam` content indicators, and why the 32nd option silently did nothing"
kind: "instruction"
summary: "The getopt bit field ends at 32 options, so new knobs go in `--policy` (intercept `ignore=` before the control-prefix split); content scans include dotfiles, score ELF CRIT and scripts MED."
tags: [blueteam, getopt, policy, ioc, webshell, drift]
created: "2026-12-19T02:16:55.365Z"
updated: "2026-12-19T02:16:55.365Z"
---
`blueteam` now scans content (executables in temp dirs, webshell markers under document roots) and covers home/PATH/sudoers/account-consistency/ld.so controls. Drift noise is filtered by an `ignore=` directive in the policy file rather than a flag, because the option bit field is full.

## The option budget is 32, and it is spent

`getopt32long` returns a `uint32_t`, so every character in the optstring consumes one bit. At 32 options a new one silently stops working: `-X` was added, appeared in the optstring and in the pointer list, and every `-X value` was ignored — no error, no effect. If a feature needs a knob now, it belongs in `--policy` (`ignore=`, `severity=`, `level=`, `disable`, `until=`), not in the optstring. Verify a new option on a *fresh* binary (`blueteam --help` must show its usage line) before trusting a test result; a stale binary made this look like a logic bug for three builds.

## Ignore lines are directives, not control prefixes

The policy parser takes the first whitespace-delimited token as a control prefix and the rest as options. An `ignore=/tmp/` line has to be intercepted *before* that split, or it lands in the waiver map as an acceptance for a control named `ignore=/tmp/`. Same trap for any future directive.

## Content scans: dotfiles included, and severity by kind

A dropper is usually named `.x`, so the temp-dir scan skips only `.` and `..` — unlike every other walker in the file, which skips dotfiles. Severity follows the content: an ELF in a world-writable directory is CRIT, an executable script is MED, and a webshell marker in a served file is CRIT with the marker named in the evidence. On a developer box this control fires on your own scratch binaries; that is the control working, and `ignore=/tmp/prefix` is the answer, not weakening it.

```mermaid
flowchart LR
    A["/tmp,/var/tmp,/dev/shm"] --> B{"executable?"}
    B -->|ELF| C["CTL-IOC-EXEC-TMP CRIT"]
    B -->|script| D["CTL-IOC-EXEC-TMP MED"]
    E["-D: document roots"] --> F{"webshell marker?"}
    F -->|yes| G["CTL-IOC-SHELL CRIT"]
    H["policy ignore=/p"] --> I["verify/diff skip /p/*"]
```
