#!/usr/bin/env bash
# fetch through a STOCK OpenSSH sshd: parallel transfers, backup fidelity,
# and (with --bench) speed against stock rsync / scp over the same server.
#
#   tests/fetch-openssh-parallel.sh [BUSYBOX] [--bench] [--assert-faster] [--linux [--rtt MS]]
#
#   (default)        correctness: a real unprivileged `sshd` on 127.0.0.1,
#                    every client x remote-backend pairing, proof that -j N
#                    opens N concurrent SSH sessions and beats one stream,
#                    backup fidelity (content, modes, mtimes, empty files and
#                    dirs, odd names) both directions, incremental re-sync.
#   --bench          also time backup-shaped workloads against rsync -a and
#                    scp -O over the same sshd and print a table
#                    (FETCH_BENCH_MB, default 1024; FETCH_BENCH_FILES, 20000).
#   --assert-faster  with --bench: fail unless fetch's full backup of the big
#                    file is >= FETCH_MIN_SPEEDUP (default 2) x rsync.
#   --linux          run all of the above inside a Linux container holding
#                    stock OpenSSH + rsync 3.x (tests/openssh-ref/Containerfile,
#                    built on first use); BUSYBOX must then be a Linux binary
#                    (default dist/linux-arm64/bin/busybox).
#   --rtt MS         with --linux: add MS of round-trip delay on loopback
#                    (tc netem, half each way) so the bench sees a WAN path:
#                    a single SSH session is capped near window/RTT there,
#                    which is the case parallel streams exist for.
#
# Why: fetch's user@host:/path mode runs N independent ssh sessions, each
# executing `busybox fetch --serve-v2` (or an inline python3 server when the
# remote has no busybox), and stripes blocks across them. A single OpenSSH
# session tops out at one cipher stream and one sshd process; rsync and scp
# are always one session. The existing fetch-ssh-reliable.sh drives busybox's
# own sshd; this one only ever talks to the real OpenSSH daemon.
#
# Known gaps are reported as GAP lines and do not fail the test: fetch does
# not copy symlinks, keep directory mtimes, or delete files that vanished
# from the source (rsync -a / --delete do).
set -uo pipefail

BB=""; BENCH=0; ASSERT=0; LINUX=0; RTT=0
while [[ $# -gt 0 ]]; do
	case "$1" in
	--bench) BENCH=1 ;;
	--assert-faster) ASSERT=1 ;;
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
	[[ $ASSERT -eq 1 ]] && fwd+=(--assert-faster)
	[[ $RTT -gt 0 ]] && fwd+=(--rtt "$RTT")
	exec docker run --rm --network none --cap-add NET_ADMIN \
		-e FETCH_BENCH_MB="${FETCH_BENCH_MB:-}" -e FETCH_BENCH_FILES="${FETCH_BENCH_FILES:-}" \
		-e FETCH_MIN_SPEEDUP="${FETCH_MIN_SPEEDUP:-}" \
		-v "$ROOT/tests:/t:ro" -v "$BB:/bb/busybox:ro" \
		"$IMG" bash /t/fetch-openssh-parallel.sh /bb/busybox ${fwd[@]+"${fwd[@]}"}
fi

BB="${BB:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

SSHD="$(command -v sshd 2>/dev/null || true)"
[[ -z "$SSHD" && -x /usr/sbin/sshd ]] && SSHD=/usr/sbin/sshd
for need in "$SSHD" ssh ssh-keygen python3; do
	if [[ -z "$need" ]] || ! command -v "$need" >/dev/null 2>&1; then
		echo "fetch-openssh-parallel: SKIP (needs OpenSSH sshd, ssh, ssh-keygen, python3)"
		exit 0
	fi
done

WORK="$(mktemp -d)"
SSHD_PID=""
cleanup() {
	[[ -n "$SSHD_PID" ]] && kill "$SSHD_PID" 2>/dev/null
	rm -rf "$WORK"
}
trap cleanup EXIT
# busybox ssh may record host keys: keep it away from the real ~/.ssh
export HOME="$WORK/home"
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1" >&2; }

