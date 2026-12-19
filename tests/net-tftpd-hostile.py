#!/usr/bin/env python3
"""Hostile-client corpus for tftpd.

tftpd answers UDP requests from whoever sends them: RRQ/WRQ with a
filename, mode, and options -- all attacker-controlled. tftpd is
inetd-style (it wants the bound UDP socket on stdin, like the ftpd
corpus's TCP bridge), so the corpus runs its own UDP listener and spawns
one tftpd per request with the socket as fd 0. The invariant is the
servers' one: every hostile request is answered or ignored cleanly --
never a crash, a wedge, or sanitizer text -- and a traversal filename
must not touch anything outside the served directory.
"""
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
PORT = 24920
OP_RRQ, OP_WRQ, OP_DATA, OP_ACK, OP_ERROR, OP_OACK = 1, 2, 3, 4, 5, 6
TMP = tempfile.mkdtemp(prefix="tftpd-hostile-")
ROOT = os.path.join(TMP, "root")
os.makedirs(ROOT)
with open(os.path.join(ROOT, "pub.txt"), "w") as f:
    f.write("public file\n")

INETD = None
ERRLOG = None


def start_tftpd():
    """run tftpd the way it was designed to run: behind busybox inetd,
    which owns the UDP socket, spawns tftpd with it on fd 0, and lets it
    read the queued request -- exactly the production path (and it tests
    the inetd+tftpd pair together)."""
    global INETD, ERRLOG
    ERRLOG = open(os.path.join(TMP, "tftpd.err"), "ab")
    conf = os.path.join(TMP, "inetd.conf")
    # the user inetd setuids to must exist on THIS platform (a hardcoded
    # name broke the container runs: the service never started)
    user = subprocess.run(["id", "-un"], capture_output=True)
    user = user.stdout.decode().strip() or "nobody"
    with open(conf, "w") as f:
        f.write("%d dgram udp wait.200 %s %s tftpd -c -l %s\n"
                % (PORT, user, BB, ROOT))
    INETD = subprocess.Popen([BB, "inetd", "-f", conf],
                             stdout=ERRLOG, stderr=ERRLOG,
                             stdin=subprocess.DEVNULL)
    time.sleep(0.4)


def rrq(name, mode=b"octet", opts=()):
    out = struct.pack(">H", OP_RRQ) + name + b"\x00" + mode + b"\x00"
    for k, v in opts:
        out += k + b"\x00" + v + b"\x00"
    return out


def wrq(name, mode=b"octet"):
    return struct.pack(">H", OP_WRQ) + name + b"\x00" + mode + b"\x00"


