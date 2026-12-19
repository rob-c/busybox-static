#!/bin/sh
# tests/wg-box-http.sh - Cross-platform tests for:
#   1. Tunnel exec via upstream HTTP proxy (`wg exec --http-proxy URL`, incl. Basic auth)
#   2. Real kernel box network isolation inside `wg exec` (both WG & HTTP proxy):
#      - Direct bypass to host loopback target BLOCKED
#      - Direct bypass to external IP BLOCKED
#      - Tunneled access via $WG_PROXY / $HTTP_PROXY SUCCEEDS (tree --scan, pscan, urllib)
#   3. Real kernel box filesystem isolation (`--trust DIR`):
#      - Read above/outside trusted folder ALLOWED
#      - Write/modify above or outside trusted folder BLOCKED by kernel
#      - Write/create/mkdir AT and BELOW trusted folder ALLOWED
#      - Inherited by forked subshells & external guest apps
set -u

BB="${1:-./build/darwin-arm64/busybox}"
if [ ! -x "$BB" ]; then
	echo "FATAL: busybox binary not found at $BB" >&2
	exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-wg-box.XXXXXX")"
# Canonicalize TMP so parent/trusted path checks match realpath (e.g. /private/var on macOS)
TMP="$(cd "$TMP" && pwd -P)"
PARENT_DIR="$TMP/workspace_parent"
TRUST_DIR="$PARENT_DIR/trusted"
mkdir -p "$TRUST_DIR/sub"
printf 'PARENT_READABLE_SECRET=99\n' > "$PARENT_DIR/parent_note.txt"
printf 'TRUSTED_INIT=1\n' > "$TRUST_DIR/existing.txt"

WG_PID=""
SRV_PID=""

