#!/bin/sh
# tests/wg-proxy-wrap.sh - Cross-platform tests for WireGuard TCP/SOCKS5/HTTP
# proxy, `wg listen --proxy`, `wg exec`/`run`/`wrap` guest & BusyBox shell
# wrapping, and proxy-aware `tree --scan`/`--ports` + `pscan` scanning.
#
# Runs 100% unprivileged (zero root, zero TUN) on Darwin, Linux, and FreeBSD.
set -u

BB="${1:-./build/darwin-arm64/busybox}"
if [ ! -x "$BB" ]; then
	echo "FATAL: busybox binary not found at $BB" >&2
	exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-wg-proxy.XXXXXX")"
WG_PID=""
SRV_PID=""
PXY_PID=""

cleanup() {
	for p in "$PXY_PID" "$WG_PID" "$SRV_PID"; do
		if [ -n "$p" ]; then
			kill "$p" 2>/dev/null || true
			wait "$p" 2>/dev/null || true
		fi
	done
	rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

pass() { PASS=$((PASS + 1)); printf "  PASS  %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  FAIL  %s\n" "$1"; }
check() {
	if eval "$2"; then pass "$1"; else fail "$1"; fi
}

echo "=== wg proxy / exec / scan tests ($BB) ==="

# 1. CLI help coverage
OUT="$("$BB" wg --help 2>&1 || true)"
check "wg --help documents proxy subcommand" 'echo "$OUT" | grep -q "proxy"'
check "wg --help documents exec subcommand"  'echo "$OUT" | grep -q "exec"'
check "wg --help documents --proxy flag"     'echo "$OUT" | grep -q -- "--proxy"'

OUT="$("$BB" tree --help 2>&1 || true)"
check "tree --help documents --proxy"        'echo "$OUT" | grep -q -- "--proxy"'
check "tree --help documents --wg"           'echo "$OUT" | grep -q -- "--wg"'

OUT="$("$BB" pscan --help 2>&1 || true)"
check "pscan --help documents -x proxy flag" 'echo "$OUT" | grep -q -- "-x "'

# 2. Launch local HTTP + SSH-banner + unused closed port via Python3
cat > "$TMP/servers.py" <<'PYEOF'
import socket, threading, sys, json

def handle_http(conn):
    try:
        data = b""
        conn.settimeout(2.0)
        while b"\r\n\r\n" not in data and len(data) < 4096:
            chunk = conn.recv(1024)
            if not chunk:
                break
            data += chunk
        body = b"hello-over-wireguard-payload\n"
        if data.startswith(b"HEAD "):
            resp = (
                b"HTTP/1.1 200 OK\r\n"
                b"Server: WGTestHTTP/1.0\r\n"
                b"X-WG-Target: secret-backend\r\n"
                b"Content-Length: " + str(len(body)).encode() + b"\r\n"
                b"Connection: close\r\n\r\n"
            )
        else:
            resp = (
                b"HTTP/1.1 200 OK\r\n"
                b"Server: WGTestHTTP/1.0\r\n"
                b"X-WG-Target: secret-backend\r\n"
                b"Content-Length: " + str(len(body)).encode() + b"\r\n"
                b"Connection: close\r\n\r\n" + body
            )
        conn.sendall(resp)
    except Exception:
        pass
    finally:
        conn.close()

def handle_ssh(conn):
    try:
        conn.settimeout(2.0)
        conn.sendall(b"SSH-2.0-WGProxyTest_1.0\r\n")
        data = conn.recv(256)
        if data:
            conn.sendall(b"ECHO:" + data)
    except Exception:
        pass
    finally:
        conn.close()

def serve(sock, fn):
    while True:
        try:
            c, _ = sock.accept()
            threading.Thread(target=fn, args=(c,), daemon=True).start()
        except Exception:
            break

hs = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
hs.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hs.bind(("127.0.0.1", 0))
hs.listen(64)
http_port = hs.getsockname()[1]

ss = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
ss.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ss.bind(("127.0.0.1", 0))
ss.listen(64)
ssh_port = ss.getsockname()[1]

# Allocate then close a TCP port for deterministic RST testing
cs = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
cs.bind(("127.0.0.1", 0))
closed_port = cs.getsockname()[1]
cs.close()

# Allocate a free UDP port for wg listen
us = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
us.bind(("127.0.0.1", 0))
wg_port = us.getsockname()[1]
us.close()

threading.Thread(target=serve, args=(hs, handle_http), daemon=True).start()
threading.Thread(target=serve, args=(ss, handle_ssh), daemon=True).start()

with open(sys.argv[1], "w") as f:
    f.write(f"HTTP_PORT={http_port}\nSSH_PORT={ssh_port}\nCLOSED_PORT={closed_port}\nWG_PORT={wg_port}\n")

threading.Event().wait(60)
PYEOF

python3 "$TMP/servers.py" "$TMP/ports.env" &
SRV_PID=$!
i=0
while [ ! -s "$TMP/ports.env" ] && [ "$i" -lt 40 ]; do
	sleep 0.1
	i=$((i + 1))
done
if [ ! -s "$TMP/ports.env" ]; then
	fail "test target servers started"
	echo "PASS=$PASS FAIL=$FAIL"
	exit 1
fi
. "$TMP/ports.env"
pass "test servers ready (http=$HTTP_PORT ssh=$SSH_PORT closed=$CLOSED_PORT wg_udp=$WG_PORT)"

# 3. Generate WireGuard keys & configs (with PSK)
SRV_PRIV="$("$BB" wg genkey)"
SRV_PUB="$("$BB" wg pubkey "$SRV_PRIV")"
CLI_PRIV="$("$BB" wg genkey)"
CLI_PUB="$("$BB" wg pubkey "$CLI_PRIV")"
PSK="$("$BB" wg genpsk)"
BAD_PRIV="$("$BB" wg genkey)"

cat > "$TMP/server.conf" <<EOF
[Interface]
PrivateKey = $SRV_PRIV
Address = 10.200.200.1/24

[Peer]
PublicKey = $CLI_PUB
PresharedKey = $PSK
EOF

cat > "$TMP/client.conf" <<EOF
[Interface]
PrivateKey = $CLI_PRIV
Address = 10.200.200.2/24

[Peer]
PublicKey = $SRV_PUB
PresharedKey = $PSK
Endpoint = 127.0.0.1:$WG_PORT
AllowedIPs = 0.0.0.0/0
EOF

cat > "$TMP/bad.conf" <<EOF
[Interface]
PrivateKey = $BAD_PRIV
Address = 10.200.200.3/24

[Peer]
PublicKey = $SRV_PUB
PresharedKey = $PSK
Endpoint = 127.0.0.1:$WG_PORT
EOF

# Start wg listen --echo --proxy
"$BB" wg listen -c "$TMP/server.conf" -l "127.0.0.1:$WG_PORT" --echo --proxy -s 55 2>"$TMP/wg_listen.log" &
WG_PID=$!
i=0
while ! grep -q "proxy=1" "$TMP/wg_listen.log" 2>/dev/null && [ "$i" -lt 40 ]; do
	sleep 0.1
	i=$((i + 1))
done
check "wg listen --echo --proxy started" 'grep -q "proxy=1" "$TMP/wg_listen.log"'

# 4. Start standalone `wg proxy -l 127.0.0.1:0 -J`
"$BB" wg proxy -c "$TMP/client.conf" -l 127.0.0.1:0 -J -s 45 >"$TMP/wg_proxy.json" 2>"$TMP/wg_proxy.log" &
PXY_PID=$!
i=0
while ! grep -q "wg proxy listening " "$TMP/wg_proxy.log" 2>/dev/null && [ "$i" -lt 40 ]; do
	sleep 0.1
	i=$((i + 1))
done
PXY_ADDR="$(sed -n 's/.*wg proxy listening \([^ ]*\).*/\1/p' "$TMP/wg_proxy.log" | head -n 1)"
check "wg proxy bound ephemeral port ($PXY_ADDR)" '[ -n "$PXY_ADDR" ]'
check "wg proxy -J emitted valid JSON ready object" 'python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"ok\"] is True and d[\"listen\"]==sys.argv[2]" "$TMP/wg_proxy.json" "$PXY_ADDR"'

PXY_PORT="${PXY_ADDR##*:}"

# 5. Direct SOCKS5 + HTTP CONNECT + plain HTTP forward tests through WG proxy
cat > "$TMP/proto_test.py" <<'PYEOF'
import socket, struct, sys

pxy_port = int(sys.argv[1])
http_port = int(sys.argv[2])
ssh_port = int(sys.argv[3])
closed_port = int(sys.argv[4])

def recv_exact(s, n):
    out = b""
    while len(out) < n:
        c = s.recv(n - len(out))
        if not c:
            break
        out += c
    return out

# Test A: SOCKS5 IPv4 CONNECT to SSH banner + bidirectional echo
s = socket.create_connection(("127.0.0.1", pxy_port), timeout=4)
s.sendall(b"\x05\x01\x00")
assert recv_exact(s, 2) == b"\x05\x00", "bad socks5 method"
s.sendall(b"\x05\x01\x00\x01" + socket.inet_aton("127.0.0.1") + struct.pack("!H", ssh_port))
rep = recv_exact(s, 10)
assert rep[:2] == b"\x05\x00", f"socks5 open failed: {rep!r}"
banner = s.recv(128)
assert b"SSH-2.0-WGProxyTest_1.0" in banner, f"bad ssh banner: {banner!r}"
s.sendall(b"ping-wg\n")
echo = s.recv(128)
assert b"ECHO:ping-wg" in echo, f"bad echo: {echo!r}"
s.close()
print("SOCKS5_IPV4_OK")

# Test B: SOCKS5 Domain (ATYP=3) CONNECT to localhost HTTP server
s = socket.create_connection(("127.0.0.1", pxy_port), timeout=4)
s.sendall(b"\x05\x01\x00")
assert recv_exact(s, 2) == b"\x05\x00"
dom = b"localhost"
s.sendall(b"\x05\x01\x00\x03" + bytes([len(dom)]) + dom + struct.pack("!H", http_port))
rep = recv_exact(s, 10)
assert rep[:2] == b"\x05\x00", f"socks5 domain failed: {rep!r}"
s.sendall(b"GET /dom HTTP/1.0\r\nHost: localhost\r\n\r\n")
body = b""
while True:
    c = s.recv(1024)
    if not c: break
    body += c
assert b"200 OK" in body and b"hello-over-wireguard-payload" in body, f"bad http body: {body!r}"
s.close()
print("SOCKS5_DOMAIN_OK")

# Test C: SOCKS5 Closed Port returns REP=0x05 (Connection Refused via WG TCP RST!)
s = socket.create_connection(("127.0.0.1", pxy_port), timeout=4)
s.sendall(b"\x05\x01\x00")
assert recv_exact(s, 2) == b"\x05\x00"
s.sendall(b"\x05\x01\x00\x01" + socket.inet_aton("127.0.0.1") + struct.pack("!H", closed_port))
rep = recv_exact(s, 10)
assert rep[:2] == b"\x05\x05", f"expected REP=0x05 for closed port, got {rep!r}"
s.close()
print("SOCKS5_RST_OK")

# Test D: HTTP CONNECT tunnel to SSH server
s = socket.create_connection(("127.0.0.1", pxy_port), timeout=4)
s.sendall(f"CONNECT 127.0.0.1:{ssh_port} HTTP/1.1\r\nHost: 127.0.0.1:{ssh_port}\r\n\r\n".encode())
hdr = b""
while b"\r\n\r\n" not in hdr:
    c = s.recv(256)
    if not c: break
    hdr += c
assert b"200 Connection Established" in hdr, f"bad CONNECT resp: {hdr!r}"
rest = hdr.split(b"\r\n\r\n", 1)[1]
if b"SSH-2.0-" not in rest:
    rest += s.recv(128)
assert b"SSH-2.0-WGProxyTest_1.0" in rest, f"bad CONNECT banner: {rest!r}"
s.sendall(b"connect-tunnel\n")
echo = s.recv(128)
assert b"ECHO:connect-tunnel" in echo, f"bad CONNECT echo: {echo!r}"
s.close()
print("HTTP_CONNECT_OK")

# Test E: Plain HTTP proxy forward (GET http://127.0.0.1:PORT/path HTTP/1.0)
s = socket.create_connection(("127.0.0.1", pxy_port), timeout=4)
s.sendall(f"GET http://127.0.0.1:{http_port}/plain HTTP/1.0\r\nHost: 127.0.0.1:{http_port}\r\n\r\n".encode())
body = b""
while True:
    c = s.recv(1024)
    if not c: break
    body += c
assert b"200 OK" in body and b"X-WG-Target: secret-backend" in body and b"hello-over-wireguard-payload" in body, f"bad plain HTTP proxy: {body!r}"
s.close()
print("HTTP_PLAIN_OK")
PYEOF

PROTO_OUT="$(python3 "$TMP/proto_test.py" "$PXY_PORT" "$HTTP_PORT" "$SSH_PORT" "$CLOSED_PORT" 2>&1)"
check "SOCKS5 IPv4 + bidirectional data over encrypted WG" 'echo "$PROTO_OUT" | grep -q "SOCKS5_IPV4_OK"'
check "SOCKS5 Domain (ATYP=3) HTTP GET over WG"          'echo "$PROTO_OUT" | grep -q "SOCKS5_DOMAIN_OK"'
check "SOCKS5 closed port returns REP=0x05 (TCP RST)"    'echo "$PROTO_OUT" | grep -q "SOCKS5_RST_OK"'
check "HTTP CONNECT tunnel over encrypted WG"            'echo "$PROTO_OUT" | grep -q "HTTP_CONNECT_OK"'
check "Plain HTTP proxy forward over encrypted WG"       'echo "$PROTO_OUT" | grep -q "HTTP_PLAIN_OK"'

# 6. Scanning through WG proxy with `tree --scan`, `tree --ports`, and `pscan`
SCAN_OUT="$("$BB" tree --scan --proxy "socks5://$PXY_ADDR" -p "$HTTP_PORT,$SSH_PORT,$CLOSED_PORT" -B 127.0.0.1)"
check "tree --scan --proxy finds HTTP open port"          'echo "$SCAN_OUT" | grep -q "${HTTP_PORT}/tcp"'
check "tree --scan --proxy finds SSH open port"           'echo "$SCAN_OUT" | grep -q "${SSH_PORT}/tcp"'
check "tree --scan --proxy excludes closed port"          '! echo "$SCAN_OUT" | grep -q "${CLOSED_PORT}/tcp"'
check "tree --scan --proxy -B grabs passive SSH banner"   'echo "$SCAN_OUT" | grep -q "SSH-2.0-WGProxyTest_1.0"'
check "tree --scan --proxy -B grabs active HTTP banner"   'echo "$SCAN_OUT" | grep -q "HTTP/1.1 200"'
check "tree --scan --proxy annotates via proxy"           'echo "$SCAN_OUT" | grep -q "via socks5://"'

SCAN_JSON="$("$BB" tree --scan --proxy "$PXY_ADDR" -p "$HTTP_PORT,$SSH_PORT" -J 127.0.0.1)"
check "tree --scan --proxy -J emits valid JSON with both ports" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); s=json.dumps(d); assert sys.argv[2] in s and sys.argv[3] in s" "$SCAN_JSON" "${HTTP_PORT}/tcp" "${SSH_PORT}/tcp"'

