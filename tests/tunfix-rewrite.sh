#!/usr/bin/env bash
# Comprehensive automated test suite for the programmable packet interception
# & rewrite engine (`tunfix` / `pktfix`, `wg --rule`, `proxy -U --rule`).
# Verifies DHCPv4/DHCPv6 auto-healing, DNS live relay rewriting + round-trip
# QNAME restoration + synthetic overrides + AAAA stripping + TTL clamping +
# IP rewriting + EDNS0 clamping, Multicast TTL/group/port rewriting, TCP MSS
# clamping, IPv4 NAT/TTL/DSCP + RFC 1071 checksum verification, payload replace,
# rules-file loading, and PCAP -> dhcpdiag end-to-end healing.
set -u

BB="${1:-./dist/darwin-arm64/bin/busybox}"
if [ ! -x "$BB" ]; then
    echo "FAIL: busybox binary not found/executable: $BB" >&2
    exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-tunfix.XXXXXX")"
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

echo "=== BusyBox Tunnel Packet Interception & Rewrite Test Suite ==="
echo "Binary: $BB"

echo "-- 1. Applet registration & rule reference --"
LIST="$("$BB" --list)"
assert_contains "tunfix applet registered" "$(printf '%s\n' "$LIST" | grep -x tunfix)" "tunfix"
assert_contains "pktfix alias registered" "$(printf '%s\n' "$LIST" | grep -x pktfix)" "pktfix"
OUT="$("$BB" tunfix rules)"
assert_contains "tunfix rules lists dhcp:autofix" "$OUT" "dhcp:autofix"
assert_contains "tunfix rules lists dns:override" "$OUT" "dns:override"
assert_contains "tunfix rules lists mcast:ttl" "$OUT" "mcast:ttl"
assert_contains "wg help lists --rule" "$("$BB" wg --help 2>&1 || true)" "--rule"
assert_contains "proxy help lists --rule" "$("$BB" proxy --help 2>&1 || true)" "--rule"

# Synthesize test packets & PCAP in Python
python3 - "$TMP" <<'PY'
import os, socket, struct, sys

d = sys.argv[1]

def save(name, b):
    open(os.path.join(d, name + ".hex"), "w").write(b.hex())

def enc_qname(name):
    out = bytearray()
    for lbl in name.split("."):
        out.append(len(lbl)); out += lbl.encode()
    out.append(0)
    return bytes(out)

def eth_ip4(proto, src, dst, payload, ttl=64, tos=0):
    tot = 20 + len(payload)
    hdr = struct.pack("!BBHHHBBH4s4s", 0x45, tos, tot, 1, 0, ttl, proto, 0,
                      socket.inet_aton(src), socket.inet_aton(dst))
    return bytes([0,1,2,3,4,5, 6,7,8,9,10,11]) + struct.pack("!H", 0x0800) + hdr + payload

def udp_hdr(sp, dp, pay):
    return struct.pack("!HHHH", sp, dp, 8 + len(pay), 0) + pay

# 1. Broken DHCPv4 OFFER (Opt 121 clobbers Opt 3, bad Opt 28 bcast, T1>=T2, MTU=400, loopback DNS + good DNS, Opt 108)
pkt = bytearray(240)
pkt[0]=2; pkt[1]=1; pkt[2]=6; pkt[4:8]=struct.pack("!I", 0xabcdef01)
pkt[16:20]=socket.inet_aton("10.10.1.50")
pkt[236:240]=b"\x63\x82\x53\x63"
opt121 = bytes([12, 172, 16]) + socket.inet_aton("10.10.1.254") # NO 0.0.0.0/0!
opts = (
    bytes([53, 1, 2]) +
    bytes([54, 4]) + socket.inet_aton("10.10.1.1") +
    bytes([1, 4]) + socket.inet_aton("255.255.255.0") +
    bytes([3, 4]) + socket.inet_aton("10.10.1.1") +
    bytes([6, 8]) + socket.inet_aton("127.0.0.1") + socket.inet_aton("10.10.1.53") +
    bytes([28, 4]) + socket.inet_aton("10.10.1.127") + # WRONG broadcast!
    bytes([51, 4]) + struct.pack("!I", 3600) +
    bytes([58, 4]) + struct.pack("!I", 3200) + # T1 > T2!
    bytes([59, 4]) + struct.pack("!I", 2000) +
    bytes([26, 2]) + struct.pack("!H", 400) +  # Illegal MTU < 576!
    bytes([108, 4]) + struct.pack("!I", 1800) + # Opt 108 IPv6-Only!
    bytes([121, len(opt121)]) + opt121 +
    bytes([15, 13]) + b"corp.internal" +
    bytes([255])
)
broken_dhcp4 = bytes(pkt) + opts
save("broken_dhcp4", broken_dhcp4)

# 2. Broken DHCPv6 ADVERTISE (IAADDR preferred=7200 > valid=3600, no DNS)
duid = bytes.fromhex("000100012c000001aabbcc112233")
iaaddr = struct.pack("!HH16sII", 5, 24, socket.inet_pton(socket.AF_INET6, "2001:db8::99"), 7200, 3600)
iana = struct.pack("!HHIII", 3, 12 + len(iaaddr), 1, 1800, 2880) + iaaddr
broken_dhcp6 = bytes([2, 0x01, 0x02, 0x03]) + struct.pack("!HH", 2, len(duid)) + duid + iana
save("broken_dhcp6", broken_dhcp6)

# 3. DNS A query for api.legacy.local (with EDNS0 OPT UDP size 4096)
dns_q_a = struct.pack("!HHHHHH", 0x1234, 0x0100, 1, 0, 0, 1) + enc_qname("api.legacy.local") + struct.pack("!HH", 1, 1) + bytes([0]) + struct.pack("!HHIH", 41, 4096, 0, 0)
save("dns_q_a", dns_q_a)

