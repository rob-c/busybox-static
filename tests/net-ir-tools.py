#!/usr/bin/env python3
"""Functional checks for the incident-response tool additions.

Everything here runs on loopback against the same binary under test:
the iperf client/server pair (byte counts must agree on both sides),
pscan's banner grab and host sweep, and the sniff offline modes (-F
reassembly with retransmits and gaps, -T top-talkers, LLDP decoding).
A check fails loudly; no check may hang (every subprocess is bounded).
"""
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="ir-tools-")
fails = 0
checks = 0


def check(name, cond, detail=""):
    global fails, checks
    checks += 1
    if cond:
        print("ok: %s" % name)
    else:
        fails += 1
        print("FAIL: %s %s" % (name, detail))


def run(cmd, timeout=30):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 99, "", "TIMEOUT"


def spawn(cmd):
    return subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True)


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


# ------------------------------------------------------------- iperf: TCP pair
port = free_port()
srv = spawn([BB, "iperf", "-s", "-p", str(port), "-t", "4"])
time.sleep(0.4)
rc, out, err = run([BB, "iperf", "-c", "127.0.0.1", "-p", str(port), "-t", "1"])
try:
    srv.wait(timeout=6)
    srv_out = srv.stdout.read()
except subprocess.TimeoutExpired:
    srv.kill()
    srv_out = ""
sent = rc == 0 and "Mbit/s" in out
check("iperf tcp client sent", sent, out + err)
got = "received" in srv_out and "Mbit/s" in srv_out
check("iperf tcp server received", got, srv_out)
if sent and got:
    s1 = [w for w in out.split() if w.isdigit()]
    s2 = [w for w in srv_out.split() if w.isdigit()]
    check("iperf tcp byte counts agree", s1 and s1[0] == s2[0],
          "%s vs %s" % (out[:80], srv_out[:80]))

# ------------------------------------------------------------- iperf: UDP pair
port = free_port()
srv = spawn([BB, "iperf", "-s", "-p", str(port), "-t", "4", "-u"])
time.sleep(0.4)
rc, out, err = run([BB, "iperf", "-c", "127.0.0.1", "-p", str(port),
                    "-u", "-b", "5M", "-t", "1"])
try:
    srv.wait(timeout=6)
    srv_out = srv.stdout.read()
except subprocess.TimeoutExpired:
    srv.kill()
    srv_out = ""
check("iperf udp client", rc == 0 and "datagrams" in out, out + err)
check("iperf udp server no loss",
      "0 lost (0.0%)" in srv_out, srv_out)

# ------------------------------------------------------- pscan: banner + sweep
port = free_port()
hits = []


def banner_server():
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port))
    s.listen(5)
    for _ in range(4):
        try:
            c, _ = s.accept()
        except OSError:
            return
        c.sendall(b"SSH-2.0-IRTestBanner\r\n")
        c.close()
    s.close()


t = threading.Thread(target=banner_server, daemon=True)
t.start()
time.sleep(0.3)
rc, out, err = run([BB, "pscan", "-B", "-p", str(port - 2), "-P", str(port + 2),
                    "-t", "800", "127.0.0.1", "127.0.0.1"], timeout=60)
check("pscan sweep found the port",
      rc == 0 and out.count("%d\ttcp\topen" % port) == 2, out)
check("pscan grabbed the banner",
      "SSH-2.0-IRTestBanner" in out, out)

# ---------------------------------------------------- sniff: -F and -T and LLDP

def ip4(src, dst, proto, payload, ident):
    tot = 20 + len(payload)
    h = struct.pack(">BBHHHBBH", 0x45, 0, tot, ident, 0, 64, proto, 0)
    h += bytes(int(x) for x in src.split(".")) + bytes(int(x) for x in dst.split("."))
    return h + payload


def tcp(sport, dport, seq, payload):
    h = struct.pack(">HHIIBBHHH", sport, dport, seq, 0, 5 << 4, 0x18, 8192, 0, 0)
    return h + payload


def eth(dst, src, etype, payload):
    return dst + src + struct.pack(">H", etype) + payload


MAC1 = bytes.fromhex("020000000001")
MAC2 = bytes.fromhex("020000000002")


def rec(data, sec, usec):
    return struct.pack("<IIII", sec, usec, len(data), len(data)) + data


pcap = os.path.join(TMP, "flows.pcap")
segs = [(100, b"HELLO "), (106, b"WORLD"), (100, b"HELLO "), (118, b"AFTER_GAP")]
with open(pcap, "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 262144, 1))
    for i, (seq, data) in enumerate(segs):
        pkt = eth(MAC2, MAC1, 0x0800,
                  ip4("10.0.0.1", "10.0.0.2", 6, tcp(1234, 80, seq, data), i + 1))
        f.write(rec(pkt, 1, i * 1000))
    udp = struct.pack(">HHHH", 53, 53, 12, 0) + b"ABCD"
    f.write(rec(eth(MAC2, MAC1, 0x0800,
                    ip4("10.0.0.9", "10.0.0.10", 17, udp, 99)), 1, 9000))

rc, out, err = run([BB, "sniff", "-r", pcap, "-F", "10.0.0.1:1234,10.0.0.2:80", "-q"])
check("sniff -F reassembles in order and dedupes",
      rc == 0 and "HELLO WORLD" in out and out.count("HELLO ") == 1, out)
check("sniff -F reports the gap", "bytes missing" in out, out)

rc, out, err = run([BB, "sniff", "-r", pcap, "-T", "-q"])
check("sniff -T lists top talkers",
      rc == 0 and "top-talkers" in out and "10.0.0.1 -> 10.0.0.2" in out, out)

pcap2 = os.path.join(TMP, "lldp.pcap")


def lldp_tlv(t, data):
    l = len(data)
    return bytes([(t << 1) | (l >> 8), l & 0xFF]) + data


lldp = (lldp_tlv(1, b"\x04" + b"sw-core-01") + lldp_tlv(2, b"\x03" + b"Gi0/1")
        + lldp_tlv(3, b"\x00\x78") + lldp_tlv(5, b"core.example")
        + lldp_tlv(7, b"\x14\x00") + lldp_tlv(0, b""))
with open(pcap2, "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 262144, 1))
    f.write(rec(eth(b"\x01\x80\xc2\x00\x00\x0e", MAC2, 0x88CC, lldp), 1, 0))

rc, out, err = run([BB, "sniff", "-r", pcap2])
check("sniff decodes LLDP",
      rc == 0 and "sw-core-01" in out and "Gi0/1" in out and "core.example" in out,
      out)

# ---------------------------------------------------------------------- report
import shutil
shutil.rmtree(TMP, ignore_errors=True)
print("net-ir-tools: %d checks, %d failed" % (checks, fails))
sys.exit(1 if fails else 0)