RST_OUT="$("$BB" tree --scan --proxy "$PXY_ADDR" -p "$CLOSED_PORT" 127.0.0.1)"
check "tree --scan --proxy detects live host via TCP RST" 'echo "$RST_OUT" | grep -q "up (no open ports)"'

CIDR_OUT="$("$BB" tree --scan --proxy "$PXY_ADDR" -p "$HTTP_PORT,$CLOSED_PORT" -t 700 127.0.0.0/30)"
check "tree --scan --proxy CIDR discovers 127.0.0.1"      'echo "$CIDR_OUT" | grep -q "127.0.0.1"'
check "tree --scan --proxy CIDR finds open HTTP port"     'echo "$CIDR_OUT" | grep -q "${HTTP_PORT}/tcp"'

PORTS_OUT="$("$BB" tree --ports --proxy "$PXY_ADDR" -p "$HTTP_PORT,$SSH_PORT,$CLOSED_PORT" 127.0.0.1)"
check "tree --ports --proxy finds both open ports"        'echo "$PORTS_OUT" | grep -q "${HTTP_PORT}/tcp" && echo "$PORTS_OUT" | grep -q "${SSH_PORT}/tcp"'

PSCAN_OUT="$("$BB" pscan -x "socks5://$PXY_ADDR" -p "$HTTP_PORT,$SSH_PORT,$CLOSED_PORT" -c -B 127.0.0.1)"
check "pscan -x finds open HTTP port + http fingerprint"  'echo "$PSCAN_OUT" | grep -q "${HTTP_PORT}.*open.*http"'
check "pscan -x finds open SSH port + ssh banner"         'echo "$PSCAN_OUT" | grep -q "SSH-2.0-WGProxyTest_1.0"'
check "pscan -x detects closed port via WG TCP RST"       'echo "$PSCAN_OUT" | grep -q "${CLOSED_PORT}.*closed"'

