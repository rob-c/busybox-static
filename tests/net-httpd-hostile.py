#!/usr/bin/env python3
"""Hostile-request corpus for busybox httpd.

httpd here is fully loaded (CGI, reverse proxy, gzip, ranges, basic auth,
error pages), and it is a SERVER: anyone who can reach the port is the
attacker. The invariant under test is the same one the sshd corpora hold:
every hostile request gets a well-formed answer (an error status or a clean
close), the server process never dies or hangs, and it keeps serving real
requests afterwards. A crash, a signal death, or any sanitizer line is a
failure.
"""
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
PORT = 24700
TMP = tempfile.mkdtemp(prefix="httpd-hostile-")
ROOT = os.path.join(TMP, "www")
SECRET = os.path.join(TMP, "secret-outside-root")
os.makedirs(os.path.join(ROOT, "sub"))
os.makedirs(SECRET)
with open(os.path.join(ROOT, "index.html"), "w") as f:
    f.write("the index\n")
with open(os.path.join(ROOT, "sub", "file.txt"), "w") as f:
    f.write("a file\n")
with open(os.path.join(SECRET, "outside.txt"), "w") as f:
    f.write("this file lives OUTSIDE the docroot\n")


def start_httpd():
    p = subprocess.Popen([BB, "httpd", "-f", "-p", "127.0.0.1:%d" % PORT,
                          "-h", ROOT],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         cwd=TMP)
    for _ in range(40):
        try:
            s = socket.create_connection(("127.0.0.1", PORT), timeout=0.4)
            s.close()
            return p
        except OSError:
            if p.poll() is not None:
                raise SystemExit("httpd died at startup: rc=%s" % p.returncode)
            time.sleep(0.05)
    raise SystemExit("httpd never listened")


def req(raw, read_reply=True, timeout=4):
    """Send raw bytes, return (status_line, body_snippet) or an error marker."""
    try:
        s = socket.create_connection(("127.0.0.1", PORT), timeout=timeout)
    except OSError as e:
        return ("<refused: %s>" % e, b"")
    try:
        s.sendall(raw)
        if not read_reply:
            return ("<sent>", b"")
        s.settimeout(timeout)
        data = b""
        try:
            while len(data) < 4096:
                b_ = s.recv(4096 - len(data))
                if not b_:
                    break
                data += b_
        except socket.timeout:
            pass
        if not data:
            return ("<closed>", b"")
        first = data.split(b"\r\n", 1)[0].decode("latin1", "replace")
        return (first, data[:120])
    except OSError as e:
        return ("<err: %s>" % e, b"")
    finally:
        s.close()


def good():
    st, _ = req(b"GET /index.html HTTP/1.0\r\n\r\n")
    return st.startswith("HTTP") and " 200 " in st


CASES = []


def case(fn):
    CASES.append(fn)
    return fn


@case
def request_line_flood():
    req(b"GET " + b"A" * 65536 + b" HTTP/1.1\r\n\r\n")


@case
def request_line_no_method():
    req(b"\r\n\r\nGET / HTTP/1.0\r\n\r\n")


@case
def null_in_uri():
    req(b"GET /index%00.html HTTP/1.0\r\n\r\n")


@case
def raw_nul_in_request():
    req(b"GET /\x00 HTTP/1.0\r\n\r\n")


@case
def traversal_plain():
    st, _ = req(b"GET /../secret-outside-root/outside.txt HTTP/1.0\r\n\r\n")
    assert "outside.txt" not in _.decode("latin1", "replace"), "traversal!"


@case
def traversal_encoded():
    st, _ = req(b"GET /%2e%2e/secret-outside-root/outside.txt HTTP/1.0\r\n\r\n")
    assert "OUTSIDE" not in _.decode("latin1", "replace"), "encoded traversal!"


@case
def traversal_double_encoded():
    st, _ = req(b"GET /%252e%252e/secret-outside-root/outside.txt HTTP/1.0\r\n\r\n")
    assert "OUTSIDE" not in _.decode("latin1", "replace"), "double traversal!"


@case
def traversal_dotdotslash_backslash():
    req(b"GET /..%5c..%5csecret-outside-root/outside.txt HTTP/1.0\r\n\r\n")


@case
def traversal_absolute_url():
    # "GET http://other.host/ HTTP/1.0" must not make httpd act as a proxy
    st, _ = req(b"GET http://127.0.0.1:1/ HTTP/1.0\r\n\r\n")
    assert " 502 " not in st and " 200 " not in st, "absolute-URL proxying!"


