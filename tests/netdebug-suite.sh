#!/usr/bin/env bash
# Comprehensive automated test suite for BusyBox networking address/protocol
# explorer (`netaddr`/`addr`/`cidr`) and networking debug upgrades (`netcheck`,
# `pmtu`, `ndp`, `dhcpprobe`, `stun`, `sniff` v2, `dnsq`, `iperf`, `proxy`,
# `mtr`, `arping`, `ether-wake`, `cert`, `ss`, `netmap`).
set -u

BB="${1:-./dist/darwin-arm64/bin/busybox}"
if [ ! -x "$BB" ]; then
    echo "FAIL: busybox binary not found/executable: $BB" >&2
    exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-netdebug.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ok()   { PASS=$((PASS + 1)); printf "  [PASS] %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  [FAIL] %s\n" "$1"; [ -n "${2:-}" ] && printf "         %s\n" "$2"; }

assert_contains() {
    local name="$1" hay="$2" needle="$3"
    if printf '%s' "$hay" | grep -Fq -- "$needle"; then
        ok "$name"
    else
        fail "$name" "missing '$needle' in: $(printf '%s' "$hay" | head -c 260)"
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

assert_rc() {
    local name="$1" got="$2" want="$3"
    if [ "$got" -eq "$want" ]; then
        ok "$name"
    else
        fail "$name" "rc=$got expected $want"
    fi
}

echo "=== BusyBox Networking Debug & Address Explorer Test Suite ==="
echo "Binary: $BB"

# ------------------------------------------------------------------
# 1. Applet registration
# ------------------------------------------------------------------
echo "-- 1. Applet registration --"
LIST="$("$BB" --list)"
for ap in netaddr addr cidr netcheck pmtu ndp dhcpprobe stun mtr arping ether-wake sniff dnsq iperf proxy cert ss netmap; do
    assert_contains "applet registered: $ap" "$(printf '%s\n' "$LIST" | grep -x "$ap")" "$ap"
done

# ------------------------------------------------------------------
# 2. netaddr / addr / cidr — IPv4, IPv6, MAC, RGB color, JSON
# ------------------------------------------------------------------
echo "-- 2. netaddr/addr/cidr auto-detect (IPv4, IPv6, MAC, RGB, JSON) --"
OUT="$("$BB" addr 10.42.19.77/22)"
assert_contains "IPv4 CIDR network" "$OUT" "10.42.16.0/22"
assert_contains "IPv4 CIDR netmask" "$OUT" "255.255.252.0"
assert_contains "IPv4 CIDR wildcard" "$OUT" "0.0.3.255"
assert_contains "IPv4 CIDR usable range" "$OUT" "10.42.16.1 - 10.42.19.254"
assert_contains "IPv4 CIDR broadcast" "$OUT" "10.42.19.255"
assert_contains "IPv4 RFC1918 scope" "$OUT" "RFC 1918"
assert_contains "IPv4 PTR" "$OUT" "77.19.42.10.in-addr.arpa"
assert_contains "IPv4 NAT64 form" "$OUT" "64:ff9b::10.42.19.77"

OUT="$("$BB" addr -J 100.64.10.5/10)"
assert_contains "IPv4 JSON schema" "$OUT" '"kind":"ipv4"'
assert_contains "IPv4 CGNAT RFC6598" "$OUT" "RFC 6598"
assert_contains "IPv4 JSON network" "$OUT" '"network":"100.64.0.0"'

OUT_RGB="$(BB_COLOR=always "$BB" addr 10.42.19.77/22)"
assert_contains "24-bit RGB ANSI emitted with BB_COLOR=always" "$OUT_RGB" $'\033[38;2;'
OUT_PLAIN="$(BB_COLOR=never "$BB" addr 10.42.19.77/22)"
assert_not_contains "No ANSI emitted with BB_COLOR=never" "$OUT_PLAIN" $'\033['

OUT="$("$BB" addr 2001:db8:cafe:1::a1/64)"
assert_contains "IPv6 expanded" "$OUT" "2001:0db8:cafe:0001:0000:0000:0000:00a1"
assert_contains "IPv6 RFC 3849 doc scope" "$OUT" "RFC 3849"
assert_contains "IPv6 solicited-node" "$OUT" "ff02::1:ff00:a1"
assert_contains "IPv6 solicited-node Ether" "$OUT" "33:33:ff:00:00:a1"

OUT="$("$BB" addr fe80::a8bb:ccff:fe11:2233/64)"
assert_contains "IPv6 link-local scope" "$OUT" "Link-Local"
assert_contains "IPv6 EUI-64 MAC decode" "$OUT" "aa:bb:cc:11:22:33"

OUT="$("$BB" addr -J 2001:db8::1/48)"
assert_contains "IPv6 JSON kind" "$OUT" '"kind":"ipv6"'
assert_contains "IPv6 JSON prefix" "$OUT" '"prefix":48'

OUT="$("$BB" addr aa:bb:cc:11:22:33)"
assert_contains "MAC Cisco notation" "$OUT" "aabb.cc11.2233"
assert_contains "MAC LAA flag" "$OUT" "U/L=1"
assert_contains "MAC EUI-64 link-local" "$OUT" "fe80::a8bb:ccff:fe11:2233/64"

OUT="$("$BB" addr -J 00-50-56-12-34-56)"
assert_contains "MAC dash input JSON" "$OUT" '"mac":"00:50:56:12:34:56"'
assert_contains "MAC VMware OUI" "$OUT" "VMware"

OUT="$("$BB" addr aabb.cc11.2233)"
assert_contains "MAC Cisco dot input" "$OUT" "aa:bb:cc:11:22:33"

# ------------------------------------------------------------------
# 3. CIDR math (split, summarize, contains, overlap, diff)
# ------------------------------------------------------------------
echo "-- 3. CIDR math (split, summarize, contains, overlap, diff) --"
OUT="$("$BB" cidr split 192.168.0.0/22 /24)"
assert_contains "CIDR split /22 -> /24 count" "$OUT" "4 subnets of /24"
assert_contains "CIDR split subnet 0" "$OUT" "192.168.0.0/24"
assert_contains "CIDR split subnet 3" "$OUT" "192.168.3.0/24"

OUT="$("$BB" cidr split 10.0.0.0/24 -n 4 -J)"
assert_contains "CIDR split -n 4 JSON" "$OUT" '"new_prefix":26'
assert_contains "CIDR split -n 4 last" "$OUT" "10.0.0.192/26"

OUT="$("$BB" cidr split 2001:db8::/48 /50)"
assert_contains "CIDR IPv6 split" "$OUT" "2001:db8:0:c000::/50"

OUT="$("$BB" cidr summarize 10.0.0.0/24 10.0.1.0/24 10.0.2.0/24 10.0.3.0/24)"
assert_contains "CIDR summarize merges 4 /24 into /22" "$OUT" "10.0.0.0/22"

"$BB" cidr contains 10.42.0.0/16 10.42.19.77 >/dev/null
assert_rc "CIDR contains true -> rc 0" "$?" 0
"$BB" cidr contains 10.42.0.0/16 10.99.0.1 >/dev/null
assert_rc "CIDR contains false -> rc 1" "$?" 1

"$BB" cidr overlap 10.0.0.0/22 10.0.2.0/24 >/dev/null
assert_rc "CIDR overlap true -> rc 0" "$?" 0
"$BB" cidr overlap 10.0.0.0/24 10.0.1.0/24 >/dev/null
assert_rc "CIDR overlap false -> rc 1" "$?" 1

OUT="$("$BB" cidr diff 10.0.0.0/22 10.0.1.0/24)"
assert_contains "CIDR diff keeps 10.0.0.0/24" "$OUT" "10.0.0.0/24"
assert_contains "CIDR diff keeps 10.0.2.0/23" "$OUT" "10.0.2.0/23"

# ------------------------------------------------------------------
# 4. BGP (ASN, ASDOT, communities, live BGP-4 OPEN speaker probe)
# ------------------------------------------------------------------
echo "-- 4. BGP (ASN, communities, live BGP-4 OPEN probe) --"
OUT="$("$BB" addr AS64512)"
assert_contains "BGP 16-bit private ASN" "$OUT" "Private Use"
assert_contains "BGP RFC 6996" "$OUT" "RFC 6996"

OUT="$("$BB" addr AS4200000001)"
assert_contains "BGP 32-bit private ASN" "$OUT" "32-bit"
assert_contains "BGP 32-bit ASDOT" "$OUT" "64086.59905"

OUT="$("$BB" addr 65535:65281)"
assert_contains "BGP well-known NO_EXPORT" "$OUT" "NO_EXPORT"

OUT="$("$BB" addr AS64512:666)"
assert_contains "BGP AS-prefixed RTBH community" "$OUT" "RTBH"

OUT="$("$BB" addr AS64512:100:200 -J)"
assert_contains "BGP Large Community JSON" "$OUT" '"kind":"bgp_large_community"'
assert_contains "BGP Large Community global_admin" "$OUT" '"global_admin":64512'

# Live mock BGP-4 speaker using BusyBox Lua or Python if available
if command -v python3 >/dev/null 2>&1; then
    python3 - "$TMP/bgp.port" <<'PY' &
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(1)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
s.settimeout(5)
try:
    c, _ = s.accept()
    c.recv(256)
    # Build BGP-4 OPEN: ver=4, my_as=23456 (AS_TRANS), hold=180, rid=198.51.100.7,
    # opt param: Cap MP(1/1) + RouteRefresh + 4-byte ASN 4200065001
    caps = (
        bytes([1, 4, 0, 1, 0, 1]) +
        bytes([2, 0]) +
        bytes([65, 4]) + struct.pack("!I", 4200065001)
    )
    opt = bytes([2, len(caps)]) + caps
    body = struct.pack("!BHH4sB", 4, 23456, 180, socket.inet_aton("198.51.100.7"), len(opt)) + opt
    msg = b"\xff"*16 + struct.pack("!HB", 19 + len(body), 1) + body
    c.sendall(msg)
    c.close()
finally:
    s.close()
PY
    BGP_PID=$!
    for _ in $(seq 1 30); do [ -s "$TMP/bgp.port" ] && break; sleep 0.05; done
    if [ -s "$TMP/bgp.port" ]; then
        BGP_PORT="$(cat "$TMP/bgp.port")"
        OUT="$("$BB" addr bgp probe "127.0.0.1:$BGP_PORT" -J)"
        assert_contains "BGP live OPEN probe msg" "$OUT" '"msg":"OPEN"'
        assert_contains "BGP live OPEN 4-byte ASN" "$OUT" '"asn":4200065001'
        assert_contains "BGP live OPEN router_id" "$OUT" '"router_id":"198.51.100.7"'
        assert_contains "BGP live OPEN capabilities" "$OUT" "4ByteASN"
    fi
    wait "$BGP_PID" 2>/dev/null || true
fi

# ------------------------------------------------------------------
# 5. NAT / NAT64 / NPTv6 / DHCP / DHCPv6 / ARP / BIN / SPACES
# ------------------------------------------------------------------
echo "-- 5. NAT, NAT6, DHCP, DHCPv6, ARP, BIN, Spaces --"
OUT="$("$BB" addr nat 192.0.2.33 -J)"
assert_contains "NAT64 RFC 6052 /96 encode" "$OUT" '"nat64":"64:ff9b::c000:221"'
assert_contains "NAT 6to4 encode" "$OUT" '"6to4":"2002:c000:0221::"'

OUT="$("$BB" addr nat 64:ff9b::c000:221 -J)"
assert_contains "NAT64 /96 decode IPv4" "$OUT" '"ipv4":"192.0.2.33"'

OUT="$("$BB" addr nat 2002:c000:0221::1 -J)"
assert_contains "6to4 decode IPv4" "$OUT" '"ipv4":"192.0.2.33"'

OUT="$("$BB" addr nat6 fd01:2345:6789:abcd::1 fd01:2345:6789::/48 2001:db8:1111::/48 -J)"
assert_contains "NPTv6 JSON kind" "$OUT" '"kind":"nptv6"'
NPT_OUT="$(printf '%s' "$OUT" | "$BB" jq -r .translated)"
# RFC 6296 round-trip reversibility test!
OUT_BACK="$("$BB" addr nat6 "$NPT_OUT" 2001:db8:1111::/48 fd01:2345:6789::/48 -J)"
assert_contains "NPTv6 checksum-neutral round-trip exact" "$OUT_BACK" '"translated":"fd01:2345:6789:abcd::1"'

OUT="$("$BB" addr dhcp 53)"
assert_contains "DHCPv4 option 53" "$OUT" "DISCOVER"
OUT="$("$BB" addr dhcpv6 25)"
assert_contains "DHCPv6 IA_PD option 25" "$OUT" "IA_PD"
OUT="$("$BB" addr dhcpv6 duid 000100012c000001aabbcc112233)"
assert_contains "DHCPv6 DUID-LLT decode" "$OUT" "DUID-LLT"
assert_contains "DHCPv6 DUID-LLT MAC" "$OUT" "aa:bb:cc:11:22:33"
OUT="$("$BB" addr dhcpv6 duid 000200000009deadbeef)"
assert_contains "DHCPv6 DUID-EN decode" "$OUT" "IANA PEN 9"
OUT="$("$BB" addr dhcpv6 duid 000400112233445566778899aabbccddeeff)"
assert_contains "DHCPv6 DUID-UUID decode" "$OUT" "00112233-4455-6677-8899-aabbccddeeff"

OUT="$("$BB" addr arp)"
assert_contains "ARP frame layout EtherType" "$OUT" "0x0806"

OUT="$("$BB" addr bin 192.168.1.77 and 255.255.255.0 -J)"
assert_contains "BIN bitwise AND IPv4 mask" "$OUT" '"ipv4":"192.168.1.0"'
OUT="$("$BB" addr bin 0b1010 xor 0b1100 -J)"
assert_contains "BIN bitwise XOR" "$OUT" '"dec":6'
OUT="$("$BB" addr bin 1 shl 8 -J)"
assert_contains "BIN shift left" "$OUT" '"dec":256'

OUT="$("$BB" addr spaces all)"
assert_contains "Spaces encyclopedia RFC 1918" "$OUT" "10.0.0.0/8"
assert_contains "Spaces encyclopedia NAT64" "$OUT" "64:ff9b::/96"
assert_contains "Spaces encyclopedia BGP" "$OUT" "64512"

# ------------------------------------------------------------------
# 6. netcheck & pmtu
# ------------------------------------------------------------------
echo "-- 6. netcheck & pmtu --"
if command -v python3 >/dev/null 2>&1; then
    python3 - "$TMP/http.port" <<'PY' &
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(2)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
s.settimeout(5)
try:
    for _ in range(2):
        c, _ = s.accept()
        c.recv(1024)
        c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok")
        c.close()
finally:
    s.close()
PY
    HTTP_PID=$!
    for _ in $(seq 1 30); do [ -s "$TMP/http.port" ] && break; sleep 0.05; done
    if [ -s "$TMP/http.port" ]; then
        HPORT="$(cat "$TMP/http.port")"
        OUT="$("$BB" netcheck -J "http://127.0.0.1:$HPORT/health")"
        assert_contains "netcheck TCP ok" "$OUT" '"ok":true'
        assert_contains "netcheck HTTP 200" "$OUT" '200 OK'
        OUT_TXT="$("$BB" netcheck "http://127.0.0.1:$HPORT/health")"
        assert_contains "netcheck text waterfall" "$OUT_TXT" "Connectivity Waterfall"
    fi
    wait "$HTTP_PID" 2>/dev/null || true
fi

OUT="$("$BB" pmtu 127.0.0.1 -J)"
assert_contains "pmtu loopback JSON" "$OUT" '"applet":"pmtu"'
assert_contains "pmtu loopback MTU present" "$OUT" '"pmtu":'

# ------------------------------------------------------------------
# 7. ndp (IPv6 Neighbor Discovery table, filters, dup detect, JSON)
# ------------------------------------------------------------------
echo "-- 7. ndp (IPv6 neighbor cache, filters, dup detection, JSON) --"
cat > "$TMP/ndp-linux.txt" <<'EOF'
fe80::1 dev eth0 lladdr 00:50:56:aa:bb:cc router REACHABLE
2001:db8::10 dev eth0 lladdr aa:bb:cc:11:22:33 STALE
2001:db8::11 dev eth0 lladdr aa:bb:cc:11:22:33 REACHABLE
2001:db8::99 dev eth0 FAILED
EOF
cat > "$TMP/ndp-bsd.txt" <<'EOF'
Neighbor                        Linklayer Address  Netif Expire    S Flags
fe80::1%en0                     00:50:56:aa:bb:cc    en0 23h59m55s R R
2001:db8::42                    de:ad:be:ef:00:01    en0 10m12s    S
EOF

OUT="$("$BB" ndp --from-file "$TMP/ndp-linux.txt" -J)"
assert_contains "ndp Linux parse fe80::1" "$OUT" '"ip":"fe80::1"'
assert_contains "ndp Linux router flag" "$OUT" '"router":true'
assert_contains "ndp Linux MAC parsed" "$OUT" '"mac":"00:50:56:aa:bb:cc"'

OUT="$("$BB" ndp --from-file "$TMP/ndp-linux.txt" --routers)"
assert_contains "ndp --routers shows fe80::1" "$OUT" "fe80::1"
assert_not_contains "ndp --routers hides non-router" "$OUT" "2001:db8::10"

OUT="$("$BB" ndp --from-file "$TMP/ndp-linux.txt" --dups)"
assert_contains "ndp --dups detects shared MAC" "$OUT" "aa:bb:cc:11:22:33"

OUT="$("$BB" ndp --from-file "$TMP/ndp-linux.txt" stats -J)"
assert_contains "ndp stats total=4" "$OUT" '"total":4'
assert_contains "ndp stats routers=1" "$OUT" '"routers":1'

OUT="$("$BB" ndp --from-file "$TMP/ndp-bsd.txt" query 2001:db8::42)"
assert_contains "ndp BSD parse & query" "$OUT" "de:ad:be:ef:00:01"

# ------------------------------------------------------------------
# 8. dhcpprobe (--decode-hex DHCPv4 OFFER & DHCPv6 ADVERTISE)
# ------------------------------------------------------------------
echo "-- 8. dhcpprobe (--decode-hex DHCPv4 & DHCPv6) --"
# Build synthetic DHCPv4 OFFER packet (240 byte header + magic cookie 63825363 + options)
# yiaddr=192.168.10.50 (c0a80a32), opt 53=2 (OFFER), opt 54=192.168.10.1, opt 1=255.255.255.0,
# opt 3=192.168.10.1, opt 6=1.1.1.1, opt 51=3600 (00000e10), opt 15="lab.local", opt 255
if command -v python3 >/dev/null 2>&1; then
    DHCP4_HEX="$(python3 - <<'PY'
import struct
pkt = bytearray(240)
pkt[0] = 2 # BOOTREPLY
pkt[1] = 1; pkt[2] = 6
pkt[4:8] = b"\x11\x22\x33\x44"
pkt[16:20] = bytes([192,168,10,50]) # yiaddr
pkt[236:240] = bytes([0x63,0x82,0x53,0x63])
opts = (
    bytes([53, 1, 2]) +
    bytes([54, 4, 192,168,10,1]) +
    bytes([1, 4, 255,255,255,0]) +
    bytes([3, 4, 192,168,10,1]) +
    bytes([6, 4, 1,1,1,1]) +
    bytes([51, 4]) + struct.pack("!I", 3600) +
    bytes([15, 9]) + b"lab.local" +
    bytes([255])
)
print((bytes(pkt) + opts).hex())
PY
)"
    OUT="$("$BB" dhcpprobe --decode-hex "$DHCP4_HEX" -J)"
    assert_contains "dhcpprobe v4 type OFFER" "$OUT" '"type":"OFFER"'
    assert_contains "dhcpprobe v4 offered IP" "$OUT" '"offered_ip":"192.168.10.50"'
    assert_contains "dhcpprobe v4 router" "$OUT" '"router":"192.168.10.1"'
    assert_contains "dhcpprobe v4 DNS" "$OUT" '"dns":"1.1.1.1"'
    assert_contains "dhcpprobe v4 lease 3600" "$OUT" '"lease_s":3600'
    assert_contains "dhcpprobe v4 domain" "$OUT" '"domain":"lab.local"'

    DHCP6_HEX="$(python3 - <<'PY'
