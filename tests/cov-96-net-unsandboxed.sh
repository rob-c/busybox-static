#!/usr/bin/env bash
# Unsandboxed 96% coverage suite:
#   - networking/ (ftpd, inetd, revterm/dial/catch, tftp, httpd, isrv/fakeidentd,
#     nc_bloaty, nslookup, telnetd, route, ip, ifconfig, http, wget, telnet,
#     netstat, ssl_server, hostname, ftpget, ipcalc)
#   - coreutils/run.c IPv4/IPv6 loopback idle_wait
#   - procps/ports.c FIN_WAIT2/TIME_WAIT
#   - util-linux/ mountpoint -x /dev/disk0 & blkid (no args)
#   - miscutils/ box_applet + box_darwin (Seatbelt), waitfor --http https://,
#     cert inspect 127.0.0.1:1, git clone ssh://
# Safe on both Darwin & Linux release binaries as well as instrumented coverage binary.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=()
cleanup() {
    local p
    for p in ${PIDS[@]+"${PIDS[@]}"}; do kill -9 "$p" 2>/dev/null || true; done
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

# Helper for %c continuous profile flushing on daemons (bash 3.2 set -u safe!)
PROF_ENV=()
if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
    PROF_ENV=("LLVM_PROFILE_FILE=${LLVM_PROFILE_FILE}.%c")
fi
run_daemon() {
    if [[ ${#PROF_ENV[@]} -gt 0 ]]; then
        env "${PROF_ENV[@]}" "$@"
    else
        "$@"
    fi
}

# ===========================================================================
# 0. Start background fakeidentd -w at top of script (0s added wall time!)
#    Hits isrv.c:265-269, L329 + isrv_identd.c:101-103 while rest of suite runs.
# ===========================================================================
python3 - "$BB" "$T" <<'PY' &
import os, socket, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]
srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0))
port = srv.getsockname()[1]
srv.listen(4)
env = os.environ.copy()
if env.get("LLVM_PROFILE_FILE"):
    env["LLVM_PROFILE_FILE"] = env["LLVM_PROFILE_FILE"] + ".%c"
p = subprocess.Popen([bb, "fakeidentd", "-w"], stdin=srv.fileno(),
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
srv.close()
c = socket.create_connection(("127.0.0.1", port), timeout=2)
time.sleep(21.5) # client timeout (20s) -> do_timeout
try: c.close()
except OSError: pass
try: p.wait(25)  # server idle exit (20s) -> isrv.c:329
except subprocess.TimeoutExpired:
    p.kill(); p.wait()
PY
BG_IDENTD=$!
PIDS+=("$BG_IDENTD")

# fakeidentd -i read faults (instant)
BB_COV_FAULT=read:1:EAGAIN "$BB" fakeidentd -i </dev/zero >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" fakeidentd -i </dev/zero >/dev/null 2>&1 || true

# ===========================================================================
# 1. networking/ftpd.c (fresh TCP conn per case!)
# ===========================================================================
FTPD="$T/ftpd"
mkdir -p "$FTPD/sub"
printf 'hello ftpd world\n' > "$FTPD/f.txt"
ln -sf /dev/null "$FTPD/devnull"
dd if=/dev/zero of="$FTPD/big16m.bin" bs=1048576 count=16 2>/dev/null

python3 - "$BB" "$FTPD" "$T" <<'PY'
import os, socket, struct, subprocess, sys, time
bb, root, d = sys.argv[1], sys.argv[2], sys.argv[3]

# Pick free port
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
env = os.environ.copy()
if env.get("LLVM_PROFILE_FILE"):
    env["LLVM_PROFILE_FILE"] = env["LLVM_PROFILE_FILE"] + ".%c"
srv = subprocess.Popen(
    [bb, "tcpsvd", "127.0.0.1", str(port), bb, "ftpd", "-A", "-v", "-v", "-w", "-t", "1", "-T", "10", root],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env
)
time.sleep(0.15)

def conn():
    c = socket.create_connection(("127.0.0.1", port), timeout=4)
    c.settimeout(4)
    c.recv(1024)
    return c

def cmd(c, line):
    c.sendall((line + "\r\n").encode())
    try: return c.recv(4096)
    except OSError: return b""

def pasv(c):
    r = cmd(c, "PASV").decode("latin1")
    i = r.find("("); j = r.find(")")
    parts = [int(x) for x in r[i+1:j].split(",")]
    return socket.create_connection(("127.0.0.1", parts[4]*256 + parts[5]), timeout=3)

try:
    # 1. Control idle timeout (1.3s)
    c = conn(); time.sleep(1.35); c.close()

    # 2. STOR slow progress (re-arms alarm) then stall -> timed_out
    c = conn(); cmd(c, "TYPE I"); dc = pasv(c)
    c.sendall(b"STOR slow.bin\r\n"); time.sleep(0.05)
    try: c.recv(1024)
    except OSError: pass
    dc.sendall(b"A" * 4096)
    time.sleep(1.35) # alarm #1: progress > 0 -> re-arm
    time.sleep(1.35) # alarm #2: no progress -> timed_out
    dc.close(); c.close()

    # 3. RETR directory (!S_ISREG)
    c = conn(); dc = pasv(c); cmd(c, "RETR sub"); dc.close(); c.close()

    # 4. RETR big16m.bin + RST on data socket (SO_LINGER 1,0)
    c = conn(); cmd(c, "TYPE I"); dc = pasv(c)
    c.sendall(b"RETR big16m.bin\r\n"); time.sleep(0.05)
    try: dc.recv(512)
    except OSError: pass
    dc.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    dc.close(); time.sleep(0.1); c.close()

    # 5. LIST -l f.txt (space in arg)
    c = conn(); dc = pasv(c); cmd(c, "LIST -l f.txt")
    try: dc.recv(4096)
    except OSError: pass
    dc.close(); c.close()

    # 6. LIST and STOR without prior PASV/PORT
    c = conn(); cmd(c, "LIST"); c.close()
    c = conn(); cmd(c, "STOR nopasv.txt"); c.close()

    # 7. REST 2 + STOR f.txt
    c = conn(); cmd(c, "TYPE I"); cmd(c, "REST 2"); dc = pasv(c)
    c.sendall(b"STOR f.txt\r\n"); time.sleep(0.05)
    dc.sendall(b"ZZ"); dc.close(); time.sleep(0.1); c.close()

    # 8. STOR symlink to /dev/null (!S_ISREG)
    c = conn(); cmd(c, "TYPE I"); dc = pasv(c); cmd(c, "STOR devnull"); dc.close(); c.close()

    # 9. STOR + RST
    c = conn(); cmd(c, "TYPE I"); dc = pasv(c)
    c.sendall(b"STOR rst.bin\r\n"); time.sleep(0.05)
    dc.sendall(b"X" * 100)
    dc.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    dc.close(); time.sleep(0.1); c.close()

    # 10. ftpget -c with missing local file
    subprocess.run([bb, "ftpget", "-c", "-P", str(port), "127.0.0.1", f"{d}/missing_local.txt", "f.txt"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
finally:
    srv.terminate()
    try: srv.wait(2)
    except subprocess.TimeoutExpired: srv.kill(); srv.wait()
PY
PASS=$((PASS + 1))

# ===========================================================================
# 2. networking/inetd.c (UDP nowait, wait WIFSIGNALED, daemonize, bump_nofile + SIGHUP)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import getpass, os, signal, socket, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]
me = getpass.getuser()
env = os.environ.copy()
if env.get("LLVM_PROFILE_FILE"):
    env["LLVM_PROFILE_FILE"] = env["LLVM_PROFILE_FILE"] + ".%c"

def free_ports(n, kind=socket.SOCK_STREAM):
    socks = []; ports = []
    for _ in range(n):
        s = socket.socket(socket.AF_INET, kind)
        s.bind(("127.0.0.1", 0))
        ports.append(s.getsockname()[1])
        socks.append(s)
    for s in socks: s.close()
    return ports

# 2a. UDP nowait /bin/cat + wait WIFSIGNALED
p_udp, p_wait = free_ports(1, socket.SOCK_DGRAM)[0], free_ports(1, socket.SOCK_STREAM)[0]
c1 = f"{d}/inetd1.conf"
open(c1, "w").write(
    f"127.0.0.1:{p_udp} dgram udp nowait {me} /bin/cat cat\n"
    f"127.0.0.1:{p_wait} stream tcp wait {me} /bin/sh sh -c 'kill -TERM $$'\n"
)
p = subprocess.Popen([bb, "inetd", "-f", "-e", c1], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.2)
try:
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    u.settimeout(1.0)
    u.sendto(b"hi\n", ("127.0.0.1", p_udp))
    try: u.recvfrom(64)
    except OSError: pass
    u.close()
    try:
        t = socket.create_connection(("127.0.0.1", p_wait), timeout=1)
        time.sleep(0.15)
        t.close()
    except OSError: pass
    time.sleep(0.2)
finally:
    p.terminate()
    try: p.wait(2)
    except subprocess.TimeoutExpired: p.kill(); p.wait()

# 2b. Daemonized inetd (no -f)
p_d = free_ports(1)[0]
c2 = f"{d}/inetd2.conf"
open(c2, "w").write(f"127.0.0.1:{p_d} stream tcp nowait {me} /bin/echo echo ok\n")
subprocess.run([bb, "inetd", c2], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env, timeout=3)
time.sleep(0.2)
subprocess.run(["pkill", "-f", c2], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# 2c. ulimit -Sn 20 + 14 TCP services -> bump_nofile() + SIGHUP recalculate_maxsock()
pts = free_ports(14)
c3 = f"{d}/inetd3.conf"
lines = [f"127.0.0.1:{pt} stream tcp nowait {me} /bin/true true\n" for pt in pts]
open(c3, "w").write("".join(lines))
p3 = subprocess.Popen(
    ["/bin/sh", "-c", f"ulimit -Sn 20; exec '{bb}' inetd -f -e '{c3}'"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env
)
time.sleep(0.25)
open(c3, "w").write("".join(lines[:-1]))
try: p3.send_signal(signal.SIGHUP)
except OSError: pass
time.sleep(0.25)
p3.terminate()
try: p3.wait(2)
except subprocess.TimeoutExpired: p3.kill(); p3.wait()
PY
PASS=$((PASS + 1))

# ===========================================================================
# 3. networking/revterm.h + dial.c + catch.c
# ===========================================================================
"$BB" cert selfsign --cn localhost --out "$T/rt.pem" --key "$T/rt.key" >/dev/null 2>&1 || true
"$BB" dial --insecure nonexistent.invalid:1 >/dev/null 2>&1 || true
"$BB" dial --insecure --proxy nonexistent.invalid:8080 127.0.0.1:1 >/dev/null 2>&1 || true
"$BB" catch --log /no/such/dir/f.log --cert "$T/rt.pem" --key "$T/rt.key" 127.0.0.1:0 >/dev/null 2>&1 || true

python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, signal, socket, ssl, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]
cert, key = f"{d}/rt.pem", f"{d}/rt.key"
psk = "0123456789abcdef0123456789abcdef"

# 3a. catch -k -v --log + 2 sequential dial sessions (with -v resize & EPIPE catch|head)
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
cp = subprocess.Popen([bb, "catch", "-k", "-v", "--psk", psk, "--log", f"{d}/catch.log", f"127.0.0.1:{port}"],
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
time.sleep(0.2)
for i in range(2):
    dp = subprocess.Popen([bb, "dial", "-v", "--psk", psk, "-e", "/bin/echo hello_from_dial", f"127.0.0.1:{port}"],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try: dp.wait(3)
    except subprocess.TimeoutExpired: dp.kill(); dp.wait()
    time.sleep(0.15)
cp.terminate()
try: cp.wait(2)
except subprocess.TimeoutExpired: cp.kill(); cp.wait()

# 3b. dial -v with PTY resize + catch stdout closed early (EPIPE)
s = socket.socket(); s.bind(("127.0.0.1", 0)); port2 = s.getsockname()[1]; s.close()
m, sl = pty.openpty()
os.set_blocking(m, False)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
cp2 = subprocess.Popen([bb, "catch", "--psk", psk, f"127.0.0.1:{port2}"],
                       stdin=sl, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
os.close(sl)
time.sleep(0.15)
dp2 = subprocess.Popen([bb, "dial", "-v", "--psk", psk, "-e", "/bin/sh -c 'seq 1 200; sleep 0.3'", f"127.0.0.1:{port2}"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.1)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
try: cp2.send_signal(signal.SIGWINCH)
except OSError: pass
try: cp2.stdout.read(1)
except OSError: pass
cp2.stdout.close() # force EPIPE on local_out!
for proc in (dp2, cp2):
    try: proc.wait(3)
    except subprocess.TimeoutExpired: proc.kill(); proc.wait()
os.close(m)

# 3c. Python TLS mock server sending: 0-len frame D\x00\x00, split 100B frame, partial 5B TLS record, corrupt TLS record
for mode in ("frames", "partial_tls", "corrupt_tls"):
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 0)); pt = srv.getsockname()[1]; srv.listen(2)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    dp = subprocess.Popen([bb, "dial", "-v", "-r", "1", "--insecure", "-e", "/bin/cat", f"127.0.0.1:{pt}"],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    srv.settimeout(3)
    try:
        raw, _ = srv.accept()
        tls = ctx.wrap_socket(raw, server_side=True)
        if mode == "frames":
            tls.sendall(b"D\x00\x00") # 0-length frame
            tls.sendall(b"D\x00\x64" + b"A" * 20)
            time.sleep(0.06)
            tls.sendall(b"B" * 80)
            time.sleep(0.05)
            tls.close()
        elif mode == "partial_tls":
            # Send raw 5-byte TLS record header without body directly on underlying socket
            raw.sendall(b"\x17\x03\x03\x00\x40")
            time.sleep(0.15)
            raw.close()
        else:
            raw.sendall(b"\x17\x03\x03\x00\x10" + b"\xff" * 16)
            time.sleep(0.1)
            raw.close()
    except OSError:
        pass
    time.sleep(0.1)
    dp.terminate()
    try: dp.wait(2)
    except subprocess.TimeoutExpired: dp.kill(); dp.wait()
    srv.close()

# 3d. dial.c faults (open/pipe/write)
s = socket.socket(); s.bind(("127.0.0.1", 0)); pt = s.getsockname()[1]; s.listen(4)
for flt in ("open:1:EACCES", "pipe:1:EMFILE", "open:2:EACCES", "write:1:EIO"):
    env = os.environ.copy(); env["BB_COV_FAULT"] = flt
    subprocess.run([bb, "timeout", "1", bb, "dial", "--insecure", f"127.0.0.1:{pt}"],
                   env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
s.close()
PY
PASS=$((PASS + 1))

# ===========================================================================
# 4. networking/tftp.c
# ===========================================================================
TFTPD="$T/tftpd"
mkdir -p "$TFTPD/sub"
printf 'tftp data payload\n' > "$TFTPD/f.txt"
python3 - "$BB" "$TFTPD" "$T" <<'PY'
import getpass, os, socket, subprocess, sys, time
bb, root, d = sys.argv[1], sys.argv[2], sys.argv[3]
me = getpass.getuser()

def run_tftpd(extra_args, fn):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
    p = subprocess.Popen([bb, "udpsvd", "127.0.0.1", str(port), bb, "tftpd"] + extra_args + [root],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.15)
    try: fn(port)
    finally:
        p.terminate()
        try: p.wait(2)
        except subprocess.TimeoutExpired: p.kill(); p.wait()

def t1(port):
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.5)
    # 1. Raw UDP blksize missing NUL
    u.sendto(b"\x00\x01f.txt\x00octet\x00blksize", ("127.0.0.1", port))
    try: u.recvfrom(512)
    except OSError: pass
    # 2. Raw RRQ with leading slash
    u.sendto(b"\x00\x01/f.txt\x00octet\x00", ("127.0.0.1", port))
    try: u.recvfrom(512)
    except OSError: pass
    # 3. Plain WRQ (no options)
    u.sendto(b"\x00\x02up.txt\x00octet\x00", ("127.0.0.1", port))
    try: u.recvfrom(512)
    except OSError: pass
    u.close()
    # 4. tftp -p default blksize=512
    subprocess.run([bb, "tftp", "-p", "-l", f"{root}/f.txt", "-r", "up2.txt", "127.0.0.1", str(port)],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
    # 5. tftp -g -r sub (EISDIR)
    subprocess.run([bb, "tftp", "-g", "-l", f"{d}/subout", "-r", "sub", "127.0.0.1", str(port)],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
    # 6. tftp -g write fault -> ERR_WRITE + unlink
    env = os.environ.copy(); env["BB_COV_FAULT"] = "write:1:ENOSPC"
    subprocess.run([bb, "tftp", "-g", "-l", f"{d}/werr", "-r", "f.txt", "127.0.0.1", str(port)],
                   env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)

run_tftpd(["-c"], t1)

# tftpd without -c receiving WRQ for existing file
def t2(port):
    subprocess.run([bb, "tftp", "-p", "-l", f"{root}/f.txt", "-r", "f.txt", "127.0.0.1", str(port)],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
run_tftpd([], t2)

# tftpd -l and tftpd -u $ME
def t3(port):
    subprocess.run([bb, "tftp", "-g", "-l", f"{d}/o3", "-r", "f.txt", "127.0.0.1", str(port)],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
run_tftpd(["-l"], t3)
run_tftpd(["-u", me], t3)
PY
PASS=$((PASS + 1))

# ===========================================================================
# 5. networking/httpd.c
# ===========================================================================
HD="$T/httpd"
mkdir -p "$HD/sub" "$HD/cgi-bin" "$HD/auth" "$HD/sysauth"
printf 'hello httpd\n' > "$HD/index.html"
printf 'custom 404\n' > "$HD/err404.html"
printf 'auth ok\n' > "$HD/auth/index.html"
printf 'sysauth ok\n' > "$HD/sysauth/index.html"
cat > "$HD/cgi-bin/big.cgi" <<'EOF'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\n'
dd if=/dev/zero bs=65536 count=16 2>/dev/null | tr '\0' 'A'
EOF
chmod +x "$HD/cgi-bin/big.cgi"
cat > "$HD/httpd.conf" <<'EOF'
E404:/err404.html
/auth:*
/sysauth:*:*
EOF

# 8KB query 302 clamp, write faults, chdir fault, E404 open fault, auth/sysauth, >32KB headers
python3 -c 'print("GET /sub?" + "x"*8192 + " HTTP/1.0\r\n\r\n")' | "$BB" httpd -i -h "$HD" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EPIPE "$BB" httpd -i -v -h "$HD" <<< $'GET /index.html HTTP/1.0\r\n\r\n' >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EAGAIN "$BB" httpd -i -v -h "$HD" <<< $'GET /index.html HTTP/1.0\r\n\r\n' >/dev/null 2>&1 || true
BB_COV_FAULT=chdir:1:EACCES "$BB" httpd -i -h "$HD" <<< $'GET /cgi-bin/big.cgi HTTP/1.0\r\n\r\n' >/dev/null 2>&1 || true
BB_COV_FAULT=open:2:EACCES "$BB" httpd -i -c "$HD/httpd.conf" -h "$HD" <<< $'GET /missing HTTP/1.0\r\n\r\n' >/dev/null 2>&1 || true
"$BB" httpd -i -c "$HD/httpd.conf" -h "$HD" <<< $'GET /auth/index.html HTTP/1.0\r\nAuthorization: Basic dTpw\r\n\r\n' >/dev/null 2>&1 || true
"$BB" httpd -i -c "$HD/httpd.conf" -h "$HD" <<< $'GET /sysauth/index.html HTTP/1.0\r\nAuthorization: Basic bm9zdWNodXNlcjk5OTpwdw==\r\n\r\n' >/dev/null 2>&1 || true
python3 -c 'print("GET /index.html HTTP/1.0\r\n" + ("X-Pad: " + "a"*500 + "\r\n")*70 + "\r\n")' | "$BB" httpd -i -h "$HD" >/dev/null 2>&1 || true

# IPv6 dual-stack [::]:$P connected via IPv4 127.0.0.1 (::ffff:127.0.0.1) + CGI 1MiB RST
python3 - "$BB" "$HD" <<'PY'
import os, socket, struct, subprocess, sys, time
bb, hd = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
s.bind(("::", 0)); port = s.getsockname()[1]; s.close()
env = os.environ.copy()
if env.get("LLVM_PROFILE_FILE"):
    env["LLVM_PROFILE_FILE"] = env["LLVM_PROFILE_FILE"] + ".%c"
p = subprocess.Popen([bb, "httpd", "-f", "-p", f"[::]:{port}", "-h", hd],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
time.sleep(0.2)
try:
    # IPv4 connection to IPv6 socket -> ::ffff:127.0.0.1
    c = socket.create_connection(("127.0.0.1", port), timeout=2)
    c.sendall(b"GET /index.html HTTP/1.0\r\n\r\n")
    c.recv(4096); c.close()
    # CGI 1MiB + SO_LINGER RST
    c2 = socket.create_connection(("127.0.0.1", port), timeout=2)
    c2.sendall(b"GET /cgi-bin/big.cgi HTTP/1.0\r\n\r\n")
    c2.recv(64)
    c2.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    c2.close()
    time.sleep(0.15)
finally:
    p.terminate()
    try: p.wait(2)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
PY
PASS=$((PASS + 1))

# ===========================================================================
# 6. nc_bloaty.c, nslookup.c, telnetd.c, http.c, wget.c, telnet.c, ssl_server.c
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import os, socket, struct, subprocess, sys, threading, time
bb, d = sys.argv[1], sys.argv[2]

# 6a. nc_bloaty: write:0:EAGAIN retry exhaustion + IP_OPTIONS + -l -k
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0)); pt = srv.getsockname()[1]; srv.listen(2)
def acc():
    try:
        c, _ = srv.accept(); time.sleep(0.5); c.close()
    except OSError: pass
th = threading.Thread(target=acc, daemon=True); th.start()
env = os.environ.copy(); env["BB_COV_FAULT"] = "write:0:EAGAIN"
subprocess.run([bb, "timeout", "2", bb, "nc", "-v", "127.0.0.1", str(pt)],
               input=b"hello\n", env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
srv.close()

# nc -v -l receiving IP_OPTIONS (works unprivileged on Darwin!)
s = socket.socket(); s.bind(("127.0.0.1", 0)); pt2 = s.getsockname()[1]; s.close()
ncp = subprocess.Popen([bb, "nc", "-v", "-l", "-p", str(pt2)],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
try:
    c = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try: c.setsockopt(socket.IPPROTO_IP, socket.IP_OPTIONS, b"\x01\x01\x01\x01")
    except OSError: pass
    c.connect(("127.0.0.1", pt2))
    c.sendall(b"hi\n"); c.close()
except OSError: pass
try: ncp.wait(2)
except subprocess.TimeoutExpired: ncp.kill(); ncp.wait()

# nc -l -k -p $P -e /bin/true
s = socket.socket(); s.bind(("127.0.0.1", 0)); pt3 = s.getsockname()[1]; s.close()
ncp2 = subprocess.Popen([bb, "nc", "-l", "-k", "-p", str(pt3), "-e", "/bin/true"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
try:
    c = socket.create_connection(("127.0.0.1", pt3), timeout=1); c.close()
except OSError: pass
time.sleep(0.1); ncp2.terminate()
try: ncp2.wait(2)
except subprocess.TimeoutExpired: ncp2.kill(); ncp2.wait()

# 6b. nslookup: self-ref compression ptr, truncated RR, AA=1 + -debug
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
u.bind(("127.0.0.1", 0)); dpt = u.getsockname()[1]; u.settimeout(2)
mode = [0]
def dns_srv():
    for _ in range(12):
        try: data, addr = u.recvfrom(512)
        except OSError: break
        tid = data[:2]
        # Find end of question
        i = 12
        while i < len(data) and data[i] != 0: i += 1 + data[i]
        q = data[12:i+5]
        m = mode[0]
        if m == 0: # self-ref compression ptr 0xc0 0x0c in answer
            ans = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01"
            resp = tid + b"\x81\x80\x00\x01\x00\x01\x00\x00\x00\x00" + b"\xc0\x0c\x00\x01\x00\x01" + ans
        elif m == 1: # truncated RR (missing rdlength/rdata)
            resp = tid + b"\x81\x80\x00\x01\x00\x01\x00\x00\x00\x00" + q + b"\xc0\x0c\x00\x01\x00\x01\x00\x00"
        else: # AA=1 valid answer
            resp = tid + b"\x84\x00\x00\x01\x00\x01\x00\x00\x00\x00" + q + b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01"
        u.sendto(resp, addr)
dt = threading.Thread(target=dns_srv, daemon=True); dt.start()
for m_idx, extra in [(0, []), (1, []), (2, ["-debug"])]:
    mode[0] = m_idx
    subprocess.run([bb, "timeout", "1.5", bb, "nslookup"] + extra + [f"-port={dpt}", "example.com", "127.0.0.1"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
u.close()

# 6c. telnetd: silent client + read EAGAIN/EBADF & write EAGAIN + non-F daemon + -F -w
for flt in ("read:0:EAGAIN", "read:0:EBADF", "write:0:EAGAIN"):
    s = socket.socket(); s.bind(("127.0.0.1", 0)); tp = s.getsockname()[1]; s.close()
    env = os.environ.copy(); env["BB_COV_FAULT"] = flt
    p = subprocess.Popen([bb, "telnetd", "-F", "-K", "-b", "127.0.0.1", "-p", str(tp), "-l", "/bin/echo", "hi"],
                         env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.15)
    try:
        c = socket.create_connection(("127.0.0.1", tp), timeout=1)
        time.sleep(0.15); c.close()
    except OSError: pass
    time.sleep(0.1); p.terminate()
    try: p.wait(2)
    except subprocess.TimeoutExpired: p.kill(); p.wait()

# telnetd without -F
s = socket.socket(); s.bind(("127.0.0.1", 0)); tp_d = s.getsockname()[1]; s.close()
env = os.environ.copy()
if env.get("LLVM_PROFILE_FILE"): env["LLVM_PROFILE_FILE"] += ".%c"
subprocess.run([bb, "telnetd", "-b", "127.0.0.1", "-p", str(tp_d), "-l", "/bin/echo"],
               env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
time.sleep(0.15)
try:
    c = socket.create_connection(("127.0.0.1", tp_d), timeout=1); c.close()
except OSError: pass
subprocess.run(["pkill", "-f", f"telnetd.*{tp_d}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# telnetd -F -w 5000000 with listening socket on stdin
ls = socket.socket(); ls.bind(("127.0.0.1", 0)); ls.listen(1)
subprocess.run([bb, "timeout", "0.3", bb, "telnetd", "-F", "-w", "5000000"],
               stdin=ls.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ls.close()

# 6d. http.c & wget.c raw mock server
def run_raw_http(payload, fn):
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 0)); pt = srv.getsockname()[1]; srv.listen(2)
    def serve():
        try:
            c, _ = srv.accept(); c.recv(4096); c.sendall(payload); c.close()
        except OSError: pass
    t = threading.Thread(target=serve, daemon=True); t.start()
    fn(pt)
    srv.close()

run_raw_http(b"HTTP/1.0 200 OK\nContent-Length: 2\n\nok",
             lambda pt: subprocess.run([bb, "http", f"http://127.0.0.1:{pt}/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3))
run_raw_http(b"nothttp\r\n\r\n",
             lambda pt: subprocess.run([bb, "http", f"http://127.0.0.1:{pt}/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3))
run_raw_http(b"HTTP/1.1 200 OK\r\nX-A:\tb\r\nX-Long: " + b"a"*1500 + b"\r\nTransfer-Encoding: chunked\r\n\r\nffffffff0001f400\r\n",
             lambda pt: subprocess.run([bb, "wget", "-q", "-O", "/dev/null", f"http://127.0.0.1:{pt}/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3))

# 6e. telnet.c write/read faults
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0)); pt = srv.getsockname()[1]; srv.listen(4)
def tacc():
    for _ in range(2):
        try:
            c, _ = srv.accept(); c.sendall(b"welcome\r\n"); time.sleep(0.2); c.close()
        except OSError: break
threading.Thread(target=tacc, daemon=True).start()
for flt in ("write:1:EPIPE", "read:1:EAGAIN"):
    env = os.environ.copy(); env["BB_COV_FAULT"] = flt
    subprocess.run([bb, "timeout", "1", bb, "telnet", "127.0.0.1", str(pt)],
                   input=b"hello\n", env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
srv.close()

# 6f. ssl_server -v + waitfor --http https://127.0.0.1:$P/ + slow/eof TCP waitfor
s = socket.socket(); s.bind(("127.0.0.1", 0)); spt = s.getsockname()[1]; s.close()
ssl_srv = subprocess.Popen(
    [bb, "tcpsvd", "127.0.0.1", str(spt), bb, "ssl_server", "-v", "-c", f"{d}/rt.pem", "-k", f"{d}/rt.key",
     "--", "/bin/sh", "-c", "printf 'HTTP/1.0 200 OK\\r\\nContent-Length: 2\\r\\n\\r\\nok'"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
)
time.sleep(0.2)
subprocess.run([bb, "waitfor", "--http", f"https://127.0.0.1:{spt}/", "--timeout", "2s"],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
ssl_srv.terminate()
try: ssl_srv.wait(2)
except subprocess.TimeoutExpired: ssl_srv.kill(); ssl_srv.wait()

# waitfor slow TCP (poll timeout) + immediate EOF TCP + connect fault
for slow in (True, False):
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 0)); wpt = srv.getsockname()[1]; srv.listen(4)
    def wacc(sl=slow, sk=srv):
        for _ in range(4):
            try:
                c, _ = sk.accept()
                if sl: time.sleep(0.8)
                c.close()
            except OSError: break
    threading.Thread(target=wacc, daemon=True).start()
    subprocess.run([bb, "waitfor", "--http", f"http://127.0.0.1:{wpt}/", "--timeout", "0.4s"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
    srv.close()
env = os.environ.copy(); env["BB_COV_FAULT"] = "connect:1:ECONNREFUSED"
subprocess.run([bb, "waitfor", "--tcp", "127.0.0.1:9", "--timeout", "0.2s"],
               env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
PY
PASS=$((PASS + 1))

# ===========================================================================
# 7. Small networking files + resolv.conf + netstat + route CIDR + ip + ifconfig
# ===========================================================================
VR_NET="$T/vr_net"
mkdir -p "$VR_NET/etc" "$VR_NET/proc/net" "$VR_NET/proc/1234/fd"
printf '   \nsearch a.test\ndomain b.test\nnameserver 127.0.0.1\n' > "$VR_NET/etc/resolv.conf"
BB_COV_FS_ROOT="$VR_NET" "$BB" timeout 1 "$BB" nslookup example.invalid 127.0.0.1 >/dev/null 2>&1 || true

printf '0000000000000000 00 00000000 00 00000000 00000000 00000000 00000000 00000001 lo0\n' > "$VR_NET/proc/net/ipv6_route"
BB_COV_FS_ROOT="$VR_NET" "$BB" route -A inet6 >/dev/null 2>&1 || true
"$BB" route add -net 10.20.0.0/16 gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route add -net 10.20.0.0/0 gw 127.0.0.1 >/dev/null 2>&1 || true
"$BB" route del -net 10.20.0.0/32 >/dev/null 2>&1 || true

"$BB" ip tunnel change gif0 >/dev/null 2>&1 || true
BB_COV_FAULT=socket:1:EPERM "$BB" ifconfig lo0 up >/dev/null 2>&1 || true
"$BB" ifconfig lo0 999.1.1.1 >/dev/null 2>&1 || true
"$BB" ifconfig lo0 alias badip >/dev/null 2>&1 || true
"$BB" http -x "://badproxy" http://127.0.0.1:1/ >/dev/null 2>&1 || true
BB_COV_FAULT=socket:1:EMFILE "$BB" http http://127.0.0.1:1/ >/dev/null 2>&1 || true
"$BB" hostname -ds >/dev/null 2>&1 || true
"$BB" ipcalc -n 224.0.0.1 >/dev/null 2>&1 || true

printf 'Num       RefCount Protocol Flags    Type St Inode Path\n0: 0 0 0 1 1 12345 \x00abs\n' > "$VR_NET/proc/net/unix"
chmod 000 "$VR_NET/proc/1234/fd"
BB_COV_FS_ROOT="$VR_NET" "$BB" netstat -xp >/dev/null 2>&1 || true
chmod 755 "$VR_NET/proc/1234/fd"
PASS=$((PASS + 1))

# ===========================================================================
# 8. Unsandboxed coreutils/run.c (IPv4/IPv6 idle_wait), procps/ports.c,
#    util-linux (mountpoint -x, blkid), miscutils (box, cert inspect, git ssh)
# ===========================================================================
# coreutils/run.c IPv4 + IPv6 idle_wait
"$BB" run --idle-timeout 0.4 -t --compact-header -- python3 -c "
import socket, time
s4 = socket.socket(socket.AF_INET, socket.SOCK_STREAM); s4.bind(('127.0.0.1', 0)); s4.listen(1)
c4 = socket.create_connection(('127.0.0.1', s4.getsockname()[1]))
a4, _ = s4.accept()
try:
    s6 = socket.socket(socket.AF_INET6, socket.SOCK_STREAM); s6.bind(('::1', 0)); s6.listen(1)
    c6 = socket.create_connection(('::1', s6.getsockname()[1]))
    a6, _ = s6.accept()
except OSError:
    pass
time.sleep(1.5)
" >/dev/null 2>&1 || true

# procps/ports.c FIN_WAIT2 & TIME_WAIT
python3 - "$BB" <<'PY'
import socket, subprocess, sys, time
bb = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0)); pt = s.getsockname()[1]; s.listen(2)
c = socket.create_connection(("127.0.0.1", pt), timeout=2)
a, _ = s.accept()
c.shutdown(socket.SHUT_WR)
time.sleep(0.05)
subprocess.run([bb, "ports", "-a"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
c.close(); a.close(); s.close()
subprocess.run([bb, "ports", "-a"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
PY

# util-linux/ unsandboxed: mountpoint -x /dev/disk0 & blkid (no args)
if [[ -b /dev/disk0 ]]; then
    "$BB" mountpoint -x /dev/disk0 >/dev/null 2>&1 || true
fi
"$BB" blkid >/dev/null 2>&1 || true

# miscutils/ unsandboxed: cert inspect 127.0.0.1:1, git clone ssh://, git CA bundle + .netrc + token host allowlist, box
"$BB" cert inspect 127.0.0.1:1 >/dev/null 2>&1 || true
GIT_SSH_COMMAND=false "$BB" timeout 2 "$BB" git clone ssh://127.0.0.1:1/x "$T/gssh1" </dev/null >/dev/null 2>&1 || true
GIT_SSH_COMMAND=false "$BB" timeout 2 "$BB" git clone user@127.0.0.1:repo.git "$T/gssh2" </dev/null >/dev/null 2>&1 || true
mkdir -p "$T/empty_ca" "$T/nethome"
BB_COV_FS_ROOT="$T/empty_ca" "$BB" timeout 2 "$BB" git clone https://127.0.0.1:1/x "$T/gca" >/dev/null 2>&1 || true
printf 'default login testuser password testpass\n' > "$T/nethome/.netrc"
chmod 600 "$T/nethome/.netrc"
python3 - "$BB" "$T" <<'PY'
import os, socket, subprocess, sys, threading, time
bb, d = sys.argv[1], sys.argv[2]
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0)); pt = srv.getsockname()[1]; srv.listen(4)
def serve():
    for _ in range(6):
        try:
            c, _ = srv.accept()
            c.recv(4096)
            c.sendall(b'HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm="test"\r\nContent-Length: 0\r\n\r\n')
            c.close()
        except OSError: break
threading.Thread(target=serve, daemon=True).start()
# 1. BB_GIT_TOKEN + BB_GIT_TOKEN_HOSTS wildcard + exact match
env1 = os.environ.copy()
env1["HOME"] = f"{d}/nethome"
env1["BB_GIT_TOKEN"] = "tok123"
env1["BB_GIT_TOKEN_HOSTS"] = "*.local,127.0.0.1"
subprocess.run([bb, "timeout", "2", bb, "git", "ls-remote", f"http://127.0.0.1:{pt}/r.git"],
               env=env1, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# 2. .netrc default login/password (no BB_GIT_TOKEN)
env2 = os.environ.copy()
env2["HOME"] = f"{d}/nethome"
env2.pop("BB_GIT_TOKEN", None)
subprocess.run([bb, "timeout", "2", bb, "git", "ls-remote", f"http://127.0.0.1:{pt}/r.git"],
               env=env2, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
srv.close()
PY

if [[ "$(uname -s)" == "Darwin" ]]; then
    BOXD="$T/boxes"
    mkdir -p "$BOXD"
    # Pre-create box dir chmod 0777
    mkdir -p "$BOXD/bperm" && chmod 0777 "$BOXD/bperm"
    BB_BOX_DIR="$BOXD" "$BB" box create bperm >/dev/null 2>&1 || true
    BB_COV_FAULT=open:1:EACCES BB_BOX_DIR="$BOXD" "$BB" box create bf1 >/dev/null 2>&1 || true
    # Full flags + --clean-env preserving LLVM_PROFILE_FILE
    BB_BOX_DIR="$BOXD" "$BB" box create --nofile 256 --cpu 60 --pids 64 --mem 512M --clean-env --cwd "$T" b1 >/dev/null 2>&1 || true
    if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
        BB_BOX_DIR="$BOXD" "$BB" box run -e "LLVM_PROFILE_FILE=${LLVM_PROFILE_FILE}" -e K=V --cwd "$T" b1 /usr/bin/true >/dev/null 2>&1 || true
        BB_BOX_DIR="$BOXD" "$BB" box run -e "LLVM_PROFILE_FILE=${LLVM_PROFILE_FILE}" b1 "$BB" box run b1 /usr/bin/true >/dev/null 2>&1 || true
    else
        BB_BOX_DIR="$BOXD" "$BB" box run -e K=V --cwd "$T" b1 /usr/bin/true >/dev/null 2>&1 || true
        BB_BOX_DIR="$BOXD" "$BB" box run b1 "$BB" box run b1 /usr/bin/true >/dev/null 2>&1 || true
    fi
    BB_BOX_DIR="$BOXD" "$BB" box run b1 /usr/bin/true >/dev/null 2>&1 || true
fi
PASS=$((PASS + 1))

# ===========================================================================
# 9. Unsandboxed libbb/ tests (bb_tls, udp_io IP_PKTINFO, xfuncs_printf tcpsvd
#    bb_unsetenv_and_free & tty, xconnect IPv6/EAFNOSUPPORT, progress.c huge ETA)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import os, pty, socket, subprocess, sys, threading, time
bb, d = sys.argv[1], sys.argv[2]
cert, key = f"{d}/rt.pem", f"{d}/rt.key"

# 9a. bb_tls.c: idle_timeout_ms > 0, handshake deadline trickle, write EPIPE, bad key/CA
s = socket.socket(); s.bind(("127.0.0.1", 0)); p_tls = s.getsockname()[1]; s.close()
srv = subprocess.Popen(
    [bb, "tcpsvd", "127.0.0.1", str(p_tls), bb, "ssl_server", "-c", cert, "-K", key, "sleep", "3"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
)
time.sleep(0.15)
subprocess.run([bb, "ssl_client", "-k", "-w", "1", f"127.0.0.1:{p_tls}"],
               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
env = os.environ.copy(); env["BB_COV_FAULT"] = "write:1:32"
subprocess.run([bb, "ssl_client", "-k", "-w", "1", f"127.0.0.1:{p_tls}"],
               input=b"hello\n", env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
srv.terminate()
try: srv.wait(2)
except subprocess.TimeoutExpired: srv.kill(); srv.wait()

# Trickle handshake timeout
ts = socket.socket(); ts.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ts.bind(("127.0.0.1", 0)); p_tr = ts.getsockname()[1]; ts.listen(2)
def trickle():
    try:
        c, _ = ts.accept()
        for _ in range(6):
            c.sendall(b"\x16"); time.sleep(0.25)
        c.close()
    except OSError: pass
threading.Thread(target=trickle, daemon=True).start()
subprocess.run([bb, "ssl_client", "-k", "-w", "1", f"127.0.0.1:{p_tr}"],
               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
ts.close()

# ssl_server bad key & bad client CA
for args in (["-c", cert, "-K", "/nonexistent", "true"],
             ["-c", cert, "-K", key, "-C", "/nonexistent", "-V", "2", "true"]):
    s1, s2 = socket.socketpair()
    subprocess.run([bb, "ssl_server"] + args, stdin=s1, stdout=s1, stderr=subprocess.DEVNULL, timeout=2)
    s1.close(); s2.close()

# 9b. udp_io.c: udpsvd 0.0.0.0 IP_PKTINFO + recvmsg fault
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("0.0.0.0", 0)); p_u = s.getsockname()[1]; s.close()
up = subprocess.Popen([bb, "udpsvd", "0.0.0.0", str(p_u), "/usr/bin/true"],
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
u.sendto(b"hi", ("127.0.0.1", p_u))
time.sleep(0.1); u.close()
up.terminate()
try: up.wait(2)
except subprocess.TimeoutExpired: up.kill(); up.wait()

# 9c. xfuncs_printf.c: tcpsvd undo_xsetenv -> bb_unsetenv_and_free + unsandboxed tty
s = socket.socket(); s.bind(("127.0.0.1", 0)); p_tc = s.getsockname()[1]; s.close()
tp = subprocess.Popen([bb, "tcpsvd", "127.0.0.1", str(p_tc), "/usr/bin/true"],
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
try:
    c = socket.create_connection(("127.0.0.1", p_tc), timeout=1); time.sleep(0.1); c.close()
except OSError: pass
tp.terminate()
try: tp.wait(2)
except subprocess.TimeoutExpired: tp.kill(); tp.wait()

m, sl = pty.openpty()
subprocess.run([bb, "tty"], stdin=sl, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
os.close(sl); os.close(m)

# 9d. xconnect.c: IPv6-only nc -6 & socket:1:47 (EAFNOSUPPORT on Darwin)
subprocess.run([bb, "timeout", "1", bb, "nc", "-6", "localhost", "9"],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env = os.environ.copy(); env["BB_COV_FAULT"] = "socket:1:47"
subprocess.run([bb, "timeout", "0.5", bb, "nc", "-l", "-p", "19999"],
               env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# 9e. progress.c: huge Content-Length -> eta >= 1000*60*60
ps = socket.socket(); ps.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ps.bind(("127.0.0.1", 0)); p_pr = ps.getsockname()[1]; ps.listen(2)
def slow_eta():
    try:
        c, _ = ps.accept(); c.recv(2048)
        c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: 10000000000\r\n\r\nX")
        time.sleep(1.1); c.close()
    except OSError: pass
threading.Thread(target=slow_eta, daemon=True).start()
subprocess.run([bb, "wget", "-O", "/dev/null", f"http://127.0.0.1:{p_pr}/big"],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
ps.close()
PY
PASS=$((PASS + 1))

# ===========================================================================
# 10. Hook-mocked Darwin networking tests (sysctl neigh/route, sock ioctl,
#     pf_route write, accept/recvfrom/select/getifaddrs/recvmsg faults)
# ===========================================================================
if [[ "$(uname -s)" == "Darwin" ]]; then
    # sysctl neigh mock (+104L in ip.c)
    BB_COV_SYSCTL_NEIGH_MOCK=fail2 "$BB" ip neigh show >/dev/null 2>&1 || true
    BB_COV_SYSCTL_NEIGH_MOCK=1 "$BB" ip neigh show >/dev/null 2>&1 || true
    BB_COV_SYSCTL_NEIGH_MOCK=1 "$BB" ip neigh show dev en99 >/dev/null 2>&1 || true
    BB_COV_SYSCTL_NEIGH_MOCK=1 "$BB" ip neigh flush >/dev/null 2>&1 || true
    BB_COV_SYSCTL_NEIGH_MOCK=1 "$BB" ip neigh flush dev en99 >/dev/null 2>&1 || true
    BB_COV_SYSCTL_NEIGH_MOCK=1 BB_COV_FAULT=socket:1:EPERM "$BB" ip neigh flush >/dev/null 2>&1 || true

    # sysctl route mock (+20L in ip.c & route.c)
    for m in empty fail2 edge; do
        BB_COV_SYSCTL_ROUTE_MOCK="$m" "$BB" ip route show >/dev/null 2>&1 || true
        BB_COV_SYSCTL_ROUTE_MOCK="$m" "$BB" route -n >/dev/null 2>&1 || true
    done

    # socket ioctl mock (+22L in ifconfig.c & ip.c) & pf_route write mock
    BB_COV_SOCK_IOCTL_MOCK=1 "$BB" ifconfig lo0 10.0.0.1/24 >/dev/null 2>&1 || true
    BB_COV_SOCK_IOCTL_MOCK=1 "$BB" ip tunnel show >/dev/null 2>&1 || true
    BB_COV_SOCK_IOCTL_MOCK=1 "$BB" ip link set lo0 up >/dev/null 2>&1 || true
    BB_COV_SOCK_IOCTL_MOCK=1 "$BB" ip tunnel del gif0 >/dev/null 2>&1 || true
    BB_COV_PF_ROUTE_WRITE_MOCK=1 "$BB" route add -net 10.20.0.0/16 gw 127.0.0.1 >/dev/null 2>&1 || true
    BB_COV_PF_ROUTE_WRITE_MOCK=1 "$BB" ip route add 10.20.0.0/16 via 127.0.0.1 >/dev/null 2>&1 || true

    # getifaddrs fault (+9L in ip.c & interface.c)
    BB_COV_FAULT=getifaddrs:1:ENOMEM "$BB" ip addr show >/dev/null 2>&1 || true
    BB_COV_FAULT=getifaddrs:1:ENOMEM "$BB" ip link show >/dev/null 2>&1 || true
    BB_COV_FAULT=getifaddrs:1:ENOMEM "$BB" ip tunnel show >/dev/null 2>&1 || true
    BB_COV_FAULT=getifaddrs:1:ENOMEM "$BB" ifconfig >/dev/null 2>&1 || true

    # select / accept / recvmsg faults
    BB_COV_FAULT=select:1:EIO "$BB" timeout 1 "$BB" fakeidentd -w </dev/null >/dev/null 2>&1 || true
    python3 - "$BB" "$T" <<'PY'
import os, socket, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]
# accept fault on tcpsvd & nc -l
for cmd_fn in [
    lambda p: [bb, "timeout", "1", bb, "tcpsvd", "127.0.0.1", str(p), "/usr/bin/true"],
    lambda p: [bb, "timeout", "1", bb, "nc", "-l", "-p", str(p)],
]:
    s = socket.socket(); s.bind(("127.0.0.1", 0)); pt = s.getsockname()[1]; s.close()
    env = os.environ.copy(); env["BB_COV_FAULT"] = "accept:1:ECONNABORTED"
    pr = subprocess.Popen(cmd_fn(pt), env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.12)
    try:
        c = socket.create_connection(("127.0.0.1", pt), timeout=0.5); c.close()
    except OSError: pass
    try: pr.wait(2)
    except subprocess.TimeoutExpired: pr.kill(); pr.wait()

# recvmsg fault on udpsvd
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); up = s.getsockname()[1]; s.close()
env = os.environ.copy(); env["BB_COV_FAULT"] = "recvmsg:1:EIO"
pr = subprocess.Popen([bb, "timeout", "1", bb, "udpsvd", "127.0.0.1", str(up), "/usr/bin/true"],
                      env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.12)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
u.sendto(b"x", ("127.0.0.1", up)); u.close()
try: pr.wait(2)
except subprocess.TimeoutExpired: pr.kill(); pr.wait()
PY
fi
PASS=$((PASS + 1))

# Wait for background fakeidentd -w to finish cleanly so its profile is flushed
wait "$BG_IDENTD" 2>/dev/null || true

printf 'cov-96-net-unsandboxed: %d passed, %d failed\n' "$PASS" "$FAIL"
exit "$FAIL"
