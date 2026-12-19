#!/bin/bash
# Connect-back TLS debug terminal (dial payload + catch operator) suite.
# Covers passphrase (TLS-PSK) and mTLS auth, rejection of bad credentials,
# PTY allocation, initial + live window resize, and HTTP CONNECT proxying.
# Self-contained: loopback only, no internet. PTY/proxy cases need python3;
# mTLS cases need openssl. Missing deps are skipped, not failed.
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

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
# Advance $PORT in the current shell (NOT via $(...), which is a subshell and
# would never persist the increment, handing every test the same port).
np() { PORT=$((PORT + 1)); }

# Let the session finish flushing, then make sure catch is gone (never a bare
# wait, which would block forever if the pairing dial never connected).
reap() { sleep 0.3; kill "$1" >/dev/null 2>&1 || true; wait "$1" 2>/dev/null || true; }

# Block until a local TCP port is accepting, using busybox's own nc -z.
wait_port() {
	local i
	for i in $(seq 1 60); do
		"$BB" nc -z 127.0.0.1 "$1" >/dev/null 2>&1 && return 0
		sleep 0.1
	done
	return 1
}

# dial retries so a slow catch startup is never a race (and exercises -r).
RETRY=(-r --max-retries 15 --retry-delay 1 -w 4)

# 1. --caps advertises dial and catch (feature list + agent-tool discovery rows)
caps="$("$BB" --caps --format json)"
[[ "$caps" == *'"dial"'* ]] && ok || fail "--caps missing dial"
[[ "$caps" == *'"catch"'* ]] && ok || fail "--caps missing catch"
tools="$("$BB" --caps --tools)"
[[ "$tools" == *'"name":"dial"'* ]] && ok || fail "--caps --tools missing dial row"
[[ "$tools" == *'"name":"catch"'* ]] && ok || fail "--caps --tools missing catch row"

# 2. Passphrase pipe-mode roundtrip
np; p=$PORT; key="k-pipe-$$"
( printf 'echo RT-$((6*7))\nexit\n'; sleep 1 ) | "$BB" catch -p "$p" -k "$key" -T > c.out 2>/dev/null &
cp=$!; PIDS+=("$cp")
timeout 30 "$BB" dial -T "${RETRY[@]}" -k "$key" "127.0.0.1:$p" sh >/dev/null 2>&1 || true
reap "$cp"
grep -q '^RT-42$' c.out && ok || fail "passphrase pipe roundtrip (got: $(tr '\n' '|' < c.out))"

# 3. Wrong passphrase => no shell, dial fails fast
np; p=$PORT
( sleep 1.5 ) | "$BB" catch -p "$p" -k RIGHT-$$ -T > c2.out 2>/dev/null &
cp=$!; PIDS+=("$cp"); sleep 0.5
rc=0; timeout 10 "$BB" dial -T -k WRONG-$$ "127.0.0.1:$p" sh >/dev/null 2>&1 || rc=$?
reap "$cp"
[[ "$rc" -ne 0 ]] && ok || fail "wrong passphrase should fail dial"
[[ ! -s c2.out ]] && ok || fail "wrong passphrase leaked a shell ($(cat c2.out))"

# 4. dial refuses to run with no auth at all
rc=0; "$BB" dial -T "127.0.0.1:1" sh >/dev/null 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] && ok || fail "dial must refuse unauthenticated"

# 5. PTY mode + initial/live window resize (needs python3)
if command -v python3 >/dev/null 2>&1; then
	np; p=$PORT; key="k-pty-$$"
	out="$(timeout 30 python3 - "$BB" "$p" "$key" <<'PY'
import os, pty, struct, fcntl, termios, subprocess, time, select, sys
B, port, key = sys.argv[1], sys.argv[2], sys.argv[3]
pid, fd = pty.fork()
if pid == 0:
    os.execv(B, [B, "catch", "-p", port, "-k", key]); os._exit(127)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 137, 0, 0))
time.sleep(0.6)
d = subprocess.Popen([B, "dial", "-r", "--max-retries", "15", "--retry-delay", "1",
                      "-k", key, "127.0.0.1:" + port, "sh"], stderr=subprocess.DEVNULL)
time.sleep(0.8)
os.write(fd, b"tty; stty size\n"); time.sleep(0.4)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 200, 0, 0))
time.sleep(0.3); os.write(fd, b"stty size\n"); time.sleep(0.3)
os.write(fd, b"exit\n")
buf = b""; dl = time.time() + 4
while time.time() < dl:
    r, _, _ = select.select([fd], [], [], 0.3)
    if r:
        try: c = os.read(fd, 4096)
        except OSError: break
        if not c: break
        buf += c
