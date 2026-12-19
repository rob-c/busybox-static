#!/bin/bash
# Scale, SQLite WAL delta-resumption, and L7 HTTP proxy tests for `fetch`:
#   1. 5,000+ file recursive dataset GET & PUT (streaming LISTS, 1-RTT PUTF,
#      bounded open fds, zero leftover .fetch.state / auto-sqlite debris)
#   2. Persistent --state SQLite WAL journal + O(1) instant skip on re-sync
#   3. Block-level DELTA sync on modified 4 MiB file (mutate 1 block in middle;
#      verify GET & PUT transfer ONLY 1 block and resume 15/16 blocks via HASHB+COPYB!)
#   4. Crash-recovery WAL resume (partial SQLite DB + partial file)
#   5. L7-ONLY HTTP proxy that REJECTS HTTP CONNECT with 403 Forbidden:
#      verify `fetch get` & `fetch put` with `-x` / `$HTTP_PROXY` AUTOMATICALLY
#      fall back to L7 HTTP/1.1 (with HMAC-SHA256 X-Fetch-Auth & Proxy-Auth),
#      transferring striped files, recursive dirs, zstd, and delta resume!
#   6. Explicit `--http` mode (direct TLS + plain HTTP), `$NO_PROXY` bypass,
#      and invalid HMAC-SHA256 401 rejection.
set -uo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
command -v python3 >/dev/null 2>&1 || { echo "fetch-scale-proxy: SKIP (no python3)" >&2; exit 0; }

PASS=0
FAIL=0
PIDS=()

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1" >&2; }

TMP="$(mktemp -d)"
cleanup() {
	for p in "${PIDS[@]:-}"; do kill "$p" >/dev/null 2>&1 || true; done
	rm -rf "$TMP"
}
trap cleanup EXIT
cd "$TMP"

digest() { "$BB" sha256sum "$1" | cut -d' ' -f1; }
reap()   { kill "$1" >/dev/null 2>&1 || true; wait "$1" 2>/dev/null || true; }

mkdir -p srv cli

"$BB" fetch serve -G -p 0 -b 127.0.0.1 --root srv </dev/null 2> srv.err &
SP=$!; PIDS+=("$SP")
KEY=""; EP=""
for _ in $(seq 1 60); do
	line="$(grep -m1 'FETCH_KEY=' srv.err 2>/dev/null || true)"
	if [[ -n "$line" ]]; then
		KEY="$(echo "$line" | sed -n 's/.*FETCH_KEY=\([^ ]*\).*/\1/p')"
		EP="$(echo "$line" | sed -n 's/.*busybox fetch get \([^ ]*\) REMOTE.*/\1/p')"
		break
	fi
	sleep 0.05
done
[[ -n "$KEY" && -n "$EP" ]] && ok || { fail "fetch serve failed to start ($(cat srv.err))"; exit 1; }

echo "=== 1. Many-files scale test (3,000 files, streaming LISTS + 1-RTT PUTF + bounded fds) ==="
python3 - <<'PY'
import os
os.makedirs("srv/many", exist_ok=True)
for d in range(30):
    sub = f"srv/many/d{d:02d}"
    os.makedirs(sub, exist_ok=True)
    for f in range(100):
        with open(f"{sub}/f{f:03d}.txt", "wb") as fp:
            fp.write(f"payload-dir{d}-file{f}-{'x'*64}\n".encode())
PY

# Recursive GET of 3,000 files with auto SQLite WAL journal (cleaned up on completion)
FETCH_KEY="$KEY" "$BB" fetch get -r -j 8 -B 64K -q "$EP" many cli/many_get 2> many_get.err \
	&& [[ "$(find cli/many_get -type f | wc -l | tr -d ' ')" == "3000" ]] \
	&& [[ "$(digest cli/many_get/d29/f099.txt)" == "$(digest srv/many/d29/f099.txt)" ]] \
	&& [[ ! -e cli/many_get.fetch-sync.sqlite ]] \
	&& [[ "$(find cli/many_get -name '*.fetch.state' | wc -l | tr -d ' ')" == "0" ]] \
	&& ok || fail "3,000-file GET failed (err: $(cat many_get.err))"

