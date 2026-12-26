#!/usr/bin/env bash
# Comprehensive automated test suite for complex partial-failure DHCPv4 & DHCPv6
# diagnostics, PCAP DORA forensics, split-brain multi-server diffing, live host
# auditing, and surgical component remediation (`dhcpprobe` / `dhcpdiag` / `addr dhcp`).
set -u

BB="${1:-./dist/darwin-arm64/bin/busybox}"
if [ ! -x "$BB" ]; then
    echo "FAIL: busybox binary not found/executable: $BB" >&2
    exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-dhcpdiag.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ok()   { PASS=$((PASS + 1)); printf "  [PASS] %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  [FAIL] %s\n" "$1"; [ -n "${2:-}" ] && printf "         %s\n" "$2"; }

assert_contains() {
    local name="$1" hay="$2" needle="$3"
    if printf '%s' "$hay" | grep -Fq -- "$needle"; then
        ok "$name"
    else
        fail "$name" "missing '$needle' in: $(printf '%s' "$hay" | head -c 320)"
    fi
}

assert_not_contains() {
    local name="$1" hay="$2" needle="$3"
    if ! printf '%s' "$hay" | grep -Fq -- "$needle"; then
        ok "$name"
    else
        fail "$name" "unexpected '$needle' in output"
    fi
}

echo "=== BusyBox Complex DHCPv4/DHCPv6 Diagnostics & Fix Test Suite ==="
echo "Binary: $BB"

# Generate all synthetic test packets + PCAP in one fast python3 pass
python3 - "$TMP" <<'PY'
import os, socket, struct, sys

out_dir = sys.argv[1]

def mk_dhcp4(msg_type=2, xid=0x11223344, yiaddr="10.10.1.50", siaddr="10.10.1.1",
             giaddr="0.0.0.0", server_id="10.10.1.1", mask="255.255.255.0",
             routers=("10.10.1.1",), dns=("10.10.1.53", "1.1.1.1"),
             domain="corp.internal", lease=3600, t1=None, t2=None, mtu=None,
             bcast=None, opt121=None, opt119=None, opt82=None, opt108=None,
             nak_msg=None, op=2):
    pkt = bytearray(240)
    pkt[0] = op; pkt[1] = 1; pkt[2] = 6
    pkt[4:8] = struct.pack("!I", xid)
    pkt[16:20] = socket.inet_aton(yiaddr)
    pkt[20:24] = socket.inet_aton(siaddr)
    pkt[24:28] = socket.inet_aton(giaddr)
    pkt[28:34] = bytes([0x02, 0xbb, 0x11, 0x22, 0x33, 0x44])
    pkt[236:240] = bytes([0x63, 0x82, 0x53, 0x63])
    opts = bytearray()
    opts += bytes([53, 1, msg_type])
    if server_id: opts += bytes([54, 4]) + socket.inet_aton(server_id)
    if mask:      opts += bytes([1, 4]) + socket.inet_aton(mask)
    if routers:
        rb = b"".join(socket.inet_aton(r) for r in routers)
        opts += bytes([3, len(rb)]) + rb
    if dns:
        db = b"".join(socket.inet_aton(d) for d in dns)
        opts += bytes([6, len(db)]) + db
    if domain:    opts += bytes([15, len(domain)]) + domain.encode()
    if lease is not None: opts += bytes([51, 4]) + struct.pack("!I", lease)
    if t1 is not None:    opts += bytes([58, 4]) + struct.pack("!I", t1)
    if t2 is not None:    opts += bytes([59, 4]) + struct.pack("!I", t2)
    if mtu is not None:   opts += bytes([26, 2]) + struct.pack("!H", mtu)
    if bcast:     opts += bytes([28, 4]) + socket.inet_aton(bcast)
    if opt121:    opts += bytes([121, len(opt121)]) + opt121
    if opt119:    opts += bytes([119, len(opt119)]) + opt119
    if opt82:     opts += bytes([82, len(opt82)]) + opt82
    if opt108 is not None: opts += bytes([108, 4]) + struct.pack("!I", opt108)
    if nak_msg:   opts += bytes([56, len(nak_msg)]) + nak_msg.encode()
    opts += bytes([255])
    return bytes(pkt) + bytes(opts)