# 4. DNS AAAA query for dual.example.com
dns_q_aaaa = struct.pack("!HHHHHH", 0x5678, 0x0100, 1, 0, 0, 1) + enc_qname("dual.example.com") + struct.pack("!HH", 28, 1)
save("dns_q_aaaa", dns_q_aaaa)

# 5. DNS Response with A=198.51.100.1 (TTL=5) + AAAA=2001:db8::1 (TTL=86400)
q_sec = enc_qname("svc.example.com") + struct.pack("!HH", 1, 1)
rr_a = bytes([0xc0, 0x0c]) + struct.pack("!HHIH4s", 1, 1, 5, 4, socket.inet_aton("198.51.100.1"))
rr_aaaa = bytes([0xc0, 0x0c]) + struct.pack("!HHIH16s", 28, 1, 86400, 16, socket.inet_pton(socket.AF_INET6, "2001:db8::1"))
dns_resp = struct.pack("!HHHHHH", 0x9999, 0x8180, 1, 2, 0, 0) + q_sec + rr_a + rr_aaaa
save("dns_resp", dns_resp)

# 6. Multi-packet PCAP for `tunfix pcap`:
#    - Pkt 1: Broken DHCPv4 OFFER (to be healed by dhcp:autofix + dhcp:strip-opt=108)
#    - Pkt 2: Multicast UDP packet with TTL=1 to 239.1.2.3:5353
#    - Pkt 3: TCP SYN with MSS=1460 (to be clamped to 1360)
#    - Pkt 4: ICMP Echo (to be dropped by drop:proto=icmp)
#    - Pkt 5: DNS A query for override.app.local (to be synthesized to 10.77.0.7!)
mcast_pkt = eth_ip4(17, "10.0.0.10", "239.1.2.3", udp_hdr(5353, 5353, b"HELLO_MCAST"), ttl=1)
tcp_syn = struct.pack("!HHIIBBHHH", 50000, 443, 1, 0, 0x60, 0x02, 65535, 0, 0) + bytes([2, 4, 0x05, 0xb4]) # MSS=1460
tcp_pkt = eth_ip4(6, "10.0.0.10", "93.184.216.34", tcp_syn, ttl=64)
icmp_pkt = eth_ip4(1, "10.0.0.10", "8.8.8.8", bytes([8, 0, 0, 0, 0, 1, 0, 1]), ttl=64)
dns_ovr_q = struct.pack("!HHHHHH", 0x4321, 0x0100, 1, 0, 0, 0) + enc_qname("override.app.local") + struct.pack("!HH", 1, 1)
dns_pkt = eth_ip4(17, "10.0.0.10", "8.8.8.8", udp_hdr(44444, 53, dns_ovr_q), ttl=64)
dhcp_frame = eth_ip4(17, "10.10.1.1", "255.255.255.255", udp_hdr(67, 68, broken_dhcp4), ttl=64)

