#!/usr/bin/env python3
"""Hostile-responder corpus for `dig +trace` (the delegation walk in nslookup).

The walk starts at the server given with @server, so the whole conversation
is scripted on one loopback address: the walk always re-queries the same
name, so the Nth query for the qname gets the Nth scripted reply (list
values are consumed in order; scalar values answer every time; a qname with
no entry gets silence). macOS only binds 127.0.0.1 on loopback, which is
also why the walk correctly allows referrals that point back at the server
just asked -- the depth cap is the real loop guard. The invariant: the walk
terminates on its own with the right verdict, never a crash, hang, or
sanitizer text.
"""
import socket
import struct
import subprocess
import sys
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
QNAME = "www.example.test"

# ---------------------------------------------------------------- wire format

def labels(name):
    if name in ("", "."):
        return b"\x00"
    out = b""
    for lbl in name.rstrip(".").split("."):
        out += bytes([len(lbl)]) + lbl.encode()
    return out + b"\x00"

def ptr(offset):
    return b"\xc0" + bytes([offset])

def parse_query(data):
    """(qid, question_bytes, qname_str, qtype) from a query datagram."""
    qid = struct.unpack(">H", data[0:2])[0]
    i = 12
    parts = []
    while data[i] != 0:
        parts.append(data[i + 1:i + 1 + data[i]].decode("latin1"))
        i += 1 + data[i]
    i += 1
    qtype = struct.unpack(">H", data[i:i + 2])[0]
    i += 4
    return qid, data[12:i], ".".join(parts), qtype

def rr(owner, rtype, ttl, rdata):
    if isinstance(owner, int):
        own = ptr(owner)
    elif isinstance(owner, bytes):
        own = owner
    else:
        own = labels(owner)
    return own + struct.pack(">HHI", rtype, 1, ttl) + struct.pack(">H", len(rdata)) + rdata

def reply(qid, question, an=(), ns=(), ar=(), rcode=0, aa=False):
    flags = 0x8000 | (0x0400 if aa else 0) | rcode
    hdr = struct.pack(">HHHHHH", qid, flags, 1, len(an), len(ns), len(ar))
    return hdr + question + b"".join(an) + b"".join(ns) + b"".join(ar)

def a_rdata(ip):
    return bytes(int(x) for x in ip.split("."))

# ------------------------------------------------------------------ builders

def refer(qid, question, owner, ns_name, glue_ip, extra_ns=0):
    """Referral: NS set in authority, A glue in additional."""
    auth = [rr(owner, 2, 86400, labels(ns_name))]
    addl = []
    if glue_ip is not None:
        addl.append(rr(ns_name, 1, 86400, a_rdata(glue_ip)))
    for k in range(extra_ns):
        nm = "n%d.%s" % (k, ns_name)
        auth.append(rr(owner, 2, 86400, labels(nm)))
        if glue_ip is not None:
            addl.append(rr(nm, 1, 86400, a_rdata(glue_ip)))
    return reply(qid, question, ns=auth, ar=addl)

def answer_a(qid, question, ip, owner=ptr(12)):
    return reply(qid, question, an=[rr(owner, 1, 300, a_rdata(ip))], aa=True)

def soa_negative(qid, question, rcode):
    soa = labels("ns.ro.test") + labels("host.ro.test") + struct.pack(">IIIII", 1, 2, 3, 4, 5)
    return reply(qid, question, ns=[rr(12, 6, 300, soa)], rcode=rcode, aa=True)

def runt(qid, question):
    return struct.pack(">HH", qid, 0x8000) + b"\x01\x02"

def wrong_id(qid, question):
    return answer_a(qid ^ 0xFFFF, question, "93.184.216.34")

def lying_glue(qid, question):
    # A glue with a lying rdlen (3): must be skipped, and the fallback must
    # then ask for the NS's A record -- which this server refuses (SERVFAIL).
    bad = labels("a.nic.test") + struct.pack(">HHI", 1, 1, 300) + struct.pack(">H", 3) + b"\x7f\x00\x00"
    return reply(qid, question, ns=[rr("test.", 2, 86400, labels("a.nic.test"))], ar=[bad])

def servfail(qid, question):
    return reply(qid, question, rcode=2)

def ns_count_lies(qid, question):
    # Authority claims 3 NS records but the packet ends mid-record.
    hdr = struct.pack(">HHHHHH", qid, 0x8000, 1, 0, 3, 0)
    return hdr + question + labels("test.") + struct.pack(">HHI", 2, 1, 300) + b"\x00\x04"

def cname_answer(qid, question):
    return reply(qid, question,
                 an=[rr(ptr(12), 5, 300, labels("real.example.test")),
                     rr("real.example.test", 1, 300, a_rdata("93.184.216.35"))],
                 aa=True)

# ---------------------------------------------------------------------- cases
# Role script values: a list = one handler per query in order (silence when
# exhausted); anything else = answers every query for that qname.

CASES = []

def case(name, script, expect_rc, contains=(), not_contains=()):
    CASES.append((name, script, expect_rc, contains, not_contains))

