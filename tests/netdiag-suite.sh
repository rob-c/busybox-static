#!/usr/bin/env bash
# Comprehensive automated test suite for unified cross-layer partial-failure
# network diagnostics & remediation (`netdiag` / `netfix`) across DNS, BGP,
# Multicast, UDP, Routing, `all` dashboard, `--emit-rules` -> `tunfix`
# end-to-end healing, and new BGP/UDP/Multicast `tunfix` rules.
set -u

BB="${1:-./dist/darwin-arm64/bin/busybox}"
if [ ! -x "$BB" ]; then
    echo "FAIL: busybox binary not found/executable: $BB" >&2
    exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-netdiag.XXXXXX")"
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

echo "=== BusyBox Cross-Layer Network Diagnostics & Fix Test Suite ==="
echo "Binary: $BB"

echo "-- 1. Applet registration --"
LIST="$("$BB" --list)"
assert_contains "netdiag applet registered" "$(printf '%s\n' "$LIST" | grep -x netdiag)" "netdiag"
assert_contains "netfix alias registered" "$(printf '%s\n' "$LIST" | grep -x netfix)" "netfix"

# Generate synthetic PCAPs & BGP hex fixtures
python3 - "$TMP" <<'PY'
import os, socket, struct, sys

d = sys.argv[1]

def eth_ip4(proto, src, dst, payload, ttl=64, flags_frag=0):
    tot = 20 + len(payload)
    hdr = struct.pack("!BBHHHBBH4s4s", 0x45, 0, tot, 1, flags_frag, ttl, proto, 0,
                      socket.inet_aton(src), socket.inet_aton(dst))
    return bytes([0,1,2,3,4,5, 6,7,8,9,10,11]) + struct.pack("!H", 0x0800) + hdr + payload

def udp_hdr(sp, dp, pay, csum=0):
    return struct.pack("!HHHH", sp, dp, 8 + len(pay), csum) + pay

def tcp_hdr(sp, dp, pay):
    return struct.pack("!HHIIBBHHH", sp, dp, 1, 0, 0x50, 0x18, 65535, 0, 0) + pay

def write_pcap(name, pkts):
    with open(os.path.join(d, name), "wb") as f:
        f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 65535, 1))
        for i, p in enumerate(pkts):
            f.write(struct.pack("<IIII", 1700000000 + i, 0, len(p), len(p)))
            f.write(p)

def enc_qname(name):
    b = bytearray()
    for l in name.split("."): b.append(len(l)); b += l.encode()
    b.append(0); return bytes(b)

# 1. DNS PCAP: query + SERVFAIL + TC=1 truncated + TTL=0 answer
q = struct.pack("!HHHHHH", 1, 0x0100, 1, 0, 0, 0) + enc_qname("app.example.com") + struct.pack("!HH", 1, 1)
r_sf = struct.pack("!HHHHHH", 1, 0x8182, 1, 0, 0, 0) + enc_qname("app.example.com") + struct.pack("!HH", 1, 1) # SERVFAIL
r_tc = struct.pack("!HHHHHH", 2, 0x8380, 1, 1, 0, 0) + enc_qname("big.example.com") + struct.pack("!HH", 1, 1) + bytes([0xc0,0x0c]) + struct.pack("!HHIH4s", 1, 1, 0, 4, socket.inet_aton("10.0.0.1")) # TC=1 & TTL=0
write_pcap("dns-issues.pcap", [
    eth_ip4(17, "10.0.0.10", "8.8.8.8", udp_hdr(40000, 53, q)),
    eth_ip4(17, "8.8.8.8", "10.0.0.10", udp_hdr(53, 40000, r_sf)),
    eth_ip4(17, "8.8.8.8", "10.0.0.10", udp_hdr(53, 40001, r_tc)),
])

