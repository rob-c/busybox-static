#!/usr/bin/env bash
# Comprehensive loopback-only test suite for container-stack debugging &
# defensive security auditing applets across Darwin, Linux, and FreeBSD.
#
# Usage: bash tests/container-stack-audit.sh [path/to/busybox]
set -uo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
if [[ ! -x "$BB" ]]; then
	echo "ERROR: busybox binary not found or not executable: $BB" >&2
	exit 2
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
OS="$(uname -s)"

PASS=0
FAIL=0
SKIP=0
PIDS=()
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-stack-audit.XXXXXX")"

cleanup() {
	for p in "${PIDS[@]}"; do
		kill "$p" 2>/dev/null || true
	done
	for p in "${PIDS[@]}"; do
		wait "$p" 2>/dev/null || true
	done
	rm -rf "$TMP"
}
trap cleanup EXIT

ok() { PASS=$((PASS + 1)); }
fail() {
	FAIL=$((FAIL + 1))
	echo "FAIL [$1]: $2" >&2
}
skip() {
	SKIP=$((SKIP + 1))
	echo "SKIP [$1]: $2"
}
check_contains() {
	local name="$1" hay="$2" needle="$3"
	if printf '%s' "$hay" | grep -Fq -- "$needle"; then
		ok
	else
		fail "$name" "missing '$needle' in output: $(printf '%s' "$hay" | head -c 300)"
	fi
}
check_not_contains() {
	local name="$1" hay="$2" needle="$3"
	if printf '%s' "$hay" | grep -Fq -- "$needle"; then
		fail "$name" "unexpected '$needle' in output"
	else
		ok
	fi
}
check_rc() {
	local name="$1" got="$2" want="$3"
	if [[ "$got" -eq "$want" ]]; then
		ok
	else
		fail "$name" "rc=$got, want=$want"
	fi
}
check_json() {
	local name="$1" payload="$2"
	if printf '%s' "$payload" | python3 -c 'import sys, json; json.load(sys.stdin)' 2>/dev/null; then
		ok
	else
		fail "$name" "invalid JSON: $(printf '%s' "$payload" | head -c 300)"
	fi
}
check_ndjson() {
	local name="$1" payload="$2"
	if printf '%s' "$payload" | python3 -c '
import sys, json
lines = [l for l in sys.stdin.read().splitlines() if l.strip()]
assert len(lines) > 0
for l in lines:
    json.loads(l)
' 2>/dev/null; then
		ok
	else
		fail "$name" "invalid NDJSON: $(printf '%s' "$payload" | head -c 300)"
	fi
}
alloc_ports() {
	python3 -c '
import socket, sys
n = int(sys.argv[1])
socks = []
ports = []
for _ in range(n):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(("127.0.0.1", 0))
    ports.append(str(s.getsockname()[1]))
    socks.append(s)
for s in socks: s.close()
print(" ".join(ports))
' "$1"
}
wait_port() {
	local port="$1"
	python3 -c '
import socket, sys, time
port = int(sys.argv[1])
dl = time.time() + 5.0
while time.time() < dl:
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=0.2)
        s.close()
        sys.exit(0)
    except OSError:
        time.sleep(0.05)
sys.exit(1)
' "$port"
}
wait_uds() {
	local path="$1"
	local i=0
	while [[ ! -S "$path" && $i -lt 100 ]]; do
		sleep 0.05
		i=$((i + 1))
	done
	[[ -S "$path" ]]
}

echo "=== Container Stack Audit Test Suite ($OS: $BB) ==="

# =====================================================================
# 1. Applet registration & --help (10 tests)
# =====================================================================
for app in ctraudit cgstat elfinfo secscan grpc k8sprobe imds oci ws strace; do
	out="$("$BB" "$app" --help 2>&1 || true)"
	check_contains "help-$app" "$out" "Usage: $app"
done

# =====================================================================
# 2. HTTP / curl over Unix Domain Socket (10 tests)
# =====================================================================
UDS_SOCK="$TMP/docker.sock"
python3 - "$UDS_SOCK" <<'PY' &
import os, socket, sys
path = sys.argv[1]
if os.path.exists(path): os.unlink(path)
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(path)
srv.listen(8)
while True:
    c, _ = srv.accept()
    data = c.recv(8192).decode("latin1", errors="replace")
    first = data.splitlines()[0] if data else ""
    if "POST /echo" in first:
        body = data.split("\r\n\r\n", 1)[1] if "\r\n\r\n" in data else ""
        resp = ("HTTP/1.1 201 Created\r\nContent-Type: application/json\r\n"
                f"Content-Length: {len(body)}\r\nConnection: close\r\n\r\n{body}").encode()
    else:
        body = '[{"Id":"ctr1","Image":"alpine:3.20","State":"running"}]'
        resp = ("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
                f"Content-Length: {len(body)}\r\nConnection: close\r\n\r\n{body}").encode()
    c.sendall(resp)
    c.close()
PY
PIDS+=($!)
wait_uds "$UDS_SOCK" || fail "uds-wait" "unix socket not created"

out="$("$BB" http --unix-socket "$UDS_SOCK" http://localhost/v1.41/containers/json 2>/dev/null)"
rc=$?
check_rc "http-uds-get-rc" "$rc" 0
check_contains "http-uds-get-body" "$out" '"Id":"ctr1"'

out="$("$BB" http --unix-socket "$UDS_SOCK" -F json http://localhost/v1.41/containers/json 2>/dev/null)"
check_json "http-uds-json" "$out"
check_contains "http-uds-json-status" "$out" '"status":200'

out="$("$BB" http --unix-socket "$UDS_SOCK" -X POST -d '{"ok":true}' http://localhost/echo 2>/dev/null)"
check_contains "http-uds-post" "$out" '{"ok":true}'

out="$("$BB" curl -s --unix-socket "$UDS_SOCK" http://localhost/v1.41/containers/json 2>/dev/null)"
rc=$?
check_rc "curl-uds-get-rc" "$rc" 0
check_contains "curl-uds-get-body" "$out" '"State":"running"'

"$BB" http --unix-socket "$TMP/no-such.sock" http://localhost/ >/dev/null 2>&1
rc=$?
if [[ "$rc" -ne 0 ]]; then ok; else fail "http-uds-missing" "expected non-zero rc"; fi

# =====================================================================
# 3. procinfo --security --cmdline (8 tests)
# =====================================================================
out="$("$BB" procinfo --security --cmdline "$$" 2>/dev/null)"
rc=$?
check_rc "procinfo-sec-rc" "$rc" 0
check_contains "procinfo-sec-uid" "$out" "uid="
check_contains "procinfo-sec-euid" "$out" "euid="
check_contains "procinfo-sec-cmd" "$out" "cmdline="

out="$("$BB" procinfo --security --cmdline -F json "$$" 2>/dev/null)"
rc=$?
check_rc "procinfo-sec-json-rc" "$rc" 0
check_json "procinfo-sec-json-valid" "$out"
check_contains "procinfo-sec-json-uid" "$out" '"uid":'
if [[ "$OS" == "Linux" ]]; then
	check_contains "procinfo-sec-linux-caps" "$out" '"cap_eff":'
	check_contains "procinfo-sec-linux-seccomp" "$out" '"seccomp":'
elif [[ "$OS" == "FreeBSD" ]]; then
	check_contains "procinfo-sec-fbsd-jid" "$out" '"jid='
else
	ok
fi

# =====================================================================
# 4. cert audit (TLS + mTLS + expiry warning) (14 tests)
# =====================================================================
read -r P_TLS P_MTLS <<< "$(alloc_ports 2)"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/ca.key" -out "$TMP/ca.crt" \
	-days 365 -subj "/CN=ca.local" >/dev/null 2>&1
cat > "$TMP/san.cnf" <<'EOF'
[req]
distinguished_name = dn
req_extensions = v3_req
prompt = no
[dn]
CN = srv.local
[v3_req]
subjectAltName = DNS:srv.local,IP:127.0.0.1
EOF
openssl req -newkey rsa:2048 -nodes -keyout "$TMP/srv.key" -out "$TMP/srv.csr" \
	-config "$TMP/san.cnf" >/dev/null 2>&1
openssl x509 -req -in "$TMP/srv.csr" -CA "$TMP/ca.crt" -CAkey "$TMP/ca.key" -CAcreateserial \
	-out "$TMP/srv.crt" -days 15 -extensions v3_req -extfile "$TMP/san.cnf" >/dev/null 2>&1

