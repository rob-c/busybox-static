#!/bin/bash
# Minimal SSH-2 client suite: key exchange (strict kex included), host key
# signature, trust-on-first-use, publickey auth, one session with exec, stdin
# forwarding, exit status, and the refusals.
# Self-contained: builds a private sshd on loopback with throwaway host and user
# keys, so nothing in ~/.ssh is touched and no internet is needed.
# Skips (does not fail) when sshd or ssh-keygen is absent.
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
# The suite cd's into a scratch dir below; resolve our own directory now so
# sibling test files stay reachable.
SUITE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PASS=0
FAIL=0
SKIP=0
PID=""

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1" >&2; }
skip() { SKIP=$((SKIP + 1)); echo "SKIP: $1" >&2; }

TMP="$(mktemp -d)"
cleanup() {
	[[ -n "$PID" ]] && kill "$PID" >/dev/null 2>&1 || true
	rm -rf "$TMP"
}
trap cleanup EXIT
cd "$TMP"

SSHD=""
for c in /usr/sbin/sshd "$(command -v sshd 2>/dev/null || true)"; do
	[[ -x "$c" ]] && { SSHD="$c"; break; }
done
if [[ -z "$SSHD" ]] || ! command -v ssh-keygen >/dev/null 2>&1; then
	skip "sshd and/or ssh-keygen not installed: live interop cases"
	echo "ssh-client: $PASS passed, $FAIL failed, $SKIP skipped"
	[[ "$FAIL" -eq 0 ]]
	exit $?
fi

# Throwaway host key and user key, an authorized_keys for this session only.
ssh-keygen -q -t ecdsa -b 256 -m PEM -f host_key -N '' || { skip "ssh-keygen cannot make keys"; exit 0; }
ssh-keygen -q -t ecdsa -b 256 -m PEM -f user_key -N '' || { skip "ssh-keygen cannot make keys"; exit 0; }
# The client takes the private key from the SEC1 DER scalar (no PK/ASN.1 parser
# in the vendored Mbed TLS), so convert it the way the client's error message says.
openssl ec -in user_key -outform DER -out user_key.der 2>/dev/null \
	|| { skip "openssl cannot convert the key to DER"; exit 0; }
# openssl writes 0644; the client refuses permissive private keys (as OpenSSH
# does) and every -i in this suite points at the DER.
chmod 600 user_key.der
ssh-keygen -y -f user_key > authorized_keys

# sshd -d serves a single connection and exits, so every case gets its own
# instance on its own port. -f /dev/null keeps the host's ssh_config.d out of the
# way: on Darwin /etc/ssh/crypto.conf pins KexAlgorithms with ^, which overrides
# -o and would leave the server unable to offer curve25519-sha256 at all.
PORT=""
: > "$TMP/sshd.log"
stop_sshd() { kill "$PID" >/dev/null 2>&1 || true; wait "$PID" 2>/dev/null || true; PID=""; }

ssh_session() {
	# `sshd -d` can accept the connection and die before sending its banner
	# under load (measured across three hunts: "connection closed during
	# banner", hitting whichever session test is running). Server death, not
	# client behaviour: one fresh sshd, one retry, only on that signature.
	# Streams go through files, not $(...): command substitution strips
	# trailing newlines (lost the last line of the 50000-line test, measured)
	# and a sentinel printf clobbers the client's exit status (measured:
	# exit 7 became 0). rc comes straight from the client; the X sentinel
	# restores exact trailing bytes on re-emission.
	local so rc tries=0
	while :; do
		rc=0
		"$BB" ssh "$@" >"$TMP/ssh.so" 2>"$TMP/ssh.se" || rc=$?
		if [[ $tries -lt 2 && $rc -ne 0 ]] \
		   && grep -q 'connection closed during banner' "$TMP/ssh.se"; then
			# two consecutive server deaths were measured under a concurrent
			# build storm, so the retry budget is two, not one
			echo "note: sshd died before its banner; retrying on a fresh port" >&2
			stop_sshd
			start_sshd >/dev/null 2>&1 || true
			tries=$((tries + 1))
			continue
		fi
		break
	done
	[[ -s "$TMP/ssh.se" ]] && cat "$TMP/ssh.se" >&2
	so="$(cat "$TMP/ssh.so"; printf 'X')"
	so="${so%X}"
	printf '%s' "$so"
	return $rc
}
SSH()     { ssh_session -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no "127.0.0.1" "$@"; }
SSH_TOFU() { HOME="$TMP/home" ssh_session -i "$TMP/user_key.der" -p "$PORT" "127.0.0.1" "$@"; }
mkdir -p "$TMP/home"