PSCAN_JSON="$("$BB" pscan -x "$PXY_ADDR" -J -p "$HTTP_PORT,$SSH_PORT" 127.0.0.1)"
check "pscan -x -J emits valid NDJSON for both open ports" 'python3 -c "import json,sys; rows=[json.loads(l) for l in sys.argv[1].splitlines() if l.strip()]; ports={r[\"port\"] for r in rows if r[\"state\"]==\"open\"}; assert {int(sys.argv[2]), int(sys.argv[3])} == ports" "$PSCAN_JSON" "$HTTP_PORT" "$SSH_PORT"'

# Stop standalone proxy before testing one-shot --wg and wg exec
kill "$PXY_PID" 2>/dev/null || true
wait "$PXY_PID" 2>/dev/null || true
PXY_PID=""

# 7. One-shot `tree --scan --wg client.conf` (auto-spawns + tears down WG proxy)
WG_SCAN_OUT="$("$BB" tree --scan --wg "$TMP/client.conf" -p "$HTTP_PORT,$SSH_PORT,$CLOSED_PORT" -B 127.0.0.1)"
check "tree --scan --wg discovers HTTP port"              'echo "$WG_SCAN_OUT" | grep -q "${HTTP_PORT}/tcp"'
check "tree --scan --wg discovers SSH port + banner"      'echo "$WG_SCAN_OUT" | grep -q "SSH-2.0-WGProxyTest_1.0"'
check "tree --scan --wg annotates via wg"                 'echo "$WG_SCAN_OUT" | grep -q "via wg"'

