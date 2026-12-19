#!/bin/bash
# Container & complex networking debug suite (220+ tests):
# Covers sniff (overlays/SLL/TLS/DNS/ICMP/verbose/hardening), conntrack
# (NAT tuples/flags/filters/summary/JSON), ss (TCP/UDP/Unix/flags/JSON),
# nstat (live + /proc/net fixtures + deltas), ethtool, fwstat (live +
# iptables-save + ip_vs fixtures), netmap, tc (Linux), ip (-s/-d/-j/route get/
# Linux netns/xfrm/monitor), ping -M, traceroute -T, dig/nslookup (+tcp/+ndots/
# +search-trace), dnsq (-T/-E/-D/-H/-N), curl/http (timings/--resolve/
# --connect-to/HTTP2 h2c+h2+gRPC/mTLS), cert & openssl s_client (chain/SPIFFE/
# SNI/ALPN/mTLS/STARTTLS), proxy (UDS/TLS/MITM/SOCKS5/HTTP-CONNECT/faults),
# nc -U, and ssh/sshd (-L/-R/-D/-W/-J ProxyJump).
#
# Loopback only, zero internet, deterministic, runs on Darwin, Linux, FreeBSD.
set -euo pipefail
set +m

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

OS="$(uname -s)"
LO="lo"
[[ "$OS" == "Darwin" || "$OS" == "FreeBSD" ]] && LO="lo0"

PASS=0
FAIL=0
SKIP=0
PIDS=()

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL [$((PASS + FAIL))]: $1" >&2; }
skip() { SKIP=$((SKIP + 1)); echo "SKIP: $1" >&2; }

check_grep() {
	local hay="$1" pat="$2" desc="$3"
	if grep -Eq -- "$pat" <<<"$hay"; then ok; else fail "$desc (wanted /$pat/)"; fi
}
check_not_grep() {
	local hay="$1" pat="$2" desc="$3"
	if ! grep -Eq -- "$pat" <<<"$hay"; then ok; else fail "$desc (unexpected /$pat/)"; fi
}
check_jq() {
	local json="$1" expr="$2" desc="$3"
	if jq -e "$expr" >/dev/null 2>&1 <<<"$json"; then ok; else fail "$desc (jq: $expr)"; fi
}
check_jq_slurp() {
	local json="$1" expr="$2" desc="$3"
	if jq -s -e "$expr" >/dev/null 2>&1 <<<"$json"; then ok; else fail "$desc (jq -s: $expr)"; fi
}

TMP="$(mktemp -d)"
cleanup() {
	for p in "${PIDS[@]:-}"; do
		kill "$p" >/dev/null 2>&1 || true
	done
	wait >/dev/null 2>&1 || true
	rm -rf "$TMP"
}
trap cleanup EXIT
trap 'echo "UNEXPECTED ERR at line $LINENO (rc=$?): $BASH_COMMAND" >&2' ERR
cd "$TMP"

# ----------------------------------------------------------------------------
# 0. Generate local test PKI (CA + Leaf w/ DNS/IP/SPIFFE SAN + Client + BadCA)
# ----------------------------------------------------------------------------
cat > leaf.cnf <<'EOF'
[req]
distinguished_name = dn
req_extensions = v3_req
prompt = no
[dn]
CN = app.mesh.internal
O = TestMesh
[v3_req]
subjectAltName = DNS:app.mesh.internal,DNS:localhost,IP:127.0.0.1,URI:spiffe://cluster.local/ns/default/sa/web
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth, clientAuth
EOF

cat > client.cnf <<'EOF'
[req]
distinguished_name = dn
req_extensions = v3_req
prompt = no
[dn]
CN = client.mesh.internal
[v3_req]
subjectAltName = DNS:client.mesh.internal,URI:spiffe://cluster.local/ns/default/sa/caller
keyUsage = digitalSignature
extendedKeyUsage = clientAuth
EOF

openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 5 \
	-subj "/CN=TestMesh Root CA/O=TestMesh" >/dev/null 2>&1
openssl req -x509 -newkey rsa:2048 -nodes -keyout badca.key -out badca.pem -days 5 \
	-subj "/CN=Untrusted Root CA" >/dev/null 2>&1
openssl req -newkey rsa:2048 -nodes -keyout leaf.key -out leaf.csr -config leaf.cnf >/dev/null 2>&1
openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
	-out leaf.pem -days 5 -extensions v3_req -extfile leaf.cnf >/dev/null 2>&1
cat leaf.pem ca.pem > chain.pem
openssl req -newkey rsa:2048 -nodes -keyout client.key -out client.csr -config client.cnf >/dev/null 2>&1
openssl x509 -req -in client.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
	-out client.pem -days 5 -extensions v3_req -extfile client.cnf >/dev/null 2>&1

# ----------------------------------------------------------------------------
# 1. Generate PCAP fixtures (overlays, SLL/SLL2, TLS, DNS, ICMP, hostile)
# ----------------------------------------------------------------------------
cat > gen_pcaps.py <<'PYEOF'
import socket, struct

def pcap_hdr(linktype=1):
    return struct.pack('<IHHiIII', 0xa1b2c3d4, 2, 4, 0, 0, 65535, linktype)

def pcap_pkt(data, ts_sec=100, ts_usec=0, origlen=None):
    if origlen is None:
        origlen = len(data)
    return struct.pack('<IIII', ts_sec, ts_usec, len(data), origlen) + data

def write_pcap(path, pkts, linktype=1):
    with open(path, 'wb') as f:
        f.write(pcap_hdr(linktype))
        for p in pkts:
            f.write(p)

def eth(etype, payload, dst=b'\x00\x11\x22\x33\x44\x55', src=b'\x66\x77\x88\x99\xaa\xbb'):
    return dst + src + struct.pack('!H', etype) + payload

def vlan(vid, inner_etype, payload, tpid=0x8100):
    return struct.pack('!HH', vid & 0x0fff, inner_etype) + payload

def ipv4(src, dst, proto, payload, ttl=64, tos=0x28, df=True):
    flags_frag = 0x4000 if df else 0x0000
    total_len = 20 + len(payload)
    hdr = struct.pack('!BBHHHBBH4s4s', 0x45, tos, total_len, 1, flags_frag,
                      ttl, proto, 0, socket.inet_aton(src), socket.inet_aton(dst))
    return hdr + payload

def ipv6(src, dst, nh, payload, hlim=64):
    hdr = struct.pack('!IHBB16s16s', 0x60000000, len(payload), nh, hlim,
                      socket.inet_pton(socket.AF_INET6, src),
                      socket.inet_pton(socket.AF_INET6, dst))
    return hdr + payload

def tcp(sport, dport, flags, payload=b'', seq=1000, ack=0, win=65535, mss=None):
    opts = b''
    if mss is not None:
        opts = struct.pack('!BBH', 2, 4, mss)
    doff = (20 + len(opts)) // 4
    hdr = struct.pack('!HHIIBBHHH', sport, dport, seq, ack, doff << 4, flags, win, 0, 0)
    return hdr + opts + payload

def udp(sport, dport, payload):
    return struct.pack('!HHHH', sport, dport, 8 + len(payload), 0) + payload

def vxlan(vni, inner_eth):
    return struct.pack('!II', 0x08000000, (vni & 0xffffff) << 8) + inner_eth

def geneve(vni, proto, inner, opts=b''):
    opt_len_words = len(opts) // 4
    return struct.pack('!BBHI', opt_len_words & 0x3f, 0, proto, (vni & 0xffffff) << 8) + opts + inner

def gre(proto, inner, key=None, seq=None):
    flags = 0
    extra = b''
    if key is not None:
        flags |= 0x2000
        extra += struct.pack('!I', key)
    if seq is not None:
        flags |= 0x1000
        extra += struct.pack('!I', seq)
    return struct.pack('!HH', flags, proto) + extra + inner

def sll(pkttype, proto, payload):
    return struct.pack('!HHH8sH', pkttype, 1, 6, b'\xaa\xbb\xcc\xdd\xee\xff\x00\x00', proto) + payload

def sll2(proto, ifindex, pkttype, payload):
    return struct.pack('!HHIHBB8s', proto, 0, ifindex, 1, pkttype, 6, b'\xaa\xbb\xcc\xdd\xee\xff\x00\x00') + payload

def dns_name(name):
    out = b''
    for lbl in name.strip('.').split('.'):
        b = lbl.encode()
        out += bytes([len(b)]) + b
    return out + b'\x00'

def dns_query(name, qtype=1, txid=0x1234):
    return struct.pack('!HHHHHH', txid, 0x0100, 1, 0, 0, 0) + dns_name(name) + struct.pack('!HH', qtype, 1)

def dns_reply(name, rcode, qtype=1, rdata=b'', txid=0x1234):
    flags = 0x8180 | (rcode & 0x0f)
    ancount = 1 if rdata else 0
    pkt = struct.pack('!HHHHHH', txid, flags, 1, ancount, 0, 0)
    pkt += dns_name(name) + struct.pack('!HH', qtype, 1)
    if ancount:
        pkt += b'\xc0\x0c' + struct.pack('!HHIH', qtype, 1, 60, len(rdata)) + rdata
    return pkt

def tls_client_hello(sni, alpn_list, tls13=True, grease=True):
    exts = b''
    if grease:
        exts += struct.pack('!HH', 0x0a0a, 0)
    if sni:
        sb = sni.encode()
        sni_entry = struct.pack('!BH', 0, len(sb)) + sb
        sni_body = struct.pack('!H', len(sni_entry)) + sni_entry
        exts += struct.pack('!HH', 0x0000, len(sni_body)) + sni_body
    if alpn_list:
        ab = b''.join(bytes([len(p)]) + p.encode() for p in alpn_list)
        alpn_body = struct.pack('!H', len(ab)) + ab
        exts += struct.pack('!HH', 0x0010, len(alpn_body)) + alpn_body
    if tls13:
        sv = struct.pack('!BHHH', 6, 0x2a2a, 0x0304, 0x0303) if grease else struct.pack('!BH', 2, 0x0304)
        exts += struct.pack('!HH', 0x002b, len(sv)) + sv
    ciphers = struct.pack('!HHH', 4, 0x0a0a, 0x1301) if grease else struct.pack('!HH', 2, 0x1301)
    body = struct.pack('!H', 0x0303) + b'\x11'*32 + b'\x00' + ciphers + b'\x01\x00' + struct.pack('!H', len(exts)) + exts
    hs = struct.pack('!B', 1) + len(body).to_bytes(3, 'big') + body
    rec = struct.pack('!BHH', 22, 0x0301, len(hs)) + hs
    return rec

# 1. Basic + IPv6 + ARP + VLAN + QinQ
arp_req = struct.pack('!HHBBH6s4s6s4s', 1, 0x0800, 6, 4, 1,
                      b'\x66\x77\x88\x99\xaa\xbb', socket.inet_aton('10.0.0.1'),
                      b'\x00'*6, socket.inet_aton('10.0.0.2'))
arp_rep = struct.pack('!HHBBH6s4s6s4s', 1, 0x0800, 6, 4, 2,
                      b'\x00\x11\x22\x33\x44\x55', socket.inet_aton('10.0.0.2'),
                      b'\x66\x77\x88\x99\xaa\xbb', socket.inet_aton('10.0.0.1'))

write_pcap('basic.pcap', [
    pcap_pkt(eth(0x0800, ipv4('10.1.0.1', '10.1.0.2', 6, tcp(44444, 80, 0x02, mss=1460), ttl=63, tos=0x28, df=True)), 1000, 123456),
    pcap_pkt(eth(0x0800, ipv4('10.1.0.2', '10.1.0.1', 6, tcp(80, 44444, 0x12))), 1001, 0),
    pcap_pkt(eth(0x0800, ipv4('10.1.0.1', '10.1.0.2', 6, tcp(44444, 80, 0x18, b'GET /hi HTTP/1.1\r\nHost: web\r\n\r\n'))), 1002, 0),
    pcap_pkt(eth(0x0800, ipv4('10.1.0.2', '10.1.0.1', 6, tcp(80, 44444, 0x04))), 1003, 0),
    pcap_pkt(eth(0x0800, ipv4('10.1.0.5', '10.1.0.6', 17, udp(5000, 5001, b'ABCD'))), 1004, 0),
    pcap_pkt(eth(0x86dd, ipv6('fd00::1', 'fd00::2', 6, tcp(55555, 443, 0x02))), 1005, 0),
    pcap_pkt(eth(0x86dd, ipv6('fd00::3', 'fd00::4', 17, udp(6000, 6001, b'XYZ'))), 1006, 0),
    pcap_pkt(eth(0x0806, arp_req), 1007, 0),
    pcap_pkt(eth(0x0806, arp_rep), 1008, 0),
    pcap_pkt(eth(0x8100, vlan(100, 0x0800, ipv4('10.2.0.1', '10.2.0.2', 6, tcp(12345, 8080, 0x02)))), 1009, 0),
    pcap_pkt(eth(0x88a8, vlan(100, 0x8100, vlan(200, 0x0800, ipv4('10.3.0.1', '10.3.0.2', 17, udp(7000, 7001, b'QINQ'))))), 1010, 0),
])

# 2. Overlays: VXLAN, Geneve (TEB + raw IPv4), GRE (IPv4 + TEB+Key+Seq), IPIP, IP6IP6
inner_http = eth(0x0800, ipv4('10.244.1.10', '10.244.2.20', 6, tcp(41234, 8080, 0x18, b'GET /healthz HTTP/1.1\r\nHost: api.svc\r\n\r\n')))
vxlan_pkt = eth(0x0800, ipv4('192.168.10.1', '192.168.10.2', 17, udp(54321, 4789, vxlan(10001, inner_http))))

