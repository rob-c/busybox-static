#!/usr/bin/env python3
"""Body-integrity corpus for busybox curl and http.

curl and http share one engine, which streams a body to its destination as it
arrives (curl -o / stdout) or buffers it (http, and the responses curl must see
whole first). Either way, a body that is not the whole of what the server
described must never come back as success:

  * shorter than Content-Length                  -> curl 18, http nonzero
  * chunked framing broken, cut, or never ended  -> curl 18, http nonzero
  * two Content-Lengths that disagree            -> curl 18, http nonzero
  * bigger than http's 64 MiB buffer             -> http nonzero (curl streams it)

and a body that IS complete must arrive byte-exact, however large, and with
everything after Content-Length ignored.

Several URLs in one curl run share one keep-alive connection per origin
(MULTI below): every URL must still be fetched, in order, and a connection
is only reused after a response that provably ended cleanly -- never after
"Connection: close", or bytes past the body; one the server closed while
idle is retried on a fresh connection. Each case pins the exact exit code
and body, so a regression to silent truncation (curl -o once stopped at
64 MiB and exited 0) or to over-strict framing fails loudly.

Usage: net-curl-hostile.py BUSYBOX
"""
import hashlib
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="curl-hostile-")
MIB = 1 << 20


def serve(head, zeros=0, tail=b"", hold=0.0):
    """One connection: read the request, send head + `zeros` NUL bytes +
    tail, optionally wait, close. Returns the port."""
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 0))
    srv.listen(1)
    port = srv.getsockname()[1]

    def run():
        try:
            c, _ = srv.accept()
            c.settimeout(20)
            req = b""
            while b"\r\n\r\n" not in req:
                d = c.recv(4096)
                if not d:
                    break
                req += d
            c.sendall(head)
            blk = b"\0" * MIB
            left = zeros
            while left > 0:
                n = min(left, MIB)
                c.sendall(blk[:n])
                left -= n
            if tail:
                c.sendall(tail)
            if hold:
                threading.Event().wait(hold)
            c.close()
        except OSError:
            pass
        finally:
            srv.close()

    threading.Thread(target=run, daemon=True).start()
    return port


def H(status="200 OK", *hdrs):
    return ("HTTP/1.1 %s\r\n%s\r\n" % (status, "".join(h + "\r\n" for h in hdrs))).encode()


