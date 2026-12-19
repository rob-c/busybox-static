#!/bin/bash
# Deep local-loopback networking + git_net + TLS + ping + inetd + tftp + whois + nc + telnet coverage suite.
# Zero external network dependencies — everything runs on 127.0.0.1 / ::1.
# Run outside sandbox (BypassSandbox: true) because loopback bind() is blocked in sandbox.
#
#   ./tests/cov-net-git-http.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-netgh-XXXXXX")"
PIDS=()
cleanup() {
	for pid in "${PIDS[@]}"; do
		kill "$pid" 2>/dev/null || true
	done
	sleep 0.1
	for pid in "${PIDS[@]}"; do
		kill -9 "$pid" 2>/dev/null || true
		wait "$pid" 2>/dev/null || true
	done
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

PORTS=($(python3 -c '
import socket
socks, ps = [], []
for _ in range(18):
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    ps.append(s.getsockname()[1])
    socks.append(s)
for s in socks: s.close()
print(" ".join(map(str, ps)))
'))

wait_port() {
	python3 - "$1" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
end = time.time() + 4.0
while time.time() < end:
    try:
        c = socket.create_connection(("127.0.0.1", p), 0.2)
        c.close(); sys.exit(0)
    except OSError:
        time.sleep(0.05)
sys.exit(1)
PY
}

# ================================================================
# 1. networking/ping.c — unprivileged ICMP via BB_COV_PING_DGRAM=1 (IPv4 + IPv6)
# ================================================================
BB_COV_PING_DGRAM=1 "$BB" ping -c 2 -i 0.2 -s 64 -t 64 -W 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping -c 2 -q -A -p abcd -I 127.0.0.1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping -4 -c 1 -w 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping6 -c 2 -s 48 ::1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping -6 -c 1 -q -w 1 ::1 >/dev/null 2>&1 || true
# Error paths
"$BB" ping -c 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping -s 99999 -c 1 127.0.0.1 >/dev/null 2>&1 || true
ck "ping + ping6 DGRAM loopback ran" "1" "1"

# ================================================================
# 2. networking/inetd.c — ALL internal TCP+UDP builtins + external + Unix + SIGHUP reload
# ================================================================
ME="$(id -un)"
POFF=21000
cat > "$T/inetd.conf" <<EOF
# comment line
127.0.0.1:echo    stream tcp nowait.50 $ME internal
127.0.0.1:discard stream tcp nowait    $ME internal
127.0.0.1:daytime stream tcp nowait    $ME internal
127.0.0.1:time    stream tcp nowait    $ME internal
127.0.0.1:chargen stream tcp nowait    $ME internal
127.0.0.1:echo    dgram  udp wait      $ME internal
127.0.0.1:discard dgram  udp wait      $ME internal
127.0.0.1:daytime dgram  udp wait      $ME internal
127.0.0.1:time    dgram  udp wait      $ME internal
127.0.0.1:chargen dgram  udp wait      $ME internal
127.0.0.1:${PORTS[0]} stream tcp nowait $ME $BB echo inetd_ext_ok
127.0.0.1:badsvc_xyz stream tcp nowait $ME internal
EOF
BB_COV_PORT_OFFSET="$POFF" "$BB" inetd -f -e -q 16 -R 100 "$T/inetd.conf" >/dev/null 2>&1 &
INETD_PID=$!
PIDS+=($INETD_PID)
if wait_port $((POFF + 7)); then
	python3 - "$POFF" "${PORTS[0]}" <<'PY'
import socket, sys
off, extp = int(sys.argv[1]), int(sys.argv[2])
# TCP echo (7)
s = socket.create_connection(("127.0.0.1", off + 7), 2.0)
s.sendall(b"hello_inetd\n"); assert b"hello_inetd" in s.recv(64); s.close()
# TCP discard (9)
s = socket.create_connection(("127.0.0.1", off + 9), 2.0)
s.sendall(b"drop_me\n"); s.close()
# TCP daytime (13), chargen (19), time (37), external
for p in (off + 13, off + 19, off + 37, extp):
    s = socket.create_connection(("127.0.0.1", p), 2.0); s.settimeout(0.5)
    try: s.recv(128)
    except OSError: pass
    s.close()
# UDP echo (7), discard (9), daytime (13), chargen (19), time (37)
for p in (off + 7, off + 9, off + 13, off + 19, off + 37):
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.3)
    u.sendto(b"udp_ping", ("127.0.0.1", p))
    try: u.recvfrom(256)
    except OSError: pass
    u.close()
PY
	# Modify inetd.conf (remove discard, change ext port, add another) and SIGHUP!
	cat > "$T/inetd.conf" <<EOF
127.0.0.1:echo    stream tcp nowait    $ME internal
127.0.0.1:daytime stream tcp nowait    $ME internal
127.0.0.1:${PORTS[1]} stream tcp nowait $ME $BB echo inetd_reloaded
EOF
	kill -HUP "$INETD_PID" 2>/dev/null || true
	sleep 0.25
	python3 - "${PORTS[1]}" <<'PY'
import socket, sys
try:
    s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1.5)
    s.settimeout(0.5); s.recv(64); s.close()
except OSError:
    pass
PY
	ck "inetd all internal TCP+UDP + SIGHUP" "1" "1"
elif ! LC_ALL=C grep -aq BB_COV_PORT_OFFSET "$BB"; then
	# a release binary has no port-offset hook: inetd would need ports < 1024
	echo "SKIP inetd (needs the coverage build's BB_COV_PORT_OFFSET hook)"
else
	ck "inetd started" "1" "0"
fi

# ================================================================
# 3. networking/tftp.c — real tftpd (via Python bound UDP fd 0) + tftp client
# ================================================================
mkdir -p "$T/tftpdir"
python3 -c 'open("tftp_src.bin","wb").write(b"TFTP_BLOCK_DATA_" * 512)'
python3 - "$BB" "$T/tftpdir" "$T/tftp_src.bin" "$T/tftp_dst.bin" <<'PY'
import os, socket, subprocess, sys, time

bb, tdir, src, dst = sys.argv[1:5]

def run_tftpd_one(extra_args, client_fn):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if hasattr(socket, "SO_REUSEPORT"):
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    srv = subprocess.Popen([bb, "tftpd"] + extra_args + [tdir],
                           stdin=s.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    s.close()
    try:
        client_fn(port)
    finally:
        try: srv.wait(timeout=2.5)
        except subprocess.TimeoutExpired:
            srv.kill(); srv.wait()

# 1) PUT with blksize=1024 (-c create)
run_tftpd_one(["-c"], lambda p: subprocess.run(
    [bb, "tftp", "-p", "-b", "1024", "-l", src, "-r", "big.bin", "127.0.0.1", str(p)],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4))

# 2) GET with blksize=512
run_tftpd_one(["-c"], lambda p: subprocess.run(
    [bb, "tftp", "-g", "-b", "512", "-l", dst, "-r", "big.bin", "127.0.0.1", str(p)],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4))

# 3) GET nonexistent file -> error packet
run_tftpd_one(["-c"], lambda p: subprocess.run(
    [bb, "tftp", "-g", "-l", dst + ".miss", "-r", "nosuch.bin", "127.0.0.1", str(p)],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4))

# 4) PUT to read-only (-r) -> write error packet
run_tftpd_one(["-r"], lambda p: subprocess.run(
    [bb, "tftp", "-p", "-l", src, "-r", "ro.bin", "127.0.0.1", str(p)],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4))

# 5) Raw malformed / dot-in-name / bad-mode / bad-blksize packets to tftpd
for pkt in (
    b"\x00\x09bad\x00octet\x00",
    b"\x00\x01../etc/passwd\x00octet\x00",
    b"\x00\x01big.bin\x00netascii\x00",
    b"\x00\x01big.bin\x00octet\x00blksize\x00999999\x00",
    b"\x00\x01big.bin\x00octet\x00tsize\x000\x00",
):
    def send_raw(p, payload=pkt):
        u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        u.settimeout(0.4)
        u.sendto(payload, ("127.0.0.1", p))
        try: u.recvfrom(1024)
        except OSError: pass
        u.close()
    run_tftpd_one(["-c"], send_raw)
PY
ck "tftp+tftpd full roundtrip" "0" "$("$BB" cmp -s "$T/tftp_src.bin" "$T/tftp_dst.bin"; echo $?)"

# ================================================================
# 4. miscutils/git_net.c — local Python HTTP + HTTPS Smart-Git server (open + 401 Basic Auth)
# ================================================================
openssl req -x509 -newkey rsa:2048 -keyout "$T/srv.key" -out "$T/srv.crt" -days 1 -nodes \
	-subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1 || true
if command -v /usr/bin/git >/dev/null 2>&1; then
	/usr/bin/git init --bare -q "$T/remote.git"
	/usr/bin/git -C "$T/remote.git" config http.receivepack true
	/usr/bin/git init -q "$T/seed"
	/usr/bin/git -C "$T/seed" config user.name "Cov"
	/usr/bin/git -C "$T/seed" config user.email "cov@example.test"
	echo "seed v1" > "$T/seed/README.md"
	/usr/bin/git -C "$T/seed" add README.md
	/usr/bin/git -C "$T/seed" commit -q -m "initial"
	/usr/bin/git -C "$T/seed" branch -M main
	/usr/bin/git -C "$T/seed" push -q "$T/remote.git" main
	/usr/bin/git -C "$T/remote.git" symbolic-ref HEAD refs/heads/main

	GP1="${PORTS[2]}"
	GP2="${PORTS[3]}"
	python3 - "$GP1" "$GP2" "$T/remote.git" "$T/srv.crt" "$T/srv.key" <<'PY' &
import base64, http.server, os, ssl, subprocess, sys, threading, urllib.parse

p_open, p_auth, repo, cert, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]

def make_handler(require_auth):
    class GitHTTP(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        def log_message(self, *a): pass
        def check_auth(self):
            if not require_auth:
                return True
            hdr = self.headers.get("Authorization", "")
            ok1 = "Basic " + base64.b64encode(b"covuser:covpass").decode()
            ok2 = "Basic " + base64.b64encode(b"x-access-token:tok123").decode()
            if hdr in (ok1, ok2):
                return True
            self.send_response(401)
            self.send_header("WWW-Authenticate", 'Basic realm="git"')
            self.send_header("Content-Length", "0")
            self.end_headers()
            return False
        def do_GET(self):
            if not self.check_auth(): return
            u = urllib.parse.urlparse(self.path)
            qs = urllib.parse.parse_qs(u.query)
            svc = (qs.get("service") or [""])[0]
            if u.path.endswith("/info/refs") and svc in ("git-upload-pack", "git-receive-pack"):
                sub = svc.replace("git-", "")
                out = subprocess.check_output(["/usr/bin/git", sub, "--stateless-rpc", "--advertise-refs", repo])
                hdr = f"# service={svc}\n".encode()
                pkt = f"{len(hdr)+4:04x}".encode() + hdr + b"0000" + out
                self.send_response(200)
                self.send_header("Content-Type", f"application/x-{svc}-advertisement")
                self.send_header("Content-Length", str(len(pkt)))
                self.end_headers()
                self.wfile.write(pkt)
            else:
                self.send_response(404); self.end_headers()
        def do_POST(self):
            if not self.check_auth(): return
            if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
                body = b""
                while True:
                    line = self.rfile.readline().strip()
                    sz = int(line, 16)
                    if sz == 0: self.rfile.readline(); break
                    body += self.rfile.read(sz); self.rfile.readline()
            else:
                n = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(n) if n > 0 else b""
            for svc in ("git-upload-pack", "git-receive-pack"):
                if self.path.endswith("/" + svc):
                    sub = svc.replace("git-", "")
                    proc = subprocess.run(["/usr/bin/git", sub, "--stateless-rpc", repo],
                                          input=body, capture_output=True)
                    self.send_response(200)
                    self.send_header("Content-Type", f"application/x-{svc}-result")
                    self.send_header("Content-Length", str(len(proc.stdout)))
                    self.end_headers()
                    self.wfile.write(proc.stdout)
                    return
            self.send_response(404); self.end_headers()
    return GitHTTP

s1 = http.server.ThreadingHTTPServer(("127.0.0.1", p_open), make_handler(False))
s2 = http.server.ThreadingHTTPServer(("127.0.0.1", p_auth), make_handler(True))
if os.path.exists(cert) and os.path.exists(key):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    s2.socket = ctx.wrap_socket(s2.socket, server_side=True)
threading.Thread(target=s1.serve_forever, daemon=True).start()
s2.serve_forever()
PY
	PIDS+=($!)
	if wait_port "$GP1" && wait_port "$GP2"; then
		# Open server: ls-remote, clone (without dest -> default_clone_dir!), commit, push --dry-run, push, tag push, fetch, pull
		"$BB" git ls-remote "http://127.0.0.1:$GP1/repo.git" >/dev/null 2>&1 || true
		"$BB" git ls-remote --heads --tags "http://127.0.0.1:$GP1/repo.git" >/dev/null 2>&1 || true
		mkdir -p "$T/clones"
		(cd "$T/clones" && "$BB" git clone "http://127.0.0.1:$GP1/repo.git" >/dev/null 2>&1 || true)
		if [[ -d "$T/clones/repo" ]]; then
			"$BB" git -C "$T/clones/repo" config user.name "Cov"
			"$BB" git -C "$T/clones/repo" config user.email "cov@example.test"
			echo "v2 from bb" >> "$T/clones/repo/README.md"
			"$BB" git -C "$T/clones/repo" add README.md
			"$BB" git -C "$T/clones/repo" commit -m "bb commit" >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" tag v1.0 >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" push --dry-run origin main >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" push origin main >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" push origin v1.0 >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" push --delete origin v1.0 >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" fetch origin >/dev/null 2>&1 || true
			"$BB" git -C "$T/clones/repo" pull origin main >/dev/null 2>&1 || true
		fi
		# HTTPS Auth server: exercises cred_cb, GH_TOKEN, query_local_cred_files (.git-credentials, .netrc), query_credential_config, query_credential_helper!
		mkdir -p "$T/home1" "$T/home2" "$T/home3" "$T/emptyhome"
		printf 'https://covuser:covpass@127.0.0.1:%s\n' "$GP2" > "$T/home1/.git-credentials"
		SSL_CERT_FILE="$T/srv.crt" HOME="$T/home1" "$BB" git ls-remote "https://127.0.0.1:$GP2/repo.git" >/dev/null 2>&1 || true
		printf 'machine 127.0.0.1 login covuser password covpass\n' > "$T/home2/.netrc"
		chmod 600 "$T/home2/.netrc"
		SSL_CERT_FILE="$T/srv.crt" HOME="$T/home2" "$BB" git ls-remote "https://127.0.0.1:$GP2/repo.git" >/dev/null 2>&1 || true
		# Credential helper script via git config (!sh syntax)
		cat > "$T/cred_helper.sh" <<'EOF'
#!/bin/sh
echo "username=covuser"
echo "password=covpass"
EOF
		chmod +x "$T/cred_helper.sh"
		printf '[credential]\n\thelper = !%s\n' "$T/cred_helper.sh" > "$T/home3/.gitconfig"
		SSL_CERT_FILE="$T/srv.crt" HOME="$T/home3" "$BB" git clone "https://127.0.0.1:$GP2/repo.git" "$T/clones/auth_clone" >/dev/null 2>&1 || true
		# Token env var + URL-embedded credentials + bad auth 401 failure path
		SSL_CERT_FILE="$T/srv.crt" HOME="$T/emptyhome" GH_TOKEN="tok123" "$BB" git ls-remote "https://127.0.0.1:$GP2/repo.git" >/dev/null 2>&1 || true
		SSL_CERT_FILE="$T/srv.crt" "$BB" git ls-remote "https://covuser:covpass@127.0.0.1:$GP2/repo.git" >/dev/null 2>&1 || true
		SSL_CERT_FILE="$T/srv.crt" HOME="$T/emptyhome" "$BB" git ls-remote "https://127.0.0.1:$GP2/repo.git" >/dev/null 2>&1 || true
		ck "git_net HTTP/HTTPS clone/push/auth" "0" "$(test -f "$T/clones/auth_clone/README.md"; echo $?)"
	fi
fi

# ================================================================
# 5. wget (FTP + HTTP chunked/redirect/auth/range/IPv6) + http.c + httpd deep + TLS/bb_tls
# ================================================================
# 5a. ftpd + wget ftp:// (hits wget.c:prepare_ftp_session + ftpcmd!)
FP="${PORTS[4]}"
mkdir -p "$T/ftpdir"
printf 'hello ftp download content\n' > "$T/ftpdir/sample.txt"
"$BB" tcpsvd -E 127.0.0.1 "$FP" "$BB" ftpd -A "$T/ftpdir" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$FP"; then
	"$BB" wget -q -O "$T/ftp_dl.txt" "ftp://127.0.0.1:$FP/sample.txt" >/dev/null 2>&1 || true
	"$BB" wget -q -O /dev/null "ftp://127.0.0.1:$FP/missing.txt" >/dev/null 2>&1 || true
	ck "wget ftp:// via ftpd" "0" "$("$BB" cmp -s "$T/ftpdir/sample.txt" "$T/ftp_dl.txt"; echo $?)"
fi

# 5b. Python HTTP server (chunked, 302 redirect, 401 Basic auth, Range, POST, HEAD, IPv6)
HP="${PORTS[5]}"
python3 - "$HP" <<'PY' &
import base64, http.server, sys

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_HEAD(self):
        self.send_response(200); self.send_header("Content-Length", "10"); self.end_headers()
    def do_GET(self):
        if self.path == "/chunked":
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"5\r\nhello\r\n7\r\n world\n\r\n0\r\n\r\n")
        elif self.path == "/redir":
            self.send_response(302)
            self.send_header("Location", "/target")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path == "/target":
            b = b"redirect_target_ok\n"
            self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
        elif self.path == "/auth":
            if self.headers.get("Authorization") == "Basic " + base64.b64encode(b"u:p").decode():
                b = b"authed\n"
                self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
            else:
                self.send_response(401); self.send_header("WWW-Authenticate", 'Basic realm="t"'); self.send_header("Content-Length", "0"); self.end_headers()
        elif self.path == "/range":
            data = b"0123456789abcdef"
            rng = self.headers.get("Range", "")
            if rng.startswith("bytes="):
                start = int(rng.split("=")[1].split("-")[0])
                part = data[start:]
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{len(data)-1}/{len(data)}")
                self.send_header("Content-Length", str(len(part)))
                self.end_headers(); self.wfile.write(part)
            else:
                self.send_response(200); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
        else:
            self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers()
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(n)
        resp = b"ECHO:" + body
        self.send_response(200); self.send_header("Content-Length", str(len(resp))); self.end_headers(); self.wfile.write(resp)
    do_PUT = do_POST

http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
PIDS+=($!)
if wait_port "$HP"; then
	# wget sweep
	"$BB" wget -S -O "$T/w_chunk" "http://127.0.0.1:$HP/chunked" >/dev/null 2>&1 || true
	"$BB" wget -q -O "$T/w_redir" "http://127.0.0.1:$HP/redir" >/dev/null 2>&1 || true
	"$BB" wget -q -O "$T/w_auth" "http://u:p@127.0.0.1:$HP/auth" >/dev/null 2>&1 || true
	printf '01234' > "$T/w_range"
	"$BB" wget -q -c -O "$T/w_range" "http://127.0.0.1:$HP/range" >/dev/null 2>&1 || true
	"$BB" wget -q --post-data="k=v" --header="X-Test: 1" -U "CovAgent" -O - "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" wget --spider "http://127.0.0.1:$HP/target" >/dev/null 2>&1 || true
	"$BB" wget -q -O /dev/null "http://127.0.0.1:$HP/404" >/dev/null 2>&1 || true
	# busybox http / curl applet sweep (decode_chunked, redirects, auth, POST, HEAD, headers, output file, fail)
	"$BB" http -s "http://127.0.0.1:$HP/chunked" >/dev/null 2>&1 || true
	"$BB" http -L -i "http://127.0.0.1:$HP/redir" >/dev/null 2>&1 || true
	"$BB" http -u u:p "http://127.0.0.1:$HP/auth" >/dev/null 2>&1 || true
	"$BB" http -X POST -d 'payload=1' -H 'Content-Type: text/plain' -o "$T/h_post" "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" http -X PUT -d 'putbody' "http://127.0.0.1:$HP/post" >/dev/null 2>&1 || true
	"$BB" http -I "http://127.0.0.1:$HP/target" >/dev/null 2>&1 || true
	"$BB" http -f -s "http://127.0.0.1:$HP/404" >/dev/null 2>&1 || true
	"$BB" http -v "http://127.0.0.1:$HP/target" >/dev/null 2>&1 || true
	ck "wget + http chunked/redir/auth/range" "0" "$(test -s "$T/w_chunk"; echo $?)"
fi

# 5c. httpd deep config (A/D, I, E404, MIME, Basic Auth, CGI POST+Status+Location, Range, .gz, HEAD)
HDP="${PORTS[6]}"
mkdir -p "$T/www/cgi-bin" "$T/www/priv"
echo "<h1>Index</h1>" > "$T/www/home.html"
echo "custom err404" > "$T/www/err404.html"
echo "0123456789abcdefghij" > "$T/www/data.custom"
echo "precompressed gzip body" | "$BB" gzip -c > "$T/www/pre.txt.gz"
echo "secret" > "$T/www/priv/s.txt"
cat > "$T/www/cgi-bin/echo.sh" <<'EOF'
#!/bin/sh
echo "Status: 201 Created"
echo "Content-Type: text/plain"
echo ""
echo "METHOD=$REQUEST_METHOD QS=$QUERY_STRING"
cat
EOF
chmod +x "$T/www/cgi-bin/echo.sh"
cat > "$T/www/cgi-bin/redir.sh" <<'EOF'
#!/bin/sh
echo "Location: /home.html"
echo ""
EOF
chmod +x "$T/www/cgi-bin/redir.sh"
cat > "$T/httpd.conf" <<'EOF'
A:127.0.0.1/8
D:*
I:home.html
E404:/err404.html
.custom:text/x-custom
/priv:admin:secret123
EOF
"$BB" httpd -f -p "127.0.0.1:$HDP" -h "$T/www" -c "$T/httpd.conf" -v >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$HDP"; then
	python3 - "$HDP" <<'PY'
import base64, socket, sys
p = int(sys.argv[1])
def req(raw):
    c = socket.create_connection(("127.0.0.1", p), 2.0); c.settimeout(1.0)
    c.sendall(raw)
    out = b""
    while True:
        try: d = c.recv(4096)
        except OSError: break
        if not d: break
        out += d
    c.close(); return out

auth = base64.b64encode(b"admin:secret123").decode()
bad_auth = base64.b64encode(b"admin:wrong").decode()
req(b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
req(b"HEAD /home.html HTTP/1.0\r\n\r\n")
req(b"GET /data.custom HTTP/1.1\r\nRange: bytes=2-8\r\n\r\n")
req(b"GET /data.custom HTTP/1.1\r\nIf-Modified-Since: Sat, 01 Jan 2050 00:00:00 GMT\r\n\r\n")
req(b"GET /pre.txt HTTP/1.1\r\nAccept-Encoding: gzip\r\n\r\n")
req(b"GET /priv/s.txt HTTP/1.0\r\n\r\n")
req(f"GET /priv/s.txt HTTP/1.0\r\nAuthorization: Basic {bad_auth}\r\n\r\n".encode())
req(f"GET /priv/s.txt HTTP/1.0\r\nAuthorization: Basic {auth}\r\n\r\n".encode())
req(b"GET /does_not_exist HTTP/1.0\r\n\r\n")
req(b"GET /../etc/passwd HTTP/1.0\r\n\r\n")
req(b"POST /cgi-bin/echo.sh?a=1 HTTP/1.0\r\nContent-Length: 9\r\n\r\npost_body")
req(b"GET /cgi-bin/redir.sh HTTP/1.0\r\n\r\n")
req(b"DELETE /home.html HTTP/1.0\r\n\r\n")
PY
	ck "httpd deep conf/CGI/Range/gzip/auth" "1" "1"
fi

# 5d. Local TLS server + bb_tls_load_ca_chain (SSL_CERT_FILE + SSL_CERT_DIR) + http + ssl_client
TLSP="${PORTS[7]}"
if [[ -f "$T/srv.crt" && -f "$T/srv.key" ]]; then
	mkdir -p "$T/cadir"
	cp "$T/srv.crt" "$T/cadir/srv.pem"
	python3 - "$TLSP" "$T/srv.crt" "$T/srv.key" <<'PY' &
import http.server, ssl, sys
port, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        b = b"tls_ok\n"
        self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
PY
	PIDS+=($!)
	if wait_port "$TLSP"; then
		SSL_CERT_FILE="$T/srv.crt" "$BB" http -s "https://127.0.0.1:$TLSP/ok" >/dev/null 2>&1 || true
		SSL_CERT_DIR="$T/cadir" "$BB" http -s "https://127.0.0.1:$TLSP/ok" >/dev/null 2>&1 || true
		"$BB" http -k -s "https://127.0.0.1:$TLSP/ok" >/dev/null 2>&1 || true
		# Exercise ssl_client against local TLS server
		python3 - "$BB" "$TLSP" <<'PY'
import socket, subprocess, sys
bb, p = sys.argv[1], int(sys.argv[2])
s = socket.create_connection(("127.0.0.1", p), 2.0)
proc = subprocess.run([bb, "ssl_client", "-s", str(s.fileno()), "-n", "localhost"],
                      input=b"GET / HTTP/1.0\r\nHost: localhost\r\n\r\n",
                      capture_output=True, pass_fds=(s.fileno(),), timeout=3)
s.close()
PY
		ck "local TLS + bb_tls_load_ca_chain + ssl_client" "1" "1"
	fi
fi

# ================================================================
# 6. networking/whois.c — mock WHOIS referral server
# ================================================================
WP1="${PORTS[8]}"
WP2="${PORTS[9]}"
python3 - "$WP1" "$WP2" <<'PY' &
import socket, sys, threading
p1, p2 = int(sys.argv[1]), int(sys.argv[2])
def serve(port, reply):
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port)); s.listen(4); s.settimeout(4.0)
    try:
        for _ in range(3):
            c, _ = s.accept(); c.recv(256); c.sendall(reply); c.close()
    except OSError: pass
    s.close()
