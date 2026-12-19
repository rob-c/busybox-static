#!/bin/bash
# End-to-end test suite for parallel v2 `fetch`:
#   - TLS-PSK ephemeral-key `fetch serve` + printed invite command
#   - Multi-stream block-striped `get` & `put` (-j, -B)
#   - Recursive directory sync (-r) with spaces, empty dirs, empty files, modes
#   - Block-level --resume (sidecar .fetch.state, sidecar-less HASH, PUT resume)
#   - Per-block zstd compression (-z) & adaptive bypass on random data
#   - Aggregate --bwlimit pacing across multiple streams
#   - Plain TCP mode (--plain)
#   - Security: wrong PSK, --root path traversal, symlink escape, --read-only
#   - NAT traversal: multi-stream --via through `catch --relay` & --nat NAT-PMP
set -uo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
command -v python3 >/dev/null 2>&1 || { echo "fetch-parallel: SKIP (no python3)" >&2; exit 0; }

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

digest() { "$BB" sha256sum "$1" | cut -d' ' -f1; }
modeof() { "$BB" stat -c %a "$1"; }
reap()   { kill "$1" >/dev/null 2>&1 || true; wait "$1" 2>/dev/null || true; }

echo "=== 1. Help and option validation ==="
"$BB" fetch --help 2>&1 | grep -q -- '--zstd' && ok || fail "fetch --help missing --zstd"
"$BB" fetch --help 2>&1 | grep -q -- '--bwlimit' && ok || fail "fetch --help missing --bwlimit"
"$BB" fetch --help 2>&1 | grep -q -- '--via' && ok || fail "fetch --help missing --via"

if "$BB" fetch serve -p 0 -b 127.0.0.1 </dev/null 2>/dev/null; then
	fail "fetch serve without auth or --plain should fail"
else
	ok
fi
if "$BB" fetch serve --via 127.0.0.1:8443 --nat -k x 2>/dev/null; then
	fail "fetch serve --via --nat should fail"
else
	ok
fi
if "$BB" fetch get 127.0.0.1:8444 a b 2>/dev/null; then
	fail "fetch get without auth or --plain should fail"
else
	ok
fi

echo "=== 2. Striped parallel GET & PUT over TLS-PSK ==="
mkdir -p srvroot cliroot
printf 'top-secret-outside\n' > outside.txt
ln -s "$TMP/outside.txt" srvroot/escape_link

# 6 MiB random file (24 x 256 KiB blocks)
head -c 6291456 /dev/urandom > srvroot/big.bin
chmod 640 srvroot/big.bin

rm -f srv.err
"$BB" fetch serve -G -p 0 -b 127.0.0.1 --root srvroot </dev/null 2> srv.err &
sp=$!; PIDS+=("$sp")

key=""
ep=""
for _ in $(seq 1 60); do
	line="$(grep -m1 'FETCH_KEY=' srv.err 2>/dev/null || true)"
	if [[ -n "$line" ]]; then
		key="$(echo "$line" | sed -n 's/.*FETCH_KEY=\([^ ]*\).*/\1/p')"
		ep="$(echo "$line" | sed -n 's/.*busybox fetch get \([^ ]*\) REMOTE.*/\1/p')"
		break
	fi
	sleep 0.05
done
[[ -n "$key" && -n "$ep" ]] && ok || fail "fetch serve -G did not print invite (got: $(cat srv.err))"

