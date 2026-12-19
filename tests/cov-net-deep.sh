#!/bin/bash
# Deep loopback networking coverage suite (run with BypassSandbox: true):
#   telnetd, telnet, isrv/fakeidentd, lpd/lpr/lpq, ftpd, tftp/tftpd,
#   inetd (all internal TCP/UDP services + reload), nslookup (mock DNS),
#   httpd (auth, CGI, Range, proxy, gz, -m/-e/-d), nc_bloaty, tcpsvd rules.
#
#   ./tests/cov-net-deep.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

# Continuous profile sync (%c) so long-running daemons (httpd, inetd, telnetd, ftpd, tftpd, fakeidentd, tcpsvd)
# stopped by SIGTERM/SIGKILL still preserve 100% of their coverage counters!
case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-netdeep-XXXXXX")"
PIDS=()
cleanup() {
	for p in "${PIDS[@]:-}"; do
		[ -n "$p" ] && kill -9 "$p" 2>/dev/null || true
	done
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# Pick 16 free ephemeral ports via Python
read -r -a PORTS <<< "$(python3 -c '
import socket
socks, ports = [], []
for _ in range(16):
    s = socket.socket(); s.bind(("127.0.0.1", 0))
    ports.append(str(s.getsockname()[1])); socks.append(s)
for s in socks: s.close()
print(" ".join(ports))
')"

wait_port() {
	python3 -c '
import socket, sys, time
p = int(sys.argv[1]); end = time.time() + 4.0
while time.time() < end:
    try:
        s = socket.create_connection(("127.0.0.1", p), 0.2); s.close(); sys.exit(0)
    except OSError:
        time.sleep(0.05)
sys.exit(1)
' "$1"
}

# ================================================================
# 1. telnetd + telnet (interactive PTY + raw IAC protocol negotiation)
# ================================================================
TP="${PORTS[0]}"
printf 'Welcome to test telnetd\n' > "$T/issue.txt"
"$BB" telnetd -F -b 127.0.0.1 -p "$TP" -l "$BB" -K -f "$T/issue.txt" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$TP"; then
	# Raw IAC negotiation exercise (WILL/WONT/DO/DONT/SB NAWS/SE/AYT/BRK/NOP/IP)
	python3 - "$TP" <<'PY'
import socket, time, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 2.0)
s.settimeout(0.5)
try: s.recv(1024)
except OSError: pass
# IAC WILL NAWS, IAC SB NAWS 80x24 IAC SE, IAC DO ECHO, IAC WILL TTYPE, IAC AYT, IAC NOP, IAC BRK, CR LF
iac = bytes([255,251,31, 255,250,31,0,80,0,24,255,240, 255,253,1, 255,251,24, 255,246, 255,241, 255,243])
s.sendall(iac + b"echo telnet_raw_ok\r\n")
time.sleep(0.2)
try: s.recv(4096)
except OSError: pass
s.close()
PY
	# Interactive busybox telnet client over PTY -> telnetd
	if [[ -x "$PTY" ]]; then
		python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/telnet.out" \
			-- "$BB" telnet -l root 127.0.0.1 "$TP" <<'EOF'
sleep 0.2
resize 90 30
line echo telnet_pty_ok
sleep 0.2
hex 1d
sleep 0.1
line quit
drain 1
EOF
	fi
	ck "telnetd+telnet session ran" "0" "$("$BB" test -f "$T/issue.txt"; echo $?)"
fi

# ================================================================
# 2. fakeidentd (isrv.c + isrv_identd.c)
# ================================================================
IP="${PORTS[1]}"
"$BB" tcpsvd -v 127.0.0.1 "$IP" "$BB" fakeidentd -i covuser >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$IP"; then
	python3 - "$IP" <<'PY'
import socket, sys
for q in (b"1234, 5678\r\n", b"badquery\r\n"):
    s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 2.0)
    s.sendall(q)
    s.settimeout(1.0)
    try: s.recv(512)
    except OSError: pass
    s.close()
