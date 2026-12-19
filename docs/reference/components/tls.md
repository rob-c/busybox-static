# bb_tls and Mbed TLS

## What it does

`src/include/bb_tls.h` is the single TLS entry point for every network applet
(client and server side): `bb_tls_connect`, `bb_tls_accept`, `bb_tls_read`,
`bb_tls_write`, `bb_tls_close`, plus the certificate inspection helpers that
`cert` uses. Underneath is Mbed TLS 3.6 LTS, vendored.

## How it does it

The layer owns the handshake state machine and the error mapping, so an applet
sees `-1` with an errno-shaped reason rather than a `-0x2700`. Verification is on
by default with the vendored CA bundle (or the system store), SNI is set from the
hostname, and ALPN is configurable. The vendored tree is built uninstrumented in
normal builds and instrumented under `SANITIZE=1`, because a memory error inside
the crypto the ssh client drives would otherwise be invisible.

## Why that's useful

One TLS implementation shared by `curl`, `wget`, `fetch`, `http`, `ssh`,
`httpd`, `ssl_client` and `ssl_server` means one place to reason about
verification, one place to update, and one behaviour to test. It also means the
binary can be a TLS *server*, which is what `httpd` and `sshd` need — most
busybox builds only ever had a client.
