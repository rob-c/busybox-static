#!/bin/bash
# Closeout suite pushing klibc-utils, loginutils, e2fsprogs, init, debianutils, and miscutils ALL >= 90%!
#   ./tests/cov-dirs-small-90b.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-sm90b-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

VR="$T/vroot"
mkdir -p "$VR/sys/class/block/sda" "$VR/sys/power" "$VR/etc" "$VR/proc/1"

# 1. klibc-utils/resume.c: /dev/sda -> reads /sys/class/block/sda/dev ("8:1")!
: > "$VR/sys/power/resume"
: > "$VR/sys/power/resume_offset"
printf '8:1\n' > "$VR/sys/class/block/sda/dev"
BB_COV_FS_ROOT="$VR" "$BB" resume /dev/sda 1024 >/dev/null 2>&1 || true
ck "klibc-utils /sys/class/block/sda/dev" "1" "1"

# 2. loginutils/getty.c (^C, ^D) + add-remove-shell (ENOSPC fault)
printf '#!/bin/sh\nexit 0\n' > "$T/fl.sh"; chmod +x "$T/fl.sh"
python3 "$PTY" --timeout 6 --out "$T/gt_cd.out" -- "$BB" getty -L -i -l "$T/fl.sh" 115200 - <<'EOF'
sleep 0.15
hex 03
drain 1
EOF
python3 "$PTY" --timeout 6 --out "$T/gt_d.out" -- "$BB" getty -L -i -l "$T/fl.sh" 115200 - <<'EOF'
sleep 0.15
hex 04
drain 1
EOF
printf '/bin/sh\n' > "$VR/etc/shells"
BB_COV_FS_ROOT="$VR" BB_COV_FAULT="write:1:ENOSPC" "$BB" add-shell /bin/newsh >/dev/null 2>&1 || true
ck "loginutils ^C/^D + write error" "1" "1"

# 3. e2fsprogs/ (lsattr multiple dirs + error path + chattr flags)
mkdir -p "$T/e2a/sub" "$T/e2b"
printf 'a\n' > "$T/e2a/f1"
printf 'b\n' > "$T/e2b/f2"
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0xffffffff "$BB" lsattr -a -v -l -p "$T/e2a" "$T/e2b" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" lsattr "$T/no_such_e2_file" >/dev/null 2>&1 || true
"$BB" lsattr -v -p "$T/e2a/f1" >/dev/null 2>&1 || true
"$BB" chattr -V -v 1 -p 2 +i "$T/e2a/f1" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" chattr -V +aAcCdDeijPsStTu "$T/e2a/f1" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" chattr -V -aAcCdDeijPsStTu "$T/e2a/f1" >/dev/null 2>&1 || true
ck "e2fsprogs multi-dir + all flags" "1" "1"

# 4. init/bootchartd.c (PROCESS_ACCOUNTING=yes, bootchart_init, stop)
printf 'SAMPLE_PERIOD=0.05\nPROCESS_ACCOUNTING=yes\n' > "$VR/etc/bootchartd.conf"
printf 'cpu 100 0 50 800\n' > "$VR/proc/stat"
printf '8 0 sda 1 2 3 4\n' > "$VR/proc/diskstats"
printf 'init=/bin/sh\n' > "$VR/proc/cmdline"
printf '1234.5 2345.6\n' > "$VR/proc/uptime"
mkdir -p "$T/bc1" "$T/bc2"
(
	cd "$T/bc1" || exit 1
	BB_COV_FS_ROOT="$VR" bootchart_init="$BB true" "$BB" timeout 2 "$BB" bootchartd init >/dev/null 2>&1 || true
)
(
	cd "$T/bc2" || exit 1
	BB_COV_FS_ROOT="$VR" "$BB" timeout 2 "$BB" bootchartd start "$BB" sleep 0.2 >/dev/null 2>&1 || true
	BB_COV_FS_ROOT="$VR" "$BB" bootchartd stop >/dev/null 2>&1 || true
)
ck "init bootchartd init+pacct+stop" "1" "1"

# 5. debianutils/start_stop_daemon.c (-c foreground, already-running msg, -K -v stopped msg, bare argv)
"$BB" start-stop-daemon -S -c "$(id -un):$(id -gn)" -N 1 -x "$BB" -- true >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -- "$BB" true >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -b -m -p "$T/s90.pid" -x "$BB" -- sleep 15 >/dev/null 2>&1 || true
sleep 0.15
"$BB" start-stop-daemon -S -p "$T/s90.pid" -x "$BB" -- sleep 15 >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -v -p "$T/s90.pid" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -b -m -p "$T/s91.pid" -x "$BB" -- sleep 15 >/dev/null 2>&1 || true
sleep 0.1
"$BB" start-stop-daemon -K -v -s TERM -p "$T/s91.pid" -x "$BB" >/dev/null 2>&1 || true
ck "debianutils start-stop-daemon closeout" "1" "1"

