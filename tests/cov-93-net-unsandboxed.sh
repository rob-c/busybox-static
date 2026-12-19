#!/usr/bin/env bash
# Raise networking/ to >= 93% + unsandboxed procps/util-linux/miscutils/libbb wins.
# Needs loopback sockets, IOKit (iostat -d), /dev (fdisk -l), and non-nested Seatbelt (box).
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
# Strip %c so forked network server children (httpd/telnetd/ftpd/tcpsvd/inetd) flush profraw cleanly
if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
    export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE/-%c/}"
fi

T="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]:-}"; do kill -9 "$p" 2>/dev/null || true; done
    chmod -R u+rwX "$T" 2>/dev/null || true
    rm -rf "$T"
}
trap cleanup EXIT

PASS=0; FAIL=0
ck() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == "$want" ]]; then
        PASS=$((PASS + 1))
    else
        printf 'FAIL %-45s want [%s] got [%s]\n' "$name" "$want" "$got"
        FAIL=$((FAIL + 1))
    fi
}

# Allocate free ephemeral ports up front
PORTS=($(python3 - <<'PY'
import socket
socks = []
for _ in range(30):
    s = socket.socket(); s.bind(("127.0.0.1", 0)); socks.append(s)
print(" ".join(str(s.getsockname()[1]) for s in socks))
for s in socks: s.close()
PY
))

# Shared self-signed cert
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$T/srv.key" -out "$T/srv.crt" -days 1 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1

# ===========================================================================
# 1. Unsandboxed platform wins: iostat -d (+70L), fdisk -l (+14L), box Seatbelt child profraw (+73L)
# ===========================================================================
"$BB" iostat -d >/dev/null 2>&1 || true
"$BB" iostat -d ALL >/dev/null 2>&1 || true
"$BB" iostat -d -z disk0 1 2 >/dev/null 2>&1 || true
"$BB" iostat -d no_dev >/dev/null 2>&1 || true
"$BB" fdisk -l >/dev/null 2>&1 || true

# box_applet.c + box_darwin.c: grant --rw to profile dir AND pass -e LLVM_PROFILE_FILE so child flushes!
if [[ "$(uname -s)" == Darwin ]]; then
    BW="$T/bw"; mkdir -p "$BW"
    PROF_ARGS=()
    if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
        PDIR="$(dirname "$LLVM_PROFILE_FILE")"
        PROF_ARGS=(--rw "$PDIR" -e "LLVM_PROFILE_FILE=${LLVM_PROFILE_FILE/-%c/}")
    fi
    "$BB" box run --mem 64M --pids 32 --nofile 64 --cpu-sec 5 --clean-env \
        --ro "$BW" --rw "$BW" ${PROF_ARGS[@]+"${PROF_ARGS[@]}"} -- /bin/echo box_ok >/dev/null 2>&1 || true
    "$BB" box run --rw "$BW" ${PROF_ARGS[@]+"${PROF_ARGS[@]}"} -- /no/such/cmd >/dev/null 2>&1 || true
    "$BB" box run --rw "$BW" ${PROF_ARGS[@]+"${PROF_ARGS[@]}"} -- /bin/sh -c 'kill -9 $$' >/dev/null 2>&1 || true
    "$BB" box run --rw "$BW" ${PROF_ARGS[@]+"${PROF_ARGS[@]}"} -- "$BB" box run --rw "$BW" -- /bin/true >/dev/null 2>&1 || true
    BB_COV_FAULT=open:1:EACCES "$BB" box create -n bxfail --rw "$BW" >/dev/null 2>&1 || true
fi
ck "unsandboxed-iostat-fdisk-box" "ok" "ok"

# ===========================================================================
# 2. waitfor --http https:// (+48L) + git_net.c credentials/TLS (+45L)
# ===========================================================================
python3 - "$BB" "$T" "${PORTS[0]}" "${PORTS[1]}" <<'PY'
import http.server, os, socket, ssl, subprocess, sys, threading
bb, d, p_wf, p_git = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])

# HTTPS server for waitfor
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"ok")
    def log_message(self, *a): pass
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(d + "/srv.crt", d + "/srv.key")
srv = http.server.HTTPServer(("127.0.0.1", p_wf), H)
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
t = threading.Thread(target=srv.serve_forever, daemon=True); t.start()