def enc_opt121(routes):
    b = bytearray()
    for pfx, net_ip, gw_ip in routes:
        b.append(pfx)
        sig = (pfx + 7) // 8
        b += socket.inet_aton(net_ip)[:sig]
        b += socket.inet_aton(gw_ip)
    return bytes(b)

def enc_dns_search(names):
    b = bytearray()
    for name in names:
        for lbl in name.split("."):
            b.append(len(lbl))
            b += lbl.encode()
        b.append(0)
    return bytes(b)

def enc_opt82(cid, rid):
    b = bytearray()
    if cid: b += bytes([1, len(cid)]) + cid.encode()
    if rid: b += bytes([2, len(rid)]) + rid.encode()
    return bytes(b)

def save_hex(name, data):
    open(os.path.join(out_dir, name + ".hex"), "w").write(data.hex())

# 1. Fully healthy offer (with Opt 119 search list)
opt119 = enc_dns_search(["prod.corp.internal", "corp.internal"])
good = mk_dhcp4(t1=1800, t2=3150, mtu=1500, opt119=opt119)
save_hex("good", good)

# 2. RFC 3442 Option 121 clobbers Option 3 (only 172.16.0.0/12 route, NO 0.0.0.0/0!)
opt121_no_def = enc_opt121([(12, "172.16.0.0", "10.10.1.254")])
save_hex("opt121_clobber", mk_dhcp4(opt121=opt121_no_def))
save_hex("opt121_raw_bad", opt121_no_def)

# 3. Option 121 WITH 0.0.0.0/0 default route (healthy!)
opt121_with_def = enc_opt121([(0, "0.0.0.0", "10.10.1.1"), (12, "172.16.0.0", "10.10.1.254")])
save_hex("opt121_ok", mk_dhcp4(opt121=opt121_with_def))

# 4. Gateway outside offered subnet (IP 10.10.1.50/24, GW 10.10.2.1!)
save_hex("gw_outside", mk_dhcp4(routers=("10.10.2.1",)))

# 5. Missing DNS (IP/Mask/GW all OK, Opt 6 absent!)
save_hex("missing_dns", mk_dhcp4(dns=()))

# 6. Loopback DNS (127.0.0.1 handed to LAN client!)
save_hex("loopback_dns", mk_dhcp4(dns=("127.0.0.1",)))

# 7. Non-contiguous subnet mask (255.0.255.0)
save_hex("bad_mask", mk_dhcp4(mask="255.0.255.0"))

# 8. Broadcast mismatch (Opt 28 = 10.10.1.127 on /24!)
save_hex("bad_bcast", mk_dhcp4(bcast="10.10.1.127"))

# 9. Offered IP == Broadcast address (10.10.1.255/24)
save_hex("ip_bcast", mk_dhcp4(yiaddr="10.10.1.255"))

# 10. APIPA IP (169.254.10.5)
save_hex("ip_apipa", mk_dhcp4(yiaddr="169.254.10.5", mask="255.255.0.0", routers=("169.254.0.1",)))

# 11. Invalid timers (T1=3000 >= T2=2000), illegal MTU=400, .local domain, Opt 108
save_hex("bad_timers_mtu", mk_dhcp4(lease=3600, t1=3000, t2=2000, mtu=400, domain="office.local", opt108=1800))

# 12. Split-brain server 2 (same subnet/mask/gw, DIFFERENT DNS + DIFFERENT MTU!)
save_hex("split_s2", mk_dhcp4(server_id="10.10.1.2", siaddr="10.10.1.2", yiaddr="10.10.1.180",
                              dns=("192.168.1.1",), mtu=1420))

# 13. Rogue server on completely different subnet (192.168.99.x/24)
save_hex("rogue_s2", mk_dhcp4(server_id="192.168.99.1", siaddr="192.168.99.1",
                              yiaddr="192.168.99.55", routers=("192.168.99.1",), dns=("192.168.99.1",)))

# 14. Option 82 raw hex
opt82 = enc_opt82("Gi1/0/24:vlan100", "sw-core-01")
save_hex("opt82_raw", opt82)

# 15. DHCPv6 partial failures
duid_srv = bytes.fromhex("000100012c000001aabbcc112233")
dns6 = socket.inet_pton(socket.AF_INET6, "2606:4700:4700::1111")
opt_srv = struct.pack("!HH", 2, len(duid_srv)) + duid_srv
opt_dns6 = struct.pack("!HH", 23, len(dns6)) + dns6

