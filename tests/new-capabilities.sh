#!/usr/bin/env bash
# new-capabilities.sh — 50 checks of the newer applets and of the
# cross-platform fixes made while bringing FreeBSD and Windows to parity.
#
# Loopback only, no network, no root. Every check runs on darwin, linux,
# freebsd and windows (MSYS2 bash); a check whose applet or host tool is
# missing is SKIPPED, never failed, and a check that cannot apply to a
# platform says why in its skip line.
#
#   bash tests/new-capabilities.sh [path/to/busybox]
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=()
cleanup() {
	local p
	for p in ${PIDS[@]+"${PIDS[@]}"}; do { kill "$p"; wait "$p"; } 2>/dev/null; done
	cd / && rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 2

PASS=0 FAIL=0 SKIP=0
ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$*"; }
skip() { SKIP=$((SKIP + 1)); printf 'skip: %s\n' "$*"; }
# ck NAME WANT GOT
ck() { if [[ "$3" == "$2" ]]; then ok; else fail "$1 (want [$2] got [$3])"; fi; }
# has NAME HAYSTACK NEEDLE
has() { case "$2" in *"$3"*) ok ;; *) fail "$1 (no [$3] in [${2:0:300}])" ;; esac; }
sec() { printf '== %s\n' "$*"; }

APPLETS=" $("$BB" --list 2>/dev/null | tr '\n' ' ') "
applet() { case "$APPLETS" in *" $1 "*) return 0 ;; esac; return 1; }
PY="$(command -v python3 || command -v python || true)"
OS="$("$BB" uname -s 2>/dev/null)"
case "$OS" in MINGW*|MSYS*|CYGWIN*|Windows*) WIN=1 ;; *) WIN=0 ;; esac
[[ "$BB" == *.exe ]] && WIN=1

# need APPLET... : true when every applet exists, else one skip per check
# (the caller passes the number of checks it would have run)
need() {
	local n="$1"; shift
	local a
	for a in "$@"; do
		if ! applet "$a"; then
			local i; for ((i = 0; i < n; i++)); do skip "$a not in this build"; done
			return 1
		fi
	done
	return 0
}
needpy() {
	[[ -n "$PY" ]] && return 0
	local i; for ((i = 0; i < $1; i++)); do skip "no python3 for the fake server"; done
	return 1
}
# ospid PID: the pid busybox sees. Under MSYS2/Cygwin a shell pid is an
# emulated one; the native Windows pid is in /proc/PID/winpid.
ospid() { if [[ -r "/proc/$1/winpid" ]]; then cat "/proc/$1/winpid"; else echo "$1"; fi; }
# wait_file FILE: until FILE is non-empty (5 s)
wait_file() { local i; for i in $(seq 1 50); do [[ -s "$1" ]] && return 0; sleep 0.1; done; return 1; }

# ===================================================================== 1-5
sec "1. hush: heredoc onto an fd that pipe() would hand back (fixed bug)"
# hush -c with only 0-2 open: closing fd 4 then pipe() returned rd=3 wr=4;
# the heredoc was lost on Linux/Darwin and SIGPIPE-killed hush on FreeBSD.
if need 3 hush; then
	got="$("$BB" hush -c 'exec 4<<EOF
fromfd4
EOF
read -u 4 v; echo "[$v]"')"
	ck "hush heredoc on fd 4 survives pipe() fd reuse" "[fromfd4]" "$got"
	got="$("$BB" hush -c 'exec 3<<EOF
three
EOF
read -u 3 v; echo "[$v]"')"
	ck "hush heredoc on fd 3 is read back" "[three]" "$got"
	got="$("$BB" hush -c 'exec 5<<EOF
a
b
EOF
read -u 5 x; read -u 5 y; echo "$x$y"; echo done')"
	ck "hush multi-line heredoc on fd 5, shell keeps running" "ab
done" "$got"
fi
if need 2 ash; then
	got="$("$BB" ash -c 'exec 4<<EOF
fromfd4
EOF
read -u 4 v; echo "[$v]"')"
	ck "ash agrees with hush on the fd-4 heredoc" "[fromfd4]" "$got"
	got="$("$BB" ash -c 'cat <<-EOF
	tab-stripped
	EOF')"
	ck "ash <<- strips leading tabs" "tab-stripped" "$got"
fi