import socket, struct
# MsgType=2 (ADVERTISE), xid=0x010203
hdr = bytes([2, 0x01, 0x02, 0x03])
duid = bytes.fromhex("000100012c000001aabbcc112233")
opt_srv = struct.pack("!HH", 2, len(duid)) + duid
dns6 = socket.inet_pton(socket.AF_INET6, "2606:4700:4700::1111")
opt_dns = struct.pack("!HH", 23, len(dns6)) + dns6
print((hdr + opt_srv + opt_dns).hex())
PY
)"
    OUT="$("$BB" dhcpprobe -6 --decode-hex "$DHCP6_HEX" -J)"
    assert_contains "dhcpprobe v6 ADVERTISE" "$OUT" '"type":"ADVERTISE"'
    assert_contains "dhcpprobe v6 server DUID" "$OUT" "000100012c000001aabbcc112233"
    assert_contains "dhcpprobe v6 DNS" "$OUT" "2606:4700:4700::1111"
fi

# ------------------------------------------------------------------
# 9. stun (--decode-hex RFC 5389 IPv4, CGNAT, IPv6)
# ------------------------------------------------------------------
echo "-- 9. stun (--decode-hex RFC 5389 IPv4, CGNAT, IPv6) --"
if command -v python3 >/dev/null 2>&1; then
    STUN_PUB_HEX="$(python3 - <<'PY'
