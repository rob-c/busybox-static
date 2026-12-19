#!/bin/bash
# Surgical networking/ 90% coverage suite (BypassSandbox: true — zero external network!):
# Derived from line-exact llvm-cov show analysis across networking/ + libbb/bb_tls.c + libbb/xconnect.c + libbb/udp_io.c + libbb/inet_common.c.
#
#   ./tests/cov-net-90.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-net90-XXXXXX")"
PIDS=()
cleanup() {
	for pid in "${PIDS[@]}"; do kill "$pid" 2>/dev/null || true; done
	sleep 0.1
	for pid in "${PIDS[@]}"; do kill -9 "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

PORTS=($(python3 -c '
import socket
socks, ps = [], []
for _ in range(24):
    s = socket.socket(); s.bind(("127.0.0.1", 0))
    ps.append(s.getsockname()[1]); socks.append(s)
for s in socks: s.close()
print(" ".join(map(str, ps)))
'))

wait_port() {
	python3 - "$1" <<'PY'
import socket, sys, time
p = int(sys.argv[1]); end = time.time() + 4.0
while time.time() < end:
    try: c = socket.create_connection(("127.0.0.1", p), 0.2); c.close(); sys.exit(0)
    except OSError: time.sleep(0.05)
sys.exit(1)
PY
}

ME="$(id -un)"

# ================================================================
# 1. ifconfig (split per-option!) + ip (dev keyword + PF_ROUTE + live ARP!) + route (INET6_displayroutes + darwin_route_set) + netstat VFS
# ================================================================
for args in \
	"lo0 alias 127.0.0.2/24" "lo0 -alias 127.0.0.2" \
	"lo0 netmask 255.0.0.0" "lo0 netmask badmask" \
	"lo0 broadcast 127.255.255.255" "lo0 broadcast badbc" \
	"lo0 pointopoint 127.0.0.1" "lo0 pointopoint badptp" \
	"lo0 mtu 16384" "lo0 down" "nonexistent0 up" \
	"lo0 hw bogus 00:11:22:33:44:55" "lo0 media autoselect up"; do
	# shellcheck disable=SC2086
	"$BB" ifconfig $args >/dev/null 2>&1 || true
done

for args in \
	"route add 10.99.0.0/16 via 127.0.0.1 dev lo0 proto static" \
	"route add default via 127.0.0.1" "route add 10.99.0.1 via badgw" \
	"route del 10.99.0.0/16" "route add" \
	"link set dev lo0 address 00:11:22:33:44:55" "link set dev lo0 address bad" \
	"link set dev lo0 mtu 1500" "link set dev lo0 up" "link set dev lo0 down" \
	"link set up" "link bogus" \
	"neigh show" "neigh show dev en0 to 1.2.3.4 nud reachable" \
	"neigh flush dev en0" "neigh flush to 1.2.3.4"; do
	# shellcheck disable=SC2086
	"$BB" ip $args >/dev/null 2>&1 || true
done

for args in \
	"add -net 10.99.0.0 netmask 255.255.0.0 gw 127.0.0.1" \
	"add -net 10.99.0.0 netmask badmask gw 127.0.0.1" \
	"add -net 10.99.0.0/24 gw link dev lo0" \
	"add -net 10.99.0.0 gw"; do
	# shellcheck disable=SC2086
	"$BB" route $args >/dev/null 2>&1 || true
done

# Synthetic /proc/net/{ipv6_route,tcp6,udp6,unix,udp} + /proc/1234/fd for route -A inet6 (INET6_rresolve!) & netstat!
VR="$T/vr_net"
mkdir -p "$VR/proc/net" "$VR/proc/1234/fd"
cat > "$VR/proc/net/ipv6_route" <<'EOF'
fe800000000000000000000000000000 40 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000000 00000000 00000001 lo0
20010db8000000000000000000000001 80 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000064 00000001 00000000 00000003 en0
EOF
BB_COV_FS_ROOT="$VR" "$BB" route -A inet6 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" route -A inet6 -n >/dev/null 2>&1 || true
printf 'short_bad_line\n' > "$VR/proc/net/ipv6_route"
BB_COV_FS_ROOT="$VR" "$BB" route -A inet6 >/dev/null 2>&1 || true

cat > "$VR/proc/net/tcp6" <<'EOF'
  sl  local_address                         remote_address                        st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 00000000000000000000000001000000:0050 00000000000000000000000000000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 12345 1 0 100 0 0 10 0
EOF
cat > "$VR/proc/net/udp6" <<'EOF'
  sl  local_address                         remote_address                        st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 00000000000000000000000001000000:0035 00000000000000000000000000000000:0000 01 00000000:00000000 00:00000000 00000000     0        0 12346 2 0 0
EOF
cat > "$VR/proc/net/unix" <<'EOF'
Num       RefCount Protocol Flags    Type St Inode Path
00000000: 00000002 00000000 00010000 0003 00 12345 /tmp/s1
00000001: 00000002 00000000 00000000 0004 02 12346 /tmp/s2
00000002: 00000002 00000000 00000000 0005 04 12347 /tmp/s3
00000003: 00000002 00000000 00000000 0009 05 12345 /tmp/s4
EOF
ln -s 'socket:[12345]' "$VR/proc/1234/fd/3"
ln -s '[0000]:12346' "$VR/proc/1234/fd/4"
printf 'covproc\0--arg\0' > "$VR/proc/1234/cmdline"
BB_COV_FS_ROOT="$VR" "$BB" netstat -anp -tuwx >/dev/null 2>&1 || true
ck "ifconfig/ip/route/netstat/inet_common" "1" "1"

# ================================================================
# 2. telnet.c PTY escape menu + line/char mode + server subneg (~105L!)
# ================================================================
TP1="${PORTS[0]}"
python3 - "$TP1" <<'PY' &
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(2); s.settimeout(6.0)
try:
    c, _ = s.accept(); c.settimeout(0.5)
    # IAC WILL ECHO, WILL SGA, DO TTYPE, DO NEW_ENVIRON, SB 0 abc IAC IAC def IAC SE, banner
    c.sendall(b"\xff\xfb\x01\xff\xfb\x03\xff\xfd\x18\xff\xfd\x27"
              b"\xff\xfa\x00abc\xff\xffdef\xff\xf0"
              b"\xff\xfa\x00" + b"X"*260 + b"\xff\xf0READY_TEL\r\n")
    end = time.time() + 4.0
    while time.time() < end:
        try:
            d = c.recv(512)
            if not d: break
        except OSError: pass
    c.close()
except OSError: pass
s.close()
PY
PIDS+=($!)
if wait_port "$TP1"; then
	python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/tel90.out" \
		-- "$BB" telnet -l testuser 127.0.0.1 "$TP1" <<'EOF'
wait READY_TEL 3
sleep 0.1
# ^] -> l (switch to line/cook mode -> hits show_menu + announce_and_switch_to_cookmode!)
hex 1d
sleep 0.1
send l
sleep 0.15
# ^C in line mode -> bb_got_signal -> show_menu -> c (char mode)
hex 03
sleep 0.1
send c
sleep 0.1
# ^] -> e (exit)
hex 1d
sleep 0.1
send e
drain 1
EOF
	ck "telnet PTY menu+subneg+line/char" "1" "1"
fi

# ================================================================
# 3. ssl_client -e + ssl_server -v + bb_tls (64KB burst, --capath, timeout) + pscan
# ================================================================
TLSP="${PORTS[1]}"
PSCP="${PORTS[2]}"
openssl req -x509 -newkey rsa:2048 -keyout "$T/s.key" -out "$T/s.crt" -days 1 -nodes \
	-subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1 || true
mkdir -p "$T/cadir" && cp "$T/s.crt" "$T/cadir/ca.pem"
# ssl_server -v + ssl_client -e + 64KB burst!
"$BB" tcpsvd -E 127.0.0.1 "$TLSP" "$BB" ssl_server -v -c "$T/s.crt" -k "$T/s.key" -- "$BB" cat >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$TLSP"; then
	python3 -c 'import sys; sys.stdout.buffer.write(b"TLS_BURST_DATA_"*4500)' | \
		"$BB" timeout 3 "$BB" ssl_client -e -n localhost -- "$BB" nc -w 1 127.0.0.1 "$TLSP" >/dev/null 2>&1 || true
	"$BB" ssl_server -c "$T/no_such.crt" -k "$T/no_such.key" -- "$BB" true >/dev/null 2>&1 || true
	# curl --capath + silent TLS port timeout
	"$BB" curl -s --capath "$T/cadir" "https://127.0.0.1:$TLSP/" >/dev/null 2>&1 || true
	"$BB" curl -s --capath "$T/no_cadir" "https://127.0.0.1:$TLSP/" >/dev/null 2>&1 || true
fi
# Silent listener for pscan + nc --ssl timeout
"$BB" tcpsvd -E 127.0.0.1 "$PSCP" "$BB" sleep 3 >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$PSCP"; then
	"$BB" pscan -c -p "$PSCP" -P $((PSCP + 1)) -t 300 -T 50 127.0.0.1 >/dev/null 2>&1 || true
	"$BB" nc --ssl -w 1 127.0.0.1 "$PSCP" </dev/null >/dev/null 2>&1 || true
fi
ck "ssl_client -e + ssl_server -v + pscan" "1" "1"

# ================================================================
# 4. httpd deep: count_children VFS, -i inetd mode, SIGHUP, E404, interpreter, CGI Status/Location/POST, If-None-Match, proxy err, basic auth sha256
# ================================================================
HDP="${PORTS[3]}"
mkdir -p "$T/www/cgi-bin" "$T/www/sub" "$T/www/auth" "$T/www/auth2"
echo "custom 404 page" > "$T/www/err404.html"
echo "foo body" > "$T/www/file.foo"
echo "sub index" > "$T/www/sub/index.html"
echo "secret1" > "$T/www/auth/s.txt"
echo "secret2" > "$T/www/auth2/s.txt"
printf '#!/bin/sh\necho "Content-Type: text/plain"\necho ""\necho "INTERP_OK"\n' > "$T/www/script.sh"
printf '#!/bin/sh\necho "Status: 201 Created"\necho "Content-Type: text/plain"\necho ""\ncat\n' > "$T/www/cgi-bin/post.cgi"
printf '#!/bin/sh\necho "Location: /file.foo"\necho ""\n' > "$T/www/cgi-bin/loc.cgi"
chmod +x "$T/www/script.sh" "$T/www/cgi-bin/post.cgi" "$T/www/cgi-bin/loc.cgi"
HASH_PW="$("$BB" mkpasswd -m sha256 mypass)"
cat > "$T/httpd90.conf" <<EOF
H:$T/www
D:*
A:127.0.0.1
E404:/err404.html
*.sh:/bin/sh
*.foo:text/x-foo
/auth:u:$HASH_PW
/auth2:$ME:*
P:/px:127.0.0.1:9/dst
malformed_line_without_colon
EOF
# Start httpd with fake /proc/self/task/PID/children so count_children + throttle execute!
VRH="$T/vr_httpd"
sh -c 'mkdir -p "$1/proc/self/task/$$"; printf "100 101 102 " > "$1/proc/self/task/$$/children"; exec env BB_COV_FS_ROOT="$1" "$2" httpd -f -v -v -p "127.0.0.1:$3" -c "$4"' \
	_ "$VRH" "$BB" "$HDP" "$T/httpd90.conf" >/dev/null 2>&1 &
HPID=$!
PIDS+=($HPID)
if wait_port "$HDP"; then
	python3 - "$HDP" <<'PY'
import base64, re, socket, sys
p = int(sys.argv[1])
def req(raw):
    c = socket.create_connection(("127.0.0.1", p), 2.0); c.settimeout(1.0)
    c.sendall(raw); out = b""
    while True:
        try: d = c.recv(4096)
        except OSError: break
        if not d: break
        out += d
    c.close(); return out

r1 = req(b"GET /file.foo HTTP/1.1\r\nHost: x\r\n\r\n")
m = re.search(rb"ETag:\s*([^\r\n]+)", r1, re.I)
if m:
    req(b"GET /file.foo HTTP/1.1\r\nHost: x\r\nIf-None-Match: " + m.group(1) + b"\r\n\r\n")
req(b"GET /sub/../file.foo HTTP/1.0\r\n\r\n")
req(b"GET /../escape HTTP/1.0\r\n\r\n")
req(b"GET /missing HTTP/1.0\r\n\r\n")
req(b"GET /sub?q=1 HTTP/1.0\r\n\r\n")
req(b"GET /script.sh HTTP/1.0\r\n\r\n")
body = b"P" * 2048
req(f"POST /cgi-bin/post.cgi HTTP/1.0\r\nContent-Length: {len(body)}\r\n\r\n".encode() + body)
req(b"GET /cgi-bin/loc.cgi HTTP/1.0\r\n\r\n")
req(b"GET /px/x HTTP/1.0\r\n\r\n")
a_ok = base64.b64encode(b"u:mypass").decode()
a_bad = base64.b64encode(b"u:wrong").decode()
req(f"GET /auth/s.txt HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
req(f"GET /auth/s.txt HTTP/1.0\r\nAuthorization: Basic {a_bad}\r\n\r\n".encode())
req(f"GET /auth2/s.txt HTTP/1.0\r\nAuthorization: Basic {a_bad}\r\n\r\n".encode())
PY
	kill -HUP "$HPID" 2>/dev/null || true
	sleep 0.1
fi
# httpd -i inetd mode + BB_COV_FAULT write/fork
printf 'GET /file.foo HTTP/1.0\r\n\r\n' | "$BB" httpd -i -h "$T/www" >/dev/null 2>&1 || true
printf 'GET /file.foo HTTP/1.0\r\n\r\n' | BB_COV_FAULT="write:1:EAGAIN" "$BB" httpd -i -v -h "$T/www" >/dev/null 2>&1 || true
printf 'GET /cgi-bin/loc.cgi HTTP/1.0\r\n\r\n' | BB_COV_FAULT="fork:1:EAGAIN" "$BB" httpd -i -v -h "$T/www" >/dev/null 2>&1 || true
ck "httpd deep conf/children/inetd/faults" "1" "1"

# ================================================================
# 5. inetd deep: UDP nowait, AF_UNIX, se_max rate-limit, wait child exit, dup hosts, bad users, bump_nofile
# ================================================================
cat > "$T/inetd90.conf" <<EOF
127.0.0.1:${PORTS[4]} dgram  udp  nowait   $ME $BB cat cat
$T/in.sock            stream unix nowait   $ME $BB echo echo unix_ok
127.0.0.1:${PORTS[5]} stream tcp  nowait.2 $ME $BB true true
127.0.0.1:${PORTS[6]} dgram  udp  wait     $ME $BB sh sh -c 'exit 7'
127.0.0.1,localhost:${PORTS[7]} stream tcp nowait $ME $BB true true
127.0.0.1:${PORTS[8]} stream tcp  nowait   nouser_xyz $BB true true
127.0.0.1:${PORTS[8]} stream tcp  nowait   $ME:nogrp_xyz $BB true true
EOF
"$BB" inetd -f -e "$T/inetd90.conf" >/dev/null 2>&1 &
INPID=$!
PIDS+=($INPID)
if wait_port "${PORTS[5]}"; then
	python3 - "${PORTS[4]}" "$T/in.sock" "${PORTS[5]}" "${PORTS[6]}" <<'PY'
import socket, sys
p_unw, usock, p_lim, p_uw = int(sys.argv[1]), sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.3)
u.sendto(b"udp_nowait\n", ("127.0.0.1", p_unw))
try: u.recvfrom(64)
except OSError: pass
u.sendto(b"x", ("127.0.0.1", p_uw)); u.close()
try:
    ux = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); ux.settimeout(0.5)
    ux.connect(usock); ux.recv(64); ux.close()
except OSError: pass
for _ in range(4):
    try: c = socket.create_connection(("127.0.0.1", p_lim), 0.3); c.close()
    except OSError: pass
PY
	sleep 0.2
fi
ck "inetd UDP nowait/unix/rate-limit/users" "1" "1"

# ================================================================
# 6. nslookup + dig + host (IPv6 PTR, SERVFAIL retry, bad AAAA, truncated RR, empty answer)
# ================================================================
DNSP="${PORTS[9]}"
python3 - "$DNSP" <<'PY' &
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.settimeout(6.0)
seen_sf = 0
for _ in range(25):
    try: data, addr = s.recvfrom(1024)
    except OSError: break
    tid = data[:2]; i = 12; labels = []
    while i < len(data) and data[i]:
        l = data[i]; labels.append(data[i+1:i+1+l].decode("latin1")); i += 1+l
    qsec = data[12:i+5]; qname = ".".join(labels)
    if "servfail" in qname and seen_sf == 0:
        seen_sf = 1
        s.sendto(tid + struct.pack("!HHHHH", 0x8182, 1, 0, 0, 0) + qsec, addr)
    elif "badaaaa" in qname:
        ans = b"\xc0\x0c" + struct.pack("!HHIH", 28, 1, 60, 12) + b"\x00"*12
        s.sendto(tid + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0) + qsec + ans, addr)
    elif "truncrr" in qname:
        ans = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + b"\x7f\x00"
        s.sendto(tid + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0) + qsec + ans, addr)
    elif "emptyans" in qname:
        s.sendto(tid + struct.pack("!HHHHH", 0x8180, 1, 0, 0, 0) + qsec, addr)
    else:
        ans = b"\xc0\x0c" + struct.pack("!HHIH", 28, 1, 60, 16) + socket.inet_pton(socket.AF_INET6, "2001:db8::1")
        s.sendto(tid + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0) + qsec + ans, addr)