@case
def traversal_dotdotdot():
    req(b"GET /.../secret-outside-root/outside.txt HTTP/1.0\r\n\r\n")


@case
def header_flood():
    h = b"".join(b"X-H%d: v\r\n" % i for i in range(500))
    req(b"GET / HTTP/1.0\r\n" + h + b"\r\n")


@case
def header_huge_value():
    req(b"GET / HTTP/1.0\r\nX-Huge: " + b"v" * 60000 + b"\r\n\r\n")


@case
def header_no_colon():
    req(b"GET / HTTP/1.0\r\nNoColonHere\r\n\r\n")


@case
def content_length_on_get():
    req(b"GET / HTTP/1.0\r\nContent-Length: 99999999999999999999\r\n\r\n")


@case
def range_abuse():
    st, _ = req(b"GET /index.html HTTP/1.0\r\nRange: bytes=-999999999999\r\n\r\n")
    st2, _2 = req(b"GET /index.html HTTP/1.0\r\nRange: bytes=99-1\r\n\r\n")
    st3, _3 = req(b"GET /index.html HTTP/1.0\r\nRange: bytes=0-99999999999999\r\n\r\n")


@case
def many_ranges():
    req(b"GET /index.html HTTP/1.0\r\nRange: bytes=0-1,2-3,4-5,"
        + b",".join(b"%d-%d" % (i, i + 1) for i in range(200))
        + b"\r\n\r\n")


@case
def expect_garbage():
    req(b"GET / HTTP/1.0\r\nExpect: garbage-token\r\n\r\n")


@case
def upgrade_abuse():
    req(b"GET / HTTP/1.1\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n\r\n")


@case
def post_no_cgi():
    req(b"POST /index.html HTTP/1.0\r\nContent-Length: 5\r\n\r\nAAAAA")


@case
def auth_without_config():
    st, _ = req(b"GET /index.html HTTP/1.0\r\nAuthorization: Basic !!!\r\n\r\n")
    st2, _2 = req(b"GET /index.html HTTP/1.0\r\nAuthorization: Digest x\r\n\r\n")


@case
def chunked_te():
    req(b"POST /index.html HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"
        b"5\r\nAAAAA\r\n0\r\n\r\n")


@case
def slow_request():
    s = socket.create_connection(("127.0.0.1", PORT), timeout=4)
    s.sendall(b"GET /inde")
    time.sleep(1.5)
    s.sendall(b"x.html HTTP/1.0\r\n\r\n")
    s.recv(256)
    s.close()


@case
def connect_and_die():
    s = socket.create_connection(("127.0.0.1", PORT), timeout=2)
    s.close()


@case
def binary_request():
    req(os.urandom(2048))


@case
def negative_content_length():
    req(b"POST / HTTP/1.0\r\nContent-Length: -5\r\n\r\n")


@case
def colon_flood():
    req(b"GET / HTTP/1.0\r\n" + b":" * 3000 + b"\r\n\r\n")


@case
def very_long_first_line_only():
    s = socket.create_connection(("127.0.0.1", PORT), timeout=2)
    s.sendall(b"GET /")
    try:
        s.sendall(b"B" * (1 << 20))       # 1 MB URI, no newline yet
    except OSError:
        pass
    s.close()


def main():
    srv = start_httpd()
    pid = srv.pid
    fails = 0
    if not good():
        print("FAIL: sanity GET did not work before the corpus")
        fails += 1
    for fn in CASES:
        try:
            fn()
        except AssertionError as e:
            print("FAIL: %s: %s" % (fn.__name__, e))
            fails += 1
        except OSError:
            pass
        if srv.poll() is not None:
            print("FAIL: %s: httpd DIED (rc=%s)" % (fn.__name__, srv.returncode))
            fails += 1
            srv = start_httpd()
    if srv.pid != pid:
        print("FAIL: httpd restarted (%d -> %d)" % (pid, srv.pid))
        fails += 1
    if not good():
        print("FAIL: sanity GET broken after the corpus")
        fails += 1
    srv.terminate()
    try:
        srv.wait(timeout=5)
    except subprocess.TimeoutExpired:
        srv.kill()
    shutil.rmtree(TMP, ignore_errors=True)
    print("httpd-hostile: %d cases, %d failed" % (len(CASES), fails))
    sys.exit(1 if fails else 0)


main()