# (name, applet args (URL appended), server kwargs, want_rc, want_body or
#  ("zeros", n) for n NUL bytes, stderr substring or None)
CASES = [
    ("exact", ["curl", "-sS"], dict(head=H("200 OK", "Content-Length: 5"), tail=b"hello"), 0, b"hello", None),
    ("bytes-past-length-ignored", ["curl", "-sS"],
     dict(head=H("200 OK", "Content-Length: 5"), tail=b"helloJUNK"), 0, b"hello", None),
    ("eof-delimited", ["curl", "-sS"], dict(head=H(), tail=b"until-eof"), 0, b"until-eof", None),
    ("chunked-ext-trailer", ["curl", "-sS"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"),
          tail=b"5;n=v\r\nhello\r\n6\r\n world\r\n0\r\nX-T: 1\r\n\r\n"), 0, b"hello world", None),
    ("chunked-beats-length", ["curl", "-sS"],
     dict(head=H("200 OK", "Content-Length: 99", "Transfer-Encoding: chunked"),
          tail=b"3\r\nabc\r\n0\r\n\r\n"), 0, b"abc", None),
    ("short-body", ["curl", "-sS"],
     dict(head=H("200 OK", "Content-Length: 100"), tail=b"a" * 40), 18, b"a" * 40, "(18)"),
    ("chunk-cut", ["curl", "-sS"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"), tail=b"5\r\nhello\r\n10\r\nabc"), 18, b"helloabc", "(18)"),
    ("chunk-0x-size", ["curl", "-sS"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"), tail=b"0x5\r\nhello\r\n0\r\n\r\n"), 18, b"", "(18)"),
    ("chunk-no-last", ["curl", "-sS"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"), tail=b"5\r\nhello\r\n"), 18, b"hello", "(18)"),
    ("chunk-missing-crlf", ["curl", "-sS"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"), tail=b"5\r\nhelloX\r\n0\r\n\r\n"), 18, None, "(18)"),
    ("two-content-lengths", ["curl", "-sS"],
     dict(head=H("200 OK", "Content-Length: 5", "Content-Length: 7"), tail=b"hello12"), 18, None, "(18)"),
    ("204-no-body", ["curl", "-sS"], dict(head=H("204 No Content")), 0, b"", None),
    ("404-body-shown", ["curl", "-sS"], dict(head=H("404 Not Found", "Content-Length: 4"), tail=b"nope"), 0, b"nope", None),
    ("404-fail", ["curl", "-sSf"], dict(head=H("404 Not Found", "Content-Length: 4"), tail=b"nope"), 22, b"", "(22)"),
    # bigger than the old 64 MiB buffer: streamed whole, or cut and reported
    ("80MiB-complete", ["curl", "-sS"],
     dict(head=H("200 OK", "Content-Length: %d" % (80 * MIB)), zeros=80 * MIB), 0, ("zeros", 80 * MIB), None),
    ("80MiB-chunked-complete", ["curl", "-sS"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"),
          tail=b"".join([b"100000\r\n" + b"\0" * MIB + b"\r\n"] * 80) + b"0\r\n\r\n"),
     0, ("zeros", 80 * MIB), None),
    ("80MiB-cut-at-70", ["curl", "-sS"],
     dict(head=H("200 OK", "Content-Length: %d" % (80 * MIB)), zeros=70 * MIB), 18, ("zeros", 70 * MIB), "(18)"),
    # http buffers (bounded output by design): it must say so, not pass
    ("http-short", ["http", "-o", "@OUT@"],
     dict(head=H("200 OK", "Content-Length: 100"), tail=b"a" * 40), 1, None, "incomplete"),
    ("http-chunk-cut", ["http", "-o", "@OUT@"],
     dict(head=H("200 OK", "Transfer-Encoding: chunked"), tail=b"5\r\nhello\r\n10\r\nabc"), 1, None, "incomplete"),
    ("http-over-64MiB", ["http", "-o", "@OUT@"],
     dict(head=H("200 OK", "Content-Length: %d" % (80 * MIB)), zeros=80 * MIB), 1, None, "64 MiB"),
    ("http-exact", ["http", "-o", "@OUT@"],
     dict(head=H("200 OK", "Content-Length: 5"), tail=b"hello"), 0, b"hello", None),
]


def digest(path):
    h = hashlib.sha256()
    n = 0
    with open(path, "rb") as f:
        while True:
            b = f.read(MIB)
            if not b:
                break
            h.update(b)
            n += len(b)
    return n, h.hexdigest()


def zeros_digest(n):
    h = hashlib.sha256()
    blk = b"\0" * MIB
    left = n
    while left > 0:
        h.update(blk[:min(left, MIB)])
        left -= MIB
    return n, h.hexdigest()


class MultiServer:
    """Many connections; each request gets `respond(conn_no, req_no, path)`
    -> (bytes, close_after). Counts connections."""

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
            threading.Thread(target=self.serve, args=(c, self.conns), daemon=True).start()

    def serve(self, c, cn):
        c.settimeout(10)
        buf, rq = b"", 0
        try:
            while True:
                while b"\r\n\r\n" not in buf:
                    d = c.recv(4096)
                    if not d:
                        return
                    buf += d
                head, buf = buf.split(b"\r\n\r\n", 1)
                rq += 1
                out, close = self.respond(cn, rq, head.split(b" ")[1].decode())
                c.sendall(out)
                if close:
                    return
        except OSError:
            pass
        finally:
            c.close()


def ok_resp(body, *extra):
    return (b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\n%s\r\n" % (len(body), b"".join(e + b"\r\n" for e in extra))) + body


# (name, respond, nurls, extra curl args, want_rc, want stdout (None: per-path
#  bodies "<path>\n" in order), want connections (None: don't check))
MULTI = [
    ("multi-reuse-one-connection",
     lambda cn, rq, path: (ok_resp(path.encode() + b"\n"), False), 5, [], 0, None, 1),
    ("multi-chunked-reuse",
     lambda cn, rq, path: (b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n%x\r\n%s\n\r\n0\r\n\r\n"
                           % (len(path) + 1, path.encode()), False), 4, [], 0, None, 1),
    ("multi-server-closes-idle",          # no "Connection: close", closes anyway
     lambda cn, rq, path: (ok_resp(path.encode() + b"\n"), True), 4, [], 0, None, 4),
    ("multi-connection-close-honoured",
     lambda cn, rq, path: (ok_resp(path.encode() + b"\n", b"Connection: close"), False), 3, [], 0, None, 3),
    ("multi-junk-after-body-not-reused",  # bytes past Content-Length poison the connection
     lambda cn, rq, path: (ok_resp(path.encode() + b"\n") + b"HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nEVIL", False),
     3, [], 0, None, 3),
    ("multi-http10-not-reused",
     lambda cn, rq, path: (ok_resp(path.encode() + b"\n").replace(b"HTTP/1.1", b"HTTP/1.0", 1), False), 3, [], 0, None, 3),
    ("multi-middle-failure-not-masked",   # /u2 is cut short: exit 18 even though /u3 is fine
     lambda cn, rq, path: ((b"HTTP/1.1 200 OK\r\nContent-Length: 50\r\n\r\nshort", True) if path == "/u2"
                           else (ok_resp(path.encode() + b"\n"), False)), 3, [], 18, b"/u1\nshort/u3\n", None),
]


def run_multi():
    fails = 0
    for name, respond, n, extra, want_rc, want_out, want_conns in MULTI:
        ms = MultiServer(respond)
        urls = ["http://127.0.0.1:%d/u%d" % (ms.port, i + 1) for i in range(n)]
        try:
            p = subprocess.run([BB, "curl", "-s"] + extra + urls, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, timeout=30)
        except subprocess.TimeoutExpired:
            print("FAIL: %s: HUNG" % name)
            fails += 1
            continue
        want = want_out if want_out is not None else b"".join(b"/u%d\n" % (i + 1) for i in range(n))
        problems = []
        if p.returncode != want_rc:
            problems.append("rc=%d want %d" % (p.returncode, want_rc))
        if p.stdout != want:
            problems.append("stdout %r want %r" % (p.stdout[:80], want[:80]))
        if want_conns is not None and ms.conns != want_conns:
            problems.append("%d connections, want %d" % (ms.conns, want_conns))
        if problems:
            fails += 1
            print("FAIL: %s: %s" % (name, "; ".join(problems)))
        ms.srv.close()
    # -o pairs with URLs in order; the rest go to stdout
    ms = MultiServer(lambda cn, rq, path: (ok_resp(path.encode() + b"\n"), False))
    o1, o2 = os.path.join(TMP, "m1"), os.path.join(TMP, "m2")
    p = subprocess.run([BB, "curl", "-s", "-o", o1, "-o", o2] +
                       ["http://127.0.0.1:%d/u%d" % (ms.port, i) for i in (1, 2, 3)],
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
    got = (open(o1, "rb").read() if os.path.exists(o1) else None,
           open(o2, "rb").read() if os.path.exists(o2) else None, p.stdout)
    if p.returncode != 0 or got != (b"/u1\n", b"/u2\n", b"/u3\n"):
        fails += 1
        print("FAIL: multi-o-pairing: rc=%d got %r" % (p.returncode, got))
    ms.srv.close()
    return fails, len(MULTI) + 1


def main():
    fails = 0
    for name, args, srv, want_rc, want_body, want_err in CASES:
        port = serve(**srv)
        out = os.path.join(TMP, name + ".out")
        argv = [BB] + [out if a == "@OUT@" else a for a in args]
        if argv[1] == "curl":
            argv += ["-o", out]
        argv.append("http://127.0.0.1:%d/x" % port)
        try:
            p = subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=60)
        except subprocess.TimeoutExpired:
            print("FAIL: %s: HUNG" % name)
            fails += 1
            continue
        err = p.stderr.decode("utf-8", "replace")
        problems = []
        if p.returncode != want_rc:
            problems.append("rc=%d want %d" % (p.returncode, want_rc))
        if want_err and want_err not in err:
            problems.append("stderr lacks %r: %r" % (want_err, err[:160]))
        if not want_err and err.strip():
            problems.append("unexpected stderr: %r" % err[:160])
        if "runtime error" in err or "Sanitizer" in err:
            problems.append("sanitizer: %r" % err[:160])
        if want_body is not None:
            got = digest(out) if os.path.exists(out) else (0, zeros_digest(0)[1])
            want = zeros_digest(want_body[1]) if isinstance(want_body, tuple) \
                else (len(want_body), hashlib.sha256(want_body).hexdigest())
            if got != want:
                problems.append("body %d bytes, want %d (or content differs)" % (got[0], want[0]))
        if problems:
            fails += 1
            print("FAIL: %s: %s" % (name, "; ".join(problems)))
        if os.path.exists(out):
            os.unlink(out)
    mf, mn = run_multi()
    fails += mf
    shutil.rmtree(TMP, ignore_errors=True)
    print("curl-hostile: %d cases, %d failed" % (len(CASES) + mn, fails))
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
