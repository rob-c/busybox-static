#!/bin/bash
# Reverse-SSH over the dial/catch connect-back channel.
#
# `dial --ssh` (host side) serves the host's own sshd over the TLS callback
# (sshd -i on a socketpair); `catch --ssh` (guest/operator side) relays that
# callback to a loopback-only port where the operator's ssh client connects
# and gets a real SSH session to the host — a full reverse-ssh, with the
# network connection still initiated by the host and authenticated by the
# dial/catch PSK handshake in front of the SSH one.
#
# Self-contained: loopback only, no internet. Key material comes from
# ssh-keygen (same as tests/ssh-client.sh); without it the suite skips.
set -uo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
"$BB" --list | grep -qx sshd || { echo "sshd not built into this binary" >&2; exit 2; }

PASS=0
FAIL=0
SKIP=0
PIDS=()

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1" >&2; }
skip() { SKIP=$((SKIP + 1)); echo "SKIP: $1" >&2; }

TMP="$(mktemp -d)"
cleanup() {
	for p in "${PIDS[@]:-}"; do kill "$p" >/dev/null 2>&1 || true; done
	rm -rf "$TMP"
}
trap cleanup EXIT
cd "$TMP"

PORT=$((20000 + RANDOM % 20000))
np() { PORT=$((PORT + 1)); }
# Skip ports anything else on the machine is already using (other suites in
# this repo use the same 20000-40000 range and run concurrently).
freeport() {
	while "$BB" nc -z 127.0.0.1 "$PORT" >/dev/null 2>&1; do
		PORT=$((PORT + 1))
	done
}
reap() { sleep 0.3; kill "$1" >/dev/null 2>&1 || true; wait "$1" 2>/dev/null || true; }
# The relay serves exactly ONE local connection per callback, so a port probe
# (nc -z) would consume it. Instead: catch prints its relay hint right before
# accept(), so poll the log line.
wait_relay() {	# wait_relay LOGFILE
	local i
	for i in $(seq 1 60); do
		grep -q 'reverse ssh: connect with' "$1" 2>/dev/null && return 0
		sleep 0.1
	done
	return 1
}

# One throwaway HOME: the operator's ssh client keeps its key + known_hosts
# here, and the payload's sshd finds its (auto-generated) host key and the
# authorized_keys here. In a real deployment these are two machines.
H="$TMP/home"
mkdir -p "$H/.ssh"
chmod 700 "$H/.ssh"
if command -v ssh-keygen >/dev/null 2>&1; then
	ssh-keygen -q -t ed25519 -f "$H/.ssh/id_ed25519" -N '' >/dev/null 2>&1 \
		|| { skip "ssh-keygen cannot make keys"; echo "reverse-ssh: $PASS pass, $FAIL fail, $SKIP skip"; exit 0; }
	ssh-keygen -y -f "$H/.ssh/id_ed25519" > "$H/.ssh/authorized_keys"
	chmod 600 "$H/.ssh/authorized_keys"
else
	skip "no ssh-keygen: live sessions"
	echo "reverse-ssh: $PASS pass, $FAIL fail, $SKIP skip"
	exit 0
fi
cp "$H/.ssh/authorized_keys" "$TMP/auth-copy"

# Default host-key policy (accept-new) is deliberate: it RECORDS the host key,
# which is part of what the suite verifies.
SSH() { HOME="$H" timeout 30 "$BB" ssh -p "$1" 127.0.0.1 "${@:2}"; }

# 1-3. The flags exist and advertise themselves
"$BB" dial --help 2>&1 | grep -q -- '--ssh' && ok || fail "dial --help missing --ssh"
"$BB" catch --help 2>&1 | grep -q -- '--ssh' && ok || fail "catch --help missing --ssh"
"$BB" catch --help 2>&1 | grep -q -- '--ssh-port' && ok || fail "catch --help missing --ssh-port"
"$BB" sshd --help 2>&1 | grep -q -- '-i' && ok || fail "sshd --help missing -i"

# 4. --ssh and -M are refused together (the relay port would collide)
rc=0; "$BB" catch --ssh -M -k x >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "catch --ssh -M must be refused"

# 5. --ssh-port range is validated
rc=0; "$BB" catch --ssh --ssh-port 99999 -k x >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "catch --ssh-port 99999 must be refused"

# 6. sshd -i with no peer on stdin dies nonzero (not hang, not listen)
rc=0; HOME="$H" timeout 10 "$BB" sshd -i </dev/null >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 && "$rc" -ne 124 ]] && ok || fail "sshd -i </dev/null should fail fast (rc=$rc)"

# 7-8. End-to-end: callback up, operator ssh connects to the loopback relay,
#      runs a command, gets its output and its exit status back.
np; freeport; CP=$PORT; np; freeport; RP=$PORT; KEY="rs-k-$$"
HOME="$H" "$BB" catch --ssh --ssh-port "$RP" -p "$CP" -k "$KEY" -L >c.err 2>&1 &
CPID=$!; PIDS+=("$CPID")
RELAY_N=0