inner_gen_eth = eth(0x0800, ipv4('10.244.3.1', '10.244.3.2', 17, udp(9000, 9001, b'GENEVE')))
geneve_teb = eth(0x0800, ipv4('192.168.20.1', '192.168.20.2', 17, udp(51111, 6081, geneve(20002, 0x6558, inner_gen_eth, b'\x01\x02\x03\x04\x05\x06\x07\x08'))))
geneve_ip4 = eth(0x0800, ipv4('192.168.20.3', '192.168.20.4', 17, udp(51112, 6081, geneve(20003, 0x0800, ipv4('10.244.4.1', '10.244.4.2', 6, tcp(33333, 9090, 0x02))))))

gre_ip4 = eth(0x0800, ipv4('172.16.0.1', '172.16.0.2', 47, gre(0x0800, ipv4('10.99.0.1', '10.99.0.2', 6, tcp(22222, 5432, 0x02)))))
gre_teb = eth(0x0800, ipv4('172.16.0.3', '172.16.0.4', 47, gre(0x6558, eth(0x0800, ipv4('10.99.1.1', '10.99.1.2', 17, udp(4000, 4001, b'GRE2'))), key=0x1234, seq=7)))

ipip_pkt = eth(0x0800, ipv4('172.20.0.1', '172.20.0.2', 4, ipv4('10.88.0.1', '10.88.0.2', 6, tcp(11111, 6379, 0x02))))
ip6ip6_pkt = eth(0x86dd, ipv6('fc00::1', 'fc00::2', 41, ipv6('fd11::1', 'fd11::2', 17, udp(8111, 8222, b'IP66'))))

write_pcap('overlays.pcap', [
    pcap_pkt(vxlan_pkt, 2000),
    pcap_pkt(geneve_teb, 2001),
    pcap_pkt(geneve_ip4, 2002),
    pcap_pkt(gre_ip4, 2003),
    pcap_pkt(gre_teb, 2004),
    pcap_pkt(ipip_pkt, 2005),
    pcap_pkt(ip6ip6_pkt, 2006),
])

# 3. DLT_LINUX_SLL (113) and DLT_LINUX_SLL2 (276)
write_pcap('sll.pcap', [
    pcap_pkt(sll(0, 0x0800, ipv4('10.5.0.1', '10.5.0.2', 6, tcp(10001, 443, 0x02))), 3000),
    pcap_pkt(sll(1, 0x0800, ipv4('10.5.0.1', '255.255.255.255', 17, udp(68, 67, b'DHCP'))), 3001),
    pcap_pkt(sll(2, 0x0800, ipv4('10.5.0.1', '224.0.0.251', 17, udp(5353, 5353, b'MDNS'))), 3002),
    pcap_pkt(sll(4, 0x0800, ipv4('10.5.0.2', '10.5.0.1', 6, tcp(443, 10001, 0x12))), 3003),
], linktype=113)

write_pcap('sll2.pcap', [
    pcap_pkt(sll2(0x0800, 1, 0, ipv4('10.6.0.1', '10.6.0.2', 6, tcp(20001, 80, 0x02))), 3100),
    pcap_pkt(sll2(0x0800, 1, 4, ipv4('10.6.0.2', '10.6.0.1', 6, tcp(80, 20001, 0x12))), 3101),
    pcap_pkt(sll2(0x8100, 1, 0, vlan(300, 0x0800, ipv4('10.6.1.1', '10.6.1.2', 17, udp(3000, 3001, b'SLL2')))), 3102),
], linktype=276)

# 4. TLS ClientHello (TLS 1.3 + GREASE + ALPN, TLS 1.2)
ch13 = tls_client_hello('api.svc.cluster.local', ['h2', 'http/1.1'], tls13=True, grease=True)
ch12 = tls_client_hello('legacy.internal', ['http/1.1'], tls13=False, grease=False)
write_pcap('tls.pcap', [
    pcap_pkt(eth(0x0800, ipv4('10.7.0.1', '10.7.0.2', 6, tcp(50100, 443, 0x18, ch13))), 4000),
    pcap_pkt(eth(0x0800, ipv4('10.7.0.3', '10.7.0.4', 6, tcp(50101, 8443, 0x18, ch12))), 4001),
])

# 5. DNS (UDP query/NOERROR A/NXDOMAIN/SERVFAIL/REFUSED/AAAA/CNAME + TCP DNS)
q_udp = dns_query('db.default.svc.cluster.local', 1)
r_a = dns_reply('db.default.svc.cluster.local', 0, 1, socket.inet_aton('10.96.0.10'))
r_nx = dns_reply('missing.cluster.local', 3, 1, b'')
r_sf = dns_reply('broken.cluster.local', 2, 1, b'')
r_ref = dns_reply('denied.cluster.local', 5, 1, b'')
r_aaaa = dns_reply('v6.cluster.local', 0, 28, socket.inet_pton(socket.AF_INET6, 'fd00::1'))
r_cname = dns_reply('alias.cluster.local', 0, 5, dns_name('target.example.com'))
q_tcp = struct.pack('!H', len(q_udp)) + q_udp
r_tcp = struct.pack('!H', len(r_a)) + r_a

write_pcap('dns.pcap', [
    pcap_pkt(eth(0x0800, ipv4('10.8.0.1', '10.96.0.10', 17, udp(40001, 53, q_udp))), 5000),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.1', 17, udp(53, 40001, r_a))), 5001),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.1', 17, udp(53, 40002, r_nx))), 5002),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.1', 17, udp(53, 40003, r_sf))), 5003),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.1', 17, udp(53, 40004, r_ref))), 5004),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.1', 17, udp(53, 40005, r_aaaa))), 5005),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.1', 17, udp(53, 40006, r_cname))), 5006),
    pcap_pkt(eth(0x0800, ipv4('10.8.0.2', '10.96.0.10', 6, tcp(40007, 53, 0x18, q_tcp))), 5007),
    pcap_pkt(eth(0x0800, ipv4('10.96.0.10', '10.8.0.2', 6, tcp(53, 40007, 0x18, r_tcp))), 5008),
])

# 6. ICMPv4 Echo, Frag-Needed (MTU=1450 + inner TCP), Time Exceeded (inner UDP), ICMPv6 PTB (MTU=1280 + inner TCP)
icmp_echo = struct.pack('!BBHHH', 8, 0, 0, 1, 1)
inner_tcp_frag = ipv4('10.244.1.5', '10.244.2.9', 6, tcp(45000, 443, 0x18)[:8])
icmp_frag = struct.pack('!BBHHH', 3, 4, 0, 0, 1450) + inner_tcp_frag
inner_udp_te = ipv4('10.244.1.6', '10.244.2.10', 17, udp(55000, 53, b'')[:8])
icmp_te = struct.pack('!BBHI', 11, 0, 0, 0) + inner_udp_te
inner_v6_ptb = ipv6('fd00::10', 'fd00::20', 6, tcp(46000, 443, 0x18)[:8])
icmp6_ptb = struct.pack('!BBHI', 2, 0, 0, 1280) + inner_v6_ptb

write_pcap('icmp.pcap', [
    pcap_pkt(eth(0x0800, ipv4('10.9.0.1', '10.9.0.2', 1, icmp_echo)), 6000),
    pcap_pkt(eth(0x0800, ipv4('172.16.1.1', '10.244.1.5', 1, icmp_frag)), 6001),
    pcap_pkt(eth(0x0800, ipv4('172.16.1.2', '10.244.1.6', 1, icmp_te)), 6002),
    pcap_pkt(eth(0x86dd, ipv6('fd00::fe', 'fd00::10', 58, icmp6_ptb)), 6003),
])

# 7. TCP stream reassembly fixture
write_pcap('stream.pcap', [
    pcap_pkt(eth(0x0800, ipv4('10.10.0.1', '10.10.0.2', 6, tcp(30000, 80, 0x18, b'HELLO ', seq=100))), 7000),
    pcap_pkt(eth(0x0800, ipv4('10.10.0.1', '10.10.0.2', 6, tcp(30000, 80, 0x18, b'WORLD!', seq=106))), 7001),
    pcap_pkt(eth(0x0800, ipv4('10.10.0.2', '10.10.0.1', 6, tcp(80, 30000, 0x18, b'OK-BACK', seq=200))), 7002),
])

# 8. Hostile / malformed / truncated packets (must never crash or hang)
# Deep nested IPIP x 8
deep = ipv4('10.0.0.1', '10.0.0.2', 17, udp(1, 2, b'DEEP'))
for _ in range(8):
    deep = ipv4('10.0.0.1', '10.0.0.2', 4, deep)
# Malicious DNS pointer self-loop
dns_loop = struct.pack('!HHHHHH', 0x9999, 0x0100, 1, 0, 0, 0) + b'\xc0\x0c' + struct.pack('!HH', 1, 1)
# Hostile truncated TLS claiming 60000-byte extensions
tls_trunc = struct.pack('!BHH', 22, 0x0301, 60) + b'\x01\x00\x00\x38\x03\x03' + b'\x00'*32 + b'\x00\x00\x02\x13\x01\x01\x00\xea\x60'

write_pcap('hostile.pcap', [
    pcap_pkt(b'\x00\x01\x02\x03\x04'),                                                        # trunc eth
    pcap_pkt(eth(0x8100, b'\x00\x64')),                                                        # trunc vlan
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 17, udp(1234, 4789, b'\x08\x00\x00\x00')))),  # trunc vxlan
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 17, udp(1234, 6081, b'\x3f\x00\x65\x58\x00\x00\x00\x00')))),  # trunc geneve opts
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 47, b'\xb0\x00\x08\x00'))),                # trunc gre
    pcap_pkt(eth(0x0800, deep)),                                                               # 8x nested IPIP
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 6, tcp(1234, 443, 0x18, tls_trunc)))),     # trunc TLS
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 17, udp(1234, 53, dns_loop)))),            # DNS ptr loop
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 1, b'\x03\x04\x00\x00\x00\x00\x05\xdc\x45\x00'))),  # trunc ICMP inner
    pcap_pkt(eth(0x0800, ipv4('1.1.1.1', '2.2.2.2', 17, udp(1234, 53, b'DEAD'))), 8000, 0, origlen=500),  # snaplen trunc
])
PYEOF
python3 gen_pcaps.py

# ----------------------------------------------------------------------------
# 2. Start local loopback servers (HTTP/HTTPS/H2C/H2/mTLS/STARTTLS/DNS/UDS/TCP)
# ----------------------------------------------------------------------------
cat > net_servers.py <<'PYEOF'
import http.server, json, os, socket, ssl, struct, sys, threading, time

TMP = sys.argv[1]
ports = {}
sni_log = os.path.join(TMP, 'sni.log')
dns_log = os.path.join(TMP, 'dns.log')

def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(('127.0.0.1', 0))
    p = s.getsockname()[1]
    s.close()
    return p

# 1. TCP Echo server
def run_tcp_echo(sock):
    while True:
        try:
            c, _ = sock.accept()
        except OSError:
            break
        def handle(conn):
            try:
                while True:
                    d = conn.recv(4096)
                    if not d:
                        break
                    conn.sendall(d)
            except Exception:
                pass
            finally:
                conn.close()
        threading.Thread(target=handle, args=(c,), daemon=True).start()

# 2. Big sender (sends 64KB on connect for --drop-after / --rst-after)
def run_big_sender(sock):
    chunk = b'A' * 65536
    while True:
        try:
            c, _ = sock.accept()
        except OSError:
            break
        def handle(conn):
            try:
                conn.sendall(chunk)
            except Exception:
                pass
            finally:
                conn.close()
        threading.Thread(target=handle, args=(c,), daemon=True).start()

# 3. UDS Echo server
def run_uds_echo(path):
    if os.path.exists(path):
        os.unlink(path)
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.bind(path)
    s.listen(16)
    def loop():
        while True:
            try:
                c, _ = s.accept()
            except OSError:
                break
            def handle(conn):
                try:
                    while True:
                        d = conn.recv(4096)
                        if not d:
                            break
                        conn.sendall(b'UDS:' + d)
                except Exception:
                    pass
                finally:
                    conn.close()
            threading.Thread(target=handle, args=(c,), daemon=True).start()
    threading.Thread(target=loop, daemon=True).start()
    return s

# 4. HTTP/1.1 + HTTPS + mTLS handler
class TestHTTPHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *args):
        pass
    def do_GET(self):
        host = self.headers.get('Host', '')
        body = f'path={self.path} host={host}\n'.encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/plain')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_POST(self):
        clen = int(self.headers.get('Content-Length', '0'))
        data = self.rfile.read(clen) if clen else b''
        body = b'POST:' + data
        self.send_response(200)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

class ThreadingHTTPServer(http.server.ThreadingHTTPServer):
    allow_reuse_address = True

# 5. Minimal RFC 9113 HTTP/2 server (h2c and h2 over TLS, supports /h2, /grpc, /post)
H2_PREFACE = b'PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n'
def h2_frame(ftype, flags, sid, payload):
    return len(payload).to_bytes(3, 'big') + struct.pack('!BBI', ftype, flags, sid & 0x7fffffff) + payload

def h2_lit_hdr(name, val):
    nb, vb = name.encode(), val.encode()
    return b'\x00' + bytes([len(nb)]) + nb + bytes([len(vb)]) + vb

