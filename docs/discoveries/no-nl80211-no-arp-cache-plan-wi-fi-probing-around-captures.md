---
title: "No nl80211 and no ARP cache here: plan Wi-Fi probing around captures and files"
kind: "discovery"
summary: "Two ARP readers and no generic-netlink code exist, and Darwin's route dump is blocked in the sandbox, so build capture/file-based Wi-Fi verbs first and test nl80211 only with mac80211_hwsim."
tags: [wifi, nl80211, netlink, arp, darwin, sandbox, testing]
created: "2026-12-20T15:37:52.475Z"
updated: "2026-12-20T15:37:52.475Z"
---
On this fork there is no way to ask a Wi-Fi card a question from macOS, and no generic-netlink code anywhere yet: every radio fact has to come from a capture (radiotap) or a file. Two readers for the neighbour table exist and both return zero entries under pi's sandbox because the kernel route dump is blocked, so a "no ARP entry" finding must never be read as "the gateway is down".

## Measured, not assumed

- `rg -l "NETLINK_GENERIC|nl80211|GENL_ID_CTRL" src/` returns nothing; the only netlink users are `NETLINK_ROUTE` in `src/networking/arp.c`, `ifconfig.c`, `fwstat.c`, `ifplugd.c` and `src/libbb/xconnect.c`. So `wifi survey`, `wifi stations`, `wifi scan` and monitor-mode handover would be the first generic-netlink code in the tree — no libnl needed, but nothing to copy from either.
- `src/networking/arp.c:1165` and the gateway block in `src/miscutils/wifi.c` both read Darwin's cache with `sysctl(CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO)`. Under pi's sandbox both report `Total entries: 0`, and `/usr/sbin/arp -an` also prints nothing, while `wifi doctor`'s TCP handshake to the same gateway succeeds in 4 ms. One reader in libbb (`bb_arp_neigh()`) with one "blocked" message is the fix; two copies are two places to be wrong.
- macOS since 14.4 has no `airport` binary, and CoreWLAN's SSID/BSSID reads require Location Services authorisation for the calling process, which a static busybox has no bundle identifier to request. Channel, RSSI and rate can be read; the SSID cannot be trusted to be non-nil.

```mermaid
flowchart LR
    subgraph capture["from a capture (works everywhere)"]
      P[pcap DLT 105/127/1] --> D[wifi ap / detect<br/>beacons, RSN, PMF, signal]
    end
    subgraph files["from the kernel's files (works unprivileged)"]
      L[DHCP lease] --> DOC[wifi doctor]
      R[/proc/net/route or PF_ROUTE/] --> DOC
      A[ARP cache] --> DOC
    end
    subgraph radio["from the driver (Linux only)"]
      G[generic netlink + nl80211<br/>does not exist in this tree yet] --> S[survey / stations / scan / link]
    end
    DOC --> U[UNKNOWN with the reason<br/>when the syscall is blocked]
```

## What to do instead

- Build the verbs that need no driver first: neighbour inventory from `arp scan` JSON plus mDNS/LLMNR/NBNS/SSDP responders, active rogue-DHCP proof, IPv6 RA and DHCPv6 inventory, portal map. All are provable offline against loopback responders.
- For radio truth, build one `bb_genl` helper (`CTRL_CMD_GETFAMILY` for `"nl80211"`, then `NL80211_CMD_GET_SURVEY` / `GET_STATION` / `TRIGGER_SCAN`) and test it in a Linux guest with the `mac80211_hwsim` module — a software radio, no hardware, so `tests/` can run it in CI and skip when the module is absent.
- On macOS report `UNKNOWN` with the reason for SSID, monitor mode and injection rather than falling back to a stale plist or a shelled-out vendor tool (which the no-bare-name-spawn rule forbids anyway).
