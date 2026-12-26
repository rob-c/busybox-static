---
title: "Stale sshd listeners on 0.0.0.0 with random ports are pi's ttyclip helpers"
kind: "discovery"
summary: "Stale `sshd -f /dev/null -p N` listeners parented to pid 1 on 0.0.0.0 are pi's own ttyclip terminal helpers, not a host sshd — they never exit and accumulate for days; identify them by ppid=1 and a TMPDIR/ttyclip.* AuthorizedKeysFile."
tags: [tree, ports, sshd, pi, harness, ttyclip, listeners]
created: "2026-12-20T02:32:09.282Z"
updated: "2026-12-20T02:32:09.282Z"
---
Every pi command run leaves a `sshd -f /dev/null -p <port>` listener behind, bound to `0.0.0.0` and `[::]`, parented to `pid 1`, and it never exits — after a day of sessions there were nine of them alive for 10h34m–10h58m, each pointing at a `ttyclip.*` directory under `TMPDIR` whose key files had already been deleted. They show up as `sshd` in `busybox tree --ports` on random high ports, which looks like a compromise if you do not know what you are looking at.

```text
busybox tree --ports                       -> sshd on 47187, 47301, ... bound 0.0.0.0 / [::]
ps -eo pid,ppid,etime,command | grep ttyclip
  -> 23429 1 10:43:03 sshd: /usr/sbin/sshd -f /dev/null -p 47872 -h .../ttyclip.sMYkSP/hk
        -o AuthorizedKeysFile=.../ttyclip.sMYkSP/authorized_keys
        -o UsePAM=no -o StrictModes=no -o PasswordAuthentication=no -o LogLevel=QUIET
```

## Reading it

- The `-f /dev/null` and `-o PasswordAuthentication=no` plus a throwaway `hostkey`/`authorized_keys` under `TMPDIR` identify them as the harness's own terminal helper, not a host sshd. `ppid=1` means the parent session already ended.
- Auth is public-key only against a key under a randomly named directory, so the exposure is low — but they are live sockets answerable from the LAN and they accumulate until reboot.
- `ps -eo pid,etime,command | busybox grep ttyclip | busybox awk '{print $1}' | xargs kill` clears the stale ones. Do not kill the newest: it is the one this session is using.
- Do not confuse them with `com.openssh.sshd` (File Sharing) or Apple Screen Sharing, which are launchd jobs and appear in `launchctl list` instead.