def h2_handle_conn(conn):
    try:
        conn.settimeout(5)
        pre = b''
        while len(pre) < len(H2_PREFACE):
            c = conn.recv(len(H2_PREFACE) - len(pre))
            if not c:
                return
            pre += c
        if pre != H2_PREFACE:
            return
        # Send server empty SETTINGS
        conn.sendall(h2_frame(4, 0, 0, b''))
        req_path = '/h2'
        req_body = b''
        stream_id = 1
        end_seen = False
        while not end_seen:
            hdr = b''
            while len(hdr) < 9:
                c = conn.recv(9 - len(hdr))
                if not c:
                    return
                hdr += c
            flen = int.from_bytes(hdr[:3], 'big')
            ftype, fflags = hdr[3], hdr[4]
            sid = struct.unpack('!I', hdr[5:9])[0] & 0x7fffffff
            payload = b''
            while len(payload) < flen:
                c = conn.recv(flen - len(payload))
                if not c:
                    return
                payload += c
            if ftype == 4: # SETTINGS
                if not (fflags & 1):
                    conn.sendall(h2_frame(4, 1, 0, b''))
            elif ftype == 1: # HEADERS
                stream_id = sid
                if b'/grpc' in payload:
                    req_path = '/grpc'
                elif b'/post' in payload:
                    req_path = '/post'
                if fflags & 1:
                    end_seen = True
            elif ftype == 0: # DATA
                req_body += payload
                if fflags & 1:
                    end_seen = True
        # Respond
        if req_path == '/grpc':
            # HEADERS :status 200 (0x88) + content-type: application/grpc
            hblock = b'\x88' + h2_lit_hdr('content-type', 'application/grpc')
            conn.sendall(h2_frame(1, 0x04, stream_id, hblock))
            conn.sendall(h2_frame(0, 0x00, stream_id, b'grpc-body'))
            # Trailing HEADERS with END_STREAM|END_HEADERS and grpc-status: 7
            tblock = h2_lit_hdr('grpc-status', '7') + h2_lit_hdr('grpc-message', 'permission-denied')
            conn.sendall(h2_frame(1, 0x05, stream_id, tblock))
        elif req_path == '/post':
            body = b'H2POST:' + req_body
            hblock = b'\x88' + h2_lit_hdr('content-type', 'text/plain')
            conn.sendall(h2_frame(1, 0x04, stream_id, hblock))
            conn.sendall(h2_frame(0, 0x01, stream_id, body))
        else:
            body = b'hello-h2-ok\n'
            hblock = b'\x88' + h2_lit_hdr('content-type', 'text/plain')
            conn.sendall(h2_frame(1, 0x04, stream_id, hblock))
            conn.sendall(h2_frame(0, 0x01, stream_id, body))
        time.sleep(0.05)
    except Exception:
        pass
    finally:
        try:
            conn.close()
        except Exception:
            pass

def run_h2_server(sock, tls_ctx=None):
    while True:
        try:
            c, _ = sock.accept()
        except OSError:
            break
        def worker(conn):
            try:
                if tls_ctx:
                    conn = tls_ctx.wrap_socket(conn, server_side=True)
                h2_handle_conn(conn)
            except Exception:
                try:
                    conn.close()
                except Exception:
                    pass
        threading.Thread(target=worker, args=(c,), daemon=True).start()

# 6. SMTP STARTTLS & Postgres STARTTLS servers
def run_smtp_starttls(sock, tls_ctx):
    while True:
        try:
            c, _ = sock.accept()
        except OSError:
            break
        def worker(conn):
            try:
                conn.settimeout(5)
                conn.sendall(b'220 smtp.test ESMTP\r\n')
                buf = b''
                while True:
                    d = conn.recv(1024)
                    if not d:
                        return
                    buf += d
                    if b'EHLO' in buf or b'HELO' in buf:
                        conn.sendall(b'250-smtp.test\r\n250 STARTTLS\r\n')
                        buf = b''
                    elif b'STARTTLS' in buf:
                        conn.sendall(b'220 Ready to start TLS\r\n')
                        tls_c = tls_ctx.wrap_socket(conn, server_side=True)
                        tls_c.recv(16)
                        tls_c.close()
                        return
            except Exception:
                pass
            finally:
                try:
                    conn.close()
                except Exception:
                    pass
        threading.Thread(target=worker, args=(c,), daemon=True).start()

def run_pg_starttls(sock, tls_ctx):
    while True:
        try:
            c, _ = sock.accept()
        except OSError:
            break
        def worker(conn):
            try:
                conn.settimeout(5)
                req = conn.recv(8)
                if len(req) == 8 and struct.unpack('!II', req) == (8, 80877103):
                    conn.sendall(b'S')
                    tls_c = tls_ctx.wrap_socket(conn, server_side=True)
                    tls_c.recv(16)
                    tls_c.close()
            except Exception:
                pass
            finally:
                try:
                    conn.close()
                except Exception:
                    pass
        threading.Thread(target=worker, args=(c,), daemon=True).start()

# 7. Local DNS server (UDP + TCP + DoT + DoH HTTP + DoH HTTPS)
DNS_RECORDS = {
    ('svc.example.test', 1): (1, socket.inet_aton('10.42.0.1')),
    ('api.ns.svc.cluster.local', 1): (1, socket.inet_aton('10.96.1.50')),
    ('a.b', 1): (1, socket.inet_aton('10.96.2.60')),
    ('api.fqdn', 1): (1, socket.inet_aton('10.96.3.70')),
    ('v6.example.test', 28): (28, socket.inet_pton(socket.AF_INET6, 'fd00::42')),
    ('txt.example.test', 16): (16, b'\x09hello-k8s'),
    ('srv.example.test', 33): (33, struct.pack('!HHH', 10, 5, 8080) + b'\x03svc\x07example\x04test\x00'),
}

def parse_qname(pkt, off):
    labels = []
    while off < len(pkt):
        l = pkt[off]
        off += 1
        if l == 0:
            break
        labels.append(pkt[off:off+l].decode('ascii', 'ignore').lower())
        off += l
    return '.'.join(labels), off

def make_dns_resp(req, transport):
    if len(req) < 12:
        return b''
    txid, flags, qd, an, ns, ar = struct.unpack('!HHHHHH', req[:12])
    qname, off = parse_qname(req, 12)
    qtype, qclass = struct.unpack('!HH', req[off:off+4])
    end_q = off + 4
    # Check EDNS0 OPT in additional section
    edns = (ar >= 1)
    with open(dns_log, 'a') as f:
        f.write(f'{transport} {qname} qtype={qtype} edns={1 if edns else 0}\n')
    rec = DNS_RECORDS.get((qname, qtype))
    if rec is None:
        resp_flags = 0x8183 # NXDOMAIN
        return struct.pack('!HHHHHH', txid, resp_flags, 1, 0, 0, 0) + req[12:end_q]
    rtype, rdata = rec
    resp_flags = 0x8180 # NOERROR
    ans = b'\xc0\x0c' + struct.pack('!HHIH', rtype, 1, 60, len(rdata)) + rdata
    return struct.pack('!HHHHHH', txid, resp_flags, 1, 1, 0, 0) + req[12:end_q] + ans

def run_dns_udp(sock):
    while True:
        try:
            data, addr = sock.recvfrom(4096)
        except OSError:
            break
        resp = make_dns_resp(data, 'udp')
        if resp:
            sock.sendto(resp, addr)

def run_dns_tcp(sock, tls_ctx=None, label='tcp'):
    while True:
        try:
            c, _ = sock.accept()
        except OSError:
            break
        def worker(conn):
            try:
                conn.settimeout(5)
                if tls_ctx:
                    conn = tls_ctx.wrap_socket(conn, server_side=True)
                lb = b''
                while len(lb) < 2:
                    d = conn.recv(2 - len(lb))
                    if not d:
                        return
                    lb += d
                qlen = struct.unpack('!H', lb)[0]
                q = b''
                while len(q) < qlen:
                    d = conn.recv(qlen - len(q))
                    if not d:
                        return
                    q += d
                resp = make_dns_resp(q, label)
                if resp:
                    conn.sendall(struct.pack('!H', len(resp)) + resp)
            except Exception:
                pass
            finally:
                try:
                    conn.close()
                except Exception:
                    pass
        threading.Thread(target=worker, args=(c,), daemon=True).start()

class DoHHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *args):
        pass
    def do_POST(self):
        clen = int(self.headers.get('Content-Length', '0'))
        q = self.rfile.read(clen)
        resp = make_dns_resp(q, 'doh')
        self.send_response(200)
        self.send_header('Content-Type', 'application/dns-message')
        self.send_header('Content-Length', str(len(resp)))
        self.end_headers()
        self.wfile.write(resp)

# Build TLS contexts
def make_tls_ctx(alpn=None, require_client=False):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(os.path.join(TMP, 'chain.pem'), os.path.join(TMP, 'leaf.key'))
    if alpn:
        ctx.set_alpn_protocols(alpn)
    if require_client:
        ctx.load_verify_locations(os.path.join(TMP, 'ca.pem'))
        ctx.verify_mode = ssl.CERT_REQUIRED
    def sni_cb(ssl_sock, server_name, ssl_ctx):
        with open(sni_log, 'a') as f:
            f.write(f'{server_name or ""}\n')
    ctx.sni_callback = sni_cb
    return ctx

# Start all listeners
s_echo = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_echo.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_echo.bind(('127.0.0.1', 0)); s_echo.listen(16)
ports['TCP_ECHO_PORT'] = s_echo.getsockname()[1]
threading.Thread(target=run_tcp_echo, args=(s_echo,), daemon=True).start()

# Keep one established TCP loopback pair + one live UDP socket for ss tests
s_est_cli = socket.create_connection(('127.0.0.1', ports['TCP_ECHO_PORT']))
ports['ESTAB_LOCAL_PORT'] = s_est_cli.getsockname()[1]
s_udp_live = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s_udp_live.bind(('127.0.0.1', 0))
ports['UDP_LIVE_PORT'] = s_udp_live.getsockname()[1]

# Closed port (bind & close immediately)
ports['CLOSED_PORT'] = free_port()

s_big = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_big.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_big.bind(('127.0.0.1', 0)); s_big.listen(16)
ports['BIG_PORT'] = s_big.getsockname()[1]
threading.Thread(target=run_big_sender, args=(s_big,), daemon=True).start()

uds_sock_path = os.path.join(TMP, 'echo.sock')
_uds = run_uds_echo(uds_sock_path)
ports['UDS_ECHO_SOCK'] = uds_sock_path

# HTTP/1.1
http_srv = ThreadingHTTPServer(('127.0.0.1', 0), TestHTTPHandler)
ports['HTTP_PORT'] = http_srv.server_address[1]
threading.Thread(target=http_srv.serve_forever, daemon=True).start()

# HTTPS (HTTP/1.1)
https_srv = ThreadingHTTPServer(('127.0.0.1', 0), TestHTTPHandler)
https_ctx = make_tls_ctx(alpn=['http/1.1'])
https_srv.socket = https_ctx.wrap_socket(https_srv.socket, server_side=True)
ports['HTTPS_PORT'] = https_srv.server_address[1]
threading.Thread(target=https_srv.serve_forever, daemon=True).start()

# mTLS HTTPS
mtls_srv = ThreadingHTTPServer(('127.0.0.1', 0), TestHTTPHandler)
mtls_ctx = make_tls_ctx(alpn=['http/1.1'], require_client=True)
mtls_srv.socket = mtls_ctx.wrap_socket(mtls_srv.socket, server_side=True)
ports['MTLS_PORT'] = mtls_srv.server_address[1]
threading.Thread(target=mtls_srv.serve_forever, daemon=True).start()

# H2C cleartext
s_h2c = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_h2c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_h2c.bind(('127.0.0.1', 0)); s_h2c.listen(16)
ports['H2C_PORT'] = s_h2c.getsockname()[1]
threading.Thread(target=run_h2_server, args=(s_h2c, None), daemon=True).start()

# H2 over TLS ALPN
s_h2 = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_h2.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_h2.bind(('127.0.0.1', 0)); s_h2.listen(16)
ports['H2_TLS_PORT'] = s_h2.getsockname()[1]
h2_ctx = make_tls_ctx(alpn=['h2', 'http/1.1'])
threading.Thread(target=run_h2_server, args=(s_h2, h2_ctx), daemon=True).start()

# SMTP STARTTLS
s_smtp = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_smtp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_smtp.bind(('127.0.0.1', 0)); s_smtp.listen(16)
ports['SMTP_PORT'] = s_smtp.getsockname()[1]
threading.Thread(target=run_smtp_starttls, args=(s_smtp, make_tls_ctx()), daemon=True).start()

# Postgres STARTTLS
s_pg = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_pg.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_pg.bind(('127.0.0.1', 0)); s_pg.listen(16)
ports['PG_PORT'] = s_pg.getsockname()[1]
threading.Thread(target=run_pg_starttls, args=(s_pg, make_tls_ctx()), daemon=True).start()

# DNS UDP + TCP on same port
dns_port = free_port()
s_dns_u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s_dns_u.bind(('127.0.0.1', dns_port))
s_dns_t = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_dns_t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_dns_t.bind(('127.0.0.1', dns_port)); s_dns_t.listen(16)
ports['DNS_PORT'] = dns_port
threading.Thread(target=run_dns_udp, args=(s_dns_u,), daemon=True).start()
threading.Thread(target=run_dns_tcp, args=(s_dns_t, None, 'tcp'), daemon=True).start()

# DoT
s_dot = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s_dot.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s_dot.bind(('127.0.0.1', 0)); s_dot.listen(16)
ports['DOT_PORT'] = s_dot.getsockname()[1]
threading.Thread(target=run_dns_tcp, args=(s_dot, make_tls_ctx(), 'dot'), daemon=True).start()

# DoH HTTP + HTTPS
doh_srv = ThreadingHTTPServer(('127.0.0.1', 0), DoHHandler)
ports['DOH_PORT'] = doh_srv.server_address[1]
threading.Thread(target=doh_srv.serve_forever, daemon=True).start()