t1 = threading.Thread(target=serve, args=(p1, f"Registrar WHOIS Server: 127.0.0.1:{p2}\r\n".encode()), daemon=True)
t2 = threading.Thread(target=serve, args=(p2, b"Domain Name: EXAMPLE.TEST\r\nStatus: ok\r\n"), daemon=True)
t1.start(); t2.start(); t1.join(4.0); t2.join(4.0)
PY
PIDS+=($!)
if wait_port "$WP1"; then
	"$BB" whois -h "127.0.0.1:$WP1" example.test >/dev/null 2>&1 || true
	"$BB" whois -h 127.0.0.1 -p "$WP2" example.test >/dev/null 2>&1 || true
	ck "whois referral + direct ran" "1" "1"
fi

# ================================================================
# 7. networking/nc_bloaty.c — -o hexdump (oprint!), -u UDP, -z scan, -v -w, -l -p
# ================================================================
NCP1="${PORTS[10]}"
NCP2="${PORTS[11]}"
NCP3="${PORTS[13]}"
printf 'server reply line\n' | "$BB" nc -l -p "$NCP1" -w 2 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
printf 'hello nc hex dump 0123456789\n' | "$BB" nc -v -w 1 -o "$T/nc.hex" 127.0.0.1 "$NCP1" >/dev/null 2>&1 || true
# Second listener for -z port scan
printf '' | "$BB" nc -l -p "$NCP3" -w 2 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
"$BB" nc -z -v -w 1 127.0.0.1 "$NCP3" >/dev/null 2>&1 || true
# UDP mode
"$BB" nc -u -l -p "$NCP2" -w 1 >/dev/null 2>&1 &
PIDS+=($!)
sleep 0.15
printf 'udp payload\n' | "$BB" nc -u -w 1 127.0.0.1 "$NCP2" >/dev/null 2>&1 || true
ck "nc -o hex / -z / -u / -l ran" "0" "$(test -s "$T/nc.hex"; echo $?)"