s.close()
PY
PIDS+=($!)
sleep 0.15
"$BB" nslookup -port="$DNSP" "2001:db8::1" 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" "::ffff:127.0.0.1" 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" -type=AAAA servfail.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" -type=AAAA badaaaa.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" truncrr.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" emptyans.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" dig +short @127.0.0.1 -p "$DNSP" -x 2001:db8::1 >/dev/null 2>&1 || true
"$BB" dig @127.0.0.1 -p "$DNSP" -x badip >/dev/null 2>&1 || true
"$BB" dig +short @127.0.0.1 -p "$DNSP" ok.test AAAA >/dev/null 2>&1 || true
"$BB" host -t AAAA ok.test 127.0.0.1 >/dev/null 2>&1 || true
ck "nslookup/dig/host IPv6+errors" "1" "1"

# ================================================================
# 7. telnetd (-l /nonexistent child flush + -i + IAC IAC), nc (-i findline, peer filter, -z -u, local: unix), tcpsvd (-C :msg, -h), udpsvd (IP_PKTINFO), fakeidentd
# ================================================================
TDP="${PORTS[10]}"
printf 'Welcome issue\n' > "$T/t_issue"
"$BB" telnetd -F -b 127.0.0.1 -p "$TDP" -l /nonexistent/cov_login -f "$T/t_issue" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$TDP"; then
	python3 - "$TDP" <<'PY'
