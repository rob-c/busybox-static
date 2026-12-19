---
title: "Latency wave 2: NODELAY everywhere, keystroke parity with OpenSSH, and two harness traps"
kind: "discovery"
summary: "Wave 2: TCP_NODELAY on every stream (loopback hides its absence), sshd pump flush without a poll turn (keystroke 0.14->0.09 ms), a base64 fingerprint that flaked a security test."
tags: [latency, tcp-nodelay, nagle, ssh, rtt, bench, pump, patches]
created: "2026-12-14T19:17:28.904Z"
updated: "2026-12-14T19:17:28.904Z"
---
Wave 2 of the latency loop targeted the transport layer and interactive latency, after wave 1 had fixed the two sshd session stalls (234 -> 20 ms full session). Result: TCP_NODELAY is now set on every stream the tree opens, per-keystroke echo reached parity with OpenSSH (0.09 ms vs 0.07 ms p50), and the sshd pump pushes channel data to the child without an extra poll turn. The honest headline table (scripts/bench-net-latency.sh, 30 runs, p50): full ssh session 21.9 ms vs system OpenSSH 60.8 ms (2.8x faster), keystroke echo 0.09 vs 0.07 ms (parity within noise), TLS HTTPS GET 6.8 vs 9.7 ms (1.4x faster), dial->catch PSK callback 8.1 ms.

```mermaid
flowchart LR
    subgraph one["one keystroke, before wave 2"]
        A["client reads stdin,<br/>sends CHANNEL_DATA"] --> B["sshd decrypts,<br/>queues to srv_inq"]
        B --> C["poll turn ends:<br/>in_fd was not armed"]
        C --> D["poll again -><br/>POLLOUT -> write to child"]
        D --> E["cat echoes"]
    end
    F["srv_flush_in():<br/>write right after queueing"] -.cuts C-D.-> one
    G["tcp_nodelay() in xconnect_stream<br/>+ every accept site"] -.invisible on loopback,<br/>~40ms/exchange on real links.-> one
```

## What landed

1. **TCP_NODELAY everywhere (the one loopback cannot show).** No socket in the tree set it: on a real network, a small write followed by a wait for the reply pairs Nagle with delayed ACK into a ~40 ms pause per exchange — every interactive ssh/dial/catch session would have paid it. `tcp_nodelay(fd)` now lives in libbb/xconnect.c, `xconnect_stream()` calls it (so ssh, fetch, wget, curl, nc, nslookup, dial inherit it), and the accept sites call it too: sshd's session accept, the ssh -L forward accepts, catch's payload and relay accepts, dial's outbound callback.
2. **The sshd pump's extra poll turn per keystroke.** A byte arriving on the socket was queued and then waited for the NEXT poll iteration to reach the child's stdin pipe (pend is computed before the socket read, so in_fd was never armed in the arriving iteration). `srv_flush_in()` is now called opportunistically right after the queueing: one keystroke, one pipe write, no poll in between. Keystroke RTT 0.14 -> 0.09 ms p50.
3. **A flaky security test fixed.** ssh-client.sh's refused-key check grepped the whole output for the literal `NO` — and a random ed25519 host-key fingerprint is base64, which occasionally spells `NO` (measured: SHA256:...TmNOhg2... tripped it). The marker is now `REFUSED-RAN` (a hyphen, which base64 never contains).

## Harness traps measured here (both mine, both worth remembering)

- The bench's RTT probe omitted the applet name from argv: `Popen([busybox, "-i", ...])` — busybox dispatches argv[1] as the applet, so it died printing "-i: applet not found" into a discarded stderr, and the probe read EOF as "no echo". Any busybox harness must pass ["busybox", "applet", ...]; /usr/bin/ssh of course must not.
- An ssh-full "ours->system" pairing timed 3.1 ms once — because the system sshd refuses nonexistent accounts (`user@`) and the probe was timing an auth-FAILURE path. The bench now probes every pairing for success before timing it and uses the real account for the system server. A benchmark that cannot detect failure will eventually measure one and call it fast.

Patches: ssh.c changes fold into 0128 (regen-ssh), revterm/catch into 0113 (regen-dial-catch), and the libbb NODELAY helper is patches/0143 via scripts/regen-netlat-patch.sh (self-checked; patchcheck 143 ok, bad=0). All suites green after the wave: ssh-client 91, sshd-suite 35, reverse-ssh 22, dial-catch 46, fetch-transfer 34, applet-behavior 250+500, hostile corpora (ssh 24, sshd 22, keyfuzz 299, postauth 12, wget/ftpd/dns/sntp).