if [[ -n "$key" && -n "$ep" ]]; then
	FETCH_KEY="$key" "$BB" fetch get -j 8 -B 256K --progress "$ep" big.bin cliroot/big.bin 2> get1.err \
		&& [[ "$(digest cliroot/big.bin)" == "$(digest srvroot/big.bin)" ]] \
		&& [[ "$(modeof cliroot/big.bin)" == "640" ]] \
		&& grep -q '8 streams' get1.err \
		&& ok || fail "parallel GET 6MiB failed (err: $(cat get1.err))"

	[[ ! -e cliroot/big.bin.fetch.part && ! -e cliroot/big.bin.fetch.state ]] && ok \
		|| fail "leftover .fetch.part or .fetch.state after GET"

	FETCH_KEY="$key" "$BB" fetch put -j 8 -B 256K --progress "$ep" cliroot/big.bin uploaded/sub/big.up 2> put1.err \
		&& [[ "$(digest srvroot/uploaded/sub/big.up)" == "$(digest srvroot/big.bin)" ]] \
		&& [[ "$(modeof srvroot/uploaded/sub/big.up)" == "640" ]] \
		&& ok || fail "parallel PUT 6MiB failed (err: $(cat put1.err))"

	[[ ! -e srvroot/uploaded/sub/big.up.fetch.part ]] && ok \
		|| fail "leftover server .fetch.part after PUT"

	echo "=== 3. Recursive directory dataset sync (-r) ==="
	mkdir -p srvroot/ds/sub1/deep srvroot/ds/empty_dir
	: > srvroot/ds/zero.bin
	printf '#!/bin/sh\necho hi\n' > srvroot/ds/run.sh
	chmod 755 srvroot/ds/run.sh
	printf 'hello space world\n' > "srvroot/ds/sub1/my file with spaces.txt"
	for i in 1 2 3 4 5 6; do
		head -c 200000 /dev/urandom > "srvroot/ds/sub1/deep/f${i}.bin"
	done
	head -c 1048576 /dev/urandom > srvroot/ds/striped.bin

	FETCH_KEY="$key" "$BB" fetch get -r -j 6 -B 64K -q "$ep" ds cliroot/ds_get 2> rget.err \
		&& [[ -d cliroot/ds_get/empty_dir ]] \
		&& [[ -f cliroot/ds_get/zero.bin && ! -s cliroot/ds_get/zero.bin ]] \
		&& [[ "$(modeof cliroot/ds_get/run.sh)" == "755" ]] \
		&& [[ "$(cat "cliroot/ds_get/sub1/my file with spaces.txt")" == "hello space world" ]] \
		&& [[ "$(digest cliroot/ds_get/striped.bin)" == "$(digest srvroot/ds/striped.bin)" ]] \
		&& [[ "$(digest cliroot/ds_get/sub1/deep/f6.bin)" == "$(digest srvroot/ds/sub1/deep/f6.bin)" ]] \
		&& ok || fail "recursive GET failed (err: $(cat rget.err))"

	FETCH_KEY="$key" "$BB" fetch put -r -j 6 -B 64K -q "$ep" cliroot/ds_get ds_up 2> rput.err \
		&& [[ -d srvroot/ds_up/empty_dir ]] \
		&& [[ -f srvroot/ds_up/zero.bin && ! -s srvroot/ds_up/zero.bin ]] \
		&& [[ "$(modeof srvroot/ds_up/run.sh)" == "755" ]] \
		&& [[ "$(cat "srvroot/ds_up/sub1/my file with spaces.txt")" == "hello space world" ]] \
		&& [[ "$(digest srvroot/ds_up/striped.bin)" == "$(digest srvroot/ds/striped.bin)" ]] \
		&& [[ "$(digest srvroot/ds_up/sub1/deep/f6.bin)" == "$(digest srvroot/ds/sub1/deep/f6.bin)" ]] \
		&& ok || fail "recursive PUT failed (err: $(cat rput.err))"

	echo "=== 4. Block-level --resume (state bitmap, sidecar-less HASH, PUT) ==="
	head -c 2097152 /dev/urandom > srvroot/res.bin
	# 4a. Sidecar .fetch.state resume (first 4 of 8 blocks already done)
	python3 - srvroot/res.bin cliroot/res1.bin <<'PY'
import os, struct, sys
src, dst = sys.argv[1], sys.argv[2]
st = os.stat(src)
data = open(src, "rb").read()
bs = 262144
with open(dst + ".fetch.part", "wb") as f:
    f.write(data[:bs*4] + b"\x00" * (len(data) - bs*4))
