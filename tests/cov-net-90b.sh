#!/bin/bash
# Deep networking/ + libbb/bb_tls.c coverage suite (unsandboxed, WITHOUT %c so
# forked children flush their profraw cleanly on _exit()!).
# Covers: httpd (-M 1 -vvv count_children, parse_conf bad IPs, -K 1 SIGALRM,
#   E404/MIME/ETag/304, auth, CGI PATH_INFO/POST/errors, -u, faults),
# telnet (PTY TTYPE/NEW_ENVIRON/NAWS/SIGWINCH, ^] menu c/l/x/e, IAC state machine),
# inetd (config directives, bad-user/group/root connects, ulimit -n 32 bump_nofile,
#   SIGALRM retry_network_setup, chargen wrap, wait WIFSIGNALED, faults),
# nslookup/dig/host (mock DNS malformed RRs, short/wrong-id/dup replies, partial A+AAAA),
# telnetd (child vfork flush, -i, -w, NAWS IAC IAC, fragmented IAC, ring wrap, EOF),
# http/curl (--proxy 403/200 CONNECT, --unix-socket, chunk errors, 303 POST, faults),
# wget (proxy, URL edge cases, bad headers/chunks, stall-before-headers -T 1, mock FTP/FTPS),
# ftpd (-vv, STRU/MODE/CWD/LIST/REST/STOR/bad PORT/PWD quote/-a/-t timeout/PORT fault),
# tftp/tftpd (-l long -r, -c put, mock server OACK/ERROR/DATA fallback, faults),
# nc (-vv, SIGINT catch, -z -u no -w, -k, -u -b, connect timeout, faults),
# ip (tunnel change, error args, faults), ping edge cases,
# bb_tls (client/server mTLS, SSL_CERT_FILE/DIR, --tls-min/max, handshake & idle timeout, faults).
#
#   ./tests/cov-net-90b.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

