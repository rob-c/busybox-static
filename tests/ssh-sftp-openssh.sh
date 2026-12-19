#!/usr/bin/env bash
# `busybox ssh HOST --get REMOTE LOCAL` against a STOCK OpenSSH sshd: the
# parallel SFTP download engine (src/networking/ssh_sftp.h).
#
#   tests/ssh-sftp-openssh.sh [BUSYBOX] [--bench] [--linux [--rtt MS]]
#
#   (default)  correctness and stability against a real unprivileged sshd on
#              127.0.0.1 (macOS /usr/sbin/sshd, or OpenSSH 9.9 with --linux):
#              sizes and block edges at 1..8 streams, metadata, LOCAL as a
#              directory, clean failures that never touch LOCAL, a server
#              without sftp, rekey storms from both ends, a stream killed
#              mid-transfer (respawn), a stalled server (watchdog), an
#              interrupted run resumed from LOCAL.part.map, and a remote file
#              that changes during the copy.
#   --bench    also time stock scp/sftp/ssh-cat against --get -j 1/4/8
#   --linux    run inside tests/openssh-ref/Containerfile (Alpine OpenSSH +
#              OpenSSL); BUSYBOX must then be a Linux binary
#   --rtt MS   with --linux: add MS of round-trip delay (tc netem)
set -uo pipefail

BB=""; BENCH=0; LINUX=0; RTT=0
while [[ $# -gt 0 ]]; do
	case "$1" in
	--bench) BENCH=1 ;;
	--linux) LINUX=1 ;;
	--rtt) RTT="${2:?--rtt needs milliseconds}"; shift ;;
	-*) echo "unknown option $1" >&2; exit 2 ;;
	*) BB="$1" ;;
	esac
	shift
done
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $LINUX -eq 1 ]]; then
	BB="${BB:-$ROOT/dist/linux-arm64/bin/busybox}"
	[[ -x "$BB" ]] || { echo "missing Linux busybox: $BB" >&2; exit 2; }
	BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
	IMG=bb-openssh-ref:local
	docker image inspect "$IMG" >/dev/null 2>&1 \
		|| docker build -q -f "$ROOT/tests/openssh-ref/Containerfile" -t "$IMG" "$ROOT/tests/openssh-ref" >/dev/null \
		|| { echo "cannot build $IMG" >&2; exit 2; }
	fwd=()
	[[ $BENCH -eq 1 ]] && fwd+=(--bench)
	[[ $RTT -gt 0 ]] && fwd+=(--rtt "$RTT")
	exec docker run --rm --network none --cap-add NET_ADMIN --shm-size=2g \
		-v "$ROOT/tests:/t:ro" -v "$BB:/bb/busybox:ro" \
		"$IMG" bash /t/ssh-sftp-openssh.sh /bb/busybox ${fwd[@]+"${fwd[@]}"}
fi

BB="${BB:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

SSHD="$(command -v sshd 2>/dev/null || true)"
[[ -z "$SSHD" && -x /usr/sbin/sshd ]] && SSHD=/usr/sbin/sshd
SFTP_SERVER=""
for p in /usr/libexec/sftp-server /usr/lib/ssh/sftp-server /usr/lib/openssh/sftp-server; do
	[[ -x $p ]] && { SFTP_SERVER=$p; break; }
done
for need in "$SSHD" ssh ssh-keygen python3 "$SFTP_SERVER"; do
	if [[ -z "$need" ]] || ! command -v "$need" >/dev/null 2>&1; then
		echo "ssh-sftp-openssh: SKIP (needs OpenSSH sshd + sftp-server, ssh, ssh-keygen, python3)"
		exit 0
	fi
done

WORK="$(mktemp -d)"
SSHD_PIDS=()
cleanup() {
	local p
	for p in "${SSHD_PIDS[@]}"; do kill "$p" 2>/dev/null; done
	[[ $RTT -gt 0 ]] && tc qdisc del dev lo root 2>/dev/null
	rm -rf "$WORK"
}
trap cleanup EXIT
export HOME="$WORK/home"
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
U="$(id -un)"

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1" >&2; }