# 2. BGP PCAP + Hex: OPEN with illegal hold=2 + Cap 64 (GR) + NOTIFICATION(2,7) Unsupported Cap
caps = bytes([1,4,0,1,0,1, 64,2,0,90, 65,4]) + struct.pack("!I", 65001)
opt = bytes([2, len(caps)]) + caps
body = struct.pack("!BHH4sB", 4, 65001, 2, socket.inet_aton("10.0.0.1"), len(opt)) + opt # hold=2 ILLEGAL!
bgp_open = b"\xff"*16 + struct.pack("!HB", 19 + len(body), 1) + body
bgp_notif = b"\xff"*16 + struct.pack("!HBBB", 21, 3, 2, 7) # OPEN: Unsupported Capability
open(os.path.join(d, "bgp-open-bad.hex"), "w").write(bgp_open.hex())
open(os.path.join(d, "bgp-notif.hex"), "w").write(bgp_notif.hex())
write_pcap("bgp-issues.pcap", [
    eth_ip4(6, "10.0.0.1", "10.0.0.2", tcp_hdr(50000, 179, bgp_open)),
    eth_ip4(6, "10.0.0.2", "10.0.0.1", tcp_hdr(179, 50000, bgp_notif)),
])

# 3. Multicast PCAP: TTL=1 link-local 224.0.0.251:5353 + TTL=1 239.1.2.3:5000
write_pcap("mcast-issues.pcap", [
    eth_ip4(17, "10.0.0.5", "224.0.0.251", udp_hdr(5353, 5353, b"MDNS_DATA"), ttl=1),
    eth_ip4(17, "10.0.0.5", "239.1.2.3",   udp_hdr(5000, 5000, b"VIDEO_DATA"), ttl=1),
])

# 4. UDP PCAP: one-way flow (2 pkts no reply) + ICMP Frag Needed + bad UDP checksum + DF bit set
udp_pkts = [
    eth_ip4(17, "10.0.0.10", "10.0.0.20", udp_hdr(44444, 51820, b"WG_PKT1", csum=0x1234), flags_frag=0x4000),
    eth_ip4(17, "10.0.0.10", "10.0.0.20", udp_hdr(44444, 51820, b"WG_PKT2", csum=0x1234), flags_frag=0x4000),
    eth_ip4(1,  "10.0.0.1",  "10.0.0.10", bytes([3, 4, 0, 0, 0, 0, 0x05, 0x8c])), # ICMP Type 3 Code 4 Frag Needed
]
write_pcap("udp-issues.pcap", udp_pkts)

# 5. TCP PCAP: SYN w/ MSS=1460 (no SYN-ACK -> blackhole), zero-window ACK, RST
tcp_syn_mss = struct.pack("!HHIIBBHHH", 51000, 443, 100, 0, 0x60, 0x02, 65535, 0, 0) + bytes([2, 4, 0x05, 0xb4])
tcp_zwin    = struct.pack("!HHIIBBHHH", 51001, 443, 200, 1, 0x50, 0x10, 0,     0, 0)
tcp_rst     = struct.pack("!HHIIBBHHH", 443, 51001, 1, 201, 0x50, 0x14, 0,     0, 0)
tcp_pkts = [
    eth_ip4(6, "10.0.0.10", "10.0.0.99", tcp_syn_mss),
    eth_ip4(6, "10.0.0.10", "10.0.0.99", tcp_zwin),
    eth_ip4(6, "10.0.0.99", "10.0.0.10", tcp_rst),
]
write_pcap("tcp-issues.pcap", tcp_pkts)

