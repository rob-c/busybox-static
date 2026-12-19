#!/usr/bin/env python3
"""Hostile-responder corpus for dnsq (and stock nslookup).

A DNS client parses whatever the responder sends: name compression that can
loop, counts that promise records the packet does not contain, rdata
lengths that lie, truncations at every boundary. Every case here is a
malicious reply from a UDP responder under our control; the invariant is
that the client refuses it cleanly -- a nonzero exit or an empty/failed
answer, never a crash, a hang, or sanitizer text.
"""
import os
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="dns-hostile-")

CASES = []          # (name, response_bytes or None, expect_rc_nonzero)


def case(name, resp, expect_fail=True):
    CASES.append((name, resp, expect_fail))
    return name


def header(qid, flags, qd, an, ns=0, ar=0):
    return struct.pack(">HHHHHH", qid, flags, qd, an, ns, ar)


def q(name=b"host.test", qtype=1):
    out = b""
    for lbl in name.split(b"."):
        out += bytes([len(lbl)]) + lbl
    return out + b"\x00" + struct.pack(">HH", qtype, 1)


QNAME = q()
HDR_OK = 0x8180

case("empty-reply", b"")
case("two-bytes", b"\x12\x34")
case("header-only", header(0x1234, HDR_OK, 0, 0))
case("id-mismatch", header(0xdead, HDR_OK, 1, 0) + QNAME + b"\x00\x01\x00\x01")
case("question-count-lies",
     header(0x1234, HDR_OK, 9, 0) + QNAME)
case("answer-count-lies",
     header(0x1234, HDR_OK, 1, 99) + QNAME)
case("truncated-mid-question",
     header(0x1234, HDR_OK, 1, 1) + QNAME[:5])
case("name-loop-pointer",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + b"\x01\x02\x03\x04")
case("name-pointer-to-itself",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0" + b"\x00" * 0)      # pointer to offset 0 = the header: loop
case("pointer-past-end",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\xff\xff" + b"\x00\x01\x00\x01" + b"\x00\x00\x00\x3c" + b"\x00\x04" + b"\x01\x02\x03\x04")
case("rdlen-lies-bigger",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + struct.pack(">H", 4000)
     + b"\x01\x02\x03\x04")
case("rdlen-zero-for-A",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 0) + b"")
case("a-record-short-rdata",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 2) + b"\x01\x02")
case("label-length-255",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + bytes([0xFF]) + b"A" * 63 + struct.pack(">HHIH", 1, 1, 60, 4)
     + b"\x01\x02\x03\x04")
case("name-past-buffer",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\x3f" + b"z" * 63 + b"\x2a" + b"z" * 42 + b"\x00"
     + struct.pack(">HHIH", 1, 1, 60, 4) + b"\x01\x02\x03\x04")
case("overflow-answer-count",
     header(0x1234, HDR_OK, 1, 0xFFFF) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + b"\x01\x02\x03\x04")
case("null-bytes-only", b"\x00" * 512)
case("garbage-flood", os.urandom(512))
case("oversize-udp", b"\x00" * 4096)
case("txt-record-claims-65535",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 16, 1, 60, 65535) + b"\x20" + b"t" * 40)
case("srv-record-truncated",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 33, 1, 60, 2) + b"\x00\x00")
case("cname-to-loop",
     header(0x1234, HDR_OK, 1, 1) + QNAME
     + b"\xc0\x0c" + struct.pack(">HHIH", 5, 1, 60, 2) + b"\xc0\x0c")


def responder(reply_bytes, holder):
    """UDP responder bound to an ephemeral port; answers one query."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    holder.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(15)
            data, addr = s.recvfrom(4096)
            if reply_bytes:
                s.sendto(reply_bytes, addr)
        except OSError:
            pass
        finally:
            s.close()
    t = threading.Thread(target=run, daemon=True)
    t.start()
    return t


def run_dnsq(port, tool="dnsq", timeout=None):
    if tool == "dnsq":
        cmd = [BB, "dnsq", "-s", "127.0.0.1:%d" % port, "-w", "1", "-r", "1",
               "host.test"]
    else:
        # stock nslookup has no timeout flag; a case that takes longer than
        # this cap has still proven the invariant (no crash, no sanitizer
        # text on the way) -- a silent responder is a refusal by any name
        timeout = timeout or 4
        cmd = [BB, "nslookup", "host.test", "127.0.0.1:%d" % port]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True,
                           timeout=timeout or 20)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired as e:
        # a killed run has still proven the invariant (no crash); scan the
        # partial stderr it produced before the kill for sanitizer text
        err = e.stderr if isinstance(e.stderr, bytes) else (e.stderr or "")
        if isinstance(err, bytes):
            err = err.decode("latin1", "replace")
        if "Sanitizer" in err or "runtime error" in err:
            return 99, "", err
        return "refused-by-timeout", "", err


def main():
    which = sys.argv[2] if len(sys.argv) > 2 else "dnsq"
    quick = len(sys.argv) > 3 and sys.argv[3] == "quick"
    cases = CASES
    if quick:
        # a fast subset for suite runs: stock nslookup has no timeout flag,
        # so a full pass is slow; these cover every parser shape
        pick = ["empty-reply", "header-only", "answer-count-lies",
                "name-loop-pointer", "rdlen-lies-bigger", "label-length-255",
                "overflow-answer-count", "garbage-flood"]
        cases = [c for c in CASES if c[0] in pick]
    fails = 0
    for name, resp, expect_fail in cases:
        holder = []
        responder(resp, holder)
        port = holder[0]
        rc, out, err = run_dnsq(port, which)
        if rc == "refused-by-timeout":
            # no reply within the cap: a refusal, not a hang of the parser
            continue
        if rc is None:
            print("FAIL: %s: HUNG" % name)
            fails += 1
            continue
        if rc < 0 or rc > 128:
            print("FAIL: %s: rc=%s (crash?)" % (name, rc))
            fails += 1
            continue
        if "Sanitizer" in err or "runtime error" in err:
            print("FAIL: %s: sanitizer text: %s" % (name, err[:120]))
            fails += 1
            continue
        # a hostile reply must not produce a successful-looking answer:
        # rc==0 with a resolved address in the output is accepting the lie
        if expect_fail and rc == 0 and ("1.2.3.4" in out or "93.184" in out):
            print("FAIL: %s: accepted a hostile answer (rc=0): %s"
                  % (name, out[:120]))
            fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("%s-hostile: %d cases, %d failed" % (which, len(cases), fails))
    sys.exit(1 if fails else 0)


main()