now() { python3 -c 'import time; print("%.6f" % time.time())'; }
secs() { python3 -c "print('%.3f' % ($2 - $1))"; }
sha() { python3 -I -c 'import hashlib,sys; h=hashlib.sha256()
with open(sys.argv[1],"rb") as f:
    for b in iter(lambda: f.read(1<<20), b""): h.update(b)
print(h.hexdigest())' "$1"; }
mkrand() { python3 -I -c 'import os,sys
n=int(sys.argv[2]); f=open(sys.argv[1],"wb")
while n>0:
    k=min(n,1<<24); f.write(os.urandom(k)); n-=k' "$1" "$2"; }

# tree_cmp SRC DST [ignore-deleted]: regular files must match in content,
# permission bits and whole-second mtime; dirs must exist. Prints GAP:<kind>
# lines for what fetch is known not to carry, MISMATCH lines for the rest.
tree_cmp() {
	python3 -I - "$@" <<'PY'
import hashlib, os, stat, sys
src, dst = sys.argv[1], sys.argv[2]
def walk(top):
    out = {}
    for dp, dns, fns in os.walk(top):
        for n in dns + fns:
            p = os.path.join(dp, n)
            out[os.path.relpath(p, top)] = os.lstat(p)
    return out
def digest(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()
a, b = walk(src), walk(dst)
bad = 0
for rel, st in sorted(a.items()):
    if stat.S_ISLNK(st.st_mode):
        if rel not in b:
            print("GAP:symlink %s" % rel)
        continue
    if rel not in b:
        print("MISMATCH missing %s" % rel); bad += 1; continue
    t = b[rel]
    if stat.S_ISDIR(st.st_mode):
        if not stat.S_ISDIR(t.st_mode):
            print("MISMATCH not a dir %s" % rel); bad += 1
        elif int(st.st_mtime) != int(t.st_mtime):
            print("GAP:dir-mtime %s" % rel)
        continue
    if not stat.S_ISREG(t.st_mode):
        print("MISMATCH not a file %s" % rel); bad += 1; continue
    if st.st_size != t.st_size or digest(os.path.join(src, rel)) != digest(os.path.join(dst, rel)):
        print("MISMATCH content %s" % rel); bad += 1
    if (st.st_mode & 0o7777) != (t.st_mode & 0o7777):
        print("MISMATCH mode %s %o != %o" % (rel, st.st_mode & 0o7777, t.st_mode & 0o7777)); bad += 1
    if int(st.st_mtime) != int(t.st_mtime):
        print("MISMATCH mtime %s %d != %d" % (rel, st.st_mtime, t.st_mtime)); bad += 1
for rel in sorted(set(b) - set(a)):
    print("GAP:not-deleted %s" % rel)
sys.exit(1 if bad else 0)
PY
}
# check_tree LABEL SRC DST: PASS/FAIL on mismatches, GAP lines once per kind
check_tree() {
	local out rc kinds
	out="$(tree_cmp "$2" "$3")"; rc=$?
	if [[ $rc -eq 0 ]]; then ok "$1"; else fail "$1: $(grep MISMATCH <<<"$out" | head -3 | tr '\n' ';')"; fi
	grep -o '^GAP:[a-z-]*' <<<"$out" | sort -u >> "$WORK/gaps"
	return 0
}

if [[ $RTT -gt 0 ]]; then
	# half the RTT each way on loopback (needs root + NET_ADMIN: --linux)
	tc qdisc add dev lo root netem delay "$(python3 -c "print($RTT/2)")ms" \
		|| { echo "--rtt needs tc netem (use --linux)" >&2; exit 2; }
	echo "=== loopback RTT now ${RTT} ms (tc netem) ==="
fi

# ---- a real OpenSSH daemon, unprivileged, loopback only ---------------------
ssh-keygen -q -t ed25519 -f "$WORK/hostkey" -N '' </dev/null
ssh-keygen -q -t ed25519 -f "$WORK/ident" -N '' </dev/null
cp "$WORK/ident.pub" "$WORK/authorized_keys"; chmod 600 "$WORK/authorized_keys"
PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')"
cat > "$WORK/sshd_config" <<EOF
Port $PORT
ListenAddress 127.0.0.1
HostKey $WORK/hostkey
AuthorizedKeysFile $WORK/authorized_keys
PidFile $WORK/sshd.pid
StrictModes no
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
LogLevel VERBOSE
MaxStartups 128
MaxSessions 128
EOF
# UsePAM exists only where sshd was built with PAM (macOS yes, Alpine no)
"$SSHD" -T -f "$WORK/sshd_config" 2>/dev/null | grep -qi '^usepam ' && echo "UsePAM no" >> "$WORK/sshd_config"
"$SSHD" -D -f "$WORK/sshd_config" -E "$WORK/sshd.log" &
SSHD_PID=$!
for _ in $(seq 1 50); do
	python3 -c "import socket; socket.create_connection(('127.0.0.1',$PORT),0.2).close()" 2>/dev/null && break
	sleep 0.1
done
SSH_OPTS="-F /dev/null -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -i $WORK/ident -p $PORT"
OSSH="ssh $SSH_OPTS"
BSSH="$BB ssh -o StrictHostKeyChecking=no -i $WORK/ident -p $PORT"
if ! $OSSH 127.0.0.1 true; then
	echo "sshd did not come up:"; cat "$WORK/sshd.log"; exit 1
fi
echo "=== fetch-openssh-parallel: $("$SSHD" -V 2>&1 | head -1 || true) on 127.0.0.1:$PORT ==="
H=127.0.0.1
NATIVE="$BB fetch --serve-v2"
accepted() { grep -c 'Accepted publickey' "$WORK/sshd.log"; }

mkdir -p "$WORK/src" "$WORK/out"
mkrand "$WORK/src/f64.bin" $((64 << 20))
F64="$(sha "$WORK/src/f64.bin")"

# ---- 1. every client x backend, GET and PUT ----------------------------------
echo "=== 1. client x remote backend (64 MiB, -j 8) ==="
for client in openssh busybox; do
	[[ $client == openssh ]] && E="$OSSH" || E="$BSSH"
	for backend in native python3; do
		[[ $backend == native ]] && R="$NATIVE" || R=python3
		g="$WORK/out/g-$client-$backend.bin"
		"$BB" fetch get -j 8 -q -e "$E" --ssh-remote "$R" "$H:$WORK/src/f64.bin" "$g"
		[[ $? -eq 0 && "$(sha "$g")" == "$F64" ]] && ok "$client ssh -> $backend: GET" || fail "$client ssh -> $backend: GET"
		p="$WORK/out/p-$client-$backend.bin"
		"$BB" fetch put -j 8 -q -e "$E" --ssh-remote "$R" "$g" "$H:$p"
		[[ $? -eq 0 && "$(sha "$p")" == "$F64" ]] && ok "$client ssh -> $backend: PUT" || fail "$client ssh -> $backend: PUT"
	done
done
# no --ssh-remote: the remote probes for busybox on PATH, else python3
"$BB" fetch get -j 4 -q -e "$OSSH" "$H:$WORK/src/f64.bin" "$WORK/out/auto.bin"
[[ $? -eq 0 && "$(sha "$WORK/out/auto.bin")" == "$F64" ]] && ok "auto-detected remote backend: GET" || fail "auto-detected remote backend: GET"

# ---- 2. -j N really is N concurrent sshd sessions, and it pays ---------------
echo "=== 2. parallel sessions through sshd ==="
cat > "$WORK/serve.sh" <<EOF
#!/bin/sh
echo "S \$\$ \$(python3 -c 'import time; print(time.time_ns())')" >> "$WORK/sessions.log"
$NATIVE; rc=\$?
echo "E \$\$ \$(python3 -c 'import time; print(time.time_ns())')" >> "$WORK/sessions.log"
exit \$rc
EOF
chmod +x "$WORK/serve.sh"
for j in 1 8 16; do
	rm -f "$WORK/sessions.log" "$WORK/out/j.bin"
	a0="$(accepted)"
	"$BB" fetch get -j $j -q -e "$OSSH" --ssh-remote "$WORK/serve.sh" "$H:$WORK/src/f64.bin" "$WORK/out/j.bin"
	rc=$?
	sleep 0.3	# let the last "E" lines land
	got="$(python3 -I - "$WORK/sessions.log" <<'PY'
import sys
ev = []
for l in open(sys.argv[1]):
    k, _, t = l.split()
    ev.append((int(t), 1 if k == "S" else -1))
cur = mx = 0
for _, d in sorted(ev):
    cur += d; mx = max(mx, cur)
print(sum(1 for _, d in ev if d > 0), mx)
PY
)"
	n="${got% *}"; mx="${got#* }"; logins=$(( $(accepted) - a0 ))
	if [[ $rc -eq 0 && "$(sha "$WORK/out/j.bin")" == "$F64" && $n -eq $j && $mx -eq $j && $logins -eq $j ]]; then
		ok "-j $j: $logins sshd logins, $n sessions, $mx at once"
	else
		fail "-j $j: rc=$rc logins=$logins sessions=$n max_concurrent=$mx (want $j each)"
	fi
done
# throughput: 8 streams must beat one stream through the same sshd
mkrand "$WORK/src/f256.bin" $((256 << 20))
best() {	# best of 2 wall times for: fetch get -j $1
	local b=999 t s
	for _ in 1 2; do
		rm -f "$WORK/out/t.bin"; s="$(now)"
		"$BB" fetch get -j "$1" -q -e "$OSSH" --ssh-remote "$NATIVE" "$H:$WORK/src/f256.bin" "$WORK/out/t.bin" || return 1
		t="$(secs "$s" "$(now)")"; b="$(python3 -c "print(min($b,$t))")"
	done
	echo "$b"
}
t1="$(best 1)"; t8="$(best 8)"
sp="$(python3 -c "print('%.2f' % ($t1/$t8))")"
MINPAR="${FETCH_MIN_PAR_SPEEDUP:-1.5}"
if python3 -c "import sys; sys.exit(0 if $t1/$t8 >= $MINPAR else 1)"; then
	ok "256 MiB: -j 8 ${t8}s vs -j 1 ${t1}s (${sp}x >= ${MINPAR}x)"
else
	fail "256 MiB: -j 8 ${t8}s vs -j 1 ${t1}s (${sp}x < ${MINPAR}x)"
fi

# ---- 3. backup fidelity, both directions, both backends ----------------------
echo "=== 3. backup fidelity (tree) ==="
T="$WORK/src/tree"
python3 -I - "$T" <<'PY'
import os, sys
t = sys.argv[1]
for d in ("a/b/c", "sp ace/inner", "emptydir", "ünï cødé"):
    os.makedirs(os.path.join(t, d), exist_ok=True)
def w(rel, data, mode=0o644, mtime=None):
    p = os.path.join(t, rel)
    with open(p, "wb") as f:
        f.write(data)
    os.chmod(p, mode)
    if mtime:
        os.utime(p, (mtime, mtime))
w("zero", b"", 0o600)
w("one", b"x", 0o755, 1577934245)                 # 2020-01-02, executable
w("a/exact-block", os.urandom(4 << 20))            # exactly one 4 MiB block
w("a/b/block-plus-1", os.urandom((4 << 20) + 1))
w("a/b/c/big", os.urandom(24 << 20), 0o640, 1262304000)
w("sp ace/inner/name with  spaces.txt", b"spaces\n")
w("ünï cødé/fïlé ✓.txt", "unicode\n".encode())
w("-leading-dash", b"dash\n")
for i in range(300):
    w("a/many-%03d.txt" % i, ("line %d\n" % i).encode() * (i % 7 + 1), 0o644, 1600000000 + i)
os.symlink("one", os.path.join(t, "link-to-one"))
PY
for backend in native python3; do
	[[ $backend == native ]] && R="$NATIVE" || R=python3
	"$BB" fetch put -r -j 8 -q -e "$OSSH" --ssh-remote "$R" "$T" "$H:$WORK/out/bk-$backend"
	[[ $? -eq 0 ]] || fail "$backend: backup PUT -r exit"
	check_tree "$backend: backup PUT -r (content, modes, mtimes, empties, names)" "$T" "$WORK/out/bk-$backend"
	"$BB" fetch get -r -j 8 -q -e "$BSSH" --ssh-remote "$R" "$H:$WORK/out/bk-$backend" "$WORK/out/rs-$backend"
	[[ $? -eq 0 ]] || fail "$backend: restore GET -r exit"
	check_tree "$backend: restore GET -r (busybox ssh)" "$WORK/out/bk-$backend" "$WORK/out/rs-$backend"
done

# ---- 4. incremental backup with a state journal -----------------------------
echo "=== 4. incremental re-sync (--state, -R) ==="
DB="$WORK/state.db"
"$BB" fetch put -r -j 8 -q --state "$DB" -e "$OSSH" --ssh-remote "$NATIVE" "$T" "$H:$WORK/out/inc"
python3 -I - "$T" <<'PY'
import os, sys, time
t = sys.argv[1]
p = os.path.join(t, "a/b/c/big")
with open(p, "r+b") as f:             # one changed block in the middle
    f.seek(10 << 20); f.write(b"CHANGED" * 1000)
os.utime(p, (time.time() + 5, time.time() + 5))
with open(os.path.join(t, "a/many-007.txt"), "ab") as f:
    f.write(b"appended\n")
with open(os.path.join(t, "added-later.txt"), "wb") as f:
    f.write(b"new\n")
os.chmod(os.path.join(t, "zero"), 0o644)
os.utime(os.path.join(t, "zero"), (1700000000, 1700000000))
os.remove(os.path.join(t, "a/many-009.txt"))
PY
"$BB" fetch put -r -R -j 8 -q --state "$DB" -e "$OSSH" --ssh-remote "$NATIVE" "$T" "$H:$WORK/out/inc"
[[ $? -eq 0 ]] || fail "incremental PUT -R exit"
check_tree "incremental: changed block, append, new file, chmod-only, mtime-only" "$T" "$WORK/out/inc"

# ---- 5. --bench: backup speed against rsync and scp over the same sshd ------
if [[ $BENCH -eq 1 ]]; then
	MB="${FETCH_BENCH_MB:-1024}"; NF="${FETCH_BENCH_FILES:-20000}"
	echo "=== 5. bench: ${MB} MiB file + ${NF}-file tree, stock sshd, $(rsync --version 2>/dev/null | head -1 | sed 's/  */ /g') ==="
	BD="$WORK/bench"; mkdir -p "$BD/src"
	mkrand "$BD/src/big.bin" $((MB << 20))
	python3 -I - "$BD/src/tree" "$NF" <<'PY'
import os, sys
t, n = sys.argv[1], int(sys.argv[2])
for i in range(n):
    d = os.path.join(t, "d%03d" % (i % 200))
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "f%06d" % i), "wb") as f:
        f.write(os.urandom(512 + (i * 7919) % 15872))   # 0.5..16 KiB