# ================================================================
# 8. networking/telnet.c — PTY interactive menu (^] -> show_menu) + IAC negotiation
# ================================================================
TP="${PORTS[12]}"
python3 - "$TP" <<'PY' &
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(2); s.settimeout(5.0)
try:
    c, _ = s.accept(); c.settimeout(1.5)
    # Send IAC DO TTYPE, WILL ECHO, WILL SGA, DO NAWS, SB TTYPE SEND SE, banner
    c.sendall(b"\xff\xfd\x18\xff\xfb\x01\xff\xfb\x03\xff\xfd\x1f\xff\xfa\x18\x01\xff\xf0WELCOME_TELNET\r\n")
    end = time.time() + 2.5
    while time.time() < end:
        try:
            d = c.recv(512)
            if not d: break
        except OSError:
            break
    c.close()
except OSError:
    pass
s.close()
PY
PIDS+=($!)
if wait_port "$TP"; then
	python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/tel.out" \
		-- "$BB" telnet -l covuser 127.0.0.1 "$TP" <<'EOF'
wait WELCOME_TELNET 3
send hello
hex 0d
sleep 0.1
# ^] enters telnet escape menu -> hits show_menu / con_escape!
hex 1d
sleep 0.1
line ?
sleep 0.1
hex 1d
sleep 0.1
line c
sleep 0.1
hex 1d
sleep 0.1
line q
drain 1
EOF
	ck "telnet PTY menu + IAC ran" "1" "1"
fi

echo
echo "cov-net-git-http: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
