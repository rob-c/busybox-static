#!/usr/bin/env python3
"""Hostile-server corpus for tftp.

tftp parses UDP datagrams from whatever answers its request: OACK options,
DATA blocks with numbers, ERROR packets with codes and text. The corpus is
a hostile responder for the client's RRQ. The invariant: a hostile reply
is refused cleanly -- nonzero exit or a bounded, silent failure -- and a
GOOD baseline transfer still succeeds, so the refusals are proven not to
be a broken client. No crash, no wedge, no sanitizer text.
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
TMP = tempfile.mkdtemp(prefix="tftp-hostile-")

OP_RRQ, OP_WRQ, OP_DATA, OP_ACK, OP_ERROR, OP_OACK = 1, 2, 3, 4, 5, 6


def responder(make_reply, holder, count=8):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    holder.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(30)
            for i in range(count):
                data, addr = s.recvfrom(2048)
                try:
                    reply, keep = make_reply(i, data, addr)
                except Exception:
                    break
                if reply:
                    s.sendto(reply, addr)
                if not keep:
                    break
        except OSError:
            pass
        finally:
            s.close()
    threading.Thread(target=run, daemon=True).start()


def run_tftp(port, extra=(), timeout=15):
    out = os.path.join(TMP, "dl-%d" % port)
    try:
        p = subprocess.run(
            [BB, "tftp", "-g", "-r", "f.txt", "-l", out,
             "127.0.0.1", str(port)] + list(extra),
            capture_output=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr, out
    except subprocess.TimeoutExpired:
        return None, b"", b"<timeout>", out


CASES = []


def case(name, make_reply, expect="fail", extra=()):
    CASES.append((name, make_reply, expect, extra))
    return name


def data_pkt(blk, payload):
    return struct.pack(">HH", OP_DATA, blk) + payload


def err_pkt(code, msg=b""):
    return struct.pack(">HH", OP_ERROR, code) + msg


def oack(opts):
    out = struct.pack(">H", OP_OACK)
    for k, v in opts:
        out += k + b"\x00" + v + b"\x00"
    return out


# ------------------------------------------------------------- the baseline
def good_server(i, data, addr):
    if i == 0:
        return data_pkt(1, b"GOOD-DATA\n"), True
    return None, False


case("good-baseline", good_server, expect="ok")

# ------------------------------------------------------------- hostile replies
case("no-reply",
     lambda i, d, a: (None, True) if i == 0 else (None, False),
     expect="fail")
case("error-code-0", lambda i, d, a: (err_pkt(0, b"unset"), False))
case("error-code-1", lambda i, d, a: (err_pkt(1, b"file not found"), False))
case("error-code-7", lambda i, d, a: (err_pkt(7, b"no such user"), False))
case("error-code-99",
     lambda i, d, a: (err_pkt(99, b"made up code"), False))
case("error-empty-message", lambda i, d, a: (err_pkt(1, b""), False))
case("error-no-nul-terminator",
     lambda i, d, a: (err_pkt(1, b"unterminated"), False))
case("error-huge-message",
     lambda i, d, a: (err_pkt(1, b"X" * 2000), False))
case("two-byte-packet",
     lambda i, d, a: (struct.pack(">H", OP_DATA), False))
case("three-byte-packet",
     lambda i, d, a: (struct.pack(">H", OP_DATA) + b"\x01", False))
case("empty-datagram", lambda i, d, a: (b"", False))
case("data-block-0", lambda i, d, a: (data_pkt(0, b"bogus"), False))
case("data-block-skip-ahead",
     lambda i, d, a: (data_pkt(5, b"skip"), False))
case("data-block-wrap",
     lambda i, d, a: (data_pkt(0xFFFF, b"wrap"), False))
case("data-oversized-payload",
     lambda i, d, a: (data_pkt(1, b"Z" * 2000), False))
case("oack-unrequested",
     lambda i, d, a: (oack([(b"blksize", b"8192")]), False))
case("oack-blksize-garbage",
     lambda i, d, a: (oack([(b"blksize", b"abc")]), False),
     extra=("-b", "1024"))
case("oack-blksize-zero",
     lambda i, d, a: (oack([(b"blksize", b"0")]), False),
     extra=("-b", "1024"))
case("oack-blksize-huge",
     lambda i, d, a: (oack([(b"blksize", b"99999999999")]), False),
     extra=("-b", "1024"))
case("oack-blksize-hex",
     lambda i, d, a: (oack([(b"blksize", b"0x400")]), False),
     extra=("-b", "1024"))
case("oack-no-terminator",
     lambda i, d, a: (struct.pack(">H", OP_OACK) + b"blksize\x001024",
                      False),
     extra=("-b", "1024"))
case("oack-empty",
     lambda i, d, a: (struct.pack(">H", OP_OACK), False),
     extra=("-b", "1024"))
case("oack-flood-of-options",
     lambda i, d, a: (oack([(b"opt%d" % k, b"v") for k in range(200)]),
                      False),
     extra=("-b", "1024"))
case("tsize-huge",
     lambda i, d, a: (oack([(b"blksize", b"1024"),
                            (b"tsize", b"999999999999999999999")]), False),
     extra=("-b", "1024"))
case("tsize-negative",
     lambda i, d, a: (oack([(b"blksize", b"1024"),
                            (b"tsize", b"-1")]), False),
     extra=("-b", "1024"))
case("unknown-opcode",
     lambda i, d, a: (struct.pack(">H", 99) + b"junk", False))
case("opcode-flood",
     lambda i, d, a: ((struct.pack(">H", 42) + b"j" * 500, True)
                      if i < 6 else (None, False)))
case("data-after-oack-out-of-order",
     lambda i, d, a: (data_pkt(2, b"second"), False),
     extra=("-b", "1024"))


def main():
    fails = 0
    for name, make_reply, expect, extra in CASES:
        holder = []
        responder(make_reply, holder)
        rc, out, err, outfile = run_tftp(holder[0], extra)
        text = err.decode("latin1", "replace")
        if "Sanitizer" in text or "runtime error" in text:
            print("FAIL: %s: sanitizer text: %s" % (name, text[:120]))
            fails += 1
            continue
        if rc is None:
            print("FAIL: %s: tftp HUNG" % name)
            fails += 1
            continue
        if rc < 0 or rc > 128:
            print("FAIL: %s: rc=%s (crash?)" % (name, rc))
            fails += 1
            continue
        if expect == "ok":
            if rc != 0 or not os.path.exists(outfile) \
                    or open(outfile, "rb").read() != b"GOOD-DATA\n":
                print("FAIL: %s: a good server transfer broke (rc=%s)" %
                      (name, rc))
                fails += 1
        else:
            # a refused transfer must not leave a file claiming success
            if rc == 0 and os.path.exists(outfile) \
                    and os.path.getsize(outfile) > 0:
                print("FAIL: %s: tftp reported success on a hostile reply"
                      % name)
                fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("tftp-hostile: %d cases, %d failed" % (len(CASES), fails),
          flush=True)
    sys.exit(1 if fails else 0)


main()