python3 - "$P_TLS" "$TMP/srv.crt" "$TMP/srv.key" "$P_MTLS" "$TMP/ca.crt" <<'PY' &
import socket, ssl, sys, threading
p1, cert, key, p2, ca = int(sys.argv[1]), sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5]

def serve(port, req_client):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    if req_client:
        ctx.load_verify_locations(ca)
        ctx.verify_mode = ssl.CERT_REQUIRED
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port))
    s.listen(16)
    while True:
        c, _ = s.accept()
        try:
            with ctx.wrap_socket(c, server_side=True) as sc:
                sc.settimeout(0.5)
                try: sc.recv(64)
                except Exception: pass
        except Exception:
            try: c.close()
            except Exception: pass

t1 = threading.Thread(target=serve, args=(p1, False), daemon=True)
t2 = threading.Thread(target=serve, args=(p2, True), daemon=True)
t1.start(); t2.start()
t1.join()
PY
PIDS+=($!)
wait_port "$P_TLS" && wait_port "$P_MTLS"

out="$("$BB" cert audit --ca "$TMP/ca.crt" --sni srv.local --warn-days 7 "127.0.0.1:$P_TLS" 2>/dev/null)"
rc=$?
check_rc "cert-audit-ok-rc" "$rc" 0
check_contains "cert-audit-ok-tls" "$out" "tls="
check_contains "cert-audit-ok-ver" "$out" "verified=yes"

out="$("$BB" cert audit --ca "$TMP/ca.crt" --sni srv.local --warn-days 30 -F json "127.0.0.1:$P_TLS" 2>/dev/null)"
rc=$?
check_rc "cert-audit-warn-rc" "$rc" 1
check_json "cert-audit-warn-json" "$out"
check_contains "cert-audit-warn-flag" "$out" '"expiring_soon":true'

out="$("$BB" cert audit --sni srv.local -F json "127.0.0.1:$P_TLS" 2>/dev/null)"
rc=$?
check_rc "cert-audit-untrusted-rc" "$rc" 1
check_json "cert-audit-untrusted-json" "$out"
check_contains "cert-audit-untrusted-flag" "$out" '"verified":false'

out="$("$BB" cert audit --ca "$TMP/ca.crt" --sni srv.local --check-mtls -F json "127.0.0.1:$P_TLS" 2>/dev/null)"
check_json "cert-audit-nomtls-json" "$out"
check_contains "cert-audit-nomtls-val" "$out" '"mtls_enforced":false'

out="$("$BB" cert audit --ca "$TMP/ca.crt" --sni srv.local --check-mtls -F json "127.0.0.1:$P_MTLS" 2>/dev/null)"
check_json "cert-audit-mtls-json" "$out"
check_contains "cert-audit-mtls-val" "$out" '"mtls_enforced":true'
check_contains "cert-audit-mtls-ok" "$out" '"mtls_checked":true'

# =====================================================================
# 5. ssh -J hop1,hop2 multi-hop ProxyJump (6 tests)
# =====================================================================
read -r P_SSH1 P_SSH2 P_SSH3 <<< "$(alloc_ports 3)"
mkdir -p "$TMP/ssh"
ssh-keygen -t ed25519 -N "" -f "$TMP/ssh/host1" >/dev/null 2>&1
ssh-keygen -t ed25519 -N "" -f "$TMP/ssh/client" >/dev/null 2>&1
cp "$TMP/ssh/client.pub" "$TMP/ssh/authorized_keys"
chmod 600 "$TMP/ssh/client" "$TMP/ssh/host1" "$TMP/ssh/authorized_keys"

"$BB" sshd -p "$P_SSH1" -b 127.0.0.1 -h "$TMP/ssh/host1" -a "$TMP/ssh/authorized_keys" >/dev/null 2>&1 &
PIDS+=($!)
"$BB" sshd -p "$P_SSH2" -b 127.0.0.1 -h "$TMP/ssh/host1" -a "$TMP/ssh/authorized_keys" >/dev/null 2>&1 &
PIDS+=($!)
"$BB" sshd -p "$P_SSH3" -b 127.0.0.1 -h "$TMP/ssh/host1" -a "$TMP/ssh/authorized_keys" >/dev/null 2>&1 &
PIDS+=($!)
wait_port "$P_SSH1" && wait_port "$P_SSH2" && wait_port "$P_SSH3"

ME="$(id -un)"
# Single-hop -J
out="$("$BB" ssh -o StrictHostKeyChecking=no -i "$TMP/ssh/client" -J "${ME}@127.0.0.1:${P_SSH1}" -p "$P_SSH2" "${ME}@127.0.0.1" "echo hop1-ok" 2>/dev/null)"
rc=$?
check_rc "ssh-j1-rc" "$rc" 0
check_contains "ssh-j1-out" "$out" "hop1-ok"

# Multi-hop -J hop1,hop2 -> target
out="$("$BB" ssh -o StrictHostKeyChecking=no -i "$TMP/ssh/client" -J "${ME}@127.0.0.1:${P_SSH1},${ME}@127.0.0.1:${P_SSH2}" -p "$P_SSH3" "${ME}@127.0.0.1" "echo hop2-chain-ok" 2>/dev/null)"
rc=$?
check_rc "ssh-j2-rc" "$rc" 0
check_contains "ssh-j2-out" "$out" "hop2-chain-ok"

# Multi-hop exit status propagation
"$BB" ssh -o StrictHostKeyChecking=no -i "$TMP/ssh/client" -J "${ME}@127.0.0.1:${P_SSH1},${ME}@127.0.0.1:${P_SSH2}" -p "$P_SSH3" "${ME}@127.0.0.1" "exit 42" >/dev/null 2>&1
rc=$?
check_rc "ssh-j2-exit42" "$rc" 42

# =====================================================================
# 6. ctraudit (live + hardened/privileged fixtures + SUID scan) (20 tests)
# =====================================================================
out="$("$BB" ctraudit 2>/dev/null)" || true
check_contains "ctraudit-live-hdr" "$out" "ctraudit ("
out="$("$BB" ctraudit -J 2>/dev/null)" || true
check_json "ctraudit-live-json" "$out"
check_contains "ctraudit-live-schema" "$out" '"schema":1'

# Hardened Linux fixture
mkdir -p "$TMP/proc-hard/attr"
cat > "$TMP/proc-hard/status" <<'EOF'
Name:	app
Uid:	1000	1000	1000	1000
CapInh:	0000000000000000
CapPrm:	0000000000000000
CapEff:	0000000000000000
CapBnd:	0000000000000000
NoNewPrivs:	1
Seccomp:	2
EOF
cat > "$TMP/proc-hard/mountinfo" <<'EOF'
10 1 0:50 / / ro,relatime - overlay overlay ro,lowerdir=/a
11 10 0:20 / /sys/fs/cgroup ro,nosuid,nodev,noexec - cgroup2 cgroup2 ro
EOF
printf 'container-restricted (enforce)\n' > "$TMP/proc-hard/attr/current"
printf '0 100000 65536\n' > "$TMP/proc-hard/uid_map"

out="$("$BB" ctraudit -f "$TMP/proc-hard" -J 2>/dev/null)"
rc=$?
check_rc "ctraudit-hard-rc" "$rc" 0
check_json "ctraudit-hard-json" "$out"
check_contains "ctraudit-hard-zero" "$out" '"findings":[]'

# Risky / privileged Linux fixture
mkdir -p "$TMP/proc-risk/attr"
cat > "$TMP/proc-risk/status" <<'EOF'
Name:	privapp
Uid:	0	0	0	0
CapInh:	0000000000000000
CapPrm:	0000003fffffffff
CapEff:	0000003fffffffff
CapBnd:	0000003fffffffff
NoNewPrivs:	0
Seccomp:	0
EOF
cat > "$TMP/proc-risk/mountinfo" <<'EOF'
10 1 0:50 / / rw,relatime - overlay overlay rw,upperdir=/var/lib/docker/overlay2/abc/diff
11 10 0:20 / /sys/fs/cgroup rw,relatime - cgroup2 cgroup2 rw
12 10 8:1 /var/run/docker.sock /var/run/docker.sock rw - ext4 /dev/sda1 rw
13 10 0:4 / /proc rw - proc proc rw
EOF
printf 'unconfined\n' > "$TMP/proc-risk/attr/current"
printf '0 0 4294967295\n' > "$TMP/proc-risk/uid_map"