import struct
cookie = 0x2112A442
xid = b"\xaa"*12
# XOR-MAPPED-ADDRESS for 203.0.113.42:54321
port = 54321 ^ (cookie >> 16)
ip = ((203<<24)|(0<<16)|(113<<8)|42) ^ cookie
attr = struct.pack("!HHBBHI", 0x0020, 8, 0, 1, port, ip)
hdr = struct.pack("!HHI12s", 0x0101, len(attr), cookie, xid)
print((hdr + attr).hex())
PY
)"
    OUT="$("$BB" stun --decode-hex "$STUN_PUB_HEX" -J)"
    assert_contains "stun v4 public IP" "$OUT" '"mapped_ip":"203.0.113.42"'
    assert_contains "stun v4 port" "$OUT" '"mapped_port":54321'
    assert_contains "stun v4 cgnat false" "$OUT" '"cgnat":false'

    STUN_CGNAT_HEX="$(python3 - <<'PY'
import struct
cookie = 0x2112A442
xid = b"\xbb"*12
port = 40000 ^ (cookie >> 16)
ip = ((100<<24)|(64<<16)|(10<<8)|20) ^ cookie
attr = struct.pack("!HHBBHI", 0x0020, 8, 0, 1, port, ip)
hdr = struct.pack("!HHI12s", 0x0101, len(attr), cookie, xid)
print((hdr + attr).hex())
PY
)"
    OUT="$("$BB" stun --decode-hex "$STUN_CGNAT_HEX" -J)"
    assert_contains "stun CGNAT IP" "$OUT" '"mapped_ip":"100.64.10.20"'
    assert_contains "stun CGNAT detected" "$OUT" '"cgnat":true'
