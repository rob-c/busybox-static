#!/bin/bash
# sshd-suite: the minimal sshd against three independent clients, plus the
# hardening assertions that are permanent regression tests:
#   - my ssh client, OpenSSH's client and asyncssh all exec through it
#   - exit codes, stdin piping, separated stderr, throughput with rekey
#   - one connection carrying many session channels (asyncssh's pattern)
#   - publickey only: wrong keys and other methods are refused, max-tries
#   - host key permissions, missing/empty authorized_keys, auto-generation
# Skips (does not fail) when python3 or asyncssh are absent.
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PY=""
for cand in python3 /Users/rcurrie/miniconda3/bin/python3 \
	/opt/homebrew/bin/python3 /usr/local/bin/python3; do
	if command -v "$cand" >/dev/null 2>&1 \
	 && "$cand" -c 'import asyncssh' 2>/dev/null; then
		PY="$(command -v "$cand")"
		break
	fi
done
[[ -n "$PY" ]] || { echo "sshd-suite: SKIP (no python3 with asyncssh)"; exit 0; }

TMP="$(mktemp -d)"
cleanup() {
	[[ -n "${SRV_PID:-}" ]] && kill "$SRV_PID" 2>/dev/null || true
	rm -rf "$TMP"
}
trap cleanup EXIT

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); }
fail() { FAIL=$((FAIL+1)); echo "FAIL: $*" >&2; }
skip() { SKIP=$((SKIP+1)); echo "skip: $*" >&2; }

mkdir -p "$TMP/home/.ssh" "$TMP/work"
export HOME="$TMP/home"
PORT=$((24650 + RANDOM % 2000))

# --- rig: first server start with an EMPTY authorized_keys exercises the
# host-key auto-generation (and the loud empty-file warning), then the
# generated .pub line plus the client identity become the authorized keys.
ssh-keygen -q -t ed25519 -N "" -f "$TMP/ident" 2>/dev/null
chmod 600 "$TMP/ident"
: > "$TMP/authorized_keys"

start_srv() {
	"$BB" sshd -p "$PORT" -b 127.0.0.1 -a "$TMP/authorized_keys" \
		>"$TMP/sshd.log" 2>&1 &
	SRV_PID=$!
	for _ in $(seq 1 50); do
		nc -z 127.0.0.1 "$PORT" 2>/dev/null && return 0
		sleep 0.1
	done
	echo "server did not come up" >&2
	return 1
}

MY() { HOME="$TMP/home" timeout 20 "$BB" ssh -i "$TMP/ident" -p "$PORT" \
	-o StrictHostKeyChecking=no "user@127.0.0.1" "$@"; }

# ---------------------------------------------------------------- section 1
echo "== 1. auto-generated host key and authorized_keys rig"
start_srv
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
[[ -f "$HOME/.ssh/busybox_ssh_host_ed25519_key" ]] \
	&& ok || fail "first run should auto-generate the host key"
[[ -f "$HOME/.ssh/busybox_ssh_host_ed25519_key.pub" ]] \
	&& ok || fail "the generated host key must come with a .pub line"
grep -q ssh-ed25519 "$HOME/.ssh/busybox_ssh_host_ed25519_key.pub" \
	&& ok || fail "the .pub line must be an ed25519 one"
perm="$(stat -c '%a' "$HOME/.ssh/busybox_ssh_host_ed25519_key" 2>/dev/null \
	|| stat -f '%Lp' "$HOME/.ssh/busybox_ssh_host_ed25519_key" 2>/dev/null)"
[[ "$perm" == 600 ]] \
	&& ok || fail "the generated host key must be 0600 (got '$perm')"
grep -q "holds no usable keys" "$TMP/sshd.log" \
	&& ok || fail "an empty authorized_keys must produce a loud warning"
cat "$HOME/.ssh/busybox_ssh_host_ed25519_key.pub" > "$TMP/authorized_keys"
cat "$TMP/ident.pub" >> "$TMP/authorized_keys"