# The debugging sshd this suite spawns is a one-connection, one-process
# process; under parallel load (another suite, a hunt loop, a busy machine) it
# can lose the race to bind or be briefly unreadable -- measured across a
# 25-run hunt: connection-refused, empty session output, and whole-suite
# silent aborts, with the client exonerated in every case. start_sshd retrying
# with a fresh port turns a machine-load flake into a non-event.
ssh_await() {
	# Readiness must not be probed with a TCP connect: the connect IS the one
	# connection a debugging sshd will ever accept, so probing it eats the
	# session the test is about to use. Watch the log instead.
	local mark
	mark=$(wc -c < "$TMP/sshd.log")
	for _ in $(seq 1 100); do
		tail -c +$((mark + 1)) "$TMP/sshd.log" 2>/dev/null | grep -q 'Server listening' && return 0
		kill -0 "$PID" >/dev/null 2>&1 || return 1
		sleep 0.05
	done
	return 1
}
start_sshd() {
	local try
	for try in 1 2 3; do
		PORT="${1:-$((20000 + RANDOM % 20000))}"
		"$SSHD" -d -f /dev/null -p "$PORT" -h "${HOSTKEY:-host_key}" \
			-o UsePAM=no -o StrictModes=no \
			-o AuthorizedKeysFile="$TMP/authorized_keys" \
			-o KexAlgorithms="${KEX:-curve25519-sha256}" \
			-o Ciphers="${CIPHERS:-chacha20-poly1305@openssh.com}" \
			${MACS:+-o MACs="$MACS"} \
			${HKALG:+-o HostKeyAlgorithms="$HKALG"} \
			>>"$TMP/sshd.log" 2>&1 &
		PID=$!
		if ssh_await; then
			[[ $try -gt 1 ]] && echo "note: sshd took $try tries to listen on port $PORT" >&2
			return 0
		fi
		kill "$PID" >/dev/null 2>&1 || true
		wait "$PID" 2>/dev/null || true
		sleep 0.2
	done
	echo "FAIL: cannot start sshd after 3 tries (see $TMP/sshd.log)" >&2
	return 1
}

# 1. the handshake completes and the server's host key signature is verified
start_sshd
out="$(SSH -v 'echo KEX-OK' 2>&1 || true)"
grep -q 'host key ecdsa-sha2-nistp256 verified against H' <<<"$out" && ok \
	|| fail "host key signature verifies over the exchange hash"
grep -q 'key exchange complete, transport encrypted' <<<"$out" && ok \
	|| fail "key exchange completes and the transport encrypts"

# 2. publickey auth is accepted, and the server says so
grep -qi 'Accepted publickey' "$TMP/sshd.log" && ok || fail "server accepted the publickey"
stop_sshd

# 3. exec: stdout, stderr and exit status travel correctly
start_sshd
o="$(SSH 'echo STDOUT-LINE' 2>/dev/null || true)"
[[ "$o" == "STDOUT-LINE" ]] && ok || fail "stdout from exec (got '$o')"
stop_sshd
start_sshd
e="$(SSH 'echo STDERR-LINE >&2' 2>&1 >/dev/null || true)"
grep -q 'STDERR-LINE' <<<"$e" && ok || fail "stderr from exec stays on stderr: ${e//'\n'/ | }: ${e//$'\n'/ | }"
stop_sshd
start_sshd
set +e
SSH 'exit 7' >/dev/null 2>&1
rc=$?
set -e
stop_sshd
[[ "$rc" -eq 7 ]] && ok || fail "exit status 7 propagates (got $rc)"

# 4. stdin is forwarded and the remote hash matches the local one
start_sshd
head -c 200000 /dev/urandom > payload.bin
local_hash="$(openssl dgst -sha256 -r payload.bin | cut -d' ' -f1)"
remote_hash="$(SSH 'sha256sum' < payload.bin 2>/dev/null | cut -d' ' -f1 || true)"
[[ "$local_hash" == "$remote_hash" ]] && ok || fail "200 KB of stdin arrives intact"

stop_sshd
# 5. large output flows (the channel window is replenished)
start_sshd
n="$(SSH 'seq 1 50000' 2>/dev/null | wc -l | tr -d ' ')"
[[ "$n" == "50000" ]] && ok || fail "50000 lines of output (got $n)"

stop_sshd
# 6. a key the server does not authorise is refused, not silently accepted
start_sshd
ssh-keygen -q -t ecdsa -b 256 -m PEM -f other_key -N ''
openssl ec -in other_key -outform DER -out other_key.der 2>/dev/null
chmod 600 other_key.der
set +e
other="$("$BB" ssh -i "$TMP/other_key.der" -p "$PORT" -o StrictHostKeyChecking=no 127.0.0.1 'echo REFUSED-RAN' 2>&1)"
rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "unauthorised key is refused (exit $rc)"
# the marker contains a hyphen, which base64 (host-key fingerprints inside
# the warning text) never spells - grepping for a bare word cost a false
# failure whenever the random fingerprint happened to contain it (measured)
grep -q 'REFUSED-RAN' <<<"$other" && fail "a refused key ran the command" || ok

stop_sshd
# 7. strict kex (the Terrapin mitigation) is agreed with a server that offers it
start_sshd
kx="$("$BB" ssh -v -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no 	127.0.0.1 'echo K' 2>&1 || true)"
grep -q 'strict kex agreed' <<<"$kx" && ok || fail "strict kex is negotiated (Terrapin mitigation): ${kx//$'\n'/ | }"
grep -q 'strict-kex sequence numbers reset to 0' <<<"$kx" && ok \
	|| fail "sequence numbers reset after NEWKEYS under strict kex"
stop_sshd

# 8. trust on first use: first sight records the key, the next one verifies it.
# The port is pinned: known_hosts names entries [host]:port, so a new port would
# be a new entry and the "already known" cases would test nothing.
TOFU_PORT=$((20000 + RANDOM % 20000))
start_sshd "$TOFU_PORT" || fail "could not start sshd on the TOFU port"
first="$(SSH_TOFU 'echo TOFU' 2>&1 || true)"
grep -q 'permanently added' <<<"$first" && ok || fail "an unknown host is recorded (accept-new): ${first//$'\n'/ | }"
kh="$TMP/home/.ssh/known_hosts"
[[ -s "$kh" ]] && ok || fail "known_hosts file was written"
[[ "$(stat -c %A "$kh" 2>/dev/null || stat -f %Sp "$kh" 2>/dev/null)" == "-rw-------" ]] \
	&& ok || fail "known_hosts is 0600"