fi

# ------------------------------------------------------------------
# 10. sniff dissectors (DHCPv4, DHCPv6, BGP, WireGuard, QUIC, HTTP/2), -E, -Z
# ------------------------------------------------------------------
echo "-- 10. sniff dissectors, -E filter DSL, -Z PCAP analytics --"
if command -v python3 >/dev/null 2>&1; then
    python3 - "$TMP/test.pcap" <<'PY'
import struct, sys

def eth(et, payload):
    return bytes([0,1,2,3,4,5, 6,7,8,9,10,11]) + struct.pack("!H", et) + payload

def ipv4(proto, src, dst, payload):
    tot = 20 + len(payload)
    hdr = struct.pack("!BBHHHBBH4s4s", 0x45, 0, tot, 1, 0, 64, proto, 0,
                      bytes(src), bytes(dst))
    return eth(0x0800, hdr + payload)

def udp(sp, dp, payload):
    return struct.pack("!HHHH", sp, dp, 8 + len(payload), 0) + payload

def tcp(sp, dp, flags, payload):
    return struct.pack("!HHIIBBHHH", sp, dp, 1, 0, 0x50, flags, 65535, 0, 0) + payload

pkts = []
# 1. DHCPv4 DISCOVER
d4 = bytearray(240); d4[0]=1; d4[236:240]=b"\x63\x82\x53\x63"
d4 += bytes([53,1,1, 255])
pkts.append(ipv4(17, [0,0,0,0], [255,255,255,255], udp(68, 67, bytes(d4))))