try: d.wait(timeout=3)
except Exception: d.kill()
t = buf.decode("utf-8", "replace")
print("ISTTY" if "/dev/" in t else "NOTTY")
print("INIT" if "24 137" in t else "NOINIT")
print("RESIZE" if "50 200" in t else "NORESIZE")
PY
)" || out="TIMEOUT"
	[[ "$out" == *ISTTY* ]]  && ok || fail "PTY mode: remote has no tty"
	[[ "$out" == *INIT* ]]   && ok || fail "PTY mode: initial window size not applied"
	[[ "$out" == *RESIZE* ]] && ok || fail "PTY mode: live resize not applied"
else
	skip "PTY has-tty (no python3)"; skip "PTY initial size"; skip "PTY live resize"
fi

# 6. HTTP CONNECT proxy (needs python3)
if command -v python3 >/dev/null 2>&1; then
	np; pp=$PORT; np; p=$PORT; key="k-proxy-$$"
	python3 - "$pp" <<'PY' 2>mp.err &
import socket, sys, threading, select
lp = int(sys.argv[1])
def splice(a, b):
    try:
        while True:
            r, _, _ = select.select([a, b], [], [], 5)
            if not r: break
            for s in r:
                d = s.recv(65536)
                if not d: return
                (b if s is a else a).sendall(d)
    except OSError: pass
def handle(c):
    req = b""
    while b"\r\n\r\n" not in req:
        d = c.recv(4096)
        if not d: c.close(); return
        req += d
    parts = req.split(b"\r\n", 1)[0].split()
    if len(parts) < 2 or parts[0] != b"CONNECT":
        c.sendall(b"HTTP/1.1 400 Bad\r\n\r\n"); c.close(); return
    host, _, port = parts[1].partition(b":")
    try: up = socket.create_connection((host.decode(), int(port)), timeout=5)
    except OSError: c.sendall(b"HTTP/1.1 502 Bad\r\n\r\n"); c.close(); return
    up.settimeout(None)
    c.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
    splice(c, up); c.close(); up.close()
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", lp)); s.listen(8)
while True:
    conn, _ = s.accept()
    threading.Thread(target=handle, args=(conn,), daemon=True).start()
PY
	proxypid=$!; PIDS+=("$proxypid")
	wait_port "$pp" || true
	# catch -L keeps listening, so the nc -z readiness probe (which fails a
	# TLS handshake) does not consume its only accept(); kill it when done.
	( printf 'echo PROXY-$((7*8))\nexit\n'; sleep 1 ) | "$BB" catch -L -p "$p" -k "$key" -T > pc.out 2>/dev/null &
	cp=$!; PIDS+=("$cp"); wait_port "$p" || true
	timeout 20 "$BB" dial -T -x "http://127.0.0.1:$pp" -k "$key" "127.0.0.1:$p" sh >/dev/null 2>/dev/null || true
	reap "$cp"
	kill "$proxypid" 2>/dev/null || true
	grep -q '^PROXY-56$' pc.out && ok || fail "HTTP CONNECT proxy (got: $(tr '\n' '|' < pc.out))"
else
	skip "proxy (no python3)"
fi

# 6b. HTTP CONNECT proxy that REQUIRES Basic auth: credentials in the -x URL
#     (user:pass@host) tunnel through; wrong/absent credentials get a clean 407.
if command -v python3 >/dev/null 2>&1; then
	np; pp=$PORT; np; p=$PORT; key="k-aproxy-$$"; cred="alice:s3cret-$$"
	python3 - "$pp" "$cred" <<'PY' 2>ap.err &
import socket, sys, threading, select, base64
lp = int(sys.argv[1]); want = b"Basic " + base64.b64encode(sys.argv[2].encode())
def splice(a, b):
    try:
        while True:
            r, _, _ = select.select([a, b], [], [], 5)
            if not r: break
            for s in r:
                d = s.recv(65536)
                if not d: return
                (b if s is a else a).sendall(d)
    except OSError: pass