hdr = struct.pack("<4sIQqII", b"FST1", bs, len(data), int(st.st_mtime), 8, 0)
with open(dst + ".fetch.state", "wb") as f:
    f.write(hdr + bytes([0x0f]))  # bits 0..3 set
PY
	FETCH_KEY="$key" "$BB" fetch get --resume -j 4 -B 256K --progress "$ep" res.bin cliroot/res1.bin 2> res1.err \
		&& [[ "$(digest cliroot/res1.bin)" == "$(digest srvroot/res.bin)" ]] \
		&& grep -q 'resumed 1.00 MiB' res1.err \
		&& ok || fail "sidecar bitmap GET --resume failed (err: $(cat res1.err))"

	# 4b. Sidecar-less HASH resume (first 4 blocks in .fetch.part, NO .fetch.state)
	python3 - srvroot/res.bin cliroot/res2.bin <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, "rb").read()
bs = 262144
with open(dst + ".fetch.part", "wb") as f:
    f.write(data[:bs*4] + b"\x00" * (len(data) - bs*4))
PY
	FETCH_KEY="$key" "$BB" fetch get --resume -j 4 -B 256K --progress "$ep" res.bin cliroot/res2.bin 2> res2.err \
		&& [[ "$(digest cliroot/res2.bin)" == "$(digest srvroot/res.bin)" ]] \
		&& grep -q 'resumed 1.00 MiB' res2.err \
		&& ok || fail "sidecar-less HASH GET --resume failed (err: $(cat res2.err))"

	# 4c. Already-complete file skip
	FETCH_KEY="$key" "$BB" fetch get --resume -j 4 -B 256K --progress "$ep" res.bin cliroot/res2.bin 2> res3.err \
		&& grep -q 'resumed 2.00 MiB' res3.err \
		&& ok || fail "already-complete GET --resume skip failed (err: $(cat res3.err))"

	# 4d. PUT --resume against pre-existing server .fetch.part
	python3 - cliroot/res2.bin srvroot/up_res.bin <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, "rb").read()
bs = 262144
with open(dst + ".fetch.part", "wb") as f:
    f.write(data[:bs*4] + b"\x00" * (len(data) - bs*4))
PY
	FETCH_KEY="$key" "$BB" fetch put --resume -j 4 -B 256K --progress "$ep" cliroot/res2.bin up_res.bin 2> res4.err \
		&& [[ "$(digest srvroot/up_res.bin)" == "$(digest cliroot/res2.bin)" ]] \
		&& grep -q 'resumed 1.00 MiB' res4.err \
		&& ok || fail "PUT --resume failed (err: $(cat res4.err))"

	echo "=== 5. zstd compression (-z) & adaptive bypass ==="
	python3 -c 'open("srvroot/comp.txt","wb").write((b"The quick brown fox jumps over the lazy dog.\n" * 90000))'
	FETCH_KEY="$key" "$BB" fetch get -z -j 4 -B 256K --progress "$ep" comp.txt cliroot/comp.txt 2> zget.err \
		&& [[ "$(digest cliroot/comp.txt)" == "$(digest srvroot/comp.txt)" ]] \
		&& grep -q 'zstd ' zget.err \
		&& ok || fail "zstd GET failed (err: $(cat zget.err))"

	FETCH_KEY="$key" "$BB" fetch put -z -j 4 -B 256K --progress "$ep" cliroot/comp.txt comp.up 2> zput.err \
		&& [[ "$(digest srvroot/comp.up)" == "$(digest srvroot/comp.txt)" ]] \
		&& grep -q 'zstd ' zput.err \
		&& ok || fail "zstd PUT failed (err: $(cat zput.err))"

	# Random incompressible data with -z (adaptive bypass)
	head -c 1048576 /dev/urandom > srvroot/rand1m.bin
	FETCH_KEY="$key" "$BB" fetch get -z -j 4 -B 256K --progress "$ep" rand1m.bin cliroot/rand1m.bin 2> zrand.err \
		&& [[ "$(digest cliroot/rand1m.bin)" == "$(digest srvroot/rand1m.bin)" ]] \
		&& ! grep -q 'zstd ' zrand.err \
		&& ok || fail "zstd adaptive bypass failed (err: $(cat zrand.err))"

	echo "=== 6. Bandwidth limiting (--bwlimit) ==="
	t_bw="$(python3 - "$BB" "$key" "$ep" <<'PY'
