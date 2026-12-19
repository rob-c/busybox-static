#!/usr/bin/env python3
"""Hostile-file corpus for sniff -r.

sniff decodes pcap files: a 24-byte header (with endianness variants),
then per-packet records whose lengths the file claims about itself, and
packet bytes whose inner headers (ethernet, VLAN stacks, IP, TCP, UDP)
lie about what follows. The corpus feeds it files that lie at every
layer. The invariant: a clean refusal or a bounded decode -- never a
crash, wedge, or sanitizer text -- and a good baseline file decodes.
"""
import os
import shutil
import struct
import subprocess
import sys
import tempfile

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="pcap-hostile-")
DLT_EN10MB = 1

CASES = []


def case(name, blob):
    CASES.append((name, blob))
    return name


def pcap_hdr(dlt=DLT_EN10MB, snaplen=262144, magic=0xa1b2c3d4):
    return struct.pack("<IHHiIII", magic, 2, 4, 0, 0, snaplen, dlt)


def rec(caplen, origlen, data):
    return struct.pack("<IIII", 1, 0, caplen, origlen) + data


def eth_ip_tcp(payload_caplen=40):
    """an ethernet frame claiming a 40-byte IP+TCP header set"""
    eth = b"\x02\x00\x00\x00\x00\x01\x02\x00\x00\x00\x00\x02\x08\x00"
    ip = bytes([0x45]) + b"\x00" * 39      # v4, ihl=5, rest zeros
    return eth + ip


def eth_ipv4_short_ihl(ihl_nibble):
    eth = b"\x02\x00\x00\x00\x00\x01\x02\x00\x00\x00\x00\x02\x08\x00"
    # ihl nibble lies (e.g. 15 = 60 bytes) but only 6 bytes of frame remain
    ip = bytes([0x40 | ihl_nibble]) + b"\x00" * 5
    return eth + ip


case("empty-file", b"")
case("one-byte", b"\x0a")
case("truncated-header-23", pcap_hdr()[:23])
case("bad-magic", struct.pack("<IHHiIII", 0xdeadbeef, 2, 4, 0, 0, 262144, 1))
case("nsec-magic",
     struct.pack("<IHHiIII", 0xa1b23c4d, 2, 4, 0, 0, 262144, 1)
     + rec(4, 4, b"\x00" * 4))
case("big-endian-magic",
     struct.pack(">IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 262144, 1)
     + rec(4, 4, b"\x00" * 4))
case("header-only-no-records", pcap_hdr())
case("record-header-truncated",
     pcap_hdr() + struct.pack("<IIII", 1, 0, 10, 10) + b"\x00" * 6)
case("record-claims-caplen-zero",
     pcap_hdr() + rec(0, 100, b""))
case("record-claims-caplen-huge",
     pcap_hdr() + struct.pack("<IIII", 1, 0, 0xFFFFFFFF, 0xFFFFFFFF))
case("record-claims-caplen-just-over-bound",
     pcap_hdr() + struct.pack("<IIII", 1, 0, (1 << 24) + 1, 100))
case("record-claims-caplen-at-bound-missing-data",
     pcap_hdr() + struct.pack("<IIII", 1, 0, 1 << 24, 100) + b"\x00" * 16)
case("origlen-huge-caplen-small",
     pcap_hdr() + rec(4, 0xFFFFFFFF, b"\x00" * 4))
case("eth-frame-14-exact", pcap_hdr() + rec(14, 14,
     b"\x02\x00\x00\x00\x00\x01\x02\x00\x00\x00\x00\x02\x08\x00"))
case("eth-frame-13-truncated",
     pcap_hdr() + rec(13, 13, b"\x02\x00\x00\x00\x00\x01\x02\x00\x00\x00\x00\x02\x08"))
case("ip-ihl-15-frame-20-bytes",
     pcap_hdr() + rec(20, 20, eth_ipv4_short_ihl(15)))
case("ip-ihl-0",
     pcap_hdr() + rec(20, 20, eth_ipv4_short_ihl(0)))
case("tcp-data-offset-lies",
     pcap_hdr() + rec(20, 20, bytes([0x45, 0, 0, 40, 0, 0, 0, 0, 64, 6, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2])))
case("vlan-stack-deep",
     pcap_hdr() + rec(14 + 8 * 4, 14 + 8 * 4,
     b"\x02\x00\x00\x00\x00\x01\x02\x00\x00\x00\x00\x02\x81\x00"
     + b"\x00\x01\x81\x00" * 3 + b"\x00\x02\x08\x00"[:4]))
case("thousand-tiny-records",
     pcap_hdr() + rec(4, 4, b"\x00\x00\x00\x00") * 1000)
case("dlt-unknown-9999",
     struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 262144, 9999)
     + rec(14, 14, b"\x02" * 14))
case("dlt-loopback",
     struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 262144, 0)
     + rec(4, 4, b"\x02\x00\x00\x00"))
case("binary-garbage-records",
     pcap_hdr() + rec(64, 64, bytes(range(256))[:64] * 1))


def main():
    fails = 0
    # good baseline: a real frame decodes
    good = pcap_hdr() + rec(54, 54, eth_ip_tcp())
    gpath = os.path.join(TMP, "good.pcap")
    with open(gpath, "wb") as f:
        f.write(good)
    p = subprocess.run([BB, "sniff", "-r", gpath, "-q"],
                      capture_output=True, timeout=20)
    if p.returncode != 0:
        print("FAIL: good-baseline: rc=%s (%s)" % (p.returncode,
              p.stderr.decode("latin1")[:80]))
        fails += 1

    for name, blob in CASES:
        path = os.path.join(TMP, "h.pcap")
        with open(path, "wb") as f:
            f.write(blob)
        try:
            p = subprocess.run([BB, "sniff", "-r", path, "-q"],
                              capture_output=True, timeout=20)
            rc, err = p.returncode, p.stderr
        except subprocess.TimeoutExpired:
            print("FAIL: %s: sniff WEDGED on a hostile file" % name)
            fails += 1
            continue
        text = err.decode("latin1", "replace")
        if "Sanitizer" in text or "runtime error" in text:
            print("FAIL: %s: sanitizer text: %s" % (name, text[:120]))
            fails += 1
            continue
        if rc < 0 or rc > 128:
            print("FAIL: %s: rc=%s (crash?)" % (name, rc))
            fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("pcap-hostile: %d cases, %d failed" % (len(CASES) + 1, fails),
          flush=True)
    sys.exit(1 if fails else 0)


main()