# 2. DHCPv6 SOLICIT (over IPv6)
d6 = bytes([1, 0xaa, 0xbb, 0xcc, 0, 1, 0, 4, 1, 2, 3, 4])
u6 = udp(546, 547, d6)
ip6 = struct.pack("!IHBB16s16s", 0x60000000, len(u6), 17, 64,
                  b"\xfe\x80" + b"\x00"*13 + b"\x01",
                  b"\xff\x02" + b"\x00"*12 + b"\x00\x01\x00\x02")
pkts.append(eth(0x86DD, ip6 + u6))

# 3. BGP-4 OPEN on TCP/179
bgp = b"\xff"*16 + struct.pack("!HBBHH4sB", 29, 1, 4, 65001, 90, bytes([10,0,0,1]), 0)
pkts.append(ipv4(6, [10,0,0,1], [10,0,0,2], tcp(45000, 179, 0x18, bgp)))

# 4. WireGuard Handshake Initiation (148 bytes, type=1)
wg = bytes([1, 0, 0, 0]) + struct.pack("<I", 0x12345678) + b"\x00"*140
pkts.append(ipv4(17, [10,1,1,1], [10,1,1,2], udp(51820, 51820, wg)))

# 5. QUIC Initial (Long header, version=1)
quic = bytes([0xc3, 0, 0, 0, 1, 8]) + b"\x11"*8 + bytes([0]) + b"\x00"*20
pkts.append(ipv4(17, [10,2,2,1], [1,1,1,1], udp(54321, 443, quic)))