import os, subprocess, sys, time
B, key, ep = sys.argv[1], sys.argv[2], sys.argv[3]
env = dict(os.environ, FETCH_KEY=key)
t0 = time.monotonic()
r = subprocess.run([B, "fetch", "get", "--bwlimit", "512K", "-j", "4", "-B", "128K", "-q", ep, "rand1m.bin", "cliroot/bw.bin"],
                   env=env, stderr=subprocess.PIPE, text=True)
dt = time.monotonic() - t0
print(f"{r.returncode} {dt:.2f}")
PY
)"
	bw_rc="${t_bw%% *}"
	bw_dt="${t_bw#* }"
	python3 -c "import sys; sys.exit(0 if int(sys.argv[1]) == 0 and float(sys.argv[2]) >= 1.2 else 1)" "$bw_rc" "$bw_dt" \
		&& [[ "$(digest cliroot/bw.bin)" == "$(digest srvroot/rand1m.bin)" ]] \
		&& ok || fail "--bwlimit 512K on 1 MiB took ${bw_dt}s (rc=$bw_rc)"

	echo "=== 7. Security: wrong PSK, path traversal, symlink escape ==="
	if FETCH_KEY="wrong-secret-key" "$BB" fetch get -w 2 -q "$ep" big.bin cliroot/nope.bin 2>/dev/null; then
		fail "wrong PSK unexpectedly succeeded"
	else
		[[ ! -e cliroot/nope.bin ]] && ok || fail "wrong PSK left file behind"
	fi
	if FETCH_KEY="$key" "$BB" fetch get -q "$ep" ../outside.txt cliroot/esc1.txt 2>/dev/null; then
		fail "path traversal ../outside.txt unexpectedly succeeded"
	else
		ok
	fi
	if FETCH_KEY="$key" "$BB" fetch get -q "$ep" escape_link cliroot/esc2.txt 2>/dev/null; then
		fail "symlink escape outside --root unexpectedly succeeded"
	else
		ok
	fi
fi
reap "$sp"

echo "=== 8. Plain TCP mode & --read-only enforcement ==="
rm -f ro.err
"$BB" fetch serve --plain --read-only -p 0 -b 127.0.0.1 --root srvroot </dev/null 2> ro.err &
rop=$!; PIDS+=("$rop")
roep=""
for _ in $(seq 1 50); do
	roep="$(sed -n 's/.*busybox fetch get --plain \([^ ]*\) REMOTE.*/\1/p' ro.err 2>/dev/null | head -n1)"
	[[ -n "$roep" ]] && break
	sleep 0.05
done
if [[ -n "$roep" ]]; then
	"$BB" fetch get --plain -j 4 -B 256K -q "$roep" rand1m.bin cliroot/plain.bin 2> pl.err \
		&& [[ "$(digest cliroot/plain.bin)" == "$(digest srvroot/rand1m.bin)" ]] \
		&& ok || fail "--plain parallel GET failed (err: $(cat pl.err))"

	if "$BB" fetch put --plain -j 2 -q "$roep" cliroot/plain.bin ro_denied.bin 2>/dev/null; then
		fail "--read-only server allowed PUT"
	else
		ok
	fi
else
	fail "fetch serve --plain --read-only did not print invite (got: $(cat ro.err))"
fi
reap "$rop"