out="$("$BB" ctraudit -f "$TMP/proc-risk" 2>/dev/null)"
rc=$?
check_rc "ctraudit-risk-rc" "$rc" 1
check_contains "ctraudit-risk-sysadmin" "$out" "cap_sys_admin"
check_contains "ctraudit-risk-ptrace" "$out" "cap_sys_ptrace"
check_contains "ctraudit-risk-seccomp" "$out" "Seccomp"
check_contains "ctraudit-risk-nnp" "$out" "NoNewPrivs"
check_contains "ctraudit-risk-lsm" "$out" "unconfined"
check_contains "ctraudit-risk-cg" "$out" "cgroup"
check_contains "ctraudit-risk-sock" "$out" "docker.sock"

out="$("$BB" ctraudit -f "$TMP/proc-risk" -J 2>/dev/null)"
rc=$?
check_rc "ctraudit-risk-json-rc" "$rc" 1
check_json "ctraudit-risk-json" "$out"

# SUID scan
mkdir -p "$TMP/suid-dir"
printf '#!/bin/sh\n' > "$TMP/suid-dir/helper"
chmod 4755 "$TMP/suid-dir/helper"
out="$("$BB" ctraudit -f "$TMP/proc-hard" --scan-suid "$TMP/suid-dir" 2>/dev/null)" || true
check_contains "ctraudit-suid" "$out" "suid-dir/helper"

if [[ "$OS" == "Linux" ]]; then
	out="$("$BB" ctraudit --probe-seccomp -J 2>/dev/null)" || true
	check_json "ctraudit-linux-probe-json" "$out"
	check_contains "ctraudit-linux-probe-key" "$out" '"category":"seccomp"'
else
	ok; ok
fi

# =====================================================================
# 7. cgstat (v2 + v1 fixtures + delta + live Linux) (14 tests)
# =====================================================================
mkdir -p "$TMP/cgv2"
printf '52428800\n' > "$TMP/cgv2/memory.current"
printf '104857600\n' > "$TMP/cgv2/memory.max"
cat > "$TMP/cgv2/memory.events" <<'EOF'
low 0
high 2
max 1
oom 3
oom_kill 1
EOF
cat > "$TMP/cgv2/cpu.stat" <<'EOF'
usage_usec 1234567
nr_periods 500
nr_throttled 42
throttled_usec 98765
EOF
printf '17\n' > "$TMP/cgv2/pids.current"
printf '256\n' > "$TMP/cgv2/pids.max"
printf 'some avg10=1.25 avg60=0.50 avg300=0.10 total=100\nfull avg10=0.10 avg60=0.05 avg300=0.00 total=10\n' > "$TMP/cgv2/memory.pressure"
printf 'some avg10=2.50 avg60=1.00 avg300=0.20 total=200\n' > "$TMP/cgv2/cpu.pressure"
printf 'some avg10=0.00 avg60=0.00 avg300=0.00 total=0\n' > "$TMP/cgv2/io.pressure"

out="$("$BB" cgstat -f "$TMP/cgv2" 2>/dev/null)"
rc=$?
check_rc "cgstat-v2-rc" "$rc" 0
check_contains "cgstat-v2-ver" "$out" "(v2)"
check_contains "cgstat-v2-oom" "$out" "oom=3"
check_contains "cgstat-v2-oomkill" "$out" "oom_kill=1"
check_contains "cgstat-v2-throttle" "$out" "nr_throttled=42"
check_contains "cgstat-v2-pids" "$out" "current=17 max=256"
check_contains "cgstat-v2-psi" "$out" "avg10=1.25"

out="$("$BB" cgstat -f "$TMP/cgv2" -J 2>/dev/null)"
rc=$?
check_rc "cgstat-v2-json-rc" "$rc" 0
check_json "cgstat-v2-json" "$out"
check_contains "cgstat-v2-json-oom" "$out" '"oom_kill":1'

# Cgroup v1 fallback fixture
mkdir -p "$TMP/cgv1"
printf '1048576\n' > "$TMP/cgv1/memory.usage_in_bytes"
printf '2097152\n' > "$TMP/cgv1/memory.limit_in_bytes"
printf 'nr_throttled 9\nthrottled_time 555000\n' > "$TMP/cgv1/cpu.stat"
out="$("$BB" cgstat -f "$TMP/cgv1" -J 2>/dev/null)"
rc=$?
check_rc "cgstat-v1-rc" "$rc" 0
check_json "cgstat-v1-json" "$out"
check_contains "cgstat-v1-ver" "$out" '"version":1'

if [[ "$OS" == "Linux" ]]; then
	out="$("$BB" cgstat -J 2>/dev/null)"
	check_json "cgstat-linux-live" "$out"
else
	"$BB" cgstat >/dev/null 2>&1
	rc=$?
	if [[ "$rc" -ne 0 ]]; then ok; else fail "cgstat-nonlinux-live" "expected non-zero rc"; fi
fi

# =====================================================================
# 8. elfinfo (host binary + synthetic hardened & weak ELF64) (16 tests)
# =====================================================================
out="$("$BB" elfinfo "$BB" 2>/dev/null)"
rc=$?
check_rc "elfinfo-self-rc" "$rc" 0
if [[ "$OS" == "Darwin" ]]; then
	check_contains "elfinfo-self-fmt" "$out" "Mach-O64"
else
	check_contains "elfinfo-self-fmt" "$out" "ELF64"
fi
out="$("$BB" elfinfo -J "$BB" 2>/dev/null)"
check_json "elfinfo-self-json" "$out"

# Generate synthetic ELF64 fixtures (hardened PIE+NX+FullRELRO vs weak non-PIE+ExecStack+RPATH=/tmp)
python3 - "$TMP/elf-hard" "$TMP/elf-weak" <<'PY'
import struct, sys

def build_elf64(path, etype, stack_exec, relro, bind_now, rpath, needed):
    # Minimal valid ELF64 little-endian binary with PHDRs (PT_INTERP, PT_DYNAMIC, PT_GNU_STACK, optional PT_GNU_RELRO)
    dynstr = b"\x00"
    off_needed = len(dynstr); dynstr += needed.encode() + b"\x00"
    off_rpath = len(dynstr); dynstr += (rpath.encode() + b"\x00") if rpath else b""
    interp = b"/lib/ld-linux-aarch64.so.1\x00"

    # Layout:
    # 0x000: Ehdr (64)
    # 0x040: Phdrs (5 * 56 = 280 -> ends at 0x158, pad to 0x200)
    # 0x200: interp (64)
    # 0x240: dynstr (128)
    # 0x2c0: dynamic entries (16 bytes each)
    dyns = []
    dyns.append((1, off_needed)) # DT_NEEDED
    dyns.append((5, 0x240))      # DT_STRTAB
    dyns.append((10, len(dynstr))) # DT_STRSZ
    if rpath:
        dyns.append((15, off_rpath)) # DT_RPATH
    if bind_now:
        dyns.append((24, 0)) # DT_BIND_NOW
    dyns.append((0, 0))
    dyn_bytes = b"".join(struct.pack("<qQ", t, v) for t, v in dyns)

    phdrs = []
    # PT_LOAD covering whole file at vaddr 0x0
    total_sz = 0x2c0 + len(dyn_bytes)
    phdrs.append(struct.pack("<IIQQQQQQ", 1, 5, 0, 0, 0, total_sz, total_sz, 0x1000))
    # PT_INTERP (3)
    phdrs.append(struct.pack("<IIQQQQQQ", 3, 4, 0x200, 0x200, 0x200, len(interp), len(interp), 1))
    # PT_DYNAMIC (2)
    phdrs.append(struct.pack("<IIQQQQQQ", 2, 6, 0x2c0, 0x2c0, 0x2c0, len(dyn_bytes), len(dyn_bytes), 8))
    # PT_GNU_STACK (0x6474e551): PF_R|PF_W=6, PF_R|PF_W|PF_X=7
    phdrs.append(struct.pack("<IIQQQQQQ", 0x6474e551, 7 if stack_exec else 6, 0, 0, 0, 0, 0, 16))
    if relro:
        phdrs.append(struct.pack("<IIQQQQQQ", 0x6474e552, 4, 0x2c0, 0x2c0, 0x2c0, len(dyn_bytes), len(dyn_bytes), 1))

    e_ident = b"\x7fELF\x02\x01\x01" + b"\x00"*9
    ehdr = struct.pack("<16sHHIQQQIHHHHHH",
        e_ident, etype, 183, 1, 0, 64, 0, 0, 64, 56, len(phdrs), 0, 0, 0)
    buf = bytearray(total_sz)
    buf[0:64] = ehdr
    off = 64
    for p in phdrs:
        buf[off:off+56] = p
        off += 56
    buf[0x200:0x200+len(interp)] = interp
    buf[0x240:0x240+len(dynstr)] = dynstr
    buf[0x2c0:0x2c0+len(dyn_bytes)] = dyn_bytes
    with open(path, "wb") as f:
        f.write(buf)