# ===================================================================== 6-8
sec "2. dual-stack wildcard listeners (fixed bug: FreeBSD/Windows v6only)"
PORT1=$((30000 + RANDOM % 20000))
if need 3 nc waitfor; then
	printf 'DUAL-OK\n' >dual.txt
	"$BB" nc -l -p "$PORT1" <dual.txt >/dev/null 2>&1 &
	PIDS+=($!)
	sleep 0.3
	got="$("$BB" waitfor --tcp "127.0.0.1:$PORT1" --timeout 3 --format json 2>/dev/null)"
	has "a wildcard nc -l is reachable at 127.0.0.1" "$got" '"ready":true'
	# waitfor consumed the single-shot listener: start another for the data
	"$BB" nc -l -p "$((PORT1 + 1))" <dual.txt >/dev/null 2>&1 &
	PIDS+=($!)
	sleep 0.3
	got="$("$BB" timeout 5 "$BB" nc -w 2 127.0.0.1 "$((PORT1 + 1))" </dev/null 2>/dev/null | tr -d '\r')"
	ck "data flows from a wildcard listener over IPv4" "DUAL-OK" "$got"
	got="$("$BB" waitfor --tcp 127.0.0.1:1 --timeout 0.3 >/dev/null 2>&1; echo $?)"
	ck "waitfor on a closed port times out with 3" "3" "$got"
fi

# ===================================================================== 9-10
sec "3. run: idle detection counts CPU of reaped children (fixed on FreeBSD)"
if need 2 run awk; then
	got="$("$BB" run --dir "$T/rd" -t --compact-header -W 1 -- "$BB" sh -c \
		'i=0; while [ $i -lt 60 ]; do "'"$BB"'" awk "BEGIN{s=0;for(j=0;j<150000;j++)s+=j}"; i=$((i+1)); done; echo REAP_OK' 2>/dev/null)"
	has "a busy loop of short children is not killed as idle" "$got" "REAP_OK"
	got="$("$BB" run --dir "$T/rd" -t --compact-header -W 1 -- "$BB" sleep 3 2>/dev/null | head -1)"
	has "a truly idle child is still stopped by -W" "$got" "idle=true"
fi

# ===================================================================== 11-15
sec "4. dial/catch: TLS-PSK reverse terminal over loopback"
if need 5 dial catch; then
	CP=$((30000 + RANDOM % 20000))
	# generous timings: a first run of a fresh binary on Windows waits for
	# the virus scanner
	(sleep 12 | "$BB" catch -p "$CP" -b 127.0.0.1 -k s3cret -T >catch.out 2>catch.err) &
	PIDS+=($!)
	sleep 1.5   # not waitfor: a probe connection would use up catch's one session
	"$BB" dial -T -w 8 -k s3cret "127.0.0.1:$CP" "$BB" sh -c 'echo DIAL-HELLO; echo $((6*7))' \
		>dial.out 2>dial.err
	ck "dial exits 0 after its program ends" "0" "$?"
	for _ in $(seq 1 100); do grep -q 42 catch.out 2>/dev/null && break; sleep 0.1; done
	has "catch shows the dialled program's output" "$(cat catch.out)" "DIAL-HELLO"
	has "catch shows the computed line" "$(cat catch.out)" "42"
	CP2=$((CP + 1))
	(sleep 4 | "$BB" catch -p "$CP2" -b 127.0.0.1 -k right -T >catch2.out 2>catch2.err) &
	PIDS+=($!)
	sleep 0.6
	got="$("$BB" dial -T -w 3 -k wrong "127.0.0.1:$CP2" "$BB" echo LEAK >/dev/null 2>&1; echo $?)"
	[[ "$got" != 0 ]] && ok || fail "dial with the wrong passphrase must fail (rc 0)"
	sleep 0.3
	if grep -q LEAK catch2.out 2>/dev/null; then fail "a wrong passphrase leaked output"; else ok; fi
fi

# ===================================================================== 16-19
sec "5. proxy: TCP forward with a connection log"
if need 4 proxy nc; then
	BP=$((30000 + RANDOM % 20000))
	printf 'BACKEND-OK\n' >back.txt
	"$BB" nc -l -p "$BP" <back.txt >/dev/null 2>&1 &
	PIDS+=($!)
	sleep 0.3
	"$BB" proxy -J -L proxy.jsonl -t 5 127.0.0.1:0 "127.0.0.1:$BP" >pport.txt 2>/dev/null &
	PIDS+=($!)
	wait_file pport.txt
	PP="$(cat pport.txt)"
	[[ "$PP" =~ ^[0-9]+$ ]] && ok || fail "proxy reports the port it bound for :0 (got '$PP')"
	got="$("$BB" timeout 5 "$BB" nc -w 2 127.0.0.1 "$PP" </dev/null 2>/dev/null | tr -d '\r')"
	ck "data relays through the proxy" "BACKEND-OK" "$got"
	sleep 0.5
	has "the JSON log records the accept" "$(cat proxy.jsonl 2>/dev/null)" '"accept"'
	has "the JSON log records bytes at close" "$(cat proxy.jsonl 2>/dev/null)" 'bytes_'
