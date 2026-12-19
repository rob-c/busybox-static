#!/usr/bin/env python3
"""Hostile-server corpus for ssl_client.

ssl_client tunnels between stdin/stdout and a TLS peer; the peer controls
the record layer, the handshake messages, and the certificate. The corpus
is the hostile TLS server: garbage where records belong, truncated
handshakes, lying lengths, alert storms, a stall, and a real
self-signed-cert baseline that must SUCCEED (with -k) so the refusals are
proven not to be a broken client. The invariant: a clean refusal, never a
crash, wedge, or sanitizer text.
"""
import os
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="tls-hostile-")

CASES = []


def case(name, payload):
    CASES.append((name, payload))
    return name


def server_for(payload, holder):
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    holder.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(25)
            c, _ = s.accept()
            if payload:
                try:
                    c.sendall(payload)
                except OSError:
                    pass
            time.sleep(0.2)
            c.close()
        except OSError:
            pass
        finally:
            s.close()
    threading.Thread(target=run, daemon=True).start()


def run_tls(port, extra=(), timeout=12, send=b"ping\n"):
    try:
        p = subprocess.run(
            [BB, "ssl_client", "-k", "-w", "3"] + list(extra)
            + ["127.0.0.1:%d" % port],
            capture_output=True, timeout=timeout, input=send)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return None, b"", b"<timeout>"


case("instant-close", b"")
case("garbage-not-tls", b"NOT TLS AT ALL\r\n\r\n")
case("http-response", b"HTTP/1.1 400 Bad Request\r\n\r\n")
case("truncated-record-header", b"\x16\x03\x01")
case("record-header-huge-length",
     b"\x16\x03\x01\xff\xff" + b"\x00" * 64)
case("truncated-handshake",
     b"\x16\x03\x01\x00\x05" + b"\x02\x00" + b"\x00")
case("handshake-lying-length",
     b"\x16\x03\x01\x00\x0a" + b"\x02\x00\x00\x50\x03\x03" + b"\x00" * 4)
case("alert-storm",
     (b"\x15\x03\x01\x00\x02\x02\x28" * 2000))
case("unknown-content-type",
     b"\x7f\x03\x01\x00\x10" + os.urandom(16))
case("bad-version",
     b"\x16\xff\xff\x00\x10" + os.urandom(16))
case("nul-flood",
     b"\x16\x03\x01\x00\x04" + b"\x00" * 4)
case("binary-flood", os.urandom(4096))
case("changeprotocol-spec-then-nothing",
     b"\x16\x03\x01\x00\x10" + b"\x14" + b"\x00" * 19)
case("stall-nothing-then-close", b"")


def main():
    fails = 0

    # ---- the good baseline: a real TLS 1.2 server with a self-signed cert
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    cert = os.path.join(TMP, "cert.pem")
    key = os.path.join(TMP, "key.pem")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048",
                    "-keyout", key, "-out", cert, "-days", "1", "-nodes",
                    "-subj", "/CN=127.0.0.1"],
                   capture_output=True, timeout=30, check=True)
    ctx.load_cert_chain(cert, key)
    plain = socket.socket()
    plain.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    plain.bind(("127.0.0.1", 0))
    plain.listen(1)
    bport = plain.getsockname()[1]

    def serve_good():
        try:
            plain.settimeout(25)
            c, _ = plain.accept()
            tls = ctx.wrap_socket(c, server_side=True)
            req = tls.recv(64)
            tls.sendall(b"TLS-OK\n")
            tls.close()
        except OSError:
            pass
        finally:
            plain.close()
    threading.Thread(target=serve_good, daemon=True).start()
    rc, out, err = run_tls(bport)
    text = err.decode("latin1", "replace")
    if "Sanitizer" in text or "runtime error" in text:
        print("FAIL: good-baseline: sanitizer: %s" % text[:120])
        fails += 1
    elif rc != 0:
        print("FAIL: good-baseline: a real TLS server refused (rc=%s, %s)"
              % (rc, text[:80]))
        fails += 1
    elif b"TLS-OK" not in out:
        print("FAIL: good-baseline: no data through the tunnel (%r)" % out[:60])
        fails += 1

    for name, payload in CASES:
        holder = []
        server_for(payload, holder)
        rc, out, err = run_tls(holder[0])
        text = err.decode("latin1", "replace")
        if "Sanitizer" in text or "runtime error" in text:
            print("FAIL: %s: sanitizer text: %s" % (name, text[:120]))
            fails += 1
            continue
        if rc is None:
            print("FAIL: %s: ssl_client HUNG" % name)
            fails += 1
            continue
        if rc < 0 or rc > 128:
            print("FAIL: %s: rc=%s (crash?)" % (name, rc))
            fails += 1
            continue
        if rc == 0 and b"TLS-OK" in out:
            # a hostile server must not produce a working-looking session
            print("FAIL: %s: hostile server produced a session" % name)
            fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("ssl-client-hostile: %d cases, %d failed" % (len(CASES) + 1, fails),
          flush=True)
    sys.exit(1 if fails else 0)


main()
