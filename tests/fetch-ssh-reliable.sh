#!/usr/bin/env bash
# End-to-end verification of `fetch` high-speed/reliability upgrades:
#   1. Parallel OpenSSH transport (`user@host:/path`) via native `fetch --serve-v2`
#      (GET + PUT of 4 MiB striped file with zstd + recursive 200-file tree).
#   2. Parallel OpenSSH transport against STOCK OpenSSH (inline Python 3 v2
#      micro-server via `--ssh-remote python3`: GET + PUT + recursive tree with
#      spaces + HASHB/COPYB delta block sync — ZERO busybox needed on remote!).
#   3. Fault-injection TCP proxy (forcibly drops/RSTs active worker connections
#      mid-transfer) -> verifies automatic per-stream re-queue + reconnect +
#      100% intact SHA-256 on both GET and PUT!
#   4. Sub-10ms fast crash-resume (`SIGINT` -> WAL flush -> instant restart
#      skipping tree scan + `--rescan` override).
#   5. High-concurrency pipelining stress (`--pipeline 32 -j 8`) on 1,000 files.
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

WORK="$(mktemp -d)"
PIDS=()
cleanup() {
	for p in "${PIDS[@]:-}"; do
		kill "$p" 2>/dev/null || true
		wait "$p" 2>/dev/null || true
	done
	rm -rf "$WORK"
}
trap cleanup EXIT

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1" >&2; }

sha_of() { "$BB" sha256sum "$1" | awk '{print $1}'; }
tree_digest() {
	(cd "$1" && "$BB" find . -type f | LC_ALL=C "$BB" sort | while IFS= read -r f; do
		printf '%s  %s\n' "$(sha_of "$f")" "$f"
	done | "$BB" sha256sum | awk '{print $1}')
}

pick_port() {
	python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

wait_port() {
	local port="$1"
	for _ in $(seq 1 60); do
		python3 -c "import socket,sys; s=socket.socket(); s.settimeout(0.2); s.connect(('127.0.0.1',$port)); s.close()" 2>/dev/null && return 0
		sleep 0.1
	done
	return 1
}

SRV="$WORK/srv"
CLI="$WORK/cli"
mkdir -p "$SRV" "$CLI" "$WORK/home/.ssh"
chmod 700 "$WORK/home/.ssh"
export HOME="$WORK/home"

echo "=== Preparing fixtures ==="
python3 - "$SRV" <<'PY'
import os, sys
srv = sys.argv[1]
# 4 MiB semi-compressible file (16 x 256 KiB blocks)
with open(os.path.join(srv, "big.bin"), "wb") as f:
    for i in range(16):
        hdr = f"BLOCK-{i:04d}-".encode()
        blk = (hdr * (65536 // len(hdr) + 1))[:65536] + os.urandom(196608)
        f.write(blk)

# 200-file recursive tree with nested dirs & spaces
tdir = os.path.join(srv, "ssh_tree")
for i in range(200):
    d = os.path.join(tdir, f"dir {i % 10}", f"sub_{i % 5}")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, f"file {i:04d}.dat"), "wb") as f:
        f.write(f"payload-{i:04d}-".encode() * ((i % 20) + 1))

# 600-file + 2 MiB file tree for crash-resume & pipeline tests
pdir = os.path.join(srv, "pipe_tree")
for i in range(600):
    d = os.path.join(pdir, f"b{i % 20:02d}")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, f"f_{i:04d}.txt"), "wb") as f:
        f.write(f"item-{i:04d}-".encode() * 64)
with open(os.path.join(pdir, "large_2m.bin"), "wb") as f:
    f.write(os.urandom(2 * 1024 * 1024))
PY

BIG_SHA="$(sha_of "$SRV/big.bin")"
SSH_TREE_SHA="$(tree_digest "$SRV/ssh_tree")"
PIPE_TREE_SHA="$(tree_digest "$SRV/pipe_tree")"