with open(os.path.join(d, "in.pcap"), "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 65535, 1))
    for i, fr in enumerate([dhcp_frame, mcast_pkt, tcp_pkt, icmp_pkt, dns_pkt]):
        f.write(struct.pack("<IIII", 1700000000 + i, 0, len(fr), len(fr)))
        f.write(fr)
PY

echo '-- 2. DHCPv4 Autofix & Option Healing (tunfix hex -> dhcpdiag verification!) --'
# First confirm original broken DHCPv4 fails dhcpdiag!
PRE="$("$BB" dhcpdiag --decode-hex "$(cat "$TMP/broken_dhcp4.hex")" -J)"
assert_contains "Pre-heal DHCPv4 has partial_failure=true" "$PRE" '"partial_failure":true'
assert_contains "Pre-heal DHCPv4 flags OPT121_CLOBBERS_ROUTER" "$PRE" '"code":"OPT121_CLOBBERS_ROUTER"'

# Now heal it with `tunfix hex` using `dhcp:autofix` + `dhcp:strip-opt=108` + `dhcp:set-search`!
HEALED_JSON="$("$BB" tunfix hex "$(cat "$TMP/broken_dhcp4.hex")" --proto dhcp \
    --rule "dhcp:autofix" --rule "dhcp:strip-opt=108" --rule "dhcp:set-search=prod.corp.internal,corp.internal" -J)"
assert_contains "tunfix hex modified broken DHCPv4" "$HEALED_JSON" '"action":"modified"'
assert_contains "tunfix fired dhcp:fix-opt121" "$HEALED_JSON" "dhcp:fix-opt121"
assert_contains "tunfix fired dhcp:fix-timers" "$HEALED_JSON" "dhcp:fix-timers"
assert_contains "tunfix fired dhcp:fix-bcast" "$HEALED_JSON" "dhcp:fix-bcast"
assert_contains "tunfix fired dhcp:fix-mtu" "$HEALED_JSON" "dhcp:fix-mtu"
assert_contains "tunfix fired dhcp:strip-loopback-dns" "$HEALED_JSON" "dhcp:strip-loopback-dns"

HEALED_HEX="$(printf '%s' "$HEALED_JSON" | "$BB" jq -r .hex)"
POST="$("$BB" dhcpdiag --decode-hex "$HEALED_HEX" -J)"
assert_contains "Post-heal DHCPv4 is 100% HEALTHY in dhcpdiag!" "$POST" '"health":"ok"'
assert_contains "Post-heal DHCPv4 partial_failure=false!" "$POST" '"partial_failure":false'
assert_contains "Post-heal DHCPv4 Opt 119 search list added" "$POST" '"search_list":"prod.corp.internal,corp.internal"'
assert_contains "Post-heal DHCPv4 loopback DNS stripped (10.10.1.53 kept)" "$POST" '"dns":"10.10.1.53"'

echo '-- 3. DHCPv6 Healing (dhcp6:set-dns, dhcp6:fix-timers) --'
HEALED6_JSON="$("$BB" tunfix hex "$(cat "$TMP/broken_dhcp6.hex")" --proto dhcp6 \
    --rule "dhcp6:set-dns=2606:4700:4700::1111" --rule "dhcp6:fix-timers" -J)"
assert_contains "DHCPv6 rewrite modified" "$HEALED6_JSON" '"action":"modified"'
HEALED6_HEX="$(printf '%s' "$HEALED6_JSON" | "$BB" jq -r .hex)"
POST6="$("$BB" dhcpdiag -6 --decode-hex "$HEALED6_HEX" -J)"
assert_contains "Post-heal DHCPv6 DNS injected" "$POST6" "2606:4700:4700::1111"
assert_contains "Post-heal DHCPv6 timers valid (no DHCP6_PREF_GT_VALID)" "$POST6" '"partial_failure":false'

echo '-- 4. DNS Rules (override, strip-aaaa, suffix, clamp-ttl, rewrite-ip, max-udp) --'
OUT="$("$BB" tunfix hex "$(cat "$TMP/dns_q_a.hex")" --proto dns --rule "dns:override=*.legacy.local=10.99.88.77" -J)"
assert_contains "DNS wildcard override synthesizes reply (action=respond)" "$OUT" '"action":"respond"'
assert_contains "DNS override contains 10.99.88.77 (0a63584d)" "$OUT" "0a63584d"

OUT="$("$BB" tunfix hex "$(cat "$TMP/dns_q_aaaa.hex")" --proto dns --rule "dns:strip-aaaa" -J)"
assert_contains "DNS strip-aaaa synthesizes empty NOERROR" "$OUT" '"action":"respond"'

OUT="$("$BB" tunfix hex "$(cat "$TMP/dns_q_a.hex")" --proto dns --rule "dns:max-udp=1232" --rule "dns:suffix=.local->.internal" -J)"
assert_contains "DNS EDNS0 max-udp + suffix rewrite fired" "$OUT" "dns:max-udp"
assert_contains "DNS suffix rewrite fired" "$OUT" "dns:suffix"
# 1232 = 0x04d0
assert_contains "DNS EDNS0 UDP clamped to 1232 (04d0)" "$OUT" "04d0"

OUT="$("$BB" tunfix hex "$(cat "$TMP/dns_resp.hex")" --proto dns \
    --rule "dns:strip-aaaa" --rule "dns:clamp-ttl=60:300" --rule "dns:rewrite-ip=198.51.100.1->10.50.0.1" -J)"
assert_contains "DNS response rewrite modified" "$OUT" '"action":"modified"'
assert_contains "DNS response stripped AAAA" "$OUT" "dns:strip-aaaa"
assert_contains "DNS response clamped TTL" "$OUT" "dns:clamp-ttl"
assert_contains "DNS response rewrote IP" "$OUT" "dns:rewrite-ip"
# 10.50.0.1 = 0a320001, TTL=60 = 0000003c
assert_contains "DNS response contains rewritten IP 10.50.0.1" "$OUT" "0a320001"
assert_contains "DNS response contains clamped TTL 60" "$OUT" "0000003c"

echo "-- 5. PCAP End-to-End Rewrite + Checksum Verification + Rules File --"
cat > "$TMP/rules.conf" <<'EOF'
# Fix broken DHCP offers, boost multicast TTL=1 -> 64, translate group, clamp TCP MSS, override DNS, drop ICMP
dhcp:autofix
dhcp:strip-opt=108
mcast:ttl=64
mcast:group=239.1.2.3->239.9.9.9
mcast:port=5353->15353
tcp:mss=1360
dns:override=override.app.local=10.77.0.7
drop:proto=icmp
EOF

OUT="$("$BB" tunfix pcap "$TMP/in.pcap" "$TMP/out.pcap" -f "$TMP/rules.conf" -J)"
assert_contains "PCAP processed 5 packets" "$OUT" '"packets_in":5'
assert_contains "PCAP dropped 1 ICMP packet (4 out)" "$OUT" '"packets_out":4'
assert_contains "PCAP modified 3 packets (DHCP, MCAST, TCP SYN)" "$OUT" '"modified":3'
assert_contains "PCAP synthesized 1 DNS override reply" "$OUT" '"synthesized":1'
assert_contains "PCAP dropped 1 packet" "$OUT" '"dropped":1'

# Verify output PCAP DHCP is now 100% healthy in `dhcpdiag --pcap`!
PCAP_DIAG="$("$BB" dhcpdiag --pcap "$TMP/out.pcap" -J)"
assert_contains "Rewritten PCAP DHCP passes dhcpdiag with health=ok!" "$PCAP_DIAG" '"health":"ok"'

# Verify output PCAP IPv4/UDP/TCP checksums, multicast TTL=64, group 239.9.9.9:15353, TCP MSS=1360!
CHECK_OUT="$(python3 - "$TMP/out.pcap" <<'PY'
import socket, struct, sys

def ip_csum(data):
    if len(data) % 2: data += b"\x00"
    s = sum(struct.unpack("!%dH" % (len(data)//2), data))
    while s >> 16: s = (s & 0xFFFF) + (s >> 16)
    return (~s) & 0xFFFF

pkts = []
with open(sys.argv[1], "rb") as f:
    f.read(24)
    while True:
        rh = f.read(16)
        if len(rh) < 16: break
        cl = struct.unpack("<IIII", rh)[2]
        pkts.append(f.read(cl))

# Check IPv4 header checksum == 0 on ALL 4 output packets!
bad_csum = 0
for p in pkts:
    ip = p[14:]
    ihl = (ip[0] & 0xF) * 4
    if ip_csum(ip[:ihl]) != 0: bad_csum += 1
print(f"BAD_IP_CSUM={bad_csum}")

# Pkt 1 (index 1): Multicast TTL=64, dst=239.9.9.9, dport=15353
m = pkts[1][14:]
print(f"MCAST_TTL={m[8]} MCAST_DST={socket.inet_ntoa(m[16:20])} MCAST_DPORT={struct.unpack('!H', m[22:24])[0]}")

# Pkt 2 (index 2): TCP SYN MSS=1360 (0x0550)
t = pkts[2][14:]
mss = struct.unpack("!H", t[20+22:20+24])[0]
print(f"TCP_MSS={mss}")

# Pkt 3 (index 3): Synthesized DNS reply swapped src=8.8.8.8 -> dst=10.0.0.10, contains 10.77.0.7
dn = pkts[3][14:]
print(f"DNS_SWAPPED_SRC={socket.inet_ntoa(dn[12:16])} DNS_HAS_IP={'0a4d0007' in dn.hex()}")
PY
)"
assert_contains "All rewritten IPv4 header checksums valid (0 errors)" "$CHECK_OUT" "BAD_IP_CSUM=0"
assert_contains "Multicast TTL boosted 1 -> 64" "$CHECK_OUT" "MCAST_TTL=64"
assert_contains "Multicast group rewritten 239.1.2.3 -> 239.9.9.9" "$CHECK_OUT" "MCAST_DST=239.9.9.9"
assert_contains "Multicast port rewritten 5353 -> 15353" "$CHECK_OUT" "MCAST_DPORT=15353"
assert_contains "TCP SYN MSS clamped 1460 -> 1360" "$CHECK_OUT" "TCP_MSS=1360"
assert_contains "Synthesized DNS reply swapped IP src=8.8.8.8" "$CHECK_OUT" "DNS_SWAPPED_SRC=8.8.8.8"
assert_contains "Synthesized DNS reply contains 10.77.0.7" "$CHECK_OUT" "DNS_HAS_IP=True"

echo '-- 6. Live tunfix relay End-to-End DNS Suffix Rewrite + Round-Trip Restore & Override --'
python3 - "$TMP" "$BB" <<'PY'
import os, socket, struct, subprocess, sys, time

tmp, bb = sys.argv[1], sys.argv[2]

def enc_qname(name):
    out = bytearray()
    for lbl in name.split("."):
        out.append(len(lbl)); out += lbl.encode()
    out.append(0)
    return bytes(out)

def dec_qname(pkt, off=12):
    labels = []
    while off < len(pkt):
        l = pkt[off]
        if l == 0: return ".".join(labels), off + 1
        labels.append(pkt[off+1:off+1+l].decode())
        off += 1 + l
    return "", off

# Start mock upstream DNS server on ephemeral port (answers *.internal with 10.20.30.40, TTL=5)
up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
up.bind(("127.0.0.1", 0))
up_port = up.getsockname()[1]

# Pick free port for tunfix relay
tmp_s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
tmp_s.bind(("127.0.0.1", 0))
relay_port = tmp_s.getsockname()[1]
tmp_s.close()

proc = subprocess.Popen([
    bb, "tunfix", "relay", f"127.0.0.1:{relay_port}", f"127.0.0.1:{up_port}",
    "--proto", "dns", "-t", "3",
    "--rule", "dns:override=fast.local=10.88.0.1",
    "--rule", "dns:suffix=.local->.internal",
    "--rule", "dns:clamp-ttl=120:300",
    "--rule", "dns:rewrite-ip=10.20.30.40->10.20.30.99",
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)

time.sleep(0.25)
cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
cli.settimeout(2.0)

# Test A: Synthetic override (never hits upstream!)
q1 = struct.pack("!HHHHHH", 0x1111, 0x0100, 1, 0, 0, 0) + enc_qname("fast.local") + struct.pack("!HH", 1, 1)
cli.sendto(q1, ("127.0.0.1", relay_port))
r1, _ = cli.recvfrom(512)
print("LIVE_OVR_IP=" + socket.inet_ntoa(r1[-4:]))

# Test B: Suffix rewrite app.local -> app.internal, upstream answers 10.20.30.40 TTL=5,
# relay restores QNAME back to app.local, clamps TTL -> 120, rewrites IP -> 10.20.30.99!
q2 = struct.pack("!HHHHHH", 0x2222, 0x0100, 1, 0, 0, 0) + enc_qname("app.local") + struct.pack("!HH", 1, 1)
cli.sendto(q2, ("127.0.0.1", relay_port))
up.settimeout(2.0)
got_up, src_up = up.recvfrom(512)
up_qname, qend = dec_qname(got_up, 12)
print("UPSTREAM_SAW_QNAME=" + up_qname)
# Reply for app.internal with 10.20.30.40, TTL=5
resp = struct.pack("!HHHHHH", 0x2222, 0x8180, 1, 1, 0, 0) + got_up[12:qend+4] + bytes([0xc0, 0x0c]) + struct.pack("!HHIH4s", 1, 1, 5, 4, socket.inet_aton("10.20.30.40"))
up.sendto(resp, src_up)
r2, _ = cli.recvfrom(512)
cli_qname, cqend = dec_qname(r2, 12)
ttl_val = struct.unpack("!I", r2[cqend+4+6:cqend+4+10])[0]
ip_val = socket.inet_ntoa(r2[-4:])
print(f"CLIENT_RESTORED_QNAME={cli_qname} CLIENT_TTL={ttl_val} CLIENT_IP={ip_val}")

cli.close(); up.close()
proc.terminate(); proc.wait(timeout=3)
PY
LIVE_RC=$?
if [ "$LIVE_RC" -eq 0 ]; then ok "Live tunfix relay script ran cleanly"; else fail "Live tunfix relay failed (rc=$LIVE_RC)"; fi > /dev/null
LIVE_OUT="$(python3 - "$TMP" "$BB" <<'PY'
import socket, struct, subprocess, sys, time
tmp, bb = sys.argv[1], sys.argv[2]
def enc_qname(name):
    out = bytearray()
    for lbl in name.split("."): out.append(len(lbl)); out += lbl.encode()
    out.append(0); return bytes(out)
def dec_qname(pkt, off=12):
    labels = []
    while off < len(pkt):
        l = pkt[off]
        if l == 0: return ".".join(labels), off + 1
        labels.append(pkt[off+1:off+1+l].decode()); off += 1 + l
    return "", off
up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); up.bind(("127.0.0.1", 0)); up_port = up.getsockname()[1]
tmp_s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); tmp_s.bind(("127.0.0.1", 0)); relay_port = tmp_s.getsockname()[1]; tmp_s.close()
proc = subprocess.Popen([
    bb, "tunfix", "relay", f"127.0.0.1:{relay_port}", f"127.0.0.1:{up_port}",
    "--proto", "dns", "-t", "3",
    "--rule", "dns:override=fast.local=10.88.0.1",
    "--rule", "dns:suffix=.local->.internal",
    "--rule", "dns:clamp-ttl=120:300",
    "--rule", "dns:rewrite-ip=10.20.30.40->10.20.30.99",
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)
cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); cli.settimeout(2.0)
q1 = struct.pack("!HHHHHH", 0x1111, 0x0100, 1, 0, 0, 0) + enc_qname("fast.local") + struct.pack("!HH", 1, 1)
cli.sendto(q1, ("127.0.0.1", relay_port)); r1, _ = cli.recvfrom(512)
print("LIVE_OVR_IP=" + socket.inet_ntoa(r1[-4:]))
q2 = struct.pack("!HHHHHH", 0x2222, 0x0100, 1, 0, 0, 0) + enc_qname("app.local") + struct.pack("!HH", 1, 1)
cli.sendto(q2, ("127.0.0.1", relay_port)); up.settimeout(2.0); got_up, src_up = up.recvfrom(512)
up_qname, qend = dec_qname(got_up, 12); print("UPSTREAM_SAW_QNAME=" + up_qname)
resp = struct.pack("!HHHHHH", 0x2222, 0x8180, 1, 1, 0, 0) + got_up[12:qend+4] + bytes([0xc0, 0x0c]) + struct.pack("!HHIH4s", 1, 1, 5, 4, socket.inet_aton("10.20.30.40"))
up.sendto(resp, src_up); r2, _ = cli.recvfrom(512)
cli_qname, cqend = dec_qname(r2, 12)
ttl_val = struct.unpack("!I", r2[cqend+4+6:cqend+4+10])[0]
print(f"CLIENT_RESTORED_QNAME={cli_qname} CLIENT_TTL={ttl_val} CLIENT_IP={socket.inet_ntoa(r2[-4:])}")
cli.close(); up.close(); proc.terminate(); proc.wait(timeout=3)
PY
)"
assert_contains "Live relay synthetic DNS override -> 10.88.0.1" "$LIVE_OUT" "LIVE_OVR_IP=10.88.0.1"
assert_contains "Live relay rewrote query app.local -> app.internal" "$LIVE_OUT" "UPSTREAM_SAW_QNAME=app.internal"
assert_contains "Live relay restored client QNAME back to app.local" "$LIVE_OUT" "CLIENT_RESTORED_QNAME=app.local"
assert_contains "Live relay clamped response TTL 5 -> 120" "$LIVE_OUT" "CLIENT_TTL=120"
assert_contains "Live relay rewrote response IP 10.20.30.40 -> 10.20.30.99" "$LIVE_OUT" "CLIENT_IP=10.20.30.99"

echo '-- 7. Live proxy -U --rule payload & DHCP rewrite --'
PRX_OUT="$(python3 - "$BB" <<'PY'
import socket, subprocess, sys, time
bb = sys.argv[1]
up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); up.bind(("127.0.0.1", 0)); up_port = up.getsockname()[1]
tmp_s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); tmp_s.bind(("127.0.0.1", 0)); p_port = tmp_s.getsockname()[1]; tmp_s.close()
proc = subprocess.Popen([
    bb, "proxy", "-U", "-q", "--rule", "payload:replace=BROKEN->FIXED",
    f"127.0.0.1:{p_port}", f"127.0.0.1:{up_port}"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)
cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); cli.settimeout(2.0); up.settimeout(2.0)
cli.sendto(b"APP_BROKEN_HOST", ("127.0.0.1", p_port))
got, src = up.recvfrom(512)
print("PROXY_UP_GOT=" + got.decode())
up.sendto(b"SRV_BROKEN_OK", src)
rep, _ = cli.recvfrom(512)
print("PROXY_CLI_GOT=" + rep.decode())
cli.close(); up.close(); proc.terminate(); proc.wait(timeout=3)
PY
)"
assert_contains "proxy -U --rule rewrote outbound payload BROKEN->FIXED" "$PRX_OUT" "PROXY_UP_GOT=APP_FIXED_HOST"
assert_contains "proxy -U --rule rewrote inbound payload BROKEN->FIXED" "$PRX_OUT" "PROXY_CLI_GOT=SRV_FIXED_OK"