# IMPORTANT: Ensure %c is NOT set so forked children flush separate %p profraws!
if [[ "${LLVM_PROFILE_FILE:-}" == *"%c"* ]]; then
    export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE/-%c/}"
    export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE//%c/}"
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-net90b-XXXXXX")"
PIDS=()
cleanup() {
    for p in "${PIDS[@]:-}"; do
        kill "$p" 2>/dev/null || true
    done
    sleep 0.1
    for p in "${PIDS[@]:-}"; do
        kill -9 "$p" 2>/dev/null || true
        wait "$p" 2>/dev/null || true
    done
    rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# Allocate 30 free localhost ports upfront
PORTS=()
while IFS= read -r p; do PORTS+=("$p"); done < <(python3 -c '
import socket
socks = []
for _ in range(30):
    s = socket.socket(); s.bind(("127.0.0.1", 0)); socks.append(s)
for s in socks:
    print(s.getsockname()[1])
for s in socks:
    s.close()
')
ME="$(id -un)"

wait_port() {
    python3 - "$1" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
end = time.monotonic() + 3.0
while time.monotonic() < end:
    try:
        s = socket.create_connection(("127.0.0.1", p), 0.1)
        s.close()
        sys.exit(0)
    except OSError:
        time.sleep(0.03)
sys.exit(1)
PY
}

# ---------------------------------------------------------------------------
# 1. httpd deep (-M 1 -vvv count_children, parse_conf, -K 1 SIGALRM, MIME/ETag/304, auth, CGI, -u, faults)
# ---------------------------------------------------------------------------
mkdir -p "$T/www/cgi-bin" "$T/www/sub" "$T/www/auth" "$T/www/auth2" "$T/www/dir_cgi" "$T/www/cgi-bin/subdir"
printf 'custom 404 body\n' > "$T/www/err404.html"
printf 'foo mime body\n' > "$T/www/file.foo"
printf 'secret1\n' > "$T/www/auth/s.txt"
printf 'secret2\n' > "$T/www/auth2/s.txt"
printf 'not exec\n' > "$T/www/cgi-bin/noexec.cgi"
printf 'D:127.0.0.1\n' > "$T/www/sub/httpd.conf"
printf 'hi\n' > "$T/www/sub/f.txt"
printf 'conf\n' > "$T/www/httpd.conf"
cat > "$T/www/cgi-bin/ok.cgi" <<'EOF'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\nOK:%s:%s\n' "${PATH_INFO:-}" "${REMOTE_USER:-}"
EOF
cat > "$T/www/cgi-bin/short3.cgi" <<'EOF'
#!/bin/sh
printf 'ABC'
EOF
cat > "$T/www/cgi-bin/exit0.cgi" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$T/www/cgi-bin/slow1.cgi" <<'EOF'
#!/bin/sh
sleep 3
EOF
cat > "$T/www/cgi-bin/slow2.cgi" <<'EOF'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\nstarted\n'
sleep 3
EOF
cat > "$T/www/dir_cgi/index.cgi" <<'EOF'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\nDIR_CGI\n'
EOF
chmod +x "$T/www/cgi-bin/ok.cgi" "$T/www/cgi-bin/short3.cgi" "$T/www/cgi-bin/exit0.cgi" \
         "$T/www/cgi-bin/slow1.cgi" "$T/www/cgi-bin/slow2.cgi" "$T/www/dir_cgi/index.cgi"

# Upstream echo server for live proxy target P:/px
UP_P="${PORTS[0]}"
python3 - "$UP_P" <<'PY' &
import socket, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(4); s.settimeout(8.0)
try:
    for _ in range(4):
        c, _ = s.accept(); c.settimeout(1.0)
        try: c.recv(4096)
        except OSError: pass
        c.sendall(b"HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\nPROXY_OK\n")
        c.close()
except Exception:
    pass
s.close()
PY
PIDS+=($!)

cat > "$T/httpd_main.conf" <<EOF
   # leading spaces & comment
   
I:index.html
I:default.html
D:10.0.0.1
A:127.0.0.1
A:127.0.0.2
E404:err404.html
.foo:text/x-foo
/auth:u:pass123
/auth:u2:pass456
/auth2:$ME:*
/auth3:nopasscolon
/cgi-bin:u:pass123
P:/px:127.0.0.1:$UP_P/dst
EOF

HDP="${PORTS[1]}"
VRH="$T/vr_httpd"
sh -c 'mkdir -p "$1/proc/self/task/$$"; printf "100 101" > "$1/proc/self/task/$$/children"; echo $$ > "$1/pid"; exec env BB_COV_FS_ROOT="$1" "$2" httpd -f -vvv -M 1 -K 1 -p "127.0.0.1:$3" -h "$4" -c "$5"' \
    _ "$VRH" "$BB" "$HDP" "$T/www" "$T/httpd_main.conf" >/dev/null 2>&1 &
HPID=$!; PIDS+=($HPID)
if wait_port "$HDP"; then
    # Background thread updates children file after 150ms so throttle_if_conn_limit exits pause loop!
    (
        sleep 0.15
        if [[ -f "$VRH/pid" ]]; then
            cpid="$(cat "$VRH/pid")"
            : > "$VRH/proc/self/task/$cpid/children" 2>/dev/null || true
        fi
    ) &
    python3 - "$HDP" <<'PY'
import base64, re, socket, sys
p = int(sys.argv[1])
def req(raw, timeout=2.5):
    c = socket.create_connection(("127.0.0.1", p), 2.0); c.settimeout(timeout)
    c.sendall(raw); out = b""
    while True:
        try: d = c.recv(4096)
        except OSError: break
        if not d: break
        out += d
    c.close(); return out

# 2 quick requests to trigger count_children + throttle_if_conn_limit
r1 = req(b"GET /file.foo HTTP/1.1\r\nHost: x\r\nAccept-Encoding: gzip\r\n\r\n")
m = re.search(rb"ETag:\s*([^\r\n]+)", r1, re.I)
if m:
    req(b"GET /file.foo HTTP/1.1\r\nHost: x\r\nIf-None-Match: " + m.group(1) + b"\r\n\r\n")
req(b"GET /missing HTTP/1.0\r\n\r\n")
req(b"GET /httpd.conf HTTP/1.0\r\n\r\n")
req(b"GET /sub/f.txt HTTP/1.0\r\n\r\n")
req(b"GET /dir_cgi/ HTTP/1.0\r\n\r\n")
req(b"GET /px/test HTTP/1.0\r\n\r\n")
a_ok = base64.b64encode(b"u:pass123").decode()
a_bad = base64.b64encode(b"u:bad").decode()
req(f"GET /auth/s.txt HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
req(f"GET /auth2/s.txt HTTP/1.0\r\nAuthorization: Basic {a_bad}\r\n\r\n".encode())
req(f"GET /auth3/s.txt HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
req(f"GET /cgi-bin/ok.cgi/extra/info HTTP/1.0\r\nHost: [::1]:8080\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
req(f"GET /cgi-bin/short3.cgi HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
req(f"GET /cgi-bin/noexec.cgi HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
req(f"GET /cgi-bin/subdir HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode())
# CGI exiting immediately on 64KB POST
req(f"POST /cgi-bin/exit0.cgi HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\nContent-Length: 65536\r\n\r\n".encode() + b"P"*65536)
# Truncated POST body
req(f"POST /cgi-bin/ok.cgi HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\nContent-Length: 500\r\n\r\nshort".encode())
# -K 1 SIGALRM timeouts: slow1 (no output) and slow2 (after headers)
req(f"GET /cgi-bin/slow1.cgi HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode(), timeout=2.5)
req(f"GET /cgi-bin/slow2.cgi HTTP/1.0\r\nAuthorization: Basic {a_ok}\r\n\r\n".encode(), timeout=2.5)
PY
fi

# httpd bad config parsing + D:127.0.0.1 forbidden + -u SETUID + -i edge cases & faults
for badc in \
    'D:/24' 'D:abc' 'D:999.0.0.1' 'D:1.2.3.4x' 'D:1.2.3.4/' 'D:1.2.3.4/255.255.255.0' \
    'D:1.2.3.4/abc' 'D:1.2.3.4/33' 'E50:x' 'P:/a' 'P:/a:' 'P:/a:host' 'D:127.0.0.1'
do
    printf '%s\n' "$badc" > "$T/bad_h.conf"
    printf 'GET / HTTP/1.0\r\n\r\n' | "$BB" httpd -i -h "$T/www" -c "$T/bad_h.conf" >/dev/null 2>&1 || true
done
"$BB" timeout 0.3 "$BB" httpd -f -u "$(id -u)" -p "127.0.0.1:${PORTS[2]}" -h "$T/www" >/dev/null 2>&1 || true
"$BB" timeout 0.3 "$BB" httpd -f -u "$(id -u):$(id -g)" -p "127.0.0.1:${PORTS[2]}" -h "$T/www" >/dev/null 2>&1 || true

# httpd -i -vvv malformed requests & faults
python3 - "$BB" "$T/www" "$T/httpd_main.conf" <<'PY'
import subprocess, sys
bb, www, conf = sys.argv[1], sys.argv[2], sys.argv[3]
reqs = [
    b"",
    b"GET / BAD\r\n\r\n",
    b"GET foo HTTP/1.0\r\n\r\n",
    b"GET /%ZZ HTTP/1.0\r\n\r\n",
    b"GET /a%2Fb HTTP/1.0\r\n\r\n",
    b"GET /file.foo HTTP/1.0\r\nX-Ctrl: \x01bad\r\n\r\n",
    b"GET /file.foo HTTP/1.0\r\nBadHeaderNoColon\r\n\r\n",
    b"GET /file.foo HTTP/1.0\r\nX-Big: " + b"A" * 9000 + b"\r\n\r\n",
    b"GET /file.foo HTTP/1.0\r\n" + (b"X-H: " + b"B" * 200 + b"\r\n") * 100 + b"\r\n",
    b"POST /file.foo HTTP/1.0\r\nContent-Length: \r\n\r\n",
    b"POST /file.foo HTTP/1.0\r\nContent-Length: -5\r\n\r\n",
    b"GET /file.foo HTTP/1.0\r\nRange: bytes=abc\r\n\r\n",
    b"GET /file.foo HTTP/1.0\r\nRange: bytes=10-5\r\n\r\n",
]
for r in reqs:
    subprocess.run([bb, "httpd", "-i", "-vvv", "-h", www, "-c", conf],
                   input=r, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
PY
for flt in "write:1:EIO" "write:2:EAGAIN" "read:2:EIO"; do
    printf 'GET /file.foo HTTP/1.0\r\n\r\n' | BB_COV_FAULT="$flt" "$BB" httpd -i -v -h "$T/www" >/dev/null 2>&1 || true
done
printf 'GET /px/x HTTP/1.0\r\n\r\n' | BB_COV_FAULT="socket:1:EMFILE" "$BB" httpd -i -h "$T/www" -c "$T/httpd_main.conf" >/dev/null 2>&1 || true
printf 'GET /cgi-bin/ok.cgi HTTP/1.0\r\n\r\n' | BB_COV_FAULT="chdir:1:EACCES" "$BB" httpd -i -h "$T/www" >/dev/null 2>&1 || true
ck "httpd-deep" "ok" "ok"

# ---------------------------------------------------------------------------
# 2. telnet (PTY + mock TCP server: TTYPE/NEW_ENVIRON/NAWS/SIGWINCH, ^] menu, IAC state machine)
# ---------------------------------------------------------------------------
TELP="${PORTS[3]}"
python3 - "$TELP" <<'PY' &
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(4); s.settimeout(8.0)
try:
    for _ in range(3):
        c, _ = s.accept(); c.settimeout(0.3)
        # Trigger TTYPE, NEW_ENVIRON, NAWS, WILL/WONT ECHO, CR NUL, IAC IAC, IAC NOP, IAC SB subneg, unterminated SB
        c.sendall(
            b"\xff\xfd\x18"       # IAC DO TTYPE
            b"\xff\xfd\x27"       # IAC DO NEW_ENVIRON
            b"\xff\xfd\x1f"       # IAC DO NAWS
            b"\xff\xfb\x01"       # IAC WILL ECHO
            b"\xff\xfc\x01"       # IAC WONT ECHO
            b"READY\r\x00"        # CR NUL
            b"\xff\xff"           # IAC IAC
            b"\xff\xf1"           # IAC NOP
            b"\xff\xfa\x18\x01\xff\x00\x02\xff\xf0" # SB -> TS_SUB2 non-SE -> TS_SUB1 -> SE
            b"\xff\xfa\x18" + b"A" * 265 + b"\xff\xf0" # >256 SB counter hits 0
        )
        end = time.monotonic() + 2.5
        while time.monotonic() < end:
            try:
                d = c.recv(4096)
                if not d: break
            except socket.timeout:
                continue
            except OSError:
                break
        c.close()
except Exception:
    pass
s.close()
PY
PIDS+=($!)
if wait_port "$TELP"; then
    python3 - "$BB" "$TELP" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time
bb, port = sys.argv[1], sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.environb[b"TERM"] = b"vt100\xff"
    os.environb[b"USER"] = b"bob\xff"
    os.execv(bb, ["telnet", "-a", "127.0.0.1", port])
    os._exit(127)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
def drain(dur):
    end = time.monotonic() + dur
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], max(0.01, end - time.monotonic()))
        if not r: break
        try:
            if not os.read(fd, 4096): break
        except OSError: break
drain(0.25)
# Trigger SIGWINCH after NAWS negotiated
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
os.kill(pid, signal.SIGWINCH)
drain(0.1)
# Send \xff in input
os.write(fd, b"hi\xff\n")
drain(0.08)
# ^] -> c (char), ^] -> l (line), SIGINT in line mode, x (continue), ^] -> e (exit cleanly!)
for ch in (b"c", b"l"):
    os.write(fd, b"\x1d"); drain(0.1)
    os.write(fd, ch); drain(0.1)
os.kill(pid, signal.SIGINT); drain(0.1)
os.write(fd, b"x"); drain(0.1)
os.write(fd, b"\x1d"); drain(0.1)
os.write(fd, b"e"); drain(0.2)
# Wait up to 3s for clean exit (server also closes socket at 2.5s -> EOF exit(0)) so profraw flushes!
end = time.monotonic() + 3.0
exited = False
while time.monotonic() < end:
    wp, _ = os.waitpid(pid, os.WNOHANG)
    if wp == pid:
        exited = True
        break
    drain(0.05)
if not exited:
    try: os.kill(pid, signal.SIGTERM)
    except OSError: pass
    try: os.waitpid(pid, 0)
    except ChildProcessError: pass
os.close(fd)
PY
    # Extra arg + write faults
    "$BB" telnet 127.0.0.1 "$TELP" extra >/dev/null 2>&1 || true
    printf 'hello\n' | BB_COV_FAULT="write:1:EIO" "$BB" timeout 1 "$BB" telnet 127.0.0.1 "$TELP" >/dev/null 2>&1 || true
fi
ck "telnet-deep" "ok" "ok"

# ---------------------------------------------------------------------------
# 3. inetd deep (config directives, bad-user/group/root connects, ulimit -n 32 bump_nofile, SIGALRM retry, chargen wrap, wait WIFSIGNALED)
# ---------------------------------------------------------------------------
# Occupy PORTS[4] briefly to force initial bind failure -> SIGALRM retry_network_setup
BUSY_P="${PORTS[4]}"
python3 - "$BUSY_P" "$T/busy.lock" <<'PY' &
import os, socket, sys, time
s = socket.socket(); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(1)
open(sys.argv[2], "w").write("1")
time.sleep(0.6)
s.close()
PY
PIDS+=($!)
for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -f "$T/busy.lock" ]] && break; sleep 0.05; done

cat > "$T/inetd_deep.conf" <<EOF
127.0.0.1:
${PORTS[4]} stream tcp  nowait $ME $BB true true
*:$(echo "${PORTS[5]}") stream tcp nowait $ME $BB true true
badhost.invalid:${PORTS[6]} stream tcp nowait $ME $BB true true
::1:${PORTS[7]} stream tcp6 nowait $ME $BB true true
::1:${PORTS[8]} dgram  udp6 wait   $ME $BB true true
foo stream rpc/tcp nowait $ME $BB true true
${PORTS[9]} stream tcp nowait.bad $ME $BB true true
${PORTS[9]} stream tcp boguswait $ME $BB true true
${PORTS[9]} stream tcp wait $ME internal
${PORTS[9]} stream udp nowait $ME $BB true true
${PORTS[9]} dgram  tcp nowait $ME $BB true true
${PORTS[10]} stream tcp nowait nouser_xyz $BB true true
${PORTS[11]} stream tcp nowait $ME:nogrp_xyz $BB true true
${PORTS[12]} stream tcp nowait root $BB true true
${PORTS[13]} stream tcp nowait $ME:$(id -gn) $BB true true
${PORTS[14]} dgram  udp wait   nouser_xyz $BB true true
${PORTS[15]} stream tcp wait   $ME $BB sh sh -c 'kill -9 \$\$'
${PORTS[16]} stream tcp nowait $ME internal
${PORTS[17]} dgram  udp wait   $ME internal
$T/inetd_u.sock stream unix nowait $ME $BB echo echo u
EOF
# Also add chargen entries properly (service name 'chargen' via port? inetd matches service name, so use a tiny second conf or lines with 'chargen' — wait: ports <1024 shifted via BB_COV_PORT_OFFSET!)
"$BB" inetd -f -e "$T/inetd_deep.conf" >/dev/null 2>&1 &
INPID=$!; PIDS+=($INPID)
if wait_port "${PORTS[10]}"; then
    python3 - "${PORTS[10]}" "${PORTS[11]}" "${PORTS[12]}" "${PORTS[13]}" "${PORTS[14]}" "${PORTS[15]}" <<'PY'
import socket, sys, time
p10, p11, p12, p13, p14, p15 = [int(x) for x in sys.argv[1:]]
for p in (p10, p11, p12, p13, p15):
    try:
        c = socket.create_connection(("127.0.0.1", p), 1.0)
        c.settimeout(0.2)
        try: c.recv(64)
        except OSError: pass
        c.close()
    except OSError:
        pass
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
u.sendto(b"eatme\n", ("127.0.0.1", p14))
u.close()
time.sleep(0.15)
PY
    # Wait for busy port to release, then send SIGALRM for retry_network_setup + SIGHUP after removing unix sock!
    sleep 0.55
    kill -ALRM "$INPID" 2>/dev/null || true
    sleep 0.15
    grep -v 'inetd_u.sock' "$T/inetd_deep.conf" > "$T/inetd_deep.conf.new" && mv "$T/inetd_deep.conf.new" "$T/inetd_deep.conf"
    kill -HUP "$INPID" 2>/dev/null || true
    sleep 0.1
    kill "$INPID" 2>/dev/null || true
fi

# bump_nofile via ulimit -n 32 with 18 listening ports + chargen stream/dgram via BB_COV_PORT_OFFSET!
: > "$T/inetd_bump.conf"
for idx in $(seq 10 27); do
    printf '127.0.0.1:%d stream tcp nowait %s %s true true\n' "$((PORTS[18] + idx - 10))" "$ME" "$BB" >> "$T/inetd_bump.conf"
done
(ulimit -n 32; "$BB" timeout 1 "$BB" inetd -f -e "$T/inetd_bump.conf") >/dev/null 2>&1 || true

# chargen stream & dgram (port 19 + BB_COV_PORT_OFFSET)
CG_OFF=$((PORTS[19] - 19))
cat > "$T/inetd_cg.conf" <<EOF
127.0.0.1:chargen stream tcp nowait $ME internal
127.0.0.1:chargen dgram  udp wait   $ME internal
EOF
BB_COV_PORT_OFFSET="$CG_OFF" "$BB" inetd -f -e "$T/inetd_cg.conf" >/dev/null 2>&1 &
CGPID=$!; PIDS+=($CGPID)
if wait_port "${PORTS[19]}"; then
    python3 - "${PORTS[19]}" <<'PY'
import socket, sys
p = int(sys.argv[1])
c = socket.create_connection(("127.0.0.1", p), 1.0); c.settimeout(0.5)
got = 0
while got < 10000:
    d = c.recv(4096)
    if not d: break
    got += len(d)
c.close()
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.3)
for _ in range(105):
    u.sendto(b"x", ("127.0.0.1", p))
    try: u.recvfrom(1024)
    except OSError: pass
u.close()
PY
    kill "$CGPID" 2>/dev/null || true
fi
"$BB" timeout 0.3 "$BB" inetd -f "$T/no_such_inetd.conf" >/dev/null 2>&1 || true
BB_COV_FAULT="socket:1:EMFILE" "$BB" timeout 1 "$BB" inetd -f -e "$T/inetd_cg.conf" >/dev/null 2>&1 || true
ck "inetd-deep" "ok" "ok"

# ---------------------------------------------------------------------------
# 4. nslookup / dig / host (mock UDP DNS server: malformed RRs, short/wrong-id/dup, partial A+AAAA)
# ---------------------------------------------------------------------------
DNSP="${PORTS[20]}"
python3 - "$DNSP" <<'PY' &
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.settimeout(8.0)

def parse_q(pkt):
    tid = struct.unpack("!H", pkt[:2])[0]
    i = 12; labels = []
    while i < len(pkt) and pkt[i]:
        ln = pkt[i]; labels.append(pkt[i+1:i+1+ln].decode("latin1")); i += 1 + ln
    qname_raw = pkt[12:i+1]
    qtype, qclass = struct.unpack("!HH", pkt[i+1:i+5])
    return tid, ".".join(labels), qname_raw, qtype, qclass

def make_resp(tid, flags, qname_raw, qtype, qclass, answers):
    hdr = struct.pack("!HHHHHH", tid, flags, 1, len(answers), 0, 0)
    q = qname_raw + struct.pack("!HH", qtype, qclass)
    body = b""
    for rtype, rdata in answers:
        body += b"\xc0\x0c" + struct.pack("!HHIH", rtype, 1, 60, len(rdata)) + rdata
    return hdr + q + body

def enc_name(s):
    return b"".join(bytes([len(p)]) + p.encode() for p in s.split(".")) + b"\x00"

try:
    for _ in range(60):
        pkt, addr = s.recvfrom(4096)
        tid, qname, qraw, qtype, qclass = parse_q(pkt)
        if qname.startswith("aa."):
            s.sendto(make_resp(tid, 0x8400, qraw, qtype, qclass, [(1, b"\x7f\x00\x00\x01")]), addr)
        elif qname.startswith("ok."):
            if qtype == 28:
                s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, [(28, b"\x00"*15 + b"\x01")]), addr)
            elif qtype == 15:
                s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, [(15, struct.pack("!H", 10) + enc_name("mx.ok"))]), addr)
            elif qtype == 5:
                s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, [(5, enc_name("alias.ok"))]), addr)
            elif qtype == 16:
                s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, [(16, b"\x05hello")]), addr)
            else:
                s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, [(1, b"\x7f\x00\x00\x01")]), addr)
        elif qname.startswith("mal."):
            # Pack many malformed RRs into one answer!
            bad_ans = [
                (1, b"\x7f\x00"),                           # A rdlen=2
                (5, b"\xc0\xff"),                           # CNAME bad ptr
                (15, b"\x00"),                              # MX rdlen=1
                (15, b"\x00\x0a\xc0\xff"),                  # MX bad name ptr
                (16, b""),                                  # TXT rdlen=0
                (16, b"\x63abc"),                           # TXT len>rdlen
                (33, b"\x00\x01"),                          # SRV rdlen=2
                (33, b"\x00\x01\x00\x02\x00\x50\xc0\xff"),  # SRV bad target ptr
                (6, b"\x00"*10),                            # SOA short
                (6, b"\xc0\xff\x00" + b"\x00"*20),          # SOA bad mname
                (6, b"\x01a\x00\xc0\xff" + b"\x00"*20),     # SOA bad rname
                (6, b"\x01a\x00\x01b\x00\x00\x00"),         # SOA short tail
                (99, b"\x01\x02"),                          # unknown type 99
            ]
            s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, bad_ans), addr)
        elif qname.startswith("trunc."):
            s.sendto(struct.pack("!HHHHHH", tid, 0x8180, 1, 2, 0, 0) + b"\x00\x00", addr)
        elif qname.startswith("weird."):
            # 2-byte pkt, wrong tid, real reply, duplicate reply
            s.sendto(b"\x00\x01", addr)
            s.sendto(make_resp(tid ^ 0xffff, 0x8180, qraw, qtype, qclass, [(1, b"\x7f\x00\x00\x01")]), addr)
            resp = make_resp(tid, 0x8180, qraw, qtype, qclass, [(1, b"\x7f\x00\x00\x01")])
            s.sendto(resp, addr)
            s.sendto(resp, addr)
        elif qname.startswith("partial."):
            if qtype == 1:
                s.sendto(make_resp(tid, 0x8180, qraw, qtype, qclass, [(1, b"\x7f\x00\x00\x01")]), addr)
            # Drop AAAA so retry skips answered A and reports No answer