stop_sshd
start_sshd "$TOFU_PORT"
second="$(SSH_TOFU 'echo TOFU' 2>&1 || true)"
grep -q 'permanently added' <<<"$second" && fail "a known host is re-recorded" || ok
# a changed key for a host already recorded must be fatal, not a warning.
# Keep the host field exactly as written (a non-22 port makes it [host]:port)
# and replace only the key, which is what a real interception looks like.
hostfield="$(awk 'NR==1 {print $1}' "$kh")"
printf '%s ecdsa-sha2-nistp256 %s\n' "$hostfield" \
	'AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBDoNotMatchThisKeyAtAllAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' > "$kh"
stop_sshd
start_sshd "$TOFU_PORT"
set +e
tampered="$(SSH_TOFU 'echo SHOULD-NOT-RUN' 2>&1)"
trc=$?
set -e
[[ "$trc" -ne 0 ]] && ok || fail "a changed host key is fatal (exit $trc)"
grep -q 'HOST KEY MISMATCH' <<<"$tampered" && ok || fail "a changed host key says so: ${tampered//$'\n'/ | }"
grep -q 'SHOULD-NOT-RUN' <<<"$tampered" && fail "a changed host key still ran the command" || ok
stop_sshd

# 10. ed25519 host key: the server offers it, the client prefers it over ECDSA
# and verifies the Ed25519 signature over the exchange hash. Uses the bundled
# TweetNaCl Ed25519 (mbedtls has no EdDSA).
ssh-keygen -q -t ed25519 -f host_ed -N '' || skip "ssh-keygen cannot make an ed25519 key"
if [[ -f host_ed ]]; then
	HOSTKEY=host_ed HKALG=ssh-ed25519 start_sshd
	edout="$(SSH -v 'echo ED-OK' 2>&1 || true)"
	grep -q 'host key ssh-ed25519 verified against H' <<<"$edout" && ok \
		|| fail "ed25519 host key verifies over the exchange hash"
	grep -q 'ED-OK' <<<"$edout" && ok || fail "ed25519 host-key session runs a command: ${edout//$'\n'/ | }"
	stop_sshd
fi

# 11. publickey auth from native OpenSSH-format private keys (no openssl DER
# conversion): an ed25519 key (signed by the bundled TweetNaCl) and an ecdsa
# key read straight out of the OpenSSH container.
ssh-keygen -q -t ed25519 -f user_ed -N '' || skip "ssh-keygen cannot make an ed25519 key"
ssh-keygen -q -t ecdsa -b 256 -f user_ec -N '' || skip "ssh-keygen cannot make an ecdsa key"
if [[ -f user_ed && -f user_ec ]]; then
	ssh-keygen -y -f user_ed >> authorized_keys
	ssh-keygen -y -f user_ec >> authorized_keys
	start_sshd
	a1="$("$BB" ssh -i "$TMP/user_ed" -p "$PORT" -o StrictHostKeyChecking=no 127.0.0.1 'echo ED-AUTH' 2>&1 || true)"
	grep -q 'ED-AUTH' <<<"$a1" && ok || fail "ed25519 publickey auth from a native OpenSSH key: ${a1//$'\n'/ | }"
	stop_sshd
	start_sshd
	a2="$("$BB" ssh -i "$TMP/user_ec" -p "$PORT" -o StrictHostKeyChecking=no 127.0.0.1 'echo EC-AUTH' 2>&1 || true)"
	grep -q 'EC-AUTH' <<<"$a2" && ok || fail "ecdsa publickey auth from a native OpenSSH key: ${a2//$'\n'/ | }"
	stop_sshd
fi

# 12. no COMMAND => a "shell" request. With stdin piped (not a tty) there is no
# pty, and the remote login shell reads its commands from the channel.
start_sshd
sh_out="$(printf 'echo SHELL-OK\n' | "$BB" ssh -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no 127.0.0.1 2>/dev/null || true)"
grep -q 'SHELL-OK' <<<"$sh_out" && ok || fail "no-command shell request runs an interactive shell: ${sh_out//$'\n'/ | }"
stop_sshd

# 13. interactive pty: drive the client through a real pty so isatty() is true,
# the client sends pty-req + shell, and the server allocates a tty. The remote
# `tty` printing a device proves a pty is attached end to end.
if command -v python3 >/dev/null 2>&1; then
	# Drive the client through a real pty so isatty() is true: it must then send
	# pty-req + shell, and the server must allocate a tty. Asserting on the
	# server's own log is deterministic -- unlike scripting an interactive shell,
	# which depends on the remote shell's line editor (CR vs LF, prompts).
	# Written to a file because macOS bash 3.2 mishandles heredocs inside $(...).
	cat > "$TMP/pty_drive.py" <<'PY'
import os, sys, select, time, pty, signal
bb, port, key = sys.argv[1], sys.argv[2], sys.argv[3]
argv = [bb, "ssh", "-i", key, "-p", port, "-o", "StrictHostKeyChecking=no", "127.0.0.1"]
pid, fd = pty.fork()
if pid == 0:
    os.execv(bb, argv)              # child: ssh runs with the pty as its tty