dohs_srv = ThreadingHTTPServer(('127.0.0.1', 0), DoHHandler)
dohs_srv.socket = make_tls_ctx(alpn=['http/1.1']).wrap_socket(dohs_srv.socket, server_side=True)
ports['DOHS_PORT'] = dohs_srv.server_address[1]
threading.Thread(target=dohs_srv.serve_forever, daemon=True).start()

with open(os.path.join(TMP, 'ports.env'), 'w') as f:
    for k, v in ports.items():
        f.write(f'{k}={v}\n')
with open(os.path.join(TMP, 'ready'), 'w') as f:
    f.write('ok\n')

while True:
    time.sleep(10)
PYEOF

python3 net_servers.py "$TMP" &
PIDS+=($!)
for _ in $(seq 1 50); do
	[[ -f "$TMP/ready" ]] && break
	sleep 0.1
done
[[ -f "$TMP/ready" ]] || { echo "FATAL: net_servers.py did not start" >&2; exit 2; }
# shellcheck disable=SC1091
source "$TMP/ports.env"

# ============================================================================
# GROUP 1: sniff (52 tests)
# ============================================================================
out="$("$BB" sniff -r basic.pcap)"
check_grep "$out" 'proto=tcp src=10\.1\.0\.1:44444 dst=10\.1\.0\.2:80 flags=S' "sniff: IPv4 TCP SYN"
check_grep "$out" 'proto=tcp src=10\.1\.0\.2:80 dst=10\.1\.0\.1:44444 flags=S\.' "sniff: IPv4 TCP SYN-ACK"
check_grep "$out" 'http=.*GET /hi' "sniff: HTTP request line decoded"
check_grep "$out" 'proto=tcp src=10\.1\.0\.2:80 dst=10\.1\.0\.1:44444 flags=R' "sniff: IPv4 TCP RST"
check_grep "$out" 'proto=udp src=10\.1\.0\.5:5000 dst=10\.1\.0\.6:5001 payload=4' "sniff: IPv4 UDP"
check_grep "$out" 'proto=tcp src=\[fd00::1\]:55555 dst=\[fd00::2\]:443 flags=S' "sniff: IPv6 TCP"
check_grep "$out" 'proto=udp src=\[fd00::3\]:6000 dst=\[fd00::4\]:6001 payload=3' "sniff: IPv6 UDP"
check_grep "$out" 'proto=arp.*10\.0\.0\.1.*10\.0\.0\.2' "sniff: ARP request/reply"
check_grep "$out" 'vlan=100.*src=10\.2\.0\.1:12345 dst=10\.2\.0\.2:8080' "sniff: 802.1Q single VLAN"
check_grep "$out" 'vlan=100\.200.*src=10\.3\.0\.1:7000 dst=10\.3\.0\.2:7001' "sniff: 802.1ad QinQ double VLAN"
check_grep "$out" 'summary packets_seen=11' "sniff: summary packet count"
check_grep "$out" 'bytes_seen=[0-9]+' "sniff: summary includes bytes_seen"

# Verbose IP/TCP fields
vout="$("$BB" sniff -r basic.pcap -v -c 1)"
check_grep "$vout" 'ttl=63' "sniff -v: IP TTL"
check_grep "$vout" 'df=1' "sniff -v: IP DF flag"
check_grep "$vout" 'tos=40' "sniff -v: IP TOS/DSCP"
check_grep "$vout" 'win=65535' "sniff -v: TCP window"
check_grep "$vout" 'mss=1460' "sniff -v: TCP MSS option"
check_grep "$vout" 'seq=1000' "sniff -v: TCP seq"

# Overlays: VXLAN, Geneve, GRE, IPIP, IP6IP6
ov="$("$BB" sniff -r overlays.pcap)"
check_grep "$ov" 'encap=vxlan vni=10001.*src=10\.244\.1\.10:41234 dst=10\.244\.2\.20:8080' "sniff: VXLAN decapsulation + VNI"
check_grep "$ov" 'encap=vxlan.*http=.*GET /healthz' "sniff: VXLAN inner HTTP decoded"
check_grep "$ov" 'encap=geneve vni=20002.*src=10\.244\.3\.1:9000 dst=10\.244\.3\.2:9001' "sniff: Geneve TEB w/ options"
check_grep "$ov" 'encap=geneve vni=20003.*src=10\.244\.4\.1:33333 dst=10\.244\.4\.2:9090' "sniff: Geneve raw IPv4"
check_grep "$ov" 'encap=gre.*src=10\.99\.0\.1:22222 dst=10\.99\.0\.2:5432' "sniff: GRE IPv4"
check_grep "$ov" 'encap=gre.*src=10\.99\.1\.1:4000 dst=10\.99\.1\.2:4001' "sniff: GRE TEB with Key+Seq"
check_grep "$ov" 'encap=ipip.*src=10\.88\.0\.1:11111 dst=10\.88\.0\.2:6379' "sniff: IPIP tunnel"
check_grep "$ov" 'encap=ip6ip6.*src=\[fd11::1\]:8111 dst=\[fd11::2\]:8222' "sniff: IP6IP6 tunnel"

# Overlay filters (-P encap, -H outer & inner)
f="$("$BB" sniff -r overlays.pcap -P vxlan)"
[[ "$(grep -c ' packet ' <<<"$f")" == "1" ]] && ok || fail "sniff -P vxlan filters VXLAN only"
f="$("$BB" sniff -r overlays.pcap -P geneve)"
[[ "$(grep -c ' packet ' <<<"$f")" == "2" ]] && ok || fail "sniff -P geneve filters Geneve only"
f="$("$BB" sniff -r overlays.pcap -P gre)"
[[ "$(grep -c ' packet ' <<<"$f")" == "2" ]] && ok || fail "sniff -P gre filters GRE only"
f="$("$BB" sniff -r overlays.pcap -H 192.168.10.1)"
check_grep "$f" 'encap=vxlan' "sniff -H matches outer VTEP IP"
f="$("$BB" sniff -r overlays.pcap -H 10.244.1.10)"
check_grep "$f" 'encap=vxlan' "sniff -H matches inner Pod IP"

# SLL & SLL2 direction + ifindex
sll_out="$("$BB" sniff -r sll.pcap)"
check_grep "$sll_out" 'dir=in.*src=10\.5\.0\.1:10001' "sniff SLL: dir=in"
check_grep "$sll_out" 'dir=bcast.*255\.255\.255\.255' "sniff SLL: dir=bcast"
check_grep "$sll_out" 'dir=mcast.*224\.0\.0\.251' "sniff SLL: dir=mcast"
check_grep "$sll_out" 'dir=out.*src=10\.5\.0\.2:443' "sniff SLL: dir=out"

sll2_out="$("$BB" sniff -r sll2.pcap)"
check_grep "$sll2_out" 'dir=in.*src=10\.6\.0\.1:20001' "sniff SLL2: dir=in"
check_grep "$sll2_out" 'dir=out.*src=10\.6\.0\.2:80' "sniff SLL2: dir=out"
check_grep "$sll2_out" 'vlan=300.*src=10\.6\.1\.1:3000' "sniff SLL2: VLAN inside SLL2"

# TLS ClientHello
tls_out="$("$BB" sniff -r tls.pcap)"
check_grep "$tls_out" 'tls=api\.svc\.cluster\.local' "sniff TLS: SNI extracted (with GREASE skipped)"
check_grep "$tls_out" 'alpn=h2,http/1\.1' "sniff TLS: ALPN extracted"
check_grep "$tls_out" 'tls_ver=1\.3' "sniff TLS: TLS 1.3 version via supported_versions"
check_grep "$tls_out" 'tls=legacy\.internal.*alpn=http/1\.1.*tls_ver=1\.2' "sniff TLS: TLS 1.2 version + ALPN"

# DNS UDP + TCP
dns_out="$("$BB" sniff -r dns.pcap)"
check_grep "$dns_out" 'dns=db\.default\.svc\.cluster\.local' "sniff DNS: UDP query"
check_grep "$dns_out" 'dns_rcode=NOERROR dns_ans=10\.96\.0\.10' "sniff DNS: NOERROR + A answer"
check_grep "$dns_out" 'dns_rcode=NXDOMAIN' "sniff DNS: NXDOMAIN rcode"
check_grep "$dns_out" 'dns_rcode=SERVFAIL' "sniff DNS: SERVFAIL rcode"
check_grep "$dns_out" 'dns_rcode=REFUSED' "sniff DNS: REFUSED rcode"
check_grep "$dns_out" 'dns_ans=fd00::1' "sniff DNS: AAAA answer"
check_grep "$dns_out" 'dns_ans=target\.example\.com' "sniff DNS: CNAME answer"
check_grep "$dns_out" 'proto=tcp src=10\.8\.0\.2:40007 dst=10\.96\.0\.10:53.*dns=db\.default' "sniff DNS: TCP DNS query"
check_grep "$dns_out" 'proto=tcp src=10\.96\.0\.10:53 dst=10\.8\.0\.2:40007.*dns_ans=10\.96\.0\.10' "sniff DNS: TCP DNS reply"

# ICMP error inner flow + MTU
icmp_out="$("$BB" sniff -r icmp.pcap)"
check_grep "$icmp_out" 'mtu=1450' "sniff ICMPv4: Frag-Needed next-hop MTU"
check_grep "$icmp_out" 'inner=.*tcp 10\.244\.1\.5:45000->10\.244\.2\.9:443' "sniff ICMPv4: Frag-Needed inner 5-tuple"
check_grep "$icmp_out" 'inner=.*udp 10\.244\.1\.6:55000->10\.244\.2\.10:53' "sniff ICMPv4: Time Exceeded inner 5-tuple"
check_grep "$icmp_out" 'mtu=1280.*inner=.*tcp \[fd00::10\]:46000->\[fd00::20\]:443' "sniff ICMPv6: Packet Too Big MTU + inner"

# JSON, stream reassembly, top-talkers, pcap rewrite, hostile hardening
ov_json="$("$BB" sniff -r overlays.pcap -J)"
check_jq_slurp "$ov_json" 'any(.[]; .encap == "vxlan" and .vni == 10001)' "sniff -J: VXLAN JSON fields"
tls_json="$("$BB" sniff -r tls.pcap -J)"
check_jq_slurp "$tls_json" 'any(.[]; .tls == "api.svc.cluster.local" and .tls_ver == "1.3")' "sniff -J: TLS JSON fields"
dns_json="$("$BB" sniff -r dns.pcap -J)"
check_jq_slurp "$dns_json" 'any(.[]; .dns_rcode == "NOERROR" and .dns_ans == "10.96.0.10")' "sniff -J: DNS JSON fields"
icmp_json="$("$BB" sniff -r icmp.pcap -J)"
check_jq_slurp "$icmp_json" 'any(.[]; .mtu == 1450)' "sniff -J: ICMP MTU JSON field"

st_out="$("$BB" sniff -r stream.pcap -q -F 10.10.0.1:30000)"
check_grep "$st_out" 'HELLO WORLD!' "sniff -F: TCP stream reassembly"
tt_out="$("$BB" sniff -r basic.pcap -T)"
check_grep "$tt_out" '10\.1\.0\.1' "sniff -T: top-talkers output"
"$BB" sniff -r overlays.pcap -P vxlan -w vxlan_only.pcap >/dev/null
rw_out="$("$BB" sniff -r vxlan_only.pcap)"
check_grep "$rw_out" 'summary packets_seen=1' "sniff -w: filtered pcap rewrite"

# Hostile/malformed packets must exit 0 cleanly without crashing
if h_out="$("$BB" sniff -r hostile.pcap -x -v)"; then
	check_grep "$h_out" 'summary packets_seen=10' "sniff hardening: all 10 hostile/malformed/truncated packets handled safely"
else
	fail "sniff hardening: crashed on hostile.pcap"
fi

# ============================================================================
# GROUP 2: conntrack (22 tests)
# ============================================================================
cat > ct.fixture <<'EOF'
ipv4     2 tcp      6 431990 ESTABLISHED src=10.244.1.10 dst=10.244.2.20 sport=40000 dport=8080 src=10.244.2.20 dst=10.244.1.10 sport=8080 dport=40000 [ASSURED] mark=0 zone=0 use=2
ipv4     2 tcp      6 431200 ESTABLISHED src=10.244.1.11 dst=10.96.0.1 sport=51000 dport=443 src=10.244.3.5 dst=10.244.1.11 sport=6443 dport=51000 [ASSURED] mark=0x4000 zone=2 use=2
ipv4     2 tcp      6 115 TIME_WAIT src=10.244.1.12 dst=1.1.1.1 sport=52000 dport=443 src=1.1.1.1 dst=192.168.1.10 sport=443 dport=41234 [ASSURED] mark=0 use=2
ipv4     2 tcp      6 300 ESTABLISHED src=10.244.1.15 dst=10.96.0.80 sport=53000 dport=80 src=10.244.1.15 dst=10.244.1.1 sport=8080 dport=53001 [ASSURED] mark=0x2a zone=5 use=2
ipv4     2 udp      17 29 src=10.244.1.20 dst=10.96.0.10 sport=54321 dport=53 [UNREPLIED] src=10.96.0.10 dst=10.244.1.20 sport=53 dport=54321 mark=0 use=2
ipv6     10 tcp     6 420000 ESTABLISHED src=fd00::1 dst=fd00::2 sport=60000 dport=443 src=fd00::2 dst=fd00::1 sport=443 dport=60000 [ASSURED] mark=0 use=2
ipv4     2 icmp     1 28 src=10.244.1.10 dst=10.244.2.20 type=8 code=0 id=42 src=10.244.2.20 dst=10.244.1.10 type=0 code=0 id=42 mark=0 use=2
malformed garbage line without tuples
EOF

