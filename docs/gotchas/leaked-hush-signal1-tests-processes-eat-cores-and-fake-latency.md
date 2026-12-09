---
title: "Leaked `hush ./signal1.tests` processes burn a core each and inflate every latency measurement"
kind: "gotcha"
summary: "Orphaned upstream-test `hush ./signal1.tests` processes sit at 94% CPU each for hours and double the bench floor, so kill them before trusting any latency number."
tags: [latency, bench, leaks, hush, upstream-tests]
created: "2026-12-09T01:55:11.674Z"
updated: "2026-12-09T01:55:11.674Z"
---
An upstream shell-test run (`runtest`, `scripts/run-upstream-tests.sh`) can leave `hush ./signal1.tests` spinning forever with PPID 1: on this machine 11 of them, aged 2.5 to 8 hours, each holding ~94% of a core. They do not die with the suite that started them, and they quietly multiply the OS floor of every benchmark (2.2 ms idle, 3.8-6.9 ms with them running) so a table taken under them says nothing about the binary.

## Check, then kill

```sh
pgrep -f 'hush_test/hush ./signal1.tests'        # how many
ps -Ao pid,ppid,lstart,etime,%cpu,command | rg signal1.tests
kill -9 $(pgrep -f 'hush_test/hush ./signal1.tests')
sysctl -n vm.loadavg                            # 1-min average falls within ~1 min
```

Read the floor row as evidence, not decoration: `build/bench-driver 120 25 /usr/bin/true` should report a p50 near 1.8-2.3 ms. At 3.5 ms or more the machine is loaded and only floor-normalised ratios are worth quoting — and even those were wrong in one session, where an apparent 24x difference between two builds turned out to be load landing on one arm of an interleaved A/B.

## Why it happens

`signal1.tests` is a hush test that traps and re-raises signals; when the harness around it is killed by a timeout, the child keeps spinning. Nothing in the tree reaps it and no pid file records it, so a later `ps` is the only place it shows up.

```mermaid
flowchart LR
  A["run-upstream-tests.sh<br/>killed by a timeout"] --> B["hush ./signal1.tests<br/>PPID 1, 94% CPU"]
  B --> C["vm.loadavg 16+"]
  C --> D["bench floor 3.8 ms<br/>instead of 1.8 ms"]
  D --> E["every p50 x2,<br/>ratios meaningless"]
```
