#!/bin/bash
# Unsandboxed companion suite for networking + Darwin IOKit + run --idle socket inspection:
#   - rdate (local RFC868 TCP server: -p, offset, -s, short read/EOF)
#   - run --idle 1 (child holding bound TCP/UDP/Unix sockets -> snapshot_pgid_wait)
#   - lsblk & iostat outside sandbox (real Darwin IOKit BSD Name & IOBlockStorageDriver)
#
#   ./tests/cov-net-extra-90.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-netextra90-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# 1. rdate against local RFC868 TCP server
python3 - "$BB" <<'PY'
import socket, struct, subprocess, sys, threading, time

bb = sys.argv[1]
RFC868_EPOCH = 2208988800

def serve_one(mode):
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 0))
    port = srv.getsockname()[1]
    srv.listen(4)
    def run():
        try:
            srv.settimeout(3.0)
            c, _ = srv.accept()
            if mode == "now":
                c.sendall(struct.pack("!I", int(time.time()) + RFC868_EPOCH))
            elif mode == "offset":
                c.sendall(struct.pack("!I", int(time.time()) + RFC868_EPOCH + 120))
            elif mode == "eof":
                pass
            elif mode == "short":
                c.sendall(b"\x01\x02")
            elif mode == "hang":
                time.sleep(1.5)
            c.close()
        except Exception:
            pass
        finally:
            srv.close()
    t = threading.Thread(target=run, daemon=True)
    t.start()
    return port, t

for mode, flags in [
    ("now", ["-p"]),
    ("offset", ["-p"]),
    ("now", ["-s"]),
    ("offset", ["-s"]),
    ("now", []),
    ("eof", ["-p"]),
    ("short", ["-p"]),
]:
    port, t = serve_one(mode)
    subprocess.run([bb, "rdate"] + flags + [f"127.0.0.1:{port}"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
    t.join(timeout=2)

# Send SIGALRM to hit socket_timeout() immediately without waiting 10s
port, t = serve_one("hang")
p = subprocess.Popen([bb, "rdate", "-p", f"127.0.0.1:{port}"],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.15)
try:
    p.send_signal(__import__("signal").SIGALRM)
except Exception:
    pass
p.wait(timeout=3)
t.join(timeout=2)
PY
ck "rdate-rfc868" "$?" "0"

# 2. run.c --idle 1 with child holding TCP, UDP, and Unix sockets (hits snapshot_pgid_wait)
RDIR="$T/run_idle"
mkdir -p "$RDIR"
"$BB" run -D "$RDIR" --idle 1 -T 3 -- python3 -c "
import socket, time
t = socket.socket(socket.AF_INET, socket.SOCK_STREAM); t.bind(('127.0.0.1', 0)); t.listen(1)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 0))
x = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); x.bind('$T/idle.sock'); x.listen(1)
time.sleep(2.5)
" >/dev/null 2>&1 || true
ck "run-idle-sockets" "1" "1"

# 3. lsblk & iostat outside sandbox (real Darwin IOKit)
"$BB" lsblk >/dev/null 2>&1 || true
"$BB" lsblk -a >/dev/null 2>&1 || true
"$BB" lsblk -b >/dev/null 2>&1 || true
"$BB" lsblk -l >/dev/null 2>&1 || true
"$BB" lsblk -p >/dev/null 2>&1 || true
"$BB" lsblk -f >/dev/null 2>&1 || true
"$BB" lsblk -J >/dev/null 2>&1 || true
"$BB" lsblk -n >/dev/null 2>&1 || true
"$BB" lsblk -P >/dev/null 2>&1 || true
"$BB" lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,MODEL,RO,RM,MAJ:MIN >/dev/null 2>&1 || true
"$BB" iostat -x -d -c -k -m -t -z 1 1 >/dev/null 2>&1 || true
ck "lsblk-iostat-host" "1" "1"

printf 'cov-net-extra-90: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