# session [EXTRA-DIAL-ARGS...] - start a fresh payload callback and wait until
# its relay is about to accept. One callback = one SSH connection, so every
# SSH() invocation needs its own session.
session() {	# session [SSHD-ARGS...] - args go AFTER the host (dial's getopt
		# stops there, which is how they reach sshd)
	RELAY_N=$((RELAY_N + 1))
	HOME="$H" "$BB" dial --ssh -r --max-retries 15 --retry-delay 1 -w 4 -k "$KEY" \
		"127.0.0.1:$CP" "$@" >>d.err 2>&1 &
	DPID_LAST=$!
	PIDS+=("$DPID_LAST")
	local i n
	for i in $(seq 1 60); do
		n="$(grep -c 'reverse ssh: connect with' c.err 2>/dev/null)"
		[ "${n:-0}" -ge "$RELAY_N" ] && return 0
		sleep 0.1
	done
	fail "relay #$RELAY_N never opened"
	return 1
}

session || true
OUT="$(SSH "$RP" 'echo RS-OK; exit 7' 2>&1)"; SRC=$?
echo "$OUT" | grep -q '^RS-OK$' && ok || fail "session output missing RS-OK (got: $OUT)"
[[ "$SRC" == "7" ]] && ok || fail "exit status not propagated (rc=$SRC)"

# 9. The relay announces how to connect
grep -q 'reverse ssh: connect with' c.err && ok || fail "relay hint missing from catch output"

# 10. Stdin is forwarded to the remote command byte for byte
session || true
OUT="$(printf 'DATA-LINE\n' | SSH "$RP" 'read line; echo "GOT:$line"' 2>&1)"
echo "$OUT" | grep -q '^GOT:DATA-LINE$' && ok || fail "stdin not forwarded (got: $OUT)"

# 11. Both streams arrive separately (one connection each)
session || true
OUT="$(SSH "$RP" 'echo O-K; echo E-ERR 1>&2' 2>/dev/null)"
[[ "$OUT" == "O-K" ]] && ok || fail "stdout only session (got: $OUT)"
session || true
OUT="$(SSH "$RP" 'echo O-K; echo E-ERR 1>&2' 2>&1 >/dev/null)"
[[ "$OUT" == "E-ERR" ]] && ok || fail "stderr not forwarded (got: $OUT)"

# 12. sshd arguments after HOST reach sshd (-a AUTHFILE via the copy)
session -a "$TMP/auth-copy" || true
OUT="$(SSH "$RP" 'echo RS-AUTH' 2>&1)"
echo "$OUT" | grep -q '^RS-AUTH$' && ok || fail "-a AUTHFILE passthrough session failed (got: $OUT)"

# 13. Throughput across the double bridge (TLS frames + SSH channel)
session || true
OUT="$(SSH "$RP" "$BB dd if=/dev/zero bs=1024 count=256 2>/dev/null | $BB wc -c" 2>&1 | tr -d ' ')"
[[ "$OUT" == "262144" ]] && ok || fail "256 KiB throughput failed (got: $OUT)"

# 14. teardown is clean: the payload dial exits when its session ends
for i in $(seq 1 30); do
	kill -0 "$DPID_LAST" 2>/dev/null || break
	sleep 0.1
done
kill -0 "$DPID_LAST" 2>/dev/null && fail "dial did not exit after session end" || ok

# 15-16. The payload side auto-generated its host key (0600) and the client
#         recorded the host in known_hosts
[[ -f "$H/.ssh/busybox_ssh_host_ed25519_key" ]] && ok || fail "host key not auto-generated"
[[ "$("$BB" stat -c %a "$H/.ssh/busybox_ssh_host_ed25519_key")" == "600" ]] && ok || fail "host key not 0600"
grep -q "127.0.0.1" "$H/.ssh/known_hosts" 2>/dev/null && ok || fail "known_hosts not written"

# 17-18. A wrong passphrase must never open the relay
np; freeport; CP2=$PORT; np; freeport; RP2=$PORT
HOME="$H" "$BB" catch --ssh --ssh-port "$RP2" -p "$CP2" -k RIGHT-$$ >c2.err 2>&1 &
CPID2=$!; PIDS+=("$CPID2")
rc=0; HOME="$H" timeout 15 "$BB" dial --ssh --max-retries 2 --retry-delay 1 -w 4 -k WRONG-$$ "127.0.0.1:$CP2" >d2.err 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "wrong passphrase: dial should fail"
sleep 1
"$BB" nc -z 127.0.0.1 "$RP2" >/dev/null 2>&1 && fail "relay opened without auth" || ok
grep -q 'reverse ssh: connect with' c2.err && fail "relay hint printed without auth" || ok

echo "reverse-ssh: $PASS pass, $FAIL fail, $SKIP skip"
[[ "$FAIL" -eq 0 ]]