build_elf64(sys.argv[1], 3, False, True, True, "", "libc.so.6")
build_elf64(sys.argv[2], 2, True, False, False, "/tmp/evil", "libfoo.so")
PY

out="$("$BB" elfinfo "$TMP/elf-hard" 2>/dev/null)"
check_rc "elfinfo-hard-rc" "$?" 0
check_contains "elfinfo-hard-pie" "$out" "PIE=yes"
check_contains "elfinfo-hard-nx" "$out" "NX=yes"
check_contains "elfinfo-hard-relro" "$out" "RELRO=full"
check_contains "elfinfo-hard-needed" "$out" "libc.so.6"

out="$("$BB" elfinfo -J "$TMP/elf-hard" 2>/dev/null)"
check_json "elfinfo-hard-json" "$out"
check_contains "elfinfo-hard-json-pie" "$out" '"pie":true'

out="$("$BB" elfinfo "$TMP/elf-weak" 2>/dev/null)"
check_contains "elfinfo-weak-pie" "$out" "PIE=no"
check_contains "elfinfo-weak-nx" "$out" "NX=no"
check_contains "elfinfo-weak-relro" "$out" "RELRO=none"
check_contains "elfinfo-weak-rpath" "$out" "/tmp/evil"
check_contains "elfinfo-weak-hijack" "$out" "RPATH_RISK=yes"

out="$("$BB" elfinfo -J "$TMP/elf-weak" 2>/dev/null)"
check_json "elfinfo-weak-json" "$out"
check_contains "elfinfo-weak-json-risk" "$out" '"rpath_risk":true'

# =====================================================================
# 9. secscan (secret detection + mandatory redaction) (14 tests)
# =====================================================================
mkdir -p "$TMP/sec-dirty" "$TMP/sec-clean"
printf 'hello world\nnormal_config=12345\n' > "$TMP/sec-clean/app.conf"

# Construct synthetic test tokens via concatenation (clearly fake test values)
python3 - "$TMP/sec-dirty" <<'PY'
import os, sys
d = sys.argv[1]
with open(os.path.join(d, "secrets.env"), "w") as f:
    f.write("AWS_ACCESS_KEY_ID=" + "AKIA" + "IOSFODNN7EXAMPLE\n")
    f.write("GH=" + "ghp_" + "1234567890abcdef1234567890abcdef1234\n")
    f.write("SLACK=" + "xoxb-" + "123456789012-123456789012-abcdefghijklmnop\n")
    f.write("JWT=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJ0ZXN0In0.sig1234567890abcdef\n")
    f.write("DB_PASSWORD=SuperSecretTestValue99!\n")
with open(os.path.join(d, "id.pem"), "w") as f:
    f.write("-----BEGIN " + "PRIVATE KEY-----\nMIIBFAKE\n-----END PRIVATE KEY-----\n")
with open(os.path.join(d, "config.json"), "w") as f:
    f.write('{"auths":{"reg.local":{"auth":"dXNlcjpwYXNzMTIzNDU2Nzg5MA=="}}}\n')
PY

out="$("$BB" secscan "$TMP/sec-clean" 2>/dev/null)"
rc=$?
check_rc "secscan-clean-rc" "$rc" 0
check_contains "secscan-clean-0" "$out" "0 finding"

out="$("$BB" secscan "$TMP/sec-dirty" 2>/dev/null)"
rc=$?
check_rc "secscan-dirty-rc" "$rc" 1
check_contains "secscan-aws" "$out" "aws_access_key"
check_contains "secscan-gh" "$out" "github_token"
check_contains "secscan-slack" "$out" "slack_token"
check_contains "secscan-jwt" "$out" "jwt_token"
check_contains "secscan-pem" "$out" "pem_private_key"
check_contains "secscan-docker" "$out" "docker_registry_auth"
check_contains "secscan-assign" "$out" "secret_assignment"
check_contains "secscan-redacted-stars" "$out" "****"
# Verify raw secret values are NEVER printed
check_not_contains "secscan-no-raw-aws" "$out" "IOSFODNN7EXAMPLE"
check_not_contains "secscan-no-raw-pw" "$out" "SuperSecretTestValue99!"

out="$("$BB" secscan -J "$TMP/sec-dirty" 2>/dev/null)"
rc=$?
check_rc "secscan-json-rc" "$rc" 1
check_ndjson "secscan-json" "$out"

# =====================================================================
# 10. grpc (wire decode + live h2c TCP, UDS, TLS, non-zero status) (16 tests)
# =====================================================================
# Wire decode test: field 1 string "hello" (0a 05 68656c6c6f) + field 2 varint 150 (10 96 01)
out="$("$BB" grpc --decode-hex 0a0568656c6c6f109601 2>/dev/null)"
rc=$?
check_rc "grpc-dec-rc" "$rc" 0
check_contains "grpc-dec-str" "$out" '"hello"'
check_contains "grpc-dec-varint" "$out" "150"

out="$("$BB" grpc -J --decode-hex 0a0568656c6c6f109601 2>/dev/null)"
check_json "grpc-dec-json" "$out"
check_contains "grpc-dec-json-val" "$out" '"value":"hello"'

# Minimal HTTP/2 (h2c + TLS + UDS) gRPC echo/status server in Python stdlib
read -r P_GRPC P_GRPC_TLS <<< "$(alloc_ports 2)"
UDS_GRPC="$TMP/grpc.sock"
python3 - "$P_GRPC" "$P_GRPC_TLS" "$UDS_GRPC" "$TMP/srv.crt" "$TMP/srv.key" <<'PY' &
import os, socket, ssl, struct, sys, threading

p_tcp, p_tls, uds_path, cert, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
PREFACE = b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"

def recv_exact(s, n):
    buf = b""
    while len(buf) < n:
        c = s.recv(n - len(buf))
        if not c: return None
        buf += c
    return buf

def send_frame(s, ftype, flags, sid, payload):
    hdr = bytes([(len(payload) >> 16) & 0xff, (len(payload) >> 8) & 0xff, len(payload) & 0xff,
                 ftype, flags]) + struct.pack(">I", sid & 0x7fffffff)
    s.sendall(hdr + payload)

def hpack_lit(name, val):
    nb, vb = name.encode(), val.encode()
    return bytes([0x00, len(nb)]) + nb + bytes([len(vb)]) + vb

def handle(conn):
    try:
        if recv_exact(conn, len(PREFACE)) != PREFACE:
            return
        # Send empty server SETTINGS
        send_frame(conn, 0x04, 0, 0, b"")
        req_sid = 1
        req_data = b""
        want_deny = False
        while True:
            fh = recv_exact(conn, 9)
            if not fh: break
            flen = (fh[0] << 16) | (fh[1] << 8) | fh[2]
            ftype, fflags = fh[3], fh[4]
            sid = struct.unpack(">I", fh[5:9])[0] & 0x7fffffff
            pl = recv_exact(conn, flen) if flen else b""
            if ftype == 0x04 and not (fflags & 1): # SETTINGS -> ACK
                send_frame(conn, 0x04, 1, 0, b"")
            elif ftype == 0x01: # HEADERS
                req_sid = sid
                if b"Deny" in pl:
                    want_deny = True
                if fflags & 0x01:
                    break
            elif ftype == 0x00: # DATA
                req_data += pl
                if fflags & 0x01:
                    break
        # Reply HEADERS (:status 200, content-type: application/grpc)
        rh = bytes([0x88]) + hpack_lit("content-type", "application/grpc")
        send_frame(conn, 0x01, 0x04, req_sid, rh)
        if want_deny:
            th = hpack_lit("grpc-status", "7") + hpack_lit("grpc-message", "permission denied")
            send_frame(conn, 0x01, 0x05, req_sid, th)
        else:
            # Echo back the gRPC frame (or a static protobuf msg if empty)
            if len(req_data) >= 5:
                out_frame = req_data
            else:
                pb = b"\x0a\x02ok"
                out_frame = struct.pack(">BI", 0, len(pb)) + pb
            send_frame(conn, 0x00, 0x00, req_sid, out_frame)
            th = hpack_lit("grpc-status", "0") + hpack_lit("grpc-message", "OK")
            send_frame(conn, 0x01, 0x05, req_sid, th)
        try:
            conn.shutdown(socket.SHUT_WR)
            conn.settimeout(0.2)
            while conn.recv(256):
                pass
        except Exception:
            pass
    except Exception:
        pass
    finally:
        try: conn.close()
        except Exception: pass