# 15a. DHCPv6 IA_NA NoAddrsAvail (Status=2), but DNS Opt 23 is present!
st_noaddrs = struct.pack("!HHH", 13, 14, 2) + b"pool exhausted"
iana_err = struct.pack("!HHIII", 3, 12 + len(st_noaddrs), 1, 0, 0) + st_noaddrs
save_hex("v6_noaddrs", bytes([2, 0x01, 0x02, 0x03]) + opt_srv + iana_err + opt_dns6)

# 15b. DHCPv6 IAADDR preferred > valid (RFC 8415 violation!)
iaaddr_bad = struct.pack("!HH16sII", 5, 24, socket.inet_pton(socket.AF_INET6, "2001:db8::50"), 7200, 3600)
iana_bad_tmr = struct.pack("!HHIII", 3, 12 + len(iaaddr_bad), 1, 1800, 2880) + iaaddr_bad
save_hex("v6_pref_gt_valid", bytes([2, 0x04, 0x05, 0x06]) + opt_srv + iana_bad_tmr + opt_dns6)

# 15c. DHCPv6 stateless reply (no IA_NA, DNS OK) — used to test --ra-flags 1,0 vs 0,0
save_hex("v6_stateless", bytes([2, 0x07, 0x08, 0x09]) + opt_srv + opt_dns6)

# 16. Forensic 5-transaction PCAP
def eth_ipv4_udp(src_ip, dst_ip, sp, dp, payload):
    u = struct.pack("!HHHH", sp, dp, 8 + len(payload), 0) + payload
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(u), 1, 0, 64, 17, 0,
                     socket.inet_aton(src_ip), socket.inet_aton(dst_ip))
    return bytes([0,1,2,3,4,5, 6,7,8,9,10,11]) + struct.pack("!H", 0x0800) + ip + u

pcap_pkts = [
    # Flow 1: Healthy DORA (xid 0x11111111)
    (1700000000, 0,      eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=1, op=1, xid=0x11111111, yiaddr="0.0.0.0", server_id=None, mask=None, routers=(), dns=(), domain=None, lease=None))),
    (1700000000, 12000,  eth_ipv4_udp("10.10.1.1", "255.255.255.255", 67, 68, mk_dhcp4(msg_type=2, xid=0x11111111))),
    (1700000000, 15000,  eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=3, op=1, xid=0x11111111, yiaddr="0.0.0.0", mask=None, routers=(), dns=(), domain=None, lease=None))),
    (1700000000, 25000,  eth_ipv4_udp("10.10.1.1", "255.255.255.255", 67, 68, mk_dhcp4(msg_type=5, xid=0x11111111))),
    # Flow 2: Unanswered DISCOVER (xid 0x22222222)
    (1700000001, 0,      eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=1, op=1, xid=0x22222222, yiaddr="0.0.0.0", server_id=None, mask=None, routers=(), dns=(), domain=None, lease=None))),
    # Flow 3: OFFER -> REQUEST -> NAK (xid 0x33333333)
    (1700000002, 0,      eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=1, op=1, xid=0x33333333, yiaddr="0.0.0.0", server_id=None, mask=None, routers=(), dns=(), domain=None, lease=None))),
    (1700000002, 10000,  eth_ipv4_udp("10.10.1.1", "255.255.255.255", 67, 68, mk_dhcp4(msg_type=2, xid=0x33333333))),
    (1700000002, 15000,  eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=3, op=1, xid=0x33333333, yiaddr="0.0.0.0", mask=None, routers=(), dns=(), domain=None, lease=None))),
    (1700000002, 20000,  eth_ipv4_udp("10.10.1.1", "255.255.255.255", 67, 68, mk_dhcp4(msg_type=6, xid=0x33333333, yiaddr="0.0.0.0", mask=None, routers=(), dns=(), domain=None, lease=None, nak_msg="requested address not available"))),
    # Flow 4: OFFER -> DECLINE IP conflict (xid 0x44444444)
    (1700000003, 0,      eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=1, op=1, xid=0x44444444, yiaddr="0.0.0.0", server_id=None, mask=None, routers=(), dns=(), domain=None, lease=None))),
    (1700000003, 10000,  eth_ipv4_udp("10.10.1.1", "255.255.255.255", 67, 68, mk_dhcp4(msg_type=2, xid=0x44444444))),
    (1700000003, 50000,  eth_ipv4_udp("0.0.0.0", "255.255.255.255", 68, 67, mk_dhcp4(msg_type=4, op=1, xid=0x44444444, yiaddr="0.0.0.0", mask=None, routers=(), dns=(), domain=None, lease=None))),
    # Flow 5: Split-brain 2 servers racing via Relay + Opt 82 (xid 0x55555555)
    (1700000004, 0,      eth_ipv4_udp("10.10.1.254", "10.10.0.10", 67, 67, mk_dhcp4(msg_type=1, op=1, xid=0x55555555, giaddr="10.10.1.254", opt82=opt82, yiaddr="0.0.0.0", server_id=None, mask=None, routers=(), dns=(), domain=None, lease=None))),
    (1700000004, 8000,   eth_ipv4_udp("10.10.0.10", "10.10.1.254", 67, 67, mk_dhcp4(msg_type=2, xid=0x55555555, giaddr="10.10.1.254", server_id="10.10.0.10", dns=("10.10.1.53",)))),
    (1700000004, 9000,   eth_ipv4_udp("10.10.0.11", "10.10.1.254", 67, 67, mk_dhcp4(msg_type=2, xid=0x55555555, giaddr="10.10.1.254", server_id="10.10.0.11", yiaddr="10.10.1.180", dns=("192.168.1.1",)))),
]
with open(os.path.join(out_dir, "dhcp-forensics.pcap"), "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 65535, 1))
    for sec, usec, pkt in pcap_pkts:
        f.write(struct.pack("<IIII", sec, usec, len(pkt), len(pkt)))
        f.write(pkt)
PY

echo "-- 1. Applet registration --"
LIST="$("$BB" --list)"
assert_contains "dhcpprobe registered" "$(printf '%s\n' "$LIST" | grep -x dhcpprobe)" "dhcpprobe"
assert_contains "dhcpdiag alias registered" "$(printf '%s\n' "$LIST" | grep -x dhcpdiag)" "dhcpdiag"

echo "-- 2. Healthy DHCPv4 offer & Opt 119 search list --"
OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/good.hex")" -J)"
assert_contains "healthy offer health=ok" "$OUT" '"health":"ok"'
assert_contains "healthy offer partial_failure=false" "$OUT" '"partial_failure":false'
assert_contains "healthy offer Opt 119 search list decoded" "$OUT" '"search_list":"prod.corp.internal,corp.internal"'

