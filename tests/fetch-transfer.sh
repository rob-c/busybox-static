#!/bin/bash
# File transfer over the whole chain: the `fetch` applet, `ssh --get/--put`
# through the sshd "fetch" subsystem, and `dial --fetch` + `catch --fetch`
# over the connect-back TLS channel.
#
# Self-contained: loopback only, no internet. One protocol (fetch.h) behind
# three transports (plain TCP, an SSH session channel, the dial/catch TLS
# callback bridged to loopback). Digests are always verified against
# sha256sum output, never against what the tool under test prints.
#
# Skips live-session sections when ssh-keygen or python3 is missing.
set -uo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
for a in fetch ssh sshd dial catch; do
	"$BB" --list | grep -qx "$a" || { echo "$a not built into this binary" >&2; exit 2; }
done
command -v python3 >/dev/null 2>&1 || { echo "fetch-transfer: SKIP (no python3)" >&2; exit 0; }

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
export HOME="$TMP/home"
mkdir -p "$HOME/.ssh"

PORT=$((20000 + RANDOM % 20000))
np() { PORT=$((PORT + 1)); }
freeport() {
	while "$BB" nc -z 127.0.0.1 "$PORT" >/dev/null 2>&1; do
		PORT=$((PORT + 1))
	done
}
reap() { sleep 0.3; kill "$1" >/dev/null 2>&1 || true; wait "$1" 2>/dev/null || true; }

# A TCP listener that hands each connection to `fetch --serve` with the
# socket dup'd onto stdin/stdout (what `catch --fetch` does in production;
# busybox nc here has no -e to do it in shell).
serve_tcp() {	# serve_tcp PORT LOG
	python3 - "$BB" "$1" >"$2" 2>&1 <<'EOF' &
import socket, subprocess, sys
bb, port = sys.argv[1], int(sys.argv[2])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port))
s.listen(1)
c, _ = s.accept()
p = subprocess.Popen([bb, "fetch", "--serve"],
                     stdin=c.fileno(), stdout=c.fileno(), pass_fds=(c.fileno(),))
p.wait()
c.close()
EOF
	PIDS+=($!)
}

# A fake server that answers GET with the right size but a WRONG digest:
# the client must refuse the file, not write it in silence.
fake_bad_digest() {	# fake_bad_digest PORT LOG
	python3 - "$1" >"$2" 2>&1 <<'EOF' &
import socket, sys
port = int(sys.argv[1])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port))
s.listen(1)
c, _ = s.accept()
c.recv(4096)                      # the GET line
body = b"hello\n"
c.sendall(b"DATA 5 0644\n" + body)
c.sendall(b"OK 0000000000000000000000000000000000000000000000000000000000000000\n")
c.shutdown(socket.SHUT_WR)
c.close()
EOF
	PIDS+=($!)
}

digest() { "$BB" sha256sum "$1" | cut -d' ' -f1; }

# ---------------------------------------------------------------- section 1
echo "== 1. flags and usage"
"$BB" fetch --help 2>&1 | grep -q -- '--serve' && ok || fail "fetch --help missing --serve"
"$BB" ssh --help 2>&1 | grep -q -- '--get' && ok || fail "ssh --help missing --get"
"$BB" ssh --help 2>&1 | grep -q -- '--put' && ok || fail "ssh --help missing --put"
"$BB" dial --help 2>&1 | grep -q -- '--fetch' && ok || fail "dial --help missing --fetch"
"$BB" catch --help 2>&1 | grep -q -- '--fetch' && ok || fail "catch --help missing --fetch"

# ---------------------------------------------------------------- section 2
echo "== 2. option validation"
rc=0; "$BB" dial --ssh --fetch -k x 127.0.0.1:1 >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "dial --ssh --fetch must be refused"
rc=0; "$BB" catch --ssh --fetch get a b -k x >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "catch --ssh --fetch must be refused"
rc=0; "$BB" catch --fetch -M get a b -k x >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "catch --fetch -M must be refused"
rc=0; "$BB" catch --fetch copy a b -k x >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "catch --fetch copy must be refused (get|put only)"
rc=0; "$BB" catch --fetch get onlyone -k x >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "catch --fetch with one path must be refused"

# ---------------------------------------------------------------- section 3
echo "== 3. the fetch applet over TCP"
head -c 300000 /dev/urandom > big.bin
chmod 640 big.bin
np; freeport; TP=$PORT
serve_tcp "$TP" srv.log
sleep 0.2
"$BB" fetch get 127.0.0.1 "$TP" big.bin big.copy 2>cli.err && ok || fail "fetch get failed ($(cat cli.err))"
[[ "$(digest big.copy)" == "$(digest big.bin)" ]] && ok || fail "fetch get: digest mismatch"
[[ "$("$BB" stat -c %a big.copy)" == "640" ]] && ok || fail "fetch get: mode not applied ($("$BB" stat -c %a big.copy))"