def handle(c):
    req = b""
    while b"\r\n\r\n" not in req:
        d = c.recv(4096)
        if not d: c.close(); return
        req += d
    lines = req.split(b"\r\n"); parts = lines[0].split()
    if len(parts) < 2 or parts[0] != b"CONNECT":
        c.sendall(b"HTTP/1.1 400 Bad\r\n\r\n"); c.close(); return
    auth = None
    for ln in lines[1:]:
        if ln.lower().startswith(b"proxy-authorization:"):
            auth = ln.split(b":", 1)[1].strip()
    if auth != want:
        c.sendall(b"HTTP/1.1 407 Proxy Authentication Required\r\n"
                  b"Proxy-Authenticate: Basic realm=\"x\"\r\n\r\n"); c.close(); return
    host, _, port = parts[1].partition(b":")
    try: up = socket.create_connection((host.decode(), int(port)), timeout=5)
    except OSError: c.sendall(b"HTTP/1.1 502 Bad\r\n\r\n"); c.close(); return
    up.settimeout(None); c.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
    splice(c, up); c.close(); up.close()
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", lp)); s.listen(8)
while True:
    conn, _ = s.accept()
    threading.Thread(target=handle, args=(conn,), daemon=True).start()
PY
	proxypid=$!; PIDS+=("$proxypid")
	wait_port "$pp" || true
	( printf 'echo APROXY-$((8*9))\nexit\n'; sleep 1 ) | "$BB" catch -L -p "$p" -k "$key" -T > ap.out 2>/dev/null &
	cp=$!; PIDS+=("$cp"); wait_port "$p" || true
	# Correct credentials in the proxy URL: the session must come through.
	timeout 20 "$BB" dial -T -x "http://$cred@127.0.0.1:$pp" -k "$key" "127.0.0.1:$p" sh >/dev/null 2>/dev/null || true
	grep -q '^APROXY-72$' ap.out && ok || fail "proxy Basic auth: session via user:pass@ (got: $(tr '\n' '|' < ap.out))"
	# Wrong credentials: no session, dial fails, and it names the 407.
	rc=0; timeout 10 "$BB" dial -T -x "http://alice:WRONG@127.0.0.1:$pp" -k "$key" "127.0.0.1:$p" sh >/dev/null 2>de.err || rc=$?
	[[ "$rc" -ne 0 ]] && ok || fail "proxy Basic auth: wrong password should fail dial"
	grep -qi '407' de.err && ok || fail "proxy Basic auth: 407 not reported (got: $(tr '\n' '|' < de.err))"
	# No credentials against an auth-required proxy: also a clean 407 failure.
	rc=0; timeout 10 "$BB" dial -T -x "http://127.0.0.1:$pp" -k "$key" "127.0.0.1:$p" sh >/dev/null 2>dn.err || rc=$?
	[[ "$rc" -ne 0 ]] && ok || fail "proxy Basic auth: missing creds should fail dial"
	reap "$cp"
	kill "$proxypid" 2>/dev/null || true
else
	skip "proxy Basic auth (no python3)"; skip "proxy auth wrong-pass fail"
	skip "proxy auth 407 reported"; skip "proxy auth missing-creds fail"
fi

# 7. mTLS server-auth + wrong-CA rejection (needs openssl)
if command -v openssl >/dev/null 2>&1; then
	openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
		-keyout srv.key -out srv.crt -days 1 -subj "/CN=localhost" \
		-addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1
	cat srv.crt srv.key > srv.pem
	openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
		-keyout other.key -out other.crt -days 1 -subj "/CN=localhost" \
		-addext "subjectAltName=DNS:localhost" >/dev/null 2>&1

	np; p=$PORT
	( printf 'echo MTLS-$((9*9))\nexit\n'; sleep 1 ) | "$BB" catch -p "$p" -f srv.pem -T > mc.out 2>/dev/null &
	cp=$!; PIDS+=("$cp")
	timeout 30 "$BB" dial -T "${RETRY[@]}" --cacert srv.crt -n localhost "127.0.0.1:$p" sh >/dev/null 2>&1 || true
	reap "$cp"
	grep -q '^MTLS-81$' mc.out && ok || fail "mTLS server-auth (got: $(tr '\n' '|' < mc.out))"

	np; p=$PORT
	( sleep 1.5 ) | "$BB" catch -p "$p" -f srv.pem -T > mc2.out 2>/dev/null &
	cp=$!; PIDS+=("$cp"); sleep 0.5
	rc=0; timeout 10 "$BB" dial -T --cacert other.crt -n localhost "127.0.0.1:$p" sh >/dev/null 2>&1 || rc=$?
	reap "$cp"
	[[ "$rc" -ne 0 ]] && ok || fail "mTLS wrong-CA should fail dial"
	[[ ! -s mc2.out ]] && ok || fail "mTLS wrong-CA leaked a shell"
else
	skip "mTLS server-auth (no openssl)"; skip "mTLS wrong-CA fail"; skip "mTLS wrong-CA leak"
fi