case("good-walk", {
    QNAME: [
        lambda qid, q: refer(qid, q, "test.", "a.nic.test", "127.0.0.1"),
        lambda qid, q: refer(qid, q, "example.test.", "ns1.example.test", "127.0.0.1"),
        lambda qid, q: answer_a(qid, q, "93.184.216.34"),
    ],
}, expect_rc=0, contains=("93.184.216.34", "IN\tNS\ta.nic.test", "ns1.example.test"))

case("direct-answer-no-referral", {
    QNAME: lambda qid, q: answer_a(qid, q, "192.0.2.7"),
}, expect_rc=0, contains=("192.0.2.7",), not_contains=("IN\tNS",))

case("self-referral-forever", {
    QNAME: lambda qid, q: refer(qid, q, "test.", "self.test.", "127.0.0.1"),
}, expect_rc=1, contains=("after 16 referrals",), not_contains=("93.184",))

case("glueless-resolved-via-ns-a", {
    QNAME: [
        lambda qid, q: refer(qid, q, "test.", "a.nic.test", None),
        lambda qid, q: refer(qid, q, "example.test.", "ns1.example.test", "127.0.0.1"),
        lambda qid, q: answer_a(qid, q, "93.184.216.34"),
    ],
    "a.nic.test": lambda qid, q: answer_a(qid, q, "127.0.0.1", owner="a.nic.test"),
}, expect_rc=0, contains=("93.184.216.34",))

case("nxdomain-soa-only", {
    QNAME: lambda qid, q: soa_negative(qid, q, 3),
}, expect_rc=1, contains=("NXDOMAIN", "no answer and no referral"), not_contains=("93.184",))

case("nodata-soa-only", {
    QNAME: lambda qid, q: soa_negative(qid, q, 0),
}, expect_rc=1, contains=("NOERROR", "no answer and no referral"), not_contains=("93.184",))

case("lying-glue-rdlen", {
    QNAME: lying_glue,
    "a.nic.test": servfail,
}, expect_rc=1, contains=("no address for nameserver",), not_contains=("93.184",))

case("dead-glue-port", {
    QNAME: lambda qid, q: refer(qid, q, "test.", "a.nic.test", "127.0.0.9"),
}, expect_rc=1, contains=("no reply from 127.0.0.9",), not_contains=("93.184",))

case("runt-reply-ignored", {
    QNAME: runt,
}, expect_rc=1, contains=("no reply from 127.0.0.1",), not_contains=("93.184",))

case("wrong-id-ignored", {
    QNAME: wrong_id,
}, expect_rc=1, contains=("no reply from 127.0.0.1",), not_contains=("93.184.216.34",))

case("ns-count-lies-truncated", {
    QNAME: ns_count_lies,
}, expect_rc=1, contains=("Can't parse",), not_contains=("93.184",))

case("many-ns-referral", {
    QNAME: [
        lambda qid, q: refer(qid, q, "test.", "a.nic.test", "127.0.0.1", extra_ns=9),
        lambda qid, q: answer_a(qid, q, "192.0.2.99"),
    ],
}, expect_rc=0, contains=("n8.a.nic.test", "192.0.2.99"))

case("cname-chain-answer", {
    QNAME: cname_answer,
}, expect_rc=0, contains=("real.example.test",))

# ------------------------------------------------------------------- machinery

def serve(script, port, deadline):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", port))
    s.settimeout(0.2)
    counters = {}

    def run():
        end = time.time() + deadline
        while time.time() < end:
            try:
                data, raddr = s.recvfrom(4096)
            except socket.timeout:
                continue
            except OSError:
                return
            try:
                qid, question, qname, qtype = parse_query(data)
            except (IndexError, struct.error):
                continue
            entry = script.get(qname)
            if entry is None:
                continue
            if isinstance(entry, list):
                k = counters.get(qname, 0)
                counters[qname] = k + 1
                if k >= len(entry):
                    continue  # script exhausted: silence
                handler = entry[k]
            else:
                handler = entry
            try:
                resp = handler(qid, question)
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
    for name, script, expect_rc, contains, not_contains in CASES:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
        probe.close()
        serve(script, port, deadline=15)
        cmd = [BB, "dig", "+trace", "+time=1", "+tries=1",
               "-p", str(port), "@127.0.0.1", QNAME]
        try:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
            rc, out, err = p.returncode, p.stdout, p.stderr
        except subprocess.TimeoutExpired as e:
            out = e.stdout if isinstance(e.stdout, str) else ""
            err = e.stderr if isinstance(e.stderr, str) else ""
            if "Sanitizer" in err or "runtime error" in err:
                print("FAIL: %s: sanitizer text: %s" % (name, err[:120]))
                fails += 1
            else:
                print("FAIL: %s: HUNG (10s)" % name)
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
            print("FAIL: %s: rc=%d, want %s; out: %s" % (name, rc, expect_rc, out[:160]))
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
    print("net-trace-hostile: %d cases, %d failed" % (len(CASES), fails))
    sys.exit(1 if fails else 0)

main()