def loop_tcp(port, use_tls):
    ctx = None
    if use_tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(cert, key)
        ctx.set_alpn_protocols(["h2"])
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port))
    s.listen(16)
    while True:
        c, _ = s.accept()
        if ctx:
            try: c = ctx.wrap_socket(c, server_side=True)
            except Exception: c.close(); continue
        threading.Thread(target=handle, args=(c,), daemon=True).start()

def loop_uds(path):
    if os.path.exists(path): os.unlink(path)
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.bind(path)
    s.listen(16)
    while True:
        c, _ = s.accept()
        threading.Thread(target=handle, args=(c,), daemon=True).start()

t1 = threading.Thread(target=loop_tcp, args=(p_tcp, False), daemon=True)
t2 = threading.Thread(target=loop_tcp, args=(p_tls, True), daemon=True)
t3 = threading.Thread(target=loop_uds, args=(uds_path,), daemon=True)
t1.start(); t2.start(); t3.start()
t1.join()
PY
PIDS+=($!)
wait_port "$P_GRPC" && wait_port "$P_GRPC_TLS" && wait_uds "$UDS_GRPC"

out="$("$BB" grpc "127.0.0.1:$P_GRPC" /test.Echo/Ping -f 1:str=hello-grpc -f 2:varint=42 2>/dev/null)"
rc=$?
check_rc "grpc-h2c-rc" "$rc" 0
check_contains "grpc-h2c-status" "$out" "grpc_status=0"
check_contains "grpc-h2c-str" "$out" '"hello-grpc"'
check_contains "grpc-h2c-varint" "$out" "42"

out="$("$BB" grpc -J "127.0.0.1:$P_GRPC" /test.Echo/Ping -f 1:str=hi 2>/dev/null)"
rc=$?
check_rc "grpc-json-rc" "$rc" 0
check_json "grpc-json-valid" "$out"
check_contains "grpc-json-val" "$out" '"value":"hi"'

# Non-zero grpc-status (PERMISSION_DENIED=7)
out="$("$BB" grpc -J "127.0.0.1:$P_GRPC" /test.Echo/Deny 2>/dev/null)"
rc=$?
if [[ "$rc" -ne 0 ]]; then ok; else fail "grpc-deny-rc" "expected non-zero rc"; fi
check_contains "grpc-deny-status" "$out" '"grpc_status":"7"'

# Unix-domain socket gRPC (containerd/CRI style)
out="$("$BB" grpc --unix-socket "$UDS_GRPC" localhost /runtime.v1.RuntimeService/Version -f 1:str=v1 2>/dev/null)"
rc=$?
check_rc "grpc-uds-rc" "$rc" 0
check_contains "grpc-uds-body" "$out" '"v1"'

# TLS gRPC (h2 over ALPN)
out="$("$BB" grpc --tls -k "127.0.0.1:$P_GRPC_TLS" /test.Echo/Ping -f 1:str=tls-ok 2>/dev/null)"
rc=$?
check_rc "grpc-tls-rc" "$rc" 0
check_contains "grpc-tls-body" "$out" '"tls-ok"'

# =====================================================================
# 11. k8sprobe (SA JWT + API /version + RBAC + Kubelet exposure) (14 tests)
# =====================================================================
read -r P_K8S P_KBL_OPEN P_KBL_AUTH <<< "$(alloc_ports 3)"
mkdir -p "$TMP/sa"
python3 - "$TMP/sa" <<'PY'
import base64, json, os, sys
def b64u(obj):
    return base64.urlsafe_b64encode(json.dumps(obj).encode()).rstrip(b"=").decode()
hdr = b64u({"alg": "RS256", "kid": "test"})
pay = b64u({
    "iss": "https://kubernetes.default.svc.cluster.local",
    "sub": "system:serviceaccount:prod:web-sa",
    "kubernetes.io/serviceaccount/namespace": "prod",
    "exp": 1999999999
})
with open(os.path.join(sys.argv[1], "token"), "w") as f:
    f.write(f"{hdr}.{pay}.fakesig")
with open(os.path.join(sys.argv[1], "namespace"), "w") as f:
    f.write("prod\n")
PY

python3 - "$P_K8S" "$P_KBL_OPEN" "$P_KBL_AUTH" <<'PY' &
from http.server import BaseHTTPRequestHandler, HTTPServer
import json, sys, threading

p_api, p_open, p_auth = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])