t0 = time.time()
while time.time() - t0 < 2.5:       # hold the session open; let the server log
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            if not os.read(fd, 4096):
                break
        except OSError:
            break
# never block on the interactive child: close the pty, kill it, reap it.
try: os.close(fd)
except Exception: pass
try: os.kill(pid, signal.SIGKILL)
except Exception: pass
try: os.waitpid(pid, 0)
except Exception: pass
PY
	start_sshd
	python3 "$TMP/pty_drive.py" "$BB" "$PORT" "$TMP/user_key.der" >/dev/null 2>&1 || true
	grep -q 'Allocating pty' "$TMP/sshd.log" && ok \
		|| fail "client requested a pty and the server allocated one (pty-req)"
	grep -qiE 'req shell|shell on' "$TMP/sshd.log" && ok \
		|| fail "client requested an interactive shell over the pty"
	stop_sshd
fi

# 14. aes256-gcm@openssh.com: force the server to GCM (AEAD, cleartext length).
CIPHERS=aes256-gcm@openssh.com start_sshd
gcm="$(SSH -v 'echo GCM-OK' 2>&1 || true)"
grep -q 'GCM-OK' <<<"$gcm" && ok || fail "aes256-gcm session runs a command: ${gcm//$'\n'/ | }"
grep -q 'cipher aes256-gcm@openssh.com' <<<"$gcm" && ok || fail "client negotiated aes256-gcm: ${gcm//$'\n'/ | }"
stop_sshd

# 15. ecdh-sha2-nistp256 kex: force the server to it; the client must fall back
# from curve25519 and complete the P-256 exchange.
KEX=ecdh-sha2-nistp256 start_sshd
ecdh="$(SSH -v 'echo ECDH-OK' 2>&1 || true)"
grep -q 'ECDH-OK' <<<"$ecdh" && ok || fail "ecdh-sha2-nistp256 session runs a command: ${ecdh//$'\n'/ | }"
grep -q 'kex ecdh-sha2-nistp256' <<<"$ecdh" && ok || fail "client negotiated ecdh-sha2-nistp256: ${ecdh//$'\n'/ | }"
stop_sshd

# 16. aes256-gcm + ecdh-nistp256 together (both fallbacks at once)
CIPHERS=aes256-gcm@openssh.com KEX=ecdh-sha2-nistp256 start_sshd
both="$(SSH 'echo BOTH-OK' 2>/dev/null || true)"
grep -q 'BOTH-OK' <<<"$both" && ok || fail "aes256-gcm + ecdh-nistp256 session: ${both//$'\n'/ | }"
stop_sshd

# 16b. ecdh-sha2-nistp384 (SHA-384 exchange hash) and nistp521 (SHA-512): the
# client must select the curve, hash H with the right SHA-2 and derive keys.
KEX=ecdh-sha2-nistp384 start_sshd
p384="$(SSH -v 'echo P384-OK' 2>&1 || true)"
grep -q 'P384-OK' <<<"$p384" && ok || fail "ecdh-sha2-nistp384 session runs a command: ${p384//$'\n'/ | }"
grep -q 'kex ecdh-sha2-nistp384' <<<"$p384" && ok || fail "client negotiated nistp384: ${p384//$'\n'/ | }"
stop_sshd
KEX=ecdh-sha2-nistp521 start_sshd
p521="$(SSH -v 'echo P521-OK' 2>&1 || true)"
grep -q 'P521-OK' <<<"$p521" && ok || fail "ecdh-sha2-nistp521 session runs a command: ${p521//$'\n'/ | }"
grep -q 'kex ecdh-sha2-nistp521' <<<"$p521" && ok || fail "client negotiated nistp521: ${p521//$'\n'/ | }"
stop_sshd

# 16c. fixed-group Diffie-Hellman: group14-sha256 (2048-bit MODP, SHA-256) and
# group16-sha512 (4096-bit MODP, SHA-512) — the DH wire path (mpint e/f/K).
KEX=diffie-hellman-group14-sha256 start_sshd
dh14="$(SSH -v 'echo DH14-OK' 2>&1 || true)"
grep -q 'DH14-OK' <<<"$dh14" && ok || fail "dh-group14-sha256 session runs a command: ${dh14//$'\n'/ | }"
grep -q 'kex diffie-hellman-group14-sha256' <<<"$dh14" && ok || fail "client negotiated dh-group14: ${dh14//$'\n'/ | }"
stop_sshd
KEX=diffie-hellman-group16-sha512 start_sshd
dh16="$(SSH -v 'echo DH16-OK' 2>&1 || true)"
grep -q 'DH16-OK' <<<"$dh16" && ok || fail "dh-group16-sha512 session runs a command: ${dh16//$'\n'/ | }"
grep -q 'kex diffie-hellman-group16-sha512' <<<"$dh16" && ok || fail "client negotiated dh-group16: ${dh16//$'\n'/ | }"
stop_sshd