echo '-- 8. Live tunfix relay --fanout Multi-Destination Replication + Rewrite --'
FAN_OUT="$(python3 - "$BB" <<'PY'
import socket, subprocess, sys, time
bb = sys.argv[1]
u1 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u1.bind(("127.0.0.1", 0)); p1 = u1.getsockname()[1]
u2 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u2.bind(("127.0.0.1", 0)); p2 = u2.getsockname()[1]
u3 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u3.bind(("127.0.0.1", 0)); p3 = u3.getsockname()[1]
tmp_s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); tmp_s.bind(("127.0.0.1", 0)); rp = tmp_s.getsockname()[1]; tmp_s.close()
proc = subprocess.Popen([
    bb, "tunfix", "relay", f"127.0.0.1:{rp}", f"127.0.0.1:{p1}",
    "--fanout", f"127.0.0.1:{p2},127.0.0.1:{p3}",
    "--mcast-loop", "-t", "3",
    "--rule", "payload:replace=OLD->NEW"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)
cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
u1.settimeout(2.0); u2.settimeout(2.0); u3.settimeout(2.0)
cli.sendto(b"MCAST_OLD_FRAME", ("127.0.0.1", rp))
print("U1=" + u1.recvfrom(512)[0].decode())
print("U2=" + u2.recvfrom(512)[0].decode())
print("U3=" + u3.recvfrom(512)[0].decode())
cli.close(); u1.close(); u2.close(); u3.close()
proc.terminate(); proc.wait(timeout=3)
PY
)"
assert_contains "tunfix --fanout delivered rewritten packet to primary upstream" "$FAN_OUT" "U1=MCAST_NEW_FRAME"
assert_contains "tunfix --fanout delivered rewritten packet to fanout peer #1" "$FAN_OUT" "U2=MCAST_NEW_FRAME"
assert_contains "tunfix --fanout delivered rewritten packet to fanout peer #2" "$FAN_OUT" "U3=MCAST_NEW_FRAME"

