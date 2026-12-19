---
title: "`blueteam` assertions, CSV and fleet: directives before the split"
kind: "instruction"
summary: "Policy directives (ignore=, require=) must be intercepted before the control-prefix split; require= names the actual state; fleet audits over ssh and separates unreachable from no-agent."
tags: [blueteam, require, assertions, csv, fleet, ssh]
created: "2026-12-19T02:37:21.228Z"
updated: "2026-12-19T02:37:21.228Z"
---
`blueteam` gained `require=` assertions in the policy file, a CSV sheet export, and a `fleet HOSTS` mode that audits machines over ssh and reduces each to one line. Two of those turned on the same parser subtlety that bit `ignore=` before.

## Every policy directive must be intercepted before the prefix split

`bt_load_policy` takes the first whitespace token as a *control prefix* and the rest as options. A line like `require=CTL-XX` has no spaces, so `require=CTL-XX` becomes the key and the directive never fires — silently, because the line is stored as a waiver for a control named `require=CTL-XX`. Both `ignore=` and `require=` must be recognised *before* that split. Symptom to remember: a directive "does nothing" and no control appears, with no error anywhere.

## Assertions beat scores

`CTL-REQUIRED` is CRIT and names the state the control actually had (`required but FAIL`) or `required but never evaluated (--only/--level?)`. That last case matters: a run scoped with `--only` would otherwise satisfy a `require=` by omission.

## Fleet is honest about what it cannot do

`fleet` shells out to `ssh -o BatchMode=yes -o ConnectTimeout=5 HOST blueteam audit -q`, because the in-tree client is already part of the toolbelt. It parses the text report rather than JSON (no JSON parser is linked in), counts `state=FAIL`/`state=UNKNOWN` per line, carries the remote `index=`, and distinguishes `CTL-FLEET-UNREACHABLE` from `CTL-FLEET-NOAGENT` (the host answered but has no blueteam). The test drives it with a stub `ssh` on PATH, which is the only way to exercise it without a second machine.

```mermaid
flowchart LR
    A["policy line"] --> B{"first token a directive?"}
    B -->|ignore= / require=| C["handled before the prefix split"]
    B -->|CTL-PREFIX| D["control tuning / waiver"]
    E["fleet host1,host2"] --> F["ssh BatchMode host blueteam audit -q"]
    F -->|"blueteam …"| G["CTL-FLEET: fails, unknown, index"]
    F -->|no agent| H["CTL-FLEET-NOAGENT"]
    F -->|timeout| I["CTL-FLEET-UNREACHABLE"]
```