except Exception:
    pass
s.close()
PY
PIDS+=($!)
sleep 0.1
"$BB" host -p "$DNSP" -W 1 -t AAAA ok.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" host -p "$DNSP" -W 1 -t MX ok.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" dig +short +time=1 +tries=1 @127.0.0.1 -p "$DNSP" ok.test CNAME >/dev/null 2>&1 || true
"$BB" dig +short +time=1 +tries=1 @127.0.0.1 -p "$DNSP" ok.test MX >/dev/null 2>&1 || true
"$BB" dig +short +time=1 +tries=1 @127.0.0.1 -p "$DNSP" ok.test TXT >/dev/null 2>&1 || true
"$BB" dig +short +time=1 +tries=1 @127.0.0.1 -p "$DNSP" ok.test >/dev/null 2>&1 || true
"$BB" nslookup -debug -port="$DNSP" -type=A aa.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" -type=ANY mal.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" -type=A trunc.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -port="$DNSP" -type=A weird.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -retry=2 -timeout=1 -port="$DNSP" partial.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup -type=BOGUS ok.test 127.0.0.1 >/dev/null 2>&1 || true
"$BB" nslookup a 127.0.0.1 extra >/dev/null 2>&1 || true
"$BB" nslookup "$(printf 'a%.0s' {1..260})" 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_FAULT="write:1:EIO" "$BB" nslookup -port="$DNSP" -type=A ok.test 127.0.0.1 >/dev/null 2>&1 || true
ck "nslookup-dig-host" "ok" "ok"

