---
title: "+trace starts at the @server argument, deliberately"
kind: "decision"
summary: "dig +trace here honours @server as the walk's start point (a deliberate divergence from dig): it makes the delegation walk a loopback-corpus-testable state machine and answers \"what does the delegation look like from this resolver\"."
tags: [dig, trace, dns, testability, design]
created: "2026-12-15T00:57:47.357Z"
updated: "2026-12-15T00:57:47.357Z"
---
`dig +trace` in this fork starts the delegation walk at the server given with `@server` when one is given, not always at the root hints (real dig ignores `@server` with `+trace`). The divergence is deliberate: it makes the walk testable and operationally useful.

## Why

A walk that always starts at 198.41.0.4 can only be tested against the real roots — network-dependent, uncorpusable, and blind to what a specific resolver's referral chain looks like. With `@server` as the start point, a scripted loopback responder can play the root, hand out referrals, lie, loop, and refuse, and the whole state machine (referral follow, glueless fallback, depth cap, NXDOMAIN/NODATA verdicts) becomes the 13-case `net-trace-hostile.py` corpus. It also answers a real IR question: what the delegation looks like from THIS resolver.

## The details that made it correct

Two flags in the walk matter as much as the start point: the recursion-desired bit stays OFF for every hop (a recursive start server would just answer instead of referring), and the query ID is bumped per hop so a delayed answer from hop N cannot be mistaken for hop N+1's. Referrals that point back at the server just asked are legitimate (that server is also the zone's NS; the next query there gets the answer) — only the depth cap guards a real loop, never an IP comparison.

```text
dig +trace example.com            -> roots -> . -> com. -> example.com. -> answer
dig +trace @127.0.0.1 -p 5390 ... -> scripted root role -> corpus cases
dig +trace @10.0.0.1 example.com  -> what 10.0.0.1's delegation view is
```
