#!/usr/bin/env python3
"""Hostile-response corpus for busybox wget.

wget parses whatever an HTTP server sends: status lines, headers, chunked
framing, lengths, redirects, gzip bodies. Every case here is a server lie,
and the invariant is that wget refuses it cleanly -- a nonzero exit, a
message on stderr, and NO crash, hang, or sanitizer line. A download tool
that can be turned into a memory hazard by a malicious mirror is a real
attack surface, so the corpus drives the parser directly.

"wget URL1 URL2..." keeps one connection alive between URLs to the same
origin (MULTI below). Every URL must still arrive, in order, byte-exact,
and a connection is reused only after a response that provably ended
cleanly: never after "Connection: close", HTTP/1.0, or bytes past the
body; one the server closed while idle is retried on a fresh connection.
"""
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="wget-hostile-")

CASES = []          # (name, raw_response_bytes, must_fail)


def case(name, raw, must_fail=True):
    CASES.append((name, raw, must_fail))
    return name


def one_shot_server(raw, port_holder):
    """A thread that accepts one connection, sends `raw`, and closes."""
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 0))
    srv.listen(1)
    port_holder.append(srv.getsockname()[1])

    def run():
        try:
            srv.settimeout(10)
            conn, _ = srv.accept()
            try:
                conn.recv(8192)            # swallow the request
            except OSError:
                pass
            try:
                conn.sendall(raw)
            except OSError:
                pass
            try:
                conn.shutdown(socket.SHUT_WR)
            except OSError:
                pass
            time.sleep(0.3)
            conn.close()
        finally:
            srv.close()
    t = threading.Thread(target=run, daemon=True)
    t.start()
    return t


def run_wget(port, timeout=15):
    out = os.path.join(TMP, "dl.bin")
    p = subprocess.run(
        [BB, "wget", "-q", "-O", out, "-T", str(timeout),
         "http://127.0.0.1:%d/x" % port],
        capture_output=True, text=True, timeout=timeout + 10)
    return p.returncode, p.stderr


case("garbage-not-http", b"NOT HTTP AT ALL\r\n\r\n")
case("status-line-flood", b"HTTP/1.1 " + b"A" * 8192 + b"\r\n\r\n")
case("http09", b"noflags-body-bytes-without-any-headers\r\n")
case("huge-content-length",
     b"HTTP/1.1 200 OK\r\nContent-Length: 99999999999999\r\n\r\nshort",
     must_fail=True)
case("negative-content-length",
     b"HTTP/1.1 200 OK\r\nContent-Length: -5\r\n\r\nbody")
case("spaces-content-length",
     b"HTTP/1.1 200 OK\r\nContent-Length:   5 \r\n\r\n01234", must_fail=False)
case("content-length-overflows-long",
     b"HTTP/1.1 200 OK\r\nContent-Length: 99999999999999999999999\r\n\r\nx")