# ---- identity policy: catch -a PATTERN ------------------------------------
# The PSK identity is the only thing that says which payload connected. With an
# allow list, a non-matching payload must be refused *before* a shell exists,
# and the refusal must name it. The identity is captured in the handshake
# callback because mbedtls frees that state once the connection is up.
np; p=$PORT
"$BB" catch -p "$p" -k allowkey -L -T -v -a 'web-*' > id.out 2>&1 &
cp=$!; PIDS+=("$cp"); sleep 0.5
timeout 10 "$BB" dial -k allowkey -i web-01 -w 5 -T "127.0.0.1:$p" /bin/sh -c 'echo IDENTITY-MATCH' >/dev/null 2>&1
timeout 10 "$BB" dial -k allowkey -i db-01  -w 5 -T "127.0.0.1:$p" /bin/sh -c 'echo IDENTITY-MISMATCH' >/dev/null 2>&1
sleep 0.5; reap "$cp"
grep -q "identity=web-01" id.out && ok || fail "catch shows the payload identity"
grep -q "IDENTITY-MATCH" id.out && ok || fail "allow-listed identity gets a shell"
grep -q "IDENTITY-MISMATCH" id.out && fail "non-matching identity leaked a shell" || ok
grep -q "refusing payload identity 'db-01'" id.out && ok || fail "refusal names the payload"

# ---- --log FILE and -M (concurrent payloads) ------------------------------
# The transcript is the audit trail: it must contain the session header naming
# the payload's identity and the bytes the payload printed, and it must be
# created 0600. -M forks a child per session, so a second payload is served
# while the first is still connected.
np; p=$PORT; rm -f audit.log
"$BB" catch -p "$p" -k logkey -T -M -a 'web-*' --log audit.log > multi.out 2>&1 &
cp=$!; PIDS+=("$cp"); sleep 0.5
timeout 10 "$BB" dial -k logkey -i web-01 -w 5 -T "127.0.0.1:$p" /bin/sh -c 'sleep 1; echo SLOW-SESSION' >/dev/null 2>&1 &
d1=$!
sleep 0.3
timeout 10 "$BB" dial -k logkey -i web-02 -w 5 -T "127.0.0.1:$p" /bin/sh -c 'echo FAST-SESSION' >/dev/null 2>&1
wait $d1 2>/dev/null; sleep 0.4
alive=0; kill -0 "$cp" 2>/dev/null && alive=1
reap "$cp"
grep -q "identity=web-01" audit.log && ok || fail "--log records the session identity"
grep -q "SLOW-SESSION" audit.log && ok || fail "--log records session output"
grep -q "FAST-SESSION" audit.log && ok || fail "-M served the second payload concurrently"
[[ "$(stat -c %A audit.log 2>/dev/null || stat -f %Sp audit.log 2>/dev/null)" == "-rw-------" ]] && ok || fail "--log file is 0600"
[[ "$alive" -eq 1 ]] && ok || fail "listener survived a session with -M"

# ---- catch-first invite: -G/--gen-key, -p 0, --host, -q, --key-file, cert ----
# Start catch first with an ephemeral CSPRNG key and OS-assigned port (-p 0),
# capture the exact dial command it prints, and run THAT command to connect!
rm -f inv.out inv.err
( printf 'echo INVITE-OK-$((5*9))\nexit\n'; sleep 1.5 ) \
	| "$BB" catch -G -p 0 -b 127.0.0.1 -T > inv.out 2> inv.err &
cp=$!; PIDS+=("$cp")
for _ in $(seq 1 50); do grep -q 'busybox dial' inv.err 2>/dev/null && break; sleep 0.05; done
dial_cmd="$(grep 'busybox dial' inv.err | head -n 1 | sed 's/^[[:space:]]*//')"
[[ "$dial_cmd" == DIAL_KEY=*" busybox dial 127.0.0.1:"* ]] && ok \
	|| fail "catch -G -p 0 prints DIAL_KEY + real port (got: '$dial_cmd')"
if [[ -n "$dial_cmd" ]]; then
	# Execute the exact printed dial command (substituting this busybox binary + -T sh)
	run_cmd="${dial_cmd/busybox dial/\"$BB\" dial -T} sh"
	timeout 15 bash -c "$run_cmd" >/dev/null 2>&1 || true
fi
reap "$cp"
grep -q '^INVITE-OK-45$' inv.out && ok || fail "executing catch's printed dial command works end-to-end (got: $(tr '\n' '|' < inv.out))"