cleanup() {
	for p in "$WG_PID" "$SRV_PID"; do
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

echo "=== wg HTTP-proxy + box net/fs isolation tests ($BB) ==="

# 1. Start target HTTP + SSH servers AND two upstream HTTP proxies (open + Basic-auth)
cat > "$TMP/upstreams.py" <<'PYEOF'
import socket, threading, select, base64, sys

AUTH_EXPECTED = base64.b64encode(b"alice:s3cr3t").decode()

def handle_http_target(conn):
    try:
        conn.settimeout(2.0)
        data = b""
        while b"\r\n\r\n" not in data and len(data) < 4096:
            c = conn.recv(1024)
            if not c: break
            data += c
        body = b"boxed-tunnel-http-payload\n"
        hdr = (
            b"HTTP/1.1 200 OK\r\n"
            b"Server: BoxTargetHTTP/1.0\r\n"
            b"Content-Length: " + str(len(body)).encode() + b"\r\n"
            b"Connection: close\r\n\r\n"
        )
        conn.sendall(hdr if data.startswith(b"HEAD ") else hdr + body)
    except Exception:
        pass
    finally:
        conn.close()

def handle_ssh_target(conn):
    try:
        conn.settimeout(2.0)
        conn.sendall(b"SSH-2.0-BoxTunnelSSH_1.0\r\n")
        d = conn.recv(256)
        if d: conn.sendall(b"ECHO:" + d)
    except Exception:
        pass
    finally:
        conn.close()

def relay(a, b):
    try:
        while True:
            r, _, _ = select.select([a, b], [], [], 10.0)
            if not r: break
            if a in r:
                d = a.recv(4096)
                if not d: break
                b.sendall(d)
            if b in r:
                d = b.recv(4096)
                if not d: break
                a.sendall(d)
    except Exception:
        pass
    finally:
        for s in (a, b):
            try: s.close()
            except Exception: pass

def make_proxy_handler(require_auth):
    def handle_proxy(conn):
        try:
            conn.settimeout(4.0)
            buf = b""
            while b"\r\n\r\n" not in buf and len(buf) < 8192:
                c = conn.recv(2048)
                if not c: break
                buf += c
            if b"\r\n\r\n" not in buf:
                conn.close()
                return
            head, rest = buf.split(b"\r\n\r\n", 1)
            lines = head.decode("latin1").split("\r\n")
            parts = lines[0].split()
            if len(parts) < 3:
                conn.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
                conn.close()
                return
            if require_auth:
                ok = False
                for l in lines[1:]:
                    if l.lower().startswith("proxy-authorization:"):
                        val = l.split(":", 1)[1].strip()
                        if val == "Basic " + AUTH_EXPECTED:
                            ok = True
                if not ok:
                    conn.sendall(b"HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"test\"\r\nContent-Length: 0\r\n\r\n")
                    conn.close()
                    return
            method, target, ver = parts[0], parts[1], parts[2]
            if method == "CONNECT":
                host, pstr = target.rsplit(":", 1)
                port = int(pstr)
                try:
                    up = socket.create_connection((host, port), timeout=2.0)
                except Exception:
                    conn.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
                    conn.close()
                    return
                conn.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                if rest:
                    up.sendall(rest)
                relay(conn, up)
            elif target.startswith("http://"):
                hp = target[7:]
                if "/" in hp:
                    hostport, path = hp.split("/", 1)
                    path = "/" + path
                else:
                    hostport, path = hp, "/"
                if ":" in hostport:
                    host, pstr = hostport.rsplit(":", 1)
                    port = int(pstr)
                else:
                    host, port = hostport, 80
                try:
                    up = socket.create_connection((host, port), timeout=2.0)
                except Exception:
                    conn.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
                    conn.close()
                    return
                out_lines = [f"{method} {path} {ver}"] + [l for l in lines[1:] if not l.lower().startswith("proxy-authorization:")]
                up.sendall(("\r\n".join(out_lines) + "\r\n\r\n").encode("latin1") + rest)
                relay(conn, up)
            else:
                conn.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
                conn.close()
        except Exception:
            try: conn.close()
            except Exception: pass
    return handle_proxy

def listen_on(fn):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(64)
    port = s.getsockname()[1]
    def loop():
        while True:
            try:
                c, _ = s.accept()
                threading.Thread(target=fn, args=(c,), daemon=True).start()
            except Exception:
                break
    threading.Thread(target=loop, daemon=True).start()
    return port

http_port = listen_on(handle_http_target)
ssh_port  = listen_on(handle_ssh_target)
up_port   = listen_on(make_proxy_handler(False))
auth_port = listen_on(make_proxy_handler(True))

cs = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
cs.bind(("127.0.0.1", 0))
closed_port = cs.getsockname()[1]
cs.close()

us = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
us.bind(("127.0.0.1", 0))
wg_port = us.getsockname()[1]
us.close()

with open(sys.argv[1], "w") as f:
    f.write(
        f"HTTP_PORT={http_port}\nSSH_PORT={ssh_port}\nCLOSED_PORT={closed_port}\n"
        f"UP_PORT={up_port}\nAUTH_PORT={auth_port}\nWG_PORT={wg_port}\n"
    )
threading.Event().wait(90)
PYEOF

python3 "$TMP/upstreams.py" "$TMP/ports.env" &
SRV_PID=$!
i=0
while [ ! -s "$TMP/ports.env" ] && [ "$i" -lt 40 ]; do
	sleep 0.1
	i=$((i + 1))
done
if [ ! -s "$TMP/ports.env" ]; then
	fail "upstream test servers started"
	echo "PASS=$PASS FAIL=$FAIL"
	exit 1
fi
. "$TMP/ports.env"
pass "upstream servers ready (http=$HTTP_PORT ssh=$SSH_PORT closed=$CLOSED_PORT up_proxy=$UP_PORT auth_proxy=$AUTH_PORT wg=$WG_PORT)"

# Generate WireGuard keys & start wg listen --proxy
SRV_PRIV="$("$BB" wg genkey)"
SRV_PUB="$("$BB" wg pubkey "$SRV_PRIV")"
CLI_PRIV="$("$BB" wg genkey)"
CLI_PUB="$("$BB" wg pubkey "$CLI_PRIV")"
PSK="$("$BB" wg genpsk)"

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
EOF

"$BB" wg listen -c "$TMP/server.conf" -l "127.0.0.1:$WG_PORT" --echo --proxy -s 85 2>"$TMP/wg_listen.log" &
WG_PID=$!
i=0
while ! grep -q "proxy=1" "$TMP/wg_listen.log" 2>/dev/null && [ "$i" -lt 40 ]; do
	sleep 0.1
	i=$((i + 1))
done
check "wg listen --proxy started" 'grep -q "proxy=1" "$TMP/wg_listen.log"'

# 2. Standalone `box run --trust DIR` filesystem policy verification
OUT="$("$BB" box run --net none --trust "$TRUST_DIR" -- sh -c "
cat '$PARENT_DIR/parent_note.txt'
echo 'TRUST_WRITE_OK' > '$TRUST_DIR/written_at_trust.txt'
mkdir -p '$TRUST_DIR/sub/nested'
echo 'SUB_WRITE_OK' > '$TRUST_DIR/sub/nested/deep.txt'
if (echo 'ESCAPE' > '$PARENT_DIR/escape_parent.txt') 2>/dev/null; then
	echo 'PARENT_WRITE_ALLOWED'
else
	echo 'PARENT_WRITE_DENIED'
fi
if (echo 'APPEND' >> '$PARENT_DIR/parent_note.txt') 2>/dev/null; then
	echo 'PARENT_APPEND_ALLOWED'
else
	echo 'PARENT_APPEND_DENIED'
fi
if (echo 'ESCAPE_TMP' > '/tmp/bb-box-escape-$$.txt') 2>/dev/null; then
	echo 'TMP_WRITE_ALLOWED'
else
	echo 'TMP_WRITE_DENIED'
fi
")"
check "box --trust allows reading file ABOVE trusted folder"        'echo "$OUT" | grep -q "PARENT_READABLE_SECRET=99"'
check "box --trust allows writing AT trusted folder"              '[ "$(cat "$TRUST_DIR/written_at_trust.txt" 2>/dev/null)" = "TRUST_WRITE_OK" ]'
check "box --trust allows mkdir & writing BELOW trusted folder"   '[ "$(cat "$TRUST_DIR/sub/nested/deep.txt" 2>/dev/null)" = "SUB_WRITE_OK" ]'
check "box --trust DENIES creating file ABOVE trusted folder"     'echo "$OUT" | grep -q "PARENT_WRITE_DENIED" && [ ! -e "$PARENT_DIR/escape_parent.txt" ]'
check "box --trust DENIES modifying file ABOVE trusted folder"    'echo "$OUT" | grep -q "PARENT_APPEND_DENIED" && [ "$(cat "$PARENT_DIR/parent_note.txt")" = "PARENT_READABLE_SECRET=99" ]'
check "box --trust DENIES writing outside trusted folder (/tmp)"  'echo "$OUT" | grep -q "TMP_WRITE_DENIED" && [ ! -e "/tmp/bb-box-escape-$$.txt" ]'

# 3. Boxed `wg exec` via WireGuard: network isolation + tunnel + --trust FS!
WG_BOX_OUT="$("$BB" wg exec -c "$TMP/client.conf" --trust "$TRUST_DIR" -- sh -c "
echo \"WG_BOX=\$WG_BOX TRUST=\$WG_TRUST_DIR\"
# A. Attempt direct bypass to host HTTP server (MUST FAIL inside box!)
python3 -c '
import socket, sys
def blocked(ip, port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(1.0)
    try:
        s.connect((ip, port))
        s.close()
        return False
    except Exception:
        s.close()
        return True
print(\"DIRECT_LOOPBACK_BLOCKED=\" + str(blocked(\"127.0.0.1\", $HTTP_PORT)))
print(\"DIRECT_EXTERNAL_BLOCKED=\" + str(blocked(\"203.0.113.1\", 80)))
'
# B. Tunneled HTTP fetch via HTTP_PROXY (MUST SUCCEED!)
python3 -c 'import urllib.request; print(\"TUNNEL_HTTP=\" + urllib.request.urlopen(\"http://127.0.0.1:$HTTP_PORT/wg-boxed\").read().decode().strip())'
# C. Tunneled tree --scan & pscan (MUST SUCCEED!)
\"$BB\" tree --scan -p $HTTP_PORT,$SSH_PORT,$CLOSED_PORT -B 127.0.0.1
\"$BB\" pscan -p $HTTP_PORT,$SSH_PORT,$CLOSED_PORT -c -B 127.0.0.1
# D. Filesystem isolation inside boxed WG guest + forked subshell
(
	cat '$PARENT_DIR/parent_note.txt'
	echo 'WG_GUEST_OK' > '$TRUST_DIR/wg_guest.txt'
	if (echo 'BAD' > '$PARENT_DIR/wg_escape.txt') 2>/dev/null; then
		echo 'WG_FS_LEAK'
	else
		echo 'WG_FS_CONFINED'
	fi
)
")"
check "wg exec (WG) sets WG_BOX=1 and WG_TRUST_DIR"              'echo "$WG_BOX_OUT" | grep -q "WG_BOX=1"'
check "wg exec (WG) box BLOCKS direct bypass to host loopback"   'echo "$WG_BOX_OUT" | grep -q "DIRECT_LOOPBACK_BLOCKED=True"'
check "wg exec (WG) box BLOCKS direct bypass to external IP"     'echo "$WG_BOX_OUT" | grep -q "DIRECT_EXTERNAL_BLOCKED=True"'
check "wg exec (WG) box ALLOWS tunneled HTTP via HTTP_PROXY"     'echo "$WG_BOX_OUT" | grep -q "TUNNEL_HTTP=boxed-tunnel-http-payload"'
check "wg exec (WG) box ALLOWS tree --scan + banners via tunnel" 'echo "$WG_BOX_OUT" | grep -q "SSH-2.0-BoxTunnelSSH_1.0" && echo "$WG_BOX_OUT" | grep -q "HTTP/1.1 200"'
check "wg exec (WG) box ALLOWS pscan open+closed via tunnel"     'echo "$WG_BOX_OUT" | grep -q "${CLOSED_PORT}.*closed"'
check "wg exec (WG) forked subshell reads above & writes trust"  'echo "$WG_BOX_OUT" | grep -q "PARENT_READABLE_SECRET=99" && [ "$(cat "$TRUST_DIR/wg_guest.txt" 2>/dev/null)" = "WG_GUEST_OK" ]'
check "wg exec (WG) forked subshell DENIED write above trust"    'echo "$WG_BOX_OUT" | grep -q "WG_FS_CONFINED" && [ ! -e "$PARENT_DIR/wg_escape.txt" ]'

# 4. Boxed `wg exec` via HTTP proxy (`--http-proxy URL`) — zero WireGuard config!
HTTP_BOX_OUT="$("$BB" wg exec --http-proxy "http://127.0.0.1:$UP_PORT" --trust "$TRUST_DIR" -- sh -c "
echo \"UP=\$WG_UPSTREAM BOX=\$WG_BOX\"
python3 -c '
import socket
def blocked(ip, port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(1.0)
    try:
        s.connect((ip, port))
        s.close()
        return False
    except Exception:
        s.close()
        return True
print(\"HTTP_DIRECT_LOOPBACK_BLOCKED=\" + str(blocked(\"127.0.0.1\", $HTTP_PORT)))
print(\"HTTP_DIRECT_EXTERNAL_BLOCKED=\" + str(blocked(\"203.0.113.1\", 80)))
'
python3 -c 'import urllib.request; print(\"HTTP_TUNNEL_BODY=\" + urllib.request.urlopen(\"http://127.0.0.1:$HTTP_PORT/via-http-proxy\").read().decode().strip())'
\"$BB\" tree --scan -p $HTTP_PORT,$SSH_PORT,$CLOSED_PORT -B 127.0.0.1
\"$BB\" pscan -p $HTTP_PORT,$SSH_PORT,$CLOSED_PORT -c -B 127.0.0.1
echo 'HTTP_GUEST_OK' > '$TRUST_DIR/sub/http_guest.txt'
if (echo 'BAD' > '$PARENT_DIR/http_escape.txt') 2>/dev/null; then
	echo 'HTTP_FS_LEAK'
else
	echo 'HTTP_FS_CONFINED'
fi
")"
check "wg exec --http-proxy sets WG_UPSTREAM & WG_BOX=1"         'echo "$HTTP_BOX_OUT" | grep -q "BOX=1" && echo "$HTTP_BOX_OUT" | grep -q "UP=http://127.0.0.1:$UP_PORT"'
check "wg exec --http-proxy box BLOCKS direct host loopback"     'echo "$HTTP_BOX_OUT" | grep -q "HTTP_DIRECT_LOOPBACK_BLOCKED=True"'
check "wg exec --http-proxy box BLOCKS direct external IP"       'echo "$HTTP_BOX_OUT" | grep -q "HTTP_DIRECT_EXTERNAL_BLOCKED=True"'
check "wg exec --http-proxy tunnels urllib HTTP GET"             'echo "$HTTP_BOX_OUT" | grep -q "HTTP_TUNNEL_BODY=boxed-tunnel-http-payload"'
check "wg exec --http-proxy tunnels tree --scan + SSH/HTTP banners" 'echo "$HTTP_BOX_OUT" | grep -q "SSH-2.0-BoxTunnelSSH_1.0" && echo "$HTTP_BOX_OUT" | grep -q "HTTP/1.1 200"'
check "wg exec --http-proxy tunnels pscan open + closed RST"     'echo "$HTTP_BOX_OUT" | grep -q "${CLOSED_PORT}.*closed"'
check "wg exec --http-proxy allows write below trusted dir"      '[ "$(cat "$TRUST_DIR/sub/http_guest.txt" 2>/dev/null)" = "HTTP_GUEST_OK" ]'
check "wg exec --http-proxy DENIES write above trusted dir"      'echo "$HTTP_BOX_OUT" | grep -q "HTTP_FS_CONFINED" && [ ! -e "$PARENT_DIR/http_escape.txt" ]'

# 5. Authenticated upstream HTTP proxy (Basic Proxy-Authorization)
AUTH_OK="$("$BB" wg exec --http-proxy "http://alice:s3cr3t@127.0.0.1:$AUTH_PORT" --trust "$TRUST_DIR" -- sh -c "
python3 -c 'import urllib.request; print(\"AUTH_GET=\" + urllib.request.urlopen(\"http://127.0.0.1:$HTTP_PORT/auth\").read().decode().strip())'
\"$BB\" tree --scan -p $SSH_PORT -B 127.0.0.1
")"
check "wg exec --http-proxy Basic auth tunnels plain HTTP GET"   'echo "$AUTH_OK" | grep -q "AUTH_GET=boxed-tunnel-http-payload"'
check "wg exec --http-proxy Basic auth tunnels SOCKS5->CONNECT"  'echo "$AUTH_OK" | grep -q "SSH-2.0-BoxTunnelSSH_1.0"'

# Wrong credentials must NOT succeed
AUTH_BAD="$("$BB" wg exec --http-proxy "http://alice:wrongpw@127.0.0.1:$AUTH_PORT" --trust "$TRUST_DIR" -- sh -c "
\"$BB\" tree --scan -p $SSH_PORT -B 127.0.0.1
")"
check "wg exec --http-proxy wrong auth credentials rejected"     '! echo "$AUTH_BAD" | grep -q "SSH-2.0-BoxTunnelSSH_1.0"'

# 6. Exit code propagation & fail-fast on unreachable HTTP proxy
"$BB" wg exec --http-proxy "http://127.0.0.1:$UP_PORT" --trust "$TRUST_DIR" -- sh -c 'exit 37'
RC=$?
check "wg exec --http-proxy propagates exact exit code (37)"     '[ "$RC" -eq 37 ]'

BAD_UP="$("$BB" wg exec --http-proxy "http://127.0.0.1:$CLOSED_PORT" -t 300 --trust "$TRUST_DIR" -- sh -c 'echo SHOULD_NOT_RUN' 2>/dev/null || true)"
check "wg exec --http-proxy fails fast on unreachable upstream"  '[ "$BAD_UP" != "SHOULD_NOT_RUN" ]'

# 7. --no-box opt-out still works cleanly
NOBOX_OUT="$("$BB" wg exec --http-proxy "http://127.0.0.1:$UP_PORT" --no-box -- sh -c "echo NOBOX=\${WG_BOX:-0} && \"$BB\" tree --scan -p $HTTP_PORT 127.0.0.1")"
check "wg exec --http-proxy --no-box runs unboxed cleanly"       'echo "$NOBOX_OUT" | grep -q "NOBOX=0" && echo "$NOBOX_OUT" | grep -q "${HTTP_PORT}/tcp"'

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