OUT_RGB="$(BB_COLOR=always "$BB" dhcpdiag --decode-hex "$(cat "$TMP/good.hex")")"
assert_contains "RGB color emitted with BB_COLOR=always" "$OUT_RGB" '38;2;'
assert_contains "text scorecard shows ALL COMPONENTS HEALTHY" "$OUT_RGB" "ALL COMPONENTS HEALTHY"
assert_not_contains "JSON never polluted by ANSI under BB_COLOR=always" "$(BB_COLOR=always "$BB" dhcpdiag --decode-hex "$(cat "$TMP/good.hex")" -J)" $'\033['

echo "-- 3. Partial Failure: RFC 3442 Option 121 clobbers Option 3 Router --"
OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/opt121_clobber.hex")" -J)"
assert_contains "Opt 121 clobber partial_failure=true" "$OUT" '"partial_failure":true'
assert_contains "Opt 121 clobber finding code" "$OUT" '"code":"OPT121_CLOBBERS_ROUTER"'
assert_contains "Opt 121 route parsed" "$OUT" '"dst":"172.16.0.0/12"'
assert_contains "Opt 121 client fix hint" "$OUT" "ip route replace default"
assert_contains "Opt 121 server fix hint" "$OUT" "0.0.0.0/0"

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/opt121_ok.hex")" -J)"
assert_contains "Opt 121 WITH 0.0.0.0/0 is healthy" "$OUT" '"health":"ok"'

OUT="$("$BB" addr dhcp opt121 "$(cat "$TMP/opt121_raw_bad.hex")" -J)"
assert_contains "addr dhcp opt121 warns clobbers_opt3" "$OUT" '"clobbers_opt3_warning":true'
OUT="$("$BB" addr dhcp opt82 "$(cat "$TMP/opt82_raw.hex")" -J)"
assert_contains "addr dhcp opt82 Circuit-ID" "$OUT" "Gi1/0/24:vlan100"
assert_contains "addr dhcp opt82 Remote-ID" "$OUT" "sw-core-01"

