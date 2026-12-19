---
title: "bb_strtoull is strict: suffix parsing needs strtoull"
kind: "gotcha"
summary: "bb_strtoull returns ULLONG_MAX on any trailing text (unit suffixes included); hand-rolled K/M/G rate parsing must use libc strtoull, which stops at the suffix and gives a usable end pointer."
tags: [libbb, strtoull, parsing, iperf, suffixes]
created: "2026-12-15T00:55:22.794Z"
updated: "2026-12-15T00:55:22.794Z"
---
busybox `bb_strtoull` (and its siblings `bb_strtou`, `bb_strtoi`) are strict wrappers, not drop-in `strtoull` aliases: any trailing text — including a unit suffix like "1M" — makes them return ULLONG_MAX with errno set, leaving the end pointer on the garbage. Suffix parsing must use libc `strtoull`.

## What happens

iperf's `-b 20M` rate parse called `bb_strtoull("1M", &end, 10)` and then multiplied by the suffix factor. For "1M" the strict wrapper returned ULLONG_MAX (trailing "M"), the factor multiplied that garbage, and the client blasted at full socket speed while reporting a nonsense rate — the pacing debt loop saw a huge pkt interval and never slept. The failure mode is silent: no error message, just a number that is 2^64-ish.

## What to do

Parse with `strtoull(s, &end, 10)`, verify `end != s` (empty/garbage input dies loudly), then read the suffix from `*end` and multiply. Keep `bb_strtou*` for fields where trailing text IS an error — that strictness is the feature there.