sha() { python3 -I -c 'import hashlib,sys; h=hashlib.sha256()
with open(sys.argv[1],"rb") as f:
    for b in iter(lambda: f.read(1<<20), b""): h.update(b)
print(h.hexdigest())' "$1"; }
mkrand() { python3 -I -c 'import os,sys
n=int(sys.argv[2]); f=open(sys.argv[1],"wb")
while n>0:
    k=min(n,1<<24); f.write(os.urandom(k)); n-=k' "$1" "$2"; }
fmode() { python3 -I -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o7777))' "$1"; }
fmtime() { python3 -I -c 'import os,sys; print(int(os.stat(sys.argv[1]).st_mtime))' "$1"; }
now() { python3 -c 'import time; print("%.3f" % time.time())'; }

if [[ $RTT -gt 0 ]]; then
	tc qdisc add dev lo root netem delay "$(python3 -c "print($RTT/2)")ms" limit 100000 \
		|| { echo "--rtt needs tc netem (use --linux)" >&2; exit 2; }
	echo "=== loopback RTT now ${RTT} ms (tc netem) ==="
fi

# ---- stock OpenSSH daemons -------------------------------------------------
ssh-keygen -q -t ed25519 -f "$WORK/hostkey" -N '' </dev/null
ssh-keygen -q -t ed25519 -f "$WORK/ident" -N '' </dev/null
cp "$WORK/ident.pub" "$WORK/authorized_keys"; chmod 600 "$WORK/authorized_keys"
freeport() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
# start_sshd NAME EXTRA-CONFIG-LINES: sets PORT_<NAME>
start_sshd() {
	local name=$1 extra=$2 port
	port="$(freeport)"
	cat > "$WORK/sshd_$name.conf" <<EOF
Port $port
ListenAddress 127.0.0.1
HostKey $WORK/hostkey
AuthorizedKeysFile $WORK/authorized_keys
PidFile $WORK/sshd_$name.pid
StrictModes no
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
LogLevel INFO
MaxStartups 128
MaxSessions 128
$extra
EOF
	"$SSHD" -T -f "$WORK/sshd_$name.conf" 2>/dev/null | grep -qi '^usepam ' && echo "UsePAM no" >> "$WORK/sshd_$name.conf"
	"$SSHD" -D -f "$WORK/sshd_$name.conf" -E "$WORK/sshd_$name.log" &
	SSHD_PIDS+=($!)
	for _ in $(seq 1 50); do
		python3 -c "import socket; socket.create_connection(('127.0.0.1',$port),0.2).close()" 2>/dev/null && break
		sleep 0.1
	done
	printf -v "PORT_$name" '%s' "$port"
}
start_sshd main  "Subsystem sftp $SFTP_SERVER"
start_sshd rekey "Subsystem sftp $SFTP_SERVER
RekeyLimit 1M"
start_sshd nosftp ""
echo "=== stock sshd: $("$SSHD" -V 2>&1 | head -1 || true) $(ssh -V 2>&1) ==="
echo "=== busybox: $BB ==="

# orch PID: the busybox orchestrator under a backgrounded `get` subshell
orch() {
	local p
	for _ in $(seq 1 300); do
		p="$(pgrep -P "$1" | head -1)"
		[[ -n "$p" ]] && { echo "$p"; return 0; }
		sleep 0.01
	done
	return 1
}
get() {	# get PORT [opts...] REMOTE LOCAL
	local port=$1; shift
	local n=$#
	local rem=${@:n-1:1} loc=${@:n:1}
	"$BB" ssh -o StrictHostKeyChecking=no -i "$WORK/ident" -p "$port" "${@:1:n-2}" "$U@127.0.0.1" --get "$rem" "$loc"
}

D="$WORK/data"; mkdir -p "$D"

# ---- 1. sizes, block edges, stream counts --------------------------------
echo "--- sizes x streams ---"
MiB=$((1 << 20))
for sz in 0 1 65535 $((255 * 1024)) $((255 * 1024 + 1)) $((MiB)) $((8 * MiB)) $((8 * MiB + 1)) $((37 * MiB + 12345)); do
	mkrand "$D/s$sz" "$sz"
done
for sz in 0 1 65535 $((255 * 1024)) $((255 * 1024 + 1)) $((MiB)) $((8 * MiB)) $((8 * MiB + 1)) $((37 * MiB + 12345)); do
	for j in 1 3 8; do
		rm -f "$WORK/o"
		if get "$PORT_main" -j $j "$D/s$sz" "$WORK/o" 2>"$WORK/err" \
		 && [[ "$(sha "$WORK/o")" == "$(sha "$D/s$sz")" ]] && [[ ! -e "$WORK/o.part" && ! -e "$WORK/o.part.map" ]]; then
			ok "size $sz -j $j"
		else
			fail "size $sz -j $j: $(grep -v known_hosts "$WORK/err" | head -2 | tr '\n' ' ')"
		fi
	done
done
mkrand "$D/big" $((256 * MiB))
rm -f "$WORK/o"
if get "$PORT_main" "$D/big" "$WORK/o" 2>"$WORK/err" && [[ "$(sha "$WORK/o")" == "$(sha "$D/big")" ]]; then
	ok "256 MiB, auto streams"
else
	fail "256 MiB auto: $(grep -v known_hosts "$WORK/err" | head -2)"
fi

# ---- 2. metadata and naming ------------------------------------------------
echo "--- metadata and naming ---"
mkrand "$D/meta file" 300000
chmod 0751 "$D/meta file"
python3 -c 'import os,sys; os.utime(sys.argv[1], (1600000000, 1600000000))' "$D/meta file"
rm -f "$WORK/m"
get "$PORT_main" -j 2 "$D/meta file" "$WORK/m" 2>/dev/null
[[ "$(fmode "$WORK/m")" == "0o751" ]] && ok "mode carried (0751)" || fail "mode: $(fmode "$WORK/m")"
[[ "$(fmtime "$WORK/m")" == "1600000000" ]] && ok "mtime carried" || fail "mtime: $(fmtime "$WORK/m")"
mkdir -p "$WORK/intodir"
if get "$PORT_main" "$D/meta file" "$WORK/intodir" 2>/dev/null && [[ -f "$WORK/intodir/meta file" ]]; then
	ok "LOCAL as a directory keeps the remote name"
else
	fail "LOCAL as a directory"
fi
mkrand "$D/-dash" 1000
rm -f "$WORK/dash"
get "$PORT_main" "$D/-dash" "$WORK/dash" 2>/dev/null && cmp -s "$D/-dash" "$WORK/dash" \
	&& ok "leading-dash name" || fail "leading-dash name"

# ---- 3. clean failures never touch LOCAL ----------------------------------
echo "--- failures ---"
echo keep > "$WORK/keep"
t0=$(now)
if get "$PORT_main" "$D/does-not-exist" "$WORK/keep" 2>"$WORK/err"; then
	fail "missing remote file reported success"
else
	t1=$(now)
	if [[ "$(cat "$WORK/keep")" == keep && ! -e "$WORK/keep.part" ]] && grep -q 'No such file' "$WORK/err" \
	 && python3 -c "import sys; sys.exit(0 if $t1 - $t0 < 5 else 1)"; then
		ok "missing remote: fast clean error, LOCAL untouched, no .part"
	else
		fail "missing remote: $(grep -v known_hosts "$WORK/err" | head -2 | tr '\n' ' ')"
	fi
fi
if get "$PORT_main" "$D" "$WORK/keep" 2>"$WORK/err"; then
	fail "directory as REMOTE reported success"
else
	[[ "$(cat "$WORK/keep")" == keep ]] && ok "directory as REMOTE refused" || fail "directory clobbered LOCAL"
fi
if [[ "$(id -u)" != 0 ]]; then
	mkrand "$D/noperm" 1000; chmod 000 "$D/noperm"
	if get "$PORT_main" "$D/noperm" "$WORK/keep" 2>"$WORK/err"; then
		fail "unreadable remote reported success"
	else
		grep -qi 'denied' "$WORK/err" && [[ "$(cat "$WORK/keep")" == keep ]] \
			&& ok "unreadable remote: permission error" || fail "unreadable: $(head -2 "$WORK/err")"
	fi
	chmod 600 "$D/noperm"
fi
# a server with no sftp subsystem: falls back to the fetch subsystem, which a
# stock server does not have either -> a clean refusal, not a hang
if timeout 30 "$BB" ssh -o StrictHostKeyChecking=no -i "$WORK/ident" -p "$PORT_nosftp" "$U@127.0.0.1" \
	--get "$D/s1" "$WORK/keep" 2>"$WORK/err"; then
	fail "no-sftp server reported success"
else
	rc=$?
	[[ $rc -ne 124 ]] && grep -q 'refused' "$WORK/err" && [[ "$(cat "$WORK/keep")" == keep ]] \
		&& ok "server without sftp: clean refusal (rc $rc)" \
		|| fail "no-sftp server: rc $rc $(grep -v known_hosts "$WORK/err" | head -2 | tr '\n' ' ')"
fi

# ---- 4. rekey storms: the server rekeys every 1 MiB, then the client too --
echo "--- rekeys ---"
mkrand "$D/r64" $((64 * MiB))
for side in server client; do
	extra=(); [[ $side == client ]] && extra=(-o RekeyLimit=1M)
	rm -f "$WORK/r"
	if get "$PORT_rekey" -j 2 ${extra[@]+"${extra[@]}"} "$D/r64" "$WORK/r" 2>"$WORK/err" \
	 && [[ "$(sha "$WORK/r")" == "$(sha "$D/r64")" ]]; then
		ok "64 MiB through ~64 rekeys ($side + server initiated)"
	else
		fail "rekey ($side): $(grep -v known_hosts "$WORK/err" | head -2 | tr '\n' ' ')"
	fi
done

# ---- 5. a stream killed mid-transfer is respawned -------------------------
echo "--- stability ---"
BIGSHA="$(sha "$D/big")"
rm -f "$WORK/k" "$WORK/k.part" "$WORK/k.part.map"
# RateLimit (256 MiB at 128 MiB/s, ~2 s) keeps every stream busy long
# enough for the kill to land mid-transfer on any machine
get "$PORT_main" -j 4 -v -o RateLimit=128M "$D/big" "$WORK/k" 2>"$WORK/kerr" &
gp=$!
bbp="$(orch $gp)"
victim=""
sleep 0.5
victim="$(pgrep -P "$bbp" | sed -n 2p)"
[[ -n "$victim" ]] && kill -9 "$victim"
wait $gp; rc=$?
if [[ $rc -eq 0 && "$(sha "$WORK/k")" == "$BIGSHA" ]]; then
	ok "worker killed with SIGKILL mid-transfer: respawned, file intact"
else
	fail "killed worker: rc $rc $(grep -v 'known_hosts\|<-\|->\|hdr' "$WORK/kerr" | tail -3 | tr '\n' ' ')"
fi
grep -q 'respawn' "$WORK/kerr" && ok "  (respawn was exercised)" || fail "the killed stream was not respawned"

# stalled server: SIGSTOP one sftp-server; the watchdog reconnects
if command -v pgrep >/dev/null; then
	rm -f "$WORK/st"
	get "$PORT_main" -j 3 -o StallTimeout=2 -o RateLimit=96M "$D/big" "$WORK/st" 2>"$WORK/sterr" &
	gp=$!
	stopped=""
	# wait for all three streams (the transfer phase), then freeze the newest
	for _ in $(seq 1 300); do
		if [[ "$(pgrep -f "^$SFTP_SERVER" | wc -l)" -ge 3 ]]; then
			stopped="$(pgrep -n -f "^$SFTP_SERVER")"
			break
		fi
		sleep 0.01
	done
	[[ -n "$stopped" ]] && kill -STOP "$stopped"
	wait $gp; rc=$?
	[[ -n "$stopped" ]] && kill -CONT "$stopped" 2>/dev/null && kill "$stopped" 2>/dev/null
	if [[ $rc -eq 0 && "$(sha "$WORK/st")" == "$BIGSHA" ]]; then
		grep -q 'no progress' "$WORK/sterr" && ok "stalled sftp-server: watchdog reconnected, file intact" \
			|| fail "stalled sftp-server: the watchdog never fired"
	else
		fail "stall: rc $rc $(grep -v known_hosts "$WORK/sterr" | tail -3 | tr '\n' ' ')"
	fi
fi

# interrupted run (SIGINT) resumes from LOCAL.part.map
rm -f "$WORK/i" "$WORK/i.part" "$WORK/i.part.map"
mkrand "$D/huge" $((256 * MiB))
get "$PORT_main" -j 2 -o RateLimit=64M "$D/huge" "$WORK/i" 2>"$WORK/ierr" &
gp=$!
for _ in $(seq 1 400); do
	python3 -c 'import os,sys; sys.exit(0 if os.path.exists(sys.argv[1]) and os.path.getsize(sys.argv[1])>0 else 1)' "$WORK/i.part" && break
	sleep 0.01
done
bbp="$(orch $gp)"
sleep 1
kill -INT "$bbp"; wait $gp; rc=$?
if [[ $rc -ne 0 && -e "$WORK/i.part" && -e "$WORK/i.part.map" && ! -e "$WORK/i" ]]; then
	ok "SIGINT: exit $rc, LOCAL absent, .part + .part.map kept"
	if get "$PORT_main" -j 2 -v "$D/huge" "$WORK/i" 2>"$WORK/ierr2" && [[ "$(sha "$WORK/i")" == "$(sha "$D/huge")" ]]; then
		grep -q 'resuming' "$WORK/ierr2" && ok "rerun resumed from the map and finished intact" \
			|| fail "rerun finished but did not resume"
	else
		fail "resume run: $(grep -v known_hosts "$WORK/ierr2" | tail -2 | tr '\n' ' ')"
	fi
else
	fail "SIGINT: rc $rc part=$(ls "$WORK"/i* 2>/dev/null | tr '\n' ' ')"
fi
[[ ! -e "$WORK/i.part" && ! -e "$WORK/i.part.map" ]] && ok "no .part/.part.map left after success" \
	|| fail "leftover .part files"

# a remote file that changes during the copy is refused, never installed
cp "$D/huge" "$D/moving"
rm -f "$WORK/mv"
get "$PORT_main" -j 1 -o RateLimit=64M "$D/moving" "$WORK/mv" 2>"$WORK/mverr" &
gp=$!
sleep 1
python3 -c 'import os,sys; os.utime(sys.argv[1], (1, 1))' "$D/moving"
wait $gp; rc=$?
if [[ $rc -ne 0 && ! -e "$WORK/mv" ]] && grep -q 'changed' "$WORK/mverr"; then
	ok "remote changed mid-copy: refused, LOCAL not created"
else
	fail "changed file: rc $rc $(grep -v known_hosts "$WORK/mverr" | tail -2 | tr '\n' ' ')"
fi
[[ ! -e "$WORK/mv.part" ]] && ok "changed file: .part discarded" || fail ".part kept after a change"

# RateLimit holds: 64 MiB at 32 MiB/s takes ~2 s, not ~0.1 s
t0=$(now)
get "$PORT_main" -j 4 -o RateLimit=32M "$D/r64" "$WORK/rl" 2>/dev/null; rc=$?
t1=$(now)
if [[ $rc -eq 0 ]] && cmp -s "$D/r64" "$WORK/rl" && python3 -c "import sys; d=$t1-$t0; sys.exit(0 if 1.6 < d < 4 else 1)"; then
	ok "RateLimit=32M: 64 MiB in $(python3 -c "print('%.2f' % ($t1-$t0))") s"
else
	fail "RateLimit: rc $rc in $(python3 -c "print('%.2f' % ($t1-$t0))") s"
fi

# no stray worker processes
sleep 0.2
if pgrep -f "$BB ssh" >/dev/null 2>&1; then fail "stray busybox ssh processes"; else ok "no stray workers"; fi

# ---- 6. bench ------------------------------------------------------------
if [[ $BENCH -eq 1 ]]; then
	echo "--- bench: 256 MiB GET, best of 3 ---"
	O=(-F /dev/null -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -i "$WORK/ident")
	bt() {
		local name=$1; shift; local best=999 i s e
		for i in 1 2 3; do
			rm -f "$WORK/b"
			s=$(now); "$@" >/dev/null 2>&1; e=$(now)
			best=$(python3 -c "print(min($best, $e - $s))")
		done
		[[ "$(sha "$WORK/b")" == "$BIGSHA" ]] || name="$name (BAD COPY)"
		printf '  %-32s %6.2fs %7.0f MB/s\n' "$name" "$best" "$(python3 -c "print(256/$best)")"
		echo "$name $best" >> "$WORK/bench.results"
	}
	bt "openssh scp -O"    scp -q -O "${O[@]}" -P "$PORT_main" "$U@127.0.0.1:$D/big" "$WORK/b"
	bt "openssh sftp"      scp -q -s "${O[@]}" -P "$PORT_main" "$U@127.0.0.1:$D/big" "$WORK/b"
	bt "openssh ssh cat"   sh -c "ssh ${O[*]} -p $PORT_main $U@127.0.0.1 cat '$D/big' > '$WORK/b'"
	for j in 1 4 8; do
		bt "busybox ssh --get -j $j" get "$PORT_main" -j $j "$D/big" "$WORK/b"
	done
fi

echo "=== ssh-sftp-openssh: $PASS passed, $FAIL failed ==="
[[ $FAIL -eq 0 ]]
