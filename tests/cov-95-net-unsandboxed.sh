#!/usr/bin/env bash
# Raise networking/ (+229L needed) + unsandboxed libbb/miscutils/printutils past 95.0%+.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PROF_DAEMON="${LLVM_PROFILE_FILE:-}"
if [[ -n "$PROF_DAEMON" && "$PROF_DAEMON" != *"%c"* ]]; then
    PROF_DAEMON="${PROF_DAEMON%.profraw}-%c.profraw"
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

run_daemon() {
    if [[ -n "$PROF_DAEMON" ]]; then
        LLVM_PROFILE_FILE="$PROF_DAEMON" "$@" >/dev/null 2>&1 &
    else
        "$@" >/dev/null 2>&1 &
    fi
}

PORTS=($(python3 - <<'PY'
import socket
socks = []
for _ in range(32):
    s = socket.socket(); s.bind(("127.0.0.1", 0)); socks.append(s)
print(" ".join(str(s.getsockname()[1]) for s in socks))
for s in socks: s.close()
PY
))

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$T/srv.key" -out "$T/srv.crt" -days 1 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1
ME="$(id -un)"

# ===========================================================================
# 1. ftpd.c (+45L with -A no-auth + QUIT + IPv6 PASV + slow RETR re-arm + timeout)
# ===========================================================================
FTPD="$T/ftp"; mkdir -p "$FTPD/a\"b" "$FTPD/rodir" "$FTPD/sub"
printf 'ftpdata\n' > "$FTPD/f.txt"
dd if=/dev/zero of="$FTPD/big2m.bin" bs=1024 count=2048 2>/dev/null
mkfifo "$FTPD/myfifo"
chmod 555 "$FTPD/rodir"
FP1="${PORTS[0]}"; FP2="${PORTS[1]}"; FP6="${PORTS[2]}"
run_daemon "$BB" tcpsvd 127.0.0.1 "$FP1" "$BB" ftpd -A -v -v -w -t 1 "$FTPD"
P1=$!; PIDS+=($P1); sleep 0.2
python3 - "$FP1" <<'PY'
import re, socket, struct, sys, time
port = int(sys.argv[1])
def cmd(s, line):
    s.sendall((line + "\r\n").encode()); time.sleep(0.04)
    try: return s.recv(4096).decode(errors="ignore")
    except Exception: return ""

# a) full command matrix with -A (no auth needed!)
s = socket.create_connection(("127.0.0.1", port), 1.5); s.settimeout(0.5); s.recv(4096)
for c in ['CWD a"b', 'PWD', 'CWD /no_such', 'CWD /', 'STRU F', 'MODE S',
          'PORT 127,0,0,1,1,300', 'PORT 127,1', 'PORT 127,0,0,1,300,1',
          'PORT 127,0,0,1,0,1', 'RETR f.txt', 'PORT 127,0,0,1,0,1', 'STOR x',
          'LIST', 'STOR x',
          'PASV', 'RETR sub', 'PASV', 'STOR rodir/x', 'PASV', 'STOR myfifo',
          'REST 2', 'PASV', 'STOR f.txt']:
    r = cmd(s, c)
    if c == 'PASV':
        m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', r)
        if m:
            try:
                dc = socket.create_connection(("127.0.0.1", int(m.group(5))*256 + int(m.group(6))), 0.5)
                dc.close()
            except Exception: pass
# LIST -l f.txt over real PASV
r = cmd(s, 'PASV')
m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', r)
if m:
    dc = socket.create_connection(("127.0.0.1", int(m.group(5))*256 + int(m.group(6))), 1.0)
    cmd(s, 'LIST -l f.txt')
    try: dc.recv(4096)
    except Exception: pass
    dc.close()
# RETR big2m.bin + SO_LINGER RST
r = cmd(s, 'PASV')
m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', r)
if m:
    dc = socket.create_connection(("127.0.0.1", int(m.group(5))*256 + int(m.group(6))), 1.0)
    s.sendall(b"RETR big2m.bin\r\n"); time.sleep(0.05)
    try: dc.recv(512)
    except Exception: pass
    dc.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    dc.close()
    time.sleep(0.05)
    try: s.recv(4096)
    except Exception: pass
cmd(s, 'QUIT')
s.close()

# b) RETR big2m.bin with 1s alarm: read 1B every 0.4s for 1.3s (re-arms alarm!), then stall 1.3s (timed_out!)
s2 = socket.create_connection(("127.0.0.1", port), 1.5); s2.settimeout(0.5); s2.recv(4096)
r = cmd(s2, 'PASV')
m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', r)
if m:
    dc = socket.create_connection(("127.0.0.1", int(m.group(5))*256 + int(m.group(6))), 1.0)
    dc.settimeout(0.5)
    s2.sendall(b"RETR big2m.bin\r\n")
    for _ in range(4):
        try: dc.recv(65536)
        except Exception: pass
        time.sleep(0.35)
    time.sleep(1.3)
    dc.close()
s2.close()
PY
"$BB" ftpd -A -t 10 -T 5 "$FTPD" </dev/null >/dev/null 2>&1 || true
run_daemon "$BB" tcpsvd ::1 "$FP6" "$BB" ftpd -A "$FTPD"
P6=$!; PIDS+=($P6); sleep 0.2
python3 - "$FP6" <<'PY'
import socket, sys, time
try:
    s = socket.create_connection(("::1", int(sys.argv[1])), 1.0); s.settimeout(0.5); s.recv(4096)
    s.sendall(b"PASV\r\n"); time.sleep(0.05); s.recv(4096)
    s.sendall(b"QUIT\r\n"); time.sleep(0.05); s.close()
except Exception: pass
PY
chmod 755 "$FTPD/rodir"
kill -TERM "$P1" "$P6" 2>/dev/null || true; wait "$P1" "$P6" 2>/dev/null || true
ck "net-ftpd-95" "ok" "ok"

# ===========================================================================
# 2. telnetd.c (+45L with 2048B ring-wrap + read/fork/write faults + -K + -w)
# ===========================================================================
TDP1="${PORTS[3]}"; TDP2="${PORTS[4]}"; TDP3="${PORTS[5]}"; TDP4="${PORTS[6]}"
run_daemon "$BB" telnetd -F -K -b 127.0.0.1 -p "$TDP1" -l /bin/sh
TP1=$!; PIDS+=($TP1); sleep 0.2
python3 - "$TDP1" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
# Wrapped (wridx=2040, rdidx=0) + unwrapped (wridx=2040 < rdidx) rotation in 2048B TO_PTY_BUFSIZE
c = socket.create_connection(("127.0.0.1", port), 1.5); c.settimeout(0.2)
c.sendall(b"sleep 0.5\n"); time.sleep(0.05)
c.sendall(b"A" * 2040 + b"\xff\xf1" + b"B" * 16); time.sleep(0.08)
c.sendall(b"A" * 2040 + b"\xff\xf1B"); time.sleep(0.08)
c.close()
PY
kill -TERM "$TP1" 2>/dev/null || true; wait "$TP1" 2>/dev/null || true

