---
title: "Test concurrent port forwarding against a concurrent backend"
kind: "instruction"
summary: "A `busybox nc -l` loop serves one connection at a time, so a concurrency test against it always shows 1-of-6 and blames the tunnel; use `httpd` as the backend and expect 6-of-6."
tags: [ssh, forwarding, testing, concurrency, httpd]
created: "2026-12-13T14:20:49.908Z"
updated: "2026-12-13T14:20:49.908Z"
---
Testing `ssh -N -L` concurrency needs a backend that accepts connections concurrently. `busybox nc -l -p PORT` in a `for` loop binds, serves exactly one connection, exits, and rebinds — so six simultaneous connections through a *correct* multiplexed tunnel still show one success and five failures, and the failure looks like a client bug.

```text
client            tunnel (ssh -N -L)                backend
wget 1 ─┐
wget 2 ─┤   one poll() loop over                    nc -l in a for loop:
wget 3 ─┼─> listeners + a 32-entry   ──> sshd ──>   accept one, exit, rebind
wget 4 ─┤   channel table keyed by                   => 1 of 6 succeeds
wget 5 ─┤   OUR channel number                       (looks like a tunnel bug)
wget 6 ─┘
                                            httpd: accepts concurrently
                                             => 6 of 6 succeed
```

## The trap, concretely

```sh
# BAD backend: one connection at a time
( for i in $(seq 1 12); do $BB nc -l -p 18101 < resp.txt; done ) &

# GOOD backend: accepts concurrently
$BB httpd -p 18102 -h /tmp/www2       # index.html holds the payload
```

With the `nc` loop, five of six clients through the tunnel report nothing, and the tunnel's stderr may show `forwarding refused` — because sshd genuinely could not connect to the backend at that instant, not because the tunnel dropped the channel.

Diagnose from the tunnel's own trace (`-v`), not the client's output: six `forwarded channel N` lines and six `CHANNEL_OPEN` confirmations mean the tunnel did its job and the backend is the suspect.

## What a multiplexed `-L` needs in the client

`do_forward()` in `src/networking/ssh.c` is one `poll()` loop over every listener plus every live channel, with a fixed table (`MAX_CHAN`, 32) keyed by **our** channel number — the one we put in `CHANNEL_OPEN`, which the server echoes as `recipient`. Per channel: the local fd, our number, the server's number, and the bytes we may still send (its window). A `pending` flag covers the gap between sending `CHANNEL_OPEN` and receiving the confirmation, so a channel is not read from before it exists.

A serial version — `accept()` → relay until close → `accept()` — passes every single-connection test and fails any real use, because a browser opens six sockets at once.

## How to check it

`tests/ssh-client.sh` starts `httpd` on a random port, tunnels to it, fires six background `wget`s, requires all six bodies to arrive, then fetches once more to prove the tunnel survived concurrent use.