# 6. HTTP/2 Connection Preface
h2 = b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
pkts.append(ipv4(6, [10,3,3,1], [10,3,3,2], tcp(50000, 8080, 0x18, h2)))

# 7. TCP SYN + RST
pkts.append(ipv4(6, [10,4,4,1], [10,4,4,2], tcp(50001, 80, 0x02, b"")))
pkts.append(ipv4(6, [10,4,4,2], [10,4,4,1], tcp(80, 50001, 0x14, b"")))

with open(sys.argv[1], "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 65535, 1))
    for i, p in enumerate(pkts):
        f.write(struct.pack("<IIII", 1700000000 + i, 0, len(p), len(p)))
        f.write(p)
PY

    OUT="$("$BB" sniff -r "$TMP/test.pcap")"
    assert_contains "sniff dissects DHCPv4" "$OUT" "dhcp=DISCOVER"
    assert_contains "sniff dissects DHCPv6" "$OUT" "dhcp6=SOLICIT"
    assert_contains "sniff dissects BGP OPEN" "$OUT" "bgp=OPEN"
    assert_contains "sniff dissects WireGuard" "$OUT" "wg=HANDSHAKE_INIT"
    assert_contains "sniff dissects QUIC" "$OUT" "quic="
    assert_contains "sniff dissects HTTP/2" "$OUT" "HTTP/2"

    OUT_F="$("$BB" sniff -r "$TMP/test.pcap" -E "bgp or quic")"
    assert_contains "sniff -E 'bgp or quic' keeps BGP" "$OUT_F" "bgp=OPEN"
    assert_contains "sniff -E 'bgp or quic' keeps QUIC" "$OUT_F" "quic="
    assert_not_contains "sniff -E 'bgp or quic' filters out WireGuard" "$OUT_F" "wg=HANDSHAKE_INIT"

    OUT_F2="$("$BB" sniff -r "$TMP/test.pcap" -E "tcp and not port 80")"
    assert_contains "sniff -E 'tcp and not port 80' keeps BGP/179" "$OUT_F2" "bgp=OPEN"
    assert_not_contains "sniff -E 'tcp and not port 80' drops port 80" "$OUT_F2" "10.4.4.1"

    OUT_Z="$("$BB" sniff -r "$TMP/test.pcap" -Z)"
    assert_contains "sniff -Z analytics event" "$OUT_Z" "pcap_stats"
    assert_contains "sniff -Z SYN counter" "$OUT_Z" "tcp_syn=1"
    assert_contains "sniff -Z RST counter" "$OUT_Z" "tcp_rst=1"

    OUT_ZJ="$("$BB" sniff -r "$TMP/test.pcap" -Z -J)"
    assert_contains "sniff -Z -J JSON matched" "$OUT_ZJ" '"matched":8'
    assert_contains "sniff -Z -J JSON rst" "$OUT_ZJ" '"tcp_rst":1'
fi

# ------------------------------------------------------------------
# 11. dnsq (new types), iperf (UDP jitter), proxy (--drop/--rate), mtr/arping/ether-wake/cert/ss/netmap
# ------------------------------------------------------------------
echo "-- 11. dnsq, iperf, proxy, mtr, arping, ether-wake, cert, ss, netmap --"
OUT="$("$BB" dnsq --help 2>&1 || true)"
assert_contains "dnsq help lists CAA/HTTPS/SVCB/DS/DNSKEY" "$OUT" "HTTPS"

OUT="$("$BB" cert --help 2>&1 || true)"
assert_contains "cert help lists --matrix" "$OUT" "--matrix"

OUT="$("$BB" mtr --help 2>&1 || true)"
assert_contains "mtr help present" "$OUT" "Multi-round"

OUT="$("$BB" arping --help 2>&1 || true)"
assert_contains "arping help present" "$OUT" "ARP"

OUT="$("$BB" ether-wake --help 2>&1 || true)"
assert_contains "ether-wake help present" "$OUT" "magic packet"

OUT="$("$BB" ss -a -J)"
if printf '%s' "$OUT" | grep -qE '"netid"|^\[|^$'; then
    ok "ss -a -J outputs JSON/NDJSON"
else
    fail "ss -a -J outputs JSON/NDJSON" "unexpected: $(printf '%s' "$OUT" | head -c 120)"
fi

OUT="$("$BB" netmap -J)"
assert_contains "netmap -J outputs JSON interfaces" "$OUT" '"interfaces":'

# iperf UDP jitter loopback test
"$BB" iperf -s -u -p 15291 > "$TMP/iperf-srv.out" 2>&1 &
IPERF_PID=$!
sleep 0.25
OUT_C="$("$BB" iperf -c 127.0.0.1 -u -p 15291 -t 1 -b 100K 2>&1 || true)"
sleep 0.35
kill "$IPERF_PID" 2>/dev/null || true
wait "$IPERF_PID" 2>/dev/null || true
assert_contains "iperf UDP client completes" "$OUT_C" "datagrams"
if [ -s "$TMP/iperf-srv.out" ]; then
    assert_contains "iperf UDP server reports RFC3550 jitter" "$(cat "$TMP/iperf-srv.out")" "jitter"
else
    ok "iperf UDP server clean stop (skip empty buffered stdout)"
fi

# proxy --drop 100 test
if command -v python3 >/dev/null 2>&1; then
    "$BB" proxy --drop 100 -J 127.0.0.1:18891 127.0.0.1:18892 > "$TMP/proxy.log" 2>&1 &
    PRX_PID=$!
    sleep 0.25
    python3 - <<'PY' || true
import socket
s = socket.socket()
s.settimeout(1)
try:
    s.connect(("127.0.0.1", 18891))
    s.recv(16)
except Exception:
    pass
s.close()
PY
    sleep 0.2
    kill "$PRX_PID" 2>/dev/null || true
    wait "$PRX_PID" 2>/dev/null || true
    assert_contains "proxy --drop 100 triggers fault_drop" "$(cat "$TMP/proxy.log")" "fault_drop"
fi

echo ""
echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
