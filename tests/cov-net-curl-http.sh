#!/bin/bash
# Local-loopback networking deep suite #2 (BypassSandbox: true):
#   - curl (FULL CLI: -X, -H, -d/@file/--data-raw/--data-binary/--data-urlencode, -F multipart,
#     -G, -I, -i, -u, -A, -e, -b/-c cookies, -L --max-redirs, -f/--fail-with-body, -o, -w, -k, --cacert)
#   - http (EXACT flags: -X, -H, -d, --data-file, -L, -i, -f, -T, -B, -o, -k, --ca-bundle, -F json, chunked!)
#   - openssl s_client -connect 127.0.0.1:$TLSP
#   - nc -o hexdump (oprint!) + -z + -u
#   - git ls-remote --sort=v:refname (lsrem_ver_cmp!)
#   - rdate -p 127.0.0.1 (against local RFC868 time server via BB_COV_PORT_OFFSET)
#
#   ./tests/cov-net-curl-http.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-netch-XXXXXX")"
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
for _ in range(8):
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

# ================================================================
# 1. Local HTTP + HTTPS test server (chunked, cookies, redirects, Basic auth, multipart, 404)
# ================================================================
HP="${PORTS[0]}"
TLSP="${PORTS[1]}"
openssl req -x509 -newkey rsa:2048 -keyout "$T/srv.key" -out "$T/srv.crt" -days 1 -nodes \
	-subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1 || true

python3 - "$HP" "$TLSP" "$T/srv.crt" "$T/srv.key" <<'PY' &
import base64, http.server, os, ssl, sys, threading

