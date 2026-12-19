#!/bin/bash
# Measure networking-layer and ssh-component latency against the real
# alternatives on this machine ("best in class" = the system's own stack).
#
#   ./scripts/bench-net-latency.sh [busybox] [--only PATTERN] [--runs N]
#
# Sections (each timed with build/bench-driver: posix_spawn + CLOCK_UPTIME_RAW,
# min/p50/p95 in ms, warmups excluded, child stdout discarded):
#
#   ssh-full     one whole session: connect + kex + auth + exec `true` + exit
#                  ours->ours      busybox ssh -> busybox sshd
#                  system->ours    /usr/bin/ssh -> busybox sshd
#                  ours->system    busybox ssh -> /usr/sbin/sshd
#                  system->system  /usr/bin/ssh -> /usr/sbin/sshd   (the bar)
#   tls-full     one whole HTTPS fetch of a small file over loopback
#                  ours            busybox curl (vendored Mbed TLS)
#                  system          /usr/bin/curl (LibreSSL)          (the bar)
#   callback     dial/catch connect-back: PSK-TLS handshake + exec `true`
#                  ours            busybox dial -> busybox catch -L
#                  bar             ssh-full ours->ours (same job: one
#                                  encrypted session + one exec, minus DNS/certs)
#
# Loopback only, no DNS, no network. Skipped sections print SKIP lines
# (missing /usr/sbin/sshd, python3, etc.).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[ -x "$BB" ] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
DRIVER="$ROOT/build/bench-driver"
[ -x "$DRIVER" ] || { echo "missing $DRIVER (see scripts/bench-darwin.sh)" >&2; exit 2; }
SYS_SSH=/usr/bin/ssh
SYS_SSHD=/usr/sbin/sshd
SYS_CURL=/usr/bin/curl

ONLY=""
RUNS=30
WARM=5
while [ $# -gt 1 ]; do
	case "$2" in
	--only) ONLY="${3:-}"; shift 2 ;;
	--only=*) ONLY="${2#*=}"; shift ;;
	--runs) RUNS="${3:-30}"; shift 2 ;;
	--runs=*) RUNS="${2#*=}"; shift ;;
	*) shift ;;
	esac
done
want() { [ -z "$ONLY" ] || [[ "$1" == *"$ONLY"* ]]; }

TMP="$(mktemp -d)"
cleanup() {
	[ -n "${CATCH_PID:-}" ] && kill "$CATCH_PID" 2>/dev/null
	[ -n "${PYTLS_PID:-}" ] && kill "$PYTLS_PID" 2>/dev/null
	[ -n "${OUR_SSHD_PID:-}" ] && kill "$OUR_SSHD_PID" 2>/dev/null
	[ -n "${SYS_SSHD_PID:-}" ] && kill "$SYS_SSHD_PID" 2>/dev/null
	rm -rf "$TMP"
}
trap cleanup EXIT
cd "$TMP"

mkdir -p home/.ssh
export HOME="$TMP/home"
ssh-keygen -q -t ed25519 -N '' -f ident 2>/dev/null
cp ident.pub authorized_keys

PORT=$((24000 + RANDOM % 4000))
freeport() {
	while "$BB" nc -z 127.0.0.1 "$PORT" >/dev/null 2>&1; do PORT=$((PORT + 1)); done
}