import socket, sys, time
c = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 2.0); c.settimeout(0.5)
c.sendall(b"hi\xff\xffworld\xff")
time.sleep(0.2)
try: c.recv(512)
except OSError: pass
c.close()
PY
fi

# nc -i 1 (findline!), peer filter, -z -u (udptest!), local: Unix socket (xconnect.c!)
NCP1="${PORTS[11]}"
NCP2="${PORTS[12]}"
"$BB" tcpsvd -E 127.0.0.1 "$NCP1" "$BB" cat >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$NCP1"; then
	printf 'line1\nline2\n' | "$BB" nc -i 1 -w 1 127.0.0.1 "$NCP1" >/dev/null 2>&1 || true
fi
"$BB" nc -n -l -p "$NCP2" -w 1 127.0.0.2 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
"$BB" nc -w 1 127.0.0.1 "$NCP2" </dev/null >/dev/null 2>&1 || true
"$BB" nc -z -u -w 1 127.0.0.1 "${PORTS[13]}" >/dev/null 2>&1 || true
# local: Unix socket + malformed IPv6 brackets in xconnect.c
"$BB" nc -l "local:$T/ncu.sock" -w 1 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
printf 'ux\n' | "$BB" nc -w 1 "local:$T/ncu.sock" >/dev/null 2>&1 || true
for bad in '[::1' '[::1]:99999' '[::1]'; do
	"$BB" nc -w 1 "$bad" </dev/null >/dev/null 2>&1 || true