# 8. `wg exec` / `wg run` / `wg wrap`: wrapping BusyBox shell, forks, scanners & guest apps!
ENV_OUT="$("$BB" wg exec -c "$TMP/client.conf" -- sh -c 'printf "WG=%s\nALL=%s\nHTTP=%s\nHTTPS=%s\nEP=%s\nADDR=%s\n" "$WG_PROXY" "$ALL_PROXY" "$HTTP_PROXY" "$HTTPS_PROXY" "$WG_ENDPOINT" "$WG_ADDRESS"')"
check "wg exec exports WG_PROXY=socks5://127.0.0.1:..."   'echo "$ENV_OUT" | grep -q "^WG=socks5://127.0.0.1:[0-9]"'
check "wg exec exports ALL_PROXY=socks5h://127.0.0.1:..." 'echo "$ENV_OUT" | grep -q "^ALL=socks5h://127.0.0.1:[0-9]"'
check "wg exec exports HTTP_PROXY=http://127.0.0.1:..."   'echo "$ENV_OUT" | grep -q "^HTTP=http://127.0.0.1:[0-9]"'
check "wg exec exports HTTPS_PROXY=http://127.0.0.1:..."  'echo "$ENV_OUT" | grep -q "^HTTPS=http://127.0.0.1:[0-9]"'
check "wg exec exports WG_ENDPOINT and WG_ADDRESS"        'echo "$ENV_OUT" | grep -q "^ADDR=10.200.200.2$"'

