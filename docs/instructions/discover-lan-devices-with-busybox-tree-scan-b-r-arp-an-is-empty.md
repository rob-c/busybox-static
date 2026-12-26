---
title: "Discover LAN devices with `busybox tree --scan -B -r`; arp -an is empty in the sandbox"
kind: "instruction"
summary: "Sweep the LAN with `busybox tree --scan -B -r` (one call, ~7s for a /24); `arp -an` yields nothing under the sandbox, so -r PTR names are the only MAC source, and banners do the device identification."
tags: [tree, scan, network, arp, lan, macos, banner, cert]
created: "2026-12-20T02:17:19.471Z"
updated: "2026-12-20T02:17:19.471Z"
---
`busybox tree --scan` with no target discovers the local subnets itself and does the whole job in one call — ARP plus TCP probing, banner grabbing, reverse DNS — but `arp -an` returns an empty cache on this Mac, so MAC addresses only appear when the local resolver publishes MAC-derived PTR names.

```text
busybox tree --net          -> interfaces + addresses, pick the /24 (en0 192.168.1.27)
busybox tree --scan -B -r   -> auto local subnets, banners, PTR names
busybox tree --scan 192.168.1.0/24 -p all -B -J
ifconfig | grep 'inet '     -> fallback when --net is too verbose
```

## The flags that matter

- `-B` banner grab and service fingerprint: this is what identifies a device (`220 RB5009UPr FTP server (MikroTik 7.25)`, `SSH-2.0-Cisco-1.25`, `RFB 003.889`).
- `-r` reverse DNS (PTR). On a LAN whose resolver hands out MAC-derived names (`70-8c-f2-b3-9f-09.example.com`) this is the only MAC you will get.
- `-C N` concurrency (default 128, max 512) and `-t MS` per-probe timeout (default 300 subnet / 1000 host). `-C 256 -t 400` swept 254 addresses in ~7 s.
- `-p SPEC` ports: `top` (default), `all`, or `22,80,443,8000-8020`. `-U` adds UDP, `--proxy socks5://H:P` and `--wg file.conf` route the scan through a tunnel.
- Aliases: `--hosts`, `--subnet`; `--ports`/`--listen` with no target lists local listeners instead of scanning.

## Follow-ups that answered the identification questions

- `busybox cert inspect -F text --connect HOST:8443 HOST` (TLS version, ciphersuite, subject, both dates) — two hosts sharing an identical self-signed cert and `not_before` timestamp were provisioned together.
- `busybox curl -sk -D - HOST/` for the `Server:` header and `<title>`; a stock OpenResty welcome page means the host was never configured.
- `busybox curl -s --user anonymous:anonymous ftp://HOST/` returns empty when auth is required.

## Two dead ends

`arp -an` and `/usr/sbin/arp -a` print nothing under pi's sandbox (the `NET_RT_FLAGS` sysctl is blocked) even right after pinging the hosts, and `busybox arp` is not a compiled applet. `showmount` does not exist on macOS, so NFS export lists cannot be pulled from here — reachability of ports 111/2049 is all you get. OUI lookups via `web_search` fail with `quota_exceeded` once the period's limit is spent, so identify vendors from banners instead.