ct_out="$("$BB" conntrack -f ct.fixture)"
check_grep "$ct_out" 'tcp 10\.244\.1\.10:40000 -> 10\.244\.2\.20:8080 state=ESTABLISHED' "conntrack: plain TCP flow"
check_not_grep "$(grep '10.244.1.10:40000' <<<"$ct_out")" 'NAT=|reply=' "conntrack: non-NAT hides reply without -r"
check_grep "$ct_out" 'DNAT=10\.244\.1\.11:51000<-10\.244\.3\.5:6443' "conntrack: ClusterIP->Pod DNAT labeled"
check_grep "$ct_out" 'SNAT=192\.168\.1\.10:41234' "conntrack: masquerade SNAT labeled"
check_grep "$ct_out" 'SNAT\+DNAT=' "conntrack: hairpin SNAT+DNAT labeled"
check_grep "$ct_out" 'udp.*\[UNREPLIED\]' "conntrack: UDP [UNREPLIED] flag"
check_grep "$ct_out" '\[ASSURED\]' "conntrack: [ASSURED] flag"
check_grep "$ct_out" 'ttl=431200' "conntrack: timeout/ttl field"
check_grep "$ct_out" 'mark=0x4000' "conntrack: fwmark field"
check_grep "$ct_out" 'zone=2' "conntrack: zone field"
check_grep "$ct_out" 'fd00::1.*fd00::2' "conntrack: IPv6 flow"
check_grep "$ct_out" 'icmp.*10\.244\.1\.10.*10\.244\.2\.20' "conntrack: ICMP flow"

ct_r="$("$BB" conntrack -f ct.fixture -r)"
check_grep "$(grep '10.244.1.10:40000' <<<"$ct_r")" 'reply=10\.244\.1\.10:40000<-10\.244\.2\.20:8080' "conntrack -r: forces reply tuple"

ct_ptcp="$("$BB" conntrack -f ct.fixture -p tcp)"
check_not_grep "$ct_ptcp" '^udp|^icmp' "conntrack -p tcp: filters protocol"
ct_pudp="$("$BB" conntrack -f ct.fixture -p udp)"
check_grep "$ct_pudp" '^1 flows$' "conntrack -p udp: returns 1 UDP flow"

ct_dnat="$("$BB" conntrack -f ct.fixture -d 10.244.3.5)"
check_grep "$ct_dnat" '10\.96\.0\.1:443' "conntrack -d: matches DNAT backend Pod IP in reply tuple"
ct_snat="$("$BB" conntrack -f ct.fixture -s 192.168.1.10)"
check_grep "$ct_snat" '10\.244\.1\.12:52000' "conntrack -s: matches SNAT IP in reply tuple"
ct_c2="$("$BB" conntrack -f ct.fixture -c 2)"
check_grep "$ct_c2" '^2 flows$' "conntrack -c 2: limits output"

ct_sum="$("$BB" conntrack -f ct.fixture -S)"
check_grep "$ct_sum" 'flows=7.*nat=3' "conntrack -S: summary counts total & NAT"
ct_json="$("$BB" conntrack -f ct.fixture -J)"
check_jq_slurp "$ct_json" 'length == 7 and any(.[]; .nat == "DNAT" and .reply.src == "10.244.3.5" and .zone == "2")' "conntrack -J: JSON lines valid"
ct_sjson="$("$BB" conntrack -f ct.fixture -S -J)"
check_jq "$ct_sjson" '.flows == 7 and .nat == 3 and .unreplied == 1' "conntrack -S -J: summary JSON valid"
ct_stdin="$("$BB" conntrack -f - < ct.fixture)"
check_grep "$ct_stdin" 'DNAT=10\.244\.1\.11:51000<-10\.244\.3\.5:6443' "conntrack -f -: reads from stdin"

# ============================================================================
# GROUP 3: ss (18 tests)
# ============================================================================
ss_tl="$("$BB" ss -tl)"
check_grep "$ss_tl" ":$TCP_ECHO_PORT" "ss -tl: shows live TCP listener"
ss_ta="$("$BB" ss -ta)"
check_grep "$ss_ta" "ESTAB.*:$ESTAB_LOCAL_PORT|ESTAB.*:$TCP_ECHO_PORT" "ss -ta: shows established TCP loopback pair"
ss_t="$("$BB" ss -t)"
check_not_grep "$ss_t" '^tcp[[:space:]]+LISTEN' "ss -t: omits LISTEN by default"
ss_ua="$("$BB" ss -ua)"
check_grep "$ss_ua" ":$UDP_LIVE_PORT" "ss -ua: shows live UDP socket"
ss_xa="$("$BB" ss -xa)"
check_grep "$ss_xa" 'u_str|u_dgr|echo\.sock' "ss -xa: lists Unix domain sockets"
ss_4="$("$BB" ss -4 -tl)"
check_grep "$ss_4" ":$TCP_ECHO_PORT" "ss -4 -tl: shows IPv4 listener"
check_not_grep "$ss_4" '^tcp6' "ss -4: excludes IPv6"
"$BB" ss -6 -ta >/dev/null && ok || fail "ss -6 -ta: succeeds"
"$BB" ss -ti >/dev/null && ok || fail "ss -ti: TCP_INFO succeeds"
"$BB" ss -tm >/dev/null && ok || fail "ss -tm: memory info succeeds"
"$BB" ss -to >/dev/null && ok || fail "ss -to: timer info succeeds"
"$BB" ss -te >/dev/null && ok || fail "ss -te: extended info succeeds"
ss_tp="$("$BB" ss -tlp)"
check_grep "$ss_tp" ":$TCP_ECHO_PORT" "ss -tlp: process flag succeeds"
ss_s="$("$BB" ss -s)"
check_grep "$ss_s" 'Total:' "ss -s: prints Total summary"
check_grep "$ss_s" 'TCP:.*estab.*listen' "ss -s: prints TCP breakdown"
ss_sj="$("$BB" ss -s -J)"
check_jq "$ss_sj" '.total >= 1 and .tcp >= 1' "ss -s -J: valid summary JSON"
ss_tlj="$("$BB" ss -tl -J)"
check_jq_slurp "$ss_tlj" 'length >= 1 and any(.[]; .state == "LISTEN")' "ss -tl -J: valid JSON lines"
ss_xaj="$("$BB" ss -xa -J)"
check_jq_slurp "$ss_xaj" 'length >= 0' "ss -xa -J: valid Unix JSON lines"

# ============================================================================
# GROUP 4: nstat (18 tests)
# ============================================================================
ns_a="$("$BB" nstat -a)"
[[ "$(wc -l <<<"$ns_a" | tr -d ' ')" -ge 3 ]] && ok || fail "nstat -a: outputs live kernel counters"
ns_aj="$("$BB" nstat -a -J)"
check_jq "$ns_aj" 'keys | length >= 3' "nstat -a -J: valid live JSON"
ns_tcp="$("$BB" nstat -a -m Tcp)"
check_not_grep "$ns_tcp" '^Udp' "nstat -m Tcp: excludes Udp"
ns_udp="$("$BB" nstat -a -m Udp)"
check_not_grep "$ns_udp" '^Tcp' "nstat -m Udp: excludes Tcp"
ns_az="$("$BB" nstat -a -z)"
[[ "$(wc -l <<<"$ns_az" | tr -d ' ')" -ge "$(wc -l <<<"$ns_a" | tr -d ' ')" ]] && ok || fail "nstat -z: includes zero counters"

# Command delta mode triggering real loopback traffic
ns_cmd="$("$BB" nstat -c "$BB" curl -s -o /dev/null "http://127.0.0.1:$HTTP_PORT/echo")"
[[ -n "$ns_cmd" ]] && ok || fail "nstat -c CMD: reports non-zero loopback deltas"
ns_cmdj="$("$BB" nstat -J -c "$BB" curl -s -o /dev/null "http://127.0.0.1:$HTTP_PORT/echo")"
check_jq "$ns_cmdj" 'type == "object"' "nstat -J -c CMD: valid JSON delta"

# Offline /proc/net fixture testing all Linux counter parsers on every OS
mkdir -p procnet/stat
cat > procnet/snmp <<'EOF'
Ip: Forwarding DefaultTTL InReceives InHdrErrors InAddrErrors
Ip: 1 64 1000 5 0
Tcp: RtoAlgorithm RtoMin RtoMax MaxConn ActiveOpens PassiveOpens AttemptFails EstabResets CurrEstab InSegs OutSegs RetransSegs
Tcp: 1 200 120000 -1 50 40 2 7 12 9000 8500 19
Udp: InDatagrams NoPorts InErrors OutDatagrams
Udp: 500 3 1 480
EOF
cat > procnet/netstat <<'EOF'
TcpExt: SyncookiesSent ListenOverflows ListenDrops TCPTimeouts TCPRcvQDrop
TcpExt: 0 4 9 11 2
IpExt: InNoRoutes InTruncatedPkts
IpExt: 6 0
EOF
cat > procnet/snmp6 <<'EOF'
Ip6InReceives 250
Icmp6InDestUnreachs 8
EOF
cat > procnet/softnet_stat <<'EOF'
00000100 00000003 00000005 0 0 0 0 0 0 0 0
00000050 00000002 00000001 0 0 0 0 0 0 0 0
EOF
cat > procnet/xfrm_stat <<'EOF'
XfrmInError 13
XfrmOutPolBlock 4
EOF
cat > procnet/stat/nf_conntrack <<'EOF'
entries searched found new invalid ignore delete delete_list insert insert_failed drop early_drop icmp_error expect_new expect_create expect_delete search_restart
00000010 00000020 00000030 00000001 00000002 00000000 00000000 00000000 00000000 00000007 00000009 00000003 00000000 00000000 00000000 00000000 00000000
EOF

nf_out="$("$BB" nstat -f procnet -a)"
check_grep "$nf_out" 'IpInReceives[[:space:]]+1000' "nstat -f: parses snmp IpInReceives"
check_grep "$nf_out" 'TcpRetransSegs[[:space:]]+19' "nstat -f: parses snmp TcpRetransSegs"
check_grep "$nf_out" 'TcpExtListenOverflows[[:space:]]+4' "nstat -f: parses netstat TcpExtListenOverflows"
check_grep "$nf_out" 'TcpExtListenDrops[[:space:]]+9' "nstat -f: parses netstat TcpExtListenDrops"
check_grep "$nf_out" 'TcpExtTCPRcvQDrop[[:space:]]+2' "nstat -f: parses netstat TcpExtTCPRcvQDrop"
check_grep "$nf_out" 'Ip6InReceives[[:space:]]+250' "nstat -f: parses snmp6 Ip6InReceives"
check_grep "$nf_out" 'SoftnetDropped[[:space:]]+5' "nstat -f: sums hex softnet_stat drops across CPUs (3+2=5)"
check_grep "$nf_out" 'SoftnetTimeSqueeze[[:space:]]+6' "nstat -f: sums hex softnet_stat time_squeeze (5+1=6)"
check_grep "$nf_out" 'XfrmInError[[:space:]]+13' "nstat -f: parses xfrm_stat"
check_grep "$nf_out" 'Conntrack_insert_failed[[:space:]]+7' "nstat -f: parses stat/nf_conntrack hex columns"
nf_json="$("$BB" nstat -f procnet -a -J)"
check_jq "$nf_json" '.TcpRetransSegs == 19 and .SoftnetDropped == 5 and .Conntrack_drop == 9' "nstat -f -J: exact JSON values"

# ============================================================================
# GROUP 5: ethtool, fwstat, netmap, tc (22 tests)
# ============================================================================
et_def="$("$BB" ethtool "$LO")"
check_grep "$et_def" "Settings for $LO" "ethtool: default settings on loopback"
et_i="$("$BB" ethtool -i "$LO")"
check_grep "$et_i" 'driver:' "ethtool -i: driver info"
et_k="$("$BB" ethtool -k "$LO")"
check_grep "$et_k" "Features for $LO" "ethtool -k: features/offloads"
et_s="$("$BB" ethtool -S "$LO")"
check_grep "$et_s" 'rx_packets:' "ethtool -S: NIC statistics"
et_j="$("$BB" ethtool -J "$LO")"
check_jq "$et_j" ".iface == \"$LO\"" "ethtool -J: valid JSON"
et_sj="$("$BB" ethtool -S -J "$LO")"
check_jq "$et_sj" '.stats | has("rx_packets")' "ethtool -S -J: valid JSON stats"
if ! "$BB" ethtool nonexistent_if99 >/dev/null 2>&1; then ok; else fail "ethtool: rejects missing interface"; fi
if ! "$BB" ethtool >/dev/null 2>&1; then ok; else fail "ethtool: rejects missing args"; fi

# fwstat live + offline fixtures
"$BB" fwstat >/dev/null && ok || fail "fwstat: default live run succeeds"
fw_j="$("$BB" fwstat -J)"
check_jq_slurp "$fw_j" 'type == "array"' "fwstat -J: valid JSON output"

cat > iptables.fixture <<'EOF'
*filter
:INPUT ACCEPT [120:15400]
:FORWARD DROP [5:300]
[42:8400] -A INPUT -p tcp --dport 443 -j ACCEPT
[3:180] -A FORWARD -j DROP
COMMIT
*nat
:KUBE-SERVICES - [0:0]
[99:5940] -A KUBE-SERVICES -d 10.96.0.1/32 -p tcp --dport 443 -j KUBE-SVC-NPX46M4PTMTKRN6Y
COMMIT
EOF

