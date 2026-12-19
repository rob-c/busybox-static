#!/usr/bin/env bash
# Fast targeted closeout to push networking/ past 93.0%+ using %c continuous profile sync for daemons.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# Daemons killed by SIGTERM need %c continuous mmap sync so their counters are never lost!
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

PORTS=($(python3 - <<'PY'
import socket
socks = []
for _ in range(16):
    s = socket.socket(); s.bind(("127.0.0.1", 0)); socks.append(s)
print(" ".join(str(s.getsockname()[1]) for s in socks))
for s in socks: s.close()
PY
))

run_daemon() {
    if [[ -n "$PROF_DAEMON" ]]; then
        LLVM_PROFILE_FILE="$PROF_DAEMON" "$@" >/dev/null 2>&1 &
    else
        "$@" >/dev/null 2>&1 &
    fi
}

# 1. telnetd.c (with %c sync!)
TDP="${PORTS[0]}"
run_daemon "$BB" telnetd -F -b 127.0.0.1 -p "$TDP" -l /bin/sh
TP=$!; PIDS+=($TP); sleep 0.25
python3 - "$TDP" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
# a) byte-by-byte IAC SB NAWS with IAC IAC (\xff\xff), buffer rotation (>TO_PTY_BUFSIZE-14), incomplete IAC + EOF
c = socket.create_connection(("127.0.0.1", port), 1.5); c.settimeout(0.2)
c.sendall(b"sleep 0.4\n"); time.sleep(0.05)
for b in b"\xff\xfa\x1f\x00\xff\xff\x00\x18\xff\xf0":
    c.sendall(bytes([b])); time.sleep(0.015)
c.sendall(b"A" * 4090 + b"\xff\xf1"); time.sleep(0.08)
c.sendall(b"\xff\xfb"); time.sleep(0.05)
c.shutdown(socket.SHUT_WR); time.sleep(0.15)
c.close()
# b) fast-exiting child + client write after pty slave closes
c2 = socket.create_connection(("127.0.0.1", port), 1.5); c2.settimeout(0.2)
c2.sendall(b"exit\n"); time.sleep(0.2)
try: c2.sendall(b"after_exit\n")
except Exception: pass
time.sleep(0.1)
c2.close()
PY
kill -TERM "$TP" 2>/dev/null || true; wait "$TP" 2>/dev/null || true

# 2. telnet.c (raw mode ^] l -> line mode ^C c -> raw mode ^] e + write error after peer close)
python3 - "$BB" "${PORTS[1]}" <<'PY'
import os, pty, select, socket, subprocess, sys, threading, time
bb, port = sys.argv[1], int(sys.argv[2])
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port)); srv.listen(4)
def srun():
    srv.settimeout(4)
    for i in range(2):
        try: c, _ = srv.accept(); c.settimeout(1)
        except Exception: break
        c.sendall(b"\xff\xfb\x01\xff\xfb\x03\xff\xfd\x27\xff\xfd\x1fhello\r\n")
        time.sleep(0.7 if i == 0 else 0.05)
        c.close()
    srv.close()
t = threading.Thread(target=srun, daemon=True); t.start()

m, s = pty.openpty()
os.set_blocking(m, False)
p = subprocess.Popen([bb, "telnet", "127.0.0.1", str(port)], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
def drain(fd, dt=0.06):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.015)
        if r:
            try: os.read(fd, 4096)
            except OSError: break
drain(m, 0.15)
# In rawmode escape is ^] (\x1d); in linemode escape is ^C (\x03)!
for seq in [b"\x1d", b"l", b"\x03", b"c", b"\x1d", b"x", b"\x1d", b"l", b"\x03", b"e"]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.06)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.terminate(); p.wait(timeout=1)
os.close(m)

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
except subprocess.TimeoutExpired: p2.terminate(); p2.wait(timeout=1)
os.close(m2)
t.join(timeout=2)
PY

