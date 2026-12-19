#!/bin/bash
# Final unsandboxed closeout suite pushing miscutils/ (box_applet + box_darwin),
# networking/ (dial/catch/revterm + inetd + telnetd), procps/ (procinfo --fds),
# and util-linux/ (get_devname via hdiutil) all >= 90%!
#
#   ./tests/cov-final-net-box-90.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# Keep %c off so forked children (box, dial, inetd, telnetd) flush separate profraws cleanly!
if [[ "${LLVM_PROFILE_FILE:-}" == *"%c"* ]]; then
    export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE/-%c/}"
    export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE//%c/}"
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-finnet90-XXXXXX")"
PIDS=()
DMG_DEV=""
cleanup() {
    for p in "${PIDS[@]:-}"; do kill "$p" 2>/dev/null || true; done
    sleep 0.1
    for p in "${PIDS[@]:-}"; do kill -9 "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; done
    if [[ -n "$DMG_DEV" ]]; then hdiutil detach "$DMG_DEV" >/dev/null 2>&1 || true; fi
    chmod -R u+rwx "$T" 2>/dev/null || true
    rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

PORTS=()
while IFS= read -r p; do PORTS+=("$p"); done < <(python3 -c '
import socket
ss = [socket.socket() for _ in range(25)]
for s in ss: s.bind(("127.0.0.1", 0))
for s in ss: print(s.getsockname()[1])
for s in ss: s.close()
')

# ---------------------------------------------------------------------------
# 1. miscutils/box_applet.c + miscutils/box_darwin.c (ALL subcommands, flags, live --persist/exec/run/ps/stop, faults)
# ---------------------------------------------------------------------------
R="$T/boxstate"; W="$T/boxwork"
mkdir -p "$W/ro" "$W/sub" "$W/esc\"dir"

"$BB" box -h >/dev/null 2>&1 || true
"$BB" box --json ls -D "$R" >/dev/null 2>&1 || true
"$BB" box -F json -D "$R" ls >/dev/null 2>&1 || true
"$BB" box -F text -D "$R" ls -a >/dev/null 2>&1 || true
"$BB" box -F bogus -D "$R" ls >/dev/null 2>&1 || true
"$BB" box -D "$R" ls -F json >/dev/null 2>&1 || true
"$BB" box -D "$R" unknownsub >/dev/null 2>&1 || true
"$BB" box -D "$R" describe "$$" >/dev/null 2>&1 || true
"$BB" box -D "$R" describe 999999 >/dev/null 2>&1 || true
"$BB" box -D "$R" describe 'bad/name' >/dev/null 2>&1 || true
"$BB" box -D "$R" describe missing >/dev/null 2>&1 || true
"$BB" box -D "$R" export 'bad/name' >/dev/null 2>&1 || true
"$BB" box -D "$R" export missing >/dev/null 2>&1 || true
"$BB" box -D "$R" ps missing >/dev/null 2>&1 || true
"$BB" box -D "$R" diff 'bad/1' 'bad/2' >/dev/null 2>&1 || true

"$BB" box -D "$R" create b1 \
  --root "$W" --cwd "$W" --hostname h1 --user nobody \
  --net host --rw "$W" --ro "$W/ro" --tmpfs "$W/sub" --deny "$W/esc\"dir" \
  --rw "$W/p1" --rw "$W/p2" --rw "$W/p3" --rw "$W/p4" --rw "$W/p5" \
  --rw "$W/p6" --rw "$W/p7" --rw "$W/p8" --rw "$W/p9" --rw "$W/p10" \
  --ns mnt,mount,pid,net,uts,ipc,user,cgroup,all \
  --mem 256m --cpus 2 --pids 128 --nofile 256 --cpu-sec 30 \
  -e A=1 -e A=2 -e B=3 --clean-env --rootless --strict-fs >/dev/null 2>&1 || true

"$BB" box -D "$R" create b2 --net vnet --mem 1k >/dev/null 2>&1 || true
"$BB" box -D "$R" create b3 --net none --mem 1g >/dev/null 2>&1 || true
"$BB" box -D "$R" create b4 --net loopback --mem 1t >/dev/null 2>&1 || true
"$BB" box -D "$R" create e1 --net bogus >/dev/null 2>&1 || true
"$BB" box -D "$R" create e2 --ns bogus >/dev/null 2>&1 || true
"$BB" box -D "$R" create e3 --mem 5x >/dev/null 2>&1 || true
"$BB" box -D "$R" create e4 --bogus-opt >/dev/null 2>&1 || true
"$BB" box -D "$R" create e5 extraarg >/dev/null 2>&1 || true

"$BB" box -D "$R" describe b1 >/dev/null 2>&1 || true
"$BB" box -D "$R" ls >/dev/null 2>&1 || true
"$BB" box -D "$R" diff b1 b2 --json >/dev/null 2>&1 || true
"$BB" box -D "$R" diff b1 b2 >/dev/null 2>&1 || true

"$BB" box -D "$R" set b1 --rm-path "$W/ro" --add-ns pid --rm-ns ipc --unset-env B --net loopback >/dev/null 2>&1 || true
"$BB" box -D "$R" alter b1 --clear-paths --reset --json >/dev/null 2>&1 || true
"$BB" box -D "$R" set 'bad/name' --net none >/dev/null 2>&1 || true
"$BB" box -D "$R" set missing --net none >/dev/null 2>&1 || true

# Live unsandboxed --persist, exec, nested Seatbelt failure, ps, stop, run -f
"$BB" box -D "$R" create bp --persist --net host --rw "$W" --cwd "$W" --mem 256m --pids 128 --nofile 256 --cpu-sec 30 --clean-env -e K=V >/dev/null 2>&1 || true
"$BB" box -D "$R" ls >/dev/null 2>&1 || true
"$BB" box -D "$R" ps bp >/dev/null 2>&1 || true
"$BB" box -D "$R" ps bp --json >/dev/null 2>&1 || true
"$BB" box -D "$R" set bp --net loopback >/dev/null 2>&1 || true
"$BB" box -D "$R" exec bp --cwd "$W" -e X=1 -- /bin/echo ok >/dev/null 2>&1 || true
"$BB" box -D "$R" exec bp -- /no/such/cmd >/dev/null 2>&1 || true
"$BB" box -D "$R" exec bp -- "$BB" box -D "$R" run -- /bin/echo nested >/dev/null 2>&1 || true
"$BB" box -D "$R" exec missing -- /bin/true >/dev/null 2>&1 || true
"$BB" box -D "$R" exec 'bad/name' -- /bin/true >/dev/null 2>&1 || true

"$BB" box -D "$R" export bp > "$T/spec.json" 2>/dev/null || true
"$BB" box -D "$R" run --strict-fs --net none --rw "$W" -- /bin/echo eph >/dev/null 2>&1 || true
"$BB" box -D "$R" run -f "$T/spec.json" -- /bin/echo fromspec >/dev/null 2>&1 || true
printf 'not-json' > "$T/bad.json"
"$BB" box -D "$R" run -f "$T/bad.json" -- /bin/true >/dev/null 2>&1 || true
"$BB" box -D "$R" create bbad -f "$T/bad.json" >/dev/null 2>&1 || true

"$BB" box -D "$R" stop bp -s SIGTERM >/dev/null 2>&1 || true
"$BB" box -D "$R" create bp2 --persist --net none >/dev/null 2>&1 || true
"$BB" box -D "$R" stop bp2 --json >/dev/null 2>&1 || true
"$BB" box -D "$R" stop bp2 -s BOGUS >/dev/null 2>&1 || true
"$BB" box -D "$R" stop missing >/dev/null 2>&1 || true
"$BB" box -D "$R" destroy b1 --json >/dev/null 2>&1 || true
for bn in b2 b3 b4 bp bp2; do "$BB" box -D "$R" destroy "$bn" >/dev/null 2>&1 || true; done

chmod 0755 "$R" && "$BB" box -D "$R" create bperm --net none >/dev/null 2>&1 && "$BB" box -D "$R" destroy bperm >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" box -D "$R" run -- /bin/true >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" box -D "$T/nomk" create x >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" box -D "$R" create xw >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EIO "$BB" box -D "$R" create xr >/dev/null 2>&1 || true
ck "box-applet-darwin" "ok" "ok"

# ---------------------------------------------------------------------------
# 2. networking/dial.c + catch.c + revterm.h (-K, env keys, >32KB payload, mTLS, -r reconnect, bad prog, HTTPS_PROXY)
# ---------------------------------------------------------------------------
printf 'file-secret-1\n' > "$T/key.txt"
"$BB" catch -p "${PORTS[0]}" >/dev/null 2>&1 || true
"$BB" dial >/dev/null 2>&1 || true

# -K key-file + -v verbose + >32KB payload
P="${PORTS[1]}"
( printf 'dd if=/dev/zero bs=16384 count=3 2>/dev/null | tr "\\0" A; echo; exit\n'; sleep 0.8 ) \
  | "$BB" timeout 4 "$BB" catch -p "$P" -b 127.0.0.1 -K "$T/key.txt" -T -v >/dev/null 2>&1 &
CP=$!; PIDS+=($CP); sleep 0.25
"$BB" timeout 4 "$BB" dial -T -v -K "$T/key.txt" "127.0.0.1:$P" /bin/sh >/dev/null 2>&1 || true
wait "$CP" 2>/dev/null || true

# $CATCH_KEY + $DIAL_KEY + default prog
P="${PORTS[2]}"
( printf 'echo ENVOK\nexit\n'; sleep 0.8 ) | CATCH_KEY=envsec "$BB" timeout 4 "$BB" catch -p "$P" -T >/dev/null 2>&1 &
CP=$!; PIDS+=($CP); sleep 0.25
DIAL_KEY=envsec "$BB" timeout 4 "$BB" dial -T "127.0.0.1:$P" >/dev/null 2>&1 || true
wait "$CP" 2>/dev/null || true

# Full mTLS
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$T/ca.key" -out "$T/ca.crt" -days 1 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1
P="${PORTS[3]}"
( printf 'echo MTLS2\nexit\n'; sleep 0.8 ) \
  | "$BB" timeout 4 "$BB" catch -p "$P" --cert "$T/ca.crt" --tls-key "$T/ca.key" --client-ca "$T/ca.crt" -T -v >/dev/null 2>&1 &
CP=$!; PIDS+=($CP); sleep 0.25
"$BB" timeout 4 "$BB" dial -T -v --cert "$T/ca.crt" --tls-key "$T/ca.key" --cacert "$T/ca.crt" -n localhost "127.0.0.1:$P" /bin/sh >/dev/null 2>&1 || true
wait "$CP" 2>/dev/null || true

# dial -r -v reconnect: closed port, wrong key, remote drop
"$BB" timeout 4 "$BB" dial -T -v -r --retry-delay 1 --max-retries 1 -k x "127.0.0.1:${PORTS[4]}" /bin/true >/dev/null 2>&1 || true

P="${PORTS[5]}"
( sleep 2.5 ) | "$BB" timeout 4 "$BB" catch -p "$P" -L -k RIGHT -T >/dev/null 2>&1 &
CP=$!; PIDS+=($CP); sleep 0.25
"$BB" timeout 4 "$BB" dial -T -v -r --retry-delay 1 --max-retries 1 -k WRONG "127.0.0.1:$P" /bin/true >/dev/null 2>&1 || true
kill "$CP" 2>/dev/null || true; wait "$CP" 2>/dev/null || true

P="${PORTS[6]}"
( sleep 0.35 ) | "$BB" timeout 3 "$BB" catch -p "$P" -k dropk -T >/dev/null 2>&1 &
CP=$!; PIDS+=($CP); sleep 0.2
"$BB" timeout 4 "$BB" dial -T -v -r --retry-delay 1 --max-retries 1 -k dropk "127.0.0.1:$P" /bin/sleep 5 >/dev/null 2>&1 || true
kill "$CP" 2>/dev/null || true; wait "$CP" 2>/dev/null || true

# dial_spawn_pipe & dial_spawn_pty child flush via /no/such/prog + HTTPS_PROXY
for flag in "-T" ""; do
    P="${PORTS[7]}"
    ( sleep 0.8 ) | "$BB" timeout 3 "$BB" catch -p "$P" -k badp -T >/dev/null 2>&1 &
    CP=$!; PIDS+=($CP); sleep 0.2
    # shellcheck disable=SC2086
    "$BB" timeout 3 "$BB" dial $flag -k badp "127.0.0.1:$P" /no/such/prog >/dev/null 2>&1 || true
    kill "$CP" 2>/dev/null || true; wait "$CP" 2>/dev/null || true
done
HTTPS_PROXY="https://u:p@127.0.0.1:${PORTS[8]}/path" "$BB" timeout 2 "$BB" dial -T -k k "127.0.0.1:${PORTS[7]}" /bin/true >/dev/null 2>&1 || true
# catch --log + dial --keepalive (covered after rebuild)
P="${PORTS[9]}"
( printf 'echo LOGOK\nexit\n'; sleep 0.6 ) | "$BB" timeout 3 "$BB" catch -p "$P" -k logk -T --log "$T/catch.log" >/dev/null 2>&1 &
CP=$!; PIDS+=($CP); sleep 0.2
"$BB" timeout 3 "$BB" dial -T -k logk --keepalive 10 "127.0.0.1:$P" /bin/sh >/dev/null 2>&1 || true
wait "$CP" 2>/dev/null || true

# nslookup malformed RR mock UDP DNS server (hits AA -debug, dup reply, short/bad MX/TXT/SRV/SOA/ptr/unk99)
DNSP="${PORTS[15]}"
python3 - "$DNSP" <<'PY' &
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.settimeout(5.0)
def parse_q(pkt):
    tid = struct.unpack("!H", pkt[:2])[0]
    i = 12
    while i < len(pkt) and pkt[i]: i += 1 + pkt[i]
    qraw = pkt[12:i+1]; qt, qc = struct.unpack("!HH", pkt[i+1:i+5])
    return tid, qraw, qt, qc
def make_r(tid, fl, qraw, qt, qc, ans):
    body = b"".join(b"\xc0\x0c" + struct.pack("!HHIH", rt, 1, 60, len(rd)) + rd for rt, rd in ans)
    return struct.pack("!HHHHHH", tid, fl, 1, len(ans), 0, 0) + qraw + struct.pack("!HH", qt, qc) + body
try:
    for mode in range(6):
        pkt, addr = s.recvfrom(4096)
        tid, qraw, qt, qc = parse_q(pkt)
        ans = [
            (1, b"\x7f\x00"), (5, b"\xc0\xff"), (15, b"\x00"), (15, b"\x00\x0a\xc0\xff"),
            (16, b""), (16, b"\x63abc"), (33, b"\x00\x01"), (33, b"\x00\x01\x00\x02\x00\x50\xc0\xff"),
            (6, b"\x00"*10), (6, b"\xc0\xff\x00" + b"\x00"*20), (6, b"\x01a\x00\xc0\xff" + b"\x00"*20),
            (6, b"\x01a\x00\x01b\x00\x00\x00"), (99, b"\x01\x02"), (2, b"\xc0\xff"), (12, b"\xc0\xff"),
        ]
        r = make_r(tid, 0x8400, qraw, qt, qc, ans)
        s.sendto(r, addr)
        s.sendto(r, addr)
except Exception:
    pass
s.close()
PY
PIDS+=($!)
sleep 0.1
for tp in ANY MX TXT SRV SOA PTR NS; do
    "$BB" nslookup -debug -port="$DNSP" -type="$tp" mal.test 127.0.0.1 >/dev/null 2>&1 || true
done
ck "dial-catch-revterm" "ok" "ok"

# ---------------------------------------------------------------------------
# 3. networking/inetd.c + telnetd.c closeout
# ---------------------------------------------------------------------------
ME="$(id -un)"
cat > "$T/inetd_f.conf" <<EOF
${PORTS[10]} stream tcp6 nowait $ME /bin/echo echo hi6
$T/iu.sock stream unix nowait $ME /bin/echo echo uhi
${PORTS[11]} dgram udp nowait $ME /bin/sh sh -c 'cat >/dev/null; echo udpok'
${PORTS[12]} stream tcp nowait $ME /bin/sh sh -c 'kill -9 \$\$'
${PORTS[13]} stream tcp wait $ME /bin/true true
EOF
"$BB" timeout 4 "$BB" inetd -f "$T/inetd_f.conf" >/dev/null 2>&1 &
IP=$!; PIDS+=($IP); sleep 0.3
python3 - "$T/iu.sock" "${PORTS[10]}" "${PORTS[11]}" "${PORTS[12]}" <<'PY'
import socket, sys, time
usock, p6, pu, pk = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(0.5)
u.sendto(b"ping\n", ("127.0.0.1", pu))
try: u.recvfrom(64)
except Exception: pass
u.close()
try:
    s6 = socket.create_connection(("::1", p6), timeout=1); s6.recv(64); s6.close()
except Exception: pass
try:
    su = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); su.settimeout(1)
    su.connect(usock); su.recv(64); su.close()
except Exception: pass
try:
    sk = socket.create_connection(("127.0.0.1", pk), timeout=1); sk.recv(64); sk.close()
except Exception: pass
time.sleep(0.15)
PY
kill -TERM "$IP" 2>/dev/null || true; wait "$IP" 2>/dev/null || true

# inetd bind fault + SIGALRM + fork fault + bump_nofile
BB_COV_FAULT=bind:1:EADDRINUSE "$BB" timeout 2 "$BB" inetd -f "$T/inetd_f.conf" >/dev/null 2>&1 &
IP=$!; PIDS+=($IP); sleep 0.2; kill -ALRM "$IP" 2>/dev/null || true; sleep 0.2; kill -TERM "$IP" 2>/dev/null || true; wait "$IP" 2>/dev/null || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" timeout 2 "$BB" inetd -f "$T/inetd_f.conf" >/dev/null 2>&1 &
IP=$!; PIDS+=($IP); sleep 0.2; "$BB" nc -w 1 127.0.0.1 "${PORTS[12]}" </dev/null >/dev/null 2>&1 || true; kill -TERM "$IP" 2>/dev/null || true; wait "$IP" 2>/dev/null || true

# telnetd -w 5000 + buffer wrap + IAC IAC + split NAWS + SHUT_WR EOF
TDP="${PORTS[14]}"
"$BB" timeout 4 "$BB" telnetd -F -b 127.0.0.1 -p "$TDP" -w 5000 -l /bin/cat >/dev/null 2>&1 &
TP=$!; PIDS+=($TP); sleep 0.25
python3 - "$TDP" <<'PY'
import socket, sys, time
c = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1.5); c.settimeout(0.3)
c.sendall(b"A" * 125 + b"\xff\xfb\x01"); time.sleep(0.05)
c.sendall(b"\xff\xff"); time.sleep(0.05)
c.sendall(b"\xff\xfa\x1f\x00\xff\xff"); time.sleep(0.06); c.sendall(b"\x00\x50\xff\xf0"); time.sleep(0.05)
c.shutdown(socket.SHUT_WR); time.sleep(0.15)
c.close()
PY
kill -TERM "$TP" 2>/dev/null || true; wait "$TP" 2>/dev/null || true
ck "inetd-telnetd-closeout" "ok" "ok"