fi

# ===================================================================== 20-23
sec "6. dnsq against a local fake DNS server"
if need 4 dnsq && needpy 4; then
	cat >dns.py <<'PY'
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1], flush=True)
s.settimeout(20)
while True:
    try: q, a = s.recvfrom(512)
    except socket.timeout: break
    qid, flags, qd = struct.unpack(">HHH", q[:6])
    open("ids.txt", "a").write("%d\n" % qid)
    i = 12; labels = []
    while q[i]:
        labels.append(q[i+1:i+1+q[i]].decode()); i += 1 + q[i]
    name = ".".join(labels); qend = i + 5
    question = q[12:qend]
    if name == "test.example":
        ans = b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + bytes([192, 0, 2, 7])
        hdr = struct.pack(">HHHHHH", qid, 0x8180, 1, 1, 0, 0)
        s.sendto(hdr + question + ans, a)
    else:
        hdr = struct.pack(">HHHHHH", qid, 0x8183, 1, 0, 0, 0)
        s.sendto(hdr + question, a)
PY
	"$PY" dns.py >dns.port &
	PIDS+=($!)
	wait_file dns.port
	DP="$(cat dns.port)"
	got="$("$BB" dnsq -q -w 2 -r 1 -s "127.0.0.1:$DP" test.example 2>/dev/null)"
	ck "dnsq -q prints just the A record" "192.0.2.7" "$got"
	got="$("$BB" dnsq -J -i 4242 -w 2 -r 1 -s "127.0.0.1:$DP" test.example 2>/dev/null)"
	has "dnsq -J logs JSON with the answer" "$got" '192.0.2.7'
	ck "dnsq -i pins the query id on the wire" "1" "$(grep -cx 4242 ids.txt 2>/dev/null)"
	got="$("$BB" dnsq -q -w 2 -r 1 -s "127.0.0.1:$DP" nope.example >/dev/null 2>&1; echo $?)"
	[[ "$got" != 0 ]] && ok || fail "dnsq NXDOMAIN must exit non-zero"
fi

# ===================================================================== 24-26
sec "7. sntp against a local fake NTP server"
if need 3 sntp && needpy 3; then
	cat >ntp.py <<'PY'
import socket, struct, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1], flush=True)
s.settimeout(20)
EPOCH = 2208988800
def ts(t):
    return struct.pack(">II", int(t) + EPOCH, int((t % 1) * 2**32))
while True:
    try: q, a = s.recvfrom(48)
    except socket.timeout: break
    now = time.time()
    pkt = bytes([0x24, 1, 4, 0xEC]) + b"\0" * 8 + b"LOCL" + ts(now) + q[40:48] + ts(now) + ts(now)
    s.sendto(pkt, a)
PY
	"$PY" ntp.py >ntp.port &
	PIDS+=($!)
	wait_file ntp.port
	NP="$(cat ntp.port)"
	got="$("$BB" sntp -q -w 2 -r 1 -p "$NP" 127.0.0.1 2>/dev/null)"
	# a local server: the offset is a small number of seconds
	if [[ "$got" =~ ^[-+]?[0-9]*\.?[0-9]+$ ]] && "$BB" awk -v o="$got" 'BEGIN{exit !(o < 2 && o > -2)}'; then ok
	else fail "sntp -q prints a small offset (got '$got')"; fi
	got="$("$BB" sntp -J -w 2 -r 1 -p "$NP" 127.0.0.1 2>/dev/null)"
	has "sntp -J logs the offset as JSON" "$got" '"offset'
	got="$("$BB" sntp -q -w 0.5 -r 1 -p 9 127.0.0.1 >/dev/null 2>&1; echo $?)"
	[[ "$got" != 0 ]] && ok || fail "sntp with no server must exit non-zero"
fi

# ===================================================================== 27-31
sec "8. ninja (samurai): build, no-op, dry run, tools, failure"
if need 5 ninja; then
	mkdir -p nj && cd nj || exit 2
	cat >build.ninja <<EOF
rule cp
  command = "$BB" cp \$in \$out
rule cat2
  command = "$BB" cat \$in > \$out
build mid.txt: cp src.txt
build out.txt: cat2 mid.txt src.txt
default out.txt
EOF
	printf 'hello\n' >src.txt
	"$BB" ninja >/dev/null 2>&1
	ck "ninja builds the default target" "hello
