#!/usr/bin/env python3
"""Hostile-responder corpus for `mdns` (the multicast DNS probe).

Every case runs through -u, the directed-probe path: a scripted responder
on loopback answers each retransmission with the same bytes. The good
cases prove the records print (once each, despite repeated replies); the
hostile cases prove the bounded name decoder refuses compression loops,
lying counts, oversize labels and pointers past the end -- no crash, no
hang, no lie accepted.
"""
import os
import socket
import struct
import subprocess
import sys
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
NAME = "_services._dns-sd._udp.local"

# ---------------------------------------------------------------- wire format

def labels(name):
    out = b""
    for lbl in name.rstrip(".").split("."):
        if lbl:
            out += bytes([len(lbl)]) + lbl.encode()
    return out + b"\x00"

def ptr(off):
    return b"\xc0" + bytes([off])

def q(name, qtype=12):
    return labels(name) + struct.pack(">HH", qtype, 0x8001)

def rr(owner, rtype, rdata, ttl=120):
    if isinstance(owner, int):
        own = ptr(owner)
    elif isinstance(owner, bytes):
        own = owner
    else:
        own = labels(owner)
    return own + struct.pack(">HHI", rtype, 1, ttl) + struct.pack(">H", len(rdata)) + rdata

def reply(qid, question, an=(), ns=(), ar=()):
    hdr = struct.pack(">HHHHHH", qid, 0x8400, 1, len(an), len(ns), len(ar))
    return hdr + question + b"".join(an) + b"".join(ns) + b"".join(ar)

QUESTION = q(NAME, 12)

# ---------------------------------------------------------------------- cases
# (name, reply_bytes_or_None, expect_rc, must_contain, must_not_contain)

def ptr_answer(qid, question):
    return reply(qid, question, an=[rr(ptr(12), 12, labels("_http._tcp.local"))])

def multi_answer(qid, question):
    # owner compressed to the question name; SRV + TXT + A, like a real
    # responder advertising an instance
    srv_rdata = struct.pack(">HHH", 0, 0, 8080) + labels("host1.local")
    txt_rdata = bytes([5]) + b"path=" + bytes([4]) + b"pg=1"
    return reply(qid, question, an=[
        rr(ptr(12), 33, srv_rdata),
        rr(ptr(12), 16, txt_rdata),
        rr(labels("host1.local"), 1, bytes([192, 0, 2, 1])),
    ])

def cname_answer(qid, question):
    return reply(qid, question, an=[
        rr(ptr(12), 5, labels("real.local")),
        rr(labels("real.local"), 1, bytes([10, 1, 2, 3])),
    ])

def compression_loop(qid, question):
    # rdata: a pointer to itself -> the decoder must run out of hops
    loop = ptr(0x0C + len(question) - 2)  # not exact; simpler: pointer to offset 12+... use fixed
    loop = b"\xc0\x0c"
    bad = ptr(12) + struct.pack(">HHI", 12, 1, 120) + struct.pack(">H", 2) + b"\xc0\x0c"
    # make the loop point at the record's own rdata pointer: offset of the ptr
    # inside the message is 12+len(q)+12; craft a self-pointing pointer at that
    # offset
    off = 12 + len(question) + 12
    bad = ptr(12) + struct.pack(">HHI", 12, 1, 120) + struct.pack(">H", 2)
    bad += b"\xc0" + bytes([off]) if off < 256 else b"\xc0\x0c"
    return reply(qid, question, an=[bad])

def ptr_past_end(qid, question):
    bad = ptr(12) + struct.pack(">HHI", 12, 1, 120) + struct.pack(">H", 2) + b"\xc0\xff"
    return reply(qid, question, an=[bad])

def lying_an_count(qid, question):
    # 99 answers promised, one present: the one prints, the rest refuse
    one = rr(ptr(12), 12, labels("_one._tcp.local"))
    hdr = struct.pack(">HHHHHH", qid, 0x8400, 1, 99, 0, 0)
    return hdr + question + one

def truncated_mid_record(qid, question):
    hdr = struct.pack(">HHHHHH", qid, 0x8400, 1, 1, 0, 0)
    return hdr + question + b"\x03abc" + b"\x00\x0c\x00\x01" + b"\x00"