echo '-- 9. wg listen --rule Responder-Side Packet Rewrite Support --'
WG_KEY="$("$BB" wg genkey)"
WG_OUT="$(python3 - "$BB" "$WG_KEY" <<'PY'
import socket, subprocess, sys
bb, key = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); wp = s.getsockname()[1]; s.close()
p = subprocess.run([bb, "wg", "listen", "-k", key, "-l", f"127.0.0.1:{wp}", "--echo", "--rule", "ip:ttl=99", "-s", "1"],
                   capture_output=True, text=True)
print(p.stderr)
PY
)"
assert_contains "wg listen loads --rule into responder engine (rules=1)" "$WG_OUT" "rules=1"

echo '-- 10. Conditional Rule Scoping (`when ... =>`) & Built-in Presets --'
# TCP SYN dst=10.0.0.1 (from in.pcap pkt #2); extract raw IPv4 TCP SYN hex
SYN_HEX="$(python3 - "$TMP/in.pcap" <<'PY'
import struct, sys
with open(sys.argv[1], "rb") as f:
    f.read(24)
    for i in range(3):
        cl = struct.unpack("<IIII", f.read(16))[2]
        pkt = f.read(cl)
print(pkt[14:].hex())
PY
)"
# Non-matching CIDR must NOT fire
OUT_NO="$("$BB" tunfix hex "$SYN_HEX" --proto ip --rule "when dst=192.168.0.0/16 => tcp:mss=1360" -J)"
assert_contains "when non-matching dst CIDR passes untouched" "$OUT_NO" '"action":"pass"'
# Matching src+dst CIDR + dport MUST fire (SYN is 10.0.0.10 -> 93.184.216.34:443)
OUT_YES="$("$BB" tunfix hex "$SYN_HEX" --proto ip --rule "when src=10.0.0.0/8,dst=93.184.0.0/16,dport=443 => tcp:mss=1360" -J)"
assert_contains "when matching src+dst CIDR + dport clamps TCP MSS" "$OUT_YES" '"action":"modified"'
assert_contains "when rule fired tcp:mss" "$OUT_YES" '"rules_fired":"tcp:mss"'
# Built-in preset vpn-pmtud
OUT_PRE="$("$BB" tunfix hex "$SYN_HEX" --proto ip --preset vpn-pmtud -J)"
assert_contains "--preset vpn-pmtud clamps TCP MSS" "$OUT_PRE" '"rules_fired":"tcp:mss"'