# --host overrides advertised host, --ssh includes --ssh, -i includes identity
rm -f inv2.err
( sleep 0.5 ) | "$BB" catch -G -p 0 -b 127.0.0.1 -H jump.example.test -i node-7 --ssh -T >/dev/null 2> inv2.err &
cp=$!; PIDS+=("$cp")
for _ in $(seq 1 50); do grep -q 'busybox dial' inv2.err 2>/dev/null && break; sleep 0.05; done
reap "$cp"
grep -q 'busybox dial -i node-7 --ssh jump.example.test:' inv2.err && ok \
	|| fail "catch -H/--host -i --ssh reflected in dial hint (got: $(cat inv2.err))"

# --key-file prints --key-file without dumping the secret contents
printf 'SUPER_SECRET_FILE_KEY_999\n' > kf.txt
rm -f inv3.err
( sleep 0.5 ) | "$BB" catch --key-file kf.txt -p 0 -b 127.0.0.1 -T >/dev/null 2> inv3.err &
cp=$!; PIDS+=("$cp")
for _ in $(seq 1 50); do grep -q 'busybox dial' inv3.err 2>/dev/null && break; sleep 0.05; done
reap "$cp"
grep -q 'busybox dial --key-file kf.txt 127.0.0.1:' inv3.err && ok \
	|| fail "catch --key-file prints --key-file in dial hint (got: $(cat inv3.err))"
grep -q 'SUPER_SECRET_FILE_KEY_999' inv3.err && fail "catch --key-file leaked secret to stderr!" || ok

# -q suppresses startup dial hint
rm -f inv4.err
( sleep 0.3 ) | "$BB" catch -q -G -p 0 -b 127.0.0.1 -T >/dev/null 2> inv4.err &
cp=$!; PIDS+=("$cp"); sleep 0.2; reap "$cp"
[[ ! -s inv4.err ]] && ok || fail "catch -q suppressed startup hint (got: $(cat inv4.err))"

# -f combined PEM must NOT tell user to copy private-key PEM as --cacert
if [[ -f srv.pem ]]; then
	rm -f inv5.err
	( sleep 0.5 ) | "$BB" catch -f srv.pem -p 0 -b 127.0.0.1 -T >/dev/null 2> inv5.err &
	cp=$!; PIDS+=("$cp")
	for _ in $(seq 1 50); do grep -q 'busybox dial' inv5.err 2>/dev/null && break; sleep 0.05; done
	reap "$cp"
	grep -q 'busybox dial --cacert CA.crt 127.0.0.1:' inv5.err && ok \
		|| fail "catch -f PEM uses CA.crt placeholder, not private-key PEM (got: $(cat inv5.err))"
fi

# Interactive TTY with ZERO auth flags auto-generates key & prints working dial command
if command -v python3 >/dev/null 2>&1; then
	tty_inv="$(timeout 20 python3 - "$BB" <<'PY'
import os, pty, re, select, subprocess, sys, time
B = sys.argv[1]
pid, fd = pty.fork()
if pid == 0:
    os.execv(B, [B, "catch", "-p", "0", "-b", "127.0.0.1"])
    os._exit(127)
buf = b""
dl = time.time() + 5
cmd = None
while time.time() < dl:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        c = os.read(fd, 4096)
        if not c: break
        buf += c
        m = re.search(rb"DIAL_KEY=([A-Za-z0-9_-]+) busybox dial (127\.0\.0\.1:\d+)", buf)
        if m:
            cmd = (m.group(1).decode(), m.group(2).decode())
            break
if not cmd:
    print("NO_HINT", buf.decode("utf-8", "replace"))
    sys.exit(0)
env = dict(os.environ, DIAL_KEY=cmd[0])
d = subprocess.Popen([B, "dial", cmd[1], "sh"], env=env, stderr=subprocess.DEVNULL)
time.sleep(0.6)
os.write(fd, b"echo TTY-AUTO-KEY-OK\nexit\n")
out = b""
dl = time.time() + 5
while time.time() < dl:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try: c = os.read(fd, 4096)
        except OSError: break
        if not c: break
        out += c
        if b"TTY-AUTO-KEY-OK" in out:
            break
try: d.wait(timeout=3)
except Exception: d.kill()
print("TTY_OK" if b"TTY-AUTO-KEY-OK" in out else "TTY_FAIL")
PY
)" || tty_inv="TIMEOUT"
	[[ "$tty_inv" == *TTY_OK* ]] && ok || fail "interactive TTY zero-arg catch auto-generates key and connects ($tty_inv)"
else
	skip "interactive TTY auto-key (no python3)"
fi