echo "-- 4. Partial Failures: GW outside subnet, Missing DNS, Loopback DNS --"
OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/gw_outside.hex")" -J)"
assert_contains "GW outside subnet detected" "$OUT" '"code":"GW_OUT_OF_SUBNET"'
assert_contains "GW outside subnet partial_failure=true" "$OUT" '"partial_failure":true'

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/missing_dns.hex")" -J)"
assert_contains "Missing DNS detected" "$OUT" '"code":"DNS_MISSING"'
assert_contains "Missing DNS partial_failure=true" "$OUT" '"partial_failure":true'

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/loopback_dns.hex")" -J)"
assert_contains "Loopback DNS detected" "$OUT" '"code":"DNS_LOOPBACK"'
assert_contains "Loopback DNS partial_failure=true" "$OUT" '"partial_failure":true'

echo "-- 5. Mask / Broadcast / IP / Timers / MTU / .local / Opt 108 --"
OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/bad_mask.hex")" -J)"
assert_contains "Non-contiguous mask detected" "$OUT" '"code":"MASK_NONCONTIGUOUS"'

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/bad_bcast.hex")" -J)"
assert_contains "Broadcast mismatch detected" "$OUT" '"code":"BCAST_MISMATCH"'

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/ip_bcast.hex")" -J)"
assert_contains "IP equals broadcast detected" "$OUT" '"code":"IP_IS_BROADCAST"'

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/ip_apipa.hex")" -J)"
assert_contains "APIPA IP detected" "$OUT" '"code":"IP_APIPA"'

OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/bad_timers_mtu.hex")" -J)"
assert_contains "Timer T1>=T2 detected" "$OUT" '"code":"TIMER_ORDER_INVALID"'
assert_contains "MTU < 576 detected" "$OUT" '"code":"MTU_TOO_SMALL"'
assert_contains ".local mDNS collision warning" "$OUT" '"code":"DOMAIN_MDNS_LOCAL"'
assert_contains "Opt 108 IPv6-Only Preferred warning" "$OUT" '"code":"IPV6_ONLY_PREFERRED"'

echo "-- 6. Multi-Server Split-Brain & Rogue Subnet Field-by-Field Diff --"
OUT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/good.hex")" --decode-hex "$(cat "$TMP/split_s2.hex")" -J)"
assert_contains "Split-brain rogue_alert=true" "$OUT" '"rogue_alert":true'
assert_contains "Split-brain any_divergence=true" "$OUT" '"any_divergence":true'
assert_contains "Split-brain subnet matches" "$OUT" '"subnet":false'
assert_contains "Split-brain router matches" "$OUT" '"router":false'
assert_contains "Split-brain DNS diverges" "$OUT" '"dns":true'
assert_contains "Split-brain MTU diverges" "$OUT" '"mtu":true'

OUT_TXT="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/good.hex")" --decode-hex "$(cat "$TMP/rogue_s2.hex")")"
assert_contains "Rogue server different subnets banner" "$OUT_TXT" "ROGUE / DIFFERENT SUBNETS"

echo "-- 7. DHCPv6 Partial Failures & RA M/O Flag Cross-Check --"
OUT="$("$BB" dhcpdiag -6 --decode-hex "$(cat "$TMP/v6_noaddrs.hex")" -J)"
assert_contains "DHCPv6 NoAddrsAvail detected" "$OUT" '"code":"DHCP6_NO_ADDRS_AVAIL"'
assert_contains "DHCPv6 partial_failure=true (DNS OK, IA_NA failed)" "$OUT" '"partial_failure":true'

OUT="$("$BB" dhcpdiag -6 --decode-hex "$(cat "$TMP/v6_pref_gt_valid.hex")" -J)"
assert_contains "DHCPv6 preferred > valid detected" "$OUT" '"code":"DHCP6_PREF_GT_VALID"'

OUT="$("$BB" dhcpdiag -6 --ra-flags 1,0 --decode-hex "$(cat "$TMP/v6_stateless.hex")" -J)"
assert_contains "DHCPv6 RA M=1 without IA_NA detected" "$OUT" '"code":"RA_M1_NO_IANA"'

OUT="$("$BB" dhcpdiag -6 --ra-flags 0,0 --decode-hex "$(cat "$TMP/v6_stateless.hex")" -J)"
assert_contains "DHCPv6 RA M=0,O=0 warning" "$OUT" '"code":"RA_M0_O0_WITH_DHCP6"'