# 17. aes128-ctr + hmac-sha2-256-etm@openssh.com: force the non-AEAD transport
# (encrypt-then-MAC, cleartext length, continuous CTR keystream).
CIPHERS=aes128-ctr MACS=hmac-sha2-256-etm@openssh.com start_sshd
c1="$(SSH -v 'echo CTR1-OK' 2>&1 || true)"
grep -q 'CTR1-OK' <<<"$c1" && ok || fail "aes128-ctr+etm session runs a command: ${c1//$'\n'/ | }"
grep -q 'cipher aes128-ctr' <<<"$c1" && ok || fail "client negotiated aes128-ctr: ${c1//$'\n'/ | }"
grep -q 'mac hmac-sha2-256-etm@openssh.com' <<<"$c1" && ok || fail "client negotiated sha2-256-etm: ${c1//$'\n'/ | }"
stop_sshd

# 18. aes256-ctr + hmac-sha2-512-etm@openssh.com
CIPHERS=aes256-ctr MACS=hmac-sha2-512-etm@openssh.com start_sshd
c2="$(SSH -v 'echo CTR2-OK' 2>&1 || true)"
grep -q 'CTR2-OK' <<<"$c2" && ok || fail "aes256-ctr+sha512-etm session: ${c2//$'\n'/ | }"
grep -q 'cipher aes256-ctr' <<<"$c2" && ok || fail "client negotiated aes256-ctr: ${c2//$'\n'/ | }"
grep -q 'mac hmac-sha2-512-etm@openssh.com' <<<"$c2" && ok || fail "client negotiated sha2-512-etm: ${c2//$'\n'/ | }"
stop_sshd

# 19. aes128-ctr + hmac-sha2-256 (standard encrypt-and-MAC: the length field is
# encrypted and recovered before the MAC is checked).
CIPHERS=aes128-ctr MACS=hmac-sha2-256 start_sshd
c3="$(SSH -v 'echo CTR3-OK' 2>&1 || true)"
grep -q 'CTR3-OK' <<<"$c3" && ok || fail "aes128-ctr+sha256 (E&M) session: ${c3//'\n'/ | }: ${c3//$'\n'/ | }"
grep -q 'mac hmac-sha2-256$' <<<"$c3" && ok || fail "client negotiated plain sha2-256 (E&M): ${c3//'\n'/ | }: ${c3//$'\n'/ | }"
stop_sshd

# 20. aes256-ctr + hmac-sha2-512 (E&M, 64-byte key and tag)
CIPHERS=aes256-ctr MACS=hmac-sha2-512 start_sshd
c4="$(SSH -v 'echo CTR4-OK' 2>&1 || true)"
grep -q 'CTR4-OK' <<<"$c4" && ok || fail "aes256-ctr+sha512 (E&M) session: ${c4//'\n'/ | }: ${c4//$'\n'/ | }"
stop_sshd

# 21. aes256-ctr + ecdh-nistp256 together (CTR cipher over the P-256 fallback kex)
CIPHERS=aes256-ctr MACS=hmac-sha2-256-etm@openssh.com KEX=ecdh-sha2-nistp256 start_sshd
c5="$(SSH -v 'echo CTR5-OK' 2>&1 || true)"
grep -q 'CTR5-OK' <<<"$c5" && ok || fail "aes256-ctr + ecdh-nistp256 session: ${c5//$'\n'/ | }: ${c5//$'\n'/ | }"
stop_sshd

# 22. RSA host key with rsa-sha2-512 and rsa-sha2-256 (RFC 8332): the key blob
# is "ssh-rsa" but the signature is SHA-2. Never ssh-rsa (SHA-1).
ssh-keygen -q -t rsa -b 2048 -m PEM -f host_rsa -N '' || skip "ssh-keygen cannot make an rsa key"
if [[ -f host_rsa ]]; then
	HOSTKEY=host_rsa HKALG=rsa-sha2-512 start_sshd
	r1="$(SSH -v 'echo RSA512-OK' 2>&1 || true)"
	grep -q 'host key rsa-sha2-512 verified against H' <<<"$r1" && ok \
		|| fail "rsa-sha2-512 host key verifies over H"
	grep -q 'RSA512-OK' <<<"$r1" && ok || fail "rsa-sha2-512 host-key session runs a command: ${r1//$'\n'/ | }"
	stop_sshd
	HOSTKEY=host_rsa HKALG=rsa-sha2-256 start_sshd
	r2="$(SSH -v 'echo RSA256-OK' 2>&1 || true)"
	grep -q 'host key rsa-sha2-256 verified against H' <<<"$r2" && ok \
		|| fail "rsa-sha2-256 host key verifies over H"
	grep -q 'RSA256-OK' <<<"$r2" && ok || fail "rsa-sha2-256 host-key session runs a command: ${r2//$'\n'/ | }"
	stop_sshd
fi

# 23. RSA publickey auth. An OpenSSH-format RSA key (default ssh-keygen output)
# and a PKCS#1 PEM RSA key both authenticate, signing with rsa-sha2-*.
ssh-keygen -q -t rsa -b 2048 -f user_rsa -N '' || skip "ssh-keygen cannot make an rsa key"
ssh-keygen -q -t rsa -b 2048 -m PEM -f user_rsa_pem -N '' || true
if [[ -f user_rsa ]]; then
	ssh-keygen -y -f user_rsa >> authorized_keys
	start_sshd
	a3="$("$BB" ssh -i "$TMP/user_rsa" -p "$PORT" -o StrictHostKeyChecking=no 127.0.0.1 'echo RSA-AUTH' 2>&1 || true)"
	grep -q 'RSA-AUTH' <<<"$a3" && ok || fail "rsa publickey auth from a native OpenSSH key: ${a3//$'\n'/ | }"
	stop_sshd