# 3. ftpd.c (with -v -v and clean QUIT so child exits & flushes profraw!)
FTPD_DIR="$T/ftpdir"; mkdir -p "$FTPD_DIR/a\"b" "$FTPD_DIR/rodir" "$FTPD_DIR/sub"
printf 'ftpdata\n' > "$FTPD_DIR/f.txt"
chmod 555 "$FTPD_DIR/rodir"
FP="${PORTS[2]}"
run_daemon "$BB" tcpsvd 127.0.0.1 "$FP" "$BB" ftpd -v -v -w -t 1 "$FTPD_DIR"
FTPP=$!; PIDS+=($FTPP); sleep 0.25
python3 - "$FP" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
def cmd(s, line):
    s.sendall((line + "\r\n").encode()); time.sleep(0.05)
    try: return s.recv(4096)
    except Exception: return b""
s = socket.create_connection(("127.0.0.1", port), 1.5); s.settimeout(0.5); s.recv(4096)
for c in ['USER anonymous', 'PASS a@b', 'CWD a"b', 'PWD', 'CWD /no_such', 'CWD /', 'STRU F', 'MODE S',
          'PORT 127,0,0,1,300,1', 'PORT 127,0,0,1,0,1', 'RETR f.txt', 'PASV', 'RETR sub', 'PASV', 'STOR rodir/x', 'PASV', 'LIST', 'QUIT']:
    cmd(s, c)
time.sleep(0.1)
s.close()
PY
sleep 0.15
chmod 755 "$FTPD_DIR/rodir"
kill -TERM "$FTPP" 2>/dev/null || true; wait "$FTPP" 2>/dev/null || true

# 4. tcpudp.c (with %c sync!: -u uid:gid, host "0", -C 1:busy 2nd client, WIFSIGNALED, -c 1 -C 5:busy, fork fault)
SVP="${PORTS[3]}"
"$BB" tcpsvd -C bad 127.0.0.1 "$SVP" /bin/true >/dev/null 2>&1 || true
run_daemon "$BB" tcpsvd -u "$(id -u):$(id -g)" -v -C 1:busy -c 2 -h 0 "$SVP" /bin/sh -c 'sleep 0.4; kill -9 $$'
SVPID=$!; PIDS+=($SVPID); sleep 0.25
"$BB" nc -w 1 127.0.0.1 "$SVP" </dev/null >/dev/null 2>&1 & NC1=$!
sleep 0.1
"$BB" nc -w 1 127.0.0.1 "$SVP" </dev/null >/dev/null 2>&1 || true
wait "$NC1" 2>/dev/null || true
sleep 0.5
kill -TERM "$SVPID" 2>/dev/null || true; wait "$SVPID" 2>/dev/null || true

SVP2="${PORTS[4]}"
run_daemon "$BB" tcpsvd -v -c 1 -C 5:busy 127.0.0.1 "$SVP2" /bin/true
SVPID2=$!; PIDS+=($SVPID2); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "$SVP2" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SVPID2" 2>/dev/null || true; wait "$SVPID2" 2>/dev/null || true

SVP3="${PORTS[5]}"
BB_COV_FAULT=fork:1:EAGAIN run_daemon "$BB" tcpsvd -v 127.0.0.1 "$SVP3" /bin/true
SVPID3=$!; PIDS+=($SVPID3); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "$SVP3" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SVPID3" 2>/dev/null || true; wait "$SVPID3" 2>/dev/null || true

# 5. isrv.c + isrv_identd.c (with %c sync!: 2 concurrent clients, remove_peer movesize>0, idle timeout)
FIP="${PORTS[6]}"
run_daemon "$BB" fakeidentd -f -t 1 -b 127.0.0.1 -p "$FIP" nobody
FIPID=$!; PIDS+=($FIPID); sleep 0.25
python3 - "$FIP" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
c1 = socket.create_connection(("127.0.0.1", p), 1)
c2 = socket.create_connection(("127.0.0.1", p), 1)
c2.sendall(b"123")
time.sleep(0.1); c1.close()
time.sleep(1.3)
c2.close()
PY
kill -TERM "$FIPID" 2>/dev/null || true; wait "$FIPID" 2>/dev/null || true

