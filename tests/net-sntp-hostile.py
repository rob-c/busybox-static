#!/usr/bin/env python3
"""Hostile-responder corpus for sntp.

sntp parses a UDP reply from a server the operator named. The reply parser
is small (a 48-byte packet), which is exactly why it gets the same proof as
the big parsers: wrong lengths, truncated datagrams, hostile flags
(the Kiss-o'-Death), and oversized datagrams must all come back as a clean
refusal, never a crash or a wrong-but-confident answer.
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

CASES = []


def case(name, resp):
    CASES.append((name, resp))
    return name


def ntp(flags=0x1c, stratum=2, refid=b"\x47\x50\x53", payload_len=48):
    # flags/ver/mode byte, stratum, poll, precision, then zeros
    p = bytearray(48)
    p[0] = 0x24          # LI=0, VN=4, Mode=4 (server)
    p[1] = stratum
    p[2] = 6             # poll
    p[3] = 0xEC          # precision
    if refid:
        p[4:8] = refid
    p[8:16] = struct.pack(">Q", 0)
    p[16:24] = struct.pack(">Q", 0)
    # transmit (seconds + fraction)
    now = int(time.time())
    p[40:48] = struct.pack(">II", now, 0x80000000)
    return bytes(p[:payload_len])


case("ok-baseline", "ECHO_OK")              # must SUCCEED (sanity)
case("short-16-bytes", ntp(payload_len=16))
case("short-47", ntp(payload_len=47))
case("long-4096", ntp() + b"\x00" * (4096 - 48))
case("empty", b"")
case("one-byte", b"\x00")
case("stratum-zero-kiss", ntp(stratum=0, refid=b"RATE"))
case("stratum-15", ntp(stratum=15))
case("stratum-255", ntp(stratum=255))
case("mode-client", bytes(bytearray(ntp())[:1]) and bytes([0x23]) + ntp()[1:])
case("mode-broadcast", bytes([0x25]) + ntp()[1:])
case("version-0", bytes([0x04]) + ntp()[1:])
case("version-7", bytes([0x3c]) + ntp()[1:])
case("leap-alarm", bytes([0xc4]) + ntp()[1:])
case("all-ones", b"\xff" * 48)
case("garbage", os.urandom(48))
case("garbage-long", os.urandom(1000))
case("zero-packet", b"\x00" * 48)
case("binary-flood", os.urandom(2048))


def responder(reply, holder):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    holder.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(20)
            for _ in range(2):        # sntp may retry
                data, addr = s.recvfrom(4096)
                if reply == "ECHO_OK":
                    # a WELL-FORMED reply echoes the query's transmit
                    # timestamp into the originate field (RFC 4330 -- sntp
                    # enforces this, which is exactly the sanity we want)
                    r = bytearray(48)
                    r[0] = 0x24
                    r[1] = 2
                    r[2] = 6
                    r[3] = 0xEC
                    r[4:8] = b"GPS"
                    r[24:32] = data[40:48]        # originate = our transmit
                    r[32:40] = data[40:48]        # receive
                    r[40:48] = data[40:48]        # transmit
                    s.sendto(bytes(r), addr)
                elif reply:
                    s.sendto(reply, addr)
        except OSError:
            pass
        finally:
            s.close()
    threading.Thread(target=run, daemon=True).start()


def main():
    fails = 0
    for name, resp in CASES:
        holder = []
        responder(resp, holder)
        port = holder[0]
        try:
            p = subprocess.run(
                [BB, "sntp", "-p", str(port), "-w", "1", "-r", "1", "127.0.0.1"],
                capture_output=True, text=True, timeout=30)
            rc, out, err = p.returncode, p.stdout, p.stderr
        except subprocess.TimeoutExpired:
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
        if name == "ok-baseline":
            if rc != 0:
                print("FAIL: sanity: a good reply must be accepted (rc=%s)" % rc)
                fails += 1
        # every hostile reply must either fail or clearly not present a time
        elif rc == 0 and any(c.isdigit() for c in out) and ":" in out \
                and "refused" not in out and "invalid" not in out.lower() \
                and "unsynchronized" not in out.lower() and "kiss" not in out.lower() \
                and "rate" not in out.lower():
            # a confident-looking time from a hostile packet is the failure
            if name not in ("ok-baseline",):
                print("FAIL: %s: accepted hostile reply as a time: [%s]"
                      % (name, out.strip()[:80]))
                fails += 1
    print("sntp-hostile: %d cases, %d failed" % (len(CASES), fails))
    sys.exit(1 if fails else 0)


main()