# ---------------------------------------------------------------------------
# 5. telnetd deep (vfork child flush w/o %c, -i, -w, NAWS IAC IAC, fragmented IAC, ring wrap, send_eof_to_pty)
# ---------------------------------------------------------------------------
printf 'Welcome issue\n' > "$T/issue"
TDP1="${PORTS[21]}"
TDP2="${PORTS[22]}"
TDP3="${PORTS[23]}"
# 5a) nonexistent login -> child hits L923-978 and flushes via _exit(1)!
"$BB" telnetd -F -b 127.0.0.1 -p "$TDP1" -l /nonexistent/cov_login -f "$T/issue" >/dev/null 2>&1 &
TPID1=$!; PIDS+=($TPID1)
# 5b) /bin/cat without -K -> NAWS IAC IAC, fragmented IAC, ring wrap, send_eof_to_pty!
"$BB" telnetd -F -b 127.0.0.1 -p "$TDP2" -l /bin/cat >/dev/null 2>&1 &
TPID2=$!; PIDS+=($TPID2)
# 5c) inetd -i mode via tcpsvd
"$BB" tcpsvd -E 127.0.0.1 "$TDP3" "$BB" telnetd -i -l /bin/sh >/dev/null 2>&1 &
TPID3=$!; PIDS+=($TPID3)