PY
	TREE_MB="$(du -sm "$BD/src/tree" | awk '{print $1}')"
	GCM="-c aes128-gcm@openssh.com"
	RES="$WORK/bench.results"; : > "$RES"	# "KEY SECONDS" lines (bash 3.2 has no assoc arrays)
	run() {	# run KEY CMD...
		local k="$1" s; shift
		s="$(now)"; "$@" >/dev/null || { echo "  bench step $k failed" >&2; echo "$k nan" >> "$RES"; return; }
		echo "$k $(secs "$s" "$(now)")" >> "$RES"
	}
	fresh() { rm -rf "$BD/dst"; mkdir -p "$BD/dst"; }
	FO=(-j 8 -q -e "$OSSH $GCM" --ssh-remote "$NATIVE")
	FB=(-j 8 -q -e "$BSSH" --ssh-remote "$NATIVE")
	for tool in fetch-openssh fetch-busybox rsync rsync-gcm scp; do
		for what in big tree; do
			fresh
			case $tool in
			fetch-openssh) run "$tool/$what" "$BB" fetch put -r "${FO[@]}" "$BD/src/$( [[ $what == big ]] && echo big.bin || echo tree)" "$H:$BD/dst/x" ;;
			fetch-busybox) run "$tool/$what" "$BB" fetch put -r "${FB[@]}" "$BD/src/$( [[ $what == big ]] && echo big.bin || echo tree)" "$H:$BD/dst/x" ;;
			rsync)     run "$tool/$what" rsync -a -e "$OSSH" "$BD/src/$( [[ $what == big ]] && echo big.bin || echo tree/)" "$H:$BD/dst/x" ;;
			rsync-gcm) run "$tool/$what" rsync -a -e "$OSSH $GCM" "$BD/src/$( [[ $what == big ]] && echo big.bin || echo tree/)" "$H:$BD/dst/x" ;;
			scp)       run "$tool/$what" scp -O -q -r $(sed 's/-p /-P /' <<<"$SSH_OPTS") $GCM "$BD/src/$( [[ $what == big ]] && echo big.bin || echo tree)" "$H:$BD/dst/x" ;;
			esac
		done
	done
	# re-sync after touching 1% of the tree: fetch with its journal vs rsync's quick check
	fresh
	"$BB" fetch put -r "${FO[@]}" --state "$BD/st.db" "$BD/src/tree" "$H:$BD/dst/f" >/dev/null
	rsync -a -e "$OSSH $GCM" "$BD/src/tree/" "$H:$BD/dst/r" >/dev/null
	run fetch-openssh/nochange "$BB" fetch put -r -R "${FO[@]}" --state "$BD/st.db" "$BD/src/tree" "$H:$BD/dst/f"
	run rsync-gcm/nochange rsync -a -e "$OSSH $GCM" "$BD/src/tree/" "$H:$BD/dst/r"
	python3 -I -c 'import os,sys