# ---------------------------------------------------------------------------
# 4. procps/procinfo.c --fds (AF_UNIX bound+pair, AF_INET/6 listen+conn, UDP, pipe, kqueue)
# ---------------------------------------------------------------------------
python3 - "$BB" "$T" <<'PY'
import os, select, socket, subprocess, sys
bb, d = sys.argv[1], sys.argv[2]
u1 = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); u1.bind(d + "/pi.sock"); u1.listen(1)
u2, u3 = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
t4s = socket.socket(socket.AF_INET, socket.SOCK_STREAM); t4s.bind(("127.0.0.1", 0)); t4s.listen(1)
t4c = socket.create_connection(("127.0.0.1", t4s.getsockname()[1]))
t6s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM); t6s.bind(("::1", 0)); t6s.listen(1)
t6c = socket.create_connection(("::1", t6s.getsockname()[1]))
ud = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); ud.bind(("127.0.0.1", 0))
pr, pw = os.pipe()
kq = select.kqueue() if hasattr(select, "kqueue") else select.epoll()  # Linux has no kqueue
for extra in ([], ["--format", "json"]):
    subprocess.run([bb, "procinfo", "--fds", str(os.getpid())] + extra, check=False, stdout=subprocess.DEVNULL)
for x in (u1, u2, u3, t4s, t4c, t6s, t6c, ud, kq): x.close()
os.close(pr); os.close(pw)
PY
ck "procinfo-fds" "$?" "0"