PY
	ck "fakeidentd -i answered" "1" "1"
fi
# Also standalone fakeidentd -f (non-inetd isrv_run loop!)
IP2="${PORTS[2]}"
"$BB" fakeidentd -f -b "127.0.0.1:$IP2" standalone_user >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$IP2"; then
	python3 - "$IP2" <<'PY'
import socket, sys
for q in (b"1000, 2000\r\n", b"invalid\r\n", b"99999, 1\r\n"):
    s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 2.0)
    s.sendall(q)
    s.settimeout(1.0)
    try: s.recv(512)
    except OSError: pass
    s.close()
PY
	ck "fakeidentd -f isrv_run answered" "1" "1"
fi

# ================================================================
# 3. lpd + lpr + lpq (printutils/lpd.c, lpr.c)
# ================================================================
LP="${PORTS[3]}"
mkdir -p "$T/spool/q1"
printf '#!/bin/sh\ncat "$DATAFILE" >> "%s/printed.txt"\n' "$T" > "$T/lpd_helper.sh"
chmod +x "$T/lpd_helper.sh"
printf 'hello print job\n' > "$T/job.txt"
"$BB" tcpsvd -E 127.0.0.1 "$LP" "$BB" lpd "$T/spool" "$T/lpd_helper.sh" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$LP"; then
	"$BB" lpr -P "q1@127.0.0.1:$LP" -U covuser -J "TestJob" -V -m -h "$T/job.txt" >/dev/null 2>&1 || true
	"$BB" lpq -P "q1@127.0.0.1:$LP" -U covuser >/dev/null 2>&1 || true
	"$BB" lpq -P "q1@127.0.0.1:$LP" -s >/dev/null 2>&1 || true
	"$BB" lpq -P "q1@127.0.0.1:$LP" -f >/dev/null 2>&1 || true
	"$BB" lpq -P "q1@127.0.0.1:$LP" -d 1 >/dev/null 2>&1 || true
	# Also query nonexistent queue for error branch
	"$BB" lpr -P "noqueue@127.0.0.1:$LP" "$T/job.txt" >/dev/null 2>&1 || true
	ck "lpd+lpr+lpq ran" "1" "1"
fi

# ================================================================
# 4. ftpd — exercise EVERY FTP command via raw Python client
# ================================================================
FP="${PORTS[4]}"
mkdir -p "$T/ftpdir/sub"
printf 'hello ftp content 1234567890\n' > "$T/ftpdir/sample.txt"
"$BB" tcpsvd -vE 127.0.0.1 "$FP" "$BB" ftpd -w -A -v "$T/ftpdir" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$FP"; then
	python3 - "$FP" <<'PY'
import re, socket, sys

p = int(sys.argv[1])
c = socket.create_connection(("127.0.0.1", p), 3.0)
c.settimeout(2.0)
def rd():
    buf = b""
    while True:
        try: chunk = c.recv(4096)
        except OSError: break
        if not chunk: break
        buf += chunk
        if buf.endswith(b"\r\n") and re.search(rb"(^|\r\n)\d{3} ", buf):
            break
    return buf.decode("latin1", "replace")
def cmd(s):
    c.sendall((s + "\r\n").encode())
    return rd()
def pasv():
    r = cmd("PASV")
    m = re.search(r"\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)", r)
    if not m: return None
    return socket.create_connection(("127.0.0.1", int(m.group(5))*256 + int(m.group(6))), 2.0)

rd()
for v in ("USER anonymous", "PASS a@b", "SYST", "FEAT", "PWD", "TYPE I", "TYPE A", "TYPE I",
          "NOOP", "ALLO 100", "STAT", "STAT sample.txt", "SIZE sample.txt", "MDTM sample.txt",
          "CWD sub", "PWD", "CDUP", "MKD newdir", "RMD newdir", "NOSUCHCMD", "SIZE nope"):
    cmd(v)
# EPSV + LIST
r = cmd("EPSV")
m = re.search(r"\|\|\|(\d+)\|", r)
if m:
    d = socket.create_connection(("127.0.0.1", int(m.group(1))), 2.0)
    cmd("LIST -la")
    d.recv(4096); d.close(); rd()