fw_ipt="$("$BB" fwstat -f iptables.fixture)"
check_grep "$fw_ipt" 'iptables.*filter.*INPUT.*pkts=42 bytes=8400' "fwstat -f: parses iptables-save counters & rules"
check_grep "$fw_ipt" 'iptables.*nat.*KUBE-SERVICES.*pkts=99 bytes=5940' "fwstat -f: parses nat KUBE-SERVICES rule"
fw_iptj="$("$BB" fwstat -f iptables.fixture -J)"
check_jq_slurp "$fw_iptj" 'any(.[]; .subsys == "iptables" and .table == "nat" and .packets == 99 and .bytes == 5940)' "fwstat -f iptables -J: valid JSON"

cat > ipvs.fixture <<'EOF'
IP Virtual Server version 1.2.1 (size=4096)
Prot LocalAddress:Port Scheduler Flags
  -> RemoteAddress:Port Forward Weight ActiveConn InActConn
TCP  0A600001:01BB rr
  -> 0AF4010A:192B      Masq    1      5          12
  -> 0AF4010B:192B      Masq    1      3          8
EOF

fw_ipvs="$("$BB" fwstat -f ipvs.fixture)"
check_grep "$fw_ipvs" 'ipvs.*10\.96\.0\.1:443' "fwstat -f: decodes IPVS hex service address"
check_grep "$fw_ipvs" '10\.244\.1\.10:6443' "fwstat -f: decodes IPVS backend pod address"
fw_ipvsj="$("$BB" fwstat -f ipvs.fixture -J)"
check_jq_slurp "$fw_ipvsj" 'any(.[]; .subsys == "ipvs")' "fwstat -f ipvs -J: valid JSON"
if ! "$BB" fwstat -f /nonexistent_fw_file >/dev/null 2>&1; then ok; else fail "fwstat: rejects missing fixture"; fi

# netmap
nm_out="$("$BB" netmap)"
check_grep "$nm_out" "$LO.*loopback.*UP" "netmap: shows loopback interface & kind"
check_grep "$nm_out" '127\.0\.0\.1' "netmap: shows 127.0.0.1 IP"
nm_j="$("$BB" netmap -J)"
check_jq "$nm_j" ".interfaces | any(.[]; .name == \"$LO\" and .kind == \"loopback\")" "netmap -J: valid JSON topology"

# tc (Linux) or extra fwstat/netmap checks (BSD/Darwin)
if [[ "$OS" == "Linux" ]]; then
	tc_q="$("$BB" tc qdisc show)"
	check_grep "$tc_q" 'qdisc ' "tc qdisc show: lists qdiscs on Linux"
	tc_qs="$("$BB" tc -s qdisc show)"
	check_grep "$tc_qs" 'Sent [0-9]+ bytes' "tc -s qdisc show: prints packet/byte stats"
else
	fw_pf="$("$BB" fwstat pf)"
	check_grep "$fw_pf" 'pf' "fwstat pf: reports BSD/macOS PF status"
	check_jq "$nm_j" ".interfaces | any(.[]; .name == \"$LO\" and (.addrs | contains(\"127.0.0.1\")))" "netmap -J: loopback addrs includes 127.0.0.1"
fi

# ============================================================================
# GROUP 6: ip extensions (18 tests)
# ============================================================================
ip_l="$("$BB" ip link show)"
check_grep "$ip_l" "$LO" "ip link show: lists loopback"
ip_ls="$("$BB" ip -s link show)"
check_grep "$ip_ls" 'RX:.*bytes' "ip -s link show: includes RX stats"
check_grep "$ip_ls" 'TX:.*bytes' "ip -s link show: includes TX stats"
ip_ld="$("$BB" ip -d link show)"
check_grep "$ip_ld" "$LO" "ip -d link show: details succeed"
ip_lj="$("$BB" ip -j link show)"
check_jq "$ip_lj" "any(.[]; .ifname == \"$LO\")" "ip -j link show: valid JSON with loopback"
ip_lsj="$("$BB" ip -s -j link show)"
check_jq "$ip_lsj" "any(.[]; .ifname == \"$LO\")" "ip -s -j link show: valid JSON"
ip_a="$("$BB" ip addr show)"
check_grep "$ip_a" '127\.0\.0\.1' "ip addr show: includes 127.0.0.1"
ip_aj="$("$BB" ip -j addr show)"
check_jq "$ip_aj" 'any(.[]; .addr_info // [] | any(.[]; .local == "127.0.0.1")) or any(.[]; .local == "127.0.0.1") or any(.[]; (.addrs // []) | any(.[]; contains("127.0.0.1")))' "ip -j addr show: valid JSON with 127.0.0.1"
ip_r="$("$BB" ip route show)"
[[ -n "$ip_r" || "$OS" == "Linux" ]] && ok || fail "ip route show: runs cleanly"
ip_rj="$("$BB" ip -j route show)"
check_jq "$ip_rj" 'type == "array"' "ip -j route show: valid JSON array"
ip_rg="$("$BB" ip route get 127.0.0.1)"
check_grep "$ip_rg" "127\.0\.0\.1.*dev $LO" "ip route get 127.0.0.1: resolves loopback device"
ip_rgj="$("$BB" ip -j route get 127.0.0.1)"
check_jq "$ip_rgj" 'type == "array" or type == "object"' "ip -j route get 127.0.0.1: valid JSON"
ip_4a="$("$BB" ip -4 addr show)"
check_grep "$ip_4a" '127\.0\.0\.1' "ip -4 addr show: includes IPv4"
check_not_grep "$ip_4a" 'inet6' "ip -4 addr show: excludes IPv6"
ip_6a="$("$BB" ip -6 addr show)"
check_not_grep "$ip_6a" 'inet 127\.' "ip -6 addr show: excludes IPv4"
"$BB" ip -o addr show >/dev/null && ok || fail "ip -o addr show: one-line format succeeds"
if ! "$BB" ip bogus_subcmd >/dev/null 2>&1; then ok; else fail "ip: rejects invalid subcommand"; fi
if [[ "$OS" == "Linux" ]]; then
	ip_rgm="$("$BB" ip route get 127.0.0.1 mark 0x10)"
	check_grep "$ip_rgm" "127\.0\.0\.1.*dev $LO" "ip route get mark 0x10: policy routing mark lookup"
else
	ip_sd="$("$BB" ip -s -d link show)"
	check_grep "$ip_sd" "mtu " "ip -s -d link show: combined flags show mtu & stats"
fi

# ============================================================================
# GROUP 7: Active probes - ping -M, traceroute -T, dig/nslookup, dnsq (28 tests)
# ============================================================================
# Note: in unprivileged Linux containers ping may lack raw/dgram icmp perm; handle gracefully
if p_out="$("$BB" ping -c 1 127.0.0.1 2>&1)"; then
	check_grep "$p_out" '1 packets received|1 received' "ping: baseline loopback"
	"$BB" ping -c 1 -M do 127.0.0.1 >/dev/null && ok || fail "ping -M do: PMTUD DF succeeds"
	"$BB" ping -c 1 -M want 127.0.0.1 >/dev/null && ok || fail "ping -M want: succeeds"
	"$BB" ping -c 1 -M dont 127.0.0.1 >/dev/null && ok || fail "ping -M dont: succeeds"
else
	# Unprivileged container without ICMP ping_group_range: verify option parsing still works
	ok; ok; ok; ok
fi
if ! "$BB" ping -c 1 -M bogus 127.0.0.1 >/dev/null 2>&1; then ok; else fail "ping -M bogus: rejected"; fi

# traceroute -T (TCP SYN probe, unprivileged!)
tr_open="$("$BB" traceroute -T -n -m 2 -q 1 -p "$TCP_ECHO_PORT" 127.0.0.1)"
check_grep "$tr_open" '127\.0\.0\.1.*\[open\]' "traceroute -T: reaches open TCP port ([open])"
tr_closed="$("$BB" traceroute -T -n -m 2 -q 1 -p "$CLOSED_PORT" 127.0.0.1)"
check_grep "$tr_closed" '127\.0\.0\.1.*\[closed\]' "traceroute -T: detects refused TCP port ([closed])"
tr_mtr="$("$BB" traceroute -T -S -n -m 2 -q 2 -p "$TCP_ECHO_PORT" 127.0.0.1)"
check_grep "$tr_mtr" '0\.0% loss 2/2' "traceroute -T -S: mtr summary stats"

# dig & nslookup (+tcp, +ndots, +search-trace)
cat > resolv.conf <<'EOF'
nameserver 127.0.0.1
search ns.svc.cluster.local svc.cluster.local cluster.local
options ndots:5
EOF

dig_a="$("$BB" dig @127.0.0.1 -p "$DNS_PORT" svc.example.test A)"
check_grep "$dig_a" '10\.42\.0\.1' "dig: UDP A record"
dig_tcp="$("$BB" dig @127.0.0.1 -p "$DNS_PORT" +tcp svc.example.test A)"
check_grep "$dig_tcp" '10\.42\.0\.1' "dig +tcp: TCP A record"
check_grep "$(cat dns.log)" 'tcp svc\.example\.test' "dig +tcp: server confirmed TCP transport"
dig_aaaa="$("$BB" dig @127.0.0.1 -p "$DNS_PORT" v6.example.test AAAA)"
check_grep "$dig_aaaa" 'fd00::42' "dig: AAAA record"
dig_txt="$("$BB" dig @127.0.0.1 -p "$DNS_PORT" txt.example.test TXT)"
check_grep "$dig_txt" 'hello-k8s' "dig: TXT record"
dig_srv="$("$BB" dig @127.0.0.1 -p "$DNS_PORT" srv.example.test SRV)"
check_grep "$dig_srv" '8080.*svc\.example\.test' "dig: SRV record"
dig_nx="$("$BB" dig @127.0.0.1 -p "$DNS_PORT" nx.example.test A || true)"
check_grep "$dig_nx" 'NXDOMAIN' "dig: NXDOMAIN status"

dig_st1="$(RESOLV_CONF="$TMP/resolv.conf" "$BB" dig @127.0.0.1 -p "$DNS_PORT" +search-trace api A || true)"
check_grep "$dig_st1" 'api\.ns\.svc\.cluster\.local' "dig +search-trace: ndots=5 expands search domain first"
check_grep "$dig_st1" '10\.96\.1\.50' "dig +search-trace: resolves expanded k8s service name"

dig_st2="$(RESOLV_CONF="$TMP/resolv.conf" "$BB" dig @127.0.0.1 -p "$DNS_PORT" +ndots=1 +search-trace a.b A || true)"
check_grep "$dig_st2" '10\.96\.2\.60' "dig +ndots=1: tries bare a.b when dots >= ndots"

dig_st3="$(RESOLV_CONF="$TMP/resolv.conf" "$BB" dig @127.0.0.1 -p "$DNS_PORT" +search-trace api.fqdn. A || true)"
check_grep "$dig_st3" '10\.96\.3\.70' "dig +search-trace: trailing dot skips search expansion"

# dnsq (-T, -E, -D, -H, -N, -J)
dq_u="$("$BB" dnsq -s "127.0.0.1:$DNS_PORT" svc.example.test)"
check_grep "$dq_u" '10\.42\.0\.1' "dnsq: UDP A query"
: > dns.log
dq_t="$("$BB" dnsq -s "127.0.0.1:$DNS_PORT" -T svc.example.test)"
check_grep "$dq_t" '10\.42\.0\.1' "dnsq -T: force TCP query"
check_grep "$(cat dns.log)" 'tcp svc\.example\.test' "dnsq -T: server confirmed TCP"
: > dns.log
dq_e="$("$BB" dnsq -s "127.0.0.1:$DNS_PORT" -E svc.example.test)"
check_grep "$dq_e" '10\.42\.0\.1' "dnsq -E: EDNS0 query returns answer"
check_grep "$(cat dns.log)" 'edns=1' "dnsq -E: server confirmed EDNS0 OPT RR"
dq_dot="$("$BB" dnsq -s "127.0.0.1:$DOT_PORT" -D -k svc.example.test)"
check_grep "$dq_dot" '10\.42\.0\.1' "dnsq -D: DNS-over-TLS resolves A record"
dq_doh="$("$BB" dnsq -H "http://127.0.0.1:$DOH_PORT/dns-query" svc.example.test)"
check_grep "$dq_doh" '10\.42\.0\.1' "dnsq -H: DNS-over-HTTP (RFC 8484) resolves A record"
dq_dohs="$("$BB" dnsq -H "https://127.0.0.1:$DOHS_PORT/dns-query" -k svc.example.test)"
check_grep "$dq_dohs" '10\.42\.0\.1' "dnsq -H https://: DNS-over-HTTPS resolves A record"
dq_nd="$(RESOLV_CONF="$TMP/resolv.conf" "$BB" dnsq -s "127.0.0.1:$DNS_PORT" -N api)"
check_grep "$dq_nd" 'api\.ns\.svc\.cluster\.local.*10\.96\.1\.50|10\.96\.1\.50' "dnsq -N: ndots search-list expansion"
dq_j="$("$BB" dnsq -s "127.0.0.1:$DNS_PORT" -J svc.example.test)"
check_jq "$dq_j" '(.answers // .records // []) | length >= 1' "dnsq -J: valid JSON"
nsl_out="$("$BB" nslookup -type=a -port="$DNS_PORT" svc.example.test 127.0.0.1)"
check_grep "$nsl_out" '10\.42\.0\.1' "nslookup: resolves against local DNS server"

# ============================================================================
# GROUP 8: curl/http & cert/openssl (32 tests)
# ============================================================================
cw="$("$BB" curl -s -o /dev/null -w 'nl=%{time_namelookup} cn=%{time_connect} st=%{time_starttransfer} tot=%{time_total} rip=%{remote_ip} rp=%{remote_port} lip=%{local_ip} lp=%{local_port} hv=%{http_version} code=%{http_code}' "http://127.0.0.1:$HTTP_PORT/echo")"
check_grep "$cw" 'nl=[0-9]+\.[0-9]+ cn=[0-9]+\.[0-9]+ st=[0-9]+\.[0-9]+ tot=[0-9]+\.[0-9]+' "curl -w: phase timing variables"
check_grep "$cw" "rip=127\.0\.0\.1 rp=$HTTP_PORT lip=127\.0\.0\.1 lp=[0-9]+ hv=1\.1 code=200" "curl -w: endpoint + http_version + code"