# bench label cmd... : run bench-driver, print "label  min/p50/p95/max"
bench() {
	local label="$1"; shift
	[ $# -ge 1 ] || { echo "$label  SKIP"; return; }
	local out
	out="$("$DRIVER" --stdout /dev/null "$RUNS" "$WARM" "$@" 2>/dev/null)" \
		|| { echo "$label  DRIVER-FAILED ($*)"; return; }
	[ -n "$out" ] || { echo "$label  DRIVER-EMPTY"; return; }
	local min p50 p95
	eval "$(echo "$out" | awk '
		{for (i = 1; i <= NF; i++) {
			if ($i ~ /^min=/) min=substr($i, 5)
			if ($i ~ /^p50=/) p50=substr($i, 5)
			if ($i ~ /^p95=/) p95=substr($i, 5)
		}}
		END {printf "min=%s p50=%s p95=%s", min, p50, p95}')"
	printf '%-28s %8s %8s %8s  (ms, n=%d)\n' \
		"$label" "$min" "$p50" "$p95" "$RUNS"
}

section() { echo; echo "## $1"; }

# ---------------------------------------------------------------- ssh-full
if want ssh-full; then
	section "ssh-full: connect + kex + publickey auth + exec true + exit"
	SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)

	freeport; OP=$PORT
	"$BB" sshd -p "$OP" -b 127.0.0.1 -a "$TMP/authorized_keys" >our_sshd.log 2>&1 &
	OUR_SSHD_PID=$!
	for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$OP" 2>/dev/null && break; sleep 0.1; done
	# one warmup session so host-key auto-generation is off the clock
	HOME="$TMP/home" "$BB" ssh -i "$TMP/ident" -p "$OP" "${SSH_OPTS[@]}" user@127.0.0.1 true >/dev/null 2>&1

	# probe both pairings: only bench sessions that actually succeed
	if [ "$("$BB" ssh -i "$TMP/ident" -p "$OP" "${SSH_OPTS[@]}" user@127.0.0.1 'echo P1' 2>/dev/null)" = "P1" ]; then
		bench "ours->ours" "$BB" ssh -i "$TMP/ident" -p "$OP" "${SSH_OPTS[@]}" user@127.0.0.1 true
	else
		echo "ours->ours  SKIP (session probe failed)"
	fi
	if [ -x "$SYS_SSH" ] \
	 && [ "$("$SYS_SSH" -i "$TMP/ident" -p "$OP" "${SSH_OPTS[@]}" user@127.0.0.1 'echo P2' 2>/dev/null)" = "P2" ]; then
		bench "system->ours" "$SYS_SSH" -i "$TMP/ident" -p "$OP" "${SSH_OPTS[@]}" user@127.0.0.1 true
	else
		echo "system->ours  SKIP (session probe failed)"
	fi

	if [ -x "$SYS_SSHD" ]; then
		# the system sshd checks accounts (ours does not): use the REAL user, or
	# the measurement quietly becomes an auth-failure path
	SU="$(id -un)"
	freeport; SP=$PORT
		"$SYS_SSHD" -f /dev/null -p "$SP" -h "$TMP/ident" -o ListenAddress=127.0.0.1 \
			-o UsePAM=no -o StrictModes=no -o AuthorizedKeysFile="$TMP/authorized_keys" \
			-o PasswordAuthentication=no \
			>sys_sshd.log 2>&1
		for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$SP" 2>/dev/null && break; sleep 0.1; done
		SYS_SSHD_PID=$(pgrep -f "sshd.*-p $SP" | head -1)
		# one probe: only bench pairings whose session actually succeeds
		if HOME="$TMP/home" "$BB" ssh -i "$TMP/ident" -p "$SP" "${SSH_OPTS[@]}" "$SU@127.0.0.1" true >/dev/null 2>&1; then
			bench "ours->system" "$BB" ssh -i "$TMP/ident" -p "$SP" "${SSH_OPTS[@]}" "$SU@127.0.0.1" true
			[ -x "$SYS_SSH" ] && bench "system->system (the bar)" "$SYS_SSH" -i "$TMP/ident" -p "$SP" "${SSH_OPTS[@]}" "$SU@127.0.0.1" true
		else
			echo "ours->system  SKIP (session probe failed)"
			echo "system->system (the bar)  SKIP (session probe failed)"
		fi
	fi
fi