# 6. Combined Multi-Protocol PCAP: broken DHCP OFFER (missing DNS) + DNS + BGP + Mcast + UDP + TCP
dhcp_hdr = bytearray(240)
dhcp_hdr[0] = 2; dhcp_hdr[1] = 1; dhcp_hdr[2] = 6
struct.pack_into("!I", dhcp_hdr, 4, 0xdeadbeef)
dhcp_hdr[16:20] = socket.inet_aton("10.0.0.50")
dhcp_hdr[236:240] = bytes([99, 130, 83, 99])
dhcp_opts = bytes([53, 1, 2, 1, 4, 255, 255, 255, 0, 3, 4, 10, 0, 0, 1, 255]) # OFFER missing Opt 6 DNS!
dhcp_pkt = eth_ip4(17, "10.0.0.1", "255.255.255.255", udp_hdr(67, 68, bytes(dhcp_hdr) + dhcp_opts))
write_pcap("combined-all.pcap", [
    dhcp_pkt,
    eth_ip4(17, "10.0.0.10", "8.8.8.8", udp_hdr(40000, 53, q)),
    eth_ip4(17, "8.8.8.8", "10.0.0.10", udp_hdr(53, 40000, r_sf)),
    eth_ip4(6, "10.0.0.1", "10.0.0.2", tcp_hdr(50000, 179, bgp_open)),
    eth_ip4(17, "10.0.0.5", "239.1.2.3", udp_hdr(5000, 5000, b"VIDEO"), ttl=1),
] + udp_pkts + tcp_pkts)
PY

echo "-- 2. DNS Partial-Failure Diagnostics (resolv.conf, PCAP, live split-brain!) --"
cat > "$TMP/resolv-bad.conf" <<'EOF'
nameserver 10.0.0.53
search prod.local svc.cluster.local cluster.local
options ndots:5
EOF
OUT="$("$BB" netdiag dns --resolv "$TMP/resolv-bad.conf" -J || true)"
assert_contains "DNS resolv detects ndots amplification" "$OUT" "DNS_NDOTS_AMPLIFICATION"
assert_contains "DNS resolv detects .local mDNS conflict" "$OUT" "DNS_SEARCH_MDNS_LOCAL"
assert_contains "DNS resolv prescribes dns:suffix rule" "$OUT" "dns:suffix=.local->.internal"

OUT="$("$BB" netdiag dns --pcap "$TMP/dns-issues.pcap" --emit-rules "$TMP/dns-rules.conf" -J || true)"
assert_contains "DNS PCAP detects SERVFAIL" "$OUT" "DNS_SERVFAIL"
assert_contains "DNS PCAP detects TC=1 truncation" "$OUT" "DNS_TRUNCATED_TC"
assert_contains "DNS PCAP detects TTL=0 flood" "$OUT" "DNS_TTL_ZERO_FLOOD"
assert_contains "DNS --emit-rules exported dns:max-udp=1232" "$(cat "$TMP/dns-rules.conf")" "dns:max-udp=1232"
assert_contains "DNS --emit-rules exported dns:clamp-ttl=60:3600" "$(cat "$TMP/dns-rules.conf")" "dns:clamp-ttl=60:3600"

# Live DNS Split-Brain + Primary-Dead test with 2 mock local UDP/53 servers!
SPLIT_OUT="$(python3 - "$BB" <<'PY'
import socket, struct, subprocess, sys, threading
bb = sys.argv[1]
def start_dns(ans_ip):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    def run():
        s.settimeout(3.0)
        for _ in range(4):
            try: data, addr = s.recvfrom(512)
            except Exception: break
            # Answer with ans_ip
            off = 12
            while off < len(data) and data[off] != 0: off += 1 + data[off]
            qsec = data[12:off+5]
            resp = data[:2] + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0) + qsec + bytes([0xc0,0x0c]) + struct.pack("!HHIH4s", 1, 1, 300, 4, socket.inet_aton(ans_ip))
            s.sendto(resp, addr)
        s.close()
    t = threading.Thread(target=run, daemon=True); t.start()
    return p, t
p1, t1 = start_dns("10.1.1.1")
p2, t2 = start_dns("198.51.100.9")
res = subprocess.run([bb, "netdiag", "dns", "api.test", "--servers", f"127.0.0.1:{p1},127.0.0.1:{p2}", "--verify", "-J"], capture_output=True, text=True)
print(res.stdout)
PY
)"
assert_contains "Live DNS split-brain detected across 2 resolvers" "$SPLIT_OUT" "DNS_SPLIT_BRAIN"
assert_contains "Live DNS split-brain partial_failure=true" "$SPLIT_OUT" '"partial_failure":true'