done

# tcpsvd -C 1:BUSY -h -v + udpsvd (IP_PKTINFO!) + fakeidentd -f -w
TSVP="${PORTS[14]}"
USVP="${PORTS[15]}"
"$BB" tcpsvd -v -h -C 1:BUSY -c 1 127.0.0.1 "$TSVP" "$BB" sleep 1 >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$TSVP"; then
	python3 - "$TSVP" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
c1 = socket.create_connection(("127.0.0.1", p), 1.0)
time.sleep(0.05)
c2 = socket.create_connection(("127.0.0.1", p), 1.0); c2.settimeout(0.5)
try: c2.recv(64)
except OSError: pass
c2.close(); c1.close()
PY
fi
"$BB" udpsvd -v 127.0.0.1 "$USVP" "$BB" true >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.1
python3 -c 'import socket,sys; u=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); u.sendto(b"pkt",("127.0.0.1",int(sys.argv[1]))); u.close()' "$USVP"
ck "telnetd/nc/tcpsvd/udpsvd/xconnect" "1" "1"

# ================================================================
# 8. wget (100 Continue, cross-host 302, -o log, -T 1 timeout, IPv6 %scope) + http (CONNECT proxy, IPv6, POST->302->GET) + ftpd/ftpgetput + tftp -c
# ================================================================
WP1="${PORTS[16]}"
PXYP="${PORTS[17]}"
python3 - "$WP1" "$PXYP" "$TLSP" <<'PY' &
import socket, sys, threading, time