hello" "$(cat out.txt 2>/dev/null)"
	has "a second ninja run has no work to do" "$("$BB" ninja 2>&1)" "nothing to do"
	rm -f out.txt
	"$BB" ninja -n >/dev/null 2>&1
	ck "ninja -n does not create outputs" "absent" "$([[ -e out.txt ]] && echo present || echo absent)"
	has "ninja -t targets lists out.txt" "$("$BB" ninja -t targets all 2>/dev/null)" "out.txt"
	printf 'rule bad\n  command = "%s" false\nbuild x: bad\n' "$BB" >fail.ninja
	got="$("$BB" ninja -f fail.ninja >/dev/null 2>&1; echo $?)"
	[[ "$got" != 0 ]] && ok || fail "a failing ninja edge must exit non-zero"
	cd "$T" || exit 2
fi

# ===================================================================== 32-34
sec "9. fswatch"
if need 3 fswatch; then
	printf 'init\n' >watched.txt
	("$BB" fswatch --once -T 5 -F json watched.txt >fsw.out 2>/dev/null) &
	FWP=$!
	sleep 0.5
	printf 'changed\n' >>watched.txt
	wait "$FWP"
	ck "fswatch --once exits 0 after an event" "0" "$?"
	has "fswatch -F json emits an event line" "$(cat fsw.out)" '"event"'
	got="$("$BB" fswatch -T 0.5 watched.txt >/dev/null 2>&1; echo $?)"
	ck "fswatch -T with no event exits 3" "3" "$got"
fi

# ===================================================================== 35-37
sec "10. ports and procinfo"
if need 1 ports nc; then
	LP=$((30000 + RANDOM % 20000))
	"$BB" nc -l -p "$LP" </dev/null >/dev/null 2>&1 &
	LPID=$!
	PIDS+=($LPID)
	sleep 0.4
	if [[ "$WIN" = 1 ]]; then
		has "ports -p shows our listener" "$("$BB" ports -p "$LP" 2>/dev/null)" "$LP"
	else
		has "ports -p -F json shows our listener's pid" \
			"$("$BB" ports -p "$LP" -F json 2>/dev/null)" "\"pid\":$LPID"
	fi
fi
if need 2 procinfo; then
	ME="$(ospid $$)"
	got="$("$BB" procinfo -F json "$ME" 2>/dev/null)"
	has "procinfo -F json reports the asked pid" "$got" "\"pid\":$ME"
	# busybox's own shell starts the child, so its parent link is native on
	# every platform (an MSYS2 fork+exec leaves a native child whose parent
	# has already exited, which no tree walk can follow)
	got="$("$BB" sh -c '"$0" sleep 3 & c=$!; "$0" sleep 0.3
		"$0" procinfo --tree -F json $$ | grep -c "\"pid\":$c,"; kill $c' "$BB" 2>/dev/null)"
	ck "procinfo --tree includes a child process" "1" "$got"
fi

# ===================================================================== 38-41
sec "11. semver and codec"
if need 2 semver; then
	ck "semver sort orders prerelease before release" "1.2.3-rc.1
1.2.3
1.10.0" "$("$BB" semver sort 1.10.0 1.2.3 1.2.3-rc.1 2>/dev/null)"
	got="$("$BB" semver satisfies 2.0.0 '^1.2.0' >/dev/null 2>&1; echo $?)"
	ck "semver ^1.2.0 rejects 2.0.0" "1" "$got"
fi
if need 2 codec; then
	ck "codec hmac sha256 matches the RFC 4231-style vector" \
		"f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8" \
		"$("$BB" codec hmac -a sha256 -k key 'The quick brown fox jumps over the lazy dog' 2>/dev/null)"
	has "codec url-parse splits the query into params" \
		"$("$BB" codec url-parse 'https://h.example:8443/p?x=1&y=2' -F json 2>/dev/null)" '"params":{"x":"1","y":"2"}'
fi

# ===================================================================== 42-45
sec "12. gron, sd, toml, dotenv"
if need 1 gron; then
	got="$(printf '{"a":{"b":[1,"x"]}}' | "$BB" gron -m 2>/dev/null | "$BB" gron -u 2>/dev/null | tr -d ' \n')"
	ck "gron | gron -u round-trips JSON" '{"a":{"b":[1,"x"]}}' "$got"
fi
if need 1 sd; then
	printf 'foo bar foo\n' >sd.txt
	"$BB" sd -n 1 foo Q sd.txt 2>/dev/null
	ck "sd -n 1 replaces only the first match" "Q bar foo" "$(cat sd.txt)"