# ---------------------------------------------------------------- ssh-copy
if want ssh-copy; then
	section "ssh-copy: file copies over ssh vs scp (the bar)"

	# Copy latency/throughput through the ssh component. Small file = the
	# whole session cost dominates (same key type both ends); bulk = pure
	# channel + cipher throughput. Every pairing is success-probed with a
	# digest check before it is timed: a failed copy must never look fast.
	freeport; COP=$PORT
	"$BB" sshd -p "$COP" -b 127.0.0.1 -a "$TMP/authorized_keys" >copy_sshd.log 2>&1 &
	COPY_OUR_PID=$!
	for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$COP" 2>/dev/null && break; sleep 0.1; done
	# host-key auto-generation off the clock
	HOME="$TMP/home" "$BB" ssh -i "$TMP/ident" -p "$COP" -o StrictHostKeyChecking=no user@127.0.0.1 true >/dev/null 2>&1

	SU="$(id -un)"
	SYSSCP_SSHD=""
	if [ -x "$SYS_SSHD" ]; then
		freeport; CSP=$PORT
		"$SYS_SSHD" -f /dev/null -p "$CSP" -h "$TMP/ident" -o ListenAddress=127.0.0.1 \
			-o UsePAM=no -o StrictModes=no -o AuthorizedKeysFile="$TMP/authorized_keys" \
			-o PasswordAuthentication=no >copy_sys_sshd.log 2>&1
		for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$CSP" 2>/dev/null && break; sleep 0.1; done
		SYSSCP_SSHD_PID=$(pgrep -f "sshd.*-p $CSP" | head -1)
		[ -n "$SYSSCP_SSHD_PID" ] && SYSSCP_SSHD=1
	fi

	dd if=/dev/urandom of=small.bin bs=1024 count=1 status=none
	dd if=/dev/urandom of=bulk64.bin bs=1048576 count=64 status=none
	BULK_MB=64
	COPY_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
	SYS_SCP=/usr/bin/scp
	[ -x "$SYS_SCP" ] || SYS_SCP=""
	SCP=("$SYS_SCP" -O -i "$TMP/ident")
	CPY_PIDS=("$COPY_OUR_PID")

	digest() { "$BB" sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
	probe() {	# probe OUT_FILE EXPECT_FILE CMD... ; copies must produce identical bytes
		local label="$1" expect="$2"; shift 2
		local ok=1
		rm -f "$label"
		"$@" >/dev/null 2>&1 || ok=0
		[ -f "$label" ] || ok=0
		[ "$(digest "$expect")" = "$(digest "$label")" ] || ok=0
		[ "$ok" = 1 ]
	}

	# --- small file: ours --put/--get vs scp --------------------------------
	rm -f s_put.bin s_get.bin
	if probe s_put.bin small.bin \
		"$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --put small.bin "$TMP/s_put.bin" \
		&& rm -f s_put.bin; then
		bench "put 1KiB ours->ours" "$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --put small.bin "$TMP/s_put.bin"
	else
		echo "put 1KiB ours->ours  SKIP (probe failed)"
	fi
	if probe s_get.bin small.bin \
		"$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --get "$TMP/small.bin" s_get.bin; then
		bench "get 1KiB ours->ours" "$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --get "$TMP/small.bin" s_get.bin
	else
		echo "get 1KiB ours->ours  SKIP (probe failed)"
	fi
	if [ -n "$SCP" ]; then
		if probe sys_put.bin small.bin \
			"${SCP[@]}" -P "$COP" "${COPY_OPTS[@]}" small.bin user@127.0.0.1:"$TMP/sys_put.bin"; then
			bench "put 1KiB scp->ours" "${SCP[@]}" -P "$COP" "${COPY_OPTS[@]}" small.bin user@127.0.0.1:"$TMP/sys_put.bin"
		else
			echo "put 1KiB scp->ours  SKIP (probe failed)"
		fi
	fi
	if [ -n "$SYSSCP_SSHD" ] && [ -n "$SCP" ]; then
		if probe sys2_put.bin small.bin \
			"${SCP[@]}" -P "$CSP" "${COPY_OPTS[@]}" small.bin "$SU@127.0.0.1:$TMP/sys2_put.bin"; then
			bench "put 1KiB scp->system (bar)" "${SCP[@]}" -P "$CSP" "${COPY_OPTS[@]}" small.bin "$SU@127.0.0.1:$TMP/sys2_put.bin"
		else
			echo "put 1KiB scp->system (bar)  SKIP (probe failed)"
		fi
	fi

	# --- bulk 64 MiB: throughput -------------------------------------------
	MBPS() { awk -v mb="$BULK_MB" '{printf "%8.1f MB/s", mb / ($1 / 1000)}'; }
	bulk_run() {	# bulk_run LABEL STDIN_CMD_OR_PATH -- CMD...
		local label="$1" stdin="$2"; shift 3
		local out t0 t1
		rm -f bulk.out
		if [ "$stdin" = "-" ]; then
			out="$("$DRIVER" --stdin "$TMP/bulk64.bin" "$RUNS" 2 "$@" 2>/dev/null)"
		else
			out="$("$DRIVER" --stdout /dev/null "$RUNS" 2 "$@" 2>/dev/null)"
		fi
		local p50
		p50=$(echo "$out" | awk '{for (i = 1; i <= NF; i++) if ($i ~ /^p50=/) print substr($i, 5)}')
		if [ -z "$p50" ]; then
			echo "$label  DRIVER-FAILED"
			return
		fi
		printf '%-28s %8.1f MB/s  (p50 %s ms, n=%d)\n' "$label" \
			"$(awk -v mb="$BULK_MB" -v t="$p50" 'BEGIN {print mb / (t / 1000)}')" "$p50" "$RUNS"
	}

	if probe bulk.out bulk64.bin \
		"$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --put bulk64.bin "$TMP/bulk.out" \
		&& rm -f bulk.out; then
		bulk_run "put 64MiB ours --put" - -- "$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --put bulk64.bin "$TMP/bulk.out"
	else
		echo "put 64MiB ours --put  SKIP (probe failed)"
	fi
	if probe bulk.out bulk64.bin \
		"$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --get "$TMP/bulk64.bin" bulk.out; then
		bulk_run "get 64MiB ours --get" none -- "$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" user@127.0.0.1 --get "$TMP/bulk64.bin" bulk.out
	else
		echo "get 64MiB ours --get  SKIP (probe failed)"
	fi
	rm -f bulk.out
	if "$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" -T user@127.0.0.1 "cat > $TMP/bulk.out" <bulk64.bin \
		&& [ "$(digest bulk.out)" = "$(digest bulk64.bin)" ] && rm -f bulk.out; then
		bulk_run "cat 64MiB ours" - -- env HOME="$TMP/home" "$BB" ssh -i "$TMP/ident" -p "$COP" "${COPY_OPTS[@]}" -T user@127.0.0.1 "cat > $TMP/bulk.out"
	else
		echo "cat 64MiB ours  SKIP (probe failed)"
	fi
	if [ -n "$SYSSCP_SSHD" ]; then
		# the last bulk pairing: system ssh + 'cat >f' against the system
		# sshd - the pipeline copy case, for completeness against ours
		rm -f "$TMP/bulk.out"
		if "$SYS_SSH" -i "$TMP/ident" -p "$CSP" "${COPY_OPTS[@]}" -T "$SU@127.0.0.1" "cat > $TMP/bulk.out" <bulk64.bin \
			&& [ "$(digest "$TMP/bulk.out")" = "$(digest bulk64.bin)" ]; then
			bulk_run "cat 64MiB system" - -- "$SYS_SSH" -i "$TMP/ident" -p "$CSP" "${COPY_OPTS[@]}" -T "$SU@127.0.0.1" "cat > $TMP/bulk.out"
		else
			echo "cat 64MiB system  SKIP (probe failed)"
		fi
		rm -f "$TMP/bulk.out"
	fi
	if [ -n "$SCP" ]; then
		if probe bulk.out bulk64.bin \
			"${SCP[@]}" -P "$COP" "${COPY_OPTS[@]}" bulk64.bin user@127.0.0.1:"$TMP/bulk.out" \
			&& rm -f bulk.out; then
			bulk_run "put 64MiB scp->ours" none -- "${SCP[@]}" -P "$COP" "${COPY_OPTS[@]}" bulk64.bin user@127.0.0.1:"$TMP/bulk.out"
		else
			echo "put 64MiB scp->ours  SKIP (probe failed)"
		fi
	fi
	if [ -n "$SYSSCP_SSHD" ] && [ -n "$SCP" ]; then
		if probe bulk.out bulk64.bin \
			"${SCP[@]}" -P "$CSP" "${COPY_OPTS[@]}" bulk64.bin "$SU@127.0.0.1:$TMP/bulk.out" \
			&& rm -f bulk.out; then
			bulk_run "put 64MiB scp->system (bar)" none -- "${SCP[@]}" -P "$CSP" "${COPY_OPTS[@]}" bulk64.bin "$SU@127.0.0.1:$TMP/bulk.out"
		else
			echo "put 64MiB scp->system (bar)  SKIP (probe failed)"
		fi
		if probe bulk.out bulk64.bin \
			"${SCP[@]}" -P "$CSP" "${COPY_OPTS[@]}" "$SU@127.0.0.1:$TMP/bulk64.bin" bulk.out \
			&& rm -f bulk.out; then
			bulk_run "get 64MiB scp->system (bar)" none -- "${SCP[@]}" -P "$CSP" "${COPY_OPTS[@]}" "$SU@127.0.0.1:$TMP/bulk64.bin" bulk.out
		else
			echo "get 64MiB scp->system (bar)  SKIP (probe failed)"
		fi
	fi
	cleanup_copy() {
		kill "$COPY_OUR_PID" 2>/dev/null
		[ -n "$SYSSCP_SSHD_PID" ] && kill "$SYSSCP_SSHD_PID" 2>/dev/null
	}
	cleanup_copy
fi

# ---------------------------------------------------------------- ssh-rtt
if want ssh-rtt; then
	section "ssh-rtt: one byte through a live session and back (keystroke echo)"

	# A live-session keystroke round trip: spawn `ssh host cat` once, warm it,
	# then push single bytes through stdin and time each echo. This is the
	# metric a terminal user feels; a fast full session says nothing about
	# per-keystroke latency (which Nagle, poll granularity and buffering
	# would otherwise hide behind the session setup).
	rtt_bench() {	# rtt_bench LABEL SSH_BIN PORT USER
		local label="$1" bin="$2" port="$3" user="$4"
		local out
		out=$(python3 - "$bin" "$port" "$user" "$HOME" "$TMP/ident" <<'PY'
import os, subprocess, sys, time
bin_, port, user, home, ident = sys.argv[1:6]
cmd = [bin_]
# a busybox multi-call binary needs the applet name; /usr/bin/ssh does not
if os.path.basename(bin_) == "busybox":
    cmd.append("ssh")
cmd += ["-i", ident, "-p", port,
        "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null",
        "-o", "BatchMode=yes", user + "@127.0.0.1", "cat"]
env = dict(os.environ, HOME=home)
p = None
try:
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, env=env)
except FileNotFoundError:
    sys.exit(0)

def once():
    t0 = time.monotonic()
    p.stdin.write(b"x")
    p.stdin.flush()
    c = p.stdout.read(1)
    return (time.monotonic() - t0) * 1000 if c == b"x" else None

if once() is None:		# warm-up byte: proves the session is live
    p.kill()
    sys.exit(0)
ts = []
for _ in range(60):
    dt = once()
    if dt is not None:
        ts.append(dt)
p.kill()
ts.sort()
if ts:
    print(f"{ts[0]:.2f} {ts[len(ts)//2]:.2f} {ts[int(len(ts)*0.95)]:.2f}")
PY
)
		if [ -n "$out" ]; then
			printf '%-28s %8s %8s %8s  (ms, per-keystroke)\n' \
				"$label" $out
		else
			echo "$label  SKIP (session probe failed)"
		fi
	}

	if [ -n "${OP:-}" ]; then
		rtt_bench "ours->ours" "$BB" "$OP" user
		[ -x "$SYS_SSH" ] && rtt_bench "system->ours" "$SYS_SSH" "$OP" user
	fi
	if [ -n "${SP:-}" ]; then
		[ -x "$SYS_SSH" ] && rtt_bench "system->system (the bar)" "$SYS_SSH" "$SP" "$(id -un)"
	fi