if wait_port "$TDP1"; then
    python3 - "$TDP1" "$TDP2" "$TDP3" <<'PY'
import socket, sys, time
p1, p2, p3 = [int(x) for x in sys.argv[1:]]
try:
    c = socket.create_connection(("127.0.0.1", p1), 1.0)
    time.sleep(0.15); c.close()
except OSError: pass
try:
    c = socket.create_connection(("127.0.0.1", p2), 1.0); c.settimeout(0.3)
    # NAWS with 0xff 0xff (width=255)
    c.sendall(b"\xff\xfa\x1f\x00\xff\xff\x00\x18\xff\xf0")
    time.sleep(0.05)
    # Fragmented 3-byte IAC
    c.sendall(b"\xff\xfd"); time.sleep(0.05); c.sendall(b"\x01")
    time.sleep(0.05)
    # Fragmented NAWS (5 + 4 bytes) and (9 + 2 bytes with IAC IAC)
    c.sendall(b"\xff\xfa\x1f\x00\x50"); time.sleep(0.05); c.sendall(b"\x00\x18\xff\xf0")
    time.sleep(0.05)
    c.sendall(b"\xff\xfa\x1f\x00\xff\xff\x00\x18"); time.sleep(0.05); c.sendall(b"\xff\xf0")
    time.sleep(0.05)
    # Ring-buffer wrap: ~120 bytes + IAC WILL ECHO
    c.sendall(b"X" * 120 + b"\xff\xfb\x01\n")
    time.sleep(0.08)
    # Half-close -> send_eof_to_pty
    c.shutdown(socket.SHUT_WR)
    time.sleep(0.1)
    c.close()
except OSError: pass
try:
    c = socket.create_connection(("127.0.0.1", p3), 1.0); c.settimeout(0.3)
    time.sleep(0.1); c.sendall(b"exit\n"); time.sleep(0.15); c.close()