fi
if [[ -f user_rsa_pem ]]; then
	ssh-keygen -y -f user_rsa_pem >> authorized_keys
	start_sshd
	a4="$("$BB" ssh -i "$TMP/user_rsa_pem" -p "$PORT" -o StrictHostKeyChecking=no 127.0.0.1 'echo RSAPEM-AUTH' 2>&1 || true)"
	grep -q 'RSAPEM-AUTH' <<<"$a4" && ok || fail "rsa publickey auth from a PKCS#1 PEM key: ${a4//$'\n'/ | }"
	stop_sshd
fi


# ------------------------------------------- protocol compliance (RFC 4253/4254)
# exit-signal: RFC 4254 6.10. A command killed by a signal has no exit status;
# reporting 0 here would claim success.
start_sshd
set +e
SSH 'kill -TERM $$' >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -eq 143 ]] && ok || fail "a command killed by SIGTERM reports 143 (got $rc)"
stop_sshd
start_sshd
set +e
SSH 'kill -9 $$' >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -eq 137 ]] && ok || fail "a command killed by SIGKILL reports 137 (got $rc)"
stop_sshd

# SSH_MSG_DISCONNECT (RFC 4253 11.1): a fatal local error must be announced, so
# the server can log a reason. StrictHostKeyChecking=yes against an unknown host
# dies after the version exchange, which is exactly when a disconnect is legal.
start_sshd
set +e
"$BB" ssh -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=yes \
	127.0.0.1 'echo no' >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "StrictHostKeyChecking=yes refuses an unknown host"
grep -q 'Received disconnect from 127.0.0.1' "$TMP/sshd.log" && ok \
	|| fail "the client sends SSH_MSG_DISCONNECT before it gives up"
stop_sshd

# Re-keying (RFC 4253 9): a forced limit must not lose a byte or an exit status.
# Options must precede the host, so this cannot reuse SSH() (which appends the
# command after it).
SSH_REKEY() { "$BB" ssh -i "$TMP/user_key.der" -p "$PORT" \
	-o StrictHostKeyChecking=no -o RekeyLimit=16K 127.0.0.1 "$@"; }
start_sshd
lines="$(SSH_REKEY 'seq 1 40000' 2>"$TMP/rekey.err" | tail -1)" || true
[[ -s "$TMP/rekey.err" ]] && cat "$TMP/rekey.err" >&2
[[ "$lines" == "40000" ]] && ok || fail "every line survives re-keying (last was '$lines')"
[[ "$(grep -c 'SSH2_MSG_KEXINIT received' "$TMP/sshd.log")" -ge 2 ]] && ok \
	|| fail "the server saw a second KEXINIT (rekey actually happened)"
stop_sshd
start_sshd
set +e
SSH_REKEY 'seq 1 40000 >/dev/null; exit 7' >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -eq 7 ]] && ok || fail "the exit status survives re-keying (got $rc)"
stop_sshd


# --------------------------------------------- local forwarding (RFC 4254 7.2)
# A tunnel through the connection: -N opens no session, -L listens locally and
# asks the server to connect onward. The backend is httpd because it serves
# connections concurrently -- six at once is the point of a multiplexed tunnel.
if "$BB" --list | grep -qx httpd && "$BB" --list | grep -qx wget; then
	BP=$((20000 + RANDOM % 20000))
	mkdir -p wwwfwd
	echo "CONCURRENT-253" > wwwfwd/index.html
	"$BB" httpd -p 127.0.0.1:$BP -h wwwfwd &
	PIDS+=($!)
	sleep 0.4
	start_sshd
	"$BB" ssh -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no \
		-N -L "127.0.0.1:0:127.0.0.1:$BP" 127.0.0.1 > fwdport.txt &
	PIDS+=($!)
	for _ in $(seq 1 60); do [[ -s fwdport.txt ]] && break; sleep 0.1; done
	FPORT="$(head -1 fwdport.txt 2>/dev/null || true)"
	[[ -n "$FPORT" ]] && ok || fail "-N -L reports the port it bound"

	# six at once: a serial tunnel would serve one and stall the rest
	rm -f fwdres.*
	for k in 1 2 3 4 5 6; do
		( timeout 12 "$BB" wget -q -O - "http://127.0.0.1:$FPORT/index.html" \
			2>/dev/null > "fwdres.$k" ) &
	done
	sleep 4
	good=0
	for k in 1 2 3 4 5 6; do
		grep -q 'CONCURRENT-253' "fwdres.$k" 2>/dev/null && good=$((good + 1))
	done
	[[ "$good" -eq 6 ]] && ok || fail "six concurrent forwarded connections ($good of 6 answered)"

	# and the tunnel is still usable afterwards
	raw="$(timeout 12 "$BB" wget -q -O - "http://127.0.0.1:$FPORT/index.html" 2>/dev/null || true)"
	grep -q 'CONCURRENT-253' <<<"$raw" && ok || fail "the tunnel still serves after concurrent use: ${raw//$'\n'/ | }"
	stop_sshd
else
	skip "-L forwarding: needs httpd and wget in this build"
fi