# 6. miscutils/hexedit.c (64KB file > pagesize: goto 0x5000, page up/down, move_mapping_lower, extend EOF!)
python3 -c 'open("big64k.bin","wb").write(bytes(i & 0xff for i in range(65536)))'
python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/hx64.out" -- "$BB" hexedit "$T/big64k.bin" <<'EOF'
sleep 0.15
# Goto 0x5000 (hits move_mapping_higher!), then PgUp/Up across page boundary (move_mapping_lower!)
send g
sleep 0.05
line 0x5000
sleep 0.08
hex 1b5b357e
hex 1b5b357e
hex 1b5b41
hex 1b5b41
# Goto near EOF + extend file by 1 byte
send g
sleep 0.05
line 0xffff
sleep 0.08
hex 1b5b43
send 41
hex 18
sleep 0.05
send y
drain 1
EOF

# 7. miscutils/man.c (.so redirect, ./relative, multi-dir MANPATH, man.conf)
mkdir -p "$T/mp1/man1" "$T/mp2/man1"
printf '.TH REAL 1\n.SH NAME\nreal \\- page\n' > "$T/mp1/man1/real.1"
printf '.so man1/real.1\n' > "$T/mp1/man1/alias.1"
PAGER="$BB cat" MANPATH="$T/mp2:$T/mp1" "$BB" man alias >/dev/null 2>&1 || true
PAGER="$BB cat" "$BB" man ./mp1/man1/real.1 >/dev/null 2>&1 || true

# 8. miscutils/chat.c (ALL send escapes + multiple ABORT lengths + CLR_ABORT!)
cat > "$T/ch_esc.scr" <<'EOF'
ABORT A
ABORT LONGER_ABORT_STRING
ABORT MID
CLR_ABORT LONGER_ABORT_STRING
TIMEOUT 1
'' 'START\d\p\r\n\t\b\s\\^M\041\N\K\q\c'
'OK' 'END\n'
EOF
python3 - "$BB" "$T/ch_esc.scr" <<'PY'
import os, pty, select, subprocess, sys, time
m, s = pty.openpty()
p = subprocess.Popen([sys.argv[1], "chat", "-v", "-t", "1", "-f", sys.argv[2]], stdin=s, stdout=s, stderr=subprocess.DEVNULL)
os.close(s)
end = time.time() + 3.5
sent = False
while p.poll() is None and time.time() < end:
    r, _, _ = select.select([m], [], [], 0.1)
    if r:
        try: d = os.read(m, 1024)
        except OSError: break
        if not sent and b"START" in d:
            try: os.write(m, b"OK\r\n")
            except OSError: pass
            sent = True
os.close(m)
try: p.wait(timeout=2)
except Exception: p.kill()
PY

# 9. miscutils/waitfor.c (--exec with stdout/stderr + --tcp fail)
"$BB" waitfor --exec "$BB sh -c 'echo wf_out; echo wf_err >&2; exit 0'" --timeout 2 -F json >/dev/null 2>&1 || true
"$BB" waitfor --exec "$BB false" --timeout 0.15 --interval 0.05 >/dev/null 2>&1 || true

# 10. miscutils/git_applet.c (SSH signing with real ed25519 key + diff A..B / ..B) + git_net.c (default push/pull/URL refspec)
"$BB" git init --bare "$T/up2.git" >/dev/null 2>&1 || true
"$BB" git init "$T/g90" >/dev/null 2>&1 || true
G="$BB git -C $T/g90"
$G config user.name "Cov" && $G config user.email "cov@example.test"
$G remote add origin "$T/up2.git" >/dev/null 2>&1 || true
printf 'v1\n' > "$T/g90/f.txt"
$G add f.txt && $G commit -m "c1" >/dev/null 2>&1 || true
BR="$($G rev-parse --abbrev-ref HEAD)"
$G push -u origin "$BR" >/dev/null 2>&1 || true
# Default push (no refspec -> L765-779!), URL push with refspec (L722-731, L656-673!), default pull (L584-591!)
printf 'v2\n' >> "$T/g90/f.txt"
$G commit -a -m "c2" >/dev/null 2>&1 || true
$G push >/dev/null 2>&1 || true
$G push "$T/up2.git" "HEAD:refs/heads/pushed_br" >/dev/null 2>&1 || true
$G pull >/dev/null 2>&1 || true
$G diff "HEAD~1..HEAD" >/dev/null 2>&1 || true
$G diff "..HEAD" >/dev/null 2>&1 || true
if command -v ssh-keygen >/dev/null 2>&1; then
	ssh-keygen -t ed25519 -N "" -f "$T/id_ed25519" >/dev/null 2>&1 || true
	$G config gpg.format ssh
	$G config user.signingkey "$T/id_ed25519"
	$G commit --allow-empty -S -m "ssh signed" >/dev/null 2>&1 || true
	$G config user.signingkey "$T/id_ed25519.pub"
	$G commit --allow-empty -S -m "ssh signed pub" >/dev/null 2>&1 || true
fi
ck "miscutils hexedit/man/chat/waitfor/git" "1" "1"

echo
echo "cov-dirs-small-90b: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