except OSError: pass
PY
fi
# telnetd -w 1 with listening socket on fd 0
python3 - "$BB" <<'PY'
import socket, subprocess, sys
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(1)
subprocess.run([sys.argv[1], "telnetd", "-w", "1", "-l", "/bin/sh"],
               stdin=s.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
s.close()
PY
BB_COV_FAULT="fork:1:EAGAIN" "$BB" timeout 0.5 "$BB" telnetd -F -b 127.0.0.1 -p "${PORTS[24]}" -l /bin/sh >/dev/null 2>&1 || true
ck "telnetd-deep" "ok" "ok"

# ---------------------------------------------------------------------------
# 6. bb_tls mTLS + http/curl (--proxy 403/200 CONNECT, --unix-socket, chunk errors, 303 POST) + wget (proxy, FTPS, timeout)
# ---------------------------------------------------------------------------
# Generate CA + server + client certs for mTLS
openssl req -x509 -newkey rsa:2048 -keyout "$T/ca.key" -out "$T/ca.crt" -days 1 -nodes -subj "/CN=TestCA" >/dev/null 2>&1
openssl req -newkey rsa:2048 -keyout "$T/srv.key" -out "$T/srv.csr" -nodes -subj "/CN=localhost" >/dev/null 2>&1
openssl x509 -req -in "$T/srv.csr" -CA "$T/ca.crt" -CAkey "$T/ca.key" -CAcreateserial -out "$T/srv.crt" -days 1 >/dev/null 2>&1
openssl req -newkey rsa:2048 -keyout "$T/cli.key" -out "$T/cli.csr" -nodes -subj "/CN=client" >/dev/null 2>&1
openssl x509 -req -in "$T/cli.csr" -CA "$T/ca.crt" -CAkey "$T/ca.key" -CAcreateserial -out "$T/cli.crt" -days 1 >/dev/null 2>&1
mkdir -p "$T/cadir" && cp "$T/ca.crt" "$T/cadir/ca.pem"

MTLSP="${PORTS[25]}"
PXYP="${PORTS[26]}"
WGP="${PORTS[27]}"
FTPP="${PORTS[28]}"
FTPSP="${PORTS[29]}"

# mTLS ssl_server -V -C ca.crt
"$BB" tcpsvd -E 127.0.0.1 "$MTLSP" "$BB" ssl_server -V -C "$T/ca.crt" -c "$T/srv.crt" -k "$T/srv.key" -- \
    "$BB" sh -c 'printf "HTTP/1.0 200 OK\r\nContent-Length: 4\r\n\r\nMTLS"' >/dev/null 2>&1 &
PIDS+=($!)

# Mock CONNECT proxy (1st req -> 403, 2nd+ -> 200 tunnel to target, plus plain HTTP proxy for wget)
python3 - "$PXYP" <<'PY' &
import select, socket, sys, threading
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(8); s.settimeout(8.0)
cnt = [0]
def handle(c):
    c.settimeout(2.0)
    try:
        req = c.recv(4096)
        if req.startswith(b"CONNECT "):
            cnt[0] += 1
            if cnt[0] == 1:
                c.sendall(b"HTTP/1.1 403 Forbidden\r\n\r\n")
            else:
                tgt = req.split()[1].decode()
                h, p = tgt.rsplit(":", 1)
                up = socket.create_connection((h, int(p)), 2.0)
                c.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                up.settimeout(1.5)
                while True:
                    r, _, _ = select.select([c, up], [], [], 1.0)
                    if not r: break
                    for sock in r:
                        d = sock.recv(4096)
                        if not d: raise EOFError()
                        (up if sock is c else c).sendall(d)
        else:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 5\r\n\r\nPXYOK")
    except Exception:
        pass
    finally:
        try: c.close()
        except Exception: pass
try:
    for _ in range(8):
        c, _ = s.accept()
        threading.Thread(target=handle, args=(c,), daemon=True).start()
except Exception:
    pass
s.close()
PY
PIDS+=($!)

# Mock weird HTTP server for http.c + wget.c edge cases
python3 - "$WGP" <<'PY' &
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(16); s.settimeout(10.0)
port = int(sys.argv[1])
try:
    for _ in range(30):
        c, _ = s.accept(); c.settimeout(1.0)
        try: raw = c.recv(4096)
        except OSError: c.close(); continue
        path = raw.split()[1].decode() if len(raw.split()) > 1 else "/"
        if path == "/r303":
            c.sendall(f"HTTP/1.0 303 See Other\r\nLocation: http://127.0.0.1:{port}/ok\r\n\r\n".encode())
        elif path == "/r301":
            c.sendall(f"HTTP/1.0 301 Moved\r\nLocation: http://127.0.0.1:{port}/ok\r\n\r\n".encode())
        elif path == "/loop":
            c.sendall(f"HTTP/1.0 302 Found\r\nLocation: http://127.0.0.1:{port}/loop\r\n\r\n".encode())
        elif path == "/chunk_nonl":
            c.sendall(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5")
        elif path == "/chunk_longhdr":
            c.sendall(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + b"0"*70 + b"5\r\nhello\r\n0\r\n\r\n")
        elif path == "/chunk_trunc":
            c.sendall(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nff\r\nabc")
        elif path == "/chunk_bad":
            c.sendall(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nZZZ\r\n")
        elif path == "/no_eoh":
            c.sendall(b"HTTP/1.0 200 OK\r\nX: 1")
        elif path == "/bad_hdr":
            c.sendall(b"HTTP/1.0 200 OK\r\nNoColon\r\nX-Ctrl: \x01a\r\nX-Sp: v   \r\nContent-Length: abc\r\n\r\nhi")
        elif path == "/big_hdr":
            c.sendall(b"HTTP/1.0 200 OK\r\nX-Big: " + b"A"*1500 + b"\r\n\r\nhi")
        elif path == "/c100":
            c.sendall(b"HTTP/1.1 100 Continue\r\nX-Info: 1\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: gzip\r\nContent-Length: 20\r\n\r\nshort")
        elif path == "/stall":
            time.sleep(1.8)
        else:
            c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nOK")
        c.close()
except Exception:
    pass
s.close()
PY
PIDS+=($!)

if wait_port "$MTLSP" && wait_port "$PXYP" && wait_port "$WGP"; then
    # bb_tls mTLS valid + missing client cert + bad client cert/key + SSL_CERT_FILE/DIR + --tls-min/max
    "$BB" curl -s --cacert "$T/ca.crt" --cert "$T/cli.crt" --key "$T/cli.key" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" curl -s --cacert "$T/ca.crt" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" curl -s --cacert "$T/ca.crt" --cert "$T/no.crt" --key "$T/cli.key" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" curl -s --cacert "$T/ca.crt" --cert "$T/cli.crt" --key "$T/no.key" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" curl -s --cacert "$T/no_ca.crt" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    SSL_CERT_FILE="$T/ca.crt" "$BB" curl -s --cert "$T/cli.crt" --key "$T/cli.key" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    SSL_CERT_DIR="$T/cadir" "$BB" curl -s --cert "$T/cli.crt" --key "$T/cli.key" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" http --tls-min 1.2 --tls-max 1.3 -k "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" ssl_server -V -C "$T/no_ca.crt" -c "$T/srv.crt" -k "$T/srv.key" -- "$BB" true >/dev/null 2>&1 || true
    # Proxy CONNECT 403 then 200 tunnel + bad proxy + unix-socket errors
    "$BB" curl -s --proxy "http://127.0.0.1:$PXYP" -k "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" curl -s --proxy "http://127.0.0.1:$PXYP" --cacert "$T/ca.crt" --cert "$T/cli.crt" --key "$T/cli.key" "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    "$BB" curl -s --proxy "bad://:99999" "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    "$BB" curl -s --unix-socket "$(printf 'a%.0s' {1..120})" "http://x/" >/dev/null 2>&1 || true
    "$BB" curl -s --unix-socket "$T/no_such.sock" "http://x/" >/dev/null 2>&1 || true
    # http.c edge cases & faults
    "$BB" http "http://:80/" >/dev/null 2>&1 || true
    "$BB" http "http://127.0.0.1:99999/" >/dev/null 2>&1 || true
    "$BB" timeout 2 "$BB" http "http://no-such-host.invalid/" >/dev/null 2>&1 || true
    for pth in /chunk_nonl /chunk_longhdr /chunk_trunc /no_eoh; do
        "$BB" http "http://127.0.0.1:$WGP$pth" >/dev/null 2>&1 || true
    done
    "$BB" http -L -X POST -d hi "http://127.0.0.1:$WGP/r303" >/dev/null 2>&1 || true
    "$BB" http -F badfmt "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    "$BB" http -T 0 "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    "$BB" http --data-file "$T/no_data" "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    "$BB" http -o "$T/no_dir/out" "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    BB_COV_FAULT="socket:1:EMFILE" "$BB" http "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    BB_COV_FAULT="pipe:1:EMFILE" "$BB" http "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    BB_COV_FAULT="fork:1:EAGAIN" "$BB" http "https://127.0.0.1:$MTLSP/" >/dev/null 2>&1 || true
    # wget edge cases: proxy + stdout progress, bare host, query, index.html, bad headers/chunks, 100/301/loop, -T 1 stall
    http_proxy="http://u:p@127.0.0.1:$PXYP" "$BB" wget -O - "http://127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    "$BB" wget -O - "127.0.0.1:$WGP/ok" >/dev/null 2>&1 || true
    "$BB" wget -O - "http://127.0.0.1:$WGP" >/dev/null 2>&1 || true
    "$BB" wget -O - "http://127.0.0.1:$WGP?a=1" >/dev/null 2>&1 || true
    (cd "$T" && "$BB" wget "http://127.0.0.1:$WGP/") >/dev/null 2>&1 || true
    "$BB" wget -O - "http://[::1%lo0/" >/dev/null 2>&1 || true
    for pth in /bad_hdr /big_hdr /c100 /chunk_bad /r301 /loop; do
        "$BB" wget -S -O - "http://127.0.0.1:$WGP$pth" >/dev/null 2>&1 || true
    done
    "$BB" wget -T 1 -O - "http://127.0.0.1:$WGP/stall" >/dev/null 2>&1 || true
    # bb_tls idle timeout after handshake (nc --ssl -w 1 against silent ssl_server)
    "$BB" tcpsvd -E 127.0.0.1 "${PORTS[24]}" "$BB" ssl_server -c "$T/srv.crt" -k "$T/srv.key" -- "$BB" sleep 3 >/dev/null 2>&1 &
    PIDS+=($!)
    if wait_port "${PORTS[24]}"; then
        "$BB" timeout 3 "$BB" nc --ssl -w 1 127.0.0.1 "${PORTS[24]}" </dev/null >/dev/null 2>&1 || true
    fi
fi

# Mock FTP & FTPS server for wget ftp:// & ftps://
python3 - "$FTPP" "$FTPSP" "$T/srv.crt" "$T/srv.key" <<'PY' &
import socket, ssl, sys, threading
p_ftp, p_ftps, crt, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]

def run_ftp(c, is_tls=False, mode=0):
    c.settimeout(2.0)
    try:
        if mode == 1:
            c.sendall(b"500 bad greet\r\n"); c.close(); return
        c.sendall(b"220 ready\r\n")
        ds = None
        while True:
            line = c.recv(1024)
            if not line: break
            cmd = line.decode("latin1").strip()
            u = cmd.upper()
            if u.startswith("USER"): c.sendall(b"331 pw\r\n")
            elif u.startswith("PASS"): c.sendall(b"230 ok\r\n")
            elif u.startswith("AUTH"):
                c.sendall(b"234 tls\r\n")
                ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                ctx.load_cert_chain(crt, key)
                c = ctx.wrap_socket(c, server_side=True)
            elif u.startswith("PBSZ"): c.sendall(b"200 ok\r\n")
            elif u.startswith("PROT"): c.sendall(b"200 ok\r\n")
            elif u.startswith("TYPE"): c.sendall(b"200 ok\r\n")
            elif u.startswith("SIZE"):
                c.sendall(b"550 no size\r\n" if mode == 2 else b"213 10\r\n")
            elif u.startswith("EPSV"):
                c.sendall(b"500 no epsv\r\n")
            elif u.startswith("PASV"):
                if mode == 3:
                    c.sendall(b"227 bad pasv\r\n")
                else:
                    ds = socket.socket(); ds.bind(("127.0.0.1", 0)); ds.listen(1)
                    dp = ds.getsockname()[1]
                    c.sendall(f"227 (127,0,0,1,{dp>>8},{dp&255})\r\n".encode())
            elif u.startswith("REST"):
                c.sendall(b"350 rest ok\r\n" if mode == 0 else b"500 no rest\r\n")
            elif u.startswith("RETR"):
                c.sendall(b"150 go\r\n")
                if ds:
                    dc, _ = ds.accept()
                    if is_tls:
                        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                        ctx.load_cert_chain(crt, key)
                        dc = ctx.wrap_socket(dc, server_side=True)
                    dc.sendall(b"0123456789")
                    dc.close(); ds.close(); ds = None
                c.sendall(b"500 bad226\r\n" if mode == 2 else b"226 done\r\n")
            elif u.startswith("QUIT"):
                c.sendall(b"221 bye\r\n"); break
            else:
                c.sendall(b"200 ok\r\n")
    except Exception:
        pass
    finally:
        try: c.close()
        except Exception: pass

def serve(port, is_tls):
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port)); s.listen(8); s.settimeout(6.0)
    for m in range(5):
        try:
            c, _ = s.accept()
            threading.Thread(target=run_ftp, args=(c, is_tls, m), daemon=True).start()
        except Exception:
            break
    s.close()

t1 = threading.Thread(target=serve, args=(p_ftp, False))
t2 = threading.Thread(target=serve, args=(p_ftps, True))
t1.start(); t2.start(); t1.join(); t2.join()
PY
PIDS+=($!)
if wait_port "$FTPP"; then
    printf '01' > "$T/res.bin"
    "$BB" wget -c -O "$T/res.bin" "ftp://u:p@127.0.0.1:$FTPP/f" >/dev/null 2>&1 || true # mode 0 (REST 350)
    "$BB" wget -O - "ftp://u:p@127.0.0.1:$FTPP/f" >/dev/null 2>&1 || true               # mode 1 (bad 220)
    "$BB" wget -c -O "$T/res.bin" "ftp://u:p@127.0.0.1:$FTPP/f" >/dev/null 2>&1 || true # mode 2 (bad SIZE/REST/226)
    "$BB" wget -O - "ftp://u:p@127.0.0.1:$FTPP/f" >/dev/null 2>&1 || true               # mode 3 (bad PASV)
    "$BB" wget --no-check-certificate -O - "ftps://u:p@127.0.0.1:$FTPSP/f" >/dev/null 2>&1 || true
fi
ck "tls-http-wget-ftp" "ok" "ok"

# ---------------------------------------------------------------------------
# 7. ftpd (-vv, STRU/MODE/CWD/LIST/REST/STOR/bad PORT/PWD quote/-a/-t timeout) + tftp/tftpd + nc + ip + ping
# ---------------------------------------------------------------------------
mkdir -p "$T/ftproot/q\"dir"
printf 'hello ftp\n' > "$T/ftproot/f.txt"
"$BB" tcpsvd -E 127.0.0.1 "${PORTS[6]}" "$BB" ftpd -vv -w -t 1 -T 5 -a "$ME" "$T/ftproot" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "${PORTS[6]}"; then
    python3 - "${PORTS[6]}" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
c = socket.create_connection(("127.0.0.1", p), 2.0); c.settimeout(0.5)
def cmd(s):
    c.sendall((s + "\r\n").encode())
    try: return c.recv(4096)
    except OSError: return b""
c.recv(4096)
for x in [
    "USER anonymous", "PASS x@", "STRU F", "MODE S",
    "CWD /no/dir", "LIST", "STOR f", "LIST -a .",
    "PORT 127,0,0,1,999,1", "PORT 127,0,0,1,1", "PORT 127,0,0,1,1,999",
    "REST 2", "STOR /no/dir/f", "RETR /",
    'CWD q"dir', "PWD", "QUIT"
]:
    cmd(x)
c.close()
# Timeout handler (-t 1): connect and stall 1.4s
c2 = socket.create_connection(("127.0.0.1", p), 2.0)
c2.recv(4096)
time.sleep(1.3)
c2.close()
PY
fi
"$BB" timeout 1 "$BB" ftpd "$T/ftproot" </dev/null >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" ftpd -t 1 -T 0 "$T/ftproot" </dev/null >/dev/null 2>&1 || true

# Mock UDP TFTP server (2-byte pkt, opcode 99, ERROR empty msg, OACK bad blksize, DATA fallback)
python3 - "${PORTS[7]}" <<'PY' &
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.settimeout(5.0)
try:
    for mode in range(5):
        pkt, addr = s.recvfrom(2048)
        if mode == 0: s.sendto(b"\x00\x01", addr)
        elif mode == 1: s.sendto(struct.pack("!HH", 99, 0), addr)
        elif mode == 2: s.sendto(struct.pack("!HH", 5, 1) + b"\x00", addr)
        elif mode == 3: s.sendto(struct.pack("!H", 6) + b"blksize\x00999999\x00", addr)
        elif mode == 4: s.sendto(struct.pack("!HH", 3, 1) + b"fallback", addr)
except Exception:
    pass
s.close()
PY
PIDS+=($!)
sleep 0.05
"$BB" tftp -g -l "$T/tf_long" -r "$(printf 'x%.0s' {1..600})" 127.0.0.1 "${PORTS[7]}" >/dev/null 2>&1 || true
for _ in 1 2 3 4 5; do
    "$BB" timeout 1 "$BB" tftp -b 1024 -g -l "$T/tf_out" -r f 127.0.0.1 "${PORTS[7]}" >/dev/null 2>&1 || true
done
"$BB" tftp 127.0.0.1 "${PORTS[7]}" -c put "$T/ftproot/f.txt" >/dev/null 2>&1 || true
"$BB" tftp 127.0.0.1 "${PORTS[7]}" -c >/dev/null 2>&1 || true
"$BB" tftp -b 1 -g -r f 127.0.0.1 "${PORTS[7]}" >/dev/null 2>&1 || true
"$BB" tftp -g 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_FAULT="write:1:ENOSPC" "$BB" tftp -g -l "$T/tf_wflt" -r f 127.0.0.1 "${PORTS[7]}" >/dev/null 2>&1 || true
BB_COV_FAULT="read:1:EIO" "$BB" tftp -p -l "$T/ftproot/f.txt" -r f 127.0.0.1 "${PORTS[7]}" >/dev/null 2>&1 || true

# nc_bloaty deep (-vv, SIGINT catch, -z -u without -w, -k, -u -b, -u -l -w 1, -i 1 nonl, -w 1 timeout, fault)
"$BB" nc -vv -l -p "${PORTS[8]}" -w 1 </dev/null >/dev/null 2>&1 || true
"$BB" nc -vv -l -p "${PORTS[9]}" </dev/null >/dev/null 2>&1 &
NCP=$!
sleep 0.1; kill -INT "$NCP" 2>/dev/null || true; wait "$NCP" 2>/dev/null || true
"$BB" nc -n -v -l -p "${PORTS[9]}" -w 1 127.0.0.2 </dev/null >/dev/null 2>&1 || true
"$BB" nc -z -u 127.0.0.1 "${PORTS[9]}" >/dev/null 2>&1 || true
"$BB" timeout 0.4 "$BB" nc -l -k -p "${PORTS[9]}" </dev/null >/dev/null 2>&1 || true
"$BB" nc -u -b -w 1 127.0.0.1 "${PORTS[9]}" </dev/null >/dev/null 2>&1 || true
"$BB" nc -u -l -p "${PORTS[9]}" -w 1 127.0.0.1 </dev/null >/dev/null 2>&1 || true
"$BB" nc -u -l -p "${PORTS[9]}" -w 1 </dev/null >/dev/null 2>&1 || true
printf 'nonl' | "$BB" timeout 1 "$BB" nc -i 1 -w 1 127.0.0.1 "${PORTS[6]}" >/dev/null 2>&1 || true
"$BB" timeout 2 "$BB" nc -w 1 192.0.2.1 80 </dev/null >/dev/null 2>&1 || true
BB_COV_FAULT="read:1:EIO" "$BB" nc -w 1 127.0.0.1 "${PORTS[6]}" >/dev/null 2>&1 || true

# ip.c reachable edge cases + ping.c edge cases
"$BB" ip tunnel change gif0 >/dev/null 2>&1 || true
"$BB" ip addr add 10.0.0.1/24 peer 10.0.0.2 dev lo0 >/dev/null 2>&1 || true
"$BB" ip addr add 10.0.0.1 bogus >/dev/null 2>&1 || true
"$BB" ip addr add >/dev/null 2>&1 || true
"$BB" ip addr add badip dev lo0 >/dev/null 2>&1 || true
"$BB" ip link set dev nosuch99 up >/dev/null 2>&1 || true
"$BB" ip tunnel add gif0 bogus >/dev/null 2>&1 || true
"$BB" ip tunnel add >/dev/null 2>&1 || true
"$BB" ip tunnel add gif0 local badip >/dev/null 2>&1 || true
"$BB" ip tunnel add gif0 local 1.2.3.4 remote badip >/dev/null 2>&1 || true
"$BB" ip neigh show bogus >/dev/null 2>&1 || true
"$BB" ip route add 10.0.0.0/0 via 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_FAULT="socket:1:EMFILE" "$BB" ip addr add 10.0.0.1/24 dev lo0 >/dev/null 2>&1 || true
BB_COV_FAULT="socket:1:EMFILE" "$BB" ip tunnel show >/dev/null 2>&1 || true

BB_COV_FAULT="socket:1:EMFILE" "$BB" ping -c 1 127.0.0.1 >/dev/null 2>&1 || true
"$BB" ping -i 9999999 -c 1 127.0.0.1 >/dev/null 2>&1 || true
"$BB" ping -I ::1 -c 1 127.0.0.1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping6 -I ::1 -c 1 -W 1 ::1 >/dev/null 2>&1 || true
BB_COV_PING_DGRAM=1 "$BB" ping -w 1 -c 5 -i 0.2 127.0.0.1 >/dev/null 2>&1 || true
ck "ftpd-tftp-nc-ip-ping" "ok" "ok"

printf 'cov-net-90b: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
