#!/usr/bin/env python3
"""Fake NTP server for sntp tests/benchmarks.

fakentp.py PORTFILE [--offset SEC] [--delay SEC] [--kod] [--kodli3]
           [--drop-first] [--silent]
Binds 127.0.0.1:$NTPPORT (default 0, any free port), writes the port to
PORTFILE, answers each request after
--delay seconds (in a thread, so later requests are not held up), stamping
receive/transmit as now+offset. --kod answers stratum 0 RATE (LI=0);
--kodli3 answers a real-world KoD (LI=3, stratum 0). --drop-first ignores
the first request; --silent never answers (a dead server).
"""
import socket, struct, sys, threading, time

args = sys.argv[1:]
portfile = args.pop(0)
offset = 0.0; delay = 0.0; kod = False; kodli3 = False; drop_first = False
silent = False
while args:
    a = args.pop(0)
    if a == "--offset": offset = float(args.pop(0))
    elif a == "--delay": delay = float(args.pop(0))
    elif a == "--kod": kod = True
    elif a == "--kodli3": kodli3 = True
    elif a == "--drop-first": drop_first = True
    elif a == "--silent": silent = True
EPOCH = 2208988800
def ts(t):
    return struct.pack(">II", int(t) + EPOCH, int((t % 1) * 2**32))
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(__import__("os").environ.get("NTPPORT", "0"))))
open(portfile, "w").write(str(s.getsockname()[1]))
s.settimeout(30)
seen = 0
def answer(q, a, rx):
    if delay: time.sleep(delay)
    if kod or kodli3:
        b0 = 0xE4 if kodli3 else 0x24
        pkt = bytes([b0, 0, 4, 0xEC]) + b"\0" * 8 + b"RATE" + b"\0" * 8 + q[40:48] + b"\0" * 16
    else:
        tx = time.time() + offset
        pkt = bytes([0x24, 2, 4, 0xEC]) + b"\0" * 4 + struct.pack(">I", 0x100) + b"LOCL" \
            + ts(tx) + q[40:48] + ts(rx) + ts(tx)
    s.sendto(pkt, a)
while True:
    try:
        q, a = s.recvfrom(1024)
    except socket.timeout:
        break
    rx = time.time() + offset
    seen += 1
    if silent or (drop_first and seen == 1):
        continue
    threading.Thread(target=answer, args=(q, a, rx), daemon=True).start()