t=sys.argv[1]
for i in range(0, int(sys.argv[2]), 100):
    p=os.path.join(t,"d%03d"%(i%200),"f%06d"%i)
    open(p,"ab").write(b"x")' "$BD/src/tree" "$NF"
	run fetch-openssh/1pct "$BB" fetch put -r -R "${FO[@]}" --state "$BD/st.db" "$BD/src/tree" "$H:$BD/dst/f"
	run rsync-gcm/1pct rsync -a -e "$OSSH $GCM" "$BD/src/tree/" "$H:$BD/dst/r"
	check_tree "bench: fetch re-synced tree matches" "$BD/src/tree" "$BD/dst/f"
	check_tree "bench: rsync re-synced tree matches" "$BD/src/tree" "$BD/dst/r"

	python3 -I - "$MB" "$TREE_MB" "$NF" "$RES" <<PY
import sys
mb, tmb, nf = float(sys.argv[1]), float(sys.argv[2]), int(sys.argv[3])
R = dict(l.split() for l in open(sys.argv[4]) if l.strip())
f = lambda k: float(R[k]) if R.get(k, "nan") != "nan" else float("nan")
print("  %-16s %16s %20s" % ("full backup", "%d MiB file" % mb, "%d files (%d MiB)" % (nf, tmb)))
for t in ("fetch-openssh", "fetch-busybox", "rsync", "rsync-gcm", "scp"):
    b, tr = f(t + "/big"), f(t + "/tree")
    print("  %-16s %8.2fs %5.0f MB/s %8.2fs %6.0f files/s" % (t, b, mb * 1.048576 / b, tr, nf / tr))