# Auto-inherited WG_PROXY inside wrapped BusyBox shell for BOTH tree --scan & pscan (no --proxy/-x!)
AUTO_TREE="$("$BB" wg exec -c "$TMP/client.conf" -- "$BB" sh -c "\"$BB\" tree --scan -p \"$HTTP_PORT,$SSH_PORT,$CLOSED_PORT\" -B 127.0.0.1")"
check "wrapped BusyBox sh -> tree --scan auto-uses WG_PROXY" 'echo "$AUTO_TREE" | grep -q "via wg-proxy" && echo "$AUTO_TREE" | grep -q "SSH-2.0-WGProxyTest_1.0"'

AUTO_PSCAN="$("$BB" wg exec -c "$TMP/client.conf" -- "$BB" sh -c "\"$BB\" pscan -p \"$HTTP_PORT,$SSH_PORT,$CLOSED_PORT\" -c -B 127.0.0.1")"
check "wrapped BusyBox sh -> pscan auto-uses WG_PROXY"    'echo "$AUTO_PSCAN" | grep -q "(via proxy)" && echo "$AUTO_PSCAN" | grep -q "SSH-2.0-WGProxyTest_1.0" && echo "$AUTO_PSCAN" | grep -q "${CLOSED_PORT}.*closed"'

# Nested forked subshells + external guest app (Python urllib using HTTP_PROXY!)
FORK_OUT="$("$BB" wg exec -c "$TMP/client.conf" -- "$BB" sh -c "( ( python3 -c 'import os,urllib.request; assert os.environ.get(\"HTTP_PROXY\",\"\").startswith(\"http://127.0.0.1:\"); print(urllib.request.urlopen(\"http://127.0.0.1:$HTTP_PORT/from-fork\").read().decode().strip())' ) )")"
check "deeply forked guest app (python3 urllib) tunnels via WG HTTP_PROXY" '[ "$FORK_OUT" = "hello-over-wireguard-payload" ]'