echo "-- 3. BGP Partial-Failure Diagnostics (Hex, PCAP, live OPEN, tunfix BGP rules!) --"
OUT="$("$BB" netdiag bgp --pcap "$TMP/bgp-issues.pcap" --emit-rules "$TMP/bgp-rules.conf" -J || true)"
assert_contains "BGP PCAP detects illegal Hold Time=2" "$OUT" "BGP_ILLEGAL_HOLD_TIME"
assert_contains "BGP PCAP detects NOTIFICATION(2,7) Unsupported Cap" "$OUT" "BGP_UNSUPPORTED_CAP"
assert_contains "BGP --emit-rules prescribes bgp:hold-time=90" "$(cat "$TMP/bgp-rules.conf")" "bgp:hold-time=90"
assert_contains "BGP --emit-rules prescribes bgp:strip-cap=64" "$(cat "$TMP/bgp-rules.conf")" "bgp:strip-cap=64"

# Now apply the auto-emitted BGP rules to the broken BGP PCAP with `tunfix pcap` and re-diagnose!
"$BB" tunfix pcap "$TMP/bgp-issues.pcap" "$TMP/bgp-fixed.pcap" -f "$TMP/bgp-rules.conf" -J >/dev/null
POST_BGP="$("$BB" netdiag bgp --pcap "$TMP/bgp-fixed.pcap" -J || true)"
assert_contains "Post-tunfix BGP OPEN Hold Time healed to 90s!" "$POST_BGP" '"detail":"90s"'
assert_contains "Post-tunfix BGP Cap 64 stripped (GR=no)!" "$POST_BGP" "GR=no"

echo "-- 4. Multicast Diagnostics (Scope, 32:1 MAC alias, PCAP TTL=1 -> tunfix heal!) --"
OUT="$("$BB" netdiag mcast 224.0.0.251:5353 -J || true)"
assert_contains "Mcast 224.0.0.251 L2 MAC 01:00:5e:00:00:fb" "$OUT" "01:00:5e:00:00:fb"
assert_contains "Mcast flags MCAST_LINK_LOCAL_SCOPE" "$OUT" "MCAST_LINK_LOCAL_SCOPE"

OUT="$("$BB" netdiag mcast --pcap "$TMP/mcast-issues.pcap" --emit-rules "$TMP/mcast-rules.conf" -J || true)"
assert_contains "Mcast PCAP detects MCAST_TTL_ONE" "$OUT" "MCAST_TTL_ONE"
assert_contains "Mcast PCAP detects MCAST_LINK_LOCAL_NONROUTABLE" "$OUT" "MCAST_LINK_LOCAL_NONROUTABLE"
assert_contains "Mcast --emit-rules prescribes mcast:ttl=64" "$(cat "$TMP/mcast-rules.conf")" "mcast:ttl=64"

# Apply `mcast:ttl=64` + `mcast:to-unicast=10.50.0.5` with `tunfix pcap` and verify!
OUT_MC="$("$BB" tunfix pcap "$TMP/mcast-issues.pcap" "$TMP/mcast-fixed.pcap" --rule "mcast:ttl=64" --rule "mcast:to-unicast=10.50.0.5" -J)"
assert_contains "tunfix mcast:ttl + mcast:to-unicast rewrote both packets" "$OUT_MC" '"modified":2'

