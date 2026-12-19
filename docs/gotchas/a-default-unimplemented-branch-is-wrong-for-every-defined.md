---
title: "A default UNIMPLEMENTED branch is wrong for every defined message"
kind: "gotcha"
summary: "Answering every unhandled SSH message with SSH_MSG_UNIMPLEMENTED looks compliant but is wrong for IGNORE, DEBUG, EXT_INFO, DISCONNECT and CHANNEL_OPEN; name the defined ones, and parse CHANNEL_OPEN_CONFIRMATION as recipient/sender/window/maxpacket."
tags: [ssh, rfc4253, rfc4254, dispatch, forwarding, channel]
created: "2026-12-13T13:54:28.346Z"
updated: "2026-12-13T13:54:28.346Z"
---
The second audit pass found four more protocol violations, all in the *receive* path — the first pass only fixed what the client sent — plus a channel-open parse error that made local forwarding serve exactly one connection and then hang.

```text
incoming message          old behaviour              required behaviour
-----------------         -------------              ------------------
GLOBAL_REQUEST(want=F)    reply REQUEST_FAILURE       RFC 4254 4: MUST NOT reply
IGNORE / DEBUG            reply UNIMPLEMENTED         RFC 4253 11.2/11.3: ignore
EXT_INFO                  reply UNIMPLEMENTED         RFC 8308: ignore
DISCONNECT                reply UNIMPLEMENTED, read   session is over: report and exit
                          on                          
CHANNEL_OPEN              reply UNIMPLEMENTED         RFC 4254 5.1: CHANNEL_OPEN_FAILURE
```

## Receive-path violations (all fixed)

The pattern is worth noting: a `default:` branch that sends `SSH_MSG_UNIMPLEMENTED` looks compliant (RFC 4253 §11.4 asks for exactly that) and is wrong for *every message the RFC already defines*. The dispatcher now names the defined ones.

## The parse error that broke forwarding

`SSH_MSG_CHANNEL_OPEN_CONFIRMATION` is `recipient, sender, window, maxpacket`. Both open paths read it as `recipient, window, maxpacket` — so "sender channel" became the window size. In the session path this was invisible because the first channel's sender id is 0 and stdin forwarding still worked through a later window adjust. In the forwarding path it meant `remote_win == 0` made the relay skip polling the local socket entirely: the client's EOF was never seen, the relay never returned to `accept()`, and the tunnel served one connection and then hung.

## Local forwarding, and what it does not do

`-L [BIND:]PORT:HOST:PORT` (repeatable) with `-N` opens RFC 4254 §7.2 `direct-tcpip` channels. It is **serial**: one forwarded connection at a time, and `-L` with a session command is refused rather than half-implemented. Multiplexing would need the session loop, the listeners and N channels in one dispatcher — a real refactor, and a client that silently drops concurrent connections is worse than one that says so.

Verified: three sequential connections through one tunnel, each receiving the backend's payload, plus the session path unaffected (200 KB of piped stdin still arrives intact).

## Follow-up: the serial tunnel is now multiplexed

The first version of `-L` relayed one connection at a time. That is not a limitation users can live with — a browser opens several connections at once and all but the first stall — so `do_forward()` is now an event loop over the listener sockets and a 32-entry channel table, keyed by *our* channel number, with each channel's window counted separately. Six concurrent fetches through one tunnel complete; a serial loop answers one.