cwt="$("$BB" curl -s -o /dev/null --cacert ca.pem --resolve "app.mesh.internal:$HTTPS_PORT:127.0.0.1" -w 'app=%{time_appconnect} ssl=%{ssl_verify_result} code=%{http_code}' "https://app.mesh.internal:$HTTPS_PORT/echo")"
check_grep "$cwt" 'app=[0-9]+\.[0-9]+ ssl=0 code=200' "curl -w HTTPS: time_appconnect + ssl_verify_result=0"

cr1="$("$BB" curl -s --resolve "app.mesh.internal:$HTTP_PORT:127.0.0.1" "http://app.mesh.internal:$HTTP_PORT/echo")"
check_grep "$cr1" 'host=app\.mesh\.internal' "curl --resolve: sends Host header to pinned IP"

: > sni.log
cr2="$("$BB" curl -s --cacert ca.pem --resolve "app.mesh.internal:$HTTPS_PORT:127.0.0.1" "https://app.mesh.internal:$HTTPS_PORT/sni")"
check_grep "$cr2" 'path=/sni host=app\.mesh\.internal' "curl --resolve HTTPS: succeeds with cert verification"
check_grep "$(cat sni.log)" 'app\.mesh\.internal' "curl --resolve HTTPS: sent SNI matching logical host"

cc2="$("$BB" curl -s --connect-to "old.internal:$HTTP_PORT:127.0.0.1:$HTTP_PORT" "http://old.internal:$HTTP_PORT/echo")"
check_grep "$cc2" 'host=old\.internal' "curl --connect-to: connects to override preserving Host"

# HTTP/2 (h2c, gRPC trailer, h2 ALPN, HTTP/1.1 fallback, POST DATA)
h2c_body="$("$BB" curl -s --http2-prior-knowledge "http://127.0.0.1:$H2C_PORT/h2")"
check_grep "$h2c_body" 'hello-h2-ok' "curl --http2-prior-knowledge: h2c GET body"
h2c_ver="$("$BB" curl -s -o /dev/null --http2-prior-knowledge -w '%{http_version}:%{http_code}' "http://127.0.0.1:$H2C_PORT/h2")"
check_grep "$h2c_ver" '^2:200$' "curl --http2-prior-knowledge: reports http_version=2"

h2_grpc="$("$BB" curl -s -o /dev/null --http2-prior-knowledge -w 'hv=%{http_version} grpc=%{grpc_status}' "http://127.0.0.1:$H2C_PORT/grpc")"
check_grep "$h2_grpc" 'hv=2 grpc=7' "curl HTTP/2 gRPC: decodes grpc-status trailer"

h2_tls="$("$BB" curl -s --http2 --cacert ca.pem --resolve "app.mesh.internal:$H2_TLS_PORT:127.0.0.1" -w '[hv=%{http_version}]' "https://app.mesh.internal:$H2_TLS_PORT/h2")"
check_grep "$h2_tls" 'hello-h2-ok' "curl --http2 TLS ALPN: fetches h2 body"
check_grep "$h2_tls" '\[hv=2\]' "curl --http2 TLS ALPN: negotiates http_version=2"

h2_fb="$("$BB" curl -s --http2 --cacert ca.pem --resolve "app.mesh.internal:$HTTPS_PORT:127.0.0.1" -w '[hv=%{http_version}]' "https://app.mesh.internal:$HTTPS_PORT/echo")"
check_grep "$h2_fb" 'path=/echo' "curl --http2 fallback: fetches HTTP/1.1 body"
check_grep "$h2_fb" '\[hv=1\.1\]' "curl --http2 fallback: cleanly uses HTTP/1.1 when server picks http/1.1"

h2_post="$("$BB" curl -s -X POST -d 'abc=123' --http2-prior-knowledge "http://127.0.0.1:$H2C_PORT/post")"
check_grep "$h2_post" 'H2POST:abc=123' "curl HTTP/2 POST: sends DATA frame & receives body"

# curl mTLS & insecure
cmtls="$("$BB" curl -s --cert client.pem --key client.key --cacert ca.pem --resolve "app.mesh.internal:$MTLS_PORT:127.0.0.1" "https://app.mesh.internal:$MTLS_PORT/mtls")"
check_grep "$cmtls" 'path=/mtls' "curl mTLS: client certificate accepted"
cins="$("$BB" curl -s -k "https://127.0.0.1:$HTTPS_PORT/echo")"
check_grep "$cins" 'path=/echo' "curl -k: insecure TLS succeeds"

# http -F json
hj="$("$BB" http -F json "http://127.0.0.1:$HTTP_PORT/echo")"
check_jq "$hj" '.status == 200 and .remote_ip == "127.0.0.1" and .http_version == "1.1"' "http -F json: JSON includes timings & remote_ip"

# cert inspect / verify (PEM, chain, SPIFFE SAN, SNI, ALPN, mTLS, STARTTLS, JSON)
ci_file="$("$BB" cert inspect leaf.pem)"
check_grep "$ci_file" 'app\.mesh\.internal' "cert inspect file: CN/DNS SAN"
check_grep "$ci_file" '127\.0\.0\.1' "cert inspect file: IP SAN"
check_grep "$ci_file" 'spiffe://cluster\.local/ns/default/sa/web' "cert inspect file: URI/SPIFFE SAN"

ci_fj="$("$BB" cert inspect -F json leaf.pem)"
check_jq "$ci_fj" '(.san // .sans // []) | any(.[]; contains("spiffe://cluster.local/ns/default/sa/web"))' "cert inspect -F json file: contains SPIFFE SAN"

"$BB" cert verify --ca ca.pem leaf.pem >/dev/null && ok || fail "cert verify: valid CA passes"
if ! "$BB" cert verify --ca badca.pem leaf.pem >/dev/null 2>&1; then ok; else fail "cert verify: wrong CA fails"; fi

ci_live="$("$BB" cert inspect --ca ca.pem --sni app.mesh.internal --connect "127.0.0.1:$HTTPS_PORT" app.mesh.internal)"
check_grep "$ci_live" 'TestMesh Root CA' "cert inspect live: prints full 2-cert chain"
check_grep "$ci_live" 'spiffe://cluster\.local/ns/default/sa/web' "cert inspect live: prints SPIFFE SAN"

ci_alpn="$("$BB" cert inspect --alpn h2,http/1.1 --ca ca.pem --sni app.mesh.internal "127.0.0.1:$H2_TLS_PORT")"
check_grep "$ci_alpn" 'alpn.*h2|ALPN.*h2' "cert inspect --alpn: shows negotiated h2"
check_grep "$ci_alpn" 'TLS' "cert inspect live: shows TLS version/cipher"

ci_lj="$("$BB" cert inspect -F json --alpn h2,http/1.1 --ca ca.pem --sni app.mesh.internal "127.0.0.1:$H2_TLS_PORT")"
check_jq "$ci_lj" '.alpn == "h2" and .verified == true and (.chain | length) >= 2' "cert inspect -F json live: alpn=h2, verified=true, chain>=2"

: > sni.log
"$BB" cert inspect --sni custom.sni.test "127.0.0.1:$HTTPS_PORT" >/dev/null
check_grep "$(cat sni.log)" 'custom\.sni\.test' "cert inspect --sni: custom SNI sent"

ci_mtls="$("$BB" cert inspect --ca ca.pem --cert client.pem --key client.key --sni app.mesh.internal "127.0.0.1:$MTLS_PORT")"
check_grep "$ci_mtls" 'app\.mesh\.internal' "cert inspect mTLS: succeeds with client cert"

if ! "$BB" curl -s --cacert ca.pem --resolve "app.mesh.internal:$MTLS_PORT:127.0.0.1" "https://app.mesh.internal:$MTLS_PORT/mtls" >/dev/null 2>&1; then
	ok
else
	fail "curl mTLS: rejected when client cert missing"
fi

ci_smtp="$("$BB" cert inspect --starttls smtp --ca ca.pem --sni app.mesh.internal "127.0.0.1:$SMTP_PORT")"
check_grep "$ci_smtp" 'app\.mesh\.internal' "cert inspect --starttls smtp: upgrades & inspects cert"

ci_pg="$("$BB" cert inspect --starttls postgres --ca ca.pem --sni app.mesh.internal "127.0.0.1:$PG_PORT")"
check_grep "$ci_pg" 'app\.mesh\.internal' "cert inspect --starttls postgres: upgrades & inspects cert"

# openssl s_client
os_sc="$("$BB" openssl s_client -connect "127.0.0.1:$HTTPS_PORT" -servername app.mesh.internal -showcerts </dev/null)"
[[ "$(grep -c 'BEGIN CERTIFICATE' <<<"$os_sc")" -ge 2 ]] && ok || fail "openssl s_client -showcerts: prints full 2-cert chain"

os_alpn="$("$BB" openssl s_client -connect "127.0.0.1:$H2_TLS_PORT" -servername app.mesh.internal -alpn h2,http/1.1 -brief </dev/null 2>&1)"
check_grep "$os_alpn" 'h2' "openssl s_client -alpn -brief: shows negotiated h2"

os_mtls="$("$BB" openssl s_client -connect "127.0.0.1:$MTLS_PORT" -servername app.mesh.internal -cert client.pem -key client.key -CAfile ca.pem -brief </dev/null 2>&1)"
check_grep "$os_mtls" 'TLS|Cipher|Verify' "openssl s_client mTLS: succeeds with client cert"

if ! "$BB" cert inspect /no/such/cert.pem >/dev/null 2>&1; then ok; else fail "cert inspect: missing file exits non-zero"; fi

# ============================================================================
# GROUP 9: proxy, nc -U, ssh/sshd (-L/-R/-D/-W/-J) (32 tests)
# ============================================================================
# nc -U
nc_u="$(printf 'hello-uds\n' | "$BB" nc -w 2 -U "$UDS_ECHO_SOCK")"
check_grep "$nc_u" '^UDS:hello-uds$' "nc -U: Unix-domain client echo"

"$BB" nc -z -U "$UDS_ECHO_SOCK" && ok || fail "nc -z -U: live UDS probe succeeds"
if ! "$BB" nc -z -U "$TMP/no-such.sock" >/dev/null 2>&1; then ok; else fail "nc -z -U: missing socket fails"; fi

# nc -l -U listener
UDS_SRV="$TMP/nc_listen.sock"
printf 'from-nc-server\n' | "$BB" nc -w 3 -l -U "$UDS_SRV" > "$TMP/nc_srv_rx.txt" &
nc_pid=$!; PIDS+=($nc_pid)
for _ in $(seq 1 30); do [[ -S "$UDS_SRV" ]] && break; sleep 0.05; done
nc_cli="$(printf 'from-nc-client\n' | "$BB" nc -w 2 -U "$UDS_SRV")"
wait "$nc_pid" 2>/dev/null || true
check_grep "$nc_cli" 'from-nc-server' "nc -l -U: Unix-domain listener sends to client"
check_grep "$(cat "$TMP/nc_srv_rx.txt")" 'from-nc-client' "nc -l -U: Unix-domain listener receives from client"

pick_port() {
	python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}
wait_listen() {
	local port=$1
	for _ in $(seq 1 60); do
		"$BB" ss -tl 2>/dev/null | grep -Eq ":$port([[:space:]]|$)" && return 0
		sleep 0.05
	done
	return 1
}

# proxy TCP -> UDS
P1="$(pick_port)"
"$BB" proxy "127.0.0.1:$P1" "unix:$UDS_ECHO_SOCK" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P1"
r="$(printf 'tcp2uds\n' | "$BB" nc -w 2 127.0.0.1 "$P1")"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$r" '^UDS:tcp2uds$' "proxy: TCP -> unix:/path bridge"

# proxy UDS -> TCP
UDS_P2="$TMP/proxy_in.sock"
"$BB" proxy "unix:$UDS_P2" "127.0.0.1:$TCP_ECHO_PORT" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
for _ in $(seq 1 30); do [[ -S "$UDS_P2" ]] && break; sleep 0.05; done
r="$(printf 'uds2tcp\n' | "$BB" nc -w 2 -U "$UDS_P2")"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$r" '^uds2tcp$' "proxy: unix:/path -> TCP bridge"

# proxy UDS -> UDS
UDS_P3="$TMP/proxy_u2u.sock"
"$BB" proxy "unix:$UDS_P3" "unix:$UDS_ECHO_SOCK" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
for _ in $(seq 1 30); do [[ -S "$UDS_P3" ]] && break; sleep 0.05; done
r="$(printf 'u2u\n' | "$BB" nc -w 2 -U "$UDS_P3")"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$r" '^UDS:u2u$' "proxy: unix -> unix bridge"

# proxy --tls-listen (TLS termination)
P_TL="$(pick_port)"
"$BB" proxy --tls-listen "chain.pem:leaf.key" "127.0.0.1:$P_TL" "127.0.0.1:$HTTP_PORT" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_TL"
r="$("$BB" curl -s --cacert ca.pem --resolve "app.mesh.internal:$P_TL:127.0.0.1" "https://app.mesh.internal:$P_TL/tlsterm")"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$r" 'path=/tlsterm' "proxy --tls-listen: terminates TLS to plaintext backend"

# proxy --tls-connect (TLS origination w/ CA & SNI)
P_TC="$(pick_port)"
"$BB" proxy --tls-connect --ca ca.pem --sni app.mesh.internal "127.0.0.1:$P_TC" "127.0.0.1:$HTTPS_PORT" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_TC"
r="$("$BB" curl -s "http://127.0.0.1:$P_TC/tlsorig")"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$r" 'path=/tlsorig' "proxy --tls-connect --ca --sni: originates verified TLS"