fi
if need 1 toml; then
	printf '[server]\nport = 8080\n' >c.toml
	"$BB" toml -f c.toml --set -g server.port --raw 9090 >/dev/null 2>&1
	ck "toml --set writes and -g reads back" "9090" "$("$BB" toml -f c.toml -g server.port 2>/dev/null)"
fi
if need 1 dotenv; then
	printf 'API_KEY=secret123\n' >.env
	got="$("$BB" dotenv -r 2>/dev/null)"
	case "$got" in *secret123*) fail "dotenv -r leaked a value: $got" ;; *'***'*) ok ;; *) fail "dotenv -r output: $got" ;; esac
fi

# ===================================================================== 46-47
sec "13. sniff: offline pcap decode and filters"
if need 2 sniff && needpy 2; then
	"$PY" - <<'PY'
import struct
def ip_udp(src, dst, sp, dp, payload):
    udp = struct.pack(">HHHH", sp, dp, 8 + len(payload), 0) + payload
    ip = struct.pack(">BBHHHBBH4s4s", 0x45, 0, 20 + len(udp), 1, 0, 64, 17, 0,
                     bytes(src), bytes(dst))
    return ip + udp
eth = b"\x02\0\0\0\0\x01" + b"\x02\0\0\0\0\x02" + b"\x08\x00"
pk = [eth + ip_udp([10,0,0,1], [10,0,0,2], 5353, 9999, b"HELLO-SNIFF"),
      eth + ip_udp([10,0,0,3], [10,0,0,4], 1111, 2222, b"other")]
with open("t.pcap", "wb") as f:
    f.write(struct.pack("<IHHiIII", 0xa1b2c3d4, 2, 4, 0, 0, 65535, 1))
    for i, p in enumerate(pk):
        f.write(struct.pack("<IIII", 1700000000 + i, 0, len(p), len(p)) + p)
PY
	got="$("$BB" sniff -r t.pcap -p 9999 -J 2>/dev/null)"
	ck "sniff -p keeps only the matching packet" "1:1" \
		"$(printf '%s\n' "$got" | grep -c '"event":"packet"'):$(printf '%s\n' "$got" | grep -c '"dst":"10.0.0.2:9999"')"
	got="$("$BB" sniff -r t.pcap -m HELLO -A 2>/dev/null)"
	has "sniff -m matches inside the payload" "$got" "HELLO-SNIFF"
fi

# ===================================================================== 48-50
sec "14. tftp/tftpd over a connected socket (fixed: EISCONN on BSD)"
if [[ "$WIN" = 1 ]]; then
	# tftpd is inetd-style (socket on stdin); an MSYS2 python socket is an
	# emulated one and cannot become a native process's stdin socket
	for _ in 1 2 3; do skip "tftpd socket-on-stdin cannot cross the MSYS2/Win32 boundary"; done
elif need 3 tftp tftpd && needpy 3; then
	mkdir -p tftpdir
	"$PY" -c 'open("big.bin","wb").write(b"ABCD1234"*512)'
	"$PY" - "$BB" "$T/tftpdir" "$T/big.bin" "$T/got.bin" >tftp.log 2>&1 <<'PY'
import socket, subprocess, sys
bb, tdir, src, dst = sys.argv[1:5]
def one(srv_args, cli):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0)); p = s.getsockname()[1]
    srv = subprocess.Popen([bb, "tftpd"] + srv_args + [tdir], stdin=s.fileno(),
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    s.close()
    r = subprocess.run([bb] + [c.replace("{P}", str(p)) for c in cli],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=8)
    try: srv.wait(timeout=3)
    except Exception: srv.kill(); srv.wait()
    print("rc", r.returncode)
one(["-c"], ["tftp", "-p", "-b", "1024", "-l", src, "-r", "big.bin", "127.0.0.1", "{P}"])
one(["-c"], ["tftp", "-g", "-b", "512", "-l", dst, "-r", "big.bin", "127.0.0.1", "{P}"])
one(["-c"], ["tftp", "-g", "-l", dst + ".none", "-r", "missing.bin", "127.0.0.1", "{P}"])
PY
	ck "tftp put lands the file on the server" "4096" "$(wc -c <tftpdir/big.bin 2>/dev/null | tr -d ' ')"
	ck "tftp get round-trips it byte for byte" "0" "$(cmp -s big.bin got.bin; echo $?)"
	ck "tftp get of a missing file fails" "rc 1" "$(sed -n 3p tftp.log)"
fi

echo
echo "new-capabilities: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]