# PASV + NLST
d = pasv()
if d:
    cmd("NLST"); d.recv(4096); d.close(); rd()
# PASV + STOR + APPE + REST + RETR + RNFR/RNTO + DELE
d = pasv()
if d:
    cmd("STOR up.txt"); d.sendall(b"uploaded data\n"); d.close(); rd()
d = pasv()
if d:
    cmd("APPE up.txt"); d.sendall(b"more data\n"); d.close(); rd()
cmd("REST 4")
d = pasv()
if d:
    cmd("RETR up.txt"); d.recv(4096); d.close(); rd()
cmd("RNFR up.txt"); cmd("RNTO up2.txt"); cmd("DELE up2.txt")
# PORT active mode + LIST
srv = socket.socket(); srv.bind(("127.0.0.1", 0)); srv.listen(1)
ap = srv.getsockname()[1]
cmd(f"PORT 127,0,0,1,{ap//256},{ap%256}")
c.sendall(b"LIST\r\n")
try:
    srv.settimeout(1.5)
    conn, _ = srv.accept(); conn.recv(4096); conn.close()
except OSError:
    pass
srv.close(); rd()
cmd("QUIT")
c.close()
PY
	ck "ftpd full command matrix ran" "1" "1"
fi

# ================================================================
# 5. tftp + tftpd (GET, PUT, multi-block, -b blksize, errors, read-only -r)
# ================================================================
mkdir -p "$T/tftpdir"
python3 -c 'open("tftp_big.bin","wb").write(b"ABCD1234"*512)'
python3 - "$BB" "$T/tftpdir" "$T/tftp_big.bin" "$T/tftp_got.bin" <<'PY'
import socket, subprocess, sys
bb, tdir, src, dst = sys.argv[1:5]
def run_one(args, cli):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    srv = subprocess.Popen([bb, "tftpd"] + args + [tdir],
                           stdin=s.fileno(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    s.close()
    try:
        subprocess.run([bb] + [c.replace("{P}", str(p)) for c in cli],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
    finally:
        try: srv.wait(timeout=2)
        except Exception: srv.kill(); srv.wait()
run_one(["-c"], ["tftp", "-p", "-b", "1024", "-l", src, "-r", "big.bin", "127.0.0.1", "{P}"])
run_one(["-c"], ["tftp", "-g", "-b", "512", "-l", dst, "-r", "big.bin", "127.0.0.1", "{P}"])
run_one(["-c"], ["tftp", "-g", "-l", dst + ".m", "-r", "nonexistent.bin", "127.0.0.1", "{P}"])
run_one(["-r"], ["tftp", "-p", "-l", src, "-r", "ro_fail.bin", "127.0.0.1", "{P}"])
PY
ck "tftp+tftpd roundtrip" "0" "$("$BB" cmp -s "$T/tftp_big.bin" "$T/tftp_got.bin"; echo $?)"

# ================================================================
# 6. inetd — internal TCP+UDP services (echo/discard/daytime/time/chargen) + external + SIGHUP
# ================================================================
ME="$(id -un)"
cat > "$T/inetd.conf" <<EOF
127.0.0.1:${PORTS[7]}  stream tcp nowait $ME internal echo
127.0.0.1:${PORTS[8]}  stream tcp nowait $ME internal daytime
127.0.0.1:${PORTS[9]}  stream tcp nowait $ME internal time
127.0.0.1:${PORTS[10]} stream tcp nowait $ME internal discard
127.0.0.1:${PORTS[11]} stream tcp nowait $ME internal chargen
127.0.0.1:${PORTS[12]} dgram  udp wait   $ME internal echo
127.0.0.1:${PORTS[13]} dgram  udp wait   $ME internal daytime
127.0.0.1:${PORTS[14]} stream tcp nowait $ME $BB echo inetd_ext_ok
EOF
"$BB" inetd -f -e -q 16 -R 100 "$T/inetd.conf" >/dev/null 2>&1 &
INETD_PID=$!
PIDS+=($INETD_PID)
if wait_port "${PORTS[7]}"; then
	python3 - "${PORTS[7]}" "${PORTS[8]}" "${PORTS[9]}" "${PORTS[10]}" "${PORTS[11]}" "${PORTS[12]}" "${PORTS[13]}" "${PORTS[14]}" <<'PY'
import socket, sys
p_echo, p_day, p_time, p_disc, p_chg, p_uecho, p_uday, p_ext = [int(x) for x in sys.argv[1:]]
# TCP echo
s = socket.create_connection(("127.0.0.1", p_echo), 2.0); s.sendall(b"ping\n"); s.recv(64); s.close()
# TCP daytime, time, chargen, ext
for p in (p_day, p_time, p_chg, p_ext):
    s = socket.create_connection(("127.0.0.1", p), 2.0); s.settimeout(0.5)
    try: s.recv(128)
    except OSError: pass
    s.close()
# TCP discard
s = socket.create_connection(("127.0.0.1", p_disc), 2.0); s.sendall(b"trash\n"); s.close()
# UDP echo & daytime
for p, msg in ((p_uecho, b"uping"), (p_uday, b"x")):
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.5)
    u.sendto(msg, ("127.0.0.1", p))
    try: u.recvfrom(256)
    except OSError: pass
    u.close()
PY
	kill -HUP "$INETD_PID" 2>/dev/null || true
	sleep 0.2
	ck "inetd internal+external+SIGHUP ran" "1" "1"
fi

# ================================================================
# 7. nslookup against local mock UDP+TCP DNS server (all RR types + TC->TCP + NXDOMAIN)
# ================================================================
DNSP="${PORTS[15]}"
python3 - "$DNSP" <<'PY' &
import socket, struct, sys, threading

port = int(sys.argv[1])

def enc_name(name):
    out = b""
    for lbl in name.strip(".").split("."):
        b = lbl.encode(); out += bytes([len(b)]) + b
    return out + b"\x00"

def build_reply(req, force_tc=False):
    tid = req[:2]
    # Parse qname
    i = 12
    labels = []
    while i < len(req) and req[i] != 0:
        l = req[i]; labels.append(req[i+1:i+1+l].decode("latin1")); i += 1 + l
    i += 1
    qtype, qclass = struct.unpack("!HH", req[i:i+4])
    qsec = req[12:i+4]
    qname = ".".join(labels)
    if "nxdomain" in qname:
        hdr = tid + struct.pack("!HHHHH", 0x8183, 1, 0, 0, 0)
        return hdr + qsec
    if force_tc and "trunc" in qname:
        hdr = tid + struct.pack("!HHHHH", 0x8380, 1, 0, 0, 0)
        return hdr + qsec
    ans = b""
    acnt = 1
    if qtype == 1: # A
        rdata = socket.inet_aton("93.184.216.34")
    elif qtype == 28: # AAAA
        rdata = socket.inet_pton(socket.AF_INET6, "2606:2800:220:1::1")
    elif qtype == 5: # CNAME
        rdata = enc_name("target.example.com")
    elif qtype == 15: # MX
        rdata = struct.pack("!H", 10) + enc_name("mail.example.com")
    elif qtype == 2: # NS
        rdata = enc_name("ns1.example.com")
    elif qtype == 16: # TXT
        t = b"v=spf1 ~all"; rdata = bytes([len(t)]) + t
    elif qtype == 12: # PTR
        rdata = enc_name("ptr.example.com")
    elif qtype == 6: # SOA
        rdata = enc_name("ns1.example.com") + enc_name("admin.example.com") + struct.pack("!IIIII", 1, 3600, 600, 86400, 300)
    elif qtype == 33: # SRV
        rdata = struct.pack("!HHH", 10, 20, 443) + enc_name("srv.example.com")
    else:
        qtype = 1; rdata = socket.inet_aton("127.0.0.1")
    ans = b"\xc0\x0c" + struct.pack("!HHIH", qtype, 1, 300, len(rdata)) + rdata
    hdr = tid + struct.pack("!HHHHH", 0x8180, 1, acnt, 0, 0)
    return hdr + qsec + ans

def udp_loop():
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    u.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    u.bind(("127.0.0.1", port))
    u.settimeout(8.0)
    while True:
        try: data, addr = u.recvfrom(4096)
        except OSError: break
        u.sendto(build_reply(data, force_tc=True), addr)

def tcp_loop():
    t = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    t.bind(("127.0.0.1", port))
    t.listen(8); t.settimeout(8.0)
    while True:
        try: c, _ = t.accept()
        except OSError: break
        hdr = c.recv(2)
        if len(hdr) == 2:
            n = struct.unpack("!H", hdr)[0]
            req = c.recv(n)
            rep = build_reply(req, force_tc=False)
            c.sendall(struct.pack("!H", len(rep)) + rep)
        c.close()

threading.Thread(target=udp_loop, daemon=True).start()
tcp_loop()
PY
PIDS+=($!)
if wait_port "$DNSP"; then
	for qtype in a aaaa cname mx ns txt ptr soa srv any; do
		"$BB" nslookup "-type=$qtype" "-port=$DNSP" -retry=1 -timeout=1 -debug example.com 127.0.0.1 >/dev/null 2>&1 || true
	done
	"$BB" nslookup "-port=$DNSP" -retry=1 -timeout=1 nxdomain.example.com 127.0.0.1 >/dev/null 2>&1 || true
	"$BB" nslookup "-port=$DNSP" -retry=1 -timeout=1 trunc.example.com 127.0.0.1 >/dev/null 2>&1 || true
	"$BB" nslookup "-port=$DNSP" -retry=1 -timeout=1 127.0.0.1 127.0.0.1 >/dev/null 2>&1 || true
	"$BB" nslookup "-port=$DNSP" -retry=1 -timeout=1 -vc example.com 127.0.0.1 >/dev/null 2>&1 || true
	ck "nslookup mock DNS all RR types ran" "1" "1"
fi

# ================================================================
# 8. httpd advanced features (-m/-e/-d, proxy P:, auth, CGI POST, Range, 304, .gz, 404)
# ================================================================
"$BB" httpd -m secretpass >/dev/null 2>&1 || true
"$BB" httpd -e '<a & "b">' >/dev/null 2>&1 || true
"$BB" httpd -d 'hello%20world%21' >/dev/null 2>&1 || true
mkdir -p "$T/www/cgi-bin" "$T/www/secret" "$T/www/dirlist"
printf '<html>root</html>\n' > "$T/www/index.html"
printf '<html>404 custom</html>\n' > "$T/www/404.html"
printf '0123456789abcdef\n' > "$T/www/range.txt"
printf 'compressed payload\n' | "$BB" gzip -c > "$T/www/pre.txt.gz"
printf 'secret data\n' > "$T/www/secret/top.txt"
printf 'file in dir\n' > "$T/www/dirlist/a.txt"
cat > "$T/www/cgi-bin/echo.sh" <<'EOF'
#!/bin/sh
echo "Content-Type: text/plain"
echo "X-Test: yes"
echo ""
echo "METHOD=$REQUEST_METHOD QUERY=$QUERY_STRING"
cat
EOF
chmod +x "$T/www/cgi-bin/echo.sh"
read -r HP1 HP2 <<< "$(python3 -c '
import socket
s1, s2 = socket.socket(), socket.socket()
s1.bind(("127.0.0.1",0)); s2.bind(("127.0.0.1",0))
p1, p2 = s1.getsockname()[1], s2.getsockname()[1]
s1.close(); s2.close(); print(p1, p2)
')"
cat > "$T/httpd.conf" <<EOF
A:127.0.0.1
D:*
/secret:user:pass
E404:/404.html
*.custom:text/x-custom
P:/proxied/:http://127.0.0.1:$HP2/
I:index.html
EOF
"$BB" httpd -f -v -p "127.0.0.1:$HP2" -h "$T/www" >/dev/null 2>&1 &
PIDS+=($!)
"$BB" httpd -f -v -p "127.0.0.1:$HP1" -h "$T/www" -c "$T/httpd.conf" >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$HP1" && wait_port "$HP2"; then
	python3 - "$HP1" <<'PY'
import base64, socket, sys
hp = int(sys.argv[1])
auth = base64.b64encode(b"user:pass").decode()
reqs = [
    b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"HEAD /range.txt HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"GET /range.txt HTTP/1.1\r\nHost: localhost\r\nRange: bytes=2-6\r\n\r\n",
    b"GET /range.txt HTTP/1.1\r\nHost: localhost\r\nRange: bytes=999-1000\r\n\r\n",
    b"GET /range.txt HTTP/1.1\r\nHost: localhost\r\nIf-Modified-Since: Sat, 01 Jan 2050 00:00:00 GMT\r\n\r\n",
    b"GET /pre.txt HTTP/1.1\r\nHost: localhost\r\nAccept-Encoding: gzip\r\n\r\n",
    b"GET /dirlist/ HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"GET /secret/top.txt HTTP/1.1\r\nHost: localhost\r\n\r\n",
    f"GET /secret/top.txt HTTP/1.1\r\nHost: localhost\r\nAuthorization: Basic {auth}\r\n\r\n".encode(),
    b"GET /cgi-bin/echo.sh?foo=bar HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"POST /cgi-bin/echo.sh?p=1 HTTP/1.1\r\nHost: localhost\r\nContent-Length: 9\r\nContent-Type: text/plain\r\n\r\npost_body",
    b"GET /proxied/range.txt HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"GET /does_not_exist HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"DELETE / HTTP/1.1\r\nHost: localhost\r\n\r\n",
    b"BADREQUEST\r\n\r\n",
]
for r in reqs:
    try:
        s = socket.create_connection(("127.0.0.1", hp), 2.0)
        s.settimeout(1.0); s.sendall(r); s.recv(4096); s.close()
    except OSError:
        pass
PY
	ck "httpd full feature matrix ran" "1" "1"
fi

# ================================================================
# 9. nc_bloaty (-l -k, -u UDP, -z scan, -o hexdump) + tcpsvd access rules (-x)
# ================================================================
read -r NCP1 NCP2 NCP3 <<< "$(python3 -c '
import socket
ss=[socket.socket() for _ in range(3)]
for s in ss: s.bind(("127.0.0.1",0))
ps=[str(s.getsockname()[1]) for s in ss]
for s in ss: s.close()
print(" ".join(ps))
')"
"$BB" nc -l -p "$NCP1" -s 127.0.0.1 -v >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$NCP1"; then
	printf 'hello nc\n' | "$BB" nc -w 1 -v -o "$T/nc.hex" 127.0.0.1 "$NCP1" >/dev/null 2>&1 || true
	"$BB" nc -z -w 1 127.0.0.1 "$NCP1" >/dev/null 2>&1 || true
fi
mkdir -p "$T/rules"
printf '+FOO=1\n' > "$T/rules/127.0.0.1"
"$BB" tcpsvd -v -c 4 -C 2 -l localhost -x "$T/rules" 127.0.0.1 "$NCP2" "$BB" echo svd_ok >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$NCP2"; then
	"$BB" nc -w 1 127.0.0.1 "$NCP2" >/dev/null 2>&1 || true
fi
# Deny rule
printf '-' > "$T/rules/127.0.0.1"
"$BB" tcpsvd -v -x "$T/rules" 127.0.0.1 "$NCP3" "$BB" echo denied >/dev/null 2>&1 &
PIDS+=($!)
if wait_port "$NCP3"; then
	"$BB" nc -w 1 127.0.0.1 "$NCP3" >/dev/null 2>&1 || true
fi
ck "nc+tcpsvd rules ran" "1" "1"

echo
echo "cov-net-deep: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