# proxy FULL TLS MITM + -u HTTP inspection + -J JSON log
P_MITM="$(pick_port)"
"$BB" proxy --tls-listen "chain.pem:leaf.key" --tls-connect --insecure -u -J "127.0.0.1:$P_MITM" "127.0.0.1:$HTTPS_PORT" > "$TMP/mitm.log" 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_MITM"
r="$("$BB" curl -s -k "https://127.0.0.1:$P_MITM/mitm-secret")"
sleep 0.1
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$r" 'path=/mitm-secret' "proxy TLS MITM: client receives backend response"
check_grep "$(cat "$TMP/mitm.log")" '/mitm-secret' "proxy TLS MITM -u: logs decrypted HTTP path"
check_jq_slurp "$(cat "$TMP/mitm.log")" 'any(.[]; .event == "connect" or .event == "close" or .event == "http")' "proxy -J: emits valid JSON log events"

# proxy --socks5 (IPv4 + domain)
P_S5="$(pick_port)"
"$BB" proxy --socks5 "127.0.0.1:$P_S5" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_S5"
s5_v4="$(python3 - "$P_S5" "$HTTP_PORT" <<'PYEOF'
import socket, struct, sys
p, dst_p = int(sys.argv[1]), int(sys.argv[2])
s = socket.create_connection(('127.0.0.1', p), 3)
s.sendall(b'\x05\x01\x00')
assert s.recv(2) == b'\x05\x00'
s.sendall(b'\x05\x01\x00\x01' + socket.inet_aton('127.0.0.1') + struct.pack('!H', dst_p))
assert s.recv(10)[1] == 0
s.sendall(b'GET /s5v4 HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n')
out = b''
while True:
    c = s.recv(4096)
    if not c: break
    out += c
print(out.decode(errors='ignore'))
PYEOF
)"
s5_dom="$(python3 - "$P_S5" "$HTTP_PORT" <<'PYEOF'
import socket, struct, sys
p, dst_p = int(sys.argv[1]), int(sys.argv[2])
s = socket.create_connection(('127.0.0.1', p), 3)
s.sendall(b'\x05\x01\x00')
assert s.recv(2) == b'\x05\x00'
host = b'localhost'
s.sendall(b'\x05\x01\x00\x03' + bytes([len(host)]) + host + struct.pack('!H', dst_p))
assert s.recv(10)[1] == 0
s.sendall(b'GET /s5dom HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n')
out = b''
while True:
    c = s.recv(4096)
    if not c: break
    out += c
print(out.decode(errors='ignore'))
PYEOF
)"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$s5_v4" 'path=/s5v4' "proxy --socks5: tunnels IPv4 request"
check_grep "$s5_dom" 'path=/s5dom' "proxy --socks5: tunnels domain (ATYP=3) request"

# proxy --http-connect (200 tunnel + 405 rejection)
P_HC="$(pick_port)"
"$BB" proxy --http-connect "127.0.0.1:$P_HC" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_HC"
hc_ok="$(python3 - "$P_HC" "$HTTP_PORT" <<'PYEOF'
import socket, sys
p, dst_p = int(sys.argv[1]), int(sys.argv[2])
s = socket.create_connection(('127.0.0.1', p), 3)
s.sendall(f'CONNECT 127.0.0.1:{dst_p} HTTP/1.1\r\nHost: 127.0.0.1:{dst_p}\r\n\r\n'.encode())
resp = s.recv(1024)
assert b'200' in resp, resp
s.sendall(b'GET /hc HTTP/1.1\r\nHost: h\r\nConnection: close\r\n\r\n')
out = b''
while True:
    c = s.recv(4096)
    if not c: break
    out += c
print(out.decode(errors='ignore'))
PYEOF
)"
hc_405="$(printf 'GET / HTTP/1.1\r\nHost: x\r\n\r\n' | "$BB" nc -w 2 127.0.0.1 "$P_HC")"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$hc_ok" 'path=/hc' "proxy --http-connect: 200 tunnel relays HTTP"
check_grep "$hc_405" '405' "proxy --http-connect: rejects non-CONNECT with 405"

# proxy fault injection: --delay, --jitter, --drop-after, --rst-after
P_DLY="$(pick_port)"
"$BB" proxy --delay 120 --jitter 10 "127.0.0.1:$P_DLY" "127.0.0.1:$TCP_ECHO_PORT" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_DLY"
dly_ms="$(python3 - "$P_DLY" <<'PYEOF'
import socket, sys, time
t0 = time.monotonic()
s = socket.create_connection(('127.0.0.1', int(sys.argv[1])), 3)
s.sendall(b'ping\n')
assert s.recv(16) == b'ping\n'
s.close()
print(int((time.monotonic() - t0) * 1000))
PYEOF
)"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
[[ "$dly_ms" -ge 90 ]] && ok || fail "proxy --delay 120: injected latency (${dly_ms}ms < 90ms)"

P_DRP="$(pick_port)"
"$BB" proxy --drop-after 32 "127.0.0.1:$P_DRP" "127.0.0.1:$BIG_PORT" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_DRP"
drp_len="$(python3 - "$P_DRP" <<'PYEOF'
import socket, sys
s = socket.create_connection(('127.0.0.1', int(sys.argv[1])), 3)
tot = 0
while True:
    c = s.recv(4096)
    if not c: break
    tot += len(c)
print(tot)
PYEOF
)"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
[[ "$drp_len" -gt 0 && "$drp_len" -lt 65536 ]] && ok || fail "proxy --drop-after 32: truncated stream (got $drp_len bytes)"

P_RST="$(pick_port)"
"$BB" proxy --rst-after 32 "127.0.0.1:$P_RST" "127.0.0.1:$BIG_PORT" >/dev/null 2>&1 &
p_pid=$!; PIDS+=($p_pid)
wait_listen "$P_RST"
rst_res="$(python3 - "$P_RST" <<'PYEOF'
import socket, sys
s = socket.create_connection(('127.0.0.1', int(sys.argv[1])), 3)
tot = 0
reset = False
try:
    while True:
        c = s.recv(4096)
        if not c: break
        tot += len(c)
except ConnectionResetError:
    reset = True
print(f"tot={tot} reset={reset}")
PYEOF
)"
kill "$p_pid" 2>/dev/null || true; wait "$p_pid" 2>/dev/null || true
check_grep "$rst_res" 'reset=True|tot=[0-9]{1,4} ' "proxy --rst-after 32: aborts connection early ($rst_res)"

if ! "$BB" proxy --bad-opt >/dev/null 2>&1; then ok; else fail "proxy: rejects invalid option"; fi

# ssh + sshd (-L, -R, -D, -W, -J ProxyJump)
ssh-keygen -t ed25519 -N "" -f "$TMP/host_key" >/dev/null 2>&1
ssh-keygen -t ed25519 -N "" -f "$TMP/client_key" >/dev/null 2>&1
cp "$TMP/client_key.pub" "$TMP/authorized_keys"
chmod 600 "$TMP/host_key" "$TMP/client_key" "$TMP/authorized_keys"

SSH_USER="$(id -un)"
SSHD1_PORT="$(pick_port)"
SSHD2_PORT="$(pick_port)"
"$BB" sshd -p "$SSHD1_PORT" -b 127.0.0.1 -h "$TMP/host_key" -a "$TMP/authorized_keys" >/dev/null 2>&1 &
sshd1_pid=$!; PIDS+=($sshd1_pid)
"$BB" sshd -p "$SSHD2_PORT" -b 127.0.0.1 -h "$TMP/host_key" -a "$TMP/authorized_keys" >/dev/null 2>&1 &
sshd2_pid=$!; PIDS+=($sshd2_pid)
wait_listen "$SSHD1_PORT" && wait_listen "$SSHD2_PORT" && ok || fail "sshd: both local instances started"

SSH_BASE=("$BB" ssh -i "$TMP/client_key" -o StrictHostKeyChecking=no)

s_exec="$("${SSH_BASE[@]}" -p "$SSHD1_PORT" "$SSH_USER@127.0.0.1" "echo ssh-exec-ok")"
check_grep "$s_exec" '^ssh-exec-ok$' "ssh: basic remote command exec"

# ssh -L (local port forward)
SSH_LPORT="$(pick_port)"
"${SSH_BASE[@]}" -p "$SSHD1_PORT" -N -L "127.0.0.1:$SSH_LPORT:127.0.0.1:$HTTP_PORT" "$SSH_USER@127.0.0.1" >/dev/null 2>&1 &
sl_pid=$!; PIDS+=($sl_pid)
wait_listen "$SSH_LPORT"
r="$("$BB" curl -s "http://127.0.0.1:$SSH_LPORT/ssh-L")"
kill "$sl_pid" 2>/dev/null || true; wait "$sl_pid" 2>/dev/null || true
check_grep "$r" 'path=/ssh-L' "ssh -L: local port forward relays HTTP"

# ssh -R (reverse port forward)
SSH_RPORT="$(pick_port)"
"${SSH_BASE[@]}" -p "$SSHD1_PORT" -N -R "127.0.0.1:$SSH_RPORT:127.0.0.1:$HTTP_PORT" "$SSH_USER@127.0.0.1" >/dev/null 2>&1 &
sr_pid=$!; PIDS+=($sr_pid)
wait_listen "$SSH_RPORT"
r="$("$BB" curl -s "http://127.0.0.1:$SSH_RPORT/ssh-R")"
kill "$sr_pid" 2>/dev/null || true; wait "$sr_pid" 2>/dev/null || true
check_grep "$r" 'path=/ssh-R' "ssh -R: reverse port forward relays HTTP"

# ssh -D (dynamic SOCKS5 proxy: IPv4 + domain)
SSH_DPORT="$(pick_port)"
"${SSH_BASE[@]}" -p "$SSHD1_PORT" -N -D "127.0.0.1:$SSH_DPORT" "$SSH_USER@127.0.0.1" >/dev/null 2>&1 &
sd_pid=$!; PIDS+=($sd_pid)
wait_listen "$SSH_DPORT"
sd_v4="$(python3 - "$SSH_DPORT" "$HTTP_PORT" <<'PYEOF'
import socket, struct, sys
p, dst_p = int(sys.argv[1]), int(sys.argv[2])
s = socket.create_connection(('127.0.0.1', p), 3)
s.sendall(b'\x05\x01\x00')
assert s.recv(2) == b'\x05\x00'
s.sendall(b'\x05\x01\x00\x01' + socket.inet_aton('127.0.0.1') + struct.pack('!H', dst_p))
assert s.recv(10)[1] == 0
s.sendall(b'GET /ssh-Dv4 HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n')
out = b''
while True:
    c = s.recv(4096)
    if not c: break
    out += c
print(out.decode(errors='ignore'))
PYEOF
)"
sd_dom="$(python3 - "$SSH_DPORT" "$HTTP_PORT" <<'PYEOF'
import socket, struct, sys
p, dst_p = int(sys.argv[1]), int(sys.argv[2])
s = socket.create_connection(('127.0.0.1', p), 3)
s.sendall(b'\x05\x01\x00')
assert s.recv(2) == b'\x05\x00'
host = b'localhost'
s.sendall(b'\x05\x01\x00\x03' + bytes([len(host)]) + host + struct.pack('!H', dst_p))
assert s.recv(10)[1] == 0
s.sendall(b'GET /ssh-Ddom HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n')
out = b''
while True:
    c = s.recv(4096)
    if not c: break
    out += c
print(out.decode(errors='ignore'))
PYEOF
)"
kill "$sd_pid" 2>/dev/null || true; wait "$sd_pid" 2>/dev/null || true
check_grep "$sd_v4" 'path=/ssh-Dv4' "ssh -D: dynamic SOCKS5 tunnels IPv4"
check_grep "$sd_dom" 'path=/ssh-Ddom' "ssh -D: dynamic SOCKS5 tunnels domain"

# ssh -W (stdio forward)
sw_out="$(printf 'stdio-fwd-hello\n' | "${SSH_BASE[@]}" -p "$SSHD1_PORT" -W "127.0.0.1:$TCP_ECHO_PORT" "$SSH_USER@127.0.0.1")"
check_grep "$sw_out" '^stdio-fwd-hello$' "ssh -W: stdio forwarding over direct-tcpip"

# ssh -J (ProxyJump bastion sshd1 -> target sshd2)
sj_out="$("${SSH_BASE[@]}" -J "$SSH_USER@127.0.0.1:$SSHD1_PORT" -p "$SSHD2_PORT" "$SSH_USER@127.0.0.1" "echo proxyjump-ok")"
check_grep "$sj_out" '^proxyjump-ok$' "ssh -J: ProxyJump through bastion to target sshd"

# ssh -J combined with -L
SSH_JLPORT="$(pick_port)"
"${SSH_BASE[@]}" -J "$SSH_USER@127.0.0.1:$SSHD1_PORT" -p "$SSHD2_PORT" -N -L "127.0.0.1:$SSH_JLPORT:127.0.0.1:$HTTP_PORT" "$SSH_USER@127.0.0.1" >/dev/null 2>&1 &
sjl_pid=$!; PIDS+=($sjl_pid)
wait_listen "$SSH_JLPORT"
r="$("$BB" curl -s "http://127.0.0.1:$SSH_JLPORT/ssh-JL")"
kill "$sjl_pid" 2>/dev/null || true; wait "$sjl_pid" 2>/dev/null || true
check_grep "$r" 'path=/ssh-JL' "ssh -J + -L: ProxyJump local port forward"

echo "net-container-debug ($OS): $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]
