---
title: "Script the whole conversation when faking a server"
kind: "instruction"
summary: "A scripted hostile server must scan forward past either/or branches and fire already-satisfied steps without waiting for a read — otherwise the harness itself wedges the client and it looks like a product hang."
tags: [testing, corpus, protocol, ftp, scripted-server, harness]
created: "2026-12-14T21:33:45.030Z"
updated: "2026-12-14T21:33:45.030Z"
---
A scripted hostile server (the "lying peer" that drives a client corpus) must fire any step whose trigger is *already satisfied*, not only on the next client read. A matcher that waits for new input before checking steps turns an either/or protocol branch into a wedge — and it fails in a way that looks exactly like a product hang.

## The shape of the bug

`tests/net-ftp-hostile.py` talks to `ftpget` with a step list: `(trigger, reply)` pairs fired when the client's line matches. Three traps, each costing a debugging round:

1. **Either/or branches block the queue.** ftpget sends `EPSV` *or* `PASV`. A strictly sequential matcher sits on the un-taken `PASV` step while the client sends `SIZE` — which never gets answered. The matcher must *scan forward* for the first step whose trigger matches, skipping the ones whose trigger never arrives.
2. **Already-satisfied triggers must fire without a read.** After `RETR` is answered with `150`, the next step (`RETR` → `226`) has its trigger in the buffer already — but the client sends nothing more until it gets the `226`, so a matcher that only checks steps after `recv()` deadlocks both sides. Drain the satisfied steps in a loop *before* waiting for input.
3. **The script must be the whole real conversation.** `TYPE I`, `SIZE`, and the `226` completion before `QUIT` are not optional niceties — the client blocks on each in order. Writing the script from the protocol RFC instead of from a recorded transcript means discovering the real sequence one stall at a time. Record the working conversation once (the debug log trick), then encode it.

## The general form

```text
while steps:
    fire every step whose trigger is already in buf   # drain, no recv
    if not steps: break
    d = recv()                                        # ONE new client line
    buf += d                                          # triggers accumulate
```

Accumulate the client's bytes in one buffer (never match a single `recv` — clients pipeline), treat each step's trigger as a needle against the *whole* history, and log the conversation behind an env var so the first stall answers itself. And keep a good-baseline case at the top of the corpus: half of these matcher bugs present as "the product refuses a good server", and only a known-good transcript distinguishes the harness's lie from the product's.