echo "-- 5. UDP Diagnostics (PCAP Frag Needed, Bad Csum, One-Way Flow -> tunfix udp:clear-df!) --"
OUT="$("$BB" netdiag udp --pcap "$TMP/udp-issues.pcap" --emit-rules "$TMP/udp-rules.conf" -J || true)"
assert_contains "UDP PCAP detects UDP_PMTUD_FRAG_NEEDED" "$OUT" "UDP_PMTUD_FRAG_NEEDED"
assert_contains "UDP PCAP detects UDP_BAD_CHECKSUM" "$OUT" "UDP_BAD_CHECKSUM"
assert_contains "UDP PCAP detects UDP_ONE_WAY_FLOW" "$OUT" "UDP_ONE_WAY_FLOW"
assert_contains "UDP --emit-rules prescribes udp:clear-df" "$(cat "$TMP/udp-rules.conf")" "udp:clear-df"

OUT_U="$("$BB" tunfix pcap "$TMP/udp-issues.pcap" "$TMP/udp-fixed.pcap" --rule "udp:clear-df" -J)"
assert_contains "tunfix udp:clear-df rewrote 2 UDP packets (and fixed checksum!)" "$OUT_U" '"modified":2'
POST_U="$("$BB" netdiag udp --pcap "$TMP/udp-fixed.pcap" -J || true)"
assert_contains "Post-tunfix UDP bad_csum=0!" "$POST_U" "bad_csum=0"

echo "-- 6. Routing Table Partial-Failure & LPM Diagnostics --"
cat > "$TMP/routes-broken.txt" <<'EOF'
default via 10.10.2.1 dev eth0 metric 100
default via 192.168.1.1 dev wlan0 metric 100
10.10.1.0/24 dev eth0 metric 10
blackhole 172.16.99.0/24
EOF
OUT="$("$BB" netdiag routing --routes-file "$TMP/routes-broken.txt" --local-net 10.10.1.0/24 --target 172.16.99.5 -J || true)"
assert_contains "Routing detects dual equal-metric defaults" "$OUT" "ROUTE_DUAL_DEFAULT_CONFLICT"
assert_contains "Routing detects off-subnet default gateway" "$OUT" "ROUTE_GW_OFF_SUBNET"
assert_contains "Routing LPM detects target hitting blackhole" "$OUT" "ROUTE_BLACKHOLE_HIT"

cat > "$TMP/routes-ok.txt" <<'EOF'
default via 10.10.1.1 dev eth0 metric 100
10.10.1.0/24 dev eth0 metric 10
EOF
OUT="$("$BB" netdiag routing --routes-file "$TMP/routes-ok.txt" --local-net 10.10.1.0/24 --target 8.8.8.8 -J)"
assert_contains "Healthy routing table passes" "$OUT" '"health":"ok"'
assert_contains "Healthy routing LPM resolves 8.8.8.8 via 10.10.1.1" "$OUT" "via 10.10.1.1"

echo '-- 7. Unified netdiag all Cross-Layer Dashboard & RGB --'
OUT="$("$BB" netdiag all -J || true)"
assert_contains "netdiag all JSON domain=all" "$OUT" '"domain":"all"'
assert_contains "netdiag all includes Routing" "$OUT" '"name":"Routing"'
assert_contains "netdiag all includes DNS" "$OUT" '"name":"DNS"'
assert_contains "netdiag all includes Multicast" "$OUT" '"name":"Multicast"'
assert_contains "netdiag all includes UDP" "$OUT" '"name":"UDP"'
OUT_RGB="$(BB_COLOR=always "$BB" netfix all || true)"
assert_contains "netfix all emits 24-bit RGB ANSI" "$OUT_RGB" '38;2;'

echo '-- 8. TCP PCAP Forensics (SYN Blackhole, RST, Zero-Window, High MSS -> tcp:mss=1360) --'
OUT="$("$BB" netdiag tcp --pcap "$TMP/tcp-issues.pcap" --emit-rules "$TMP/tcp-rules.conf" -J || true)"
assert_contains "TCP PCAP detects SYN blackhole" "$OUT" "TCP_SYN_BLACKHOLE"
assert_contains "TCP PCAP detects RST" "$OUT" "TCP_RST_OBSERVED"
assert_contains "TCP PCAP detects Zero-Window stall" "$OUT" "TCP_ZERO_WINDOW_STALL"
assert_contains "TCP PCAP detects High MSS PMTUD risk" "$OUT" "TCP_HIGH_MSS_PMTUD_RISK"
assert_contains "TCP --emit-rules prescribes tcp:mss=1360" "$(cat "$TMP/tcp-rules.conf")" "tcp:mss=1360"