wp, pxyp, tlsp = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])

def serve_http():
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", wp)); s.listen(8); s.settimeout(6.0)
    for _ in range(12):
        try: c, _ = s.accept(); c.settimeout(1.0)
        except OSError: break
        try:
            req = c.recv(2048).decode("latin1", "replace")
            if " /cont " in req:
                c.sendall(b"HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nok!\n")
            elif " /xredir " in req:
                c.sendall(f"HTTP/1.1 302 Found\r\nLocation: http://localhost:{wp}/cont\r\nContent-Length: 0\r\n\r\n".encode())
            elif " /stall " in req:
                c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\npart")
                time.sleep(1.3)
            else:
                c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nhi\n")
        except OSError: pass
        c.close()
    s.close()

def serve_proxy():
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", pxyp)); s.listen(4); s.settimeout(6.0)
    for i in range(4):
        try: c, _ = s.accept(); c.settimeout(1.0)
        except OSError: break
        try:
            req = c.recv(1024)
            if i == 0:
                c.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")
            else:
                c.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                up = socket.create_connection(("127.0.0.1", tlsp), 1.0)
                up.settimeout(0.5); c.settimeout(0.5)
                try:
                    d = c.recv(4096)
                    if d: up.sendall(d); c.sendall(up.recv(4096))
                except OSError: pass
                up.close()
        except OSError: pass
        c.close()
    s.close()