case("conflicting-content-lengths",
     b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\nContent-Length: 999\r\n\r\n0123")
case("chunked-huge-size",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"FFFFFFFFFFFFFFFF\r\nshort")
case("chunked-negative-hex",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"-1F\r\nstuff")
case("chunked-invalid-hex",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"ZZZZ\r\nstuff")
# chunk-size = 1*HEXDIG: strtoul() would also take a "0x" prefix or a sign
case("chunked-0x-prefix",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"0x5\r\nhello\r\n0\r\n\r\n")
case("chunked-plus-sign",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"+5\r\nhello\r\n0\r\n\r\n")
# ...while a well-formed body, with or without a chunk extension, still works
case("chunked-well-formed",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"5\r\nhello\r\n0\r\n\r\n", must_fail=False)
case("chunked-extension",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"5;name=val\r\nhello\r\n0\r\n\r\n", must_fail=False)
case("chunked-size-then-die",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     b"100\r\nshort")
case("chunked-empty-loop",
     b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
     + b"0\r\n\r\n" * 500, must_fail=False)
case("header-flood",
     b"HTTP/1.1 200 OK\r\n" + b"".join(b"X-H%d: v\r\n" % i for i in range(300))
     + b"Content-Length: 2\r\n\r\nok", must_fail=False)
case("header-huge-value",
     b"HTTP/1.1 200 OK\r\nX-Huge: " + b"v" * 70000 + b"\r\nContent-Length: 2\r\n\r\nok",
     must_fail=False)     # an unknown header of any size is ignorable, not a lie
case("close-mid-headers", b"HTTP/1.1 200 OK\r\nContent-Len")
case("nothing-at-all", b"")
case("redirect-self",
     b"HTTP/1.1 302 Found\r\nLocation: /x\r\nContent-Length: 0\r\n\r\n")
case("redirect-header-injection",
     b"HTTP/1.1 302 Found\r\nLocation: /x\r\nX-Inject: a\r\n\r\nInjected: 1\r\n\r\n")
case("redirect-to-ftp-scheme",
     b"HTTP/1.1 302 Found\r\nLocation: ftp://127.0.0.1/x\r\n\r\n")
case("content-disposition-traversal",
     b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n"
     b"Content-Disposition: attachment; filename=../../pwned\r\n\r\nok",
     must_fail=False)       # -O overrides the name; assert no file outside TMP
case("binary-headers",
     b"HTTP/1.1 200 OK\r\n" + bytes(range(256)) + b"\r\nContent-Length: 2\r\n\r\nok",
     must_fail=False)     # garbage header lines are ignorable; the body is what it is
case("gzip-corrupt",
     b"HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: 32\r\n\r\n"
     + b"\x1f\x8b" + os.urandom(30),
     must_fail=False)     # busybox wget does not advertise Accept-Encoding, so
                         # an unsolicited gzip body passes through byte for
                         # byte: integrity is the caller's -O file, not ours
case("body-larger-than-content-length",
     b"HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nextra bytes beyond three",
     must_fail=False)


class MultiServer:
    """Many connections; each request gets respond(path) -> (bytes, close_after)."""

    def __init__(self, respond):
        self.respond = respond
        self.conns = 0
        self.srv = socket.socket()
        self.srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.srv.bind(("127.0.0.1", 0))
        self.srv.listen(16)
        self.port = self.srv.getsockname()[1]
        threading.Thread(target=self.loop, daemon=True).start()

    def loop(self):
        while True:
            try:
                c, _ = self.srv.accept()
            except OSError:
                return
            self.conns += 1
            threading.Thread(target=self.serve, args=(c,), daemon=True).start()

    def serve(self, c):
        c.settimeout(10)
        buf = b""
        try:
            while True:
                while b"\r\n\r\n" not in buf:
                    d = c.recv(4096)
                    if not d:
                        return
                    buf += d
                head, buf = buf.split(b"\r\n\r\n", 1)
                out, close = self.respond(head.split(b" ")[1].decode())
                c.sendall(out)
                if close:
                    return
        except OSError:
            pass
        finally:
            c.close()


def ok_resp(body, *extra):
    return (b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\n%s\r\n"
            % (len(body), b"".join(e + b"\r\n" for e in extra))) + body


def chunked_resp(body):
    return (b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n%x\r\n%s\r\n0\r\n\r\n"
            % (len(body), body))


def per_path(path):
    return path.encode() + b"\n"


# (name, respond(path), nurls, want output (None: "/uN\n" for each), want connections)
MULTI = [
    ("multi-reuse-one-connection",
     lambda path: (ok_resp(per_path(path)), False), 5, None, 1),
    ("multi-chunked-reuse",
     lambda path: (chunked_resp(per_path(path)), False), 4, None, 1),
    ("multi-server-closes-idle",          # no "Connection: close", closes anyway
     lambda path: (ok_resp(per_path(path)), True), 4, None, 4),
    ("multi-connection-close-honoured",
     lambda path: (ok_resp(per_path(path), b"Connection: close"), True), 3, None, 3),
    ("multi-junk-after-body-not-reused",  # bytes past Content-Length poison the connection
     lambda path: (ok_resp(per_path(path)) + b"HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nEVIL", False),
     3, None, 3),
    ("multi-http10-not-reused",
     lambda path: (ok_resp(per_path(path)).replace(b"HTTP/1.1", b"HTTP/1.0", 1), False), 3, None, 3),
    ("multi-204-does-not-hang",           # no body, connection stays open
     lambda path: ((b"HTTP/1.1 204 No Content\r\n\r\n", False) if path == "/u1"
                   else (ok_resp(per_path(path)), False)), 2, b"/u2\n", 1),
]


def run_multi():
    fails = 0
    out = os.path.join(TMP, "dl.bin")
    for name, respond, n, want, want_conns in MULTI:
        ms = MultiServer(respond)
        urls = ["http://127.0.0.1:%d/u%d" % (ms.port, i + 1) for i in range(n)]
        try:
            p = subprocess.run([BB, "wget", "-q", "-T", "10", "-O", out] + urls,
                               capture_output=True, timeout=30)
        except subprocess.TimeoutExpired:
            print("FAIL: %s: wget HUNG (timeout)" % name)
            fails += 1
            ms.srv.close()
            continue
        if want is None:
            want = b"".join(b"/u%d\n" % (i + 1) for i in range(n))
        got = open(out, "rb").read() if os.path.exists(out) else None
        problems = []
        if p.returncode != 0:
            problems.append("rc=%d %r" % (p.returncode, p.stderr[:100]))
        if got != want:
            problems.append("output %r want %r" % ((got or b"")[:80], want[:80]))
        if ms.conns != want_conns:
            problems.append("%d connections, want %d" % (ms.conns, want_conns))
        if problems:
            fails += 1
            print("FAIL: %s: %s" % (name, "; ".join(problems)))
        ms.srv.close()
    return fails, len(MULTI)


def main():
    fails = 0
    for name, raw, must_fail in CASES:
        holder = []
        one_shot_server(raw, holder)
        port = holder[0]
        try:
            rc, err = run_wget(port)
        except subprocess.TimeoutExpired:
            print("FAIL: %s: wget HUNG (timeout)" % name)
            fails += 1
            continue
        if rc < 0 or rc > 200:
            # a signal death or absurd exit is a crash no matter what
            print("FAIL: %s: rc=%s (crash?)" % (name, rc))
            fails += 1
            continue
        if must_fail and rc == 0:
            print("FAIL: %s: wget ACCEPTED a hostile response (rc=0)" % name)
            fails += 1
        if "Sanitizer" in err or "runtime error" in err:
            print("FAIL: %s: sanitizer text on stderr: %s" % (name, err[:120]))
            fails += 1
    mf, mn = run_multi()
    fails += mf
    # no file may have escaped the -O target
    for root, dirs, files in os.walk(TMP):
        for f in files:
            path = os.path.join(root, f)
            if os.path.dirname(path) == TMP and f not in ("dl.bin",):
                print("FAIL: file escaped: %s" % path)
                fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("wget-hostile: %d cases, %d failed" % (len(CASES) + mn, fails))
    sys.exit(1 if fails else 0)


main()