echo "=== 9. NAT traversal: multi-stream --via relay & --nat NAT-PMP ==="
rm -f relay.err fs_via.err
"$BB" catch --relay -b 127.0.0.1 -p 0 2> relay.err &
rp=$!; PIDS+=("$rp")
rport=""
for _ in $(seq 1 50); do
	rport="$(sed -n 's/.*relay listening on 127\.0\.0\.1:\([0-9]*\).*/\1/p' relay.err 2>/dev/null | head -n1)"
	[[ -n "$rport" ]] && break
	sleep 0.05
done
if [[ -n "$rport" ]]; then
	"$BB" fetch serve -G --via "127.0.0.1:$rport" -j 4 --root srvroot </dev/null 2> fs_via.err &
	fvp=$!; PIDS+=("$fvp")
	vkey=""
	for _ in $(seq 1 50); do
		vkey="$(sed -n 's/.*FETCH_KEY=\([^ ]*\).*/\1/p' fs_via.err 2>/dev/null | head -n1)"
		[[ -n "$vkey" ]] && break
		sleep 0.05
	done
	sleep 0.3
	if [[ -n "$vkey" ]]; then
		FETCH_KEY="$vkey" "$BB" fetch get --via "127.0.0.1:$rport" -j 4 -B 256K -q res.bin cliroot/via_res.bin 2> vget.err \
			&& [[ "$(digest cliroot/via_res.bin)" == "$(digest srvroot/res.bin)" ]] \
			&& ok || fail "multi-stream --via GET through catch --relay failed (err: $(cat vget.err))"
	else
		fail "fetch serve --via did not print FETCH_KEY (got: $(cat fs_via.err))"
	fi
	reap "$fvp"
else
	fail "catch --relay did not start (got: $(cat relay.err))"
fi
reap "$rp"

# Mock NAT-PMP test for fetch serve --nat
nat_rc="$(timeout 20 python3 - "$BB" <<'PY'
import os, re, signal, socket, struct, subprocess, sys, threading, time
B = sys.argv[1]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0))
gp = s.getsockname()[1]
events = []
stop = threading.Event()
def serve():
    s.settimeout(0.2)
    while not stop.is_set():
        try: data, addr = s.recvfrom(512)
        except socket.timeout: continue
        except Exception: break
        if len(data) == 2 and data[0] == 0 and data[1] == 0:
            events.append("EXT")
            s.sendto(struct.pack("!BBHI4B", 0, 128, 0, 1, 203, 0, 113, 99), addr)
        elif len(data) == 12 and data[0] == 0 and data[1] == 2:
            ip, ep, life = struct.unpack("!HHI", data[4:12])
            if life == 0:
                events.append("DEL")
                s.sendto(struct.pack("!BBHIHHI", 0, 130, 0, 2, ip, 0, 0), addr)
            else:
                events.append("ADD")
                s.sendto(struct.pack("!BBHIHHI", 0, 130, 0, 1, ip, ip + 1, life), addr)
t = threading.Thread(target=serve, daemon=True); t.start()
env = dict(os.environ, NATPMP_GATEWAY=f"127.0.0.1:{gp}")
env.pop("UPNP_IGD_URL", None)
p = subprocess.Popen([B, "fetch", "serve", "-G", "--nat", "-p", "0", "-b", "127.0.0.1", "--root", "srvroot"],
                     env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
err = b""
dl = time.time() + 5
while time.time() < dl:
    c = os.read(p.stderr.fileno(), 4096)
    if not c: break
    err += c
    if re.search(rb"busybox fetch get [^\n]+\n", err): break
p.send_signal(signal.SIGTERM)
try: p.wait(timeout=3)
except Exception: p.kill()
time.sleep(0.2)
stop.set(); t.join(timeout=1); s.close()
txt = err.decode("utf-8", "replace")
print("NAT_OK" if ("203.0.113.99:" in txt and "ADD" in events and "DEL" in events) else f"NAT_FAIL events={events} txt={txt!r}")
PY
)" || nat_rc="TIMEOUT"
[[ "$nat_rc" == *NAT_OK* ]] && ok || fail "fetch serve --nat NAT-PMP map + SIGTERM delete ($nat_rc)"

echo
echo "fetch-parallel: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]
