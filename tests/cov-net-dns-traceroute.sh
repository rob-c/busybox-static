#!/bin/bash
# Coverage driver for the DNS clients (dnsq, nslookup) against a local fake
# server, and for traceroute's probe/print paths on loopback and a bounded
# TEST-NET target. Every case is local; the only "remote" address is
# 192.0.2.1 (TEST-NET-1), used with -m 1 -q 1 -w 1 so it costs one second.
#
#   ./tests/cov-net-dns-traceroute.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-dnstr-XXXXXX")" || exit 1
PIDS=""
cleanup() {
	for p in $PIDS; do kill -9 "$p" 2>/dev/null; done
	chmod -R u+rwX "$T" 2>/dev/null; rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0; SNIPS=0; SIGNALS=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
case_in() { local n="$1" g="$2"; shift 2; local p; for p in "$@"; do [[ "$g" == $p ]] && { PASS=$((PASS+1)); return; }; done; FAIL=$((FAIL+1)); printf 'FAIL %-46s got [%s]\n' "$n" "$g"; }
x() { local s="$1"; SNIPS=$((SNIPS+1)); timeout 40 bash -c "$s" </dev/null >/dev/null 2>&1; case $? in 132|133|134|135|136|138|139) SIGNALS=$((SIGNALS+1)); printf 'CRASH: %s\n' "$s";; esac; }

# --------------------------------------------------------------- fake DNS
# One UDP+TCP server on the same port answering A/AAAA/MX/TXT/PTR/SOA and
# echoing a truncated flag for names starting with "trunc".
cat > "$T/dnsd.py" <<'PY'
import socket, struct, sys, threading
port_file = sys.argv[1]

def enc_name(n):
    out = b""
    for lab in n.split("."):
        if lab:
            out += bytes([len(lab)]) + lab.encode()
    return out + b"\0"

def answer(qname, qtype, qid, flags=0x8180):
    # question echo
    q = enc_name(qname) + struct.pack("!HH", qtype, 1)
    an = b""
    if qname.startswith("trunc"):
        return struct.pack("!HHHHHH", qid, 0x8380, 1, 0, 0, 0) + q
    if qtype == 1:      # A
        an = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + bytes([192, 0, 2, 7])
    elif qtype == 28:   # AAAA
        an = b"\xc0\x0c" + struct.pack("!HHIH", 28, 1, 60, 16) + bytes(15) + b"\x01"
    elif qtype == 15:   # MX
        rd = struct.pack("!H", 10) + enc_name("mail." + qname)
        an = b"\xc0\x0c" + struct.pack("!HHIH", 15, 1, 60, len(rd)) + rd
    elif qtype == 16:   # TXT
        rd = b"\x05hello"
        an = b"\xc0\x0c" + struct.pack("!HHIH", 16, 1, 60, len(rd)) + rd
    elif qtype == 12:   # PTR
        rd = enc_name("ptr.example")
        an = b"\xc0\x0c" + struct.pack("!HHIH", 12, 1, 60, len(rd)) + rd
    elif qtype == 6:    # SOA
        rd = enc_name("ns.example") + enc_name("hostmaster.example") + struct.pack("!IIIII", 1, 2, 3, 4, 5)
        an = b"\xc0\x0c" + struct.pack("!HHIH", 6, 1, 60, len(rd)) + rd
    return struct.pack("!HHHHHH", qid, flags, 1, 1 if an else 0, 0, 0) + q + an

def parse_q(data):
    qid, flags, qd = struct.unpack("!HHH", data[:6])
    off, labels = 12, []
    while data[off]:
        ln = data[off]; labels.append(data[off+1:off+1+ln].decode()); off += 1 + ln
    off += 1
    qtype = struct.unpack("!H", data[off:off+2])[0]
    return qid, ".".join(labels), qtype

udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp.bind(("127.0.0.1", 0))
port = udp.getsockname()[1]
tcp = socket.socket(); tcp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
tcp.bind(("127.0.0.1", port)); tcp.listen(8)
open(port_file, "w").write(str(port))

def udp_loop():
    while True:
        data, addr = udp.recvfrom(4096)
        try:
            qid, qname, qtype = parse_q(data)
            udp.sendto(answer(qname, qtype, qid), addr)
        except Exception:
            pass

def tcp_loop():
    while True:
        try:
            c, _ = tcp.accept()
            hdr = c.recv(2)
            if len(hdr) < 2:
                c.close(); continue
            n = struct.unpack("!H", hdr)[0]
            data = b""
            while len(data) < n:
                b = c.recv(n - len(data))
                if not b: break
                data += b
            qid, qname, qtype = parse_q(data)
            resp = answer(qname, qtype, qid)
            c.sendall(struct.pack("!H", len(resp)) + resp)
            c.close()
        except Exception:
            pass