print("  re-sync tree     %8s %13s" % ("unchanged", "1% touched"))
for t in ("fetch-openssh", "rsync-gcm"):
    print("  %-16s %8.2fs %12.2fs" % (t, f(t + "/nochange"), f(t + "/1pct")))
fb = min(f("fetch-openssh/big"), f("fetch-busybox/big"))
print("  speedup, big file: %.1fx rsync, %.1fx rsync-gcm, %.1fx scp" % (f("rsync/big") / fb, f("rsync-gcm/big") / fb, f("scp/big") / fb))
ft = min(f("fetch-openssh/tree"), f("fetch-busybox/tree"))
print("  speedup, tree:     %.1fx rsync, %.1fx rsync-gcm, %.1fx scp" % (f("rsync/tree") / ft, f("rsync-gcm/tree") / ft, f("scp/tree") / ft))
open("$WORK/speedup", "w").write("%f" % (f("rsync/big") / fb))
PY
	if [[ $ASSERT -eq 1 ]]; then
		MIN="${FETCH_MIN_SPEEDUP:-2}"
		su="$(cat "$WORK/speedup")"
		python3 -c "import sys; sys.exit(0 if $su >= $MIN else 1)" \
			&& ok "fetch full backup ${su}x rsync (>= ${MIN}x)" \
			|| fail "fetch full backup only ${su}x rsync (< ${MIN}x)"
	fi
fi

GAPS=0
for k in $(sort -u "$WORK/gaps" 2>/dev/null); do
	GAPS=$((GAPS + 1))
	case "$k" in
	GAP:symlink) echo "  GAP:  symlinks are not copied (rsync -a keeps them)" ;;
	GAP:dir-mtime) echo "  GAP:  directory mtimes are not kept (rsync -a keeps them)" ;;
	GAP:not-deleted) echo "  GAP:  files deleted from the source stay in the backup (rsync --delete)" ;;
	*) echo "  GAP:  $k" ;;
	esac
done
echo ""
echo "fetch-openssh-parallel: $PASS passed, $FAIL failed, $GAPS known gaps"
[[ $FAIL -eq 0 ]]