# 6. inetd.c (with %c sync!: UDP nowait + WIFSIGNALED + SIGHUP reload)
ME="$(id -un)"
printf '127.0.0.1:%d dgram udp nowait %s /bin/cat cat\n' "${PORTS[7]}" "$ME" > "$T/in.conf"
printf '127.0.0.1:%d stream tcp nowait %s /bin/sh sh -c "kill -9 \\$\\$"\n' "${PORTS[8]}" "$ME" >> "$T/in.conf"
run_daemon "$BB" inetd -f "$T/in.conf"
INP=$!; PIDS+=($INP); sleep 0.25
python3 - "${PORTS[7]}" "${PORTS[8]}" <<'PY'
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
time.sleep(0.2)
PY
kill -HUP "$INP" 2>/dev/null || true; sleep 0.15
kill -TERM "$INP" 2>/dev/null || true; wait "$INP" 2>/dev/null || true

# 7. revterm.h (verbose -v, PTY SIGWINCH, 64KB burst -> bb_tls_pending + split frames)
P_RT="${PORTS[9]}"
python3 - "$BB" "$P_RT" "$PROF_DAEMON" <<'PY'
import fcntl, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, port, prof = sys.argv[1], sys.argv[2], sys.argv[3]
env = os.environ.copy()
if prof: env["LLVM_PROFILE_FILE"] = prof
m, s = pty.openpty()
os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
cp = subprocess.Popen([bb, "catch", "-v", "-p", port, "-k", "rtk", "-T"],
                      stdin=s, stdout=s, stderr=subprocess.DEVNULL, env=env, start_new_session=True, close_fds=True)
os.close(s)
time.sleep(0.25)
dp = subprocess.Popen([bb, "dial", "-v", "-T", "-k", "rtk", f"127.0.0.1:{port}",
                       "/bin/sh", "-c", "python3 -c 'print(\"A\"*65536)'; sleep 0.3; exit"],
                      stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.15)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
try: cp.send_signal(signal.SIGWINCH)
except OSError: pass
end = time.time() + 1.8
while time.time() < end:
    r, _, _ = select.select([m], [], [], 0.05)
    if r:
        try:
            if not os.read(m, 8192): break
        except OSError: break
    if cp.poll() is not None and dp.poll() is not None:
        break
for p in (dp, cp):
    try: p.wait(timeout=1.0)
    except subprocess.TimeoutExpired:
        p.terminate()
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
PY

# 8. route.c (+14L: CIDR /24 /0 /32, -host, invalid dest/gw, missing args)
"$BB" route add -net >/dev/null 2>&1 || true
"$BB" route add -net 10.0.0.0 gw >/dev/null 2>&1 || true
"$BB" route add -net bad_dest gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route add -net 10.0.0.0 gw bad_gw >/dev/null 2>&1 || true
"$BB" route add -host 10.0.0.1 gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route add 10.0.0.0/24 gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route add 10.0.0.0/0 gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route add 10.0.0.0/32 gw 127.0.0.1 >/dev/null 2>&1 || true

# 9. nc_bloaty.c (+16L: -v -v SIGINT stats, -v -v -w 1 net timeout, wrong peer port ignored, -i 1 findline no-NL, RST net read, connect timeout)
NCP1="${PORTS[10]}"
NCP2="${PORTS[11]}"
NCP3="${PORTS[12]}"
# a) wrong peer port ignored (-v -l -p PORT 127.0.0.1 12345)
run_daemon "$BB" nc -v -l -p "$NCP1" 127.0.0.1 12345
NP1=$!; PIDS+=($NP1); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "$NCP1" </dev/null >/dev/null 2>&1 || true
sleep 0.1
kill -INT "$NP1" 2>/dev/null || true; wait "$NP1" 2>/dev/null || true

