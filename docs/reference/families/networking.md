---
title: "networking — clients, servers and the wire"
kind: "architecture"
summary: "A toolbelt that can be both ends of a connection needs no package installed to debug a network, and can be tested against itself."
tags: [networking, applets, reference]
---


# networking — clients, servers and the wire

**Why the family exists.** A toolbelt that can be both ends of a connection needs no package installed to debug a network, and can be tested against itself.

**How they are built.** One TLS stack (Mbed TLS through bb_tls.h) and one HTTP layer (bb_http.h) behind every client and server, deadlines per phase, bounded responses, and the ssh pair sharing the same transport code in both roles.

`82` applet name(s) below, `59` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`arp`](#arp) — Manipulate ARP cache
- [`arping`](#arping) — Send ARP requests/replies
- [`brctl`](#brctl) — COMMAND [BRIDGE [ARGS]]
- [`catch`](#catch) — Receives a callback: listens on a port, prints the request, and can answer with a fixed response or a file.
- [`conntrack`](#conntrack) — Inspect kernel connection tracking table (with NAT reply tuples)
- [`curl`](#curl) — HTTP(S) client: GET/POST/PUT/DELETE, headers, `--data`, `-o`, `--json`, redirects, and a bounded body.
- [`dial`](#dial) — Opens a connection and reports what happened: connect time, TLS, banner, and the first bytes either way.
- [`dig`](#dig) — IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]
- [`dnsd`](#dnsd) — Small static DNS server daemon
- [`dnsdomainname`](#dnsdomainname) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`dnsq`](#dnsq) — Look up DNS records and log the answers
- [`ether-wake`](#ether-wake) — Send a magic packet to wake up sleeping machines.
- [`ethtool`](#ethtool) — Inspect network interface link, driver, offloads, and statistics
- [`fakeidentd`](#fakeidentd) — Provide fake ident (auth) service
- [`fetch`](#fetch) — A fuller HTTP/FTP/SSH-SFTP client: upload and download, resume, authentication, proxies, and `--format` output
- [`ftpd`](#ftpd) — IF_NOT_FEATURE_FTPD_AUTHENTICATION(
- [`ftpget`](#ftpget) — Download a file via FTP
- [`ftpput`](#ftpput) — Upload a file to a FTP server
- [`fwstat`](#fwstat) — Read-only firewall, IPVS, and eBPF/XDP dataplane inspector
- [`grpc`](#grpc) — Schema-less HTTP/2 gRPC & protobuf wire client
- [`host`](#host) — IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]
- [`hostname`](#hostname) — Show or set hostname or DNS domain name
- [`http`](#http) — A raw HTTP request tool: method, URL, headers, body, and the full response with the status, headers and body s
- [`httpd`](#httpd) — A small static HTTP server: `-p PORT`, `-h DIR`, index files, directory listing, ranges, ETag/Last-Modified, a
- [`ifconfig`](#ifconfig) — IF_FEATURE_IFCONFIG_STATUS("[-a]") " [IFACE] [ADDRESS]
- [`ifdown`](#ifdown) — IF_FEATURE_IFUPDOWN_MAPPING(
- [`ifenslave`](#ifenslave) — Configure network interfaces for parallel routing
- [`ifplugd`](#ifplugd) — Network interface plug detection daemon
- [`ifup`](#ifup) — IF_FEATURE_IFUPDOWN_MAPPING(
- [`imds`](#imds) — Audit cloud metadata reachability and IMDSv1 vs IMDSv2 enforcement
- [`inetd`](#inetd) — Listen for network connections and launch programs
- [`ip`](#ip) — OPTIONS := -f[amily] inet|inet6|link | -o[neline] | -s[tats] | -d[etails] | -j[son] | -n NETNS
- [`ipaddr`](#ipaddr) — add|del IFADDR dev IFACE | show|flush [dev IFACE] [to PREFIX]
- [`ipcalc`](#ipcalc) — IF_FEATURE_IPCALC_FANCY("[/PREFIX]") " [NETMASK]
- [`iperf`](#iperf) — Measure TCP or UDP throughput between two machines
- [`iplink`](#iplink) — /*Usage:iplink*/"set IFACE [up|down] [arp on|off] [multicast on|off]
- [`ipneigh`](#ipneigh) — show|flush [to PREFIX] [dev DEV] [nud STATE]
- [`iproute`](#iproute) — list|flush|add|del|change|append|replace|test ROUTE
- [`iprule`](#iprule) — SELECTOR := [from PREFIX] [to PREFIX] [tos TOS] [fwmark FWMARK[/MASK]]
- [`iptunnel`](#iptunnel) — add|change|del|show [NAME]
- [`k8sprobe`](#k8sprobe) — Audit Kubernetes ServiceAccount token, RBAC rules & kubelet posture
- [`mdns`](#mdns) — Ask an mDNS question, print the answers
- [`nameif`](#nameif) — IF_NOT_FEATURE_NAMEIF_EXTENDED(
- [`nbd-client`](#nbd-client) — { [-b BLKSIZE] [-N NAME] [-t SEC] [-p] HOST [PORT] | -d } BLOCKDEV
- [`nc`](#nc) — `nc`/`netcat`: TCP and UNIX-socket connect and listen, with `-l`, `-p`, `-U`, `-w`, and stdin/stdout plumbing.
- [`ndp`](#ndp) — Resolve an IPv6 neighbor's MAC address
- [`netcat`](#netcat) — IF_NC_EXTRA("[-iN] [-wN] ")IF_NC_SERVER("[-l] [-p PORT] ")
- [`netmap`](#netmap) — Map network interfaces, peers, bridges, overlays, and container namespaces
- [`netstat`](#netstat) — Lists sockets and their owning processes, with TCP/UDP/UNIX tables and numeric output.
- [`nslookup`](#nslookup) — `nslookup`/`dig`/`host`: DNS queries for any record type, against a chosen server, with the full answer sectio
- [`nstat`](#nstat) — Inspect kernel network SNMP/drop counters and deltas
- [`ntpd`](#ntpd) — IF_NOT_FEATURE_NTP_AUTH(" [-p PEER]...")
- [`ping`](#ping) — Sends ICMP echo requests with a count, interval and payload, and reports loss and the latency distribution.
- [`ping6`](#ping6) — No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its
- [`proxy`](#proxy) — A forward proxy that speaks HTTP CONNECT and plain HTTP, with an allow list and optional authentication.
- [`pscan`](#pscan) — A TCP port scanner with CIDR and range targets, a port list, a connect timeout and a rate limit.
- [`route`](#route) — Shows and changes the routing table.
- [`slattach`](#slattach) — Configure serial line as SLIP network interface
- [`sniff`](#sniff) — Captures packets on an interface with a BPF filter and prints a decoded summary or pcap.
- [`sntp`](#sntp) — Query NTP servers (all at once) and report the time offset
- [`ss`](#ss) — Socket statistics and kernel TCP/UDP/Unix diagnostics
- [`ssh`](#ssh) — `ssh`/`sshd` pair: a client with key and password auth, and a server with an authorized-keys file and a shell 
- [`sshd`](#sshd) — Minimal SSH-2 server: the ssh client's transport with the roles
- [`ssl_client`](#ssl-client) — TLS 1.2/1.3 client tunnel backed by embedded Mbed TLS 3.6
- [`ssl_server`](#ssl-server) — Inetd-style TLS 1.2/1.3 server backed by embedded Mbed TLS 3.6
- [`tc`](#tc) — OBJECT: qdisc|class|filter
- [`tcpsvd`](#tcpsvd) — Create TCP socket, bind to IP:PORT and listen for incoming connections.
- [`telnet`](#telnet) — IF_FEATURE_TELNET_AUTOLOGIN("[-a] [-l USER] ")"HOST [PORT]
- [`telnetd`](#telnetd) — Handle incoming telnet connections
- [`tftp`](#tftp) — IF_FEATURE_TFTP_GET("g")
- [`tftpd`](#tftpd) — Transfer a file on tftp client's request
- [`traceroute`](#traceroute) — Traces the path to a host with per-hop latency, ICMP or UDP probes, and a hop limit.
- [`traceroute6`](#traceroute6) — Trace the route to HOST
- [`tunctl`](#tunctl) — Create or delete TUN/TAP interfaces
- [`udpsvd`](#udpsvd) — Create UDP socket, bind to IP:PORT and wait for incoming packets.
- [`vconfig`](#vconfig) — COMMAND [OPTIONS]
- [`wg`](#wg) — genkey|pubkey|genpsk|show|handshake|ping|up|listen|proxy|exec [OPTIONS]
- [`wget`](#wget) — Downloads a URL with redirects, resume, timestamps, and a size limit.
- [`whois`](#whois) — Query WHOIS info about NAME
- [`wireguard`](#wireguard) — genkey|pubkey|genpsk|show|handshake|ping|up|listen|proxy|exec [OPTIONS]
- [`ws`](#ws) — RFC 6455 WebSocket client
- [`zcip`](#zcip) — Manage a ZeroConf IPv4 link-local address

## `arp`

| | |
|---|---|
| source | `src/networking/arp.c` |
| ownership | stock busybox |
| config | `ARP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Manipulate ARP cache

```
[-vn]	[-H HWTYPE] [-i IF] -a [HOSTNAME]
[-v]		    [-i IF] -d HOSTNAME [pub]
[-v]	[-H HWTYPE] [-i IF] -s HOSTNAME HWADDR [temp]
[-v]	[-H HWTYPE] [-i IF] -s HOSTNAME HWADDR [netmask MASK] pub
[-v]	[-H HWTYPE] [-i IF] -Ds HOSTNAME IFACE [netmask MASK] pub
Manipulate ARP cache


-a		Display (all) hosts
-d		Delete ARP entry
-s		Set new entry
-v		Verbose
-n		Don't resolve names
-i IF		Network interface
-D		Read HWADDR from IFACE
-A,-p AF	Protocol family
-H HWTYPE	Hardware address type
```

**How it does it.** The implementation is `src/networking/arp.c` (540 lines); it reaches the operating system through ioctl(2), /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md`](../../discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md), [`docs/gotchas/docker-ps-hanging-means-the-daemon-is-wedged-not-your-container.md`](../../gotchas/docker-ps-hanging-means-the-daemon-is-wedged-not-your-container.md), [`docs/instructions/agent-ops-patches-0006-0008-what-shipped-and-what-is-unverified.md`](../../instructions/agent-ops-patches-0006-0008-what-shipped-and-what-is-unverified.md).

## `arping`

| | |
|---|---|
| source | `src/networking/arping.c` |
| ownership | stock busybox |
| config | `ARPING` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Send ARP requests/replies

```
[-fqbDUA] [-c CNT] [-w TIMEOUT] [-I IFACE] [-s SRC_IP] DST_IP
Send ARP requests/replies


-f		Quit on first ARP reply
-q		Quiet
-b		Keep broadcasting, don't go unicast
-D		Exit with 1 if DST_IP replies
-U		Unsolicited ARP mode, update your neighbors
-A		ARP answer mode, update your neighbors
-c N		Stop after sending N ARP requests
-w TIMEOUT	Seconds to wait for ARP reply
```

**How it does it.** The implementation is `src/networking/arping.c` (437 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `brctl`

| | |
|---|---|
| source | `src/networking/brctl.c` |
| ownership | stock busybox |
| config | `BRCTL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** COMMAND [BRIDGE [ARGS]]

```
COMMAND [BRIDGE [ARGS]]
Manage ethernet bridges
Commands:
IF_FEATURE_BRCTL_SHOW(

show [BRIDGE]...	Show bridges
)

addbr BRIDGE		Create BRIDGE
delbr BRIDGE		Delete BRIDGE
addif BRIDGE IFACE	Add IFACE to BRIDGE
delif BRIDGE IFACE	Delete IFACE from BRIDGE
IF_FEATURE_BRCTL_FANCY(

showmacs BRIDGE			List MAC addresses
showstp	BRIDGE			Show STP info
stp BRIDGE 1/yes/on|0/no/off	Set STP on/off
setageing BRIDGE SECONDS	Set ageing time
setfd BRIDGE SECONDS		Set bridge forward delay
sethello BRIDGE SECONDS		Set hello time
setmaxage BRIDGE SECONDS	Set max message age
setbridgeprio BRIDGE PRIO	Set bridge priority
setportprio BRIDGE IFACE PRIO	Set port priority
setpathcost BRIDGE IFACE COST	Set path cost
)
```

**How it does it.** The implementation is `src/networking/brctl.c` (687 lines); it reaches the operating system through ioctl(2), readdir(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `catch`

| | |
|---|---|
| source | `src/networking/catch.c` |
| ownership | this fork |
| config | `CATCH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0113-dial-catch-connect-back-terminal.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch`, `0142-dial-catch-nat-traversal-and-relay.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/fetch-parallel.sh`, `tests/fetch-transfer.sh`, `tests/reverse-ssh.sh` |
| in this build | yes |

**What it does.** Receives a callback: listens on a port, prints the request, and can answer with a fixed response or a file.

```
[-GLMqTvN] [-p PORT] [-b ADDR] [-H HOST] [-k SECRET | --key-file F]

	[-f PEM | --cert C --tls-key K] [--client-ca CA]

	[--via RELAY[:PORT] [--room TOKEN] [-x PROXY]]

	[--relay [-p PORT] [-b ADDR]]

	[--ssh [--ssh-port PORT]]

	[--forward-port PORT | --socks-port PORT]

	[--fetch get|put PATH PATH]
Wait for a 'dial' payload to connect back over TLS and attach your

terminal to its shell. Prints the matching 'dial' command to run on

the other host. Auth is required: a passphrase (TLS-PSK), -G to

generate an ephemeral key (automatic on a TTY), or an mTLS cert.


-p PORT		Listen port (default 8443; 0 = pick a free port)
-b ADDR		Bind address (default: all interfaces)
-H, --host HOST	Host/IP to advertise in the printed dial command
-N, --nat	Auto-map port on LAN router (NAT-PMP / UPnP IGD)
--via RELAY[:P]	Rendezvous outbound via a 'catch --relay' server
(works through double-NAT/CGNAT; E2E TLS-encrypted)
--room TOKEN	Optional room tag for --via (auto-derived from PSK)
-x PROXY	HTTP CONNECT proxy for --via (also $HTTPS_PROXY)
--relay		Run as a zero-trust E2E rendezvous relay server
-k SECRET	Shared passphrase (also $CATCH_KEY)
-G, --gen-key	Generate a random one-time passphrase (192-bit)
--key-file F	Read passphrase from file F (first line)
-i IDENT	PSK identity (default: dial)
-f PEM		Server cert+key PEM for mTLS instead of a passphrase
--cert C --tls-key K	Split server cert/key for mTLS
--client-ca CA	Require a client cert signed by CA (mTLS)
-a PATTERN	Only accept a payload whose PSK identity matches
--log FILE	Append the session transcript to FILE
-M		Serve several payloads at once (fork per session)
-L		Keep listening after a session ends
-T		Don't put the local terminal in raw mode
--ssh		Reverse SSH: relay a `dial --ssh` payload to a
loopback port for your ssh client (default 2222;
serves one session per callback, pair with -L)
--ssh-port PORT	Relay port for --ssh (default 2222)
--forward-port PORT	Loopback relay port for `dial --tcp HOST:PORT`
--socks-port PORT	Loopback relay port for `dial --socks5`
--fetch get REMOTE LOCAL		One-shot fetch from a --fetch
payload (one transfer per callback)
--fetch put LOCAL REMOTE		One-shot copy to a --fetch payload
-q, --quiet	Don't print the startup dial command hint
-v		Verbose (connections and handshake details)
```

**How it does it.** A single-accept server that logs the raw request bytes and the peer before replying, keeping the exchange on disk for evidence.

Shared components: `json_write.h`, `bb_tls.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Testing whether an egress path reaches out needs a listener on the other side; a one-command callback is the whole test.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md`](../../architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md), [`docs/architecture/proxy-and-sniff-share-one-event-log-format.md`](../../architecture/proxy-and-sniff-share-one-event-log-format.md), [`docs/architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md`](../../architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md), [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md). Links the same components as `conntrack`, `curl`, `dial`.

## `conntrack`

| | |
|---|---|
| source | `src/networking/conntrack.c` |
| ownership | this fork |
| config | `CONNTRACK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Inspect kernel connection tracking table (with NAT reply tuples)

```
[-p PROTO] [-s ADDR] [-d ADDR] [-r] [-S] [-E [-t SEC] [-c N]] [-f FILE] [-J]
Inspect kernel connection tracking table (with NAT reply tuples)
-p PROTO	Filter by protocol (tcp, udp, icmp, ...)
-s ADDR	Filter by source address (orig or reply)
-d ADDR	Filter by destination address (orig or reply)
-r		Always print reply tuple (otherwise printed on NAT)
-S		Summary: table count/max utilization and state breakdown
-E		Stream live ctnetlink events (Linux, needs CAP_NET_ADMIN)
-t SEC	Stop -E after SEC seconds
-c N		Stop after N matching flows/events
-f FILE	Read proc-format conntrack dump from FILE ('-' for stdin)
-J		Emit JSON lines
```

**How it does it.** The implementation is `src/networking/conntrack.c` (747 lines); it reaches the operating system through poll(2), /proc, libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `curl`, `ethtool`.

## `curl`

| | |
|---|---|
| source | `src/networking/curl_applet.c` |
| ownership | this fork |
| config | `CURL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0078-curl-and-duckdb-applets.patch`, `0085-http-tls-error-codes-git-ca-and-tar-symlink-replace.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0144-networking-throughput-and-body-integrity.patch` |
| tests | `tests/cov-net-curl-http.sh` |
| in this build | yes |

**What it does.** HTTP(S) client: GET/POST/PUT/DELETE, headers, `--data`, `-o`, `--json`, redirects, and a bounded body.

```
[-fsSLiIkGO] [-X METHOD] [-H 'K: V']... [-d DATA] [-u U:P] [-o FILE] [-w FMT] URL...
Transfer data over HTTP/HTTPS (curl-compatible)


-X, --request METHOD	HTTP method
-H, --header 'K: V'	Add request header (repeatable)
-d, --data DATA		HTTP POST body (@file or string)
--data-raw DATA		POST body without @file expansion
--data-binary DATA	POST body verbatim (@file or string)
--data-urlencode DATA	URL-encoded POST/query data
-F, --form K=V		Multipart form field
-G, --get		Send -d data as URL query string
-I, --head		Send HEAD request and show headers
-i, --include		Include response headers in output
-u, --user USER:PASS	Basic authentication
-A, --user-agent STR	User-Agent header
-e, --referer URL	Referer header
-b, --cookie DATA|FILE	Send cookies
-c, --cookie-jar FILE	Save Set-Cookie headers to FILE
-L, --location		Follow redirects
--max-redirs N		Max redirect hops (default 10)
-f, --fail		Exit 22 on HTTP >= 400 (no body)
--fail-with-body	Exit 22 on HTTP >= 400 (emit body)
-s, --silent		Silent mode
-S, --show-error	Show error even with -s
-o, --output FILE	Write response body to FILE
-O, --remote-name	Save to basename of URL
--remote-name-all	-O for every URL
Several URLs are fetched in order over one reused connection per origin;
the Nth -o/-O applies to the Nth URL, the rest go to stdout.
-w, --write-out FMT	Print metadata (%{http_code}, %{size_download}, ...)
-m, --max-time SECS	Max total time per URL (default: none;
30 s to connect and 30 s of silence still fail)
--connect-timeout SECS	Connection timeout
--retry N		Retry transient failures N times
-k, --insecure		Skip TLS certificate verification
--cacert FILE		CA bundle PEM file
--resolve H:P:IP	Force host:port resolution to IP (keeps SNI/Host)
--connect-to H1:P1:H2:P2	Redirect TCP connect target (keeps SNI/Host)
--http2			Negotiate HTTP/2 (ALPN h2)
--http2-prior-knowledge	Use HTTP/2 directly (h2c / h2)
-V, --version		Print version
```

**How it does it.** Uses the vendored TLS stack through `ssl_client`'s connection path rather than spawning anything, with a byte budget on the response.

Shared components: `json_write.h`, `bb_http.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Fetching a URL from a toolbelt must not depend on a system curl, and a byte budget is what keeps a hostile response from filling memory.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/discoveries/gitignored-artifacts-still-upload-as-release-assets-repo-is.md`](../../discoveries/gitignored-artifacts-still-upload-as-release-assets-repo-is.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/discoveries/two-sshd-session-bugs-made-every-session-12x-slower-than.md`](../../discoveries/two-sshd-session-bugs-made-every-session-12x-slower-than.md). Links the same components as `catch`, `conntrack`, `dnsq`.

## `dial`

| | |
|---|---|
| source | `src/networking/dial.c` |
| ownership | this fork |
| config | `DIAL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0113-dial-catch-connect-back-terminal.patch`, `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch`, `0142-dial-catch-nat-traversal-and-relay.patch` |
| tests | `tests/dial-catch.sh`, `tests/fetch-transfer.sh`, `tests/reverse-ssh.sh` |
| in this build | yes |

**What it does.** Opens a connection and reports what happened: connect time, TLS, banner, and the first bytes either way.

```
[-rvT] [-k SECRET | --key-file F] [-w SEC] [-x PROXY]

	[--via RELAY[:PORT] [--room TOKEN]]

	[--cert C --tls-key K --cacert CA -n SNI]

	[--ssh SSHD_OPTS... | --fetch | --tcp HOST:PORT | --socks5]

	[HOST[:PORT]] [PROG [ARGS]]
Connect back to a 'catch' listener over TLS and give it a terminal.

Default PROG is an interactive shell. Auth is required: a shared

passphrase (TLS-PSK) or an mTLS client certificate.


-k SECRET	Shared passphrase (also $DIAL_KEY; visible in ps,
prefer --key-file on shared hosts)
--key-file F	Read passphrase from file F (first line)
-i IDENT	PSK identity (default: dial)
-w SEC		Handshake timeout (default 30, 0=none)
-x PROXY	HTTP CONNECT proxy [http://][user:pass@]host:port
(also $HTTPS_PROXY; user:pass sent as Basic auth)
--via RELAY[:P]	Rendezvous via a 'catch --relay' server (no HOST needed;
works through double-NAT/CGNAT; E2E TLS-encrypted)
--room TOKEN	Optional room tag for --via (required in cert mode)
-r		Reconnect if the link drops or isn't up yet
--retry-delay SEC	Seconds between reconnects (default 2)
--max-retries N	Give up after N reconnects (0=forever)
-T		No PTY: pipe PROG's stdio instead
--ssh		Reverse SSH: serve the host's sshd (sshd -i) over
the channel; args after HOST are passed to sshd
(e.g. -h KEY, -a AUTHFILE); sshd reads ~/.ssh
One SSH connection per callback: dial exits when it ends
--fetch		Serve the fetch file protocol instead: the operator
copies files with `catch --fetch` (digests verified)
(-r only retries until the callback is up)
--tcp HOST:PORT	Forward channel directly to TCP HOST:PORT from dial's
network namespace (pair with `catch --forward-port`)
--socks5	Serve a single RFC 1928 SOCKS5 CONNECT proxy session
over the channel (pair with `catch --socks-port`)
-v		Verbose handshake details to stderr
--keepalive SEC	TCP keepalive probe interval (default 30, 0=off)
--cacert CA	Verify operator cert against CA (cert mode, no passphrase)
--cert C --tls-key K	Present a client cert (if catch uses --client-ca)
-n SNI		Operator name to verify in its cert (cert mode)
```

**How it does it.** Reuses the shared connect path with a deadline and reports each phase's duration separately, so a slow DNS answer is distinguishable from a slow handshake.

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (4).

**Why that is useful.** "It does not connect" is a symptom with four possible causes, and phase timings name the guilty one.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md`](../../architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md), [`docs/architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md`](../../architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md), [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/gotchas/ssh-over-a-socketpair-three-ways-the-bridge-bites.md`](../../gotchas/ssh-over-a-socketpair-three-ways-the-bridge-bites.md). Links the same components as `catch`, `dnsq`, `fetch`.

## `dig`

| | |
|---|---|
| source | `src/networking/nslookup.c` |
| ownership | this fork |
| config | `NSLOOKUP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0002-darwin-port.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0124-multi-libc-glibc-musl-caps-and-nslookup.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0126-win32-single-binary-support.patch` |
| in this build | yes |

**What it does.** IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]

```
IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]
Query DNS about HOST
IF_FEATURE_NSLOOKUP_BIG(
)
IF_FEATURE_NSLOOKUP_BIG(
QUERY_TYPE: soa,ns,a,"IF_FEATURE_IPV6("aaaa,")"cname,mx,txt,ptr,srv,any")
```

**How it does it.** The implementation is `src/networking/nslookup.c` (2026 lines); it reaches the operating system through poll(2), getaddrinfo(3), inet_pton(3), clock_gettime(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (7).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/decisions/trace-starts-at-the-server-arg-for-testability.md`](../../decisions/trace-starts-at-the-server-arg-for-testability.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `dnsd`

| | |
|---|---|
| source | `src/networking/dnsd.c` |
| ownership | stock busybox |
| config | `DNSD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Small static DNS server daemon

```
[-dvs] [-c CONFFILE] [-t TTL_SEC] [-p PORT] [-i ADDR]
Small static DNS server daemon


-c FILE	Config file
-t SEC	TTL
-p PORT	Listen on PORT
-i ADDR	Listen on ADDR
-d	Daemonize
-v	Verbose
-s	Send successful replies only. Use this if you want
to use /etc/resolv.conf with two nameserver lines:
nameserver DNSD_SERVER
nameserver NORMAL_DNS_SERVER
```

**How it does it.** The implementation is `src/networking/dnsd.c` (575 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `dnsdomainname`

| | |
|---|---|
| source | `src/networking/hostname.c` |
| ownership | stock busybox |
| config | `HOSTNAME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-applet-sweep.sh`, `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/networking/hostname.c` (197 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `dnsq`

| | |
|---|---|
| source | `src/networking/dnsq.c` |
| ownership | this fork |
| config | `DNSQ` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Look up DNS records and log the answers

```
[-t TYPE] [-s SERVER[:PORT]] [-w SEC] [-r TRIES] [-i ID] [-xTEkDNXW] [-C CIDR] [-H DOH_URL] [-q] [-J] [-S] [-L FILE] NAME...
Look up DNS records and log the answers
-t TYPE		A, AAAA, MX, TXT, SRV, PTR, CNAME, NS, SOA or ANY (default A)
-s SERVER	Server, optionally SERVER:PORT (default: first nameserver
in /etc/resolv.conf, else 127.0.0.1)
-w SEC		Per-try timeout (default 3)
-r N		Tries before giving up (default 2)
-i ID		Pin the query id (0..65535), for reproducible runs
-x		Reverse lookup: treat each NAME as an address
-T		Force TCP transport instead of UDP
-E		Attach EDNS0 OPT record (4096-byte payload + DO bit)
-D		Use DNS-over-TLS (DoT, default port 853)
-H URL		Use DNS-over-HTTPS (DoH RFC 8484 POST)
-k		Skip TLS certificate verification (with -D / -H)
-N		Trace /etc/resolv.conf ndots & search-domain expansion
-X, --axfr	Attempt TCP AXFR zone transfer for each NAME
-C, --ptr-cidr CIDR	Reverse PTR sweep across an IPv4 CIDR
-W, --wildcard	Detect wildcard DNS responses for each NAME
-q		Print only the values, one per line
-J		Log as JSON lines
-L FILE		Append events to FILE instead of stdout
-S		Log through syslog
```

**How it does it.** The implementation is `src/networking/dnsq.c` (1041 lines); it reaches the operating system through poll(2), inet_pton(3).

Shared components: `netlog.h`, `bb_tls.h`, `bb_http.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/proxy-and-sniff-share-one-event-log-format.md`](../../architecture/proxy-and-sniff-share-one-event-log-format.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `curl`, `dial`.

## `ether-wake`

| | |
|---|---|
| source | `src/networking/ether-wake.c` |
| ownership | stock busybox |
| config | `ETHER_WAKE` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Send a magic packet to wake up sleeping machines.

```
[-b] [-i IFACE] [-p aa:bb:cc:dd[:ee:ff]/a.b.c.d] MAC
Send a magic packet to wake up sleeping machines.

MAC must be a station address (00:11:22:33:44:55) or

a hostname with a known 'ethers' entry.


-b		Broadcast the packet
-i IFACE	Interface to use (default eth0)
-p PASSWORD	Append four or six byte PASSWORD to the packet
```

**How it does it.** The implementation is `src/networking/ether-wake.c` (292 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (2).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ethtool`

| | |
|---|---|
| source | `src/networking/ethtool.c` |
| ownership | this fork |
| config | `ETHTOOL` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Inspect network interface link, driver, offloads, and statistics

```
[-ikSJ] IFACE
Inspect network interface link, driver, offloads, and statistics
-i	Show driver information
-k	Show offload / feature flags (rx/tx checksum, tso, gso, gro)
-S	Show NIC / veth statistics (incl. peer_ifindex on Linux)
-J	Emit JSON
```

**How it does it.** The implementation is `src/networking/ethtool.c` (449 lines); it reaches the operating system through ioctl(2), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (2), `__linux__` (3), `__FreeBSD__` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `fakeidentd`

| | |
|---|---|
| source | `src/networking/isrv_identd.c` |
| ownership | this fork |
| config | `FAKEIDENTD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| in this build | yes |

**What it does.** Provide fake ident (auth) service

```
[-fiw] [-b ADDR] [STRING]
Provide fake ident (auth) service


-f	Run in foreground
-i	Inetd mode
-w	Inetd 'wait' mode
-b ADDR	Bind to specified address
STRING	Ident answer string (default: nobody)
```

**How it does it.** The implementation is `src/networking/isrv_identd.c` (171 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `fetch`

| | |
|---|---|
| source | `src/networking/fetch.c` |
| ownership | this fork |
| config | `FETCH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0141-fetch-file-transfer.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0148-wave3-loc-reduction-and-consolidation.patch` |
| tests | `tests/bench-fetch-vs-rsync.sh`, `tests/fetch-openssh-parallel.sh`, `tests/fetch-parallel.sh`, `tests/fetch-scale-proxy.sh`, `tests/fetch-ssh-reliable.sh`, `tests/fetch-transfer.sh` |
| in this build | yes |

**What it does.** A fuller HTTP/FTP/SSH-SFTP client: upload and download, resume, authentication, proxies, and `--format` output.

```
--serve | serve [OPTS] | get|put [OPTS] HOST[:PORT] REMOTE LOCAL
Copy files or large directory trees (1M+ files, 10GB+) with per-block

SHA-256 checks, SQLite WAL resume/delta sync, and HTTP proxy fallback.


Modes:


--serve			Serve v1 protocol on stdin/stdout (dial/sshd)
--serve-v2		Serve v2 protocol on stdin/stdout (parallel SSH)
serve [OPTS]		Dual-protocol v2 + L7 HTTP/1.1 parallel server
get [OPTS] HOST[:P] REMOTE LOCAL	Download file or dir (-r)
put [OPTS] HOST[:P] LOCAL REMOTE	Upload file or dir (-r)
get [OPTS] user@host:/PATH LOCAL	Parallel OpenSSH download
put [OPTS] LOCAL user@host:/PATH	Parallel OpenSSH upload
get|put HOST PORT REMOTE LOCAL		Legacy v1 plain TCP copy
Server options (serve):


-p PORT			Listen port (default 8444; 0 = ephemeral)
-b ADDR			Bind address (default: all interfaces)
-d, --root DIR		Confine server to DIR (default: .)
-r, --read-only		Disable uploads (PREP/PUTB/PUTF/COMMIT/MKDIR)
-k SECRET		Shared TLS-PSK / HMAC key (also $FETCH_KEY)
-G, --gen-key		Generate 192-bit ephemeral key (auto on TTY)
--key-file F		Read passphrase from file F
-f PEM | --cert C --tls-key K [--client-ca CA]	TLS cert / mTLS
-P, --plain		Plain TCP/HTTP without TLS or auth
-N, --nat		Auto-map port on router (NAT-PMP / UPnP IGD)
--via RELAY[:P] [-j N]	Serve N streams outbound via 'catch --relay'
--room TOKEN		Room tag for --via (auto-derived from PSK)
-x PROXY		HTTP CONNECT proxy for --via
-m, --max-conns N	Max concurrent connections (default 64)
-H, --host HOST		Host/IP to advertise in printed command
Client options (get / put):


-j, --jobs N		Parallel streams (default 4, max 64)
-B, --block SIZE	Stripe block size (default 4M, 64K..64M)
-r, --recursive		Recursively transfer directory trees
-R, --resume		Resume & delta-sync (SQLite WAL + HASHB/COPYB)
-S, --state DB		Persistent SQLite WAL journal for delta re-syncs
--rescan		Force full tree rescan after interrupted WAL run
--pipeline N		In-flight pipelined requests per stream (default 16)
--retries N		Per-block retries & auto-reconnect (default 5)
-e SSH_CMD		Custom SSH command for user@host:/path
--ssh-port P		SSH port for user@host:/path
--ssh-key KEY		SSH identity file for user@host:/path
--ssh-remote CMD	Override remote SSH server ('python3' or path)
-z, --zstd		Per-block zstd compression (adaptive bypass)
--zstd-level N		Compression level 1..19 (default 1, implies -z)
--bwlimit RATE		Aggregate rate cap (e.g. 50M, 500K, 1G)
--http			Force L7 HTTP/1.1 transport (reverse proxies/ALBs)
-x PROXY		HTTP proxy (also $HTTPS_PROXY/$HTTP_PROXY/$NO_PROXY;
auto-falls back to L7 HTTP/1.1 if CONNECT blocked)
-k / --key-file / $FETCH_KEY	Shared TLS-PSK / HMAC passphrase
--cacert CA [--cert C --tls-key K] [-n SNI]	TLS cert / mTLS
-P, --plain		Plain TCP/HTTP without TLS or auth
--via RELAY[:P] [--room TOKEN]		Rendezvous via relay
-w SEC			Connect/handshake timeout (default 30)
--progress / -q / -v	Force progress / quiet / verbose
```

**How it does it.** Protocol front ends over the shared connection and TLS paths, with a size limit and a partial-file resume via `Range`.

Shared components: `json_write.h`, `bb_tls.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** Moving artefacts between hosts is routine in triage, and resuming a large transfer is the difference between a retry and a restart.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md`](../../architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md), [`docs/gotchas/ssh-channel-data-is-always-a-string-wb-raw-frames-the-body.md`](../../gotchas/ssh-channel-data-is-always-a-string-wb-raw-frames-the-body.md), [`docs/instructions/running-the-fetch-transfer-suite.md`](../../instructions/running-the-fetch-transfer-suite.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/tls.md`](../../reference/components/tls.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ftpd`

| | |
|---|---|
| source | `src/networking/ftpd.c` |
| ownership | this fork |
| config | `FTPD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh`, `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** IF_NOT_FEATURE_FTPD_AUTHENTICATION(

```
[-wvS]"IF_FEATURE_FTPD_AUTHENTICATION(" [-a USER]")" [-t SEC] [-T SEC] [DIR]
IF_NOT_FEATURE_FTPD_AUTHENTICATION(
Anonymous FTP server. Client access occurs under ftpd's UID.

)
IF_FEATURE_FTPD_AUTHENTICATION(
FTP server. 
)
Chroots to DIR, if this fails (run by non-root), cds to it.

It is an inetd service, inetd.conf line:

	21 stream tcp nowait root ftpd ftpd /files/to/serve

Can be run from tcpsvd:

	tcpsvd -vE 0.0.0.0 21 ftpd /files/to/serve
-w	Allow upload
IF_FEATURE_FTPD_AUTHENTICATION(

-A	No login required, client access occurs under ftpd's UID
```

**How it does it.** The implementation is `src/networking/ftpd.c` (1485 lines); it reaches the operating system through vfork(2), fork(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ftpget`

| | |
|---|---|
| source | `src/networking/ftpgetput.c` |
| ownership | this fork |
| config | `FTPGET` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh`, `tests/cov-networking.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** Download a file via FTP

```
[OPTIONS] HOST [LOCAL_FILE] REMOTE_FILE
Download a file via FTP


-c	Continue previous transfer
-v	Verbose
-u USER	Username
-p PASS	Password
-P PORT
```

**How it does it.** The implementation is `src/networking/ftpgetput.c` (344 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/instructions/script-the-whole-conversation-when-faking-a-server.md`](../../instructions/script-the-whole-conversation-when-faking-a-server.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ftpput`

| | |
|---|---|
| source | `src/networking/ftpgetput.c` |
| ownership | this fork |
| config | `FTPGET` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh`, `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** Upload a file to a FTP server

```
[OPTIONS] HOST [REMOTE_FILE] LOCAL_FILE
Upload a file to a FTP server


-v	Verbose
-u USER	Username
-p PASS	Password
-P PORT
```

**How it does it.** The implementation is `src/networking/ftpgetput.c` (344 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `fwstat`

| | |
|---|---|
| source | `src/networking/fwstat.c` |
| ownership | this fork |
| config | `FWSTAT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Read-only firewall, IPVS, and eBPF/XDP dataplane inspector

```
[-J] [-t SEC] [-f FILE] [all|iptables|nft|ipvs|bpf|pf]
Read-only firewall, IPVS, and eBPF/XDP dataplane inspector
all		Inspect all available subsystems (default)
iptables	Dump IPv4/IPv6 iptables tables, chains & rule counters (Linux)
nft		Dump nftables tables & chains via netlink (Linux)
ipvs		Dump IPVS virtual services & backends (Linux)
bpf		List loaded eBPF programs & XDP interface attachments (Linux)
pf		Show BSD/macOS PF packet filter status
-t SEC	Snapshot counters, sleep SEC, print only incremented entries
-f FILE	Read an IPVS (/proc/net/ip_vs) or iptables-save fixture
-J		Emit JSON lines
```

**How it does it.** The implementation is `src/networking/fwstat.c` (618 lines); it reaches the operating system through ioctl(2), /proc, libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (3), `__APPLE__/darwin` (2), `__FreeBSD__` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `grpc`

| | |
|---|---|
| source | `src/networking/grpc.c` |
| ownership | this fork |
| config | `GRPC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Schema-less HTTP/2 gRPC & protobuf wire client

```
[OPTIONS] TARGET /pkg.Service/Method
Schema-less HTTP/2 gRPC & protobuf wire client


--unix-socket PATH	Connect via Unix-domain socket (e.g. containerd.sock)
--tls			Use HTTPS (default cleartext h2c)
-k, --insecure		Skip TLS certificate verification
--ca FILE		CA bundle PEM
--cert C --key K	mTLS client certificate and key
-H 'K: V'		Add metadata header (repeatable)
-f N:str=VAL|N:varint=V	Append protobuf wire field to request
--hex HEX		Raw protobuf request bytes as hex
--decode-hex HEX	Offline decode a hex protobuf blob and exit
-J			Emit JSON
```

**How it does it.** The implementation is `src/networking/grpc.c` (333 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`, `bb_http.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `host`

| | |
|---|---|
| source | `src/networking/nslookup.c` |
| ownership | this fork |
| config | `NSLOOKUP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0002-darwin-port.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0124-multi-libc-glibc-musl-caps-and-nslookup.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0126-win32-single-binary-support.patch` |
| in this build | yes |

**What it does.** IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]

```
IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]
Query DNS about HOST
IF_FEATURE_NSLOOKUP_BIG(
)
IF_FEATURE_NSLOOKUP_BIG(
QUERY_TYPE: soa,ns,a,"IF_FEATURE_IPV6("aaaa,")"cname,mx,txt,ptr,srv,any")
```

**How it does it.** The implementation is `src/networking/nslookup.c` (2026 lines); it reaches the operating system through poll(2), getaddrinfo(3), inet_pton(3), clock_gettime(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (7).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/instructions/redteam-rule-packs-formats-and-scope.md`](../../instructions/redteam-rule-packs-formats-and-scope.md), [`docs/instructions/tree-modes-services-jails-cgroups-containers-net-groups.md`](../../instructions/tree-modes-services-jails-cgroups-containers-net-groups.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `hostname`

| | |
|---|---|
| source | `src/networking/hostname.c` |
| ownership | stock busybox |
| config | `HOSTNAME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** Show or set hostname or DNS domain name

```
[-sidf] [HOSTNAME | -F FILE]
Show or set hostname or DNS domain name


-s	Short
-i	Addresses for the hostname
-d	DNS domain name
-f	Fully qualified domain name
-F FILE	Use FILE's content as hostname
```

**How it does it.** The implementation is `src/networking/hostname.c` (197 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md`](../../gotchas/option-surface-converged-the-linux-probe-dump-stops-before.md), [`docs/instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md`](../../instructions/applet-behavior-250-sh-250-checks-for-the-under-tested-applets.md), [`docs/instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md`](../../instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `http`

| | |
|---|---|
| source | `src/networking/http.c` |
| ownership | this fork |
| config | `HTTP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0039-tier3-coding-agent-applets.patch`, `0044-tier-c-yaml-gron-tls-cert-xml-fswatch-codestat-procinfo.patch`, `0078-curl-and-duckdb-applets.patch`, `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0085-http-tls-error-codes-git-ca-and-tar-symlink-replace.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0144-networking-throughput-and-body-integrity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch` |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-net-curl-http.sh`, `tests/cov-net-git-http.sh`, `tests/cov-networking.sh`, `tests/cov-tls.sh` |
| in this build | yes |

**What it does.** A raw HTTP request tool: method, URL, headers, body, and the full response with the status, headers and body separated.

```
[-X METHOD] [-H 'K: V']... [-d DATA | --data-file FILE] [-Lif] [-T SECS] [-B N] [-o FILE] [-F FMT] URL
Send an HTTP/HTTPS request with bounded output
-X, --method METHOD	HTTP method (default GET, or POST with -d)
-H, --header 'K: V'	Add request header (repeatable)
-d, --data STR		Request body string
--data-file FILE	Read request body from FILE ('-' for stdin)
-L, --location		Follow redirects (up to 10)
-i, --include		Include response headers in text output
-f, --fail		Exit 1 on HTTP status >= 400
-T, --timeout SECS	Overall deadline (default 30)
-B, --max-bytes N	Max body bytes printed (default 65536)
-o, --output FILE	Write full response body to FILE
-k, --insecure		Skip TLS certificate verification
--ca-bundle FILE	CA certificate bundle PEM for HTTPS verification
-F, --format FMT	text (default) or json
Exit: 0 ok, 1 error/HTTP>=400 with -f, 2 usage, 3 timeout
```

**How it does it.** Builds the request from the arguments (never from a template fetched elsewhere), sends it over the shared connection, and reads the response with `Content-Length`/chunked framing.

Shared components: `json_write.h`, `bb_tls.h`, `bb_http.h`. Platform conditionals: `_WIN32` (6), `__linux__` (1). JSON it emits declares schema 1.

**Why that is useful.** Making one request and seeing exactly what came back is the most common network diagnostic, and it needs to show the framing, not a decoded guess.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md`](../../gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md), [`docs/gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md`](../../gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/tls.md`](../../reference/components/tls.md). Links the same components as `catch`, `conntrack`, `curl`.

## `httpd`

| | |
|---|---|
| source | `src/networking/httpd.c` |
| ownership | this fork |
| config | `HTTPD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0127-win32-feature-parity-and-native-backends.patch`, `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch`, `0152-httpd-head-grep-fifo-and-plan-liveness.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-tls-net.sh`, `tests/tier3-coding-applets.sh` |
| in this build | yes |

**What it does.** A small static HTTP server: `-p PORT`, `-h DIR`, index files, directory listing, ranges, ETag/Last-Modified, and `-f` for a CGI-style handler.

```
[-ifv[v]]
 [-c CONFFILE]
 [-p [IP:]PORT]
 [-M MAXCONN]
IF_FEATURE_HTTPD_CGI(" [-K KILLSEC]")
IF_FEATURE_HTTPD_SETUID(" [-u USER[:GRP]]")
IF_FEATURE_HTTPD_BASIC_AUTH(" [-r REALM]")
 [-h HOME]

or httpd -d/-e" IF_FEATURE_HTTPD_AUTH_MD5("/-m") " STRING
Listen for incoming HTTP requests


-i		Inetd mode
-f		Run in foreground
-v[v]		Verbose
-p [IP:]PORT	Bind to IP:PORT (default *:"STR(CONFIG_FEATURE_HTTPD_PORT_DEFAULT)")
-M NUM		Pause if NUM connections are open (default 256)
IF_FEATURE_HTTPD_CGI(

-K NUM		Kill CGIs after NUM seconds")
IF_FEATURE_HTTPD_SETUID(

-u USER[:GRP]	Set uid/gid after binding to port")
IF_FEATURE_HTTPD_BASIC_AUTH(

-r REALM	Authentication Realm for Basic Authentication")

-h HOME		Home directory (default .)
-c FILE		Configuration file (default {/etc,HOME}/httpd.conf)
IF_FEATURE_HTTPD_AUTH_MD5(

-m STRING	MD5 crypt STRING")

-e STRING	HTML encode STRING
-d STRING	URL decode STRING
```

**How it does it.** Accepts on a poll loop, parses the request line and headers with a bounded reader, and streams the file with `sendfile` (or a copy) honouring `Range`; `HEAD` is answered with headers only.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (4), `__FreeBSD__` (1).

**Why that is useful.** A file server is the shortest way to move an artefact to another machine, and it must be correct about HEAD and ranges or a client will silently get the wrong bytes.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/gotchas/httpd-answered-head-with-a-body.md`](../../gotchas/httpd-answered-head-with-a-body.md), [`docs/instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md`](../../instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md), [`docs/instructions/running-all-80-suites-needs-two-calling-conventions-and-three.md`](../../instructions/running-all-80-suites-needs-two-calling-conventions-and-three.md), [`docs/instructions/test-concurrent-port-forwarding-against-a-concurrent-backend.md`](../../instructions/test-concurrent-port-forwarding-against-a-concurrent-backend.md).

## `ifconfig`

| | |
|---|---|
| source | `src/networking/ifconfig.c` |
| ownership | this fork |
| config | `IFCONFIG` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-sweep.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_IFCONFIG_STATUS("[-a]") " [IFACE] [ADDRESS]

```
IF_FEATURE_IFCONFIG_STATUS("[-a]") " [IFACE] [ADDRESS]
Configure a network interface



IF_FEATURE_IPV6(
	[add ADDRESS[/PREFIXLEN]]
)
IF_FEATURE_IPV6(
	[del ADDRESS[/PREFIXLEN]]
)
	[[-]broadcast [ADDRESS]] [[-]pointopoint [ADDRESS]]

	[netmask ADDRESS] [dstaddr ADDRESS]

IF_FEATURE_IFCONFIG_SLIP(
	[outfill NN] [keepalive NN]
)
	" IF_FEATURE_IFCONFIG_HW("[hw ether" IF_FEATURE_HWIB("|infiniband")" ADDRESS] ") "[metric NN] [mtu NN]

	[[-]trailers] [[-]arp] [[-]allmulti]

	[multicast] [[-]promisc] [txqueuelen NN] [[-]dynamic]

IF_FEATURE_IFCONFIG_MEMSTART_IOADDR_IRQ(
	[mem_start NN] [io_addr NN] [irq NN]
)
	[up|down] ...
```

**How it does it.** The implementation is `src/networking/ifconfig.c` (962 lines); it reaches the operating system through ioctl(2), inet_pton(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (24), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md).

## `ifdown`

| | |
|---|---|
| source | `src/networking/ifupdown.c` |
| ownership | stock busybox |
| config | `IFUP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_IFUPDOWN_MAPPING(

```
[-n"IF_FEATURE_IFUPDOWN_MAPPING("m")"vf] [-i FILE] -a | IFACE...
	-a	Deconfigure all interfaces
-i FILE	Use FILE instead of /etc/network/interfaces
-n	Dry run
IF_FEATURE_IFUPDOWN_MAPPING(

(note: doesn't disable mappings)
-m	Don't run any mappings
)

-v	Print out what would happen before doing it
-f	Force
```

**How it does it.** The implementation is `src/networking/ifupdown.c` (1539 lines); it reaches the operating system through vfork(2), fork(2), exec(2), readdir(3), waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ifenslave`

| | |
|---|---|
| source | `src/networking/ifenslave.c` |
| ownership | stock busybox |
| config | `IFENSLAVE` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Configure network interfaces for parallel routing

```
[-cdf] MASTER_IFACE SLAVE_IFACE...
Configure network interfaces for parallel routing


-c	Change active slave
-d	Remove slave interface from bonding device
-f	Force, even if interface is not Ethernet
```

**How it does it.** The implementation is `src/networking/ifenslave.c` (623 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md`](../../discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ifplugd`

| | |
|---|---|
| source | `src/networking/ifplugd.c` |
| ownership | stock busybox |
| config | `IFPLUGD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Network interface plug detection daemon

```
[OPTIONS]
Network interface plug detection daemon


-n		Run in foreground
-s		Don't log to syslog
-i IFACE	Interface
-f/-F		Treat link detection error as link down/link up
(otherwise exit on error)
-a		Don't up interface at each link probe
-M		Monitor creation/destruction of interface
(otherwise it must exist)
-A		Don't up newly appeared interface
-r PROG		Script to run
-x ARG		Extra argument for script
-I		Don't exit on nonzero exit code from script
-p		Don't run "up" script on startup
-q		Don't run "down" script on exit
-l		Always run script on startup
-t SECS		Poll time in seconds
-u SECS		Delay before running script after link up
-d SECS		Delay after link down
-m MODE		API mode (mii, priv, ethtool, wlan, iff, auto)
-k		Kill running daemon
```

**How it does it.** The implementation is `src/networking/ifplugd.c` (768 lines); it reaches the operating system through poll(2), ioctl(2), kill(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ifup`

| | |
|---|---|
| source | `src/networking/ifupdown.c` |
| ownership | stock busybox |
| config | `IFUP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_IFUPDOWN_MAPPING(

```
[-n"IF_FEATURE_IFUPDOWN_MAPPING("m")"vf] [-i FILE] -a | IFACE...
	-a	Configure all interfaces
-i FILE	Use FILE instead of /etc/network/interfaces
-n	Dry run
IF_FEATURE_IFUPDOWN_MAPPING(

(note: doesn't disable mappings)
-m	Don't run any mappings
)

-v	Print out what would happen before doing it
-f	Force
```

**How it does it.** The implementation is `src/networking/ifupdown.c` (1539 lines); it reaches the operating system through vfork(2), fork(2), exec(2), readdir(3), waitpid(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`, `2`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `imds`

| | |
|---|---|
| source | `src/networking/imds.c` |
| ownership | this fork |
| config | `IMDS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Audit cloud metadata reachability and IMDSv1 vs IMDSv2 enforcement

```
[--provider auto|aws|gcp|azure] [--url BASE_URL] [-t MS] [-J]
Audit cloud metadata reachability and IMDSv1 vs IMDSv2 enforcement


--provider P	auto (default), aws, gcp, or azure
--url BASE_URL	Override metadata base URL (default http://169.254.169.254)
-t MS		Connect/request timeout in ms (default 1500)
-J		Emit JSON report
```

**How it does it.** The implementation is `src/networking/imds.c` (117 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`, `bb_http.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `inetd`

| | |
|---|---|
| source | `src/networking/inetd.c` |
| ownership | this fork |
| config | `INETD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh` |
| in this build | yes |

**What it does.** Listen for network connections and launch programs

```
[-fe] [-q N] [-R N] [CONFFILE]
Listen for network connections and launch programs


-f	Run in foreground
-e	Log to stderr
-q N	Socket listen queue (default 128)
-R N	Pause services after N connects/min
(default 0 - disabled)
Default CONFFILE is /etc/inetd.conf
```

**How it does it.** The implementation is `src/networking/inetd.c` (1854 lines); it reaches the operating system through vfork(2), fork(2), select(2), waitpid(2), sigaction(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/agent-features-section-14-further-developments.md`](../../architecture/agent-features-section-14-further-developments.md), [`docs/decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md`](../../decisions/dogfooding-priorities-read-only-applets-before-any-sandbox.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/gotchas/darwin-needs-reuseport-on-both-sockets-for-a-udp-double-bind.md`](../../gotchas/darwin-needs-reuseport-on-both-sockets-for-a-udp-double-bind.md), [`docs/instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md`](../../instructions/measure-one-coverage-suite-in-seconds-with-a-private-profraw-dir.md).

## `ip`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-sweep.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** OPTIONS := -f[amily] inet|inet6|link | -o[neline] | -s[tats] | -d[etails] | -j[son] | -n NETNS

```
[OPTIONS] address|route|link|tunnel|neigh|rule|netns|xfrm|monitor [ARGS]
OPTIONS := -f[amily] inet|inet6|link | -o[neline] | -s[tats] | -d[etails] | -j[son] | -n NETNS



ip addr add|del IFADDR dev IFACE | show|flush [dev IFACE] [to PREFIX]

ip route list|flush|get|add|del|change|append|replace|test ROUTE

ip link set IFACE [up|down] [arp on|off] [multicast on|off]

	[promisc on|off] [mtu NUM] [name NAME] [qlen NUM] [address MAC]

	[master IFACE | nomaster] [netns PID] [type TYPE ARGS]

ip tunnel add|change|del|show [NAME]

	[mode ipip|gre|sit] [remote ADDR] [local ADDR] [ttl TTL]

ip neigh show|flush [to PREFIX] [dev DEV] [nud STATE]

ip rule list|add|del SELECTOR ACTION

ip netns list|identify [PID]|exec NAME CMD...

ip xfrm state|policy [show]

ip monitor [all|link|address|route|neigh] [count N] [timeout SEC]
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md`](../../architecture/what-still-differs-between-the-linux-and-darwin-builds-measured.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ipaddr`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | no |

**What it does.** add|del IFADDR dev IFACE | show|flush [dev IFACE] [to PREFIX]

```
add|del IFADDR dev IFACE | show|flush [dev IFACE] [to PREFIX]
ipaddr add|change|replace|delete dev IFACE [CONFFLAG-LIST] IFADDR

	IFADDR := PREFIX | ADDR peer PREFIX [broadcast ADDR|+|-]

		[anycast ADDR] [label STRING] [scope SCOPE]

	PREFIX := ADDR[/MASK]

	SCOPE := [host|link|global|NUMBER]

	CONFFLAG-LIST := [CONFFLAG-LIST] CONFFLAG

	CONFFLAG := [noprefixroute]

ipaddr show|flush [dev IFACE] [scope SCOPE] [to PREFIX] [label PATTERN]
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md`](../../gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md), [`docs/instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md`](../../instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ipcalc`

| | |
|---|---|
| source | `src/networking/ipcalc.c` |
| ownership | stock busybox |
| config | `IPCALC` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-networking.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_IPCALC_FANCY("[/PREFIX]") " [NETMASK]

```
[-bnm"IF_FEATURE_IPCALC_FANCY("phs")"] ADDRESS
IF_FEATURE_IPCALC_FANCY("[/PREFIX]") " [NETMASK]
Calculate and display network settings from IP address


-b	Broadcast address
-n	Network address
-m	Default netmask for IP
IF_FEATURE_IPCALC_FANCY(

-p	Prefix for IP/NETMASK
-h	Resolved host name
-s	No error messages
)
```

**How it does it.** The implementation is `src/networking/ipcalc.c` (211 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `iperf`

| | |
|---|---|
| source | `src/networking/iperf.c` |
| ownership | this fork |
| config | `IPERF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Measure TCP or UDP throughput between two machines

```
[-s | -c HOST] [-p PORT] [-t SEC] [-n BYTES] [-l BLK] [-u] [-b RATE]
Measure TCP or UDP throughput between two machines
-s	Server mode
-c HOST	Client mode: push data at HOST
-p PORT	Port (default 5001)
-t SEC	Seconds to run (client default 10; server 0 = until killed)
-n BYTES	Bytes to send instead of a time budget (client)
-l BLK	Block size (default 128K TCP, 1400 UDP)
-u	UDP with sequence numbers (default TCP)
-b RATE	Bitrate for -u (default 1M, K/M/G suffixes)
```

**How it does it.** The implementation is `src/networking/iperf.c` (359 lines); it reaches the operating system through poll(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `iplink`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | no |

**What it does.** /*Usage:iplink*/"set IFACE [up|down] [arp on|off] [multicast on|off]

```
/*Usage:iplink*/"set IFACE [up|down] [arp on|off] [multicast on|off]

	[promisc on|off] [mtu NUM] [name NAME] [qlen NUM] [address MAC]

	[master IFACE | nomaster] [netns PID]"IF_FEATURE_IP_LINK_CAN(" [type TYPE ARGS]")


iplink add [link IFACE] IFACE [address MAC] type TYPE [ARGS]

iplink delete IFACE type TYPE [ARGS]

	TYPE ARGS := vlan VLANARGS | vrf table NUM"IF_FEATURE_IP_LINK_CAN(" | can CANARGS")
	VLANARGS := id VLANID [protocol 802.1q|802.1ad] [reorder_hdr on|off]

		[gvrp on|off] [mvrp on|off] [loose_binding on|off]

IF_FEATURE_IP_LINK_CAN(
	CANARGS := [bitrate BITRATE [sample-point SAMPLE-POINT]] |

		[tq TQ prop-seg PROP_SEG phase-seg1 PHASE-SEG1

		phase-seg2 PHASE-SEG2 [sjw SJW]]

		[dbitrate BITRATE [dsample-point SAMPLE-POINT]] |

		[dtq TQ dprop-seg PROP_SEG dphase-seg1 PHASE-SEG1

		dphase-seg2 PHASE-SEG2 [dsjw SJW]]

		[loopback on|off] [listen-only on|off] [triple-sampling on|off]

		[one-shot on|off] [berr-reporting on|off]

		[fd on|off] [fd-non-iso on|off] [presume-ack on|off]

		[restart-ms TIME-MS] [restart]

		[termination 0..65535]

)
iplink show [IFACE]
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md`](../../gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md), [`docs/instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md`](../../instructions/parity-pass-four-clock-unified-diagnostics-and-usage-texts.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ipneigh`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | no |

**What it does.** show|flush [to PREFIX] [dev DEV] [nud STATE]

```
show|flush [to PREFIX] [dev DEV] [nud STATE]

#if ENABLE_FEATURE_IP_ADDRESS || ENABLE_FEATURE_IP_ROUTE
# define IP_BAR_LINK   "|
#else
# define IP_BAR_LINK   "
#endif
#if ENABLE_FEATURE_IP_ADDRESS || ENABLE_FEATURE_IP_ROUTE || ENABLE_FEATURE_IP_LINK
# define IP_BAR_TUNNEL "|
#else
# define IP_BAR_TUNNEL "
#endif
#if ENABLE_FEATURE_IP_ADDRESS || ENABLE_FEATURE_IP_ROUTE || ENABLE_FEATURE_IP_LINK || ENABLE_FEATURE_IP_TUNNEL
# define IP_BAR_NEIGH  "|
#else
# define IP_BAR_NEIGH  "
#endif
#if ENABLE_FEATURE_IP_ADDRESS || ENABLE_FEATURE_IP_ROUTE || ENABLE_FEATURE_IP_LINK || ENABLE_FEATURE_IP_TUNNEL || ENABLE_FEATURE_IP_NEIGH
# define IP_BAR_RULE   "|
#else
# define IP_BAR_RULE   "
#endif
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `iproute`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | no |

**What it does.** list|flush|add|del|change|append|replace|test ROUTE

```
list|flush|add|del|change|append|replace|test ROUTE
iproute list|flush SELECTOR

	SELECTOR := [root PREFIX] [match PREFIX] [proto RTPROTO]

	PREFIX := default|ADDR[/MASK]

iproute get ADDR [from ADDR iif IFACE]

	[oif IFACE] [tos TOS]

iproute add|del|change|append|replace|test ROUTE

	ROUTE := NODE_SPEC [INFO_SPEC]

	NODE_SPEC := PREFIX"IF_FEATURE_IP_RULE(" [table TABLE_ID]")" [proto RTPROTO] [scope SCOPE] [metric METRIC]

	INFO_SPEC := NH OPTIONS

	NH := [via [inet|inet6] ADDR] [dev IFACE] [src ADDR] [onlink]

	OPTIONS := [mtu [lock] NUM] [advmss [lock] NUM]
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md`](../../gotchas/porting-ip-to-darwin-needs-a-kbuild-gate-not-just-an-ifdef.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `iprule`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | no |

**What it does.** SELECTOR := [from PREFIX] [to PREFIX] [tos TOS] [fwmark FWMARK[/MASK]]

```
[list] | add|del SELECTOR ACTION
	SELECTOR := [from PREFIX] [to PREFIX] [tos TOS] [fwmark FWMARK[/MASK]]

			[dev IFACE] [pref NUMBER]

	ACTION := [table TABLE_ID] [nat ADDR]

			[prohibit|reject|unreachable]

			[realms [SRCREALM/]DSTREALM]

	TABLE_ID := [local|main|default|NUMBER]
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `iptunnel`

| | |
|---|---|
| source | `src/networking/ip.c` |
| ownership | this fork |
| config | `IP_BUILD_NETLINK` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0021-platform-parity-arch-pgrep-fdisk-usage.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0138-four-platform-test-parity.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | no |

**What it does.** add|change|del|show [NAME]

```
add|change|del|show [NAME]

	[mode ipip|gre|sit] [remote ADDR] [local ADDR] [ttl TTL]
iptunnel add|change|del|show [NAME]

	[mode ipip|gre|sit] [remote ADDR] [local ADDR]

	[[i|o]seq] [[i|o]key KEY] [[i|o]csum]

	[ttl TTL] [tos TOS] [[no]pmtudisc] [dev PHYS_DEV]
```

**How it does it.** The implementation is `src/networking/ip.c` (1953 lines); it reaches the operating system through exec(2), poll(2), ioctl(2), inet_pton(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (98), `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `k8sprobe`

| | |
|---|---|
| source | `src/networking/k8sprobe.c` |
| ownership | this fork |
| config | `K8SPROBE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Audit Kubernetes ServiceAccount token, RBAC rules & kubelet posture

```
[--sa-dir DIR] [--api URL] [--kubelet URL] [--ca FILE] [-k] [-J]
Audit Kubernetes ServiceAccount token, RBAC rules & kubelet posture


--sa-dir DIR	ServiceAccount dir (default /var/run/secrets/kubernetes.io/serviceaccount)
--api URL	API server base URL (default https://$KUBERNETES_SERVICE_HOST:$PORT)
--kubelet URL	Check kubelet auth posture (e.g. https://node:10250)
--ca FILE	Override CA certificate file
-k		Skip TLS verification
-J		Emit JSON report
```

**How it does it.** The implementation is `src/networking/k8sprobe.c` (213 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`, `bb_http.h`. No platform conditional: the same code runs on every target. JSON it emits declares schema 1.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `mdns`

| | |
|---|---|
| source | `src/networking/mdns.c` |
| ownership | this fork |
| config | `MDNS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Ask an mDNS question, print the answers

```
[-t TYPE] [-w SEC] [-u HOST[:PORT]] [-6] [-I IFACE] [NAME]
Ask an mDNS question, print the answers
-t TYPE	PTR (default), SRV, TXT, A, AAAA, CNAME or ANY
-w SEC	How long to wait for answers (default 2)
-u HOST[:PORT]	Ask this responder directly instead of multicasting
-6	Use IPv6 multicast (ff02::fb; needs -I IFACE)
-I IFACE	Interface for -6 multicast
NAME	Question name (default _services._dns-sd._udp.local)
```

**How it does it.** The implementation is `src/networking/mdns.c` (439 lines); it reaches the operating system through poll(2), inet_pton(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/gotchas/a-name-decoder-stops-counting-at-the-pointer.md`](../../gotchas/a-name-decoder-stops-counting-at-the-pointer.md), [`docs/gotchas/reuseport-on-5353-shares-the-port-with-mdnsresponder.md`](../../gotchas/reuseport-on-5353-shares-the-port-with-mdnsresponder.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `nameif`

| | |
|---|---|
| source | `src/networking/nameif.c` |
| ownership | stock busybox |
| config | `NAMEIF` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_NOT_FEATURE_NAMEIF_EXTENDED(

```
IF_NOT_FEATURE_NAMEIF_EXTENDED(
[-s] [-c FILE] [IFNAME HWADDR]...
)
IF_FEATURE_NAMEIF_EXTENDED(
[-s] [-c FILE] [IFNAME SELECTOR]...
)


Rename network interface while it in the down state.
IF_NOT_FEATURE_NAMEIF_EXTENDED(

The device with address HWADDR is renamed to IFNAME.
)
IF_FEATURE_NAMEIF_EXTENDED(

The device matched by SELECTOR is renamed to IFNAME.
SELECTOR can be a combination of:
driver=STRING
bus=STRING
phy_address=NUM
[mac=]XX:XX:XX:XX:XX:XX
)



-c FILE	Configuration file (default: /etc/mactab)
-s	Log to syslog
```

**How it does it.** The implementation is `src/networking/nameif.c` (329 lines); it reaches the operating system through ioctl(2), /proc.

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `nbd-client`

| | |
|---|---|
| source | `src/networking/nbd-client.c` |
| ownership | stock busybox |
| config | `NBDCLIENT` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** { [-b BLKSIZE] [-N NAME] [-t SEC] [-p] HOST [PORT] | -d } BLOCKDEV

```
{ [-b BLKSIZE] [-N NAME] [-t SEC] [-p] HOST [PORT] | -d } BLOCKDEV
Connect to HOST and provide network block device on BLOCKDEV
```

**How it does it.** The implementation is `src/networking/nbd-client.c` (302 lines); it reaches the operating system through fork(2), ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `nc`

| | |
|---|---|
| source | `src/networking/nc.c` |
| ownership | this fork |
| config | `NC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-net-servers.sh`, `tests/cov-net-telnetd-inetd.sh`, `tests/cov-networking.sh`, `tests/cov-sweep.sh`, `tests/cov-tls-net.sh`, `tests/fetch-transfer.sh`, `tests/net-tools.sh` |
| in this build | yes |

**What it does.** `nc`/`netcat`: TCP and UNIX-socket connect and listen, with `-l`, `-p`, `-U`, `-w`, and stdin/stdout plumbing.

```
IF_NC_EXTRA("[-iN] [-wN] ")IF_NC_SERVER("[-l] [-p PORT] ")
["IF_NC_EXTRA("-f FILE|")"IPADDR PORT]"IF_NC_EXEC(" [-e PROG]")


Open a pipe to IP:PORT" IF_NC_EXTRA(" or FILE")
NC_OPTIONS_STR
IF_NC_SERVER(

-l	Listen mode, for inbound connects
IF_NC_EXEC(

(use -ll with -e for persistent server)
)

-p PORT	Local port
)
IF_NC_EXTRA(

-w SEC	Connect timeout
-i SEC	Delay interval for lines sent
-f FILE	Use file (ala /dev/ttyS0) instead of network
)
IF_NC_EXEC(

-e PROG	Run PROG after connect
)
```

**How it does it.** Non-blocking `connect` with a poll deadline, then a bidirectional copy loop; listen mode accepts once (or in a loop) and hands the socket to the same copy path.

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** It is the universal adapter between a socket and a pipe, and every test that needs a listener uses it.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/README.md`](../../README.md), [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/gotchas/a-struct-assignment-copies-the-destinations-size.md`](../../gotchas/a-struct-assignment-copies-the-destinations-size.md), [`docs/gotchas/docker-ps-hanging-means-the-daemon-is-wedged-not-your-container.md`](../../gotchas/docker-ps-hanging-means-the-daemon-is-wedged-not-your-container.md), [`docs/gotchas/seatbelt-filter-applies-to-every-op-on-the-line.md`](../../gotchas/seatbelt-filter-applies-to-every-op-on-the-line.md), [`docs/gotchas/ssh-over-a-socketpair-three-ways-the-bridge-bites.md`](../../gotchas/ssh-over-a-socketpair-three-ways-the-bridge-bites.md). Links the same components as `catch`, `dial`, `dnsq`.

## `ndp`

| | |
|---|---|
| source | `src/networking/ndp.c` |
| ownership | this fork |
| config | `NDP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Resolve an IPv6 neighbor's MAC address

```
[-c COUNT] [-w SEC] [-i MSEC] -I IFACE HOST
Resolve an IPv6 neighbor's MAC address
-I IFACE	Interface to probe on (required)
-c COUNT	Stop after COUNT replies (default 1; 0 = all that fit)
-w SEC		Overall time bound (default 5)
-i MSEC	Delay between solicitations (default 1000)
```

**How it does it.** The implementation is `src/networking/ndp.c` (191 lines); it reaches the operating system through poll(2), inet_pton(3).

Shared components: only `libbb.h`. Platform conditionals: `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `netcat`

| | |
|---|---|
| source | `src/networking/nc.c` |
| ownership | this fork |
| config | `NC` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| in this build | no |

**What it does.** IF_NC_EXTRA("[-iN] [-wN] ")IF_NC_SERVER("[-l] [-p PORT] ")

```
IF_NC_EXTRA("[-iN] [-wN] ")IF_NC_SERVER("[-l] [-p PORT] ")
["IF_NC_EXTRA("-f FILE|")"IPADDR PORT]"IF_NC_EXEC(" [-e PROG]")


Open a pipe to IP:PORT" IF_NC_EXTRA(" or FILE")
NC_OPTIONS_STR
IF_NC_SERVER(

-l	Listen mode, for inbound connects
IF_NC_EXEC(

(use -ll with -e for persistent server)
)

-p PORT	Local port
)
IF_NC_EXTRA(

-w SEC	Connect timeout
-i SEC	Delay interval for lines sent
-f FILE	Use file (ala /dev/ttyS0) instead of network
)
IF_NC_EXEC(

-e PROG	Run PROG after connect
)
```

**How it does it.** The implementation is `src/networking/nc.c` (322 lines); it reaches the operating system through vfork(2), fork(2), poll(2), waitpid(2).

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `dial`, `dnsq`.

## `netmap`

| | |
|---|---|
| source | `src/networking/netmap.c` |
| ownership | this fork |
| config | `NETMAP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Map network interfaces, peers, bridges, overlays, and container namespaces

```
[-J]
Map network interfaces, peers, bridges, overlays, and container namespaces
-J	Emit JSON
```

**How it does it.** The implementation is `src/networking/netmap.c` (374 lines); it reaches the operating system through /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (6).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `netstat`

| | |
|---|---|
| source | `src/networking/netstat.c` |
| ownership | this fork |
| config | `NETSTAT` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| fork patches | `0129-win32-hush-subshell-netstat-ip-lsblk-mount-lsof-iostat-box-cpu.patch`, `0176-global-rgb-truecolor-all-tools.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** Lists sockets and their owning processes, with TCP/UDP/UNIX tables and numeric output.

```
[-"IF_ROUTE("r")"al] [-tuwx] [-en"IF_FEATURE_NETSTAT_WIDE("W")IF_FEATURE_NETSTAT_PRG("p")"]
Display networking information

IF_ROUTE(

-r	Routing table
)

-a	All sockets
-l	Listening sockets
Else: connected sockets
-t	TCP sockets
-u	UDP sockets
-w	Raw sockets
-x	Unix sockets
Else: all socket types
-e	Other/more information
-n	Don't resolve names
IF_FEATURE_NETSTAT_WIDE(

-W	Wide display
)
IF_FEATURE_NETSTAT_PRG(

-p	Show PID/program name for sockets
)
```

**How it does it.** Reads the kernel's socket tables and joins them to the process table by inode, so no `lsof` is required.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** The same information as `lsof -i` without the dependency, and with the numeric form scripts need.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/ifconfig-and-route-on-darwin-getifaddrs-and-net-rt-dump.md`](../../discoveries/ifconfig-and-route-on-darwin-getifaddrs-and-net-rt-dump.md), [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md`](../../discoveries/six-darwin-applets-are-compiled-in-but-can-never-work-they-read.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md`](../../instructions/two-probe-exit-status-sweep-finds-the-rc-lies.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `nslookup`

| | |
|---|---|
| source | `src/networking/nslookup.c` |
| ownership | this fork |
| config | `NSLOOKUP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0002-darwin-port.patch`, `0050-darwin-lazy-dlopen-and-run-latency.patch`, `0124-multi-libc-glibc-musl-caps-and-nslookup.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0126-win32-single-binary-support.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-sweep.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** `nslookup`/`dig`/`host`: DNS queries for any record type, against a chosen server, with the full answer section.

```
IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER]
Query DNS about HOST
IF_FEATURE_NSLOOKUP_BIG(
)
IF_FEATURE_NSLOOKUP_BIG(
QUERY_TYPE: soa,ns,a,"IF_FEATURE_IPV6("aaaa,")"cname,mx,txt,ptr,srv,any")
```

**How it does it.** Builds the DNS message itself and parses the response including the authority and additional sections, so CNAME chains and TTLs are visible.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__APPLE__/darwin` (7).

**Why that is useful.** DNS is the first thing to check when "the network is down", and the answer needs TTLs and the chain, not just an address.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/static-macos-binaries-are-impossible-no-static-libc-exists-only.md`](../../discoveries/static-macos-binaries-are-impossible-no-static-libc-exists-only.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/instructions/darwin-lazy-dlopen-of-iokit-needs-cfstr-gone-and-string-literal.md`](../../instructions/darwin-lazy-dlopen-of-iokit-needs-cfstr-gone-and-string-literal.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `nstat`

| | |
|---|---|
| source | `src/networking/nstat.c` |
| ownership | this fork |
| config | `NSTAT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** Inspect kernel network SNMP/drop counters and deltas

```
[-azJ] [-t SEC] [-f PROC_NET_DIR] [-m PATTERN] [-c CMD [ARGS...]]
Inspect kernel network SNMP/drop counters and deltas
-a		Absolute values (default when no -t/-c)
-z		Include zero-valued counters
-t SEC	Measure counter delta over SEC seconds
-c		Run remaining args as a command and print non-zero deltas
-m SUB	Filter counters whose name contains SUB (case-insensitive)
-f DIR	Read Linux /proc/net-style files from DIR (offline/testing)
-J		Emit JSON
```

**How it does it.** The implementation is `src/networking/nstat.c` (333 lines); it reaches the operating system through vfork(2), fork(2), exec(2), sysctlbyname(3), /proc, waitpid(2), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (1), `__APPLE__/darwin` (3), `__FreeBSD__` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ntpd`

| | |
|---|---|
| source | `src/networking/ntpd.c` |
| ownership | stock busybox |
| config | `NTPD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_NOT_FEATURE_NTP_AUTH(" [-p PEER]...")

```
[-dnqNw"IF_FEATURE_NTPD_SERVER("l] [-I IFACE")"] [-S PROG]
IF_NOT_FEATURE_NTP_AUTH(" [-p PEER]...")
IF_FEATURE_NTP_AUTH(" [-k KEYFILE] [-p [keyno:N:]PEER]...")


NTP client/server


-d[d]	Verbose
-n	Run in foreground
-q	Quit after clock is set
-N	Run at high priority
-w	Do not set time (only query peers), implies -n
-S PROG	Run PROG after stepping time, stratum change, and every 11 min
IF_NOT_FEATURE_NTP_AUTH(

-p PEER	Obtain time from PEER (may be repeated)
)
IF_FEATURE_NTP_AUTH(

-k FILE	Key file (ntp.keys compatible)
-p [keyno:NUM:]PEER
Obtain time from PEER (may be repeated)
Use key NUM for authentication
)
IF_FEATURE_NTPD_CONF(

If -p is not given, 'server HOST' lines
from /etc/ntp.conf are used
)
IF_FEATURE_NTPD_SERVER(

-l	Also run as server on port 123
-I IFACE Bind server to IFACE, implies -l
)
```

**How it does it.** The implementation is `src/networking/ntpd.c` (2868 lines); it reaches the operating system through poll(2).

Shared components: only `libbb.h`. Platform conditionals: `__FreeBSD__` (1).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `ping`

| | |
|---|---|
| source | `src/networking/ping.c` |
| ownership | this fork |
| config | `PING` |
| install dir | `BB_DIR_BIN`, BB_SUID_MAYBE |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-sweep.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** Sends ICMP echo requests with a count, interval and payload, and reports loss and the latency distribution.

**How it does it.** Raw or datagram ICMP sockets, sequence-numbered, with the round-trip measured per reply and the summary computed from the samples.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3), `__linux__` (1), `__APPLE__/darwin` (2), `__FreeBSD__` (3).

**Why that is useful.** Loss and jitter over a count of packets is a measurement; a single ping is an anecdote.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md), [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md).

## `ping6`

| | |
|---|---|
| source | `src/networking/ping.c` |
| ownership | this fork |
| config | `PING` |
| install dir | `BB_DIR_BIN`, BB_SUID_MAYBE |
| fork patches | `0004-agent-ergonomics.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** No usage text in the source: this applet takes no options, or takes them positionally, and its contract is its exit status and what it writes.

**How it does it.** The implementation is `src/networking/ping.c` (1253 lines); it reaches the operating system through getaddrinfo(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3), `__linux__` (1), `__APPLE__/darwin` (2), `__FreeBSD__` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `proxy`

| | |
|---|---|
| source | `src/networking/proxy.c` |
| ownership | this fork |
| config | `PROXY` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0134-sniff-and-proxy-applets.patch`, `0144-networking-throughput-and-body-integrity.patch` |
| in this build | yes |

**What it does.** A forward proxy that speaks HTTP CONNECT and plain HTTP, with an allow list and optional authentication.

```
[-s] [-u] [-U] [-v] [-q] [-J] [-S] [-L FILE] [-t SEC] [-m N] [LONG_OPTS] LISTEN [CONNECT]
Forward TCP/UDP/Unix/TLS traffic, or run SOCKS5/HTTP-CONNECT proxy with logging
LISTEN	[HOST:]PORT or unix:/path/to.sock (PORT 0 picks a free one)
CONNECT	HOST:PORT or unix:/path/to.sock (omitted for --socks5 / --http-connect)
-s	Serve one connection at a time (default: fork per connection)
-t SEC	Close a connection idle for SEC seconds (0 disables, default 300)
-m N	Refuse new connections above N in flight (default 64)
-u	Also log the request line, Host header and status line
-U	Forward UDP datagrams instead of a TCP stream
-v	With -U, log every datagram, not just each session
-L FILE	Append events to FILE (0600) instead of stderr
-J	Log as JSON lines
-S	Log through syslog instead
-q	Log nothing
--socks5		Run as a SOCKS5 proxy server (1 arg: LISTEN)
--http-connect		Run as an HTTP CONNECT tunnel proxy (1 arg: LISTEN)
--tls-listen CERT[:KEY]	Terminate TLS on incoming connections
--tls-connect		Originate TLS to upstream (pair with --tls-listen for MITM)
--sni HOST		SNI hostname for --tls-connect
--ca FILE		CA bundle for --tls-connect
--insecure		Skip TLS cert verification on --tls-connect
--delay MS		Inject fixed MS delay on connect/first forward
--jitter MS		Add 0..MS random jitter to --delay
--drop-after BYTES	Close connection after relaying BYTES
--rst-after BYTES	Send TCP RST (SO_LINGER=0) after relaying BYTES
```

**How it does it.** Accepts, parses the CONNECT target or the absolute-form request, applies the policy, then splices the two sockets together with a poll loop that handles both directions in one thread.

Shared components: `netlog.h`, `bb_tls.h`. Platform conditionals: `_WIN32` (5), `__linux__` (4).

**Why that is useful.** Testing a client that only speaks through a proxy needs a proxy that is scriptable and local; writing one as an applet means no extra dependency and no TLS to configure.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/proxy-and-sniff-share-one-event-log-format.md`](../../architecture/proxy-and-sniff-share-one-event-log-format.md), [`docs/gotchas/a-zeroed-session-table-means-stdin-not-closed.md`](../../gotchas/a-zeroed-session-table-means-stdin-not-closed.md), [`docs/instructions/verify-a-root-only-macos-capture-path-with-a-linux-container.md`](../../instructions/verify-a-root-only-macos-capture-path-with-a-linux-container.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md). Links the same components as `catch`, `dial`, `dnsq`.

## `pscan`

| | |
|---|---|
| source | `src/networking/pscan.c` |
| ownership | this fork |
| config | `PSCAN` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0138-four-platform-test-parity.patch`, `0171-container-network-and-pentest-debug-suite.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-tls-net.sh`, `tests/wg-proxy-wrap.sh` |
| in this build | yes |

**What it does.** A TCP port scanner with CIDR and range targets, a port list, a connect timeout and a rate limit.

```
[-cbBUJ] [-p PORTS] [-P MAX_PORT] [-C CONC] [-t MS] [-T MS] [-x PROXY] HOST|CIDR...
Scan HOST(s) or IPv4 CIDR(s), print open ports


-c	Show closed ports too
-b	Show blocked/filtered ports too
-B	Banner grab & service fingerprint on open ports
-U	UDP probe scan instead of TCP connect
-J	Output results as NDJSON lines
-p SPEC	Min port OR port list/ranges (e.g. 22,80,443,8000-8010)
-P PORT	Scan up to this port (default 1024; when -p is single port)
-C N	Max concurrent probes (default 64, max 512)
-t MS	Per-port timeout in ms (default 2000)
-T MS	Minimum RTT hint in ms (default 5)
-x SPEC	SOCKS5 proxy HOST:PORT (or socks5://...; defaults to $WG_PROXY)
```

**How it does it.** Non-blocking connects fanned out over a poll set, with a global rate gate and a per-connect deadline, so a sweep of many hosts is bounded in both directions.

Shared components: `json_write.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** The exposure half of a red-team run needs exactly this and nothing more; a scanner that also fingerprints is a scanner that gets noticed.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `route`

| | |
|---|---|
| source | `src/networking/route.c` |
| ownership | this fork |
| config | `ROUTE` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| fork patches | `0004-agent-ergonomics.patch`, `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0127-win32-feature-parity-and-native-backends.patch` |
| tests | `tests/cov-networking.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** Shows and changes the routing table.

```
Show or edit kernel routing tables


-n	Don't resolve names
-e	Display other/more information
-A inet" IF_FEATURE_IPV6("[6]") "	Select address family
```

**How it does it.** Reads the kernel's routing information and issues route messages for changes, with the platform differences (ioctl/sysctl/netlink) behind one interface.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2), `__APPLE__/darwin` (15), `__FreeBSD__` (5).

**Why that is useful.** Multi-homed boxes and split tunnels are debugged at the routing table, and it should not need `net-tools`.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md`](../../discoveries/closing-the-linux-darwin-applet-gap-236-to-251-and-how-to-add-a.md), [`docs/discoveries/ifconfig-and-route-on-darwin-getifaddrs-and-net-rt-dump.md`](../../discoveries/ifconfig-and-route-on-darwin-getifaddrs-and-net-rt-dump.md).

## `slattach`

| | |
|---|---|
| source | `src/networking/slattach.c` |
| ownership | stock busybox |
| config | `SLATTACH` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Configure serial line as SLIP network interface

```
[-ehmLF] [-c SCRIPT] [-s BAUD] [-p PROTOCOL] SERIAL_DEVICE
Configure serial line as SLIP network interface


-p PROT	Protocol: slip, cslip (default), slip6, clisp6, adaptive
-s BAUD	Line speed
-e	Exit after initialization
-h	Exit if carrier is lost (else never exits)
-c PROG	Run PROG on carrier loss
-m	Do NOT set raw 8bit mode
-L	Enable 3-wire operation
-F	Disable RTS/CTS flow control
```

**How it does it.** The implementation is `src/networking/slattach.c` (231 lines); it reaches the operating system through ioctl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md`](../../discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `sniff`

| | |
|---|---|
| source | `src/networking/sniff.c` |
| ownership | this fork |
| config | `SNIFF` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0134-sniff-and-proxy-applets.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch`, `0138-four-platform-test-parity.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch` |
| in this build | yes |

**What it does.** Captures packets on an interface with a BPF filter and prints a decoded summary or pcap.

```
[-i IFACE|any] [-w FILE] [-r FILE] [-c N] [-t SEC] [-s LEN]
[-H HOST] [-p PORT] [-P tcp|udp|icmp|arp] [-v] [-x] [-A] [-J] [-S] [-L FILE] [-q]
[-F SPEC] [-T]
Capture packets, log them decoded, write or read pcap
-i IFACE	Interface to capture on, or 'any' on Linux (capture mode)
-w FILE	Write packets to FILE as pcap
-r FILE	Read packets from FILE instead of capturing
-c N	Stop after N matching packets
-t SEC	Stop after SEC seconds
-s LEN	Snaplen (default 262144 when capturing)
-H HOST	Only packets whose source or destination is HOST
-p PORT	Only packets with PORT as source or destination
-P PROTO	Only tcp, udp, icmp, icmp6 or arp
-F SPEC	Offline TCP reassembly (needs -r): HOST[:PORT][,HOST[:PORT]]
-T	Top talkers by bytes (printed at exit)
-m PATTERN	Only packets whose payload contains PATTERN
-I	Case-insensitive -m
-v	Verbose wire fields (ttl, df, tos, tcp win/mss/seq)
-x	Hex dump the payload
-A	Print the payload as escaped ASCII
Decodes VLAN, VXLAN, Geneve, GRE, IPIP, IP6IP6, ICMP errors, LLDP,
DNS queries/replies (UDP+TCP), HTTP start lines, and TLS ClientHello SNI/ALPN.
-J	Log as JSON lines
-L FILE	Append events to FILE instead of stdout
-S	Log through syslog
-q	No per-packet lines (still writes -w)
```

**How it does it.** Opens a BPF device (or pcap where available), compiles the filter into the kernel, and decodes the link/network/transport headers itself.

Shared components: `netlog.h`. Platform conditionals: `_WIN32` (4), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** On a box with no tcpdump, seeing what is actually on the wire is the difference between a theory and a diagnosis.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/proxy-and-sniff-share-one-event-log-format.md`](../../architecture/proxy-and-sniff-share-one-event-log-format.md), [`docs/discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md`](../../discoveries/file-only-looks-at-offset-zero-so-embedded-layers-are-invisible.md), [`docs/discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md`](../../discoveries/re-toolkit-surface-what-exists-and-what-is-missing.md). Links the same components as `dnsq`, `proxy`, `sntp`.

## `sntp`

| | |
|---|---|
| source | `src/networking/sntp.c` |
| ownership | stock busybox |
| config | `SNTP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Query NTP servers (all at once) and report the time offset

```
[-p PORT] [-w SEC] [-r TRIES] [-c N] [-1] [-q] [-J] [-S] [-L FILE] SERVER...
Query NTP servers (all at once) and report the time offset
-p PORT		Server port (default 123)
-w SEC		Per-try timeout, fractions allowed (default 2)
-r N		Tries per sample (default 2)
-c N		Take N samples; report jitter and the least-delay offset
-1		Stop at the first server that answers
-q		Print only the offset in milliseconds, one per sample
-J		Log as JSON lines
-L FILE		Append events to FILE instead of stdout
-S		Log through syslog
SERVER may be HOST:PORT or [IPv6]:PORT.
Does not set the clock: it reports offset, delay and jitter.
```

**How it does it.** The implementation is `src/networking/sntp.c` (725 lines); it reaches the operating system through poll(2), zlib.

Shared components: `netlog.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/proxy-and-sniff-share-one-event-log-format.md`](../../architecture/proxy-and-sniff-share-one-event-log-format.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `dnsq`, `proxy`, `sniff`.

## `ss`

| | |
|---|---|
| source | `src/networking/ss.c` |
| ownership | this fork |
| config | `SS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0176-global-rgb-truecolor-all-tools.patch` |
| in this build | yes |

**What it does.** Socket statistics and kernel TCP/UDP/Unix diagnostics

```
[-tuxlanpimoesJ] [-4|-6]
Socket statistics and kernel TCP/UDP/Unix diagnostics
-t	TCP sockets
-u	UDP sockets
-x	Unix domain sockets
-l	Listening sockets only
-a	All sockets (listening and non-listening)
-n	Numeric addresses/ports (default)
-p	Show owning PID/process
-i	Show internal TCP_INFO (rtt, cwnd, retrans, mss)
-m	Show socket memory / buffer usage
-o	Show timer info
-e	Show extended info (uid, ino, mark, cgroup)
-s	Print socket summary statistics
-4,-6	Restrict to IPv4 or IPv6
-J	Emit JSON lines
```

**How it does it.** The implementation is `src/networking/ss.c` (761 lines); it reaches the operating system through proc_pidinfo(3), /proc, readdir(3), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (3), `__APPLE__/darwin` (4), `__FreeBSD__` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ssh`

| | |
|---|---|
| source | `src/networking/ssh.c` |
| ownership | this fork |
| config | `SSH` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0128-minimal-ssh-2-client.patch`, `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0170-clip-term-terminal-contract.patch` |
| tests | `tests/fetch-openssh-parallel.sh`, `tests/fetch-ssh-reliable.sh`, `tests/fetch-transfer.sh`, `tests/ssh-sftp-openssh.sh` |
| in this build | yes |

**What it does.** `ssh`/`sshd` pair: a client with key and password auth, and a server with an authorized-keys file and a shell or exec mode — enough to be a remote-execution transport for the rest of the belt.

```
[-p PORT] [-i KEY] [-o OPT] [-L|-R SPEC] [-D [BIND:]PORT] [-W HOST:PORT] [-J JUMP] [-NTv] [-j N]
	[USER@]HOST [--get REMOTE LOCAL | --put LOCAL REMOTE] [COMMAND]
Minimal SSH-2 client: curve25519/ecdh-nistp256/384/521/dh-group14/16,
ed25519/ecdsa/rsa-sha2, chacha20-poly1305/aes-gcm/aes-ctr+hmac, publickey auth
-p PORT		Port (default 22)
-i KEY		Private key (default ~/.ssh/id_ed25519 or id_ecdsa)
-o OPT		StrictHostKeyChecking=yes|no, RekeyLimit=SIZE
-L SPEC		Forward a local port: [BIND:]PORT:HOST:PORT (repeatable)
-R SPEC		Reverse-forward a remote port: [BIND:]PORT:HOST:PORT (repeatable)
-D [BIND:]PORT	Dynamic SOCKS5 proxy over SSH
-W HOST:PORT	Forward stdio to HOST:PORT over direct-tcpip
-J [USER@]HOST[:PORT]	ProxyJump via intermediate SSH host
-N		No session: tunnel only
-T		No PTY (default when COMMAND is given)
--get REMOTE LOCAL	Copy REMOTE to LOCAL: parallel pipelined SFTP
from any OpenSSH server (resumable, via LOCAL.part),
else the "fetch" subsystem
-j N		--get over N connections (default: by size, max 4)
-o OPT		--get: Streams=N RateLimit=BYTES/s StallTimeout=SEC
Fsync=yes Sftp=no
--put LOCAL REMOTE	Copy LOCAL to REMOTE (digests verified)
-v		Trace protocol on stderr
```

**How it does it.** The SSH-2 transport with the vendored Mbed TLS behind it: key exchange, user auth, channels, and a request loop that supports `exec` and `shell`. The server side validates against `authorized_keys` and can be restricted to one command.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (11), `__linux__` (7), `__APPLE__/darwin` (7), `__FreeBSD__` (5).

**Why that is useful.** The toolbelt's remote features (redteam's `ssh:` targets, `fetch` over SFTP) need a client that is the same binary as the server, so any two hosts running this can talk without installing openssh.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/README.md`](../../README.md), [`docs/architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md`](../../architecture/the-fetch-file-transfer-protocol-and-its-four-surfaces.md), [`docs/decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md`](../../decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md), [`docs/decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md`](../../decisions/no-disassembler-decompiler-debugger-or-yara-in-this-toolbelt.md).

## `sshd`

| | |
|---|---|
| source | `src/networking/ssh.c` |
| ownership | this fork |
| config | `SSH` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0128-minimal-ssh-2-client.patch`, `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch`, `0146-codebase-loc-reduction-and-deduplication.patch`, `0147-retire-re-ldfa-parwalk-and-deep-dedup.patch`, `0148-wave3-loc-reduction-and-consolidation.patch`, `0170-clip-term-terminal-contract.patch` |
| tests | `tests/bench-fetch-vs-rsync.sh`, `tests/fetch-openssh-parallel.sh`, `tests/ssh-client.sh` |
| in this build | yes |

**What it does.** Minimal SSH-2 server: the ssh client's transport with the roles

```
[-i] [-p PORT] [-b ADDR] [-h KEY] [-a FILE] [-v]
Minimal SSH-2 server: the ssh client's transport with the roles
reversed. Publickey auth only; each connection gets a forked
session child that execs the requested command (or a shell)
-i		Inetd mode: one session on stdin/stdout, no listener
(the reverse-ssh payload `dial --ssh` serves this way)
-p PORT		Listen port (default 22)
-b ADDR		Bind address (default: all interfaces)
-h KEY		Host key (default: ~/.ssh/busybox_ssh_host_ed25519_key,
auto-generated on first run; mode must be 0600)
-a FILE		authorized_keys (default: ~/.ssh/authorized_keys)
Exec/shell channels; subsystem 'fetch' serves
ssh --get/--put: one-file get/put, digests verified
-v		Trace protocol on stderr
```

**How it does it.** The implementation is `src/networking/ssh.c` (7385 lines); it reaches the operating system through fork(2), exec(2), pipe(2), socketpair(2), poll(2), ioctl(2), mmap(2), getaddrinfo(3), Mbed TLS, proc_pidinfo(3), fcntl(2), waitpid(2), kill(2), termios(3), sigaction(2), clock_gettime(2), zlib.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (11), `__linux__` (7), `__APPLE__/darwin` (7), `__FreeBSD__` (5).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md`](../../architecture/dial-catch-reverse-ssh-host-calls-back-guest-gets-a-real-login.md), [`docs/architecture/the-sshd-is-the-client-transport-reversed.md`](../../architecture/the-sshd-is-the-client-transport-reversed.md), [`docs/decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md`](../../decisions/a-minimal-ssh-client-is-a-project-not-a-patch-and-here-is-its.md), [`docs/gotchas/a-test-server-outliving-its-bash-call.md`](../../gotchas/a-test-server-outliving-its-bash-call.md).

## `ssl_client`

| | |
|---|---|
| source | `src/networking/ssl_client.c` |
| ownership | this fork |
| config | `SSL_CLIENT` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| in this build | yes |

**What it does.** TLS 1.2/1.3 client tunnel backed by embedded Mbed TLS 3.6

```
[-k] [-w SEC] [-n SNI] [-C CAFILE] [-c CERT] [-K KEY] { -s FD [-r FD] | HOST[:PORT] | -e PROG ARGS }
TLS 1.2/1.3 client tunnel backed by embedded Mbed TLS 3.6


-k		Skip peer certificate verification
-w SEC		Idle/handshake timeout in seconds (default: 30, 0=none)
-n SNI		Server Name Indication / hostname to verify
-C CAFILE	CA certificate PEM bundle
-c CERT		Client certificate PEM (mTLS)
-K KEY		Client private key PEM (mTLS)
-s FD		Socket FD (default: connect to HOST)
-r FD		Separate read FD
-e PROG ARGS	Talk TLS over pipes to PROG
```

**How it does it.** The implementation is `src/networking/ssl_client.c` (195 lines); it reaches the operating system through fork(2), socketpair(2), poll(2).

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md`](../../gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/tls.md`](../../reference/components/tls.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `dial`, `dnsq`.

## `ssl_server`

| | |
|---|---|
| source | `src/networking/ssl_server.c` |
| ownership | this fork |
| config | `SSL_SERVER` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch` |
| tests | `tests/cov-tls.sh`, `tests/tls-100-parity.sh` |
| in this build | yes |

**What it does.** Inetd-style TLS 1.2/1.3 server backed by embedded Mbed TLS 3.6

```
[-v] {-f PEMFILE | -c CERT -K KEY} [-C CLIENT_CA] PROG [ARGS...]
Inetd-style TLS 1.2/1.3 server backed by embedded Mbed TLS 3.6


-f PEMFILE	Combined certificate + private key PEM
-c CERT		Server certificate PEM/DER
-K KEY		Server private key PEM/DER
-C CLIENT_CA	Require client certificate signed by CA (mTLS)
-v		Verbose (log TLS version and ciphersuite)
```

**How it does it.** The implementation is `src/networking/ssl_server.c` (149 lines); it reaches the operating system through socketpair(2).

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (4).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/instructions/coverage-runs-measured-with-xcrun-and-gated-by-scripts-coverage.md`](../../instructions/coverage-runs-measured-with-xcrun-and-gated-by-scripts-coverage.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/components/tls.md`](../../reference/components/tls.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `dial`, `dnsq`.

## `tc`

| | |
|---|---|
| source | `src/networking/tc.c` |
| ownership | stock busybox |
| config | `TC` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** OBJECT: qdisc|class|filter

```
[-s] OBJECT CMD [dev STRING]
OBJECT: qdisc|class|filter

CMD: add|del|change|replace|show



	-s	Show packet/byte/drop statistics

qdisc show [dev STRING]"IF_FEATURE_TC_INGRESS(" [ingress]")
class show [dev STRING] [root|parent CLASSID]

filter show [dev STRING] [root|ingress|egress|parent CLASSID]
```

**How it does it.** The implementation is `src/networking/tc.c` (621 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md`](../../discoveries/what-networking-mutation-darwin-actually-allows-including-routes.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `tcpsvd`

| | |
|---|---|
| source | `src/networking/tcpudp.c` |
| ownership | this fork |
| config | `TCPSVD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh` |
| in this build | yes |

**What it does.** Create TCP socket, bind to IP:PORT and listen for incoming connections.

```
[-hEv] [-c N] [-C N[:MSG]] [-b N] [-u USER] [-l NAME] IP PORT PROG
Create TCP socket, bind to IP:PORT and listen for incoming connections.

Run PROG for each connection.


IP PORT		IP:PORT to listen on
PROG ARGS	Program to run
-u USER[:GRP]	Change to user/group after bind
-c N		Up to N connections simultaneously (default 30)
-b N		Allow backlog of approximately N TCP SYNs (default 20)
-C N[:MSG]	Allow only up to N connections from the same IP:
new connections from this IP address are closed
immediately, MSG is written to the peer before close
-E		Don't set up environment
-h		Look up peer's hostname
-l NAME		Local hostname (else look up local hostname in DNS)
-v		Verbose
Environment if no -E:
PROTO='TCP'
TCPREMOTEADDR='ip:port'" IF_FEATURE_IPV6(" ('[ip]:port' for IPv6)")

TCPLOCALADDR='ip:port'
TCPORIGDSTADDR='ip:port' of destination before firewall
Useful for REDIRECTed-to-local connections:
iptables -t nat -A PREROUTING -p tcp --dport 80 -j REDIRECT --to 8080
TCPCONCURRENCY=num_of_connects_from_this_ip
If -h:
TCPLOCALHOST='hostname' (-l NAME is used if specified)
TCPREMOTEHOST='hostname'
```

**How it does it.** The implementation is `src/networking/tcpudp.c` (742 lines); it reaches the operating system through vfork(2), fork(2), exec(2), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__linux__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `telnet`

| | |
|---|---|
| source | `src/networking/telnet.c` |
| ownership | stock busybox |
| config | `TELNET` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-net-deep.sh`, `tests/cov-net-servers.sh`, `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_TELNET_AUTOLOGIN("[-a] [-l USER] ")"HOST [PORT]

```
IF_FEATURE_TELNET_AUTOLOGIN("[-a] [-l USER] ")"HOST [PORT]
Connect to telnet server
IF_FEATURE_TELNET_AUTOLOGIN(
-a	Automatic login with $USER envvar
-l USER	Automatic login as USER
)
```

**How it does it.** The implementation is `src/networking/telnet.c` (1037 lines); it reaches the operating system through kill(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `telnetd`

| | |
|---|---|
| source | `src/networking/telnetd.c` |
| ownership | this fork |
| config | `TELNETD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh` |
| in this build | yes |

**What it does.** Handle incoming telnet connections

```
[OPTIONS]
Handle incoming telnet connections
IF_NOT_FEATURE_TELNETD_STANDALONE(" via inetd") 
-l LOGIN	Exec LOGIN on connect (default /bin/login)
-f ISSUE_FILE	Display ISSUE_FILE instead of /etc/issue.net
-K		Close connection as soon as login exits
(normally wait until all programs close slave pty)
IF_FEATURE_TELNETD_STANDALONE(

-p PORT		Port to listen on. Default "STR(CONFIG_FEATURE_TELNETD_PORT_DEFAULT)

-b ADDR[:PORT]	Address to bind to
-F		Run in foreground
-i		Inetd mode
IF_FEATURE_TELNETD_INETD_WAIT(

-w SEC		Inetd 'wait' mode, linger time SEC
inetd.conf line: 23 stream tcp wait root telnetd telnetd -w10
-S		Log to syslog (implied by -i or without -F and -w)
)
)

-v		Verbose
```

**How it does it.** The implementation is `src/networking/telnetd.c` (1930 lines); it reaches the operating system through vfork(2), fork(2), pipe(2), socketpair(2), ioctl(2), waitpid(2), termios(3), SHA-256.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/instructions/blueteam-auth-log-hash-grading-and-attested-reports.md`](../../instructions/blueteam-auth-log-hash-grading-and-attested-reports.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `tftp`

| | |
|---|---|
| source | `src/networking/tftp.c` |
| ownership | this fork |
| config | `TFTP` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh`, `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** IF_FEATURE_TFTP_GET("g")

```
-
IF_FEATURE_TFTP_GET("g")
IF_FEATURE_TFTP_GET(IF_FEATURE_TFTP_PUT("|"))
IF_FEATURE_TFTP_PUT("p")
 [OPTIONS] HOST [PORT]
Transfer a file from/to tftp server

IF_FEATURE_TFTP_GET(

-g	Get file
)
IF_FEATURE_TFTP_PUT(

-p	Put file
)

-l FILE	Local FILE
-r FILE	Remote FILE
IF_FEATURE_TFTP_BLOCKSIZE(

-b SIZE	Transfer blocks in bytes
)
```

**How it does it.** The implementation is `src/networking/tftp.c` (1051 lines); it reaches the operating system through poll(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/instructions/blueteam-auth-log-hash-grading-and-attested-reports.md`](../../instructions/blueteam-auth-log-hash-grading-and-attested-reports.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `tftpd`

| | |
|---|---|
| source | `src/networking/tftp.c` |
| ownership | this fork |
| config | `TFTP` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| fork patches | `0125-fix-darwin-rtax-dst-and-dead-code-guards.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh`, `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** Transfer a file on tftp client's request

```
[-crl] [-u USER] [DIR]
Transfer a file on tftp client's request



tftpd is an inetd service, inetd.conf line:

	69 dgram udp nowait root tftpd tftpd -l /files/to/serve

Can be run from udpsvd:

	udpsvd -vE 0.0.0.0 69 tftpd /files/to/serve


-r	Prohibit upload
-c	Allow file creation via upload
-u USER	Access files as USER
-l	Log to syslog (inetd mode requires this)
```

**How it does it.** The implementation is `src/networking/tftp.c` (1051 lines); it reaches the operating system through poll(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`](../../gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `traceroute`

| | |
|---|---|
| source | `src/networking/traceroute.c` |
| ownership | this fork |
| config | `TRACEROUTE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_MAYBE |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | yes |

**What it does.** Traces the path to a host with per-hop latency, ICMP or UDP probes, and a hop limit.

```
[-"IF_TRACEROUTE6("46")IF_FEATURE_TRACEROUTE_USE_ICMP("I")"Flnrv] [-f 1ST_TTL] [-m MAXTTL] [-q PROBES] [-p PORT]

	[-t TOS] [-w WAIT_SEC] [-s SRC_IP] [-i IFACE]

	[-z PAUSE_MSEC] HOST [BYTES]
Trace the route to HOST

IF_TRACEROUTE6(

-4,-6	Force IP or IPv6 name resolution
)

-F	Set don't fragment bit
IF_FEATURE_TRACEROUTE_USE_ICMP(

-I	Use ICMP ECHO instead of UDP datagrams
)

-T	Use TCP SYN probes to -p PORT (default 80)
-S	mtr-style per-hop loss and RTT stats
-l	Display TTL value of the returned packet
```

**How it does it.** Sends probes with increasing TTLs and reads the ICMP time-exceeded replies, printing each hop's address and round trip.

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (1), `__FreeBSD__` (2).

**Why that is useful.** Path asymmetry and a silent middlebox are invisible to `ping`, and that is usually the question.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/APPLETS-AND-RECIPES.md`](../../APPLETS-AND-RECIPES.md), [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md`](../../architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/instructions/the-coverage-loop-one-suite-in-seconds-and-where-the-gap-is.md`](../../instructions/the-coverage-loop-one-suite-in-seconds-and-where-the-gap-is.md).

## `traceroute6`

| | |
|---|---|
| source | `src/networking/traceroute.c` |
| ownership | this fork |
| config | `TRACEROUTE` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_MAYBE |
| fork patches | `0139-win32-dev-vfs-ssh-sysctl-traceroute-lpd-chat-microcom-lspci-who-cron-parity.patch` |
| in this build | yes |

**What it does.** Trace the route to HOST

```
[-"IF_FEATURE_TRACEROUTE_USE_ICMP("I")"nrv] [-f 1ST_TTL] [-m MAXTTL] [-q PROBES] [-p PORT]

	[-t TOS] [-w WAIT_SEC] [-s SRC_IP] [-i IFACE]

	[-z PAUSE_MSEC] HOST [BYTES]
Trace the route to HOST
```

**How it does it.** The implementation is `src/networking/traceroute.c` (1714 lines); it reaches the operating system through poll(2), getaddrinfo(3).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (3), `__APPLE__/darwin` (1), `__FreeBSD__` (2).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `tunctl`

| | |
|---|---|
| source | `src/networking/tunctl.c` |
| ownership | stock busybox |
| config | `TUNCTL` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Create or delete TUN/TAP interfaces

```
[-f DEVICE] [-t NAME | -d NAME]" IF_FEATURE_TUNCTL_UG(" [-u USER] [-g GRP] [-b]")


Create or delete TUN/TAP interfaces


-f DEV	TUN device (default /dev/net/tun)
-t NAME	Create iface (default: tapN)
-d NAME	Delete iface
IF_FEATURE_TUNCTL_UG(

-u USER	Set iface owner
-g GRP	Set iface group
-b	Brief output
)
```

**How it does it.** The implementation is `src/networking/tunctl.c` (179 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `udpsvd`

| | |
|---|---|
| source | `src/networking/tcpudp.c` |
| ownership | this fork |
| config | `TCPSVD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0135-win32-httpd-tls-nc-tar-cpio-blkid-ssd-attr-parity.patch`, `0137-win32-sendmsg-script-inetd-telnetd-sniff-disk-lpr-parity.patch` |
| tests | `tests/cov-net-servers.sh` |
| in this build | yes |

**What it does.** Create UDP socket, bind to IP:PORT and wait for incoming packets.

```
[-hEv] [-c N] [-u USER] [-l NAME] IP PORT PROG
Create UDP socket, bind to IP:PORT and wait for incoming packets.

Run PROG for each packet, redirecting all further packets with same

peer ip:port to it.


IP PORT		IP:PORT to listen on
PROG ARGS	Program to run
-u USER[:GRP]	Change to user/group after bind
-c N		Up to N connections simultaneously (default 30)
-E		Don't set up environment
-h		Look up peer's hostname
-l NAME		Local hostname (else look up local hostname in DNS)
-v		Verbose
Environment if no -E:
PROTO='UDP'
UDPREMOTEADDR='ip:port'" IF_FEATURE_IPV6(" ('[ip]:port' for IPv6)")

UDPLOCALADDR='ip:port'
If -h:
UDPLOCALHOST='hostname' (-l NAME is used if specified)
UDPREMOTEHOST='hostname'
```

**How it does it.** The implementation is `src/networking/tcpudp.c` (742 lines); it reaches the operating system through vfork(2), fork(2), exec(2), waitpid(2).

Shared components: only `libbb.h`. Platform conditionals: `_WIN32` (1), `__linux__` (1).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md`](../../gotchas/about-2700-lines-of-this-build-cannot-be-covered-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `vconfig`

| | |
|---|---|
| source | `src/networking/vconfig.c` |
| ownership | stock busybox |
| config | `VCONFIG` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** COMMAND [OPTIONS]

```
COMMAND [OPTIONS]
Create and remove virtual ethernet devices


add IFACE VLAN_ID
rem VLAN_NAME
set_flag IFACE 0|1 VLAN_QOS
set_egress_map VLAN_NAME SKB_PRIO VLAN_QOS
set_ingress_map VLAN_NAME SKB_PRIO VLAN_QOS
set_name_type NAME_TYPE
```

**How it does it.** The implementation is `src/networking/vconfig.c` (162 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `wg`

| | |
|---|---|
| source | `src/networking/wg.c` |
| ownership | this fork |
| config | `WG` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch` |
| tests | `tests/wg-box-http.sh`, `tests/wg-client.sh`, `tests/wg-proxy-wrap.sh` |
| in this build | yes |

**What it does.** genkey|pubkey|genpsk|show|handshake|ping|up|listen|proxy|exec [OPTIONS]

```
genkey|pubkey|genpsk|show|handshake|ping|up|listen|proxy|exec [OPTIONS]
Lightweight WireGuard client (Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s)
Commands:
genkey		Generate a new Curve25519 private key (base64)
pubkey [KEY]	Derive Curve25519 public key from stdin or KEY
genpsk		Generate a 32-byte preshared key (base64)
show [-c FILE]	Show config summary (or Linux kernel WG state)
handshake	Perform live Noise_IKpsk2 handshake + keepalive
ping [IP]	Send encrypted ICMP Echo inside WG tunnel (unprivileged)
up FILE		Run userspace L3 TUN/utun WireGuard VPN client
listen		Run lightweight WG responder (--echo ICMP, --proxy TCP exit)
proxy		Run zero-root SOCKS5 + HTTP proxy over WG or --http-proxy
exec [-- CMD]	Wrap guest app or BusyBox shell (+ forks) in WG/HTTP proxy
isolated inside a box (--trust DIR: RO above, RW at/below)
(aliases: run, wrap; exports WG_PROXY/ALL_PROXY/HTTP_PROXY)
Options:
-c FILE		wg-quick style .conf file
-x URL		Upstream HTTP proxy (http://[user:pass@]HOST:PORT) for proxy/exec
--http-proxy URL  Alias for -x
--box / --no-box  Isolate guest net & fs via box in exec (default: --box)
-w, --trust DIR	Trusted folder for guest box (RO above, RW at/below; default cwd)
-e HOST:PORT	Peer endpoint (overrides Endpoint in config)
-k KEY		Local private key (base64)
-P PUBKEY	Peer public key (base64)
-S PSK		Preshared key (base64)
-a IP		Local tunnel IPv4 address (default 10.200.200.2)
-l [HOST:]PORT	Listen address/port (for listen/proxy; default 127.0.0.1:1080)
-i IFACE	TUN interface name (for up)
-n COUNT	Ping count (default 3)
-t MS		Timeout in ms (default 3000)
-s SECS		Auto-stop duration in seconds (for listen/up/proxy)
-E, --echo	Reply to encrypted ICMP Echo inside tunnel (listen)
-X, --proxy	Terminate decrypted TCP streams as exit proxy (listen)
-J		Emit JSON output
```

**How it does it.** The implementation is `src/networking/wg.c` (3858 lines); it reaches the operating system through fork(2), poll(2), ioctl(2), getaddrinfo(3), inet_pton(3), Mbed TLS, /proc, waitpid(2), kill(2), clock_gettime(2), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (3), `__APPLE__/darwin` (5), `__FreeBSD__` (6).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `40000`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `wget`

| | |
|---|---|
| source | `src/networking/wget.c` |
| ownership | this fork |
| config | `WGET` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0082-unified-mbedtls-and-retire-legacy-tls.patch`, `0131-win32-sockets-https-tar-hush-pipelines-and-system-parity.patch`, `0144-networking-throughput-and-body-integrity.patch` |
| tests | `tests/cov-gap-fill.sh`, `tests/cov-networking.sh`, `tests/cov-tls-net.sh` |
| in this build | yes |

**What it does.** Downloads a URL with redirects, resume, timestamps, and a size limit.

```
IF_FEATURE_WGET_LONG_OPTIONS(
[-cqS] [--spider] [-O FILE] [-o LOGFILE] [--header STR]...

	[-U AGENT] [--post-data STR | --post-file FILE] [-Y on/off]



Retrieve files via HTTP or FTP

IF_FEATURE_WGET_LONG_OPTIONS(

--spider	Only check URL existence: $? is 0 if exists
--header STR	Add STR (of form 'header: value') to headers
)

-U AGENT	Use AGENT for User-Agent header
IF_FEATURE_WGET_LONG_OPTIONS(

--post-data STR	Send STR using POST method
--post-file FILE	Send FILE using POST method
IF_FEATURE_WGET_HTTPS(

--no-check-certificate	Don't validate the server's certificate
--ca-certificate FILE	CA certificate PEM bundle (or SSL_CERT_FILE)
--certificate FILE	Client certificate PEM (mTLS)
--private-key FILE	Client private key PEM (mTLS)
)
)

-c		Continue retrieval of partial download
-q		Quiet
-P DIR		Save to DIR (default .)
-S    		Show server response
-t TRIES	Retry count (default 20)
IF_FEATURE_WGET_TIMEOUT(

-T SEC		Network read timeout is SEC seconds
)

-O FILE		Save to FILE ('-' for stdout)
-o LOGFILE	Log messages to FILE
-Y on/off	Use proxy
```

**How it does it.** A request/response loop over the shared TLS path, writing to a temporary name and renaming when complete, so a partial download is never mistaken for a whole one.

Shared components: `bb_tls.h`. Platform conditionals: `_WIN32` (4), `__linux__` (2), `__APPLE__/darwin` (1), `__FreeBSD__` (1).

**Why that is useful.** It is the bootstrap client: the one thing that must work before anything else can be installed.

**How it fails.** Exit codes the source returns: `0`, `1`.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md`](../../discoveries/more-flags-do-not-add-coverage-only-new-branches-do.md), [`docs/discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md`](../../discoveries/there-is-no-ssh-client-in-busybox-and-dial-catch-are-tls-not-ssh.md), [`docs/gotchas/bb-busybox-exec-path-is-proc-self-exe-even-on-darwin.md`](../../gotchas/bb-busybox-exec-path-is-proc-self-exe-even-on-darwin.md), [`docs/gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md`](../../gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md), [`docs/instructions/redteam-harvest-persist-and-container-modules.md`](../../instructions/redteam-harvest-persist-and-container-modules.md), [`docs/instructions/test-concurrent-port-forwarding-against-a-concurrent-backend.md`](../../instructions/test-concurrent-port-forwarding-against-a-concurrent-backend.md). Links the same components as `catch`, `dial`, `dnsq`.

## `whois`

| | |
|---|---|
| source | `src/networking/whois.c` |
| ownership | stock busybox |
| config | `WHOIS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| tests | `tests/cov-networking.sh` |
| in this build | yes |

**What it does.** Query WHOIS info about NAME

```
[-i] [-h SERVER] [-p PORT] NAME...
Query WHOIS info about NAME


-i	Show redirect results too
-h,-p	Server to query
```

**How it does it.** The implementation is `src/networking/whois.c` (186 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md`](../../discoveries/the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).

## `wireguard`

| | |
|---|---|
| source | `src/networking/wg.c` |
| ownership | this fork |
| config | `WG` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0174-tree-scan-hw-trace-proc-and-wireguard-box.patch` |
| tests | `tests/wg-client.sh` |
| in this build | yes |

**What it does.** genkey|pubkey|genpsk|show|handshake|ping|up|listen|proxy|exec [OPTIONS]

```
genkey|pubkey|genpsk|show|handshake|ping|up|listen|proxy|exec [OPTIONS]
Lightweight WireGuard client (Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s)
Commands:
genkey		Generate a new Curve25519 private key (base64)
pubkey [KEY]	Derive Curve25519 public key from stdin or KEY
genpsk		Generate a 32-byte preshared key (base64)
show [-c FILE]	Show config summary (or Linux kernel WG state)
handshake	Perform live Noise_IKpsk2 handshake + keepalive
ping [IP]	Send encrypted ICMP Echo inside WG tunnel (unprivileged)
up FILE		Run userspace L3 TUN/utun WireGuard VPN client
listen		Run lightweight WG responder (--echo ICMP, --proxy TCP exit)
proxy		Run zero-root SOCKS5 + HTTP proxy over WG or --http-proxy
exec [-- CMD]	Wrap guest app or BusyBox shell (+ forks) in WG/HTTP proxy
isolated inside a box (--trust DIR: RO above, RW at/below)
(aliases: run, wrap; exports WG_PROXY/ALL_PROXY/HTTP_PROXY)
Options:
-c FILE		wg-quick style .conf file
-x URL		Upstream HTTP proxy (http://[user:pass@]HOST:PORT) for proxy/exec
--http-proxy URL  Alias for -x
--box / --no-box  Isolate guest net & fs via box in exec (default: --box)
-w, --trust DIR	Trusted folder for guest box (RO above, RW at/below; default cwd)
-e HOST:PORT	Peer endpoint (overrides Endpoint in config)
-k KEY		Local private key (base64)
-P PUBKEY	Peer public key (base64)
-S PSK		Preshared key (base64)
-a IP		Local tunnel IPv4 address (default 10.200.200.2)
-l [HOST:]PORT	Listen address/port (for listen/proxy; default 127.0.0.1:1080)
-i IFACE	TUN interface name (for up)
-n COUNT	Ping count (default 3)
-t MS		Timeout in ms (default 3000)
-s SECS		Auto-stop duration in seconds (for listen/up/proxy)
-E, --echo	Reply to encrypted ICMP Echo inside tunnel (listen)
-X, --proxy	Terminate decrypted TCP streams as exit proxy (listen)
-J		Emit JSON output
```

**How it does it.** The implementation is `src/networking/wg.c` (3858 lines); it reaches the operating system through fork(2), poll(2), ioctl(2), getaddrinfo(3), inet_pton(3), Mbed TLS, /proc, waitpid(2), kill(2), clock_gettime(2), libbb JSON writer.

Shared components: `json_write.h`. Platform conditionals: `__linux__` (3), `__APPLE__/darwin` (5), `__FreeBSD__` (6).

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`, `1`, `40000`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `ws`

| | |
|---|---|
| source | `src/networking/ws.c` |
| ownership | this fork |
| config | `WS` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0171-container-network-and-pentest-debug-suite.patch` |
| in this build | yes |

**What it does.** RFC 6455 WebSocket client

```
[-k] [--ca FILE] [--unix-socket PATH] [-H 'K: V'] [-m MSG] [-t SEC] [-J] ws[s]://HOST[:PORT]/PATH
RFC 6455 WebSocket client


-m MSG			Send one text frame, print first reply, and close
-H 'K: V'		Add HTTP upgrade header (repeatable)
--unix-socket PATH	Connect over Unix-domain socket
-k, --ca FILE		Skip TLS verification / custom CA bundle
-t SEC			Read timeout in seconds (default 10)
-J			Emit received frames as JSON lines
```

**How it does it.** The implementation is `src/networking/ws.c` (298 lines); it reaches the operating system through libbb JSON writer.

Shared components: `json_write.h`, `bb_tls.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md). Links the same components as `catch`, `conntrack`, `curl`.

## `zcip`

| | |
|---|---|
| source | `src/networking/zcip.c` |
| ownership | stock busybox |
| config | `ZCIP` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Manage a ZeroConf IPv4 link-local address

```
[OPTIONS] IFACE SCRIPT
Manage a ZeroConf IPv4 link-local address


-f		Run in foreground
-q		Quit after obtaining address
-r 169.254.x.x	Request this address first
-l x.x.0.0	Use this range instead of 169.254
-v		Verbose
$LOGGING=none		Suppress logging
$LOGGING=syslog 	Log to syslog
With no -q, runs continuously monitoring for ARP conflicts,
exits only on I/O errors (link down etc)
```

**How it does it.** The implementation is `src/networking/zcip.c` (548 lines); it reaches the operating system through poll(2), ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/networking.md`](../../reference/families/networking.md).