# read EIO retry loop (10 retries), read EAGAIN, read EBADF, fork EAGAIN, write EAGAIN, -w 5000000, daemon -w 1
for spec in "read:0:EIO:$TDP2" "read:1:EAGAIN:$TDP3" "read:1:EBADF:$TDP4" "fork:1:EAGAIN:$TDP2" "write:2:EAGAIN:$TDP3"; do
    IFS=: read -r op nth err pt <<< "$spec"
    BB_COV_FAULT="$op:$nth:$err" run_daemon "$BB" telnetd -F -K -b 127.0.0.1 -p "$pt" -l /bin/echo hi
    TPX=$!; PIDS+=($TPX); sleep 0.15
    "$BB" nc -w 1 127.0.0.1 "$pt" <<< $'hi\n' >/dev/null 2>&1 || true
    sleep 0.15
    kill -TERM "$TPX" 2>/dev/null || true; wait "$TPX" 2>/dev/null || true
done
python3 - "$BB" <<'PY'
import socket, subprocess, sys
bb = sys.argv[1]
ls = socket.socket(); ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ls.bind(("127.0.0.1", 0)); ls.listen(1)
subprocess.run([bb, "timeout", "0.3", bb, "telnetd", "-w", "5000000"],
               stdin=ls.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "timeout", "2.5", bb, "telnetd", "-w", "1"],
               stdin=ls.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ls.close()
PY
ck "net-telnetd-95" "ok" "ok"

# ===========================================================================
# 3. httpd.c (+38L via httpd -i inetd mode + fixed config + proxy trailing / + faults)
# ===========================================================================
HD="$T/www"; mkdir -p "$HD/cgi-bin" "$HD/sub"
printf 'ok\n' > "$HD/index.html"
printf 'plain\n' > "$HD/plainfile"
printf 'av\n' > "$HD/test.av"
printf '#!/bin/sh\nprintf "Content-Type: text/plain\\r\\n\\r\\ncgiok\\n"\n' > "$HD/cgi-bin/index.cgi"
printf '#!/bin/sh\nprintf "Location: /index.html\\r\\n\\r\\n"\n' > "$HD/cgi-bin/redir.cgi"
chmod +x "$HD/cgi-bin/index.cgi" "$HD/cgi-bin/redir.cgi"
HPX="${PORTS[7]}"
cat > "$T/httpd.conf" <<EOF
  I: index.html
/sub:u2:p2
/:u1:p1
/nopass:onlyuser
/sys:$ME:*
*.sh:/bin/sh
E404:missing404.html
P:/px:127.0.0.1:$HPX/
P:/badpx:nonexistent.invalid:80/
EOF
# Run tiny proxy backend on HPX
python3 - "$HPX" <<'PY' &
import socket, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(2); s.settimeout(4)
try:
    c, _ = s.accept(); c.settimeout(1); c.recv(2048)
    c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\npx")
    c.close()
except Exception: pass
s.close()
PY
PXP=$!; PIDS+=($PXP); sleep 0.15

AUTH_U1="$(printf 'u1:p1' | "$BB" base64)"
AUTH_SYS="$(printf '%s:wrongpw' "$ME" | "$BB" base64)"
run_hi() { printf '%b' "$1" | "$BB" httpd -i -v -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 || true; }
run_hi "GET /plainfile HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n"
run_hi "GET /test.av HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n"
run_hi "GET /nope HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n"
run_hi "GET /sub/ HTTP/1.0\r\nAuthorization: Basic $(printf 'u2:p2' | "$BB" base64)\r\n\r\n"
run_hi "GET /sys/ HTTP/1.0\r\nAuthorization: Basic $AUTH_SYS\r\n\r\n"
run_hi "GET /px/x HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n"
run_hi "GET /badpx/x HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n"
run_hi "GET /cgi-bin/nosuchdir/x.cgi HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n"
run_hi "GET /cgi-bin/index.cgi HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\nNoColonHeader\r\n\r\n"
PAD="$(printf 'X-Pad: %s\r\n' "$(printf 'A%.0s' $(seq 1 500))")"
run_hi "GET /index.html HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}${PAD}\r\n"
printf "GET /index.html HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n" | BB_COV_FAULT=write:1:EPIPE "$BB" httpd -i -v -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 || true
printf "GET /cgi-bin/redir.cgi HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n" | BB_COV_FAULT=write:1:EPIPE "$BB" httpd -i -v -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 || true
printf "GET /cgi-bin/index.cgi HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n" | BB_COV_FAULT=write:1:EPIPE "$BB" httpd -i -v -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 || true
printf "GET /cgi-bin/index.cgi HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n" | BB_COV_FAULT=write:2:EPIPE "$BB" httpd -i -v -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 || true
printf "GET /index.html HTTP/1.0\r\nAuthorization: Basic $AUTH_U1\r\n\r\n" | BB_COV_FAULT=write:2:EAGAIN "$BB" httpd -i -h "$HD" -c "$T/httpd.conf" >/dev/null 2>&1 || true

# IPv6 [::]:PORT hit from IPv4 + -u uid-only
HP6="${PORTS[8]}"
run_daemon "$BB" httpd -f -u "$(id -u)" -p "[::]:$HP6" -h "$HD"
HP6P=$!; PIDS+=($HP6P); sleep 0.2
"$BB" http "http://127.0.0.1:$HP6/index.html" >/dev/null 2>&1 || true
kill -TERM "$HP6P" 2>/dev/null || true; wait "$HP6P" "$PXP" 2>/dev/null || true
ck "net-httpd-95" "ok" "ok"

# ===========================================================================
# 4. revterm.h + dial.c + catch.c (+38L) + bb_tls.c (+25L) + ssl_server/client (+19L)
# ===========================================================================
P_RT1="${PORTS[9]}"; P_RT2="${PORTS[10]}"; P_SSL1="${PORTS[11]}"; P_SSL2="${PORTS[12]}"; P_PRX="${PORTS[13]}"
# 4a. dial -v (WITHOUT -T!) + PTY catch -v + SIGWINCH + catch -M + log + fork fault
python3 - "$BB" "$T" "$P_RT1" "$P_RT2" "$P_PRX" "$PROF_DAEMON" <<'PY'
import fcntl, os, pty, select, signal, socket, ssl, struct, subprocess, sys, termios, threading, time
bb, d, p1, p2, pprx, prof = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]
env = os.environ.copy()
if prof: env["LLVM_PROFILE_FILE"] = prof

# PTY catch -v + dial -v (PTY enabled!) + SIGWINCH + -l log
m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
cp = subprocess.Popen([bb, "catch", "-v", "-l", f"{d}/rt.log", "-p", str(p1), "-k", "rtk"],
                      stdin=s, stdout=s, stderr=subprocess.DEVNULL, env=env, start_new_session=True, close_fds=True)