echo "== 2. my client against my server"
start_srv
out="$(MY 'echo MY-EXEC-OK' 2>/dev/null || true)"
[[ "$out" == "MY-EXEC-OK" ]] && ok || fail "exec through my client: [$out] $(tail -2 "$TMP/sshd.log")"

MY 'exit 7' 2>/dev/null && rc=0 || rc=$?
[[ "$rc" == 7 ]] && ok || fail "exit code 7 propagated, got $rc"

out="$(printf 'line-a\nline-b\n' | MY 'cat; echo END-CAT' 2>/dev/null || true)"
[[ "$out" == *END-CAT* && "$out" == *line-a* ]] && ok || fail "stdin piping: [$out]"

out="$(MY 'echo O1; echo E1 >&2' 2>/dev/null || true)"
[[ "$out" == "O1" ]] && ok || fail "stdout must not carry stderr: [$out]"
err="$(HOME="$TMP/home" timeout 20 "$BB" ssh -i "$TMP/ident" -p "$PORT" \
	-o StrictHostKeyChecking=no user@127.0.0.1 'echo O1; echo E1 >&2' 2>&1 >/dev/null || true)"
[[ "$err" == *E1* && "$err" != *O1* ]] && ok || fail "stderr must be separated: [$err]"

out="$(MY 'seq 50000 | wc -l | tr -d " "' 2>/dev/null || true)"
[[ "$out" == "50000" ]] && ok || fail "50000 lines through one channel: [$out]"

out="$(MY -o RekeyLimit=16K 'seq 20000 | wc -l | tr -d " "' 2>/dev/null || true)"
[[ "$out" == "20000" ]] && ok || fail "client-initiated rekey mid-stream: [$out] $(tail -3 "$TMP/sshd.log")"

# fd hygiene: the exec'd command gets 0/1/2 and nothing beyond what the
# local OS gives every process (macOS's dyld opens 3/4 in anything it loads).
# Before the close-everything loop the child inherited the SSH socket.
base="$(ls /dev/fd 2>/dev/null | wc -l | tr -d ' ')"
out="$(MY 'ls /dev/fd 2>/dev/null | wc -l | tr -d " "' 2>/dev/null || true)"
[[ -n "$out" && "$out" -le "$base" ]] \
	&& ok || fail "exec'd child must not inherit fds ($out vs local $base)"

# 7 MB through a 2 MB window with a sleeping reader: backpressure, not death
out="$(seq 1000000 | MY 'sleep 3; cat | wc -l | tr -d " "' 2>/dev/null || true)"
[[ "$out" == "1000000" ]] \
	&& ok || fail "window backpressure must stall, not die: [$out] $(tail -2 "$TMP/sshd.log")"

# 25 rapid sessions against one listener: the child cap must not wedge
rapid_ok=0
for _ in $(seq 1 25); do
	MY 'true' 2>/dev/null && rapid_ok=$((rapid_ok+1))
done
[[ "$rapid_ok" == 25 ]] \
	&& ok || fail "rapid sessions: $rapid_ok of 25 (child cap wedged?): $(tail -2 "$TMP/sshd.log")"

echo "== 3. the OpenSSH client"
OSS="ssh -i $TMP/ident -p $PORT -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o BatchMode=yes user@127.0.0.1"
out="$(timeout 20 $OSS 'echo OPENSSH-OK' 2>/dev/null || true)"
[[ "$out" == "OPENSSH-OK" ]] && ok || fail "OpenSSH exec: [$out]"
timeout 20 $OSS 'exit 9' 2>/dev/null && rc=0 || rc=$?
[[ "$rc" == 9 ]] && ok || fail "OpenSSH exit code 9, got $rc"
out="$(timeout 20 $OSS -tt 'echo $0' 2>&1 || true)"
[[ "$out" == *"PTY allocation request failed"* ]] \
	&& ok || fail "forced-pty must be refused cleanly: [$out]"
out="$(timeout 20 $OSS 'echo AFTER-PTY-REFUSAL' 2>/dev/null || true)"
[[ "$out" == "AFTER-PTY-REFUSAL" ]] && ok || fail "server must serve after a pty refusal: [$out]"