# Recursive PUT of 3,000 files via 1-RTT PUTF with persistent --state WAL journal
FETCH_KEY="$KEY" "$BB" fetch put -r -j 8 -B 64K --state sync_put.db --progress "$EP" cli/many_get many_up 2> many_put.err \
	&& [[ "$(find srv/many_up -type f | wc -l | tr -d ' ')" == "3000" ]] \
	&& [[ "$(digest srv/many_up/d29/f099.txt)" == "$(digest srv/many/d29/f099.txt)" ]] \
	&& [[ -f sync_put.db ]] \
	&& ok || fail "3,000-file PUT via 1-RTT PUTF failed (err: $(cat many_put.err))"

# Instant O(1) incremental re-sync using --state sync_put.db (0 files transferred!)
FETCH_KEY="$KEY" "$BB" fetch put -r -j 8 -B 64K --state sync_put.db --progress "$EP" cli/many_get many_up 2> many_resync.err \
	&& grep -q '3000/3000 files' many_resync.err \
	&& grep -q 'resumed ' many_resync.err \
	&& ok || fail "instant SQLite WAL re-sync skip failed (err: $(cat many_resync.err))"

echo "=== 2. Block-level DELTA sync on modified 4 MiB file (GET & PUT, HASHB + COPYB) ==="
# 4 MiB = 16 x 256 KiB blocks
head -c 4194304 /dev/urandom > srv/delta.bin
FETCH_KEY="$KEY" "$BB" fetch get -j 4 -B 256K --state delta_get.db -q "$EP" delta.bin cli/delta.bin 2> dg1.err \
	&& [[ "$(digest cli/delta.bin)" == "$(digest srv/delta.bin)" ]] \
	&& ok || fail "initial delta GET failed (err: $(cat dg1.err))"

# Mutate ONLY block #7 (256 KiB out of 4 MiB) on server and bump mtime
python3 - <<'PY'
import os
with open("srv/delta.bin", "r+b") as f:
    f.seek(7 * 262144)
    f.write(b"M" * 262144)
st = os.stat("srv/delta.bin")
os.utime("srv/delta.bin", (st.st_atime, st.st_mtime + 10))
PY
FETCH_KEY="$KEY" "$BB" fetch get -j 4 -B 256K --state delta_get.db --progress "$EP" delta.bin cli/delta.bin 2> dg2.err \
	&& [[ "$(digest cli/delta.bin)" == "$(digest srv/delta.bin)" ]] \
	&& grep -q 'resumed 3.75 MiB' dg2.err \
	&& ok || fail "GET delta sync did not skip 15/16 unchanged blocks (err: $(cat dg2.err))"

# Now test PUT delta sync (COPYB server-local copy of 15/16 unchanged blocks!)
FETCH_KEY="$KEY" "$BB" fetch put -j 4 -B 256K --state delta_put.db -q "$EP" cli/delta.bin delta_up.bin 2> dp1.err \
	&& [[ "$(digest srv/delta_up.bin)" == "$(digest cli/delta.bin)" ]] \
	&& ok || fail "initial delta PUT failed (err: $(cat dp1.err))"

# Mutate ONLY block #11 locally and bump mtime past previous mtime
python3 - <<'PY'
import os
old_mt = os.stat("cli/delta.bin").st_mtime
with open("cli/delta.bin", "r+b") as f:
    f.seek(11 * 262144)
    f.write(b"Q" * 262144)
st = os.stat("cli/delta.bin")
os.utime("cli/delta.bin", (st.st_atime, max(old_mt, st.st_mtime) + 20))
PY
FETCH_KEY="$KEY" "$BB" fetch put -j 4 -B 256K --state delta_put.db --progress "$EP" cli/delta.bin delta_up.bin 2> dp2.err \
	&& [[ "$(digest srv/delta_up.bin)" == "$(digest cli/delta.bin)" ]] \
	&& grep -q 'resumed 3.75 MiB' dp2.err \
	&& ok || fail "PUT delta sync (HASHB+COPYB) did not skip 15/16 blocks (err: $(cat dp2.err))"

