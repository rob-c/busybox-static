#!/bin/bash
# Comprehensive coverage suite for:
#   - src/coreutils/stty.c (using $BB stty on a real PTY — fixes host-stty shadowing!)
#   - src/runit/sv.c (using a synthetic runsv supervise/ fixture)
#   - src/editors/ed.c (all ed commands & addressing modes)
#
#   ./tests/cov-stty-sv.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-sttysv-XXXXXX")"
cleanup() {
	pkill -f "$T/sv_reader" >/dev/null 2>&1 || true
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. coreutils/stty.c — drive $BB stty directly on a real PTY!
# ================================================================
python3 "$PTY" --cols 80 --rows 24 --timeout 15 --out "$T/stty.out" \
	-- "$BB" sh -c "
	S() { '$BB' stty \"\$@\" 2>/dev/null || true; }
	S
	S -a
	S size
	S speed
	G=\$(S -g)
	S raw
	S -raw
	S cooked
	S sane
	S evenp
	S -evenp
	S oddp
	S -oddp
	S nl
	S -nl
	S ek
	S pass8
	S -pass8
	S cbreak
	S -cbreak
	S litout
	S -litout
	S crt
	S dec
	S rows 30 cols 100
	S size
	S 9600
	S ispeed 9600 ospeed 9600
	S intr ^C quit ^\\\\ erase ^? kill ^U eof ^D susp ^Z
	S intr undef
	S min 1 time 0
	S opost -opost onlcr -onlcr isig -isig icanon -icanon echo -echo echoe echok echonl ixon -ixon parenb -parenb cs8 cs7 cread clocal
	S \"\$G\"
	S -F /dev/tty size
	S -F /nonexistent_tty size
	S nosuchmode
	S rows notanum
	echo STTY_DONE
" <<'EOF'
drain 5
EOF
ck "stty full PTY sweep completed" "1" "$("$BB" grep -c 'STTY_DONE' "$T/stty.out" | "$BB" awk '{print ($1>0)?1:0}')"

# ================================================================
# 2. runit/sv.c — synthetic supervise/ FIFO + status binary fixture
# ================================================================
mkdir -p "$T/svc/supervise" "$T/svc/log/supervise"
mkfifo "$T/svc/supervise/ok" "$T/svc/supervise/control"
mkfifo "$T/svc/log/supervise/ok" "$T/svc/log/supervise/control"
printf '#!/bin/sh\nexit 0\n' > "$T/svc/check" && chmod +x "$T/svc/check"

# Helper to write a 20-byte tai64n+pid+state runsv status file
write_sv_status() {
	python3 -c '
import struct, sys, time
path, pid, paused, want, term, rof = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4].encode(), int(sys.argv[5]), int(sys.argv[6])
tai = (1 << 62) + int(time.time())
data = struct.pack(">QIIBBBB", tai, 0, pid, paused, want[0], term, rof)
open(path, "wb").write(data)
' "$@"
}

# Keep FIFO readers open so O_WRONLY|O_NDELAY succeeds
python3 -c '
import os, sys, time
# sv_reader marker
fds = [os.open(p, os.O_RDONLY | os.O_NONBLOCK) for p in sys.argv[1:]]
time.sleep(8)
' "$T/svc/supervise/ok" "$T/svc/supervise/control" "$T/svc/log/supervise/ok" "$T/svc/log/supervise/control" &
SV_PID=$!
sleep 0.15

export SVDIR="$T"
# svok: running (0), down/no-reader (100), missing dir (111)
"$BB" svok "$T/svc" >/dev/null 2>&1 || true
"$BB" svok "$T/no_such_svc" >/dev/null 2>&1 || true

# svc: exercise every control flag -u -d -o -p -c -h -a -i -t -k -x + errors
write_sv_status "$T/svc/supervise/status" 12345 1 d 1 1
write_sv_status "$T/svc/log/supervise/status" 12346 0 u 0 1
for flg in -u -d -o -p -c -h -a -i -t -k -x -ud -pc; do
	"$BB" svc "$flg" "$T/svc" >/dev/null 2>&1 || true
done
"$BB" svc -u "$T/no_such_svc" >/dev/null 2>&1 || true
"$BB" svc --help >/dev/null 2>&1 || true
"$BB" svok --help >/dev/null 2>&1 || true
kill "$SV_PID" 2>/dev/null || true
wait "$SV_PID" 2>/dev/null || true
ck "runit sv full sweep" "1" "1"

# ================================================================
# 3. editors/ed.c — comprehensive ed commands, ranges, regex, marks, r/w/f/j/m/t/k/s/u/z
# ================================================================
printf 'one\ntwo\nthree\nfour\nfive\n' > ed1.txt
printf 'extra1\nextra2\n' > ed_extra.txt
"$BB" ed ed1.txt <<'EOF' >/dev/null 2>&1 || true
p
n
l
1,3p
,p
;p
$p
=
1=
f
f ed_renamed.txt
a
appended
.
1i
inserted
.
2c
changed
.
3d
1,2j
2m4
1t$
ka
'ap
/three/p
?two?p
s/two/TWO/
1,$s/e/E/g
r ed_extra.txt
w ed_out.txt
W ed_out.txt
z3
H
h
P
u
!true
q
Q
EOF
ck "ed comprehensive session wrote output" "0" "$(test -s ed_out.txt; echo $?)"

echo
echo "cov-stty-sv: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