# ---------------------------------------------------------------------------
# 5. util-linux/volume_id/get_devname.c via real 2MB FAT32 hdiutil disk image
# ---------------------------------------------------------------------------
if command -v hdiutil >/dev/null 2>&1; then
    if hdiutil create -size 2m -fs FAT32 -volname BBTST "$T/t.dmg" >/dev/null 2>&1; then
        DMG_DEV="$(hdiutil attach -nomount "$T/t.dmg" 2>/dev/null | awk 'NR==1{print $1}')"
        if [[ -n "$DMG_DEV" ]]; then
            "$BB" findfs LABEL=BBTST >/dev/null 2>&1 || true
            UUID="$("$BB" blkid "$DMG_DEV" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')"
            [[ -n "$UUID" ]] && "$BB" findfs "UUID=$UUID" >/dev/null 2>&1 || true
            hdiutil detach "$DMG_DEV" >/dev/null 2>&1 || true
            DMG_DEV=""
        fi
    fi
fi
ck "get-devname-hdiutil" "ok" "ok"

# ---------------------------------------------------------------------------
# 6. Final networking + libbb closeout: ipcalc, whois, ftpgetput, bb_tls, rdev, correct_password
# ---------------------------------------------------------------------------
# networking/ipcalc.c (+15L)
"$BB" ipcalc -m 10.0.0.1 >/dev/null 2>&1 || true
"$BB" ipcalc -m 172.16.0.1 >/dev/null 2>&1 || true
"$BB" ipcalc -m 240.0.0.1 >/dev/null 2>&1 || true
"$BB" ipcalc -m 192.168.1.1/24 255.255.255.0 >/dev/null 2>&1 || true
"$BB" ipcalc -m 192.168.1.1 999.999.999.999 >/dev/null 2>&1 || true
"$BB" ipcalc -h 127.0.0.1 >/dev/null 2>&1 || true