# b) -v -v -w 1 net timeout + SIGINT stats + -i 1 findline no-newline + SO_LINGER RST net read
python3 - "$BB" "$NCP2" "$NCP3" <<'PY'
import os, signal, socket, struct, subprocess, sys, threading, time
bb, p2, p3 = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
# Server that accepts and holds open 1.5s (for -v -v -w 1 net timeout), then 2nd conn sends RST, then 3rd reads no-NL
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", p2)); srv.listen(8)
def run_srv():
    srv.settimeout(5)
    for mode in range(4):
        try: c, _ = srv.accept()
        except Exception: break
        if mode == 0:
            time.sleep(1.4); c.close()
        elif mode == 1:
            time.sleep(0.1)
            c.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            c.close()
        elif mode == 2:
            c.settimeout(0.5)
            try: c.recv(256)
            except Exception: pass
            c.close()
        else:
            time.sleep(0.5); c.close()
    srv.close()
t = threading.Thread(target=run_srv, daemon=True); t.start()

# mode 0: -v -v -w 1 net timeout
subprocess.run([bb, "nc", "-v", "-v", "-w", "1", "127.0.0.1", str(p2)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
# mode 1: SO_LINGER RST -> bb_simple_perror_msg("net read")
subprocess.run([bb, "nc", "-v", "127.0.0.1", str(p2)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
# mode 2: -i 1 findline no-newline
subprocess.run([bb, "nc", "-i", "1", "127.0.0.1", str(p2)], input=b"no_newline", stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
# mode 3: -v -v + SIGINT -> SENT_N_RECV_M + punt!
p = subprocess.Popen([bb, "nc", "-v", "-v", "127.0.0.1", str(p2)], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
p.send_signal(signal.SIGINT)
try: p.wait(timeout=2)
except subprocess.TimeoutExpired: p.kill(); p.wait()
t.join(timeout=2)
PY

# 10. httpd.c with %c daemon sync (+20L: multi auth rules, reverse proxy, CGI -vvv cd, truncated POST, SO_LINGER RST write error, IPv6 Host, >8KB header)
HD="$T/www"; mkdir -p "$HD/cgi-bin" "$HD/sub"
dd if=/dev/zero of="$HD/big1m.bin" bs=1024 count=1024 2>/dev/null
printf 'ok\n' > "$HD/index.html"
printf '#!/bin/sh\nprintf "Content-Type: text/plain\\r\\n\\r\\ncgiok\\n"\n' > "$HD/cgi-bin/index.cgi"
chmod +x "$HD/cgi-bin/index.cgi"
HP="${PORTS[13]}"
PP="${PORTS[14]}"
cat > "$T/httpd.conf" <<EOF
/:u1:p1
/sub:u2:p2
P:/px:127.0.0.1:$PP
EOF
run_daemon "$BB" httpd -f -v -v -v -p "127.0.0.1:$HP" -h "$HD" -c "$T/httpd.conf"
HPD=$!; PIDS+=($HPD); sleep 0.25
python3 - "$HP" "$PP" <<'PY'
import base64, socket, struct, sys, threading, time
hp, pp = int(sys.argv[1]), int(sys.argv[2])
# Tiny backend for P:/px reverse proxy
ps = socket.socket(); ps.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ps.bind(("127.0.0.1", pp)); ps.listen(2)
def prun():
    ps.settimeout(3)
    try:
        c, _ = ps.accept(); c.settimeout(1); c.recv(1024)
        c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\npx")
        c.close()
    except Exception: pass
    ps.close()
pt = threading.Thread(target=prun, daemon=True); pt.start()

auth = base64.b64encode(b"u1:p1").decode()
def req(data, rst=False):
    try:
        s = socket.create_connection(("127.0.0.1", hp), 1.5); s.settimeout(0.5)
        s.sendall(data)
        if rst:
            s.recv(512)
            s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            s.close(); return
        while s.recv(4096): pass
        s.close()
    except Exception: pass

req(f"GET /big1m.bin HTTP/1.0\r\nAuthorization: Basic {auth}\r\nHost: [::1]:8080\r\n\r\n".encode(), rst=True)
req(f"GET /px/test HTTP/1.0\r\nAuthorization: Basic {auth}\r\n\r\n".encode())
req(f"GET /cgi-bin/index.cgi HTTP/1.0\r\nAuthorization: Basic {auth}\r\n\r\n".encode())
req(f"POST /cgi-bin/index.cgi HTTP/1.0\r\nAuthorization: Basic {auth}\r\nContent-Length: 500\r\n\r\nshort".encode())
req(("GET /" + "a"*9000 + f" HTTP/1.0\r\nAuthorization: Basic {auth}\r\n\r\n").encode())
pt.join(timeout=2)
PY
sleep 0.15
kill -TERM "$HPD" 2>/dev/null || true; wait "$HPD" 2>/dev/null || true

# 11. ftpd.c slow RETR timeout_handler (+8L)
dd if=/dev/zero of="$FTPD_DIR/big2m.bin" bs=1024 count=2048 2>/dev/null
FP2="${PORTS[15]}"
run_daemon "$BB" tcpsvd 127.0.0.1 "$FP2" "$BB" ftpd -v -v -w -t 1 "$FTPD_DIR"
FTPP2=$!; PIDS+=($FTPP2); sleep 0.2
python3 - "$FP2" <<'PY'
import re, socket, sys, time
port = int(sys.argv[1])
s = socket.create_connection(("127.0.0.1", port), 1.5); s.settimeout(0.5); s.recv(4096)
s.sendall(b"USER anonymous\r\n"); time.sleep(0.05); s.recv(4096)
s.sendall(b"PASS a@b\r\n"); time.sleep(0.05); s.recv(4096)
s.sendall(b"PASV\r\n"); time.sleep(0.05); r = s.recv(4096).decode(errors="ignore")
m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', r)
if m:
    dp = int(m.group(5)) * 256 + int(m.group(6))
    d = socket.create_connection(("127.0.0.1", dp), 1.5)
    s.sendall(b"RETR big2m.bin\r\n")
    time.sleep(1.3) # let 1s alarm timeout_handler fire while local_file_fd is open!
    d.close()
s.close()
PY
kill -TERM "$FTPP2" 2>/dev/null || true; wait "$FTPP2" 2>/dev/null || true

# 12. ipcalc.c (+8L) + ifconfig.c (+13L, incl. darwin_ifr_mask via BB_COV_IOCTL_MOCK=1)
"$BB" ipcalc -n 10.0.0.1/24 255.255.255.0 >/dev/null 2>&1 || true
"$BB" ipcalc -n 10.0.0.1 bad_mask >/dev/null 2>&1 || true
"$BB" ipcalc -n 224.0.0.1 >/dev/null 2>&1 || true
"$BB" ifconfig lo0 bad_ip >/dev/null 2>&1 || true
"$BB" ifconfig lo0 netmask bad_ip >/dev/null 2>&1 || true
"$BB" ifconfig lo0 hw ether bad_mac >/dev/null 2>&1 || true
BB_COV_FAULT=socket:1:EPERM "$BB" ifconfig lo0 >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" ifconfig lo0 127.0.0.1/8 >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" ifconfig lo0 127.0.0.1/32 >/dev/null 2>&1 || true
BB_COV_FAULT=connect:1:ECONNREFUSED "$BB" pscan -c -p 1 -P 1 127.0.0.1 >/dev/null 2>&1 || true
"$BB" hostname -s >/dev/null 2>&1 || true

echo "cov-93-net-closeout: ok"