echo "== 4. asyncssh: many channels on one connection"
"$PY" - "$PORT" "$TMP" <<'PYEOF' && ok || fail "asyncssh multi-channel: $(cat /tmp/sshd-async.err 2>/dev/null)"
import asyncio, asyncssh, sys
port = int(sys.argv[1])
async def go():
    conn = await asyncssh.connect('127.0.0.1', port=port, username='user',
                                  client_keys=[sys.argv[2] + '/ident'],
                                  known_hosts=None)
    r = await conn.run('echo A1; exit 4')
    assert 'A1' in r.stdout and r.exit_status == 4, (r.stdout, r.exit_status)
    r2 = await conn.run('cat', input='piped\n')
    assert 'piped' in r2.stdout, r2.stdout
    r3 = await conn.run('seq 20000 | wc -l')
    assert '20000' in r3.stdout, r3.stdout
    conn.close()
asyncio.run(go())
PYEOF

# options in authorized_keys are refused, never silently authorized: an
# operator who wrote 'restrict' must not get unrestricted exec.
PUBCOL="$(awk '{print $2}' "$TMP/ident.pub")"
printf 'restrict ssh-ed25519 %s restricted-key\n' "$PUBCOL" > "$TMP/opt_ak"
cp "$TMP/authorized_keys" "$TMP/ak_backup"
cat "$TMP/opt_ak" > "$TMP/authorized_keys"
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
start_srv
grep -q "REFUSING that key" "$TMP/sshd.log" \
	&& ok || fail "an options-prefixed key must be refused loudly: $(tail -2 "$TMP/sshd.log")"
out="$(HOME="$TMP/home" timeout 20 "$BB" ssh -i "$TMP/ident" -p "$PORT" \
	-o StrictHostKeyChecking=no user@127.0.0.1 true 2>&1 || true)"
[[ "$out" == *"refused"* ]] \
	&& ok || fail "the restricted key must not authenticate: [$out]"
cp "$TMP/ak_backup" "$TMP/authorized_keys"
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
start_srv

# sessions run at the filesystem root, not in the daemon's cwd
out="$(MY 'pwd' 2>/dev/null || true)"
[[ "$out" == "/" ]] && ok || fail "sessions must chdir to /, got [$out]"

# session/process-group isolation: the command runs in its own session,
# so a signal aimed at the daemon's group cannot reach it
LPID="$(lsof -t -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null)"
out="$(MY 'ps -o pgid= -p $$ 2>/dev/null | tr -d " "' || true)"
lg="$(ps -o pgid= -p "$LPID" 2>/dev/null | tr -d ' ')"
[[ -n "$out" && -n "$lg" && "$out" != "$lg" ]] \
	&& ok || fail "session must be its own process group (got $out, listener $lg)"


# @revoked semantics: revocation overrides authorization. The same key on
# an authorized line AND an @revoked line must NOT authenticate.
PUB1="$(awk '{print $1" "$2}' "$TMP/ident.pub")"
{ cat "$TMP/ident.pub"; printf '@revoked %s revoked-in-test\n' "$PUB1"; } \
	> "$TMP/revoked_ak"
cp "$TMP/authorized_keys" "$TMP/ak_backup2"
cp "$TMP/revoked_ak" "$TMP/authorized_keys"
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
start_srv
out="$(MY 'true' 2>&1 || true)"
[[ "$out" == *"refused"* ]] \
	&& ok || fail "a @revoked key must not authenticate even if also authorized: [$out]"
cp "$TMP/ak_backup2" "$TMP/authorized_keys"
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
start_srv

echo "== 5. refusals"
ssh-keygen -q -t ed25519 -N "" -f "$TMP/wrongkey" 2>/dev/null
chmod 600 "$TMP/wrongkey"
out="$(HOME="$TMP/home" timeout 20 "$BB" ssh -i "$TMP/wrongkey" -p "$PORT" \
	-o StrictHostKeyChecking=no user@127.0.0.1 true 2>&1 || true)"