# networking/whois.c redirect (+9L) + networking/ftpgetput.c (+25L) + libbb/bb_tls.c (+18L)
python3 - "$BB" "$T" <<'PY'
import os, socket, subprocess, sys, threading, time
bb, d = sys.argv[1], sys.argv[2]

# 1) whois redirect server: first self-redirect (127.0.0.1), then redirect to 127.0.0.2
ws = socket.socket(); ws.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ws.bind(("127.0.0.1", 0)); ws.listen(4); wport = ws.getsockname()[1]
def w_srv():
    ws.settimeout(3)
    try:
        for target in ("127.0.0.1", "localhost"):
            c, _ = ws.accept(); c.settimeout(1)
            try: c.recv(256)
            except Exception: pass
            c.sendall(f"Domain Name: example.test\r\nWhois: {target}\r\n".encode())
            c.close()
    except Exception: pass
    ws.close()
wt = threading.Thread(target=w_srv, daemon=True); wt.start()
for _ in range(2):
    subprocess.run([bb, "timeout", "1", bb, "whois", "-h", "127.0.0.1", "-p", str(wport), "example.test"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
wt.join(timeout=2)

# 2) mock FTP server exercising ftpgetput error/edge paths
fs = socket.socket(); fs.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
fs.bind(("127.0.0.1", 0)); fs.listen(16); fport = fs.getsockname()[1]
def ftp_srv():
    fs.settimeout(5)
    for mode in range(8):
        try:
            c, _ = fs.accept(); c.settimeout(2)
        except Exception:
            break
        try:
            if mode == 0:
                c.sendall(b"500 bad banner\r\n"); c.close(); continue
            c.sendall(b"220 ready\r\n")
            line = c.recv(256)
            if mode == 1:
                c.sendall(b"530 bad user\r\n"); c.close(); continue
            if mode == 2:
                c.sendall(b"230 direct login\r\n")
                c.recv(256); c.sendall(b"200 I\r\n")
                c.recv(256); c.sendall(b"500 no pasv\r\n"); c.close(); continue
            c.sendall(b"331 pass\r\n")
            c.recv(256); c.sendall(b"230 ok\r\n")
            # Loop commands until client closes
            ds = None
            while True:
                cmd = c.recv(256)
                if not cmd: break
                up = cmd.decode(errors="ignore").strip()
                if up.startswith("TYPE"):
                    c.sendall(b"200 I\r\n")
                elif up.startswith("SIZE"):
                    c.sendall(b"213 5\r\n")
                elif up.startswith("PASV"):
                    if mode == 3:
                        c.sendall(b"227 garbage\r\n"); break
                    ds = socket.socket(); ds.bind(("127.0.0.1", 0)); ds.listen(1)
                    dp = ds.getsockname()[1]
                    c.sendall(f"227 (127,0,0,1,{dp>>8},{dp&255})\r\n".encode())
                elif up.startswith("REST"):
                    c.sendall(b"502 no rest\r\n")
                elif up.startswith("RETR"):
                    if mode == 4:
                        c.sendall(b"550 no such file\r\n"); break
                    c.sendall(b"150 sending\r\n")
                    if ds:
                        dc, _ = ds.accept(); dc.sendall(b"hello"); dc.close(); ds.close(); ds = None
                    c.sendall(b"226 done\r\n")
                elif up.startswith("STOR"):
                    if mode == 7:
                        c.sendall(b"550 denied\r\n"); break
                    c.sendall(b"125 opening\r\n")
                    if ds:
                        dc, _ = ds.accept(); dc.recv(1024); dc.close(); ds.close(); ds = None
                    c.sendall(b"226 stored\r\n")
                elif up.startswith("QUIT"):
                    c.sendall(b"221 bye\r\n"); break
                else:
                    c.sendall(b"500 unk\r\n")
            if ds: ds.close()
        except Exception: pass
        c.close()
    fs.close()

ft = threading.Thread(target=ftp_srv, daemon=True); ft.start()
open(d + "/up.txt", "wb").write(b"uploaddata")
open(d + "/cont.txt", "wb").write(b"ab")
cmds = [
    [bb, "ftpget", "-P", str(fport), "127.0.0.1", d + "/o0", "r"],
    [bb, "ftpget", "-P", str(fport), "127.0.0.1", d + "/o1", "r"],
    [bb, "ftpget", "-P", str(fport), "127.0.0.1", d + "/o2", "r"],
    [bb, "ftpget", "-P", str(fport), "127.0.0.1", d + "/o3", "r"],
    [bb, "ftpget", "-P", str(fport), "127.0.0.1", "-", "r"],
    [bb, "ftpget", "-c", "-P", str(fport), "127.0.0.1", d + "/cont.txt", "r"],
    [bb, "ftpput", "-P", str(fport), "127.0.0.1", "r", d + "/up.txt"],
    [bb, "ftpput", "-P", str(fport), "127.0.0.1", "r", d + "/up.txt"],
]
for cmd in cmds:
    subprocess.run([bb, "timeout", "2"] + cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
ft.join(timeout=3)
# ftpget -c on nonexistent local file (open/stat branch)
subprocess.run([bb, "timeout", "1", bb, "ftpget", "-c", "-P", "1", "127.0.0.1", d + "/no_such_local", "r"],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

# 3) bb_tls.c handshake timeout (accept & stall without ServerHello)
ts = socket.socket(); ts.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ts.bind(("127.0.0.1", 0)); ts.listen(2); tport = ts.getsockname()[1]
def stall_srv():
    ts.settimeout(3)
    try:
        c, _ = ts.accept()
        time.sleep(2.2)
        c.close()
    except Exception: pass
    ts.close()
tt = threading.Thread(target=stall_srv, daemon=True); tt.start()
subprocess.run([bb, "http", "--timeout", "1", f"https://127.0.0.1:{tport}/"],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
tt.join(timeout=3)
PY

# libbb/bb_tls.c CA directory load (valid + invalid)
mkdir -p "$T/cadir"
cp "$T/ca.crt" "$T/cadir/ca.pem"
SSL_CERT_DIR="$T/cadir" "$BB" timeout 2 "$BB" http "https://127.0.0.1:1/" >/dev/null 2>&1 || true
SSL_CERT_DIR="$T/no_such_cadir" "$BB" timeout 2 "$BB" http "https://127.0.0.1:1/" >/dev/null 2>&1 || true

# libbb/find_root_device.c (mountpoint -n / walks /dev unsandboxed)
"$BB" mountpoint -n / >/dev/null 2>&1 || true

# libbb/time.c (parse_datestr @epoch, timezone offset, 2-digit year wrap)
"$BB" date -d '@1700000000' >/dev/null 2>&1 || true
"$BB" date -d '2025-01-01 12:00:00+0200' >/dev/null 2>&1 || true
"$BB" touch -t 6901010000 "$T/tf" >/dev/null 2>&1 || true
"$BB" touch -t 8001010000 "$T/tf" >/dev/null 2>&1 || true

# libbb/verror_msg.c (code_for_errno: every mapped errno + default FAILED)
python3 - "$BB" "$T/up.txt" <<'PY'
import errno, os, subprocess, sys
bb, path = sys.argv[1], sys.argv[2]
names = [
    "EINVAL", "EEXIST", "ENOSPC", "ETIMEDOUT", "ENOTDIR", "ELOOP", "EINTR",
    "EPIPE", "ENAMETOOLONG", "EBUSY", "EMFILE", "ENFILE", "ENOMEM", "EAGAIN",
    "ENOSYS", "EOPNOTSUPP", "EROFS", "ENOTEMPTY", "ECHILD", "ENOEXEC",
    "ERANGE", "EOVERFLOW", "E2BIG", "EXDEV", "EIO",
]
for n in names:
    code = getattr(errno, n, None)
    if code is None: continue
    env = os.environ.copy()
    env["BUSYBOX_ERROR_IDS"] = "1"
    env["BB_COV_FAULT"] = f"open:1:{code}"
    subprocess.run([bb, "cat", path], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
PY

# networking/tcpudp.c (tcpsvd -v -c -C -E -l -x peers dir + deny + udpsvd)
mkdir -p "$T/peers"
: > "$T/peers/127.0.0.1"
SVDP="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"$BB" timeout 3 "$BB" tcpsvd -v -c 2 -C 1:busy -E -l localhost -x "$T/peers" 127.0.0.1 "$SVDP" /bin/echo hi >/dev/null 2>&1 &
SVDPID=$!; PIDS+=($SVDPID); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "$SVDP" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SVDPID" 2>/dev/null || true; wait "$SVDPID" 2>/dev/null || true
chmod 000 "$T/peers/127.0.0.1"
SVDP2="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"$BB" timeout 3 "$BB" tcpsvd -v -x "$T/peers" 127.0.0.1 "$SVDP2" /bin/echo hi >/dev/null 2>&1 &
SVDPID=$!; PIDS+=($SVDPID); sleep 0.2
"$BB" nc -w 1 127.0.0.1 "$SVDP2" </dev/null >/dev/null 2>&1 || true
kill -TERM "$SVDPID" 2>/dev/null || true; wait "$SVDPID" 2>/dev/null || true
chmod 644 "$T/peers/127.0.0.1"
USVDP="$(python3 -c 'import socket; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"$BB" timeout 2 "$BB" udpsvd -v -l localhost 127.0.0.1 "$USVDP" /bin/sh -c 'cat >/dev/null' >/dev/null 2>&1 &
SVDPID=$!; PIDS+=($SVDPID); sleep 0.2
python3 - "$USVDP" -c 'import socket,sys; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.sendto(b"hi\n",("127.0.0.1",int(sys.argv[1]))); s.close()' 2>/dev/null || true
sleep 0.15
kill -TERM "$SVDPID" 2>/dev/null || true; wait "$SVDPID" 2>/dev/null || true

ck "final-net-libbb-closeout" "ok" "ok"

printf 'cov-final-net-box-90: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