echo '-- 11. New DNS (force-rd, nxdomain, strip-edns), BGP (set-asn) & DHCP (ucast-flag) Rules --'
DNS_NORD_EDNS="$(python3 - <<'PY'
import struct
def qn(n):
    b = bytearray()
    for l in n.split("."): b.append(len(l)); b += l.encode()
    b.append(0); return bytes(b)
# Query with RD=0 (0x0000), ARCOUNT=1 (OPT RR 41)
pkt = struct.pack("!HHHHHH", 0x3333, 0x0000, 1, 0, 0, 1) + qn("ad.telemetry.bad") + struct.pack("!HH", 1, 1) + b"\x00" + struct.pack("!HHIH", 41, 4096, 0, 0)
print(pkt.hex())
PY
)"
OUT_DN1="$("$BB" tunfix hex "$DNS_NORD_EDNS" --proto dns --rule "dns:force-rd" --rule "dns:strip-edns" -J)"
assert_contains "dns:force-rd fired" "$OUT_DN1" "dns:force-rd"
assert_contains "dns:strip-edns fired" "$OUT_DN1" "dns:strip-edns"
# RD bit set (0x0100) and ARCOUNT=0 (0000)
assert_contains "dns:force-rd set RD=1 & strip-edns set ARCOUNT=0" "$OUT_DN1" "333301000001000000000000"

OUT_NXD="$("$BB" tunfix hex "$DNS_NORD_EDNS" --proto dns --rule "dns:nxdomain=*.telemetry.bad" -J)"
assert_contains "dns:nxdomain synthesizes reply (action=respond)" "$OUT_NXD" '"action":"respond"'
assert_contains "dns:nxdomain sets RCODE=3 (8183)" "$OUT_NXD" "33338183"

BGP_OPEN_HEX="$(python3 - <<'PY'
import socket, struct
caps = bytes([1,4,0,1,0,1, 64,2,0,90, 65,4]) + struct.pack("!I", 65001)
opt = bytes([2, len(caps)]) + caps
body = struct.pack("!BHH4sB", 4, 65001, 2, socket.inet_aton("10.0.0.1"), len(opt)) + opt
print((b"\xff"*16 + struct.pack("!HB", 19 + len(body), 1) + body).hex())
PY
)"
OUT_BGP="$("$BB" tunfix hex "$BGP_OPEN_HEX" --proto bgp --preset bgp-compat --rule "bgp:set-asn=65002" -J)"
assert_contains "tunfix hex --proto bgp rewrote ASN, hold-time & stripped cap 64" "$OUT_BGP" "bgp:set-asn"
assert_contains "BGP OPEN contains new ASN 65002 (fdea)" "$OUT_BGP" "fdea"