echo '-- 9. ARP Conflict / Spoofing & Incomplete Neighbor Diagnostics --'
cat > "$TMP/arp-bad.txt" <<'EOF'
? (10.0.0.1) at aa:bb:cc:dd:ee:01 on eth0
? (10.0.0.1) at aa:bb:cc:dd:ee:99 on eth0
? (10.0.0.2) at 00:00:00:00:00:00 on eth0
? (10.0.0.3) at 11:22:33:44:55:66 on eth0
EOF
OUT="$("$BB" netdiag arp --from-file "$TMP/arp-bad.txt" -J || true)"
assert_contains "ARP detects IP-MAC spoofing conflict" "$OUT" "ARP_SPOOF_CONFLICT"
assert_contains "ARP detects incomplete neighbor" "$OUT" "ARP_INCOMPLETE_NEIGHBOR"

echo '-- 10. Unified Multi-Protocol PCAP Auto-Forensics -> Combined tunfix Ruleset --'
OUT="$("$BB" netdiag pcap "$TMP/combined-all.pcap" --emit-rules "$TMP/combined.rules" -J || true)"
assert_contains "Unified PCAP detects DHCP missing DNS" "$OUT" "DHCP_OFFER_MISSING_DNS"
assert_contains "Unified PCAP detects DNS SERVFAIL" "$OUT" "DNS_SERVFAIL"
assert_contains "Unified PCAP detects BGP illegal Hold Time" "$OUT" "BGP_ILLEGAL_HOLD_TIME"
assert_contains "Unified PCAP detects Multicast TTL=1" "$OUT" "MCAST_TTL_ONE"
assert_contains "Unified PCAP detects UDP Frag Needed" "$OUT" "UDP_PMTUD_FRAG_NEEDED"
assert_contains "Unified PCAP detects TCP High MSS" "$OUT" "TCP_HIGH_MSS_PMTUD_RISK"
RULES_TXT="$(cat "$TMP/combined.rules")"
assert_contains "Combined rules include dhcp:autofix" "$RULES_TXT" "dhcp:autofix"
assert_contains "Combined rules include bgp:hold-time=90" "$RULES_TXT" "bgp:hold-time=90"
assert_contains "Combined rules include mcast:ttl=64" "$RULES_TXT" "mcast:ttl=64"
assert_contains "Combined rules include udp:clear-df" "$RULES_TXT" "udp:clear-df"
assert_contains "Combined rules include tcp:mss=1360" "$RULES_TXT" "tcp:mss=1360"
OUT_HEAL="$("$BB" tunfix pcap "$TMP/combined-all.pcap" "$TMP/combined-healed.pcap" -f "$TMP/combined.rules" -J)"
assert_contains "Combined emitted rules cleanly rewrite multi-protocol PCAP" "$OUT_HEAL" '"packets_in":11'

echo '-- 11. Surgical netfix dns --apply Atomic Repair & Rollback Backup --'
cp "$TMP/resolv-bad.conf" "$TMP/resolv-fix.conf"
FIX_OUT="$("$BB" netfix dns --resolv "$TMP/resolv-fix.conf" --apply || true)"
assert_contains "netfix dns --apply reports backup & rewrite" "$FIX_OUT" "netfix.bak"
assert_contains "Backup file created" "$(ls "$TMP/resolv-fix.conf.netfix.bak")" "netfix.bak"
FIXED_TXT="$(cat "$TMP/resolv-fix.conf")"
assert_contains "netfix lowered ndots:5 to ndots:2" "$FIXED_TXT" "ndots:2"
if printf '%s' "$FIXED_TXT" | grep -q 'prod.local'; then
    fail "netfix should have stripped .local from search"