# ------------------------------------------------------------------
# 10. NAT traversal: zero-trust --relay / --via, NAT-PMP, UPnP IGD
# ------------------------------------------------------------------
echo "=== NAT traversal (relay, NAT-PMP, UPnP IGD) ==="

# Reject incompatible flag combinations
if "$BB" catch --relay --via 127.0.0.1:8443 2>/dev/null; then
	fail "catch --relay --via should fail"
else
	ok
fi
if "$BB" catch --nat --via 127.0.0.1:8443 -k x 2>/dev/null; then
	fail "catch --nat --via should fail"
else
	ok
fi

# Start zero-trust rendezvous relay on ephemeral port
rm -f relay.err
"$BB" catch --relay -b 127.0.0.1 -p 0 -v 2> relay.err &
rp=$!; PIDS+=("$rp")
rport=""
for _ in $(seq 1 50); do
	rport="$(sed -n 's/.*relay listening on 127\.0\.0\.1:\([0-9]*\).*/\1/p' relay.err 2>/dev/null | head -n1)"
	[[ -n "$rport" ]] && break
	sleep 0.05
done
[[ -n "$rport" ]] && ok || fail "catch --relay did not report bound port (got: $(cat relay.err))"

if [[ -n "$rport" ]]; then
	# 10a. catch -G --via prints ready-to-run dial --via command and bridges E2E TLS-PSK
	rm -f via1.out via1.err
	( sleep 0.6; printf 'echo RELAY-E2E-OK\nexit\n'; sleep 0.5 ) \
		| "$BB" catch -G --via "127.0.0.1:$rport" -T > via1.out 2> via1.err &
	cp=$!; PIDS+=("$cp")
	hint=""
	for _ in $(seq 1 50); do
		hint="$(grep -m1 'busybox dial ' via1.err 2>/dev/null || true)"
		[[ -n "$hint" ]] && break
		sleep 0.05
	done
	if [[ -n "$hint" ]] && [[ "$hint" == *"--via 127.0.0.1:$rport"* ]]; then
		cmd="${hint/busybox dial/\"$BB\" dial}"
		eval "$cmd -T sh" >/dev/null 2>/dev/null || true
		wait "$cp" 2>/dev/null || true
		grep -q 'RELAY-E2E-OK' via1.out && ok \
			|| fail "catch -G --via + printed dial --via did not bridge (out: $(cat via1.out), err: $(cat via1.err))"
	else
		reap "$cp"
		fail "catch -G --via did not print --via dial hint (got: $(cat via1.err))"
	fi

	# 10b. Wrong key over --via lands in a different room and never pairs/decrypts
	"$BB" catch -k right-relay-secret --via "127.0.0.1:$rport" -T -q >/dev/null 2>/dev/null &
	cp=$!; PIDS+=("$cp")
	sleep 0.2
	if "$BB" dial -k wrong-relay-secret -w 1 --via "127.0.0.1:$rport" -T sh >/dev/null 2>/dev/null; then
		fail "dial with wrong key over --via unexpectedly succeeded"
	else
		ok
	fi
	reap "$cp"

	# 10c. Cert mode over --via auto-generates --room and verifies end-to-end
	if [[ -f srv.crt && -f srv.key ]]; then
		if "$BB" dial --via "127.0.0.1:$rport" --cacert srv.crt -w 1 -T sh 2>/dev/null; then
			fail "dial --via in cert mode without --room should fail"
		else
			ok
		fi
		rm -f viac.out viac.err
		( sleep 0.6; printf 'echo RELAY-CERT-OK\nexit\n'; sleep 0.5 ) \
			| "$BB" catch -H 127.0.0.1 --cert srv.crt --tls-key srv.key --via "127.0.0.1:$rport" -T > viac.out 2> viac.err &
		cp=$!; PIDS+=("$cp")
		hint=""
		for _ in $(seq 1 50); do
			hint="$(grep -m1 'busybox dial ' viac.err 2>/dev/null || true)"
			[[ -n "$hint" ]] && break
			sleep 0.05
		done
		if [[ -n "$hint" ]] && [[ "$hint" == *"--room "* ]] && [[ "$hint" == *"-n 127.0.0.1"* ]]; then
			cmd="${hint/busybox dial/\"$BB\" dial}"
			eval "$cmd -T sh" >/dev/null 2>/dev/null || true
			wait "$cp" 2>/dev/null || true
			grep -q 'RELAY-CERT-OK' viac.out && ok \
				|| fail "cert mode over --via failed (out: $(cat viac.out), err: $(cat viac.err))"
		else
			reap "$cp"
			fail "cert mode --via hint missing --room/-n (got: $(cat viac.err))"
		fi
	fi

	# 10d. Both catch --via and dial --via through an HTTP CONNECT proxy
	if command -v python3 >/dev/null 2>&1; then
		rm -f via_px.out via_px.err
		px_rc="$(timeout 20 python3 - "$BB" "$rport" <<'PY'