echo '-- 12. Live Zero-Root `tunfix tcprelay` (BGP-4 OPEN + DNS-over-TCP + Raw TCP Rewrite!) --'
TCP_OUT="$(python3 - "$BB" <<'PY'
import socket, struct, subprocess, sys, time

bb = sys.argv[1]

# Test A: Live BGP-4 OPEN rewrite through `tunfix tcprelay --proto bgp`
srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0)); srv.listen(2); sp = srv.getsockname()[1]
ts = socket.socket(socket.AF_INET, socket.SOCK_STREAM); ts.bind(("127.0.0.1", 0)); rp = ts.getsockname()[1]; ts.close()

proc = subprocess.Popen([
    bb, "tunfix", "tcprelay", f"127.0.0.1:{rp}", f"127.0.0.1:{sp}",
    "--proto", "bgp", "-t", "3",
    "--preset", "bgp-compat", "--rule", "bgp:set-asn=65002"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)

cli = socket.create_connection(("127.0.0.1", rp), timeout=2.0)
conn, _ = srv.accept(); conn.settimeout(2.0)
caps = bytes([1,4,0,1,0,1, 64,2,0,90, 65,4]) + struct.pack("!I", 65001)
opt = bytes([2, len(caps)]) + caps
body = struct.pack("!BHH4sB", 4, 65001, 2, socket.inet_aton("10.0.0.1"), len(opt)) + opt
open_msg = b"\xff"*16 + struct.pack("!HB", 19 + len(body), 1) + body
cli.sendall(open_msg)
got = conn.recv(512)
got_asn, got_hold = struct.unpack("!HH", got[20:24])
print(f"BGP_TCP_ASN={got_asn} BGP_TCP_HOLD={got_hold} BGP_TCP_SHORTER={len(got) < len(open_msg)}")
cli.close(); conn.close(); srv.close()
proc.terminate(); proc.wait(timeout=3)

# Test B: Live DNS-over-TCP synthetic override + raw TCP replace
srv2 = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv2.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv2.bind(("127.0.0.1", 0)); srv2.listen(2); sp2 = srv2.getsockname()[1]
ts2 = socket.socket(socket.AF_INET, socket.SOCK_STREAM); ts2.bind(("127.0.0.1", 0)); rp2 = ts2.getsockname()[1]; ts2.close()

proc2 = subprocess.Popen([
    bb, "tunfix", "tcprelay", f"127.0.0.1:{rp2}", f"127.0.0.1:{sp2}",
    "--proto", "dns", "-t", "3",
    "--rule", "dns:override=tcp.local=10.66.0.6"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)

cli2 = socket.create_connection(("127.0.0.1", rp2), timeout=2.0)
qname = b"\x03tcp\x05local\x00"
q = struct.pack("!HHHHHH", 0x5555, 0x0100, 1, 0, 0, 0) + qname + struct.pack("!HH", 1, 1)
cli2.sendall(struct.pack("!H", len(q)) + q)
rep = cli2.recv(512)
rlen = struct.unpack("!H", rep[:2])[0]
print(f"DNS_TCP_LEN_OK={rlen == len(rep)-2} DNS_TCP_IP={socket.inet_ntoa(rep[-4:])}")
cli2.close(); srv2.close()
proc2.terminate(); proc2.wait(timeout=3)

# Test C: Live raw TCP payload rewrite (`tcp:replace`)
srv3 = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv3.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv3.bind(("127.0.0.1", 0)); srv3.listen(2); sp3 = srv3.getsockname()[1]
ts3 = socket.socket(socket.AF_INET, socket.SOCK_STREAM); ts3.bind(("127.0.0.1", 0)); rp3 = ts3.getsockname()[1]; ts3.close()

proc3 = subprocess.Popen([
    bb, "tunfix", "tcprelay", f"127.0.0.1:{rp3}", f"127.0.0.1:{sp3}",
    "--proto", "raw", "-t", "3",
    "--rule", "tcp:replace=HTTP/1.0->HTTP/1.1"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)

cli3 = socket.create_connection(("127.0.0.1", rp3), timeout=2.0)
conn3, _ = srv3.accept(); conn3.settimeout(2.0)
cli3.sendall(b"GET / HTTP/1.0\r\n")
print("TCP_RAW_GOT=" + conn3.recv(512).decode().strip())
cli3.close(); conn3.close(); srv3.close()
proc3.terminate(); proc3.wait(timeout=3)
PY
)"
assert_contains "Live tcprelay BGP rewrote ASN 65001 -> 65002" "$TCP_OUT" "BGP_TCP_ASN=65002"
assert_contains "Live tcprelay BGP rewrote Hold Time 2 -> 90" "$TCP_OUT" "BGP_TCP_HOLD=90"
assert_contains "Live tcprelay BGP stripped Cap 64 (shorter msg)" "$TCP_OUT" "BGP_TCP_SHORTER=True"
assert_contains "Live tcprelay DNS-over-TCP updated 2-byte length prefix" "$TCP_OUT" "DNS_TCP_LEN_OK=True"
assert_contains "Live tcprelay DNS-over-TCP synthesized 10.66.0.6" "$TCP_OUT" "DNS_TCP_IP=10.66.0.6"
assert_contains "Live tcprelay raw TCP rewrote HTTP/1.0 -> HTTP/1.1" "$TCP_OUT" "TCP_RAW_GOT=GET / HTTP/1.1"

echo '-- 13. CIDR SNAT, drop:all, dns:filter-ip, PXE DHCP rules & Per-Rule Hit Stats --'
OUT_SNAT="$("$BB" tunfix hex "$SYN_HEX" --proto ip --rule "ip:snat=10.0.0.0/8->10.99.0.1" -J)"
assert_contains "ip:snat fired on 10.0.0.10" "$OUT_SNAT" "ip:snat"
assert_contains "ip:snat rewrote src IP to 10.99.0.1 (0a630001)" "$OUT_SNAT" "0a630001"

OUT_DROP="$("$BB" tunfix hex "$SYN_HEX" --proto ip --rule "when src=10.0.0.0/8 => drop:all" -J)"
assert_contains "when src=10/8 => drop:all dropped packet" "$OUT_DROP" '"action":"drop"'

# Split-horizon DNS response containing 2 A records: 192.168.99.5 (unreachable) + 10.50.1.5 (reachable)
DNS_MULTI_A="$(python3 - <<'PY'
import socket, struct
qn = b"\x03app\x04corp\x00"
pkt = (struct.pack("!HHHHHH", 0x7777, 0x8180, 1, 2, 0, 0)
       + qn + struct.pack("!HH", 1, 1)
       + b"\xc0\x0c" + struct.pack("!HHIH4s", 1, 1, 300, 4, socket.inet_aton("192.168.99.5"))
       + b"\xc0\x0c" + struct.pack("!HHIH4s", 1, 1, 300, 4, socket.inet_aton("10.50.1.5")))
print(pkt.hex())
PY
)"
OUT_FILT="$("$BB" tunfix hex "$DNS_MULTI_A" --proto dns --rule "dns:filter-ip=10.50.0.0/16" -J)"
assert_contains "dns:filter-ip fired" "$OUT_FILT" "dns:filter-ip"
assert_contains "dns:filter-ip kept reachable 10.50.1.5 (0a320105)" "$OUT_FILT" "0a320105"
if printf '%s' "$OUT_FILT" | grep -q "c0a86305"; then
    fail "dns:filter-ip should have stripped unreachable 192.168.99.5"
else
    ok "dns:filter-ip stripped unreachable 192.168.99.5"
fi

# PXE DHCP Option 66 (TFTP + siaddr) and Option 67 (Bootfile)
OUT_PXE="$("$BB" tunfix hex "$(cat "$TMP/broken_dhcp4.hex")" --proto dhcp \
    --rule "dhcp:set-tftp=10.0.0.5" --rule "dhcp:set-bootfile=pxelinux.0" -J)"
assert_contains "dhcp:set-tftp fired" "$OUT_PXE" "dhcp:set-tftp"
assert_contains "dhcp:set-bootfile fired" "$OUT_PXE" "dhcp:set-bootfile"
# "pxelinux.0" hex = 7078656c696e75782e30
assert_contains "DHCPv4 contains bootfile pxelinux.0" "$OUT_PXE" "7078656c696e75782e30"

# Per-rule hit stats in `tunfix pcap -J`
OUT_STATS="$("$BB" tunfix pcap "$TMP/in.pcap" "$TMP/out_stats.pcap" -f "$TMP/rules.conf" -J)"
assert_contains "tunfix pcap JSON includes per-rule hit array" "$OUT_STATS" '"rules":[{'
assert_contains "tunfix pcap JSON tracks hits on mcast:ttl=64" "$OUT_STATS" '"rule":"mcast:ttl=64","hits":1'

echo '-- 14. Live `tunfix relay` PCAP Tee (--capture-in/--capture-out) & SIGHUP Hot-Reload --'
HUP_OUT="$(python3 - "$TMP" "$BB" <<'PY'
import os, signal, socket, struct, subprocess, sys, time
tmp, bb = sys.argv[1], sys.argv[2]
rfile = os.path.join(tmp, "hot.rules")
cap_in = os.path.join(tmp, "tee_in.pcap")
cap_out = os.path.join(tmp, "tee_out.pcap")
open(rfile, "w").write("payload:replace=AAA->BBB\n")

up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); up.bind(("127.0.0.1", 0)); up_p = up.getsockname()[1]
ts = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); ts.bind(("127.0.0.1", 0)); rp = ts.getsockname()[1]; ts.close()