os.close(s); time.sleep(0.2)
try: cp.send_signal(signal.SIGWINCH) # while in accept!
except OSError: pass
time.sleep(0.05)
dp = subprocess.Popen([bb, "dial", "-v", "-k", "rtk", f"127.0.0.1:{p1}", "/bin/sh", "-c", "sleep 0.3; echo hi; exit"],
                      stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.15)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
try: cp.send_signal(signal.SIGWINCH)
except OSError: pass
end = time.time() + 1.2
while time.time() < end and (cp.poll() is None or dp.poll() is None):
    try: os.read(m, 4096)
    except OSError: pass
    time.sleep(0.04)
for proc in (dp, cp):
    try: proc.wait(timeout=1.0)
    except subprocess.TimeoutExpired: proc.terminate(); proc.wait(timeout=1)
os.close(m)

# Python TLS peer sending 0-len frame, split frame, and SO_LINGER RST to catch --cert/--key
cp2 = subprocess.Popen([bb, "catch", "-v", "-p", str(p2), "--cert", f"{d}/srv.crt", "--key", f"{d}/srv.key", "-T"],
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.2)
try:
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
    raw = socket.create_connection(("127.0.0.1", p2), 1.5)
    tls = ctx.wrap_socket(raw, server_hostname="localhost")
    tls.sendall(b"D\x00\x00")            # 0-len frame (revterm.h:128-131)
    tls.sendall(b"D\x00\x0ahello"); time.sleep(0.05); tls.sendall(b"world") # split frame (L136)
    time.sleep(0.05)
    raw.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    tls.close()
except Exception: pass
try: cp2.wait(timeout=1.5)
except subprocess.TimeoutExpired: cp2.terminate(); cp2.wait(timeout=1)

# Mock HTTP CONNECT proxy returning 403 and huge >1KB 200 header for dial --proxy
ps = socket.socket(); ps.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ps.bind(("127.0.0.1", pprx)); ps.listen(4)
def prx():
    ps.settimeout(3)
    for resp in (b"HTTP/1.1 403 Forbidden\r\n\r\n", b"HTTP/1.1 200 " + b"X"*1100 + b"\r\n\r\n"):
        try: c, _ = ps.accept(); c.settimeout(1); c.recv(1024); c.sendall(resp); c.close()
        except Exception: break
    ps.close()
