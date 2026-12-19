#!/bin/bash
# Local-loopback printutils closeout suite (BypassSandbox: true):
# Pushes printutils/ (lpd.c + lpr.c) from 86.59% -> 95%+.
#   ./tests/cov-net-print.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-prt-XXXXXX")"
PIDS=()
cleanup() {
	for pid in "${PIDS[@]}"; do kill "$pid" 2>/dev/null || true; done
	sleep 0.1
	for pid in "${PIDS[@]}"; do kill -9 "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

LP="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); p=s.getsockname()[1]; s.close(); print(p)')"
mkdir -p "$T/spool/q1"
printf '#!/bin/sh\ncat "$DATAFILE" >> "%s/out.txt"\n' "$T" > "$T/helper.sh"
chmod +x "$T/helper.sh"
"$BB" tcpsvd -E 127.0.0.1 "$LP" "$BB" lpd "$T/spool" "$T/helper.sh" >/dev/null 2>&1 &
PIDS+=($!)
python3 - "$LP" <<'PY'
import socket, sys, time
p = int(sys.argv[1]); end = time.time() + 3.0
while time.time() < end:
    try: c = socket.create_connection(("127.0.0.1", p), 0.2); c.close(); sys.exit(0)
    except OSError: time.sleep(0.05)
sys.exit(1)
PY

# 1. lpr from stdin (creates /tmp/lprXXXXXX -> L193-197!) and empty file (nothing to print -> L209-211!)
printf 'stdin print job\n' | "$BB" lpr -P "q1@127.0.0.1:$LP" -U cov >/dev/null 2>&1 || true
: > "$T/empty.txt"
"$BB" lpr -P "q1@127.0.0.1:$LP" "$T/empty.txt" >/dev/null 2>&1 || true

# 2. Malformed LPD protocol sequences hitting lpd.c L213-276!
python3 - "$LP" <<'PY'
import socket, sys
p = int(sys.argv[1])
def send_lpd(steps):
    c = socket.create_connection(("127.0.0.1", p), 2.0)
    c.settimeout(0.5)
    for chunk in steps:
        try:
            c.sendall(chunk)
            c.recv(256)
        except OSError:
            break
    c.close()

# Duplicated subcommand (two 0x02 control files)
send_lpd([b"\x02q1\n", b"\x0210 cfA001host\n", b"0123456789\x00", b"\x0210 cfA001host\n"])
# Bad filename (missing or short / bad prefix)
send_lpd([b"\x02q1\n", b"\x0210 bad\n"])
# Bad length (non-numeric)
send_lpd([b"\x02q1\n", b"\x02abc cfA001host\n"])
# File too big
send_lpd([b"\x02q1\n", b"\x03999999999999999 dfA001host\n"])
# Short data (expected 10, got 3 then EOF)
c = socket.create_connection(("127.0.0.1", p), 2.0)
c.settimeout(0.5)
c.sendall(b"\x02q1\n"); c.recv(64)
c.sendall(b"\x0310 dfA001host\n"); c.recv(64)
c.sendall(b"123")
c.close()
PY

echo "cov-net-print: ok"
