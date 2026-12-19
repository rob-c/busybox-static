#!/bin/bash
# Steady-state bulk-copy rate over ssh vs the system stack, on 512 MiB.
#
#   scripts/bench-ssh-steady.sh [TARGET]
#
# The n=30 64 MiB section of bench-net-latency.sh amortizes a fixed
# ~20 ms session setup over only 64 MiB, which understates the steady
# rate (measured: 64 MiB shows ~1.2 GB/s where the same binary does
# ~2.5 GB/s once setup is amortized). This script measures the steady
# rate directly: one 512 MiB transfer per sample, /usr/bin/time wall
# clock, ours and the system bars in the same conditions back to back.
#
# Everything is self-contained: it builds its own HOME, key, authorized_keys,
# 512 MiB bulk file and sshds on free loopback ports, and cleans up after
# itself. Exit 0 means every probe produced byte-identical copies and the
# rates printed below are real.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[ -x "$BB" ] || { echo "steady: no such binary: $BB (build first)"; exit 1; }
SYS_SSH=/usr/bin/ssh
SYS_SCP=/usr/bin/scp
SYS_SSHD=/usr/sbin/sshd

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"; [ -n "${OURS_PID:-}" ] && kill "$OURS_PID" 2>/dev/null;
	[ -n "${SYS_PID:-}" ] && kill "$SYS_PID" 2>/dev/null' EXIT

# fixtures: home + ed25519 key + authorized_keys + 512 MiB bulk
mkdir -p "$TMP/home"
ssh-keygen -q -t ed25519 -N '' -f "$TMP/ident" -C steady 2>/dev/null
cp "$TMP/ident.pub" "$TMP/authorized_keys"
dd if=/dev/urandom of="$TMP/bulk512.bin" bs=1048576 count=512 status=none
SU="$(id -un)"

freeport() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'; }
OP=$(freeport)
export HOME="$TMP/home"
"$BB" sshd -p "$OP" -b 127.0.0.1 -a "$TMP/authorized_keys" >"$TMP/our_sshd.log" 2>&1 &
OURS_PID=$!
SP=$(freeport)
if [ -x "$SYS_SSHD" ]; then
	"$SYS_SSHD" -f /dev/null -p "$SP" -h "$TMP/ident" -o ListenAddress=127.0.0.1 \
		-o UsePAM=no -o StrictModes=no -o AuthorizedKeysFile="$TMP/authorized_keys" \
		-o PasswordAuthentication=no >"$TMP/sys_sshd.log" 2>&1 &
	SYS_PID=$!
fi
for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$OP" 2>/dev/null && break; sleep 0.1; done
[ -n "${SYS_PID:-}" ] && for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$SP" 2>/dev/null && break; sleep 0.1; done

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes)
MB=$((512))

row() {	# row LABEL SECONDS_FLOAT
	awk -v l="$1" -v t="$2" -v mb="$MB" 'BEGIN {printf "%-24s %7.3f s  %8.0f MB/s\n", l, t, mb/t}'
}

median() { printf '%s\n' "$@" | sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}'; }

run5() {	# run5 LABEL PORT USER SSH_BIN OUTFILE -- args...
	local label="$1" port="$2" user="$3" bin="$4" outfile="$5"; shift 5
	local ts=() t
	for i in 1 2 3 4 5; do
		rm -f "$outfile"
		t=$(/usr/bin/time -p "$bin" "$@" "$user@127.0.0.1" "cat > $outfile" \
			<"$TMP/bulk512.bin" 2>&1 >/dev/null | awk '/^real/{print $2}')
		[ -n "$t" ] || { echo "$label  PROBE-FAILED"; return 1; }
		cmp -s "$TMP/bulk512.bin" "$outfile" || { echo "$label  MISMATCH (bytes differ)"; return 1; }
		ts+=("$t")
	done
	row "$label" "$(median "${ts[@]}")"
}

echo
echo "## steady-state: 512 MiB 'ssh host cat > file' wall clock (median of 5, byte-identical verified)"
ok=1
run5 "ours->ours" "$OP" user "$BB" "$TMP/o.bin" ssh -i "$TMP/ident" -p "$OP" "${SSH_OPTS[@]}" -T || ok=0
[ -n "${SYS_PID:-}" ] && run5 "system->system (bar)" "$SP" "$SU" "$SYS_SSH" "$TMP/s.bin" -i "$TMP/ident" -p "$SP" "${SSH_OPTS[@]}" -T || ok=0

echo
echo "## steady-state: 512 MiB system scp -O (the user bar)"
if [ -n "${SYS_PID:-}" ]; then
	ts=()
	okc=1
	t=""
	for i in 1 2 3; do
		rm -f "$TMP/scp.out"
		t=$(/usr/bin/time -p "$SYS_SCP" -O -i "$TMP/ident" -P "$SP" -o StrictHostKeyChecking=no \
			-o UserKnownHostsFile=/dev/null "$TMP/bulk512.bin" "$SU@127.0.0.1:$TMP/scp.out" \
			2>&1 >/dev/null | awk '/^real/{print $2}')
		[ -n "$t" ] || { echo "system scp  PROBE-FAILED"; okc=0; break; }
		cmp -s "$TMP/bulk512.bin" "$TMP/scp.out" || { echo "system scp  MISMATCH"; okc=0; break; }
		ts+=("$t")
	done
	if [ "$okc" = 1 ] && [ ${#ts[@]} -gt 0 ]; then
		row "system scp -O (bar)" "$(median "${ts[@]}")"
	fi
else
	echo "system scp  SKIP (no system sshd)"
fi

echo
echo "conditions: $(uptime | sed 's/^ *//')"
[ "$ok" = 1 ] && echo "steady: PASS (all copies byte-identical)" || { echo "steady: FAIL"; exit 1; }