fi

# ---------------------------------------------------------------- tls-full
if want tls-full; then
	section "tls-full: HTTPS GET of a 16-byte file over loopback"
	PY=python3
	for cand in python3 /Users/rcurrie/miniconda3/bin/python3 \
		/opt/homebrew/bin/python3 /usr/local/bin/python3; do
		if command -v "$cand" >/dev/null 2>&1 \
		 && "$cand" -c 'import cryptography' 2>/dev/null; then
			PY="$(command -v "$cand")"
			break
		fi
	done
	if "$PY" -c 'import cryptography' 2>/dev/null; then
		"$PY" - <<'EOF'
from datetime import datetime, timedelta, timezone
import ipaddress
from cryptography import x509
from cryptography.x509.oid import NameOID
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "127.0.0.1")])
now = datetime.now(timezone.utc)
cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name)
        .public_key(key.public_key()).serial_number(x509.random_serial_number())
        .not_valid_before(now).not_valid_after(now + timedelta(days=2))
        .add_extension(x509.SubjectAlternativeName(
            [x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]), critical=False)
        .sign(key, hashes.SHA256()))
open("tlskey", "wb").write(key.private_bytes(
    serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
    serialization.NoEncryption()))
open("tlscert.pem", "wb").write(cert.public_bytes(serialization.Encoding.PEM))
EOF
		if [ -f tlscert.pem ]; then
			:
		else
			echo "tls  SKIP (cert generation failed)"
		fi
	fi
	if [ -f tlscert.pem ]; then
			freeport; TP=$PORT
			"$PY" - "$TP" "$TMP/tlscert.pem" "$TMP/tlskey" >pytls.log 2>&1 <<'EOF' &