else
    ok "netfix stripped .local from search line"
fi
RECHECK="$("$BB" netdiag dns --resolv "$TMP/resolv-fix.conf" -J)"
assert_contains "Post-netfix resolv.conf passes netdiag dns cleanly!" "$RECHECK" '"health":"ok"'

echo '-- 12. DNS EDNS0-Only Black-Hole PCAP Forensics -> dns:strip-edns --'
python3 - "$TMP" <<'PY'
import os, socket, struct, sys
d = sys.argv[1]
def eth_ip4(proto, src, dst, payload):
    tot = 20 + len(payload)
    hdr = struct.pack("!BBHHHBBH4s4s", 0x45, 0, tot, 1, 0, 64, proto, 0, socket.inet_aton(src), socket.inet_aton(dst))
    return bytes(12) + struct.pack("!H", 0x0800) + hdr + payload
def udp(sp, dp, pay): return struct.pack("!HHHH", sp, dp, 8 + len(pay), 0) + pay
qn = b"\x04good\x04test\x00"
# Plain query (txid=1, AR=0) gets a reply; EDNS0 query (txid=2, AR=1 OPT) gets ZERO reply!
q_plain = struct.pack("!HHHHHH", 1, 0x0100, 1, 0, 0, 0) + qn + struct.pack("!HH", 1, 1)
r_plain = struct.pack("!HHHHHH", 1, 0x8180, 1, 1, 0, 0) + qn + struct.pack("!HH", 1, 1) + b"\xc0\x0c" + struct.pack("!HHIH4s", 1, 1, 300, 4, socket.inet_aton("10.1.2.3"))
q_edns  = struct.pack("!HHHHHH", 2, 0x0100, 1, 0, 0, 1) + qn + struct.pack("!HH", 1, 1) + b"\x00" + struct.pack("!HHIH", 41, 4096, 0, 0)
pkts = [
    eth_ip4(17, "10.0.0.10", "8.8.8.8", udp(41000, 53, q_plain)),
    eth_ip4(17, "8.8.8.8", "10.0.0.10", udp(53, 41000, r_plain)),
    eth_ip4(17, "10.0.0.10", "8.8.8.8", udp(41001, 53, q_edns)),
]
with open(os.path.join(d, "edns-drop.pcap"), "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 65535, 1))
    for i, p in enumerate(pkts):
        f.write(struct.pack("<IIII", 1700000000 + i, 0, len(p), len(p))); f.write(p)
PY
OUT_EDNS="$("$BB" netdiag dns --pcap "$TMP/edns-drop.pcap" --emit-rules "$TMP/edns.rules" -J || true)"
assert_contains "DNS PCAP detects EDNS0-only blackhole" "$OUT_EDNS" "DNS_EDNS_BLACKHOLE"
assert_contains "DNS --emit-rules prescribes dns:strip-edns" "$(cat "$TMP/edns.rules")" "dns:strip-edns"

echo '-- 13. Dual-Stack IPv4 vs IPv6 Partial Failure (`netdiag dualstack`) --'
DS_OUT="$(python3 - "$BB" <<'PY'
import socket, subprocess, sys
bb = sys.argv[1]
s4 = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s4.bind(("127.0.0.1", 0)); s4.listen(2); p4 = s4.getsockname()[1]
# Pick a closed IPv6 port on ::1
s6 = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
s6.bind(("::1", 0)); p6 = s6.getsockname()[1]; s6.close()
res = subprocess.run([bb, "netdiag", "dualstack", "--v4", f"127.0.0.1:{p4}", "--v6", f"[::1]:{p6}", "-J"],
                     capture_output=True, text=True)
s4.close()
print(res.stdout)
PY
)"
assert_contains "Dualstack detects IPv4 OK + IPv6 blackhole" "$DS_OUT" "DUALSTACK_V6_BLACKHOLE"
assert_contains "Dualstack partial_failure=true" "$DS_OUT" '"partial_failure":true'
assert_contains "Dualstack prescribes dns:strip-aaaa" "$DS_OUT" "dns:strip-aaaa"