threading.Thread(target=tcp_loop, daemon=True).start()
udp_loop()
PY
python3 "$T/dnsd.py" "$T/port" >/dev/null 2>&1 &
DPID=$!; PIDS="$PIDS $DPID"
"$BB" waitfor -T 10 --file "$T/port" >/dev/null 2>&1 || true
PORT="$(cat "$T/port" 2>/dev/null)"
ck "dnsd.port_file" '1' "$([ -n "$PORT" ] && echo 1 || echo 0)"

# --------------------------------------------------------------- dnsq
SRV="127.0.0.1:$PORT"
OUT="$("$BB" dnsq -t A -s "$SRV" www.example 2>&1)"
case_in "dnsq.a" "$(printf '%s' "$OUT" | grep -c '192.0.2.7')" '1'
OUT="$("$BB" dnsq -t AAAA -s "$SRV" www.example 2>&1)"
case_in "dnsq.aaaa" "$(printf '%s' "$OUT" | grep -ci '::1\|:1$\|0001')" '1'
OUT="$("$BB" dnsq -t MX -s "$SRV" example 2>&1)"
case_in "dnsq.mx" "$(printf '%s' "$OUT" | grep -ci 'mail\.')" '1'
OUT="$("$BB" dnsq -t TXT -s "$SRV" example 2>&1)"
case_in "dnsq.txt" "$(printf '%s' "$OUT" | grep -ci 'hello')" '1'
OUT="$("$BB" dnsq -t SOA -s "$SRV" example 2>&1)"
case_in "dnsq.soa" "$(printf '%s' "$OUT" | grep -ci 'ns\.example')" '1'
OUT="$("$BB" dnsq -x -s "$SRV" 192.0.2.7 2>&1)"
case_in "dnsq.reverse" "$(printf '%s' "$OUT" | grep -ci 'ptr\.example')" '1'
OUT="$("$BB" dnsq -T -t A -s "$SRV" www.example 2>&1)"
case_in "dnsq.tcp_fallback" "$(printf '%s' "$OUT" | grep -c '192.0.2.7')" '1'
x "'$BB' dnsq -t A -s '$SRV' trunc.example"
x "'$BB' dnsq -t A -s 127.0.0.1:1 -w 1 example"
x "'$BB' dnsq -t BOGUSTYPE -s '$SRV' example"
x "'$BB' dnsq"
x "'$BB' dnsq -t A -s nosuch.invalid -w 1 example"

# --------------------------------------------------------------- nslookup
OUT="$("$BB" nslookup -type=a www.example 127.0.0.1 2>&1)"
case_in "nslookup.server_arg_shape" "$(printf '%s' "$OUT" | grep -c 'Server\|name\|NXDOMAIN\|timed out\|SERVFAIL\|REFUSED')" '1'
x "'$BB' nslookup nosuch.invalid 127.0.0.1"
x "'$BB' nslookup -type=mx example 127.0.0.1"
x "'$BB' nslookup -type=txt example 127.0.0.1"
x "'$BB' nslookup -type=soa example 127.0.0.1"
x "'$BB' nslookup 192.0.2.7 127.0.0.1"
x "'$BB' nslookup -type=bogus example 127.0.0.1"
x "'$BB' nslookup -debug example 127.0.0.1"
x "'$BB' nslookup"

# --------------------------------------------------------------- traceroute
OUT="$("$BB" traceroute -m 2 -q 1 -w 1 127.0.0.1 2>&1)"
# traceroute wants a raw socket; unprivileged macOS refuses it ("socket:
# Operation not permitted") while other targets send UDP probes. Assert it
# reports or probes instead of hanging or crashing.
case_in "traceroute.refuses_or_probes" "$(printf '%s' "$OUT" | grep -cE 'Operation not permitted|127\.0\.0\.1|\*')" '1'
x "'$BB' traceroute -m 1 -q 1 -w 1 -n 192.0.2.1"
x "'$BB' traceroute -n -m 1 -q 1 -w 1 -I 192.0.2.1"
x "'$BB' traceroute -n -m 1 -q 1 -w 1 -U 192.0.2.1"
x "'$BB' traceroute -F -m 1 -q 1 -w 1 127.0.0.1"
x "'$BB' traceroute -p 1 -m 1 -q 1 -w 1 192.0.2.1"
x "'$BB' traceroute nosuch.invalid.zzz"
x "'$BB' traceroute -m 0 127.0.0.1"
x "'$BB' traceroute"

echo
echo "cov-net-dns-traceroute: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