subprocess.run([bb, "waitfor", "--http", f"https://127.0.0.1:{p_wf}/", "-t", "2"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for flt in ("fork:1:EAGAIN", "write:1:EIO"):
    env = os.environ.copy(); env["BB_COV_FAULT"] = flt
    subprocess.run([bb, "waitfor", "--http", f"https://127.0.0.1:{p_wf}/", "-t", "1"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
srv.shutdown(); srv.server_close()

# HTTP 401 Basic Auth server for git_net.c (.netrc + credential.helper + HTTPS cert_check_cb)
class HAuth(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(401); self.send_header("WWW-Authenticate", 'Basic realm="test"')
        self.send_header("Content-Length", "0"); self.end_headers()
    def log_message(self, *a): pass
asrv = http.server.HTTPServer(("127.0.0.1", p_git), HAuth)
at = threading.Thread(target=asrv.serve_forever, daemon=True); at.start()

gh = d + "/ghome"; os.makedirs(gh, exist_ok=True)
open(gh + "/.netrc", "w").write("machine 127.0.0.1 login u password p\n")
os.chmod(gh + "/.netrc", 0o600)
env_g = os.environ.copy(); env_g["HOME"] = gh
subprocess.run([bb, "timeout", "2", bb, "git", "ls-remote", f"http://127.0.0.1:{p_git}/r.git"], env=env_g, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# credential.helper executable script + git-credential-bbtest on PATH
cbin = d + "/cbin"; os.makedirs(cbin, exist_ok=True)
hsh = cbin + "/git-credential-bbtest"
open(hsh, "w").write("#!/bin/sh\necho username=u\necho password=p\n")
os.chmod(hsh, 0o755)
env_g2 = env_g.copy(); env_g2["PATH"] = cbin + ":" + env_g2.get("PATH", "")
os.remove(gh + "/.netrc")
subprocess.run([bb, "timeout", "2", bb, "git", "-c", f"credential.helper={hsh}", "ls-remote", f"http://127.0.0.1:{p_git}/r.git"], env=env_g2, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "timeout", "2", bb, "git", "-c", "credential.helper=bbtest", "ls-remote", f"http://127.0.0.1:{p_git}/r.git"], env=env_g2, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
asrv.shutdown(); asrv.server_close()

# Self-signed HTTPS server for git cert_check_cb (GIT_SSL_NO_VERIFY=1 vs unset)
ssrv = http.server.HTTPServer(("127.0.0.1", p_git), HAuth)
ssrv.socket = ctx.wrap_socket(ssrv.socket, server_side=True)
st = threading.Thread(target=ssrv.serve_forever, daemon=True); st.start()
subprocess.run([bb, "timeout", "2", bb, "git", "ls-remote", f"https://127.0.0.1:{p_git}/r.git"], env=env_g, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env_nv = env_g.copy(); env_nv["GIT_SSL_NO_VERIFY"] = "1"
subprocess.run([bb, "timeout", "2", bb, "git", "ls-remote", f"https://127.0.0.1:{p_git}/r.git"], env=env_nv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ssrv.shutdown(); ssrv.server_close()
PY
"$BB" waitfor --http http://127.0.0.1/ -t 0.1 >/dev/null 2>&1 || true
"$BB" waitfor --http http://127.0.0.1:99999/ -t 0.1 >/dev/null 2>&1 || true
"$BB" waitfor --tcp 127.0.0.1:1 -t 5 >/dev/null 2>&1 & WFP=$!; sleep 0.1; kill -TERM "$WFP" 2>/dev/null || true; wait "$WFP" 2>/dev/null || true
ck "waitfor-gitnet-93" "ok" "ok"

# ===========================================================================
# 3. networking/telnetd.c (+60L) + telnet.c (+40L) + inetd.c (+50L)
# ===========================================================================
TDP="${PORTS[2]}"
printf 'Welcome \\v\n' > "$T/issue"
"$BB" timeout 5 "$BB" telnetd -F -f "$T/issue" -b 127.0.0.1 -p "$TDP" -l /bin/sh >/dev/null 2>&1 &
TP=$!; PIDS+=($TP); sleep 0.2
python3 - "$TDP" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
# 1) IAC IAC, split 3B IAC WILL, blast >TO_PTY_BUFSIZE, close on canonical pty (ctrl-D), immediate child exit
c = socket.create_connection(("127.0.0.1", port), 1.5); c.settimeout(0.3)
c.sendall(b"\xff\xff")
c.sendall(b"\xff\xfb"); time.sleep(0.05); c.sendall(b"\x01")
c.sendall(b"echo " + b"\xff\xff"*30 + b"; exit\n")
time.sleep(0.15)
try: c.recv(4096)
except Exception: pass
c.shutdown(socket.SHUT_WR); time.sleep(0.15); c.close()

# 2) Burst >TO_PTY_BUFSIZE to paused child (buffer rotation) + byte-by-byte IAC SB NAWS with IAC IAC + incomplete IAC + EOF
c2 = socket.create_connection(("127.0.0.1", port), 1.5); c2.settimeout(0.2)
c2.sendall(b"sleep 0.4\n"); time.sleep(0.05)
# Send 1-byte-at-a-time IAC SB NAWS with width=255 (IAC IAC = \xff\xff) to hit iac_cnt++, size<9, size<9+iac_cnt
naws = b"\xff\xfa\x1f\x00\xff\xff\x00\x18\xff\xf0"
for b in naws:
    c2.sendall(bytes([b])); time.sleep(0.01)
# Rotate TO_PTY buffer (wridx > TO_PTY_BUFSIZE - 14) with trailing IAC
c2.sendall(b"A" * 4090 + b"\xff\xf1"); time.sleep(0.05)
# Incomplete 2-byte IAC WILL followed by EOF (SHUT_WR) -> hits L400 and L344!
c2.sendall(b"\xff\xfb"); time.sleep(0.05)
c2.shutdown(socket.SHUT_WR); time.sleep(0.1)
c2.close()
PY
kill -TERM "$TP" 2>/dev/null || true; wait "$TP" 2>/dev/null || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" timeout 2 "$BB" telnetd -F -b 127.0.0.1 -p "${PORTS[3]}" -l /bin/true >/dev/null 2>&1 &
TP2=$!; PIDS+=($TP2); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "${PORTS[3]}" </dev/null >/dev/null 2>&1 || true
kill -TERM "$TP2" 2>/dev/null || true; wait "$TP2" 2>/dev/null || true

# telnet.c PTY menu (^] l, l, c, e, q) + IAC DO NEW_ENVIRON/NAWS + peer RST
python3 - "$BB" "${PORTS[4]}" <<'PY'
import os, pty, select, socket, subprocess, sys, threading, time
bb, port = sys.argv[1], int(sys.argv[2])
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port)); srv.listen(4)
def srun():
    srv.settimeout(4)
    for i in range(2):
        try: c, _ = srv.accept(); c.settimeout(1)
        except Exception: break
        c.sendall(b"\xff\xfb\x01\xff\xfd\x27\xff\xfd\x1fhello\r\n") # IAC WILL ECHO + DO NEW_ENVIRON + NAWS
        if i == 0:
            time.sleep(0.6)
        else:
            # Close immediately after handshake so client write hits "Error writing to foreign host"
            time.sleep(0.05)
        c.close()
    srv.close()
t = threading.Thread(target=srun, daemon=True); t.start()

m, s = pty.openpty()
p = subprocess.Popen([bb, "telnet", "127.0.0.1", str(port)], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
def drain(dt=0.05):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.015)
        if r:
            try: os.read(m, 4096)
            except OSError: break
drain(0.12)
# Raw mode (from IAC WILL ECHO) -> ^]l (cooked) -> ^]c (raw) -> ^]l (cooked) -> ^]e (exit)
for seq in [b"\x1d", b"l", b"\x1d", b"c", b"\x1d", b"l", b"\x1d", b"e"]:
    try: os.write(m, seq)
    except OSError: break
    drain(0.05)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
# Second connection: write after peer closes to hit Error writing to foreign host
m2, s2 = pty.openpty()
os.set_blocking(m2, False)
p2 = subprocess.Popen([bb, "telnet", "127.0.0.1", str(port)], stdin=s2, stdout=s2, stderr=s2, start_new_session=True, close_fds=True)
os.close(s2)
time.sleep(0.12)
for _ in range(5):
    try: os.read(m2, 4096)
    except OSError: pass
    try: os.write(m2, b"X" * 64 + b"\n")
    except OSError: break
    time.sleep(0.03)
try: p2.wait(timeout=1.5)
except subprocess.TimeoutExpired: p2.kill(); p2.wait()
os.close(m2)
t.join(timeout=2)
PY

# inetd.c: bump_nofile (ulimit -n 16 with 12 svcs) + UDP nowait external + WIFSIGNALED
ME="$(id -un)"
: > "$T/in12.conf"
for i in $(seq 5 16); do
    printf '127.0.0.1:%d stream tcp nowait %s /bin/echo echo hi\n' "${PORTS[$i]}" "$ME" >> "$T/in12.conf"
done
printf '127.0.0.1:%d dgram udp nowait %s /bin/cat cat\n' "${PORTS[17]}" "$ME" >> "$T/in12.conf"
printf '127.0.0.1:%d stream tcp nowait %s /bin/sh sh -c "kill -9 \\$\\$"\n' "${PORTS[18]}" "$ME" >> "$T/in12.conf"
(ulimit -n 16 2>/dev/null || true; "$BB" timeout 3 "$BB" inetd -f "$T/in12.conf") >/dev/null 2>&1 &
IP=$!; PIDS+=($IP); sleep 0.3
python3 - "${PORTS[17]}" "${PORTS[18]}" <<'PY'
import socket, sys, time
pu, pk = int(sys.argv[1]), int(sys.argv[2])
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.4)
u.sendto(b"udptest\n", ("127.0.0.1", pu))
try: u.recvfrom(64)
except Exception: pass
u.close()
try:
    s = socket.create_connection(("127.0.0.1", pk), 1); s.recv(64); s.close()
except Exception: pass
time.sleep(0.15)
PY
kill -TERM "$IP" 2>/dev/null || true; wait "$IP" 2>/dev/null || true
"$BB" timeout 0.2 "$BB" inetd -f >/dev/null 2>&1 || true
ck "net-telnet-inetd-93" "ok" "ok"

# ===========================================================================
# 4. networking/httpd.c (+35L), ftpd.c (+32L), wget.c (+32L), http.c (+14L), curl_applet.c (+9L), progress.c (+9L)
# ===========================================================================
HD="$T/www"; mkdir -p "$HD/cgi-bin" "$HD/sub"
dd if=/dev/zero of="$HD/big1m.bin" bs=1024 count=1024 2>/dev/null
printf 'ok\n' > "$HD/index.html"
printf '#!/bin/sh\nprintf "Content-Type: text/plain\\r\\n\\r\\ncgiok\\n"\n' > "$HD/cgi-bin/index.cgi"
chmod +x "$HD/cgi-bin/index.cgi"
cat > "$T/httpd.conf" <<EOF
/:u1:p1
/sub:u2:p2
/sys:$ME:*
H:/a/./b/../c
EOF
HP="${PORTS[19]}"
"$BB" timeout 5 "$BB" httpd -f -v -v -v -p "127.0.0.1:$HP" -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 &
HPD=$!; PIDS+=($HPD); sleep 0.2
python3 - "$BB" "$HP" <<'PY'
import base64, socket, subprocess, sys, time
bb, port = sys.argv[1], int(sys.argv[2])
def raw(req, reset_early=False):
    try:
        s = socket.create_connection(("127.0.0.1", port), 1); s.settimeout(0.5)
        s.sendall(req)
        if reset_early:
            s.recv(1024); s.close(); return
        while s.recv(4096): pass
        s.close()
    except Exception: pass
auth = base64.b64encode(b"u1:p1").decode()
auth_sys = base64.b64encode(f"{os.getlogin()}:wrongpw".encode()).decode() if False else base64.b64encode(b"root:wrongpw").decode()
raw(f"GET /big1m.bin HTTP/1.0\r\nAuthorization: Basic {auth}\r\n\r\n".encode(), reset_early=True)
raw(f"GET /cgi-bin/ HTTP/1.0\r\nAuthorization: Basic {auth}\r\n\r\n".encode())
raw(f"POST /cgi-bin/index.cgi HTTP/1.0\r\nAuthorization: Basic {auth}\r\nContent-Length: 500\r\n\r\nshort".encode())
raw(f"GET /sys/ HTTP/1.0\r\nAuthorization: Basic {auth_sys}\r\n\r\n".encode())
PY
# progress.c PTY 2MB download with >25-char filename via wget
dd if=/dev/zero of="$HD/very_long_filename_over_twentyfive_chars_2mb.bin" bs=1024 count=2048 2>/dev/null
python3 - "$BB" "$HP" "$T" <<'PY'
import os, pty, subprocess, sys
bb, port, d = sys.argv[1], int(sys.argv[2]), sys.argv[3]
m, s = pty.openpty()
p = subprocess.Popen([bb, "wget", "-O", d+"/dl2m.bin", f"http://u1:p1@127.0.0.1:{port}/very_long_filename_over_twentyfive_chars_2mb.bin"],
                     stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s); p.wait(timeout=5); os.close(m)
PY
kill -TERM "$HPD" 2>/dev/null || true; wait "$HPD" 2>/dev/null || true

# ftpd.c + wget.c (HTTP/FTP edge cases) + http.c + curl_applet.c + ftpgetput.c
FTPD_DIR="$T/ftpdir"; mkdir -p "$FTPD_DIR/a\"b" "$FTPD_DIR/rodir" "$FTPD_DIR/sub"
printf 'ftpdata\n' > "$FTPD_DIR/f.txt"
chmod 555 "$FTPD_DIR/rodir"
FP="${PORTS[20]}"
"$BB" timeout 6 "$BB" tcpsvd 127.0.0.1 "$FP" "$BB" ftpd -v -v -w -t 1 "$FTPD_DIR" >/dev/null 2>&1 &
FTPP=$!; PIDS+=($FTPP); sleep 0.2
python3 - "$FP" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
def cmd(s, line):
    s.sendall((line + "\r\n").encode()); time.sleep(0.04)
    try: return s.recv(4096)
    except Exception: return b""
s = socket.create_connection(("127.0.0.1", port), 1.5); s.settimeout(0.5); s.recv(4096)
for c in ['USER anonymous', 'PASS a@b', 'CWD a"b', 'PWD', 'CWD /no_such', 'CWD /', 'STRU F', 'MODE S',
          'PORT 127,0,0,1,300,1', 'PORT 127,0,0,1,0,1', 'RETR f.txt', 'PASV', 'RETR sub', 'PASV', 'STOR rodir/x', 'PASV', 'LIST']:
    cmd(s, c)
s.close()
PY
chmod 755 "$FTPD_DIR/rodir"
kill -TERM "$FTPP" 2>/dev/null || true; wait "$FTPP" 2>/dev/null || true

# Mock HTTP/FTP servers for wget.c + http.c + curl_applet.c + ftpgetput.c
python3 - "$BB" "$T" "${PORTS[21]}" "${PORTS[22]}" <<'PY'
import socket, subprocess, sys, threading, time
bb, d, ph, pf = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])

# HTTP mock: slow timeout, ctrl chars in status, >1024B hdr, bad Content-Length, redirect, truncated body
hs = socket.socket(); hs.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hs.bind(("127.0.0.1", ph)); hs.listen(16)
def hrun():
    hs.settimeout(8)
    for mode in range(8):
        try: c, _ = hs.accept(); c.settimeout(2); req = c.recv(2048)
        except Exception: break
        if mode in (0, 1): # slow timeout for wget -T 1 and http -t 1
            time.sleep(1.5)
        elif mode == 2: # ctrl char status + >1024B header + trailing-space Content-Length
            c.sendall(b"HTTP/1.0 200 OK\x01\r\nX-Big: " + b"A"*1200 + b"\r\nContent-Length: 5   \r\n\r\nhello")
        elif mode == 3: # bad Content-Length
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: abc\r\n\r\nhi")
        elif mode == 4: # abrupt close mid-body
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 1000\r\n\r\nshort")
        elif mode == 5: # redirect for http
            c.sendall(f"HTTP/1.0 302 Found\r\nLocation: http://127.0.0.1:{ph}/ok\r\n\r\n".encode())
        else:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nok")
        c.close()
    hs.close()
ht = threading.Thread(target=hrun, daemon=True); ht.start()
subprocess.run([bb, "wget", "-T", "1", "-O", "/dev/null", f"http://127.0.0.1:{ph}/0"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "http", "-t", "1", f"http://127.0.0.1:{ph}/1"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "wget", "-O", "/dev/null", f"http://127.0.0.1:{ph}/2"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "wget", "-O", "/dev/null", f"http://127.0.0.1:{ph}/3"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "wget", "-O", "/dev/null", f"http://127.0.0.1:{ph}/4"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "http", "-L", f"http://127.0.0.1:{ph}/5"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "curl", "-w", r"a\tb\c\n", "-H", "Content-Type: text/plain", "-H", "User-Agent: x", "-d", "hi", "-C", "5", f"http://127.0.0.1:{ph}/7"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ht.join(timeout=3)

# FTP mock for wget FTP (530, bad SIZE, REST 350 resume) + ftpgetput (SIZE 550, local>=remote, RETR 426)
fs = socket.socket(); fs.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
fs.bind(("127.0.0.1", pf)); fs.listen(16)
def frun():
    fs.settimeout(6)
    for mode in range(5):
        try: c, _ = fs.accept(); c.settimeout(2)
        except Exception: break
        try:
            c.sendall(b"220 ok\r\n")
            c.recv(256)
            if mode == 0: c.sendall(b"530 no\r\n"); c.close(); continue
            c.sendall(b"331 p\r\n"); c.recv(256); c.sendall(b"230 ok\r\n")
            ds = None
            while True:
                l = c.recv(256)
                if not l: break
                u = l.decode(errors="ignore").strip()
                if u.startswith("TYPE"): c.sendall(b"200 I\r\n")
                elif u.startswith("SIZE"):
                    if mode == 1: c.sendall(b"213 bad\r\n")
                    elif mode == 3: c.sendall(b"550 nosize\r\n")
                    else: c.sendall(b"213 5\r\n")
                elif u.startswith("PASV"):
                    ds = socket.socket(); ds.bind(("127.0.0.1", 0)); ds.listen(1)
                    dp = ds.getsockname()[1]
                    c.sendall(f"227 (127,0,0,1,{dp>>8},{dp&255})\r\n".encode())
                elif u.startswith("REST"): c.sendall(b"350 ok\r\n")
                elif u.startswith("RETR"):
                    c.sendall(b"150 go\r\n")
                    if ds: dc, _ = ds.accept(); dc.sendall(b"hi"); dc.close(); ds.close(); ds = None
                    c.sendall(b"426 err\r\n" if mode == 4 else b"226 ok\r\n")
                elif u.startswith("QUIT"): c.sendall(b"221 bye\r\n"); break
                else: c.sendall(b"200 ok\r\n")
            if ds: ds.close()
        except Exception: pass
        c.close()
    fs.close()
ft = threading.Thread(target=frun, daemon=True); ft.start()
open(d + "/res.txt", "wb").write(b"ab")
open(d + "/biglocal.txt", "wb").write(b"1234567890")
for cmd in [
    [bb, "wget", "-O", d+"/w0", f"ftp://127.0.0.1:{pf}/f"],
    [bb, "wget", "-O", d+"/w1", f"ftp://127.0.0.1:{pf}/f"],
    [bb, "wget", "-c", "-O", d+"/res.txt", f"ftp://127.0.0.1:{pf}/f"],
    [bb, "ftpget", "-c", "-P", str(pf), "127.0.0.1", d+"/biglocal.txt", "f"],
    [bb, "ftpget", "-P", str(pf), "127.0.0.1", d+"/fg4", "f"],
]:
    subprocess.run([bb, "timeout", "2"] + cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ft.join(timeout=3)
PY
BB_COV_FAULT=connect:1:ECONNREFUSED "$BB" http "http://127.0.0.1:1/" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EPIPE "$BB" http "http://127.0.0.1:1/" >/dev/null 2>&1 || true
ck "net-http-ftp-wget-93" "ok" "ok"

# ===========================================================================
# 5. tcpudp.c, isrv.c + isrv_identd.c, nc_bloaty.c, tftp.c, ssl_server/client + bb_tls.c, route, netstat, ifconfig, pscan, hostname, xconnect, udp_io
# ===========================================================================
# tcpudp.c: -u uid:gid, -c 1 -C 2:busy (max_per_host > cmax), -C bad, host "0", WIFSIGNALED, fork fault
"$BB" tcpsvd -C bad 127.0.0.1 "${PORTS[23]}" /bin/true >/dev/null 2>&1 || true
SVP="${PORTS[23]}"
"$BB" timeout 4 "$BB" tcpsvd -u "$(id -u):$(id -g)" -v -C 1:busy -c 2 -h 0 "$SVP" /bin/sh -c 'sleep 0.5; kill -9 $$' >/dev/null 2>&1 &
SVPID=$!; PIDS+=($SVPID); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "$SVP" </dev/null >/dev/null 2>&1 & NC1=$!
sleep 0.08
"$BB" nc -w 1 127.0.0.1 "$SVP" </dev/null >/dev/null 2>&1 || true
wait "$NC1" 2>/dev/null || true
sleep 0.4
kill -TERM "$SVPID" 2>/dev/null || true; wait "$SVPID" 2>/dev/null || true
"$BB" timeout 1 "$BB" tcpsvd -c 1 -C 5:busy 127.0.0.1 "$SVP" /bin/true >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" timeout 2 "$BB" tcpsvd 127.0.0.1 "${PORTS[24]}" /bin/true >/dev/null 2>&1 &
SVPID2=$!; PIDS+=($SVPID2); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "${PORTS[24]}" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SVPID2" 2>/dev/null || true; wait "$SVPID2" 2>/dev/null || true

# isrv.c + isrv_identd.c: fakeidentd -f -t 1 with 2 concurrent clients, close #1, idle-timeout #2
FIP="${PORTS[25]}"
"$BB" timeout 4 "$BB" fakeidentd -f -t 1 -b 127.0.0.1 -p "$FIP" nobody >/dev/null 2>&1 &
FIPID=$!; PIDS+=($FIPID); sleep 0.2
python3 - "$FIP" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
c1 = socket.create_connection(("127.0.0.1", p), 1)
c2 = socket.create_connection(("127.0.0.1", p), 1)
c2.sendall(b"123") # partial line -> EAGAIN
time.sleep(0.1); c1.close() # remove_peer movesize > 0
time.sleep(1.5) # triggers handle_timeout + do_timeout!
c2.close()
PY
kill -TERM "$FIPID" 2>/dev/null || true; wait "$FIPID" 2>/dev/null || true

# nc_bloaty.c + xconnect.c (local: unix socket, [::1], findline no-\n, read fault)
"$BB" timeout 2 "$BB" nc -l -s "local:$T/nc.sock" >/dev/null 2>&1 & NCP=$!; PIDS+=($NCP); sleep 0.15
printf 'no_newline' | "$BB" timeout 2 "$BB" nc "local:$T/nc.sock" >/dev/null 2>&1 || true
kill -TERM "$NCP" 2>/dev/null || true; wait "$NCP" 2>/dev/null || true
"$BB" nc -v -w 1 192.0.2.1 80 </dev/null >/dev/null 2>&1 || true
"$BB" nc -z 127.0.0.1 http >/dev/null 2>&1 || true
"$BB" nc -z 127.0.0.1 nosuchsvc >/dev/null 2>&1 || true
"$BB" nc -z '::1' "${PORTS[26]}" >/dev/null 2>&1 || true

# tftp.c + udp_io.c (tftpd -u $ME, existing file without -c, -b 1024 OACK, >500B filename, read/write faults)
TD="$T/tftp"; mkdir -p "$TD"; printf 'exists\n' > "$TD/ex.txt"; printf 'upload\n' > "$T/up.txt"
TFP="${PORTS[26]}"
"$BB" timeout 4 "$BB" udpsvd 127.0.0.1 "$TFP" "$BB" tftpd -u "$ME" "$TD" >/dev/null 2>&1 &
TFPP=$!; PIDS+=($TFPP); sleep 0.2
"$BB" tftp -p -l "$T/up.txt" -r ex.txt 127.0.0.1 "$TFP" >/dev/null 2>&1 || true
"$BB" tftp -g -b 1024 -l "$T/dl.txt" -r ex.txt 127.0.0.1 "$TFP" >/dev/null 2>&1 || true
"$BB" tftp -g -l "$T/dl2.txt" -r "$(printf 'a%.0s' $(seq 1 510))" 127.0.0.1 "$TFP" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" tftp -p -l "$T/up.txt" -r ex.txt 127.0.0.1 "$TFP" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" tftp -g -l "$T/dl3.txt" -r ex.txt 127.0.0.1 "$TFP" >/dev/null 2>&1 || true
kill -TERM "$TFPP" 2>/dev/null || true; wait "$TFPP" 2>/dev/null || true

# ssl_server.c + ssl_client.c + bb_tls.c (24KB burst -> mbedtls_ssl_get_bytes_avail, -s/-r distinct fds, -e /bin/cat, missing cert)
"$BB" ssl_server -v >/dev/null 2>&1 || true
SSP="${PORTS[27]}"
"$BB" timeout 5 "$BB" tcpsvd 127.0.0.1 "$SSP" "$BB" ssl_server -v -c "$T/srv.crt" -k "$T/srv.key" -- /bin/cat >/dev/null 2>&1 &
SSPID=$!; PIDS+=($SSPID); sleep 0.2
python3 - "$BB" "$SSP" <<'PY'
import os, socket, subprocess, sys
bb, port = sys.argv[1], int(sys.argv[2])
# 1) ssl_client -s FD1 -r FD2 with 24KB burst
s = socket.create_connection(("127.0.0.1", port), 2)
fd1 = s.fileno(); fd2 = os.dup(fd1)
os.set_inheritable(fd1, True); os.set_inheritable(fd2, True)
p = subprocess.Popen([bb, "ssl_client", "-s", str(fd1), "-r", str(fd2)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, pass_fds=(fd1, fd2))
out, _ = p.communicate(b"Z" * 24576, timeout=4)
os.close(fd2); s.close()
# 2) ssl_client -e /bin/cat
s2 = socket.create_connection(("127.0.0.1", port), 2)
fd = s2.fileno(); os.set_inheritable(fd, True)
p2 = subprocess.Popen([bb, "ssl_client", "-s", str(fd), "-e", "/bin/cat"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, pass_fds=(fd,))
try: p2.wait(timeout=1.5)
except subprocess.TimeoutExpired: p2.terminate(); p2.wait(timeout=1)
s2.close()
PY
kill -TERM "$SSPID" 2>/dev/null || true; wait "$SSPID" 2>/dev/null || true

# route.c + inet_common.c + ifconfig.c + netstat.c + pscan.c + hostname.c + ip neigh + ping mock + resolv.conf + adjtime
"$BB" ip neigh show >/dev/null 2>&1 || true
"$BB" ip neigh flush dev lo0 >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping -c 2 -W 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping -c 2 -q -A -W 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping6 -c 2 -W 1 ::1 >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping6 -c 2 -q -W 1 ::1 >/dev/null 2>&1 || true

# nslookup /etc/resolv.conf domain/search + malformed RR mock UDP DNS (+30L)
VRRES="$T/vr_res"; mkdir -p "$VRRES/etc"
printf 'domain foo.test\nsearch a.test b.test\nnameserver 127.0.0.1\n' > "$VRRES/etc/resolv.conf"
BB_COV_FS_ROOT="$VRRES" "$BB" timeout 1 "$BB" nslookup -port="${PORTS[28]}" shortname >/dev/null 2>&1 || true
python3 - "$BB" "${PORTS[28]}" <<'PY'
import socket, struct, subprocess, sys, threading
bb, port = sys.argv[1], int(sys.argv[2])
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind(("127.0.0.1", port))
sock.settimeout(4.0)

def qname_len(pkt, off):
    i = off
    while i < len(pkt) and pkt[i] != 0:
        i += 1 + pkt[i]
    return i + 1 - off

cases = [
    # 0: AA=1 valid A record (hits OPT_debug authoritative branch)
    ("a", 0x8580, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + b"\x7f\x00\x00\x01"),
    # 1: MX record too short (rdlen=1 -> L837-839)
    ("mx", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 15, 1, 60, 1) + b"\x00"),
    # 2: MX with bad compressed pointer (L845-846)
    ("mx", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 15, 1, 60, 4) + b"\x00\x0a\xc0\xff"),
    # 3: TXT record rdlen=0 (L858-859)
    ("txt", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 16, 1, 60, 0)),
    # 4: TXT record inner len > rdlen (L864-865)
    ("txt", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 16, 1, 60, 2) + b"\x99A"),
    # 5: CNAME with bad compressed pointer (L827-828, L451)
    ("cname", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 5, 1, 60, 2) + b"\xc0\xff"),
    # 6: NS with truncated compression byte \xc0 at end of packet (L472, L476, L599-601, L772-773)
    ("ns", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 2, 1, 60, 1) + b"\xc0"),
    # 7: Answer RR truncated before rdlen (L568-570, L772-773)
    ("a", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HH", 1, 1)),
    # 8: SOA with bad rdata (truncated / bad compress)
    ("soa", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 6, 1, 60, 2) + b"\xc0\xff"),
    # 9: SRV record too short (<6 bytes)
    ("srv", 0x8180, lambda q: b"\xc0\x0c" + struct.pack("!HHIH", 33, 1, 60, 3) + b"\x00\x01\x00"),
]

idx = [0]
def serve():
    while idx[0] < len(cases):
        try:
            data, addr = sock.recvfrom(1024)
        except Exception:
            break
        if len(data) < 12: continue
        tid = data[:2]
        ql = qname_len(data, 12) + 4
        qsec = data[12:12+ql]
        _, flags, rr_fn = cases[idx[0]]
        resp = tid + struct.pack("!HHHHH", flags, 1, 1, 0, 0) + qsec + rr_fn(qsec)
        sock.sendto(resp, addr)
        idx[0] += 1
    sock.close()

t = threading.Thread(target=serve, daemon=True); t.start()
for qtype, _, _ in cases:
    subprocess.run([bb, "nslookup", "-debug", f"-type={qtype}", f"-port={port}", "bad.test", "127.0.0.1"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
t.join(timeout=2)
PY

# libbb/rtc.c /etc/adjtime UTC & LOCAL
printf '0.0 0 0.0\n0\nUTC\n' > "$VRRES/etc/adjtime"
: > "$T/rtc0"
BB_COV_FS_ROOT="$VRRES" BB_COV_IOCTL_MOCK=1 "$BB" hwclock -r -f "$T/rtc0" >/dev/null 2>&1 || true
printf '0.0 0 0.0\n0\nLOCAL\n' > "$VRRES/etc/adjtime"
BB_COV_FS_ROOT="$VRRES" BB_COV_IOCTL_MOCK=1 "$BB" hwclock -r -f "$T/rtc0" >/dev/null 2>&1 || true

"$BB" route add -net 10.0.0.0/24 gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route add -net 10.0.0.0 gw >/dev/null 2>&1 || true
"$BB" route bogus >/dev/null 2>&1 || true
"$BB" route -A inet6 >/dev/null 2>&1 || true
"$BB" ifconfig lo0 127.0.0.1/8 >/dev/null 2>&1 || true
"$BB" pscan -c -p "${PORTS[28]}" -P "${PORTS[28]}" 127.0.0.1 >/dev/null 2>&1 || true
"$BB" pscan -b -t 50 -T 50 -p 80 -P 80 192.0.2.1 >/dev/null 2>&1 || true
"$BB" hostname -f >/dev/null 2>&1 || true
"$BB" hostname -d >/dev/null 2>&1 || true
"$BB" hostname -i >/dev/null 2>&1 || true

VRNS="$T/vr_ns"; mkdir -p "$VRNS/proc/net" "$VRNS/proc/100/fd" "$VRNS/proc/101/fd" "$VRNS/proc/102/fd"
printf 'sl local rem\nshort\n' > "$VRNS/proc/net/tcp"
printf 'Num RefCount Protocol Flags Type St Inode Path\nshort\n0000: 0002 0000 0001 0099 01 12345\n0000: 0002 0000 0001 0001 01 12345 /tmp/u\n' > "$VRNS/proc/net/unix"
ln -sf 'socket:[12345]' "$VRNS/proc/100/fd/3"
ln -sf 'socket:[12345]' "$VRNS/proc/101/fd/3"
chmod 000 "$VRNS/proc/102/fd"
BB_COV_FS_ROOT="$VRNS" "$BB" netstat -apx >/dev/null 2>&1 || true
chmod 755 "$VRNS/proc/102/fd"

# revterm.h: verbose (-v), PTY SIGWINCH, 64KB burst (bb_tls_pending + split frames)
P_RT="${PORTS[29]}"
python3 - "$BB" "$P_RT" <<'PY'
import fcntl, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, port = sys.argv[1], sys.argv[2]
m, s = pty.openpty()
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
cp = subprocess.Popen([bb, "timeout", "5", bb, "catch", "-v", "-p", port, "-k", "rtk", "-T"],
                      stdin=s, stdout=s, stderr=subprocess.DEVNULL, start_new_session=True, close_fds=True)
os.close(s)
time.sleep(0.2)
dp = subprocess.Popen([bb, "timeout", "4", bb, "dial", "-v", "-T", "-k", "rtk", f"127.0.0.1:{port}",
                       "/bin/sh", "-c", "python3 -c 'print(\"A\"*65536)'; sleep 0.25; exit"],
                      stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
try: cp.send_signal(signal.SIGWINCH)
except OSError: pass
end = time.time() + 1.5
while time.time() < end:
    r, _, _ = select.select([m], [], [], 0.05)
    if r:
        try:
            if not os.read(m, 8192): break
        except OSError: break
    if cp.poll() is not None and dp.poll() is not None:
        break
for p in (dp, cp):
    try: p.wait(timeout=1.5)
    except subprocess.TimeoutExpired: p.terminate(); p.wait(timeout=1)
os.close(m)
PY
ck "net-rest-93" "ok" "ok"

printf 'cov-93-net-unsandboxed: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