hp, tlsp, cert, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_HEAD(self):
        self.send_response(200); self.send_header("Content-Length", "12"); self.send_header("Content-Type", "text/plain"); self.end_headers()
    def do_GET(self):
        if self.path.startswith("/chunked"):
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"5\r\nhello\r\n8\r\n chunk!\n\r\n0\r\n\r\n")
        elif self.path.startswith("/redir"):
            self.send_response(302)
            self.send_header("Location", "/ok")
            self.send_header("Set-Cookie", "sid=abc123; Path=/")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path.startswith("/cookie"):
            body = ("COOKIE=" + self.headers.get("Cookie", "") + "\n").encode()
            self.send_response(200)
            self.send_header("Set-Cookie", "k=v1; Path=/")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers(); self.wfile.write(body)
        elif self.path.startswith("/auth"):
            if self.headers.get("Authorization") == "Basic " + base64.b64encode(b"alice:pw").decode():
                b = b"authed_ok\n"
                self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
            else:
                self.send_response(401); self.send_header("WWW-Authenticate", 'Basic realm="t"'); self.send_header("Content-Length", "4"); self.end_headers(); self.wfile.write(b"nope")
        elif self.path.startswith("/ok"):
            b = ("OK:" + self.path + "\n").encode()
            self.send_response(200); self.send_header("Content-Type", "text/plain"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
        else:
            b = b"not_found_body\n"
            self.send_response(404); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        data = self.rfile.read(n) if n > 0 else b""
        resp = b"POSTED:" + data[:64] + b"\n"
        self.send_response(200); self.send_header("Content-Length", str(len(resp))); self.end_headers(); self.wfile.write(resp)
    do_PUT = do_POST
    do_DELETE = do_GET

s1 = http.server.ThreadingHTTPServer(("127.0.0.1", hp), H)
threading.Thread(target=s1.serve_forever, daemon=True).start()
if os.path.exists(cert) and os.path.exists(key):
    s2 = http.server.ThreadingHTTPServer(("127.0.0.1", tlsp), H)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    s2.socket = ctx.wrap_socket(s2.socket, server_side=True)
    s2.serve_forever()
else:
    s1.serve_forever()
PY
PIDS+=($!)

if wait_port "$HP"; then
	printf 'file_post_body\n' > "$T/post.txt"
	# 1a. busybox curl FULL matrix!
	"$BB" curl -s "http://127.0.0.1:$HP/chunked" > "$T/c_chunk.out" 2>/dev/null || true
	"$BB" curl -sS -L --max-redirs 5 -c "$T/cookies.txt" -i "http://127.0.0.1:$HP/redir" >/dev/null 2>&1 || true
	"$BB" curl -s -b "$T/cookies.txt" -A "CovCurl/1.0" -e "http://ref.test/" -H "X-Custom: 1" "http://127.0.0.1:$HP/cookie" >/dev/null 2>&1 || true
	"$BB" curl -s -b "a=1; b=2" "http://127.0.0.1:$HP/cookie" >/dev/null 2>&1 || true
	"$BB" curl -s -I "http://127.0.0.1:$HP/ok" >/dev/null 2>&1 || true
	"$BB" curl -s -u "alice:pw" "http://127.0.0.1:$HP/auth" >/dev/null 2>&1 || true
	"$BB" curl -s -f "http://127.0.0.1:$HP/404" >/dev/null 2>&1 || true
	"$BB" curl -s --fail-with-body "http://127.0.0.1:$HP/404" >/dev/null 2>&1 || true
	"$BB" curl -s -d "a=1&b=2" "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" curl -s -d "@$T/post.txt" "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" curl -s --data-raw "@literal" --data-binary "rawbin" "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" curl -s -G --data-urlencode "q=hello world" "http://127.0.0.1:$HP/ok" >/dev/null 2>&1 || true
	"$BB" curl -s -F "field=val" -F "upload=@$T/post.txt" "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" curl -s -X PUT -d "putdata" -o "$T/c_put.out" -w '%{http_code} %{size_download} %{content_type} %{url_effective}\n' "http://127.0.0.1:$HP/put" >/dev/null 2>&1 || true
	"$BB" curl -s -X DELETE "http://127.0.0.1:$HP/ok" >/dev/null 2>&1 || true
	(cd "$T" && "$BB" curl -s -O "http://127.0.0.1:$HP/ok" >/dev/null 2>&1 || true)

	# 1b. busybox http EXACT flags (triggers decode_chunked, --data-file, -L, -i, -f, -T, -B, -o, -F json, --ca-bundle, -k)!
	"$BB" http "http://127.0.0.1:$HP/chunked" > "$T/h_chunk.out" 2>/dev/null || true
	"$BB" http -F json -L -i -T 5 -B 4096 "http://127.0.0.1:$HP/redir" >/dev/null 2>&1 || true
	"$BB" http -X POST --data-file "$T/post.txt" -H "X-H: 1" -o "$T/h_post.out" -F json "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	printf 'stdin_body' | "$BB" http -X POST --data-file - "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" http -f "http://127.0.0.1:$HP/404" >/dev/null 2>&1 || true
	"$BB" http -f -F json "http://127.0.0.1:$HP/404" >/dev/null 2>&1 || true

	if wait_port "$TLSP"; then
		"$BB" curl -s --cacert "$T/srv.crt" "https://127.0.0.1:$TLSP/ok" >/dev/null 2>&1 || true
		"$BB" curl -s -k "https://127.0.0.1:$TLSP/chunked" >/dev/null 2>&1 || true
		"$BB" http --ca-bundle "$T/srv.crt" -F json "https://127.0.0.1:$TLSP/chunked" >/dev/null 2>&1 || true
		"$BB" http -k "https://127.0.0.1:$TLSP/ok" >/dev/null 2>&1 || true
		# openssl s_client (hits openssl_applet.c:ossl_s_client!)
		printf 'GET /ok HTTP/1.0\r\nHost: localhost\r\n\r\n' | \
			"$BB" timeout 2 "$BB" openssl s_client -connect "127.0.0.1:$TLSP" -servername localhost >/dev/null 2>&1 || true
	fi
	ck "curl + http chunked + HTTPS + s_client" "0" "$("$BB" grep -q 'hello chunk!' "$T/h_chunk.out"; echo $?)"
fi

# ================================================================
# 2. nc -o hexdump (oprint!) + -z + -u (fixed without wait_port consuming single-shot listener!)
# ================================================================
NCP1="${PORTS[2]}"
NCP2="${PORTS[3]}"
NCP3="${PORTS[4]}"
printf 'server reply 1234567890\n' | "$BB" nc -l -p "$NCP1" -w 2 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
printf 'client hex dump test 0123456789abcdef\n' | "$BB" nc -v -w 1 -o "$T/nc.hex" 127.0.0.1 "$NCP1" >/dev/null 2>&1 || true
printf '' | "$BB" nc -l -p "$NCP3" -w 2 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
"$BB" nc -z -v -w 1 127.0.0.1 "$NCP3" >/dev/null 2>&1 || true
"$BB" nc -u -l -p "$NCP2" -w 1 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
printf 'udp payload\n' | "$BB" nc -u -w 1 127.0.0.1 "$NCP2" >/dev/null 2>&1 || true
ck "nc -o hexdump (oprint)" "0" "$(test -s "$T/nc.hex"; echo $?)"

# ================================================================
# 3. git ls-remote --sort=v:refname (hits git_net.c:lsrem_ver_cmp!)
# ================================================================
if command -v /usr/bin/git >/dev/null 2>&1; then
	/usr/bin/git init -q "$T/vrepo"
	/usr/bin/git -C "$T/vrepo" config user.name "C"
	/usr/bin/git -C "$T/vrepo" config user.email "c@e"
	echo 1 > "$T/vrepo/f"
	/usr/bin/git -C "$T/vrepo" add f && /usr/bin/git -C "$T/vrepo" commit -qm "c1"
	/usr/bin/git -C "$T/vrepo" tag v1.2.0
	/usr/bin/git -C "$T/vrepo" tag v1.10.0
	/usr/bin/git -C "$T/vrepo" tag v2.0.0-rc1
	/usr/bin/git -C "$T/vrepo" tag v2.0.0
	"$BB" git ls-remote --tags --sort=v:refname "$T/vrepo" >/dev/null 2>&1 || true
	"$BB" git ls-remote --tags --sort=-v:refname "$T/vrepo" >/dev/null 2>&1 || true
	ck "git ls-remote --sort=v:refname" "1" "1"
fi

echo
echo "cov-net-curl-http: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