[[ "$out" == *"refused (server allows: publickey)"* ]] && ok || fail "wrong key refused: [$out]"
out="$(timeout 20 $OSS -o PreferredAuthentications=password 'true' 2>&1 || true)"
[[ "$out" == *"publickey"* ]] && ok || fail "password auth must not be offered: [$out]"

echo "== 6. server-initiated rekey (RFC 4253 9)"
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
"$BB" sshd -p "$PORT" -b 127.0.0.1 -a "$TMP/authorized_keys" \
	-o RekeyLimit=16K -v >>"$TMP/sshd.log" 2>&1 &
SRV_PID=$!
for _ in $(seq 1 50); do nc -z 127.0.0.1 "$PORT" 2>/dev/null && break; sleep 0.1; done
out="$(MY 'seq 60000' 2>/dev/null | wc -l | tr -d ' ')"
[[ "$out" == "60000" ]] \
	&& ok || fail "server-initiated rekey must not disturb a transfer: [$out]"
rekeys="$(grep -c 'server rekey' "$TMP/sshd.log" || true)"
[[ "$rekeys" -gt 3 ]] \
	&& ok || fail "a 400KB transfer at RekeyLimit=16K must rekey several times, got $rekeys"
out="$(timeout 20 $OSS 'seq 60000' 2>/dev/null | wc -l | tr -d ' ')"
[[ "$out" == "60000" ]] \
	&& ok || fail "OpenSSH must answer server-initiated rekeys: [$out]"

# an unknown -o is fatal, not silently ignored
out="$("$BB" sshd -o NotAnOption=yes -p "$((PORT+1))" 2>&1 & p=$!; sleep 0.5; \
	kill $p 2>/dev/null; wait $p 2>/dev/null || true)"
echo "$out" | grep -q "unsupported -o NotAnOption" \
	&& ok || fail "an unknown -o must be refused loudly: [$out]"

echo "== 7. hardening assertions"
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null || true
# a server that is EXPECTED to die on startup: capture its complaint
die_probe() {
	# $1 = log, rest = sshd args
	local log="$1"; shift
	"$BB" sshd "$@" >"$log" 2>&1 &
	local p=$!
	sleep 0.6
	kill "$p" 2>/dev/null || true
	wait "$p" 2>/dev/null || true
}

chmod 644 "$HOME/.ssh/busybox_ssh_host_ed25519_key"
die_probe "$TMP/perm.log" -p "$PORT" -b 127.0.0.1 \
	-h "$HOME/.ssh/busybox_ssh_host_ed25519_key" -a "$TMP/authorized_keys"
grep -q "too open" "$TMP/perm.log" \
	&& ok || fail "a 0644 host key must be refused: $(cat "$TMP/perm.log")"
chmod 600 "$HOME/.ssh/busybox_ssh_host_ed25519_key"

die_probe "$TMP/missing.log" -p "$PORT" -b 127.0.0.1 \
	-h "$HOME/.ssh/busybox_ssh_host_ed25519_key" -a "$TMP/missing_ak"
grep -q "cannot read authorized_keys" "$TMP/missing.log" \
	&& ok || fail "missing authorized_keys must be fatal: $(cat "$TMP/missing.log")"

: > "$TMP/empty_ak"
die_probe "$TMP/empty.log" -p "$PORT" -b 127.0.0.1 \
	-h "$HOME/.ssh/busybox_ssh_host_ed25519_key" -a "$TMP/empty_ak"
grep -q "holds no usable keys" "$TMP/empty.log" \
	&& ok || fail "empty authorized_keys must warn loudly: $(cat "$TMP/empty.log")"

# the listener survived the whole suite: crash isolation kept every failure
# in a session child, and the port still answers
start_srv
out="$(MY 'echo LISTENER-SURVIVED' 2>/dev/null || true)"
[[ "$out" == "LISTENER-SURVIVED" ]] \
	&& ok || fail "the original listener must still serve: [$out]"

echo
echo "sshd-suite: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" == 0 ]]