import http.server, ssl, sys, threading
port, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", "16")
        self.end_headers()
        self.wfile.write(b"0123456789abcdef")
    def log_message(self, *a):
        pass
srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
EOF
			PYTLS_PID=$!
			for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$TP" 2>/dev/null && break; sleep 0.1; done
			if [ "$("$BB" curl -sS --cacert "$TMP/tlscert.pem" "https://127.0.0.1:$TP/x" 2>/dev/null)" = "0123456789abcdef" ]; then
				bench "ours (mbedtls)" "$BB" curl -sS --cacert "$TMP/tlscert.pem" -o /dev/null "https://127.0.0.1:$TP/x"
			else
				echo "ours (mbedtls)  SKIP (fetch probe failed)"
			fi
			if [ -x "$SYS_CURL" ] \
			 && [ "$("$SYS_CURL" -sS --cacert "$TMP/tlscert.pem" "https://127.0.0.1:$TP/x" 2>/dev/null)" = "0123456789abcdef" ]; then
				bench "system (the bar)" "$SYS_CURL" -sS --cacert "$TMP/tlscert.pem" -o /dev/null "https://127.0.0.1:$TP/x"
			else
				echo "system (the bar)  SKIP (fetch probe failed)"
			fi
	fi
fi

# ---------------------------------------------------------------- callback
if want callback; then
	section "callback: dial -> catch -L connect-back session (PSK-TLS + exec true)"
	freeport; CP=$PORT
	KEY="bench-$$"
	"$BB" catch -L -p "$CP" -k "$KEY" >catch.log 2>&1 </dev/null &
	CATCH_PID=$!
	for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$CP" 2>/dev/null && break; sleep 0.1; done
	# probe: the payload's exit status must come back through the bridge
	if "$BB" dial -T -k "$KEY" 127.0.0.1:$CP true >/dev/null 2>&1; then
		bench "ours (dial+catch)" "$BB" dial -T -k "$KEY" 127.0.0.1:$CP true
	else
		echo "ours (dial+catch)  SKIP (callback probe failed)"
	fi
fi

echo
echo "binary: $BB ($(date))"