# --------------------------------------- hostile server: no crash, no OOB
# A KEXINIT whose first name-list claims 0xFFFFFFF8 bytes. off+len wraps to a
# small number, so a naive bounds check accepts it and the parser is handed a
# pointer outside the packet with a 4 GB length. The client must refuse cleanly.
if command -v python3 >/dev/null 2>&1; then
	EP=$((20000 + RANDOM % 20000))
	python3 - "$EP" <<'PYEOF' &
import socket, struct, sys
port = int(sys.argv[1])
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port)); s.listen(1)
c, _ = s.accept()
c.sendall(b"SSH-2.0-hostile\r\n")
payload = bytes([20]) + b"A"*16 + struct.pack(">I", 0xFFFFFFF8)
pad = 8 - ((4 + 1 + len(payload)) % 8)
if pad < 4: pad += 8
body = bytes([pad]) + payload + b"P"*pad
c.sendall(struct.pack(">I", len(body)) + body)
import time; time.sleep(2)
PYEOF
	PIDS+=($!)
	sleep 0.5
	set +e
	evil="$("$BB" ssh -o StrictHostKeyChecking=no -i "$TMP/user_key.der" -p "$EP" \
		127.0.0.1 'echo x' 2>&1)"
	rc=$?
	set -e
	[[ "$rc" -ne 0 ]] && ok || fail "a hostile oversized string is refused"
	grep -q 'truncated string' <<<"$evil" && ok || fail "the refusal names the malformed field: ${evil//$'\n'/ | }"
	# a crash would show as a signal death (>= 128) or an ASan report
	[[ "$rc" -lt 128 ]] && ok || fail "the client died of a signal ($rc) instead of exiting cleanly"
	grep -qi 'sanitizer\|SIGSEGV\|Out of bounds' <<<"$evil" && fail "memory error on hostile input" || ok
else
	skip "hostile-server case: no python3 to script the peer"
fi

# 9. the alg lists contain no weak primitives (rsa-sha2 is fine; ssh-rsa is the
# SHA-1 name and must NOT appear)
"$BB" ssh --help 2>&1 | grep -qiE 'sha1|cbc|ssh-rsa|3des' && fail "usage advertises a weak algorithm" || ok

# 10. RFC 4253 11.4 on the wire: after the key exchange, an unknown message
# type must be answered with SSH_MSG_UNIMPLEMENTED echoing its sequence
# number, and must not be fatal. No well-behaved server sends unknown types,
# so this drives a real asyncssh server that injects one post-auth and
# records what the client puts on the wire (tests/ssh-unimplemented.py).
if PY3="$(command -v python3 2>/dev/null || true)" && [[ -n "$PY3" ]]; then
	out="$(timeout 90 "$PY3" "$SUITE_DIR/ssh-unimplemented.py" "$BB" 2>&1)" && rc=0 || rc=$?
	case $rc in
	0)	ok ;;
	3)	skip "UNIMPLEMENTED wire proof: $out" ;;
	*)	fail "UNIMPLEMENTED wire proof (rc=$rc): $out" ;;
	esac
else
	skip "UNIMPLEMENTED wire proof: no python3"
fi

# 11. Local-file parsers get the same hostile treatment as the wire: mutated
# key files (truncations, bit flips, directed length-field attacks inside the
# decoded openssh container, PEM armor abuse) and adversarial -L specs, run
# under whatever build is under test -- crashes, sanitizer text or hangs fail.
# --quick samples the corpus; the full 274-case sweep is tests/ssh-keyfuzz.py.
if [[ -n "$PY3" ]]; then
	out="$(timeout 240 "$PY3" "$SUITE_DIR/ssh-keyfuzz.py" --quick "$BB" 2>&1)" && rc=0 || rc=$?
	case $rc in
	0)	ok ;;
	3)	skip "key-file fuzz: $out" ;;
	*)	fail "key-file fuzz (rc=$rc): $out" ;;
	esac
else
	skip "key-file fuzz: no python3"
fi

# 12. process-hardening invariants. These are not interop features: they are
# the defense-in-depth a crypto client owes its user, and each one is asserted
# from the outside, not assumed from the source.
start_sshd
chmod 644 "$TMP/user_key.der"
out="$(SSH 'echo NO' 2>&1 || true)"
chmod 600 "$TMP/user_key.der"
grep -q 'too open (want 0600)' <<<"$out" && ok || fail "a permissive private key is refused: ${out//$'\n'/ | }"
stop_sshd
# a permissive DEFAULT identity is skipped with a warning, and the next
# candidate is tried (OpenSSH's behaviour)
mkdir -p "$TMP/defhome/.ssh"
cp "$TMP/user_key.der" "$TMP/defhome/.ssh/id_rsa"
cp "$TMP/user_key" "$TMP/defhome/.ssh/id_ed25519" 2>/dev/null
chmod 644 "$TMP/defhome/.ssh/id_ed25519"
start_sshd
out="$(HOME="$TMP/defhome" "$BB" ssh -p "$PORT" 127.0.0.1 'echo DEF-OK' 2>&1 || true)"
stop_sshd
grep -q 'ignoring .*id_ed25519.*too open' <<<"$out" && ok || fail "a bad-perm default key is warned and skipped: ${out//$'\n'/ | }"
grep -q 'DEF-OK' <<<"$out" && ok || fail "the next default identity loads after a skip: ${out//$'\n'/ | }"
rm -rf "$TMP/defhome"
# core dumps are disabled and secrets are mlocked, both visible at -v
start_sshd
out="$(SSH -v 'echo HARD-OK' 2>&1 || true)"
stop_sshd
grep -q 'core dumps disabled' <<<"$out" && ok || fail "core dumps are disabled (RLIMIT_CORE 0): ${out//$'\n'/ | }"
grep -q 'secrets locked in memory (mlock)' <<<"$out" && ok || fail "secrets are mlocked against swap: ${out//$'\n'/ | }"
# a failed TOFU record says so: silent failure would defeat the point of TOFU
mkdir -p "$TMP/rohome/.ssh"
chmod 555 "$TMP/rohome/.ssh"
start_sshd
out="$(HOME="$TMP/rohome" "$BB" ssh -i "$TMP/user_key.der" -p "$PORT" 127.0.0.1 'echo TOFU-OK' 2>&1 || true)"
stop_sshd
chmod 755 "$TMP/rohome/.ssh"
grep -q 'CANNOT record the host key' <<<"$out" && ok || fail "a failed TOFU record is reported: ${out//$'\n'/ | }"
grep -q 'TOFU-OK' <<<"$out" && ok || fail "the session continues after a failed TOFU record: ${out//$'\n'/ | }"