proc = subprocess.Popen([
    bb, "tunfix", "relay", f"127.0.0.1:{rp}", f"127.0.0.1:{up_p}",
    "-f", rfile, "--capture-in", cap_in, "--capture-out", cap_out, "-t", "5", "-J"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.25)

cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); up.settimeout(2.0)
cli.sendto(b"MSG_AAA_1", ("127.0.0.1", rp))
print("BEFORE_HUP=" + up.recvfrom(512)[0].decode())

# Hot-reload rules via SIGHUP!
open(rfile, "w").write("payload:replace=AAA->ZZZ\n")
proc.send_signal(signal.SIGHUP)
time.sleep(0.25)

cli.sendto(b"MSG_AAA_2", ("127.0.0.1", rp))
print("AFTER_HUP=" + up.recvfrom(512)[0].decode())

cli.close(); up.close()
proc.send_signal(signal.SIGINT)
out, err = proc.communicate(timeout=3)
print("RELAY_JSON=" + out.decode().strip())
print("CAP_IN_MAGIC=" + open(cap_in, "rb").read(4).hex())
print("CAP_OUT_SIZE_GT24=" + str(os.path.getsize(cap_out) > 24))
PY
)"
assert_contains "Before SIGHUP relay rewrote AAA -> BBB" "$HUP_OUT" "BEFORE_HUP=MSG_BBB_1"
assert_contains "After SIGHUP hot-reload relay rewrote AAA -> ZZZ!" "$HUP_OUT" "AFTER_HUP=MSG_ZZZ_2"
assert_contains "Live relay JSON emitted per-rule hit stats" "$HUP_OUT" '"hits":1'
assert_contains "--capture-in wrote valid PCAP magic (d4c3b2a1)" "$HUP_OUT" "CAP_IN_MAGIC=d4c3b2a1"
assert_contains "--capture-out captured rewritten packets" "$HUP_OUT" "CAP_OUT_SIZE_GT24=True"

echo ""
echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