echo "-- 8. PCAP Forensic DORA/SARR Analyzer --"
OUT="$("$BB" dhcpdiag --pcap "$TMP/dhcp-forensics.pcap" -J)"
assert_contains "PCAP counts 15 DHCP packets" "$OUT" '"dhcp_packets":15'
assert_contains "PCAP finds 5 XID transactions" "$OUT" '"transactions_count":5'
assert_contains "PCAP Flow 1 COMPLETE" "$OUT" '"verdict":"COMPLETE"'
assert_contains "PCAP Flow 2 NO_SERVER_RESPONSE" "$OUT" '"verdict":"NO_SERVER_RESPONSE"'
assert_contains "PCAP Flow 3 REJECTED_NAK" "$OUT" '"verdict":"REJECTED_NAK"'
assert_contains "PCAP Flow 3 NAK reason captured" "$OUT" "requested address not available"
assert_contains "PCAP Flow 4 IP_CONFLICT_DECLINE" "$OUT" '"verdict":"IP_CONFLICT_DECLINE"'
assert_contains "PCAP Flow 5 SPLIT_BRAIN_OFFERS" "$OUT" '"verdict":"SPLIT_BRAIN_OFFERS"'
assert_contains "PCAP Flow 5 relay giaddr captured" "$OUT" '"relay_ip":"10.10.1.254"'
assert_contains "PCAP Flow 5 Opt 82 captured" "$OUT" "Gi1/0/24:vlan100"

echo "-- 9. Host Partial-State Audit & Surgical Component Fix (--dry-run & --apply) --"
# Host has working IP & GW, missing DNS & MTU mismatch vs good offer!
OUT="$("$BB" dhcpdiag audit --host-state "iface=eth0 ip=10.10.1.50/24 gw=10.10.1.1 mtu=1400" --decode-hex "$(cat "$TMP/good.hex")" -J)"
assert_contains "Host audit detects partial_failure=true" "$OUT" '"partial_failure":true'
assert_contains "Host audit detects HOST_NO_DNS" "$OUT" '"code":"HOST_NO_DNS"'
assert_contains "Host audit detects HOST_MTU_MISMATCH" "$OUT" '"code":"HOST_MTU_MISMATCH"'

# Dry-run fix (must NOT modify target resolv file)
printf "nameserver 127.0.0.99\n" > "$TMP/resolv.conf"
OUT="$("$BB" dhcpdiag fix --host-state "iface=eth0 ip=10.10.1.50/24 gw=10.10.1.1 mtu=1500" --decode-hex "$(cat "$TMP/good.hex")" --only dns --resolv-file "$TMP/resolv.conf" -J)"
assert_contains "Fix dry-run mode" "$OUT" '"mode":"dry-run"'
assert_contains "Fix dry-run targets only dns" "$OUT" '"component":"dns"'
assert_contains "Fix dry-run preserves original file" "$(cat "$TMP/resolv.conf")" "127.0.0.99"

# Surgical --apply --only dns (updates ONLY DNS + search from offer, creates .dhcpfix.bak!)
OUT="$("$BB" dhcpdiag fix --host-state "iface=eth0 ip=10.10.1.50/24 gw=10.10.1.1 mtu=1500" --decode-hex "$(cat "$TMP/good.hex")" --only dns --resolv-file "$TMP/resolv.conf" --apply -J)"
assert_contains "Fix apply mode" "$OUT" '"mode":"apply"'
assert_contains "Fix apply ok=true" "$OUT" '"ok":true'
assert_contains "Fix wrote offered primary DNS" "$(cat "$TMP/resolv.conf")" "nameserver 10.10.1.53"
assert_contains "Fix wrote offered secondary DNS" "$(cat "$TMP/resolv.conf")" "nameserver 1.1.1.1"
assert_contains "Fix wrote Opt 119 search list" "$(cat "$TMP/resolv.conf")" "search prod.corp.internal corp.internal"
assert_contains "Fix created rollback backup" "$(cat "$TMP/resolv.conf.dhcpfix.bak")" "127.0.0.99"

# Live host audit smoke test (real OS interfaces + resolv.conf)
OUT="$("$BB" dhcpdiag audit -J || true)"
assert_contains "Live OS host audit returns JSON schema" "$OUT" '"subcmd":"audit"'

echo ""
echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