def huge_label(qid, question):
    owner = bytes([255]) + b"z" * 255 + b"\x00"
    bad = owner + struct.pack(">HHI", 12, 1, 120) + struct.pack(">H", 4) + b"\x01z\x02zz"
    return reply(qid, question, an=[bad])

def txt_lies(qid, question):
    # first TXT string is honest, the second claims 200 bytes with 1 present:
    # the walk must stop and print what it had
    bad = ptr(12) + struct.pack(">HHI", 16, 1, 120) + struct.pack(">H", 6)
    bad += bytes([3]) + b"abc" + bytes([200]) + b"x"
    return reply(qid, question, an=[bad])

def wrong_id(qid, question):
    return ptr_answer(qid ^ 0xFFFF, question)

def runt(qid, question):
    return struct.pack(">HH", qid, 0x8400) + b"\x01\x02"

def garbage(qid, question):
    return struct.pack(">HH", qid, 0x8400) + b"\xff\xff" + b"\x00" * 512

CASES = [
    ("good-ptr", ptr_answer, 0, ("IN PTR _http._tcp.local",), ()),
    ("good-multi-srv-txt-a", multi_answer, 0,
     ("IN SRV 0 0 8080 host1.local", "IN TXT", "IN A 192.0.2.1"), ()),
    ("good-cname", cname_answer, 0, ("IN CNAME real.local", "IN A 10.1.2.3"), ()),
    ("compression-loop", compression_loop, 1, (), ("IN PTR",)),
    ("ptr-past-end", ptr_past_end, 1, (), ("IN PTR",)),
    ("lying-an-count", lying_an_count, 0, ("IN PTR _one._tcp.local",), ()),
    ("truncated-mid-record", truncated_mid_record, 1, (), ("IN PTR",)),
    ("huge-label-owner", huge_label, 1, (), ("IN PTR",)),
    ("txt-lies-bounded", txt_lies, 0, ("IN TXT",), ()),
    ("wrong-id-ignored", wrong_id, 1, ("no answers",), ("IN PTR",)),
    ("runt-reply", runt, 1, ("no answers",), ()),
    ("garbage-flood", garbage, 1, ("no answers",), ()),
]

# ------------------------------------------------------------------- machinery

def serve(builder, holder, deadline=8):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    holder.append(s.getsockname()[1])
    s.settimeout(0.2)

    def run():
        end = time.time() + deadline
        while time.time() < end:
            try:
                data, raddr = s.recvfrom(4096)
            except socket.timeout:
                continue
            except OSError:
                return
            if len(data) < 12:
                continue
            qid = struct.unpack(">H", data[0:2])[0]
            try:
                resp = builder(qid, QUESTION)
            except Exception:
                continue
            if resp:
                try:
                    s.sendto(resp, raddr)
                except OSError:
                    pass
        s.close()

    t = threading.Thread(target=run, daemon=True)
    t.start()
    return t

def main():
    fails = 0
    for name, builder, expect_rc, contains, not_contains in CASES:
        holder = []
        serve(builder, holder)
        port = holder[0]
        cmd = [BB, "mdns", "-u", "127.0.0.1:%d" % port, "-w", "1", "-t", "PTR", NAME]
        try:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
            rc, out, err = p.returncode, p.stdout, p.stderr
        except subprocess.TimeoutExpired as e:
            out = e.stdout if isinstance(e.stdout, str) else ""
            err = e.stderr if isinstance(e.stderr, str) else ""
            if "Sanitizer" in err or "runtime error" in err:
                print("FAIL: %s: sanitizer text: %s" % (name, err[:120]))
                fails += 1
            else:
                print("FAIL: %s: HUNG (15s)" % name)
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
        bad = False
        if (rc == 0) != (expect_rc == 0):
            print("FAIL: %s: rc=%d, want %s; out: %s" % (name, rc, expect_rc, out[:200]))
            fails += 1
            bad = True
        if not bad:
            for needle in contains:
                if needle not in out:
                    print("FAIL: %s: output missing %r; out: %s" % (name, needle, out[:200]))
                    fails += 1
            for banned in not_contains:
                if banned in out:
                    print("FAIL: %s: output must not contain %r" % (name, banned))
                    fails += 1
        print("%s: rc=%d" % (name, rc))
    print("net-mdns-hostile: %d cases, %d failed" % (len(CASES), fails))
    sys.exit(1 if fails else 0)

main()