import select, socket, subprocess, sys, threading, time

B, rport = sys.argv[1], int(sys.argv[2])
srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0))
srv.listen(8)
pport = srv.getsockname()[1]
conns = []

def tunnel(a, b):
    try:
        while True:
            r, _, _ = select.select([a, b], [], [], 5)
            if not r: break
            for s in r:
                d = s.recv(16384)
                if not d: return
                (b if s is a else a).sendall(d)
    except Exception:
        pass
    finally:
        for s in (a, b):
            try: s.close()
            except Exception: pass

def handle(c):
    buf = b""
    while b"\r\n\r\n" not in buf and len(buf) < 4096:
        ch = c.recv(1024)
        if not ch: c.close(); return
        buf += ch
    line = buf.split(b"\r\n", 1)[0].decode("latin1")
    parts = line.split()
    if len(parts) < 2 or parts[0] != "CONNECT":
        c.sendall(b"HTTP/1.1 405 No\r\n\r\n"); c.close(); return
    h, p = parts[1].rsplit(":", 1)
    conns.append(parts[1])
    u = socket.create_connection((h, int(p)), timeout=5)
    c.sendall(b"HTTP/1.1 200 OK\r\n\r\n")
    tunnel(c, u)

def serve():
    while True:
        try:
            c, _ = srv.accept()
            threading.Thread(target=handle, args=(c,), daemon=True).start()
        except Exception:
            break

threading.Thread(target=serve, daemon=True).start()
px = f"127.0.0.1:{pport}"
cproc = subprocess.Popen([B, "catch", "-k", "px-relay-key", "--via", f"127.0.0.1:{rport}", "-x", px, "-T", "-q"],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
time.sleep(0.3)
dproc = subprocess.Popen([B, "dial", "-k", "px-relay-key", "--via", f"127.0.0.1:{rport}", "-x", px, "-T", "sh"],
                         stderr=subprocess.PIPE)
time.sleep(0.4)
cproc.stdin.write(b"echo RELAY-PROXY-OK\nexit\n")
cproc.stdin.flush()
out, err = cproc.communicate(timeout=8)
try: dproc.wait(timeout=3)
except Exception: dproc.kill()
srv.close()
print("PX_OK" if (b"RELAY-PROXY-OK" in out and len(conns) >= 2) else f"PX_FAIL conns={len(conns)} out={out!r} err={err!r}")
PY
)" || px_rc="TIMEOUT"
		[[ "$px_rc" == *PX_OK* ]] && ok || fail "catch+dial --via through HTTP CONNECT proxy ($px_rc)"
	else
		skip "--via through HTTP CONNECT proxy (no python3)"
	fi
fi
reap "$rp"

# 10e. --nat with mock NAT-PMP (RFC 6886) UDP router: maps WAN:ext and deletes on SIGTERM
if command -v python3 >/dev/null 2>&1; then
	natpmp_rc="$(timeout 20 python3 - "$BB" <<'PY'
import os, re, signal, socket, struct, subprocess, sys, threading, time

B = sys.argv[1]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0))
gp = s.getsockname()[1]
events = []

def serve():
    s.settimeout(0.2)
    while not stop.is_set():
        try:
            data, addr = s.recvfrom(512)
        except socket.timeout:
            continue
        except Exception:
            break
        if len(data) == 2 and data[0] == 0 and data[1] == 0:
            events.append("EXT_ADDR")
            resp = struct.pack("!BBHI4B", 0, 128, 0, 123, 203, 0, 113, 77)
            s.sendto(resp, addr)
        elif len(data) == 12 and data[0] == 0 and data[1] == 2:
            int_p, ext_p, life = struct.unpack("!HHI", data[4:12])
            if life == 0:
                events.append(f"DEL:{int_p}")
                resp = struct.pack("!BBHIHHI", 0, 130, 0, 124, int_p, 0, 0)
            else:
                mapped = int_p + 1 if int_p < 65000 else int_p - 1
                events.append(f"ADD:{int_p}->{mapped}")
                resp = struct.pack("!BBHIHHI", 0, 130, 0, 123, int_p, mapped, life)
            s.sendto(resp, addr)

stop = threading.Event()
t = threading.Thread(target=serve, daemon=True)
t.start()