np; freeport; TP=$PORT
serve_tcp "$TP" srv.log
sleep 0.2
"$BB" fetch put 127.0.0.1 "$TP" big.bin big.up 2>cli.err && ok || fail "fetch put failed ($(cat cli.err))"
[[ "$(digest big.up)" == "$(digest big.bin)" ]] && ok || fail "fetch put: digest mismatch"

: > empty
np; freeport; TP=$PORT
serve_tcp "$TP" srv.log
sleep 0.2
"$BB" fetch get 127.0.0.1 "$TP" empty empty.copy 2>cli.err \
	&& [[ "$(digest empty.copy)" == "$(digest empty)" ]] \
	&& ok || fail "fetch get of an empty file failed"
np; freeport; TP=$PORT
serve_tcp "$TP" srv.log
sleep 0.2
"$BB" fetch put 127.0.0.1 "$TP" empty empty.up 2>cli.err \
	&& [[ -f empty.up && ! -s empty.up ]] \
	&& ok || fail "fetch put of an empty file failed"

np; freeport; TP=$PORT
serve_tcp "$TP" srv.log
sleep 0.2
rc=0; "$BB" fetch get 127.0.0.1 "$TP" no-such-file x.copy 2>cli.err || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "fetch get of a missing file must fail"
[[ ! -e x.copy ]] && ok || fail "failed fetch get left a file behind"

mkdir -p putdir; chmod 555 putdir
np; freeport; TP=$PORT
serve_tcp "$TP" srv.log
sleep 0.2
rc=0; "$BB" fetch put 127.0.0.1 "$TP" big.bin putdir/x 2>cli.err || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "fetch put into an unwritable dir must fail"
[[ ! -e putdir/x ]] && ok || fail "failed fetch put left a file behind"
chmod 755 putdir

np; freeport; TP=$PORT
fake_bad_digest "$TP" bad.log
sleep 0.2
rc=0; "$BB" fetch get 127.0.0.1 "$TP" anything bad.copy 2>cli.err || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "a wrong digest must fail the transfer"

# ---------------------------------------------------------------- section 4
echo "== 4. ssh --get/--put through the sshd fetch subsystem"
if command -v ssh-keygen >/dev/null 2>&1; then
	mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
	ssh-keygen -q -t ed25519 -f "$TMP/ident" -N '' >/dev/null 2>&1
	cp "$TMP/ident.pub" "$TMP/authorized_keys"
	chmod 600 "$TMP/authorized_keys"
	np; freeport; SP=$PORT
	"$BB" sshd -p "$SP" -b 127.0.0.1 -a "$TMP/authorized_keys" >sshd.log 2>&1 &
	SPID=$!; PIDS+=("$SPID")
	for _ in $(seq 1 50); do "$BB" nc -z 127.0.0.1 "$SP" 2>/dev/null && break; sleep 0.1; done
	SSH() { HOME="$TMP/home" timeout 30 "$BB" ssh -i "$TMP/ident" -p "$SP" -o StrictHostKeyChecking=no "user@127.0.0.1" "$@"; }

	SSH --get big.bin big.ssh 2>ssh.err && ok || fail "ssh --get failed ($(cat ssh.err))"
	[[ "$(digest big.ssh)" == "$(digest big.bin)" ]] && ok || fail "ssh --get: digest mismatch"

	SSH --put big.bin big.sshput 2>ssh.err && ok || fail "ssh --put failed ($(cat ssh.err))"
	[[ "$(digest big.sshput)" == "$(digest big.bin)" ]] && ok || fail "ssh --put: digest mismatch"

	rc=0; SSH --get no-such-file x.ssh 2>ssh.err || rc=$?
	[[ "$rc" -ne 0 ]] && ok || fail "ssh --get of a missing file must fail (rc=$rc)"
	# A failed --get leaves either nothing (cleanup succeeded) or an EMPTY
	# file: the sandbox denies unlink, but the local file is opened before
	# auth, before any body byte exists - so partial data must never survive.
	if [[ -e x.ssh ]]; then
		[[ ! -s x.ssh ]] && ok || fail "failed ssh --get left partial data behind"
	else
		ok
	fi
else
	skip "no ssh-keygen: ssh --get/--put cases"
fi