# `wg wrap` alias WITHOUT `--` separator (must NOT swallow sh's `-c`!)
WRAP_OUT="$("$BB" wg wrap -c "$TMP/client.conf" sh -c 'echo "WRAPPED:$WG_ADDRESS"')"
check "wg wrap without -- passes -c untouched to guest sh" '[ "$WRAP_OUT" = "WRAPPED:10.200.200.2" ]'

# `wg run` alias with NO command -> launches BusyBox sh by default!
DEF_SH_OUT="$(printf 'echo "DEFSH:$WG_PROXY"\n' | "$BB" wg run -c "$TMP/client.conf")"
check "wg run with no cmd launches BusyBox sh with WG_PROXY" 'echo "$DEF_SH_OUT" | grep -q "^DEFSH:socks5://127.0.0.1:[0-9]"'

# Exact exit code propagation (0 and 42)
"$BB" wg exec -c "$TMP/client.conf" -- sh -c 'exit 42'
RC=$?
check "wg exec propagates exact non-zero exit code (42)"  '[ "$RC" -eq 42 ]'

"$BB" wg exec -c "$TMP/client.conf" -- sh -c 'exit 0'
RC=$?
check "wg exec propagates zero exit code (0)"             '[ "$RC" -eq 0 ]'

# Clean teardown check: ephemeral proxy port must be closed immediately after wg exec returns
EPH_URL="$("$BB" wg exec -c "$TMP/client.conf" -- sh -c 'echo "$WG_PROXY"')"
EPH_PORT="${EPH_URL##*:}"
check "wg exec tears down ephemeral proxy listener cleanly" 'python3 -c "import socket,sys; s=socket.socket(); rc=s.connect_ex((\"127.0.0.1\", int(sys.argv[1]))); s.close(); assert rc != 0" "$EPH_PORT"'

# Fail-fast on bad key (guest command must NOT execute!)
BAD_OUT="$("$BB" wg exec -c "$TMP/bad.conf" -t 300 -- sh -c 'echo SHOULD_NOT_RUN' 2>/dev/null || true)"
check "wg exec fails fast on rejected WG key (guest never runs)" '[ "$BAD_OUT" != "SHOULD_NOT_RUN" ]'

# Encrypted ICMP ping still works against the same --echo --proxy responder
PING_OUT="$("$BB" wg ping -c "$TMP/client.conf" -n 2 -t 1000 10.200.200.1)"
check "wg ping still works alongside --proxy responder"   'echo "$PING_OUT" | grep -q "2 transmitted, 2 received"'

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