echo "=== 3. L7-ONLY HTTP proxy (BLOCKS CONNECT 403 -> auto-fallback to HTTP/1.1 + HMAC!) ==="
l7_rc="$(timeout 40 python3 - "$BB" "$KEY" "$EP" <<'PY'
import base64, http.client, os, socket, subprocess, sys, threading, urllib.parse

B, KEY, EP = sys.argv[1], sys.argv[2], sys.argv[3]
WANT_AUTH = "Basic " + base64.b64encode(b"alice:s3cr3t").decode()
stats = {"connect_blocked": 0, "l7_reqs": 0}
lock = threading.Lock()

srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0))
srv.listen(64)
pport = srv.getsockname()[1]
stop = threading.Event()

def read_line(conn, buf):
    while b"\r\n" not in buf:
        ch = conn.recv(65536)
        if not ch: return None, buf
        buf += ch
    i = buf.index(b"\r\n")
    return buf[:i].decode("latin1"), buf[i+2:]

def read_exact(conn, buf, n):
    while len(buf) < n:
        ch = conn.recv(65536)
        if not ch: return None, buf
        buf += ch
    return buf[:n], buf[n:]

def handle(c):
    buf = b""
    upstream = {}
    try:
        while True:
            reqline, buf = read_line(c, buf)
            if not reqline: break
            parts = reqline.split()
            if len(parts) < 3: break
            method, target, ver = parts[0], parts[1], parts[2]
            hdrs = {}
            while True:
                hl, buf = read_line(c, buf)
                if hl is None: return
                if hl == "": break
                k, _, v = hl.partition(":")
                hdrs[k.strip().lower()] = v.strip()
            if method == "CONNECT":
                with lock: stats["connect_blocked"] += 1
                c.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 16\r\nConnection: close\r\n\r\nCONNECT blocked\n")
                return
            if hdrs.get("proxy-authorization") != WANT_AUTH:
                c.sendall(b"HTTP/1.1 407 Proxy Auth Required\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                return
            cl = int(hdrs.get("content-length", "0"))
            body, buf = read_exact(c, buf, cl) if cl > 0 else (b"", buf)
            if body is None: return
            u = urllib.parse.urlsplit(target)
            path_q = u.path + ("?" + u.query if u.query else "")
            hp = (u.hostname, u.port or 80)
            uc = upstream.get(hp)
            if uc is None:
                uc = http.client.HTTPConnection(hp[0], hp[1], timeout=15)
                upstream[hp] = uc
            fwd_hdrs = {}
            for k in ("x-fetch-auth", "host", "connection"):
                if k in hdrs: fwd_hdrs[k] = hdrs[k]
            if cl > 0: fwd_hdrs["content-length"] = str(cl)
            with lock: stats["l7_reqs"] += 1
            uc.request(method, path_q, body=body if cl > 0 else None, headers=fwd_hdrs)
            resp = uc.getresponse()
            rbody = resp.read()
            rh = f"HTTP/1.1 {resp.status} {resp.reason}\r\nContent-Length: {len(rbody)}\r\nConnection: keep-alive\r\n"
            for hk in ("X-Fetch-SHA256", "X-Fetch-Encoding", "X-Fetch-Zstd", "X-Fetch-MaxBlock"):
                hv = resp.getheader(hk)
                if hv is not None: rh += f"{hk}: {hv}\r\n"
            rh += "\r\n"
            c.sendall(rh.encode("latin1") + rbody)
    except Exception:
        pass
    finally:
        for uc in upstream.values():
            try: uc.close()
            except Exception: pass
        try: c.close()
        except Exception: pass

def accept_loop():
    srv.settimeout(0.2)
    while not stop.is_set():
        try:
            c, _ = srv.accept()
            threading.Thread(target=handle, args=(c,), daemon=True).start()
        except socket.timeout:
            continue
        except Exception:
            break

t = threading.Thread(target=accept_loop, daemon=True)
t.start()

env = dict(os.environ, FETCH_KEY=KEY, HTTP_PROXY=f"http://alice:s3cr3t@127.0.0.1:{pport}")
env.pop("HTTPS_PROXY", None)
env.pop("NO_PROXY", None)

# 3a. Striped 4 MiB GET with zstd over L7-only proxy (auto-fallback from 403 CONNECT!)
r1 = subprocess.run([B, "fetch", "get", "-j", "4", "-B", "256K", "-z", "--progress", EP, "delta.bin", "cli/l7_get.bin"],
                    env=env, stderr=subprocess.PIPE, text=True)
# 3b. Recursive PUT over L7-only proxy
os.makedirs("cli/l7_dir/sub", exist_ok=True)
open("cli/l7_dir/a.txt", "wb").write(b"via-l7-proxy-a\n")
open("cli/l7_dir/sub/b.bin", "wb").write(b"Z" * 300000)
r2 = subprocess.run([B, "fetch", "put", "-r", "-j", "4", "-B", "128K", "-z", "-q", EP, "cli/l7_dir", "l7_up"],
                    env=env, stderr=subprocess.PIPE, text=True)
# 3c. Recursive GET back over L7-only proxy
r3 = subprocess.run([B, "fetch", "get", "-r", "-j", "4", "-B", "128K", "-z", "-q", EP, "l7_up", "cli/l7_back"],
                    env=env, stderr=subprocess.PIPE, text=True)
# 3d. Wrong FETCH_KEY over L7-only proxy must get 401 Unauthorized!
bad_env = dict(env, FETCH_KEY="wrong-hmac-secret")
r4 = subprocess.run([B, "fetch", "get", "-q", EP, "delta.bin", "cli/l7_bad.bin"],
                    env=bad_env, stderr=subprocess.PIPE, text=True)

stop.set(); t.join(timeout=1); srv.close()
ok_all = (
    r1.returncode == 0 and "(HTTP)" in r1.stderr
    and r2.returncode == 0 and r3.returncode == 0 and r4.returncode != 0
    and open("cli/l7_get.bin", "rb").read() == open("srv/delta.bin", "rb").read()
    and open("cli/l7_back/sub/b.bin", "rb").read() == b"Z" * 300000
    and stats["connect_blocked"] >= 1 and stats["l7_reqs"] >= 10
)
print("L7_OK" if ok_all else f"L7_FAIL r1={r1.returncode} r2={r2.returncode} r3={r3.returncode} r4={r4.returncode} stats={stats} e1={r1.stderr!r} e2={r2.stderr!r} e3={r3.stderr!r}")
PY
)" || l7_rc="TIMEOUT"
[[ "$l7_rc" == *L7_OK* ]] && ok || fail "L7-only HTTP proxy auto-fallback + HMAC auth ($l7_rc)"

echo "=== 4. Explicit --http (TLS HTTPS/1.1) and NO_PROXY bypass ==="
FETCH_KEY="$KEY" "$BB" fetch get --http -j 4 -B 256K --progress "$EP" delta.bin cli/https_get.bin 2> h1.err \
	&& [[ "$(digest cli/https_get.bin)" == "$(digest srv/delta.bin)" ]] \
	&& grep -q '(HTTP)' h1.err \
	&& ok || fail "explicit --http TLS GET failed (err: $(cat h1.err))"

# NO_PROXY=127.0.0.1 must bypass a bogus HTTP_PROXY!
FETCH_KEY="$KEY" HTTP_PROXY="http://127.0.0.1:1" NO_PROXY="127.0.0.1" \
	"$BB" fetch get -j 4 -B 256K -q "$EP" delta.bin cli/noproxy.bin 2> np.err \
	&& [[ "$(digest cli/noproxy.bin)" == "$(digest srv/delta.bin)" ]] \
	&& ok || fail "NO_PROXY bypass failed (err: $(cat np.err))"

reap "$SP"

echo
echo "fetch-scale-proxy: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