# ---------------------------------------------------------------- section 5
echo "== 5. dial --fetch + catch --fetch over the callback"
if command -v ssh-keygen >/dev/null 2>&1; then
	KEY="ft-k-$$"
	np; freeport; CP=$PORT; np; freeport; RP=$PORT
	HOME="$TMP/home" "$BB" catch --fetch get big.bin big.rev \
		--ssh-port "$RP" -p "$CP" -k "$KEY" >c.err 2>&1 &
	CPID=$!; PIDS+=("$CPID")
	HOME="$TMP/home" "$BB" dial --fetch -r --max-retries 15 --retry-delay 1 -w 4 -k "$KEY" \
		"127.0.0.1:$CP" >d.err 2>&1 &
	DPID=$!; PIDS+=("$DPID")
	for _ in $(seq 1 100); do
		[[ "$(grep -c 'reverse fetch:' c.err 2>/dev/null)" -ge 1 ]] && break
		sleep 0.1
	done
	for _ in $(seq 1 100); do
		wait "$CPID" 2>/dev/null; kill -0 "$CPID" 2>/dev/null || break
		sleep 0.2
	done
	[[ "$(digest big.rev)" == "$(digest big.bin)" ]] \
		&& ok || fail "catch --fetch get: digest mismatch ($(cat c.err d.err | tail -2))"

	np; freeport; CP=$PORT; np; freeport; RP=$PORT
	HOME="$TMP/home" "$BB" catch --fetch put big.bin big.revput \
		--ssh-port "$RP" -p "$CP" -k "$KEY" >c2.err 2>&1 &
	CPID=$!; PIDS+=("$CPID")
	HOME="$TMP/home" "$BB" dial --fetch -r --max-retries 15 --retry-delay 1 -w 4 -k "$KEY" \
		"127.0.0.1:$CP" >d2.err 2>&1 &
	DPID=$!; PIDS+=("$DPID")
	for _ in $(seq 1 100); do
		[[ "$(grep -c 'reverse fetch:' c2.err 2>/dev/null)" -ge 1 ]] && break
		sleep 0.1
	done
	for _ in $(seq 1 100); do
		wait "$CPID" 2>/dev/null; kill -0 "$CPID" 2>/dev/null || break
		sleep 0.2
	done
	[[ "$(digest big.revput)" == "$(digest big.bin)" ]] \
		&& ok || fail "catch --fetch put: digest mismatch"

	# A 5 MB file: bigger than the SSH channel's initial window, so the
	# transfer is only possible if window adjusts flow back across the
	# whole chain (fetch child <- sshd pump <- TLS bridge <- catch relay).
	head -c 5000000 /dev/urandom > huge.bin
	np; freeport; CP=$PORT; np; freeport; RP=$PORT
	HOME="$TMP/home" "$BB" catch --fetch get huge.bin huge.rev \
		--ssh-port "$RP" -p "$CP" -k "$KEY" >c5.err 2>&1 &
	CPID=$!; PIDS+=("$CPID")
	HOME="$TMP/home" "$BB" dial --fetch -r --max-retries 15 --retry-delay 1 -w 4 -k "$KEY" \
		"127.0.0.1:$CP" >d5.err 2>&1 &
	PIDS+=($!)
	for _ in $(seq 1 100); do
		[[ "$(grep -c 'reverse fetch:' c5.err 2>/dev/null)" -ge 1 ]] && break
		sleep 0.1
	done
	for _ in $(seq 1 100); do
		wait "$CPID" 2>/dev/null; kill -0 "$CPID" 2>/dev/null || break
		sleep 0.2
	done
	[[ "$(digest huge.rev)" == "$(digest huge.bin)" ]] \
		&& ok || fail "catch --fetch get of 5 MB: digest mismatch"

	# A missing remote file: the fetch child's failure must become catch's
	# own exit status.
	np; freeport; CP=$PORT; np; freeport; RP=$PORT
	HOME="$TMP/home" "$BB" catch --fetch get no-such-file x.rev \
		--ssh-port "$RP" -p "$CP" -k "$KEY" >c3.err 2>&1 &
	CPID=$!; PIDS+=("$CPID")
	HOME="$TMP/home" "$BB" dial --fetch -r --max-retries 15 --retry-delay 1 -w 4 -k "$KEY" \
		"127.0.0.1:$CP" >d3.err 2>&1 &
	PIDS+=($!)
	for _ in $(seq 1 100); do
		[[ "$(grep -c 'reverse fetch:' c3.err 2>/dev/null)" -ge 1 ]] && break
		sleep 0.1
	done
	FRC=0
	for _ in $(seq 1 100); do
		wait "$CPID" 2>/dev/null
		if ! kill -0 "$CPID" 2>/dev/null; then wait "$CPID"; FRC=$?; break; fi
		sleep 0.2
	done
	[[ "$FRC" -ne 0 ]] && ok || fail "catch --fetch must exit nonzero on a failed transfer (rc=$FRC)"
	[[ ! -e x.rev ]] && ok || fail "failed catch --fetch left a file behind"

	# A wrong passphrase must never transfer anything.
	np; freeport; CP=$PORT; np; freeport; RP=$PORT
	HOME="$TMP/home" "$BB" catch --fetch get big.bin leak.rev \
		--ssh-port "$RP" -p "$CP" -k RIGHT-$$ >c4.err 2>&1 &
	CPID=$!; PIDS+=("$CPID")
	HOME="$TMP/home" "$BB" dial --fetch --max-retries 2 --retry-delay 1 -w 4 -k WRONG-$$ \
		"127.0.0.1:$CP" >d4.err 2>&1 || true
	sleep 1
	[[ ! -e leak.rev ]] && ok || fail "file appeared without auth"
else
	skip "no ssh-keygen: reverse fetch cases"
fi

echo "fetch-transfer: $PASS pass, $FAIL fail, $SKIP skip"
[[ "$FAIL" -eq 0 ]]