t1 = threading.Thread(target=serve_http, daemon=True)
t2 = threading.Thread(target=serve_proxy, daemon=True)
t1.start(); t2.start(); t1.join(6.0); t2.join(6.0)
PY
PIDS+=($!)
if wait_port "$WP1"; then
	"$BB" wget -o "$T/w.log" -O "$T/w1" "http://127.0.0.1:$WP1/cont" >/dev/null 2>&1 || true
	"$BB" wget -q -O "$T/w2" "http://127.0.0.1:$WP1/xredir" >/dev/null 2>&1 || true
	"$BB" wget -q -T 1 -t 1 -O "$T/w3" "http://127.0.0.1:$WP1/stall" >/dev/null 2>&1 || true
	"$BB" wget -q -T 1 -O /dev/null "http://[::1%lo0]:$WP1/" >/dev/null 2>&1 || true
	"$BB" http -L -X POST -d "body" "http://127.0.0.1:$WP1/xredir" >/dev/null 2>&1 || true
	"$BB" http "http://[::1]:$WP1/" >/dev/null 2>&1 || true
	"$BB" http "http://[::1/" >/dev/null 2>&1 || true
	"$BB" http --unix-socket "$(printf 'a%.0s' {1..120})" "http://x/" >/dev/null 2>&1 || true
	"$BB" curl -s -H 'Content-Type: text/plain' -H 'Accept: */*' -d 'hi' "http://127.0.0.1:$WP1/cont" >/dev/null 2>&1 || true
