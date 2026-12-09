---
title: "The default CA store is the TLS failure mode, and its error code is a lie"
kind: "gotcha"
summary: "http/wget/ssl_client fail on a valid HTTPS site the default macOS CA store cannot chain (SSL.com 2022), http calls it NOT_FOUND, wget has no CA option — and nc -e is compiled in."
tags: [tls, certificates, http, wget, ssl_client, nc, security, upstream]
created: "2026-12-09T13:09:35.825Z"
updated: "2026-12-09T13:09:35.825Z"
---
`busybox http https://example.com/` and `busybox wget https://example.com/` both fail certificate verification on a machine where `curl` fetches the same URL fine. The TLS client is not at fault: given the served chain, both succeed.

```
curl -sI https://example.com/                 -> HTTP/2 200
busybox http https://example.com/             -> http: NOT_FOUND: connection failed   (rc=1)
busybox wget https://example.com/             -> wget: wget: TLS handshake failed: X509 - Certificate verification failed (-0x2700)
busybox http --ca-bundle served.pem https://example.com/   -> rc=0
SSL_CERT_FILE=served.pem busybox wget https://example.com/ -> rc=0
```

The cause is the default trust store. `example.com` here is served by an **SSL.com TLS ECC Root CA 2022** chain; macOS's `/etc/ssl/cert.pem` contains DigiCert, Google Trust Services and ISRG X1 but not that root. `curl` succeeds because it carries its own bundle.

## Why this matters more than a missing root

1. The only *documented* fix an agent knows is `-k`, which turns verification off. A broken default trains the model to disable TLS checking; that is the security cost of a stale bundle.
2. `wget` has **no CA option at all** — the usage text lists none, and the working remedy (`SSL_CERT_FILE`) is undocumented. `http` has `--ca-bundle`, `wget` does not, for the same code path.
3. `http` reports a *verification* failure as `NOT_FOUND` / `connection failed`, the code it uses for DNS failures and refused connections. An agent that branches on `code` cannot tell "site is gone" from "certificate is bad", which is exactly the distinction that should never be collapsed.

```text
default store (/etc/ssl/cert.pem)  verifies DigiCert / GTS / ISRG   -> google ok
                                   lacks SSL.com 2022              -> example.com fails
explicit bundle (served chain)                                     -> both ok
```

## Also found in the same pass

- **`nc -e PROG` is compiled in** (`-e`, plus `-lk -e` for a persistent server). A static binary dropped into every container ships `nc -lk -e /bin/sh` for anyone who wants it; nothing in this toolkit's applet surface needs `-e`.
- `wget`'s error line is double-prefixed: `wget: wget: TLS handshake failed: …`.
- `ssl_client` has no idle deadline: with a server that never closes and no HTTP request written, it blocks until killed.
- `dpkg` supports only `-i/-P/-r/--unpack/--configure/-l`; `dpkg -x` (plain extract) is not implemented, so the CVE-2023-39810-style `./../` extraction path could not be exercised here — unverified, not cleared.