# ----------------------------------------------------------------------------
echo "=== 1 & 2. Parallel SSH (native --serve-v2 + stock OpenSSH Python 3 backend) ==="
if command -v ssh-keygen >/dev/null 2>&1; then
	ssh-keygen -q -t ed25519 -f "$WORK/ident" -N '' >/dev/null 2>&1
	cp "$WORK/ident.pub" "$WORK/authorized_keys"
	chmod 600 "$WORK/authorized_keys"

	SP="$(pick_port)"
	"$BB" sshd -p "$SP" -b 127.0.0.1 -a "$WORK/authorized_keys" >"$WORK/sshd.log" 2>&1 &
	PIDS+=($!)
	wait_port "$SP" || { echo "sshd failed to start"; cat "$WORK/sshd.log"; exit 1; }

	SSH_CMD="$BB ssh -o StrictHostKeyChecking=no"

	# 1a. Native `fetch --serve-v2` backend: GET 4 MiB with zstd + 4 parallel SSH streams + 16x pipeline
	"$BB" fetch get -j 4 --pipeline 16 -z -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote "$BB fetch --serve-v2" \
		"user@127.0.0.1:$SRV/big.bin" "$CLI/ssh_native_get.bin"
	[[ "$(sha_of "$CLI/ssh_native_get.bin")" == "$BIG_SHA" ]] \
		&& ok "SSH native --serve-v2 GET 4 MiB (-j 4 --pipeline 16 -z)" \
		|| fail "SSH native GET digest mismatch"

	# 1b. Native `fetch --serve-v2` backend: PUT 4 MiB with zstd
	"$BB" fetch put -j 4 --pipeline 16 -z -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote "$BB fetch --serve-v2" \
		"$CLI/ssh_native_get.bin" "user@127.0.0.1:$SRV/ssh_native_put.bin"
	[[ "$(sha_of "$SRV/ssh_native_put.bin")" == "$BIG_SHA" ]] \
		&& ok "SSH native --serve-v2 PUT 4 MiB (-j 4 --pipeline 16 -z)" \
		|| fail "SSH native PUT digest mismatch"

	# 1c. Native `fetch --serve-v2` backend: recursive 200-file tree GET + PUT
	"$BB" fetch get -r -j 4 --pipeline 16 -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote "$BB fetch --serve-v2" \
		"user@127.0.0.1:$SRV/ssh_tree" "$CLI/ssh_native_tree"
	[[ "$(tree_digest "$CLI/ssh_native_tree")" == "$SSH_TREE_SHA" ]] \
		&& ok "SSH native --serve-v2 recursive GET (200 files w/ spaces)" \
		|| fail "SSH native recursive GET mismatch"

	"$BB" fetch put -r -j 4 --pipeline 16 -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote "$BB fetch --serve-v2" \
		"$CLI/ssh_native_tree" "user@127.0.0.1:$SRV/ssh_native_tree_put"
	[[ "$(tree_digest "$SRV/ssh_native_tree_put")" == "$SSH_TREE_SHA" ]] \
		&& ok "SSH native --serve-v2 recursive PUT (200 files w/ spaces)" \
		|| fail "SSH native recursive PUT mismatch"

	# 2a. Stock OpenSSH Python 3 micro-server backend (ZERO busybox on remote!)
	"$BB" fetch get -j 4 --pipeline 16 -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3 \
		"user@127.0.0.1:$SRV/big.bin" "$CLI/ssh_py_get.bin"
	[[ "$(sha_of "$CLI/ssh_py_get.bin")" == "$BIG_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3 micro-server) GET 4 MiB (-j 4 --pipeline 16)" \
		|| fail "Stock OpenSSH Python 3 GET mismatch"

	# 2b. Stock OpenSSH Python 3 backend: PUT 4 MiB
	"$BB" fetch put -j 4 --pipeline 16 -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3 \
		"$CLI/ssh_py_get.bin" "user@127.0.0.1:$SRV/ssh_py_put.bin"
	[[ "$(sha_of "$SRV/ssh_py_put.bin")" == "$BIG_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3 micro-server) PUT 4 MiB (-j 4 --pipeline 16)" \
		|| fail "Stock OpenSSH Python 3 PUT mismatch"

	# 2c. Stock OpenSSH Python 3 backend: recursive 200-file tree GET + PUT
	"$BB" fetch get -r -j 4 --pipeline 16 -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3 \
		"user@127.0.0.1:$SRV/ssh_tree" "$CLI/ssh_py_tree"
	[[ "$(tree_digest "$CLI/ssh_py_tree")" == "$SSH_TREE_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3) recursive GET (200 files w/ spaces)" \
		|| fail "Stock OpenSSH Python 3 recursive GET mismatch"

	"$BB" fetch put -r -j 4 --pipeline 16 -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3 \
		"$CLI/ssh_py_tree" "user@127.0.0.1:$SRV/ssh_py_tree_put"
	[[ "$(tree_digest "$SRV/ssh_py_tree_put")" == "$SSH_TREE_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3) recursive PUT (200 files w/ spaces)" \
		|| fail "Stock OpenSSH Python 3 recursive PUT mismatch"

	# 2d. Stock OpenSSH Python 3 backend: HASHB + COPYB delta block sync!
	python3 - "$CLI/ssh_py_get.bin" <<'PY'
import os, sys, time
p = sys.argv[1]
old_mt = os.stat(p).st_mtime
with open(p, "r+b") as f:
    f.seek(5 * 262144)
    f.write(b"SSH_PY_DELTA!" * 20164)
mt = max(old_mt, time.time()) + 20
os.utime(p, (mt, mt))
PY
	DELTA_SHA="$(sha_of "$CLI/ssh_py_get.bin")"
	"$BB" fetch put -R -j 4 --pipeline 16 -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3 \
		"$CLI/ssh_py_get.bin" "user@127.0.0.1:$SRV/ssh_py_put.bin"
	[[ "$(sha_of "$SRV/ssh_py_put.bin")" == "$DELTA_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3) PUT delta sync (HASHB+COPYB)" \
		|| fail "Stock OpenSSH Python 3 PUT delta sync mismatch"

	# 2e. Stock OpenSSH Python 3.6-3.13 C zlib compression fallback (`-z --ssh-remote python3-zlib`)
	"$BB" fetch get -j 4 --pipeline 16 -z -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3-zlib \
		"user@127.0.0.1:$SRV/big.bin" "$CLI/ssh_pyzlib_get.bin"
	[[ "$(sha_of "$CLI/ssh_pyzlib_get.bin")" == "$BIG_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3 zlib fallback) GET 4 MiB (-z -j 4)" \
		|| fail "Stock OpenSSH Python 3 zlib GET mismatch"

	"$BB" fetch put -j 4 --pipeline 16 -z -B 256K -q \
		-e "$SSH_CMD" --ssh-port "$SP" --ssh-key "$WORK/ident" \
		--ssh-remote python3-zlib \
		"$CLI/ssh_pyzlib_get.bin" "user@127.0.0.1:$SRV/ssh_pyzlib_put.bin"
	[[ "$(sha_of "$SRV/ssh_pyzlib_put.bin")" == "$BIG_SHA" ]] \
		&& ok "Stock OpenSSH (Python 3 zlib fallback) PUT 4 MiB (-z -j 4)" \
		|| fail "Stock OpenSSH Python 3 zlib PUT mismatch"
else
	echo "  SKIP: ssh-keygen not available"
fi

# ----------------------------------------------------------------------------
echo "=== 3. Fault-Injection Reliability (mid-transfer TCP drops + auto-reconnect) ==="
FP="$(pick_port)"
"$BB" fetch serve -p "$FP" -b 127.0.0.1 -d "$SRV" --plain -q >"$WORK/fsrv.log" 2>&1 &
PIDS+=($!)
wait_port "$FP" || { echo "fetch serve failed"; exit 1; }

FAULT_PORT="$(pick_port)"
FAULT_LOG="$WORK/fault.log"
FAULT_BUDGET="$WORK/fault.budget"
echo 3 > "$FAULT_BUDGET"
python3 - "$FAULT_PORT" "$FP" "$FAULT_LOG" "$FAULT_BUDGET" <<'PY' &
import socket, sys, threading

lport, tport, logpath, budgetpath = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
lock = threading.Lock()
conn_num = 0

def take_drop_token():
    with lock:
        try:
            rem = int(open(budgetpath).read().strip())
        except Exception:
            rem = 0
        if rem > 0:
            open(budgetpath, "w").write(str(rem - 1))
            return True
        return False

def pipe(a, b, cid, dropped_flag):
    total = 0
    try:
        while True:
            data = a.recv(16384)
            if not data:
                break
            b.sendall(data)
            total += len(data)
            if total >= 65536 and not dropped_flag[0]:
                if take_drop_token():
                    dropped_flag[0] = True
                    with lock:
                        with open(logpath, "a") as lf:
                            lf.write(f"DROP conn={cid} bytes={total}\n")
                    try: a.close()
                    except Exception: pass
                    try: b.close()
                    except Exception: pass
                    return
                else:
                    dropped_flag[0] = True
    except Exception:
        pass
    finally:
        try: a.close()
        except Exception: pass
        try: b.close()
        except Exception: pass

def handle(c, cid):
    try:
        u = socket.create_connection(("127.0.0.1", tport), timeout=5)
    except Exception:
        c.close()
        return
    flag = [False]
    t1 = threading.Thread(target=pipe, args=(c, u, cid, flag), daemon=True)
    t2 = threading.Thread(target=pipe, args=(u, c, cid, flag), daemon=True)
    t1.start(); t2.start()

srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", lport))
srv.listen(64)
while True:
    c, _ = srv.accept()
    with lock:
        conn_num += 1
        cid = conn_num
    threading.Thread(target=handle, args=(c, cid), daemon=True).start()
PY
PIDS+=($!)
wait_port "$FAULT_PORT" || { echo "fault proxy failed"; exit 1; }

# 3a. Fault-injected GET with -j 4 --pipeline 4 --retries 5 (3 forced drops mid-transfer!)
"$BB" fetch get -j 4 --pipeline 4 --retries 5 -B 256K --plain -q \
	"127.0.0.1:$FAULT_PORT" big.bin "$CLI/fault_get.bin"
DROP_GET="$(grep -c '^DROP ' "$FAULT_LOG" 2>/dev/null || echo 0)"
if [[ "$DROP_GET" -ge 3 && "$(sha_of "$CLI/fault_get.bin")" == "$BIG_SHA" ]]; then
	ok "Fault-injected GET survived $DROP_GET mid-stream TCP drops with exact SHA-256"
else
	fail "Fault-injected GET failed (drops=$DROP_GET)"
fi

# 3b. Fault-injected PUT with -j 4 --pipeline 4 --retries 5 (3 more forced drops mid-transfer!)
echo 3 > "$FAULT_BUDGET"
"$BB" fetch put -j 4 --pipeline 4 --retries 5 -B 256K --plain -q \
	"127.0.0.1:$FAULT_PORT" "$CLI/fault_get.bin" fault_put.bin
DROP_TOT="$(grep -c '^DROP ' "$FAULT_LOG" 2>/dev/null || echo 0)"
if [[ "$((DROP_TOT - DROP_GET))" -ge 3 && "$(sha_of "$SRV/fault_put.bin")" == "$BIG_SHA" ]]; then
	ok "Fault-injected PUT survived $((DROP_TOT - DROP_GET)) mid-stream TCP drops with exact SHA-256"
else
	fail "Fault-injected PUT failed (drops_tot=$DROP_TOT vs drops_get=$DROP_GET)"
fi

# ----------------------------------------------------------------------------
echo "=== 4. Sub-10ms Fast Crash-Resume (SIGINT -> WAL flush -> skip tree scan) ==="
CRASH_DB="$WORK/crash.db"
CRASH_OUT="$CLI/crash_tree"

# Start rate-limited GET so SIGINT reliably hits mid-Phase-2
"$BB" fetch get -r -j 2 -B 256K --bwlimit 384K --plain -q --state "$CRASH_DB" \
	"127.0.0.1:$FP" pipe_tree "$CRASH_OUT" &
CPID=$!
sleep 0.6
kill -INT "$CPID" 2>/dev/null || true
RC=0
wait "$CPID" || RC=$?

COMP_VAL="$(python3 -c "import sqlite3; c=sqlite3.connect('$CRASH_DB'); print(dict(c.execute('SELECT k,v FROM meta')).get('complete','?'))")"
if [[ "$RC" -eq 130 && "$COMP_VAL" == "0" ]]; then
	ok "SIGINT cleanly flushed WAL journal (exit=$RC, meta.complete=0)"
else
	fail "SIGINT crash state unexpected (exit=$RC, meta.complete=$COMP_VAL)"
fi

# Fast-resume: must skip tree scan completely and finish with exact tree digest!
FAST_LOG="$WORK/fast_resume.log"
"$BB" fetch get -r -j 4 --pipeline 16 -B 256K --plain -v -q --state "$CRASH_DB" \
	"127.0.0.1:$FP" pipe_tree "$CRASH_OUT" 2>"$FAST_LOG"
COMP_AFTER="$(python3 -c "import sqlite3; c=sqlite3.connect('$CRASH_DB'); print(dict(c.execute('SELECT k,v FROM meta')).get('complete','?'))")"
if grep -q "fast-resume: skipped tree scan" "$FAST_LOG" \
   && [[ "$COMP_AFTER" == "1" ]] \
   && [[ "$(tree_digest "$CRASH_OUT")" == "$PIPE_TREE_SHA" ]]; then
	ok "Fast crash-resume skipped tree scan, verified exact digest, marked complete=1"
else
	fail "Fast crash-resume failed (log: $(cat "$FAST_LOG"), complete=$COMP_AFTER)"
fi

# Add a new file on server and verify --rescan picks it up cleanly
echo "after-rescan-data" > "$SRV/pipe_tree/new_after_rescan.txt"
"$BB" fetch get -r -j 4 --pipeline 16 --rescan --plain -q --state "$CRASH_DB" \
	"127.0.0.1:$FP" pipe_tree "$CRASH_OUT"
if [[ -f "$CRASH_OUT/new_after_rescan.txt" ]] \
   && [[ "$(sha_of "$CRASH_OUT/new_after_rescan.txt")" == "$(sha_of "$SRV/pipe_tree/new_after_rescan.txt")" ]]; then
	ok "--rescan cleanly discovers newly added files"
else
	fail "--rescan did not pick up new file"
fi

# ----------------------------------------------------------------------------
echo "=== 5. High-Concurrency Pipelining Stress (--pipeline 32 -j 8) ==="
STRESS_SHA="$(tree_digest "$SRV/pipe_tree")"
"$BB" fetch get -r -j 8 --pipeline 32 -B 256K --plain -q \
	"127.0.0.1:$FP" pipe_tree "$CLI/pipe_get"
[[ "$(tree_digest "$CLI/pipe_get")" == "$STRESS_SHA" ]] \
	&& ok "Pipelined GET (--pipeline 32 -j 8, 600+ files + 2 MiB) exact digest" \
	|| fail "Pipelined GET stress digest mismatch"

"$BB" fetch put -r -j 8 --pipeline 32 -B 256K --plain -q \
	"127.0.0.1:$FP" "$CLI/pipe_get" pipe_put
[[ "$(tree_digest "$SRV/pipe_put")" == "$STRESS_SHA" ]] \
	&& ok "Pipelined PUT (--pipeline 32 -j 8, 600+ files + 2 MiB) exact digest" \
	|| fail "Pipelined PUT stress digest mismatch"

# Zero-STAT-RTT incremental `put -r -R` re-upload (modifies 1 file out of 600+)
echo "delta-update-v2" > "$CLI/pipe_get/b00/f_0000.txt"
NEW_PUT_SHA="$(tree_digest "$CLI/pipe_get")"
"$BB" fetch put -r -R -j 8 --pipeline 32 -B 256K --plain -q --state "$WORK/put_res.db" \
	"127.0.0.1:$FP" "$CLI/pipe_get" pipe_put
[[ "$(tree_digest "$SRV/pipe_put")" == "$NEW_PUT_SHA" ]] \
	&& ok "Zero-STAT-RTT incremental PUT -r -R synced delta accurately" \
	|| fail "Zero-STAT-RTT incremental PUT -r -R mismatch"

# ----------------------------------------------------------------------------
echo "=== 6. REAL Stock OpenSSH sshd (/usr/sbin/sshd + /usr/bin/ssh) ==="
if [[ -x /usr/sbin/sshd ]] && command -v /usr/bin/ssh >/dev/null 2>&1 && command -v ssh-keygen >/dev/null 2>&1; then
	REAL_HOSTKEY="$WORK/openssh_host_ed25519"
	ssh-keygen -q -t ed25519 -f "$REAL_HOSTKEY" -N '' >/dev/null 2>&1
	chmod 600 "$REAL_HOSTKEY"
	OSP="$(pick_port)"
	cat > "$WORK/sshd_config" <<CFG
Port $OSP
ListenAddress 127.0.0.1
HostKey $REAL_HOSTKEY
AuthorizedKeysFile $WORK/authorized_keys
PidFile $WORK/sshd.pid
StrictModes no
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxStartups 32:30:64
Subsystem sftp internal-sftp
CFG
	/usr/sbin/sshd -D -e -f "$WORK/sshd_config" >"$WORK/openssh_sshd.log" 2>&1 &
	OSP_PID=$!
	PIDS+=("$OSP_PID")
	if wait_port "$OSP"; then
		REAL_SSH="/usr/bin/ssh -T -x -a -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ControlMaster=no -o ControlPath=none -o BatchMode=yes"
		CUR_USER="$(id -un)"
		# Real OpenSSH sshd + stock Python 3 micro-server (8 parallel SSH flows + -z!)
		"$BB" fetch get -j 8 --pipeline 16 -z -B 256K -q \
			-e "$REAL_SSH" --ssh-port "$OSP" --ssh-key "$WORK/ident" \
			--ssh-remote python3 \
			"${CUR_USER}@127.0.0.1:$SRV/big.bin" "$CLI/openssh_py_get.bin"
		[[ "$(sha_of "$CLI/openssh_py_get.bin")" == "$BIG_SHA" ]] \
			&& ok "REAL OpenSSH sshd + Python 3 GET 4 MiB (-j 8 --pipeline 16 -z)" \
			|| fail "REAL OpenSSH Python 3 GET mismatch"

		# Real OpenSSH sshd + Python 3 zlib fallback (-z)
		"$BB" fetch put -j 8 --pipeline 16 -z -B 256K -q \
			-e "$REAL_SSH" --ssh-port "$OSP" --ssh-key "$WORK/ident" \
			--ssh-remote python3-zlib \
			"$CLI/openssh_py_get.bin" "${CUR_USER}@127.0.0.1:$SRV/openssh_py_put.bin"
		[[ "$(sha_of "$SRV/openssh_py_put.bin")" == "$BIG_SHA" ]] \
			&& ok "REAL OpenSSH sshd + Python 3 zlib PUT 4 MiB (-j 8 --pipeline 16 -z)" \
			|| fail "REAL OpenSSH Python 3 zlib PUT mismatch"

		# Real OpenSSH sshd + native `busybox fetch --serve-v2` (-j 8 --pipeline 16 -r)
		"$BB" fetch get -r -j 8 --pipeline 16 -z -q \
			-e "$REAL_SSH" --ssh-port "$OSP" --ssh-key "$WORK/ident" \
			--ssh-remote "$BB fetch --serve-v2" \
			"${CUR_USER}@127.0.0.1:$SRV/ssh_tree" "$CLI/openssh_native_tree"
		[[ "$(tree_digest "$CLI/openssh_native_tree")" == "$SSH_TREE_SHA" ]] \
			&& ok "REAL OpenSSH sshd + native --serve-v2 recursive GET (-j 8 -z)" \
			|| fail "REAL OpenSSH native recursive GET mismatch"
	else
		echo "  SKIP: user-mode /usr/sbin/sshd did not start ($(tail -n 2 "$WORK/openssh_sshd.log" 2>/dev/null || true))"
	fi
else
	echo "  SKIP: /usr/sbin/sshd not available on host"
fi

echo ""
echo "fetch-ssh-reliable: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