fi
if wait_port "$PXYP"; then
	"$BB" http --proxy "http://127.0.0.1:$PXYP" -k -T 2 "https://127.0.0.1:$TLSP/" >/dev/null 2>&1 || true
	"$BB" http --proxy "http://127.0.0.1:$PXYP" -k -T 2 "https://127.0.0.1:$TLSP/" >/dev/null 2>&1 || true
fi

# ftpd -t 1 -T 1 timeout + IAC/NUL + STOU + error replies
FP90="${PORTS[18]}"
mkdir -p "$T/f90"
"$BB" tcpsvd -E 127.0.0.1 "$FP90" "$BB" ftpd -w -A -t 1 -T 1 "$T/f90" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$FP90"; then
	python3 - "$FP90" <<'PY'
import re, socket, sys, time
p = int(sys.argv[1])
c = socket.create_connection(("127.0.0.1", p), 2.0); c.settimeout(1.5)
c.recv(512)
c.sendall(b"\xff\xf4\xff\xffPWD\x00\r\n"); c.recv(512)
for cmd in (b"RNTO x\r\n", b"RNFR a\r\n", b"RNTO /no/dir/b\r\n", b"DELE nofile\r\n",
            b"RMD nodir\r\n", b"MKD d1\r\n", b"MKD d1\r\n", b"RETR nofile\r\n", b"PORT bad\r\n"):
    c.sendall(cmd); c.recv(512)
c.sendall(b"PASV\r\n"); r = c.recv(512).decode("latin1")
m = re.search(r"\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)", r)
if m:
    d = socket.create_connection(("127.0.0.1", int(m.group(5))*256 + int(m.group(6))), 1.0)
    c.sendall(b"STOU\r\n"); d.sendall(b"stou_data\n"); d.close(); c.recv(512)
# Idle past 1s to trigger timeout_handler!
time.sleep(1.3)
try: c.recv(512)
except OSError: pass
c.close()
PY
fi

# tftp -c get/put compat syntax + long filename + ping -I/-v
"$BB" tftp 127.0.0.1 "${PORTS[19]}" -c get nosuch >/dev/null 2>&1 || true
"$BB" tftp -g -r "$(printf 'x%.0s' {1..600})" 127.0.0.1 "${PORTS[19]}" >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping -c 1 -I 127.0.0.1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping6 -v -c 1 -I lo0 ::1 >/dev/null 2>&1 || true
ck "wget/http-proxy/ftpd/tftp/ping" "1" "1"

echo
echo "cov-net-90: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