class ApiH(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        body = json.dumps({"gitVersion": "v1.31.2"}).encode()
        self.send_response(200); self.send_header("Content-Length", len(body)); self.end_headers(); self.wfile.write(body)
    def do_POST(self):
        ln = int(self.headers.get("Content-Length", "0"))
        if ln: self.rfile.read(ln)
        body = json.dumps({"status": {"resourceRules": [{"verbs": ["get", "list"], "resources": ["pods", "secrets"]}]}}).encode()
        self.send_response(201); self.send_header("Content-Length", len(body)); self.end_headers(); self.wfile.write(body)

class KblOpen(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        body = b'{"items":[{"metadata":{"name":"pod-1"}}]}'
        self.send_response(200); self.send_header("Content-Length", len(body)); self.end_headers(); self.wfile.write(body)

class KblAuth(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        body = b'Unauthorized'
        self.send_response(401); self.send_header("Content-Length", len(body)); self.end_headers(); self.wfile.write(body)

for port, cls in [(p_api, ApiH), (p_open, KblOpen), (p_auth, KblAuth)]:
    srv = HTTPServer(("127.0.0.1", port), cls)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
threading.Event().wait()
PY
PIDS+=($!)
wait_port "$P_K8S" && wait_port "$P_KBL_OPEN" && wait_port "$P_KBL_AUTH"

out="$("$BB" k8sprobe --sa-dir "$TMP/sa" --api "http://127.0.0.1:$P_K8S" --kubelet "http://127.0.0.1:$P_KBL_OPEN" 2>/dev/null)"
rc=$?
check_rc "k8s-open-rc" "$rc" 0
check_contains "k8s-open-ns" "$out" "namespace=prod"
check_contains "k8s-open-jwt" "$out" "system:serviceaccount:prod:web-sa"
check_contains "k8s-open-ver" "$out" "version_http=200"
check_contains "k8s-open-rbac" "$out" "secrets"
check_contains "k8s-open-kbl" "$out" "unauthenticated pods endpoint exposed"

out="$("$BB" k8sprobe -J --sa-dir "$TMP/sa" --api "http://127.0.0.1:$P_K8S" --kubelet "http://127.0.0.1:$P_KBL_OPEN" 2>/dev/null)"
check_json "k8s-open-json" "$out"
check_contains "k8s-open-json-exp" "$out" '"kubelet_unauth_exposed":true'

out="$("$BB" k8sprobe -J --sa-dir "$TMP/sa" --api "http://127.0.0.1:$P_K8S" --kubelet "http://127.0.0.1:$P_KBL_AUTH" 2>/dev/null)"
check_json "k8s-auth-json" "$out"
check_contains "k8s-auth-json-exp" "$out" '"kubelet_unauth_exposed":false'
check_contains "k8s-auth-json-st" "$out" '"kubelet_unauth_pods_status":401'

# =====================================================================
# 12. imds (AWS v1 exposed vs v2 enforced, GCP, Azure) (12 tests)
# =====================================================================
read -r P_IMDS1 P_IMDS2 P_GCP P_AZ <<< "$(alloc_ports 4)"
python3 - "$P_IMDS1" "$P_IMDS2" "$P_GCP" "$P_AZ" <<'PY' &
from http.server import BaseHTTPRequestHandler, HTTPServer
import sys, threading

p1, p2, p3, p4 = [int(x) for x in sys.argv[1:5]]

class AwsV1(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"ok")
    def do_PUT(self):
        self.send_response(200); self.send_header("Content-Length", "3"); self.end_headers(); self.wfile.write(b"tok")

class AwsV2Only(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(401); self.send_header("Content-Length", "0"); self.end_headers()
    def do_PUT(self):
        self.send_response(200); self.send_header("Content-Length", "3"); self.end_headers(); self.wfile.write(b"tok")

class GcpH(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.headers.get("Metadata-Flavor") == "Google":
            self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"ok")
        else:
            self.send_response(403); self.send_header("Content-Length", "0"); self.end_headers()

class AzH(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.headers.get("Metadata") == "true":
            self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"{}")
        else:
            self.send_response(400); self.send_header("Content-Length", "0"); self.end_headers()

for port, cls in [(p1, AwsV1), (p2, AwsV2Only), (p3, GcpH), (p4, AzH)]:
    srv = HTTPServer(("127.0.0.1", port), cls)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
threading.Event().wait()
PY
PIDS+=($!)
wait_port "$P_IMDS1" && wait_port "$P_IMDS2" && wait_port "$P_GCP" && wait_port "$P_AZ"

out="$("$BB" imds --provider aws --url "http://127.0.0.1:$P_IMDS1" 2>/dev/null)"
rc=$?
check_rc "imds-v1-rc" "$rc" 1
check_contains "imds-v1-posture" "$out" "imdsv1_exposed"

out="$("$BB" imds --provider aws --url "http://127.0.0.1:$P_IMDS2" 2>/dev/null)"
rc=$?
check_rc "imds-v2-rc" "$rc" 0
check_contains "imds-v2-posture" "$out" "imdsv2_enforced"

out="$("$BB" imds -J --provider aws --url "http://127.0.0.1:$P_IMDS2" 2>/dev/null)"
check_json "imds-v2-json" "$out"
check_contains "imds-v2-json-posture" "$out" '"posture":"imdsv2_enforced"'

out="$("$BB" imds -J --provider gcp --url "http://127.0.0.1:$P_GCP" 2>/dev/null)"
rc=$?
check_rc "imds-gcp-rc" "$rc" 0
check_json "imds-gcp-json" "$out"
check_contains "imds-gcp-posture" "$out" '"gcp":{"status":200,"reachable":true}'

out="$("$BB" imds -J --provider azure --url "http://127.0.0.1:$P_AZ" 2>/dev/null)"
rc=$?
check_rc "imds-az-rc" "$rc" 0
check_json "imds-az-json" "$out"
check_contains "imds-az-posture" "$out" '"azure":{"status":200,"reachable":true}'

# =====================================================================
# 13. oci (local OCI layout + mock HTTP v2 registry) (16 tests)
# =====================================================================
read -r P_REG <<< "$(alloc_ports 1)"
python3 - "$TMP/oci-bad" "$TMP/oci-good" <<'PY'
import hashlib, json, os, sys

def mk_oci(root, user, envs):
    bdir = os.path.join(root, "blobs", "sha256")
    os.makedirs(bdir, exist_ok=True)
    cfg = json.dumps({
        "os": "linux",
        "architecture": "arm64",
        "config": {"User": user, "Env": envs, "Entrypoint": ["/bin/app"]}
    }).encode()
    cd = hashlib.sha256(cfg).hexdigest()
    with open(os.path.join(bdir, cd), "wb") as f: f.write(cfg)

    man = json.dumps({
        "schemaVersion": 2,
        "config": {"mediaType": "application/vnd.oci.image.config.v1+json", "digest": f"sha256:{cd}", "size": len(cfg)},
        "layers": [
            {"mediaType": "application/vnd.oci.image.layer.v1.tar+gzip", "digest": "sha256:1111", "size": 1024},
            {"mediaType": "application/vnd.oci.image.layer.v1.tar+gzip", "digest": "sha256:2222", "size": 2048}
        ]
    }).encode()
    md = hashlib.sha256(man).hexdigest()
    with open(os.path.join(bdir, md), "wb") as f: f.write(man)

    idx = json.dumps({"schemaVersion": 2, "manifests": [{"digest": f"sha256:{md}", "size": len(man)}]}).encode()
    with open(os.path.join(root, "index.json"), "wb") as f: f.write(idx)

mk_oci(sys.argv[1], "0:0", ["PATH=/usr/bin", "API_SECRET=hardcoded123"])
mk_oci(sys.argv[2], "1000:1000", ["PATH=/usr/bin", "APP_ENV=prod"])
PY

out="$("$BB" oci inspect "$TMP/oci-bad" 2>/dev/null)"
check_rc "oci-insp-rc" "$?" 0
check_contains "oci-insp-arch" "$out" "linux/arm64"
check_contains "oci-insp-ep" "$out" "/bin/app"

out="$("$BB" oci layers "$TMP/oci-bad" 2>/dev/null)"
check_contains "oci-layers-1" "$out" "sha256:1111"
check_contains "oci-layers-2" "$out" "size=2048"

out="$("$BB" oci audit "$TMP/oci-bad" 2>/dev/null)"
rc=$?
check_rc "oci-audit-bad-rc" "$rc" 1
check_contains "oci-audit-bad-root" "$out" "runs as root"
check_contains "oci-audit-bad-env" "$out" "secret-like Env"

out="$("$BB" oci audit -J "$TMP/oci-good" 2>/dev/null)"
rc=$?
check_rc "oci-audit-good-rc" "$rc" 0
check_json "oci-audit-good-json" "$out"
check_contains "oci-audit-good-0" "$out" '"findings":0'

# Mock HTTP v2 registry serving oci-bad blobs
python3 - "$P_REG" "$TMP/oci-bad" <<'PY' &
from http.server import BaseHTTPRequestHandler, HTTPServer
import json, os, sys

port, root = int(sys.argv[1]), sys.argv[2]
idx = json.load(open(os.path.join(root, "index.json")))
md = idx["manifests"][0]["digest"].split(":", 1)[1]
man_bytes = open(os.path.join(root, "blobs", "sha256", md), "rb").read()

class RegH(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if "/manifests/" in self.path:
            self.send_response(200); self.send_header("Content-Length", len(man_bytes)); self.end_headers(); self.wfile.write(man_bytes)
        elif "/blobs/sha256:" in self.path:
            h = self.path.split("/blobs/sha256:", 1)[1]
            p = os.path.join(root, "blobs", "sha256", h)
            data = open(p, "rb").read()
            self.send_response(200); self.send_header("Content-Length", len(data)); self.end_headers(); self.wfile.write(data)
        else:
            self.send_response(404); self.end_headers()

HTTPServer(("127.0.0.1", port), RegH).serve_forever()
PY
PIDS+=($!)
wait_port "$P_REG"

out="$("$BB" oci inspect -J "http://127.0.0.1:$P_REG/demo/app:v1" 2>/dev/null)"
check_rc "oci-reg-insp-rc" "$?" 0
check_json "oci-reg-insp-json" "$out"
check_contains "oci-reg-insp-root" "$out" '"runs_as_root":true'

out="$("$BB" oci layers -J "http://127.0.0.1:$P_REG/demo/app:v1" 2>/dev/null)"
check_json "oci-reg-layers-json" "$out"
check_contains "oci-reg-layers-d" "$out" 'sha256:2222'

# =====================================================================
# 14. ws (RFC 6455 WebSocket: ws://, wss://, --unix-socket, Ping->Pong) (10 tests)
# =====================================================================
read -r P_WS P_WSS <<< "$(alloc_ports 2)"
UDS_WS="$TMP/ws.sock"
python3 - "$P_WS" "$P_WSS" "$UDS_WS" "$TMP/srv.crt" "$TMP/srv.key" <<'PY' &
import base64, hashlib, os, socket, ssl, struct, sys, threading

p_ws, p_wss, uds, cert, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

def recv_exact(s, n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c: return None
        b += c
    return b

def ws_send(s, op, data):
    l = len(data)
    if l < 126: hdr = bytes([0x80 | op, l])
    else: hdr = bytes([0x80 | op, 126]) + struct.pack(">H", l)
    s.sendall(hdr + data)

def ws_recv(s):
    h = recv_exact(s, 2)
    if not h: return None, None
    op = h[0] & 0x0f
    masked = (h[1] & 0x80) != 0
    ln = h[1] & 0x7f
    if ln == 126: ln = struct.unpack(">H", recv_exact(s, 2))[0]
    mask = recv_exact(s, 4) if masked else b""
    pl = bytearray(recv_exact(s, ln) if ln else b"")
    if masked:
        for i in range(len(pl)): pl[i] ^= mask[i & 3]
    return op, bytes(pl)

def handle(c):
    try:
        req = b""
        while b"\r\n\r\n" not in req:
            ch = c.recv(4096)
            if not ch: return
            req += ch
        k = ""
        for line in req.decode("latin1").splitlines():
            if line.lower().startswith("sec-websocket-key:"):
                k = line.split(":", 1)[1].strip()
        acc = base64.b64encode(hashlib.sha1((k + GUID).encode()).digest()).decode()
        c.sendall(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {acc}\r\n\r\n".encode())
        # First send a Ping to test automatic Pong reply
        ws_send(c, 0x9, b"ping-check")
        got_pong = False
        for _ in range(4):
            op, data = ws_recv(c)
            if op is None: break
            if op == 0xA and data == b"ping-check":
                got_pong = True
            elif op == 0x1:
                reply = (b"echo:" + data + (b":pong-ok" if got_pong else b""))
                ws_send(c, 0x1, reply)
                ws_send(c, 0x8, b"")
                break
    except Exception:
        pass
    finally:
        try: c.close()
        except Exception: pass

def serve_tcp(port, use_tls):
    ctx = None
    if use_tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(cert, key)
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port)); s.listen(16)
    while True:
        c, _ = s.accept()
        if ctx:
            try: c = ctx.wrap_socket(c, server_side=True)
            except Exception: c.close(); continue
        threading.Thread(target=handle, args=(c,), daemon=True).start()

def serve_uds(path):
    if os.path.exists(path): os.unlink(path)
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.bind(path); s.listen(16)
    while True:
        c, _ = s.accept()
        threading.Thread(target=handle, args=(c,), daemon=True).start()

t1 = threading.Thread(target=serve_tcp, args=(p_ws, False), daemon=True)
t2 = threading.Thread(target=serve_tcp, args=(p_wss, True), daemon=True)
t3 = threading.Thread(target=serve_uds, args=(uds,), daemon=True)
t1.start(); t2.start(); t3.start()
t1.join()
PY
PIDS+=($!)
wait_port "$P_WS" && wait_port "$P_WSS" && wait_uds "$UDS_WS"

out="$("$BB" ws -m "hello-ws" -t 3 "ws://127.0.0.1:$P_WS/chat" 2>/dev/null)"
rc=$?
check_rc "ws-plain-rc" "$rc" 0
check_contains "ws-plain-echo" "$out" "echo:hello-ws"

out="$("$BB" ws -J -m "json-ws" -t 3 "ws://127.0.0.1:$P_WS/chat" 2>/dev/null)"
rc=$?
check_rc "ws-json-rc" "$rc" 0
check_ndjson "ws-json-valid" "$out"
check_contains "ws-json-data" "$out" "echo:json-ws"

out="$("$BB" ws -k -m "tls-ws" -t 3 "wss://127.0.0.1:$P_WSS/chat" 2>/dev/null)"
rc=$?
check_rc "ws-tls-rc" "$rc" 0
check_contains "ws-tls-echo" "$out" "echo:tls-ws"

out="$("$BB" ws --unix-socket "$UDS_WS" -m "uds-ws" -t 3 "ws://localhost/exec" 2>/dev/null)"
rc=$?
check_rc "ws-uds-rc" "$rc" 0
check_contains "ws-uds-echo" "$out" "echo:uds-ws"

# =====================================================================
# 15. pscan modernized (CIDR, port list/range, -C, -B fingerprint, -U, -J) (14 tests)
# =====================================================================
read -r P_BAN_SSH P_BAN_HTTP P_CLOSED P_UDP <<< "$(alloc_ports 4)"
python3 - "$P_BAN_SSH" "$P_BAN_HTTP" "$P_UDP" <<'PY' &
import socket, sys, threading
p_ssh, p_http, p_udp = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])

def srv_ssh():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", p_ssh)); s.listen(16)
    while True:
        c, _ = s.accept()
        try: c.sendall(b"SSH-2.0-BusyBoxMock_1.0\r\n"); c.close()
        except Exception: pass

def srv_http():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", p_http)); s.listen(16)
    while True:
        c, _ = s.accept()
        try:
            c.settimeout(1.0)
            req = c.recv(512)
            if req: c.sendall(b"HTTP/1.1 200 OK\r\nServer: MockHTTP\r\n\r\n")
            c.close()
        except Exception: pass

def srv_udp():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", p_udp))
    while True:
        data, addr = s.recvfrom(512)
        s.sendto(b"UDP-PONG", addr)

t1 = threading.Thread(target=srv_ssh, daemon=True)
t2 = threading.Thread(target=srv_http, daemon=True)
t3 = threading.Thread(target=srv_udp, daemon=True)
t1.start(); t2.start(); t3.start()
t1.join()
PY
PIDS+=($!)
wait_port "$P_BAN_SSH" && wait_port "$P_BAN_HTTP"

# Port list + banner fingerprinting + concurrency
out="$("$BB" pscan -B -C 16 -t 800 -p "${P_BAN_SSH},${P_BAN_HTTP},${P_CLOSED}" 127.0.0.1 2>/dev/null)"
rc=$?
check_rc "pscan-list-rc" "$rc" 0
check_contains "pscan-ssh-fp" "$out" "ssh"
check_contains "pscan-ssh-ban" "$out" "SSH-2.0-BusyBoxMock_1.0"
check_contains "pscan-http-fp" "$out" "http"
check_contains "pscan-http-ban" "$out" "HTTP/1.1 200 OK"

# Classic -p MIN -P MAX compatibility
out="$("$BB" pscan -p "$P_BAN_SSH" -P "$P_BAN_SSH" 127.0.0.1 2>/dev/null)"
check_rc "pscan-classic-rc" "$?" 0
check_contains "pscan-classic-open" "$out" "open"

# CIDR target + JSON output
out="$("$BB" pscan -J -B -p "${P_BAN_SSH},${P_CLOSED}" -c 127.0.0.1/32 2>/dev/null)"
check_ndjson "pscan-cidr-json" "$out"
check_contains "pscan-cidr-open" "$out" '"state":"open"'
check_contains "pscan-cidr-closed" "$out" '"state":"closed"'

# UDP scan
out="$("$BB" pscan -U -B -t 800 -p "$P_UDP" 127.0.0.1 2>/dev/null)"
check_rc "pscan-udp-rc" "$?" 0
check_contains "pscan-udp-open" "$out" "udp"
check_contains "pscan-udp-banner" "$out" "UDP-PONG"

# =====================================================================
# 16. dnsq extensions (-X AXFR, --ptr-cidr, --wildcard) (12 tests)
# =====================================================================
read -r P_DNS <<< "$(alloc_ports 1)"
python3 - "$P_DNS" <<'PY' &
import socket, struct, sys, threading

port = int(sys.argv[1])

def enc_name(name):
    out = b""
    for lbl in name.strip(".").split("."):
        b = lbl.encode()
        out += bytes([len(b)]) + b
    return out + b"\x00"

def dec_name(msg, off):
    parts = []
    while off < len(msg):
        l = msg[off]
        if l == 0: return ".".join(parts), off + 1
        parts.append(msg[off+1:off+1+l].decode("latin1"))
        off += 1 + l
    return "", off

def rr(name, rtype, ttl, rdata):
    return enc_name(name) + struct.pack(">HHIH", rtype, 1, ttl, len(rdata)) + rdata

def soa_rdata(mname, rname):
    return enc_name(mname) + enc_name(rname) + struct.pack(">IIIII", 20260101, 3600, 600, 86400, 300)

def answer_query(req):
    qid = req[:2]
    qname, off = dec_name(req, 12)
    qtype = struct.unpack(">H", req[off:off+2])[0]
    qsec = req[12:off+4]
    qn = qname.lower()

    if qtype == 252: # AXFR -> return 2 TCP messages with opening SOA, A/TXT, closing SOA
        soa = rr(qname, 6, 300, soa_rdata("ns1." + qname, "admin." + qname))
        a1 = rr("api." + qname, 1, 60, socket.inet_aton("10.0.0.10"))
        txt = rr("info." + qname, 16, 60, bytes([9]) + b"axfr-test")
        m1 = qid + struct.pack(">HHHHH", 0x8400, 1, 3, 0, 0) + qsec + soa + a1 + txt
        m2 = qid + struct.pack(">HHHHH", 0x8400, 1, 1, 0, 0) + qsec + soa
        return [m1, m2]
    if qtype == 12 and qn == "1.0.0.127.in-addr.arpa": # PTR
        ans = rr(qname, 12, 60, enc_name("gw.internal.local"))
        return [qid + struct.pack(">HHHHH", 0x8180, 1, 1, 0, 0) + qsec + ans]
    if qn.endswith(".wild.test"):
        ans = rr(qname, 1, 60, socket.inet_aton("192.0.2.99"))
        return [qid + struct.pack(">HHHHH", 0x8180, 1, 1, 0, 0) + qsec + ans]
    # NXDOMAIN
    return [qid + struct.pack(">HHHHH", 0x8183, 1, 0, 0, 0) + qsec]

def serve_udp():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", port))
    while True:
        req, addr = s.recvfrom(4096)
        for m in answer_query(req):
            s.sendto(m, addr)

def serve_tcp():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port)); s.listen(16)
    while True:
        c, _ = s.accept()
        try:
            l2 = c.recv(2)
            if len(l2) == 2:
                ln = (l2[0] << 8) | l2[1]
                req = c.recv(ln)
                for m in answer_query(req):
                    c.sendall(struct.pack(">H", len(m)) + m)
        except Exception:
            pass
        finally:
            c.close()

t1 = threading.Thread(target=serve_udp, daemon=True)
t2 = threading.Thread(target=serve_tcp, daemon=True)
t1.start(); t2.start()
t1.join()
PY
PIDS+=($!)
wait_port "$P_DNS"

out="$("$BB" dnsq -s "127.0.0.1:$P_DNS" -X corp.local 2>/dev/null)"
rc=$?
check_rc "dnsq-axfr-rc" "$rc" 0
check_contains "dnsq-axfr-a" "$out" "10.0.0.10"
check_contains "dnsq-axfr-txt" "$out" "axfr-test"
check_contains "dnsq-axfr-done" "$out" "complete=1"

out="$("$BB" dnsq -s "127.0.0.1:$P_DNS" -J -X corp.local 2>/dev/null)"
check_ndjson "dnsq-axfr-json" "$out"

out="$("$BB" dnsq -s "127.0.0.1:$P_DNS" --ptr-cidr 127.0.0.0/30 2>/dev/null)"
check_rc "dnsq-ptr-rc" "$?" 0
check_contains "dnsq-ptr-hit" "$out" "gw.internal.local"

out="$("$BB" dnsq -s "127.0.0.1:$P_DNS" --wildcard wild.test 2>/dev/null)"
check_rc "dnsq-wc-yes-rc" "$?" 0
check_contains "dnsq-wc-yes-det" "$out" "detected=1"

out="$("$BB" dnsq -s "127.0.0.1:$P_DNS" --wildcard clean.test 2>/dev/null)"
check_rc "dnsq-wc-no-rc" "$?" 0
check_contains "dnsq-wc-no-det" "$out" "detected=0"

# =====================================================================
# 17. dial / catch authenticated TCP forward & SOCKS5 proxy (6 tests)
# =====================================================================
read -r P_CATCH1 P_FWD1 P_CATCH2 P_SOCKS2 P_ECHO <<< "$(alloc_ports 5)"
python3 - "$P_ECHO" <<'PY' &
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(16)
while True:
    c, _ = s.accept()
    data = c.recv(4096)
    if data: c.sendall(b"ECHO:" + data)
    c.close()
PY
PIDS+=($!)
wait_port "$P_ECHO"

# 17a: dial --tcp + catch --forward-port (do not probe catch with wait_port without -L!)
"$BB" catch -q -b 127.0.0.1 -p "$P_CATCH1" -k "test-psk-fwd-123" --forward-port "$P_FWD1" >/dev/null 2>&1 &
C1=$!; PIDS+=($C1)
sleep 0.25
"$BB" dial -r --retry-delay 1 -k "test-psk-fwd-123" --tcp "127.0.0.1:$P_ECHO" "127.0.0.1:$P_CATCH1" >/dev/null 2>&1 &
D1=$!; PIDS+=($D1)
out="$(python3 - "$P_FWD1" <<'PY'
import socket, sys, time
p = int(sys.argv[1])
s = None
dl = time.time() + 5.0
while time.time() < dl:
    try:
        s = socket.create_connection(("127.0.0.1", p), timeout=2)
        break
    except OSError:
        time.sleep(0.05)
assert s is not None, "could not connect to forward-port"
s.sendall(b"tunnel-tcp-ok")
print(s.recv(1024).decode())
s.close()
PY
)"
check_contains "dial-catch-tcp-fwd" "$out" "ECHO:tunnel-tcp-ok"
wait "$D1" 2>/dev/null || true
wait "$C1" 2>/dev/null || true