echo '-- 14. NAT / Conntrack Exhaustion Diagnostics (`netdiag nat`) --'
OUT_NAT="$("$BB" netdiag nat --conntrack-cur 62000 --conntrack-max 65536 -J || true)"
assert_contains "NAT detects conntrack exhaustion (>=90%)" "$OUT_NAT" "NAT_CONNTRACK_EXHAUSTION"
assert_contains "NAT reports 94% usage" "$OUT_NAT" "94%"
OUT_ALL="$("$BB" netdiag all -J || true)"
assert_contains "netdiag all includes ARP" "$OUT_ALL" '"name":"ARP"'
assert_contains "netdiag all includes NAT" "$OUT_ALL" '"name":"NAT"'

echo '-- 15. Live TCP vs TLS Handshake / Alert / Plaintext Diagnostics (`netdiag tls`) --'
TLS_OUT="$(python3 - "$BB" <<'PY'
import socket, subprocess, sys, threading
bb = sys.argv[1]

def serve_once(payload):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0)); s.listen(2); p = s.getsockname()[1]
    def run():
        s.settimeout(3.0)
        try:
            c, _ = s.accept(); c.settimeout(2.0); c.recv(512)
            if payload: c.sendall(payload)
            c.close()
        except Exception: pass
        s.close()
    threading.Thread(target=run, daemon=True).start()
    return p

# 1. TLS Alert: fatal unrecognized_name(112)
p_alert = serve_once(bytes([21, 3, 3, 0, 2, 2, 112]))
r1 = subprocess.run([bb, "netdiag", "tls", f"127.0.0.1:{p_alert}", "--sni", "wrong.host", "-J"], capture_output=True, text=True)
print("TLS_ALERT=" + r1.stdout.strip())

# 2. Plaintext HTTP on TLS port
p_http = serve_once(b"HTTP/1.1 400 Bad Request\r\n\r\n")
r2 = subprocess.run([bb, "netdiag", "tls", f"127.0.0.1:{p_http}", "-J"], capture_output=True, text=True)
print("TLS_HTTP=" + r2.stdout.strip())

# 3. Valid TLS ServerHello
sh = bytes([22, 3, 3, 0, 42, 2, 0, 0, 38, 3, 3]) + bytes(32) + bytes([0, 0xc0, 0x2f, 0])
p_ok = serve_once(sh)
r3 = subprocess.run([bb, "netdiag", "tls", f"127.0.0.1:{p_ok}", "-J"], capture_output=True, text=True)
print("TLS_OK=" + r3.stdout.strip())
PY
)"
assert_contains "netdiag tls detects TLS Alert unrecognized_name(112)" "$TLS_OUT" "TLS_ALERT_RECEIVED"
assert_contains "netdiag tls decodes unrecognized_name alert text" "$TLS_OUT" "unrecognized_name"
assert_contains "netdiag tls detects plaintext HTTP on TLS port" "$TLS_OUT" "TLS_PLAINTEXT_HTTP_ON_TLS_PORT"
assert_contains "netdiag tls validates healthy ServerHello" "$TLS_OUT" '"health":"ok"'

echo '-- 16. Direct `netdiag dhcp --pcap` Partial-Failure & Rule Export --'
OUT_DHCP="$("$BB" netdiag dhcp --pcap "$TMP/combined-all.pcap" --emit-rules "$TMP/dhcp-direct.rules" -J || true)"
assert_contains "netdiag dhcp detects DHCP_OFFER_MISSING_DNS" "$OUT_DHCP" "DHCP_OFFER_MISSING_DNS"
assert_contains "netdiag dhcp prescribes dhcp:set-dns" "$(cat "$TMP/dhcp-direct.rules")" "dhcp:set-dns=1.1.1.1,8.8.8.8"

echo ""
echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