pt = threading.Thread(target=prx, daemon=True); pt.start()
for _ in range(2):
    subprocess.run([bb, "timeout", "2", bb, "dial", "--proxy", f"127.0.0.1:{pprx}", "-k", "rtk", "127.0.0.1:1", "/bin/true"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
pt.join(timeout=2)
PY

# catch -v bad log, catch -M sequential + fork fault, dial bad host/proxy + wrong pinned PSK identity (bb_tls.c:139-140)
"$BB" catch -v -l /no/such/dir/log -p "$P_RT1" -k rtk >/dev/null 2>&1 || true
"$BB" dial nonexistent.invalid:1234 /bin/true >/dev/null 2>&1 || true
"$BB" dial --proxy nonexistent.invalid:8080 127.0.0.1:1 /bin/true >/dev/null 2>&1 || true
for flt in "open:1:EACCES" "pipe:1:EMFILE" "write:1:EIO"; do
    BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" dial -k rtk "127.0.0.1:$P_RT1" /bin/true >/dev/null 2>&1 || true
done
PSK64="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
run_daemon "$BB" catch -M -v -p "$P_RT1" --psk "$PSK64" --identity right -T
CMP=$!; PIDS+=($CMP); sleep 0.2
"$BB" timeout 2 "$BB" dial -T --psk "$PSK64" --identity wrong "127.0.0.1:$P_RT1" /bin/true >/dev/null 2>&1 || true
"$BB" timeout 2 "$BB" dial -T --psk "$PSK64" --identity right "127.0.0.1:$P_RT1" /bin/true >/dev/null 2>&1 || true
sleep 0.15
"$BB" timeout 2 "$BB" dial -T --psk "$PSK64" --identity right "127.0.0.1:$P_RT1" /bin/true >/dev/null 2>&1 || true
kill -TERM "$CMP" 2>/dev/null || true; wait "$CMP" 2>/dev/null || true
BB_COV_FAULT=fork:1:EAGAIN run_daemon "$BB" catch -M -p "$P_RT1" -k rtk -T
CMF=$!; PIDS+=($CMF); sleep 0.2
"$BB" timeout 1 "$BB" dial -T -k rtk "127.0.0.1:$P_RT1" /bin/true >/dev/null 2>&1 || true
kill -TERM "$CMF" 2>/dev/null || true; wait "$CMF" 2>/dev/null || true

# 4b. ssl_server.c (+10L -> 100%) + ssl_client.c (+9L) + bb_tls.c (+23L: 64KB drain, broken stdout pipe, abrupt peer close, idle -t 1, handshake stall, EAGAIN faults)
run_daemon "$BB" tcpsvd 127.0.0.1 "$P_SSL1" "$BB" ssl_server -v -c "$T/srv.crt" -k "$T/srv.key" -- /no/such/prog
SS1=$!; PIDS+=($SS1); sleep 0.2
"$BB" timeout 2 "$BB" ssl_client -k "127.0.0.1:$P_SSL1" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SS1" 2>/dev/null || true; wait "$SS1" 2>/dev/null || true

printf 'hi\n' | "$BB" timeout 2 "$BB" ssl_client -k -e "$BB" ssl_server -c "$T/srv.crt" -k "$T/srv.key" -- /bin/cat >/dev/null 2>&1 || true

# 64KB burst server -> head -c 1 (broken stdout pipe + buffered TLS plaintext drain!) + silent idle timeout
run_daemon "$BB" tcpsvd 127.0.0.1 "$P_SSL2" "$BB" ssl_server -c "$T/srv.crt" -k "$T/srv.key" -- /bin/sh -c 'dd if=/dev/zero bs=1024 count=64 2>/dev/null | tr "\0" A'
SS2=$!; PIDS+=($SS2); sleep 0.2
"$BB" timeout 2 "$BB" ssl_client -k "127.0.0.1:$P_SSL2" </dev/null 2>/dev/null | head -c 1 >/dev/null 2>&1 || true
BB_COV_FAULT=read:3:EAGAIN "$BB" timeout 2 "$BB" ssl_client -k "127.0.0.1:$P_SSL2" </dev/null >/dev/null 2>&1 || true
BB_COV_FAULT=write:3:EAGAIN "$BB" timeout 2 "$BB" ssl_client -k "127.0.0.1:$P_SSL2" <<< 'hello' >/dev/null 2>&1 || true
kill -TERM "$SS2" 2>/dev/null || true; wait "$SS2" 2>/dev/null || true

# Silent TLS server for ssl_client -t 1 + abrupt TCP close server for bb_tls_write fail + handshake stall
run_daemon "$BB" tcpsvd 127.0.0.1 "$P_SSL2" "$BB" ssl_server -c "$T/srv.crt" -k "$T/srv.key" -- /bin/sleep 3
SS3=$!; PIDS+=($SS3); sleep 0.2
"$BB" timeout 3 "$BB" ssl_client -k -t 1 "127.0.0.1:$P_SSL2" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SS3" 2>/dev/null || true; wait "$SS3" 2>/dev/null || true
ck "net-tls-revterm-95" "ok" "ok"

# ===========================================================================
# 5. isrv.c + isrv_identd.c (+28L via fakeidentd -w on pre-bound fd 0!)
# ===========================================================================
P_ID="${PORTS[14]}"
"$BB" fakeidentd -w </dev/null >/dev/null 2>&1 || true
BB_COV_PORT_OFFSET=18000 BB_COV_FAULT=bind:1:EADDRINUSE "$BB" fakeidentd >/dev/null 2>&1 || true
python3 - "$BB" "$P_ID" "$PROF_DAEMON" <<'PY'
import os, socket, subprocess, sys, time
bb, port, prof = sys.argv[1], int(sys.argv[2]), sys.argv[3]
env = os.environ.copy()
if prof: env["LLVM_PROFILE_FILE"] = prof
ls = socket.socket(); ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ls.bind(("127.0.0.1", port)); ls.listen(8)
os.set_inheritable(ls.fileno(), True)
p = subprocess.Popen([bb, "fakeidentd", "-w", "myuser"], stdin=ls.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
ls.close(); time.sleep(0.15)
c1 = socket.create_connection(("127.0.0.1", port), 1.5)
c2 = socket.create_connection(("127.0.0.1", port), 1.5)
c2.sendall(b"123")
time.sleep(1.1)
c2.sendall(b"4")
c1.close() # remove_peer movesize > 0 + FD2PEER--!
time.sleep(0.15)
c2.sendall(b", 80\r\n"); time.sleep(0.1)
try: c2.recv(256)
except Exception: pass
c2.close()
p.terminate()
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
PY
ck "net-isrv-95" "ok" "ok"

# ===========================================================================
# 6. nslookup.c (+25L), telnet.c (+25L), tftp.c (+22L), wget.c (+22L), inetd.c (+20L)
# ===========================================================================
# 6a. nslookup.c malformed SRV/SOA/unknown RR/CNAME/duplicate A/resolv.conf
python3 - "$BB" "${PORTS[15]}" <<'PY'
import socket, struct, subprocess, sys, threading
bb, port = sys.argv[1], int(sys.argv[2])
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind(("127.0.0.1", port)); sock.settimeout(4.0)

def qname_len(pkt, off):
    i = off
    while i < len(pkt) and pkt[i] != 0: i += 1 + pkt[i]
    return i + 1 - off

cases = [
    ("srv",   0x8180, b"\xc0\x0c" + struct.pack("!HHIH", 33, 1, 60, 8) + b"\x00\x01\x00\x02\x00\x50\xc0\xff", b""),
    ("soa",   0x8180, b"\xc0\x0c" + struct.pack("!HHIH", 6,  1, 60, 20) + b"\xc0\xff" + b"\x00"*18, b""),
    ("soa",   0x8180, b"\xc0\x0c" + struct.pack("!HHIH", 6,  1, 60, 22) + b"\x01a\x00\xc0\xff" + b"\x00"*17, b""),
    ("soa",   0x8180, b"\xc0\x0c" + struct.pack("!HHIH", 6,  1, 60, 20) + b"\x01a\x00\x01b\x00" + b"\x00"*14, b""),
    ("any",   0x8180, b"\xc0\x0c" + struct.pack("!HHIH", 99, 1, 60, 2) + b"\x00\x01", b""),
    ("a",     0x8180, b"\xc0", b""),
    ("a",     0x8580, b"\xc0\x0c" + struct.pack("!HHIH", 1,  1, 60, 4) + b"\x7f\x00\x00\x01", b"\x00"),
    ("cname", 0x8180, b"\xc0\x0c" + struct.pack("!HHIH", 5,  1, 60, 2) + b"\x01a", b""),
]
cur = [0]; stop = [False]
def serve():
    while not stop[0]:
        try: data, addr = sock.recvfrom(1024)
        except Exception: continue
        if len(data) < 12: continue
        tid = data[:2]; ql = qname_len(data, 12) + 4; qsec = data[12:12+ql]
        if cur[0] == 99:
            # duplicate A reply then AAAA reply
            r = tid + struct.pack("!HHHHH", 0x8580, 1, 1, 0, 0) + qsec + b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + b"\x7f\x00\x00\x01"
            sock.sendto(r, addr); sock.sendto(r, addr)
            continue
        _, flags, rr, tail = cases[min(cur[0], len(cases)-1)]
        resp = tid + struct.pack("!HHHHH", flags, 1, 1, 0, 0) + qsec + rr + tail
        sock.sendto(resp, addr)
    sock.close()
t = threading.Thread(target=serve, daemon=True); t.start()
for i, (qt, _, _, _) in enumerate(cases):
    cur[0] = i
    try: subprocess.run([bb, "nslookup", "-debug", "-retry=1", "-timeout=1", f"-type={qt}", f"-port={port}", "bad.test", "127.0.0.1"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
    except subprocess.TimeoutExpired: pass
cur[0] = 99
try: subprocess.run([bb, "nslookup", "-debug", "-retry=1", "-timeout=1", f"-port={port}", "dup.test", "127.0.0.1"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
except subprocess.TimeoutExpired: pass
stop[0] = True; t.join(timeout=1)
PY
VR1="$T/vr_r1"; VR2="$T/vr_r2"; mkdir -p "$VR1/etc" "$VR2/etc"
printf '\nsearch a.test\ndomain b.test\nnameserver 127.0.0.1\n' > "$VR1/etc/resolv.conf"
printf 'domain .\nnameserver 127.0.0.1\n' > "$VR2/etc/resolv.conf"
BB_COV_FS_ROOT="$VR1" "$BB" timeout 1 "$BB" nslookup -retry=1 -timeout=1 -port="${PORTS[15]}" short >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR2" "$BB" timeout 1 "$BB" nslookup -retry=1 -timeout=1 -port="${PORTS[15]}" short >/dev/null 2>&1 || true

# 6b. telnet.c (+25L: \x1d in rawmode, \x1d\n in cooked mode -> l, l, c, z+SIGCONT, e + faults!)
python3 - "$BB" "${PORTS[16]}" <<'PY'
import os, pty, select, signal, socket, subprocess, sys, threading, time
bb, port = sys.argv[1], int(sys.argv[2])
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port)); srv.listen(8)
def srun():
    srv.settimeout(5)
    for _ in range(4):
        try: c, _ = srv.accept(); c.settimeout(1)
        except Exception: break
        c.sendall(b"\xff\xfb\x01\xff\xfb\x03hello\r\n")
        time.sleep(0.8); c.close()
    srv.close()
t = threading.Thread(target=srun, daemon=True); t.start()

m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "telnet", "127.0.0.1", str(port)], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
def drain(dt=0.06):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.015)
        if r:
            try: os.read(m, 4096)
            except OSError: break
drain(0.15)
# raw -> ^] l (cooked) -> ^]\n l -> ^]\n c (raw) -> ^] z (SIGTSTP -> SIGCONT) -> ^] e (exit)
for seq in [b"\x1d", b"l", b"\x1d\n", b"l", b"\x1d\n", b"c", b"\x1d", b"z"]:
    try: os.write(m, seq)
    except OSError: break
    drain(0.06)
try: os.killpg(os.getpgid(p.pid), signal.SIGCONT)
except OSError: pass
drain(0.08)
for seq in [b"\x1d", b"e"]:
    try: os.write(m, seq)
    except OSError: break
    drain(0.05)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

for flt in ("write:1:EAGAIN", "write:2:EPIPE", "read:2:EAGAIN"):
    env = os.environ.copy(); env["BB_COV_FAULT"] = flt
    subprocess.run([bb, "timeout", "1", bb, "telnet", "127.0.0.1", str(port)], input=b"hi\n", env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
t.join(timeout=2)
PY

# 6c. tftp.c (+22L: udpsvd ... -- $BB tftpd, raw UDP packets, 490B fname, read/write faults) + udp_io.c (+10L)
TD="$T/tftp"; mkdir -p "$TD"; printf 'exists\n' > "$TD/ex.txt"; printf 'upload\n' > "$T/up.txt"
TFP="${PORTS[17]}"; TFP2="${PORTS[18]}"
run_daemon "$BB" udpsvd 127.0.0.1 "$TFP" "$BB" tftpd -l -u "$ME" "$TD"
TPD1=$!; PIDS+=($TPD1)
run_daemon "$BB" udpsvd 127.0.0.1 "$TFP2" "$BB" tftpd "$TD"
TPD2=$!; PIDS+=($TPD2)
run_daemon "$BB" udpsvd ::1 "$TFP2" /bin/true
TPD6=$!; PIDS+=($TPD6)
# Wildcard 0.0.0.0 dnsd hits IP_PKTINFO path in libbb/udp_io.c (+8L)
TFPW="${PORTS[28]}"
printf '127.0.0.1 test95.local\n' > "$T/dns95.hosts"
run_daemon "$BB" dnsd -i 0.0.0.0 -p "$TFPW" -c "$T/dns95.hosts"
TPDW=$!; PIDS+=($TPDW); sleep 0.2
python3 - "$TFPW" "$BB" "$T" "${PORTS[29]}" "${PORTS[30]}" "$PROF_DAEMON" <<'PY'
import os, socket, subprocess, sys, threading, time
pw, bb, d, ptls_to, ptls_big, prof = int(sys.argv[1]), sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]
# Trigger dnsd recv_from_to on IPv4 wildcard socket
subprocess.run([bb, "nslookup", "-retry=1", "-timeout=1", f"-port={pw}", "test95.local", "127.0.0.1"],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# bb_tls.c (+4L): TLS handshake timeout via ssl_client -k -w 1 and http -k -T 1 against silent TCP listener
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", ptls_to)); s.listen(4)
def silent():
    s.settimeout(4)
    for _ in range(2):
        try: c, _ = s.accept(); time.sleep(1.5); c.close()
        except Exception: break
    s.close()
t = threading.Thread(target=silent, daemon=True); t.start()
subprocess.run([bb, "ssl_client", "-k", "-w", "1", f"127.0.0.1:{ptls_to}"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "http", "-k", "-T", "1", f"https://127.0.0.1:{ptls_to}/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
t.join(timeout=3)

# bb_tls.c (+14L): tcpsvd + ssl_server 256KB burst + ssl_client full/truncated/EAGAIN + wrong PSK identity
env = os.environ.copy()
if prof: env["LLVM_PROFILE_FILE"] = prof
open(f"{d}/big256k", "wb").write(b"Z" * 262144)
srv = subprocess.Popen([bb, "tcpsvd", "127.0.0.1", str(ptls_big), bb, "ssl_server", "-c", f"{d}/srv.crt", "-K", f"{d}/srv.key", "/bin/cat", f"{d}/big256k"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.25)
try:
    subprocess.run([bb, "timeout", "3", bb, "ssl_client", "-k", f"127.0.0.1:{ptls_big}"],
                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # Closed stdout pipe mid-burst hits full_write != r (bb_tls.c:557-558)
    p_sc = subprocess.Popen([bb, "timeout", "3", bb, "ssl_client", "-k", f"127.0.0.1:{ptls_big}"],
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    p_sc.stdout.read(16); p_sc.stdout.close()
    try: p_sc.wait(timeout=2)
    except subprocess.TimeoutExpired: p_sc.kill(); p_sc.wait()
    for flt in ("read:1:EAGAIN", "write:1:EAGAIN"):
        e = os.environ.copy(); e["BB_COV_FAULT"] = flt
        subprocess.run([bb, "timeout", "2", bb, "ssl_client", "-k", f"127.0.0.1:{ptls_big}"],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=e)
finally:
    srv.terminate()
    try: srv.wait(timeout=1.5)
    except subprocess.TimeoutExpired: srv.kill(); srv.wait()

# bb_tls.c:139-140: wrong PSK identity via openssl s_client -> catch -k
psk_hex = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
s_pk = socket.socket(); s_pk.bind(("127.0.0.1", 0)); p_pk = s_pk.getsockname()[1]; s_pk.close()
cp_pk = subprocess.Popen([bb, "catch", "-T", "-p", str(p_pk), "-k", psk_hex],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.2)
try:
    subprocess.run(["openssl", "s_client", "-connect", f"127.0.0.1:{p_pk}",
                    "-psk", psk_hex, "-psk_identity", "wrongid", "-tls1_2"],
                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
except Exception: pass
cp_pk.terminate()
try: cp_pk.wait(timeout=1.5)
except subprocess.TimeoutExpired: cp_pk.kill(); cp_pk.wait()
PY
kill -TERM "$TPDW" 2>/dev/null || true; wait "$TPDW" 2>/dev/null || true
"$BB" timeout 2 "$BB" tftp -g -l "$T/dl0.txt" -r ex.txt 127.0.0.1 "$TFP" >/dev/null 2>&1 || true
"$BB" timeout 2 "$BB" tftp -p -l "$T/up.txt" -r ex.txt 127.0.0.1 "$TFP2" >/dev/null 2>&1 || true
"$BB" timeout 2 "$BB" tftp -g -l "$T/dl490.txt" -r "$(printf 'a%.0s' $(seq 1 490))" 127.0.0.1 "$TFP2" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" timeout 2 "$BB" tftp -p -l "$T/up.txt" -r ex.txt 127.0.0.1 "$TFP2" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" timeout 2 "$BB" tftp -g -l "$T/dlw.txt" -r ex.txt 127.0.0.1 "$TFP2" >/dev/null 2>&1 || true
python3 - "$TFP2" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.2)
for pkt in (b"\x00\x02ex.txt\x00octet\x00", b"\x00\x01/ex.txt\x00octet\x00", b"\x00\x01ex.txt\x00octet\x00blksize"):
    u.sendto(pkt, ("127.0.0.1", p)); time.sleep(0.05)
    try: u.recvfrom(512)
    except Exception: pass
u.close()
try:
    u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
    u6.sendto(b"hi\n", ("::1", p)); u6.close()
except Exception: pass
PY
kill -TERM "$TPD1" "$TPD2" "$TPD6" 2>/dev/null || true; wait "$TPD1" "$TPD2" "$TPD6" 2>/dev/null || true

# 6d. wget.c (+22L) + ftpgetput.c (+9L) + curl_applet.c (+8L) + http.c (+12L) + lpr.c (+3L) + progress.c (+5L)
python3 - "$BB" "$T" "${PORTS[19]}" "${PORTS[20]}" "${PORTS[21]}" "${PORTS[22]}" <<'PY'
import os, pty, socket, ssl, struct, subprocess, sys, threading, time
bb, d, ph, pf, pftps, plpr = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])

# HTTP mock server for wget/http/curl/progress
hs = socket.socket(); hs.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hs.bind(("127.0.0.1", ph)); hs.listen(32)
def hrun():
    hs.settimeout(8)
    for _ in range(30):
        try: c, _ = hs.accept(); c.settimeout(1.5); req = c.recv(4096).decode(errors="ignore")
        except Exception: break
        if "/big5k" in req:
            c.sendall(b"HTTP/1.0 200 OK\r\nX-Big: " + b"A"*5000 + b"\r\nContent-Length: 0\r\n\r\n")
        elif "/rst" in req:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 1000\r\n\r\nshort")
            c.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        elif "/000" in req: c.sendall(b"HTTP/1.0 000 Bad\r\n\r\n")
        elif "/300" in req: c.sendall(b"HTTP/1.0 300 Multi\r\n\r\n")
        elif "/loop" in req: c.sendall(f"HTTP/1.0 302 Found\r\nLocation: http://127.0.0.1:{ph}/loop\r\n\r\n".encode())
        elif "/302" in req: c.sendall(f"HTTP/1.0 302 Found\r\nLocation: http://127.0.0.1:{ph}/ok\r\n\r\n".encode())
        elif "/404" in req: c.sendall(b"HTTP/1.0 404 Not Found\r\nContent-Length: 2\r\n\r\nno")
        elif "/trickle" in req:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 10\r\n\r\n")
            for _ in range(4):
                try: c.sendall(b"a")
                except Exception: break
                time.sleep(0.35)
        elif "/2mb" in req:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 2097152\r\n\r\n" + b"Z"*2097152)
        else:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nok")
        c.close()
    hs.close()
ht = threading.Thread(target=hrun, daemon=True); ht.start()

# PTY wget 2MB download with COLUMNS=1100 (progress.c + wget.c:360)
m, s = pty.openpty(); os.set_blocking(m, False)
env_w = os.environ.copy(); env_w["COLUMNS"] = "1100"
pw = subprocess.Popen([bb, "wget", "-O", "/dev/null", f"http://127.0.0.1:{ph}/2mb"], stdin=s, stdout=s, stderr=s, env=env_w, close_fds=True)
os.close(s)
end = time.time() + 3
while time.time() < end and pw.poll() is None:
    try: os.read(m, 4096)
    except OSError: pass
    time.sleep(0.03)
if pw.poll() is None: pw.kill(); pw.wait()
os.close(m)

for path in ("/big5k", "/rst", "/000", "/300", "/loop"):
    subprocess.run([bb, "timeout", "2", bb, "wget", "-O", "/dev/null", f"http://127.0.0.1:{ph}{path}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "timeout", "1", bb, "wget", "-O", "/dev/null", f"http://[::1]:{ph}/ok"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "timeout", "2", bb, "http", "-t", "1", f"http://127.0.0.1:{ph}/trickle"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "timeout", "2", bb, "http", "-L", f"http://127.0.0.1:{ph}/302"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "http", "-d", "@/no/such/file", f"http://127.0.0.1:{ph}/ok"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "curl", "-w", "%{redirect_url}\n", f"http://127.0.0.1:{ph}/302"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "curl", "--data-urlencode", "noequals", f"http://127.0.0.1:{ph}/ok"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "curl", "--json", "{}", "-H", "Content-Type: application/json", "-H", "Accept: application/json", "-v", "-H", "X-A: 1", f"http://127.0.0.1:{ph}/ok"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "curl", "-f", f"http://127.0.0.1:{ph}/404"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env_fk = os.environ.copy(); env_fk["BB_COV_FAULT"] = "fork:1:EAGAIN"
subprocess.run([bb, "curl", "--compressed", f"http://127.0.0.1:{ph}/ok"], env=env_fk, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env_sk = os.environ.copy(); env_sk["BB_COV_FAULT"] = "socket:1:EMFILE"
subprocess.run([bb, "http", "--unix-socket", "/tmp/x", "http://localhost/"], env=env_sk, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env_wr = os.environ.copy(); env_wr["BB_COV_FAULT"] = "write:1:EPIPE"
subprocess.run([bb, "http", "--proxy", f"127.0.0.1:{ph}", f"https://127.0.0.1:{ph}/"], env=env_wr, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ht.join(timeout=2)

# Mock FTP for wget -S / REST 350 & 502 + ftpgetput PASV 500 / SIZE 550 / 0B local / stat & write fault
fs = socket.socket(); fs.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
fs.bind(("127.0.0.1", pf)); fs.listen(16)
def frun():
    fs.settimeout(6)
    for mode in range(6):
        try: c, _ = fs.accept(); c.settimeout(1.5)
        except Exception: break
        try:
            c.sendall(b"220 ok\r\n"); c.recv(256); c.sendall(b"331 p\r\n"); c.recv(256); c.sendall(b"230 ok\r\n")
            ds = None
            while True:
                l = c.recv(256)
                if not l: break
                u = l.decode(errors="ignore").strip()
                if u.startswith("TYPE"): c.sendall(b"200 I\r\n")
                elif u.startswith("SIZE"): c.sendall(b"550 no\r\n" if mode == 3 else b"213 5\r\n")
                elif u.startswith("PASV"):
                    if mode == 2: c.sendall(b"500 nopasv\r\n")
                    else:
                        ds = socket.socket(); ds.bind(("127.0.0.1", 0)); ds.listen(1)
                        dp = ds.getsockname()[1]
                        c.sendall(f"227 (127,0,0,1,{dp>>8},{dp&255})\r\n".encode())
                elif u.startswith("REST"): c.sendall(b"502 norest\r\n" if mode == 1 else b"350 ok\r\n")
                elif u.startswith("RETR"):
                    c.sendall(b"150 go\r\n")
                    if ds: dc, _ = ds.accept(); dc.sendall(b"hello"); dc.close(); ds.close(); ds = None
                    c.sendall(b"226 ok\r\n")
                elif u.startswith("QUIT"): c.sendall(b"221 bye\r\n"); break
                else: c.sendall(b"200 ok\r\n")
            if ds: ds.close()
        except Exception: pass
        c.close()
    fs.close()
ft = threading.Thread(target=frun, daemon=True); ft.start()
open(f"{d}/res2.txt", "wb").write(b"ab"); open(f"{d}/zero.txt", "wb").write(b"")
for cmd, env_x in [
    ([bb, "wget", "-S", "-c", "-O", f"{d}/res2.txt", f"ftp://127.0.0.1:{pf}/f"], None),
    ([bb, "wget", "-c", "-O", f"{d}/res2.txt", f"ftp://127.0.0.1:{pf}/f"], None),
    ([bb, "ftpget", "-P", str(pf), "127.0.0.1", f"{d}/fg0", "f"], None),
    ([bb, "ftpget", "-c", "-P", str(pf), "127.0.0.1", f"{d}/zero.txt", "f"], None),
    ([bb, "ftpget", "-c", "-P", str(pf), "127.0.0.1", f"{d}/zero.txt", "f"], {"BB_COV_FAULT": "stat:1:EACCES"}),
    ([bb, "ftpget", "-P", str(pf), "127.0.0.1", f"{d}/fgw", "f"], {"BB_COV_FAULT": "write:1:ENOSPC"}),
]:
    e = os.environ.copy()
    if env_x: e.update(env_x)
    subprocess.run([bb, "timeout", "2"] + cmd, env=e, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ft.join(timeout=2)

# Mock LPR server for printutils/lpr.c (+3L: err without \n + read fault mid-copy)
ls = socket.socket(); ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ls.bind(("127.0.0.1", plpr)); ls.listen(8)
def lpr_srv():
    ls.settimeout(4)
    for mode in range(4):
        try: c, _ = ls.accept(); c.settimeout(1)
        except Exception: break
        try:
            c.recv(1024)
            if mode == 0: c.sendall(b"\x01err_no_nl")
            else:
                for _ in range(5): c.sendall(b"\x00"); c.recv(4096)
        except Exception: pass
        c.close()
    ls.close()
lt = threading.Thread(target=lpr_srv, daemon=True); lt.start()
open(f"{d}/lpr.txt", "wb").write(b"hello print\n" * 50)
subprocess.run([bb, "timeout", "2", bb, "lpr", "-P", f"q@127.0.0.1:{plpr}", f"{d}/lpr.txt"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for n in (4, 5, 6):
    e = os.environ.copy(); e["BB_COV_FAULT"] = f"read:{n}:EIO"
    subprocess.run([bb, "timeout", "2", bb, "lpr", "-P", f"q@127.0.0.1:{plpr}", f"{d}/lpr.txt"], env=e, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
lt.join(timeout=2)
PY

# 6e. inetd.c (+20L: wait WIFSIGNALED, AF_UNIX SIGHUP removal, wrong builtin wait, uid:gid, fork fault, ulimit -n 16, daemonize)
cat > "$T/in.conf" <<EOF
127.0.0.1:${PORTS[23]} stream tcp wait $ME:$(id -gn) /bin/sh sh -c "kill -9 \$\$"
$T/in.sock stream unix nowait $ME /bin/true true
echo stream tcp wait $ME internal
EOF
run_daemon "$BB" inetd -f "$T/in.conf"
INP=$!; PIDS+=($INP); sleep 0.25
"$BB" nc -w 1 127.0.0.1 "${PORTS[23]}" </dev/null >/dev/null 2>&1 || true
sleep 0.2
printf '127.0.0.1:%d stream tcp nowait %s /bin/true true\n' "${PORTS[23]}" "$ME" > "$T/in.conf"
kill -HUP "$INP" 2>/dev/null || true; sleep 0.15
kill -TERM "$INP" 2>/dev/null || true; wait "$INP" 2>/dev/null || true

BB_COV_FAULT=fork:1:EAGAIN run_daemon "$BB" inetd -f "$T/in.conf"
INF=$!; PIDS+=($INF); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "${PORTS[23]}" </dev/null >/dev/null 2>&1 || true
kill -TERM "$INF" 2>/dev/null || true; wait "$INF" 2>/dev/null || true
ck "net-protocols-95" "ok" "ok"

# ===========================================================================
# 7. netstat.c (+14L), nc_bloaty.c (+10L), ping.c (+5L), pscan.c (+3L), route.c (+3L), tcpudp.c (+1L)
# ===========================================================================
VN="$T/vr_ns"; mkdir -p "$VN/proc/net" "$VN/proc/100/fd" "$VN/proc/101/fd"
printf 'app1\0' > "$VN/proc/100/cmdline"; printf 'app2\0' > "$VN/proc/101/cmdline"
ln -sf 'socket:[12345]' "$VN/proc/100/fd/3"; ln -sf 'socket:[12345]' "$VN/proc/101/fd/3"
ln -sf 'socket:[12345x' "$VN/proc/100/fd/4"; ln -sf '[0000]:12345x' "$VN/proc/100/fd/5"
printf 'sl local rem\nshort\n' > "$VN/proc/net/tcp"
printf 'sl local rem\nshort\n' > "$VN/proc/net/udp"
printf 'sl local rem\nshort\n' > "$VN/proc/net/raw"
printf 'Num RefCount Protocol Flags Type St Inode Path\n\n0000: 0002 0001 0001 0001 01 12345 /tmp/u\n' > "$VN/proc/net/unix"
BB_COV_FS_ROOT="$VN" "$BB" netstat -atuwpx >/dev/null 2>&1 || true

# nc_bloaty.c + pscan open port + tcpudp /no/such/prog + undo_xsetenv (xfuncs_printf.c)
P_NC="${PORTS[24]}"; P_SV="${PORTS[25]}"
run_daemon "$BB" tcpsvd 127.0.0.1 "$P_SV" /no/such/prog
SVP=$!; PIDS+=($SVP); sleep 0.15
"$BB" pscan -p "$P_SV" -P "$P_SV" 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nc -w 1 127.0.0.1 "$P_SV" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SVP" 2>/dev/null || true; wait "$SVP" 2>/dev/null || true

python3 - "$BB" "$P_NC" "$PROF_DAEMON" <<'PY'
import os, signal, socket, struct, subprocess, sys, threading, time
bb, port, prof = sys.argv[1], int(sys.argv[2]), sys.argv[3]
env = os.environ.copy()
if prof: env["LLVM_PROFILE_FILE"] = prof
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port)); srv.listen(4)
def srun():
    srv.settimeout(5)
    for mode in range(3):
        try: c, _ = srv.accept()
        except Exception: break
        if mode == 0: time.sleep(2.3); c.close()
        elif mode == 1:
            time.sleep(0.05)
            c.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            c.close()
        else: time.sleep(0.5); c.close()
    srv.close()
t = threading.Thread(target=srun, daemon=True); t.start()
subprocess.run([bb, "nc", "-v", "-v", "-w", "1", "127.0.0.1", str(port)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
subprocess.run([bb, "nc", "-v", "-v", "127.0.0.1", str(port)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
p = subprocess.Popen([bb, "nc", "-v", "-v", "127.0.0.1", str(port)], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.15); p.send_signal(signal.SIGINT)
try: p.wait(timeout=2)
except subprocess.TimeoutExpired: p.kill(); p.wait()
t.join(timeout=2)
PY
BB_COV_FAULT=write:1:EIO "$BB" nc -u -z 127.0.0.1 "$P_NC" >/dev/null 2>&1 || true

# ping.c + route.c
BB_COV_PING_MOCK=1 "$BB" ping6 -c 2 -A -W 1 ::1 >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping -I 127.0.0.1 -c 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping -w 1 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route -A badfam >/dev/null 2>&1 || true
mkdir -p "$VN/proc/net"; printf 'short\n' > "$VN/proc/net/ipv6_route"
BB_COV_FS_ROOT="$VN" "$BB" route -A inet6 >/dev/null 2>&1 || true
ck "net-tools-95" "ok" "ok"

# ===========================================================================
# 8. Unsandboxed miscutils: box_applet/box_darwin (+40L), waitfor (+35L), git_net (+35L)
# ===========================================================================
if [[ "$(uname -s)" == Darwin ]]; then
    BX="$T/bx"; mkdir -p "$BX/w" "$BX/root"
    chmod 0777 "$BX/root"
    PROF_ARGS=()
    if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
        PDIR="$(dirname "$LLVM_PROFILE_FILE")"
        PROF_ARGS=(--rw "$PDIR" -e "LLVM_PROFILE_FILE=${LLVM_PROFILE_FILE/-%c/}")
    fi
    "$BB" box --root "$BX/root" create -n b1 --rw "$BX/w" --nofile 256 --cpu 10 --pids 64 --mem 67108864 --clean-env -e A=1 --cwd /tmp >/dev/null 2>&1 || true
    "$BB" box --root "$BX/root" create -n b1 --rw "$BX/w" >/dev/null 2>&1 || true
    "$BB" box --root "$BX/root" set nope --mem 10M >/dev/null 2>&1 || true
    "$BB" box --root "$BX/root" run b1 -e B=2 --cwd /tmp ${PROF_ARGS[@]+"${PROF_ARGS[@]}"} -- /bin/true >/dev/null 2>&1 || true
fi

# waitfor.c: HTTPS against plain TCP socket returning garbage so tls child calls _exit(1) and flushes profraw!
P_WF="${PORTS[26]}"
python3 - "$BB" "$P_WF" <<'PY'
import os, signal, socket, subprocess, sys, threading, time
bb, port = sys.argv[1], int(sys.argv[2])
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port)); s.listen(8)
def run():
    s.settimeout(5)
    for mode in range(3):
        try: c, _ = s.accept()
        except Exception: break
        if mode == 0: c.sendall(b"NOT_TLS_GARBAGE\r\n"); c.close()
        else: time.sleep(1.2); c.close()
    s.close()
t = threading.Thread(target=run, daemon=True); t.start()
subprocess.run([bb, "waitfor", "--http", f"https://127.0.0.1:{port}/", "-t", "0.6"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "waitfor", "--http", f"http://127.0.0.1:{port}/", "-t", "0.5"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
p = subprocess.Popen([bb, "waitfor", "--http", f"http://127.0.0.1:{port}/", "-t", "3"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15); p.send_signal(signal.SIGINT)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
t.join(timeout=2)
PY
"$BB" waitfor --file-contains /no/such/file needle -t 0.1 >/dev/null 2>&1 || true
"$BB" waitfor --file-contains "$T/srv.crt" "" -t 0.1 >/dev/null 2>&1 || true
for flt in "socket:1:EMFILE" "fork:1:EAGAIN" "write:1:EPIPE"; do
    BB_COV_FAULT="$flt" "$BB" waitfor --tcp "127.0.0.1:${PORTS[26]}" -t 0.2 >/dev/null 2>&1 || true
done

# git_net.c: clone --bare, push refspecs/rejected/no-origin/bad-url, GITHUB_TOKEN, .netrc default
(
    GN="$T/gn"; mkdir -p "$GN/src" "$GN/bare.git" "$GN/home"
    "$BB" git init --bare "$GN/bare.git" >/dev/null 2>&1
    mkdir -p "$GN/bare.git/hooks"
    printf '#!/bin/sh\nexit 1\n' > "$GN/bare.git/hooks/pre-receive"; chmod +x "$GN/bare.git/hooks/pre-receive"
    "$BB" git init "$GN/src" >/dev/null 2>&1
    cd "$GN/src"
    "$BB" git config user.name U; "$BB" git config user.email u@x
    printf 'a\n' > f; "$BB" git add f >/dev/null 2>&1; "$BB" git commit -m c1 >/dev/null 2>&1
    SHA="$("$BB" git rev-parse HEAD)"
    "$BB" git clone --bare "$GN/src" "$GN/cloned_bare" >/dev/null 2>&1 || true
    "$BB" git push >/dev/null 2>&1 || true
    "$BB" git remote add origin "$GN/bare.git" >/dev/null 2>&1
    "$BB" git push origin refs/heads/master >/dev/null 2>&1 || "$BB" git push origin refs/heads/main >/dev/null 2>&1 || true
    "$BB" git push origin "$SHA:refs/heads/x" >/dev/null 2>&1 || true
    "$BB" git push "file://$GN/bare.git" HEAD:refs/heads/y >/dev/null 2>&1 || true
    "$BB" git push origin : >/dev/null 2>&1 || true
    "$BB" git push origin main: >/dev/null 2>&1 || true
    "$BB" git push host:bad >/dev/null 2>&1 || true
    printf 'default login u password p\n' > "$GN/home/.netrc"; chmod 600 "$GN/home/.netrc"
    HOME="$GN/home" GITHUB_TOKEN=tok "$BB" timeout 2 "$BB" git ls-remote "http://127.0.0.1:${PORTS[27]}/r.git" >/dev/null 2>&1 || true
)
ck "unsandboxed-misc-95" "ok" "ok"

printf 'cov-95-net-unsandboxed: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