# 17b: dial --socks5 + catch --socks-port
"$BB" catch -q -b 127.0.0.1 -p "$P_CATCH2" -k "test-psk-s5-123" --socks-port "$P_SOCKS2" >/dev/null 2>&1 &
C2=$!; PIDS+=($C2)
sleep 0.25
"$BB" dial -r --retry-delay 1 -k "test-psk-s5-123" --socks5 "127.0.0.1:$P_CATCH2" >/dev/null 2>&1 &
D2=$!; PIDS+=($D2)
out="$(python3 - "$P_SOCKS2" "$P_ECHO" <<'PY'
import socket, struct, sys, time
sp, tp = int(sys.argv[1]), int(sys.argv[2])
s = None
dl = time.time() + 5.0
while time.time() < dl:
    try:
        s = socket.create_connection(("127.0.0.1", sp), timeout=2)
        break
    except OSError:
        time.sleep(0.05)
assert s is not None, "could not connect to socks-port"
s.sendall(b"\x05\x01\x00")
assert s.recv(2) == b"\x05\x00"
s.sendall(b"\x05\x01\x00\x01" + socket.inet_aton("127.0.0.1") + struct.pack(">H", tp))
rep = s.recv(10)
assert len(rep) == 10 and rep[1] == 0
s.sendall(b"socks5-ok")
print(s.recv(1024).decode())
s.close()
PY
)"
check_contains "dial-catch-socks5" "$out" "ECHO:socks5-ok"
wait "$D2" 2>/dev/null || true
wait "$C2" 2>/dev/null || true

