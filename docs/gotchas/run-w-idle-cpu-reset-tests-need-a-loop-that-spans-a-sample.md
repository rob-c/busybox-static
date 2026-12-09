---
title: "`run -W` CPU-reset tests need a loop longer than the sampling interval"
kind: "gotcha"
summary: "A `run -W` CPU-reset assertion needs a workload longer than `clamp(idle_ms/4,250,5000)` ms; tests/bugfix-0.8.3.sh's 35-iteration loop was ~0.6 s in Docker and the check flipped false half the runs — use 120, never a weaker expectation."
tags: [run, idle-timeout, flaky, tests, docker]
created: "2026-12-08T23:42:29.226Z"
updated: "2026-12-08T23:42:29.226Z"
---
`run -W SECS` decides a guest is idle by sampling the process group's CPU at `clamp(idle_ms/4, 250, 5000)` ms, so a workload that finishes inside one sample interval records **no** `idle_cpu_resets` even though it really was CPU-bound — and a test asserting "resets >= 1" then flips false on fast machines. `tests/bugfix-0.8.3.sh` §4 looped 35 short `awk` workers: ~0.6 s in a Linux container, one or two samples, and the check failed roughly half the runs while passing on Darwin, where the same loop crosses several intervals.

```text
run -W 1  →  sample interval = clamp(1000/4, 250, 5000) = 250 ms

  0 ms        250 ms       500 ms       750 ms      1000 ms   ← idle deadline
  ├─ sample ───┼─ sample ───┼─ sample ───┼─ sample ───┤
  loop A: 35 awk   ██████ 0.6 s  → finishes before sample 3 → resets = 0  (test fails)
  loop B: 120 awk  ██████████████████ ~2 s → several resets  → resets >= 1 (test passes)
```

## The rule for such a test

Give the CPU-bound loop enough work to span **at least three** sample intervals for the `-W` you pass: with `-W 1` the interval is 250 ms, so the loop should run well over 1 s of real CPU. `tests/bugfix-0.8.3.sh` now does 120 `awk` iterations instead of 35 — ~2 s in the container, ~2.5 s on Darwin.

Do **not** calm the flake by dropping the assertion or widening the regex: `idle_cpu_resets>=1` is the point of the group. If the accounting breaks, the guest gets IDLE-killed and `exit=0` fails loudly. The fix is workload duration, never a weaker expectation.

## Spotting this class of flake

A check that passes on one platform and fails intermittently on a faster one, in code that measures time or CPU, is almost always a sampling-interval/window mismatch rather than a product bug. Confirm with five repeats in the container — `for i in 1 2 3 4 5; do docker run … bash /work/tests/X.sh … | grep passed; done` — a failure rate that follows the machine's speed is the tell.