# 13. seatbelt sandbox (default on) and host-key pinning. The sandbox is
# applied after auth, when the last file is closed: every session, forwarding
# and rekey test above therefore already ran INSIDE it. These assert the
# state itself and the escape hatches.
start_sshd
out="$(SSH -v 'echo SBX-OK' 2>&1 || true)"
stop_sshd
grep -q 'seatbelt sandbox applied' <<<"$out" && ok || fail "the sandbox applies by default: ${out//$'\n'/ | }"
grep -q 'SBX-OK' <<<"$out" && ok || fail "a sandboxed session still runs commands: ${out//$'\n'/ | }"
start_sshd
out="$(HOME="$TMP/home" "$BB" ssh -v -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no -o Sandbox=no 127.0.0.1 'echo NO-SBX' 2>&1 || true)"
stop_sshd
grep -q 'seatbelt sandbox skipped (-o Sandbox=no)' <<<"$out" && ok || fail "-o Sandbox=no opts out: ${out//$'\n'/ | }"
grep -q 'NO-SBX' <<<"$out" && ok || fail "an unsandboxed session still runs: ${out//$'\n'/ | }"
# host-key pinning: satisfiable pin works, unsatisfiable pin is fatal
start_sshd
out="$(HOME="$TMP/home" "$BB" ssh -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no -o HostKeyAlgorithms=ecdsa-sha2-nistp256 127.0.0.1 'echo PIN-OK' 2>&1 || true)"
stop_sshd
grep -q 'PIN-OK' <<<"$out" && ok || fail "a satisfied HostKeyAlgorithms pin still connects: ${out//$'\n'/ | }"
start_sshd
out="$(HOME="$TMP/home" "$BB" ssh -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no -o HostKeyAlgorithms=ssh-ed25519 127.0.0.1 'echo X' 2>&1 || true)"
stop_sshd
rc_handled=1
grep -q 'no host key algorithm we both support' <<<"$out" && ok || fail "an unsatisfiable pin is refused: ${out//$'\n'/ | }"

# 14. the full pinning surface: KexAlgorithms / Ciphers / MACs narrow the
# ADVERTISED lists (RFC 4253's choice is first-on-client's-list), so a pinned
# session negotiates a pinned algorithm on both sides or is refused naming
# the pin. Satisfied pins connect; unsatisfiable pins die; nonsense pins die
# at option-parse time.
start_sshd
out="$(HOME="$TMP/home" "$BB" ssh -v -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no -o KexAlgorithms=curve25519-sha256 127.0.0.1 'echo KP-OK' 2>&1 || true)"
stop_sshd
grep -q 'KP-OK' <<<"$out" && ok || fail "a satisfied KexAlgorithms pin connects: ${out//$'\n'/ | }"
grep -q 'kex curve25519-sha256,' <<<"$out" && ok || fail "the pinned kex is the one negotiated"
CIPHERS=aes256-ctr start_sshd
out="$(HOME="$TMP/home" "$BB" ssh -v -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no -o Ciphers=aes256-ctr -o MACs=hmac-sha2-256-etm@openssh.com 127.0.0.1 'echo CM-OK' 2>&1 || true)"
stop_sshd
grep -q 'CM-OK' <<<"$out" && ok || fail "satisfied Ciphers+MACs pins connect: ${out//$'\n'/ | }"
grep -q 'cipher aes256-ctr, mac hmac-sha2-256-etm@openssh.com' <<<"$out" && ok || fail "the pinned cipher and MAC are the ones negotiated"
KEX=ecdh-sha2-nistp256 start_sshd
out="$(HOME="$TMP/home" "$BB" ssh -i "$TMP/user_key.der" -p "$PORT" -o StrictHostKeyChecking=no -o KexAlgorithms=curve25519-sha256 127.0.0.1 'echo X' 2>&1 || true)"
stop_sshd
grep -q 'no key exchange we both support' <<<"$out" && ok || fail "an unsatisfiable kex pin is refused: ${out//$'\n'/ | }"
out="$("$BB" ssh -o Ciphers=aes256-cbc -i /dev/null 127.0.0.1 true 2>&1 || true)"
grep -q 'Ciphers pin allows none of our ciphers' <<<"$out" && ok || fail "a nonsense pin dies at option parse: ${out//$'\n'/ | }"

echo
echo "ssh-client: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]