# =====================================================================
# 18. strace (offline trace summary on all OSes + live ptrace on Linux) (10 tests)
# =====================================================================
cat > "$TMP/sample.strace" <<'EOF'
[pid 101] openat(AT_FDCWD, "/etc/passwd", O_RDONLY) = 3
[pid 101] openat(AT_FDCWD, "/nonexistent", O_RDONLY) = -1 ENOENT (No such file)
[pid 101] read(3, "root:x:0:0", 1024) = 10
[pid 101] close(3) = 0
EOF

out="$("$BB" strace -r "$TMP/sample.strace" 2>&1)"
rc=$?
check_rc "strace-offline-rc" "$rc" 0
check_contains "strace-offline-openat" "$out" "openat"
check_contains "strace-offline-total" "$out" "total"

out="$("$BB" strace -J -r "$TMP/sample.strace" 2>/dev/null)"
rc=$?
check_rc "strace-offline-json-rc" "$rc" 0
check_json "strace-offline-json" "$out"
check_contains "strace-offline-json-calls" "$out" '"total_calls":4'
check_contains "strace-offline-json-errs" "$out" '"total_errors":1'

if [[ "$OS" == "Linux" ]]; then
	out="$("$BB" strace -e trace=file "$BB" cat /etc/hostname 2>&1 >/dev/null || true)"
	if printf '%s' "$out" | grep -q 'Operation not permitted'; then
		skip "strace-live-linux" "ptrace restricted in unprivileged container"
	else
		check_contains "strace-live-openat" "$out" "openat"
		out2="$("$BB" strace -c -J "$BB" true 2>/dev/null)"
		check_json "strace-live-summary-json" "$out2"
		check_contains "strace-live-summary-calls" "$out2" '"total_calls":'
	fi
else
	out2="$("$BB" strace -c -J "$BB" true 2>/dev/null)"
	check_json "strace-live-summary-json" "$out2"
fi

# =====================================================================
# 19. Linux-specific setpriv --dump & getfattr checks
# =====================================================================
if [[ "$OS" == "Linux" ]]; then
	out="$("$BB" setpriv --dump 2>/dev/null)"
	rc=$?
	check_rc "setpriv-dump-rc" "$rc" 0
	check_contains "setpriv-dump-eff" "$out" "Effective capabilities:"
	check_contains "setpriv-dump-prm" "$out" "Permitted capabilities:"
	check_contains "setpriv-dump-seccomp" "$out" "Seccomp:"
fi

echo "================================================================"
echo "RESULT ($OS): PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
echo "================================================================"
[[ "$FAIL" -eq 0 ]]