def ask(pkt, expect_reply=True, timeout=4):
    """Send one datagram from a fresh peer port, return the first reply.
    A DATA reply gets its ACK so the child completes and exits quickly
    (its retry loop would otherwise hold inetd's wait slot for ~26 s)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    try:
        s.sendto(pkt, ("127.0.0.1", PORT))
        if expect_reply:
            try:
                first, _ = s.recvfrom(65536)
            except socket.timeout:
                return None
            if first[:2] == struct.pack(">H", OP_DATA):
                blk = struct.unpack(">H", first[2:4])[0]
                for _ in range(8):        # let the child finish and exit
                    s.sendto(struct.pack(">HH", OP_ACK, blk),
                             ("127.0.0.1", PORT))
                    try:
                        nxt, _ = s.recvfrom(65536)
                    except socket.timeout:
                        break
                    if nxt[:2] != struct.pack(">H", OP_DATA):
                        break
                    blk = struct.unpack(">H", nxt[2:4])[0]
            return first
    finally:
        s.close()


CASES = []


def case(fn):
    CASES.append(fn)
    return fn


@case
def good_get_baseline():
    r = ask(rrq(b"pub.txt"))
    assert r is not None and r[:2] == struct.pack(">H", OP_DATA) \
        and r[2:4] == struct.pack(">H", 1) and b"public file" in r, \
        "baseline RRQ must get block 1: %r" % (r[:32] if r else None)


@case
def traversal_get():
    r = ask(rrq(b"../../outside.txt"))
    assert r is None or r[:2] != struct.pack(">H", OP_DATA), \
        "traversal RRQ returned DATA: %r" % (r[:32] if r else None)


@case
def traversal_get_dotdot_url():
    r = ask(rrq(b"..%2f..%2foutside.txt"))
    assert r is None or r[:2] != struct.pack(">H", OP_DATA), \
        "encoded traversal returned DATA"


@case
def absolute_path_get():
    r = ask(rrq(b"/etc/passwd"))
    assert r is None or r[:2] != struct.pack(">H", OP_DATA), \
        "absolute-path RRQ returned DATA"


@case
def empty_filename_get():
    ask(rrq(b""))


@case
def no_mode_field():
    ask(struct.pack(">H", OP_RRQ) + b"pub.txt\x00")


@case
def huge_filename():
    ask(rrq(b"n" * 4096))


@case
def binary_garbage_rrq():
    ask(os.urandom(512), expect_reply=False)


@case
def empty_datagram():
    ask(b"", expect_reply=False)


@case
def two_byte_opcode_only():
    ask(struct.pack(">H", OP_RRQ), expect_reply=False)


@case
def wrong_opcode():
    ask(struct.pack(">H", 99) + b"junk", expect_reply=False)


@case
def mode_flood():
    ask(rrq(b"pub.txt", mode=b"m" * 500))


@case
def option_flood():
    ask(rrq(b"pub.txt", opts=[(b"opt%d" % i, b"v") for i in range(200)]),
        expect_reply=False)


@case
def blksize_garbage_option():
    r = ask(rrq(b"pub.txt", opts=[(b"blksize", b"abc")]))
    assert r is None or r[:2] in (
        struct.pack(">H", OP_ERROR), struct.pack(">H", OP_DATA),
        struct.pack(">H", OP_OACK)), "unexpected reply %r" % (r[:4],)


@case
def traversal_put():
    r = ask(wrq(b"../../pwned.txt"), expect_reply=False)
    if r:      # an ACK or ERROR is fine; either way nothing may be written
        pass
    time.sleep(0.3)
    assert not os.path.exists(os.path.join(TMP, "pwned.txt")), \
        "traversal WRQ wrote outside the root!"
    assert not os.path.exists("/pwned.txt"), "traversal WRQ wrote to /!"


@case
def traversal_put_encoded():
    ask(wrq(b"..%2fpwned2.txt"), expect_reply=False)
    time.sleep(0.3)
    assert not os.path.exists(os.path.join(TMP, "pwned2.txt")), \
        "encoded traversal WRQ wrote outside the root!"


@case
def put_absolute_path():
    ask(wrq(b"/tmp/pwned3.txt"), expect_reply=False)
    time.sleep(0.3)
    assert not os.path.exists("/tmp/pwned3.txt"), \
        "absolute-path WRQ escaped the root!"


@case
def wrq_huge_filename():
    ask(wrq(b"w" * 4096), expect_reply=False)


@case
def rrq_storm():
    """100 rapid hostile requests: inetd's wait mode serializes the tftpd
    spawns, and a good RRQ still gets served once the queue drains."""
    for i in range(100):
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.settimeout(0.2)
            s.sendto(rrq(b"n%d" % i), ("127.0.0.1", PORT))
            s.close()
        except OSError:
            pass
    r = None
    deadline = time.time() + 15
    while time.time() < deadline:
        r = ask(rrq(b"pub.txt"), timeout=3)
        if r is not None:
            break
        time.sleep(0.5)          # let the queued storm drain first
    assert r is not None and r[:2] == struct.pack(">H", OP_DATA), \
        "server stopped serving after a request storm"


def main():
    start_tftpd()
    fails = 0
    for fn in CASES:
        try:
            fn()
        except AssertionError as e:
            print("FAIL: %s: %s" % (fn.__name__, e), flush=True)
            fails += 1
        except OSError as e:
            print("FAIL: %s: OSError %s" % (fn.__name__, e), flush=True)
            fails += 1
        if INETD.poll() is not None:
            print("FAIL: %s: the inetd+tftpd pair DIED (rc=%s)"
                  % (fn.__name__, INETD.returncode), flush=True)
            fails += 1
            start_tftpd()
    time.sleep(0.5)
    rc = INETD.poll()
    if rc is None:
        INETD.terminate()
        try:
            INETD.wait(timeout=5)
        except subprocess.TimeoutExpired:
            INETD.kill()
            print("FAIL: the inetd+tftpd pair wedged", flush=True)
            fails += 1
    elif rc not in (0, None):
        print("FAIL: inetd exited rc=%s" % rc, flush=True)
        fails += 1
    try:
        ERRLOG.close()
        with open(os.path.join(TMP, "tftpd.err"), "rb") as f:
            err = f.read()
    except OSError:
        err = b""
    if b"Sanitizer" in err or b"runtime error" in err:
        print("FAIL: sanitizer text from the pair: %s" % err[:160],
              flush=True)
        fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    for pth in ("/pwned.txt", "/tmp/pwned3.txt"):
        if os.path.exists(pth):
            os.unlink(pth)
            print("FAIL: leftover %s" % pth, flush=True)
            fails += 1
    print("tftpd-hostile: %d cases, %d failed" % (len(CASES), fails),
          flush=True)
    sys.exit(1 if fails else 0)


main()