env = dict(os.environ, NATPMP_GATEWAY=f"127.0.0.1:{gp}")
env.pop("UPNP_IGD_URL", None)
p = subprocess.Popen([B, "catch", "-G", "--nat", "-p", "0", "-b", "127.0.0.1", "-T"],
                     env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
err = b""
dl = time.time() + 5
while time.time() < dl:
    chunk = os.read(p.stderr.fileno(), 4096)
    if not chunk: break
    err += chunk
    if re.search(rb"busybox dial [^\n]+\n", err):
        break
p.send_signal(signal.SIGTERM)
try: p.wait(timeout=3)
except Exception: p.kill()
time.sleep(0.2)
stop.set()
t.join(timeout=1)
s.close()
txt = err.decode("utf-8", "replace")
m = re.search(r"busybox dial 203\.0\.113\.77:(\d+)", txt)
has_del = any(e.startswith("DEL:") for e in events)
has_add = any(e.startswith("ADD:") for e in events)
print("NATPMP_OK" if (m and has_add and has_del and "NAT-PMP" in txt) else f"NATPMP_FAIL events={events} txt={txt!r}")
PY
)" || natpmp_rc="TIMEOUT"
	[[ "$natpmp_rc" == *NATPMP_OK* ]] && ok || fail "catch --nat NAT-PMP map + advertise + SIGTERM delete ($natpmp_rc)"

	# 10f. --nat with mock UPnP IGD HTTP/SOAP router: maps WAN:port and DeletePortMapping on SIGTERM
	upnp_rc="$(timeout 20 python3 - "$BB" <<'PY'
import http.server, os, re, signal, socketserver, subprocess, sys, threading, time

B = sys.argv[1]
actions = []

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        xml = (b'<?xml version="1.0"?><root><device><serviceList><service>'
               b'<serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>'
               b'<controlURL>/ctl/IPConn</controlURL>'
               b'</service></serviceList></device></root>')
        self.send_response(200)
        self.send_header("Content-Type", "text/xml")
        self.send_header("Content-Length", str(len(xml)))
        self.end_headers()
        self.wfile.write(xml)
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        _ = self.rfile.read(n)
        sa = self.headers.get("SOAPAction", "")
        if "GetExternalIPAddress" in sa:
            actions.append("GET_IP")
            body = b"<s:Envelope><s:Body><u:GetExternalIPAddressResponse><NewExternalIPAddress>203.0.113.88</NewExternalIPAddress></u:GetExternalIPAddressResponse></s:Body></s:Envelope>"
        elif "AddPortMapping" in sa:
            actions.append("ADD")
            body = b"<s:Envelope><s:Body><u:AddPortMappingResponse/></s:Body></s:Envelope>"
        elif "DeletePortMapping" in sa:
            actions.append("DEL")
            body = b"<s:Envelope><s:Body><u:DeletePortMappingResponse/></s:Body></s:Envelope>"
        else:
            self.send_response(500); self.end_headers(); return
        self.send_response(200)
        self.send_header("Content-Type", "text/xml")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

srv = socketserver.TCPServer(("127.0.0.1", 0), H)
up = srv.server_address[1]
t = threading.Thread(target=srv.serve_forever, daemon=True)
t.start()

env = dict(os.environ, UPNP_IGD_URL=f"http://127.0.0.1:{up}/desc.xml")
env.pop("NATPMP_GATEWAY", None)
p = subprocess.Popen([B, "catch", "-G", "--nat", "-p", "0", "-b", "127.0.0.1", "-T"],
                     env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
err = b""
dl = time.time() + 5
while time.time() < dl:
    chunk = os.read(p.stderr.fileno(), 4096)
    if not chunk: break
    err += chunk
    if re.search(rb"busybox dial [^\n]+\n", err):
        break
p.send_signal(signal.SIGTERM)
try: p.wait(timeout=3)
except Exception: p.kill()
time.sleep(0.2)
srv.shutdown()
srv.server_close()
txt = err.decode("utf-8", "replace")
m = re.search(r"busybox dial 203\.0\.113\.88:(\d+)", txt)
print("UPNP_OK" if (m and "GET_IP" in actions and "ADD" in actions and "DEL" in actions and "UPnP-IGD" in txt) else f"UPNP_FAIL actions={actions} txt={txt!r}")
PY
)" || upnp_rc="TIMEOUT"
	[[ "$upnp_rc" == *UPNP_OK* ]] && ok || fail "catch --nat UPnP IGD map + advertise + SIGTERM delete ($upnp_rc)"
else
	skip "NAT-PMP and UPnP IGD mock tests (no python3)"
fi

echo
echo "dial-catch: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]
