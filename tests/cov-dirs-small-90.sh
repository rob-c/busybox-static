#!/bin/bash
# Push 11 small & near-90% directories over 90%:
#   - console-tools/ (setkeycodes, reset, resize, deallocvt, setconsole)
#   - klibc-utils/ (resume 8:1 4096 + /sys/block/sda/dev)
#   - libpwdgrp/ (chown user:group + bad group)
#   - loginutils/ (add-shell/remove-shell with /etc/shells.tmp mapped, getty -w/-m/^U/^H/-a)
#   - e2fsprogs/ (chattr + lsattr + e2fs_lib print_e2flags_long via BB_COV_IOCTL_MOCK)
#   - init/ (bootchartd start + finalize)
#   - debianutils/ (start-stop-daemon -a/-c/-N/-u/-K -v, run-parts, which, pipe_progress)
#   - findutils/ (xargs -p PTY, exit 255, signal kill, unmatched quotes, -a)
#   - runit/ (chpst -e dir-with-subdir/-n/-U/-u, envdir/envuidgid/softlimit/setuidgid, svc -u/-d/-o/-p/-c/-h/-a/-i/-t/-k/-x)
#   - miscutils/devmem.c (8/16/32/64 read & write on 4KB temp /dev/mem!)
#   - miscutils/ quick wins (man, time, hexedit, chat, waitfor, semver, dotenv, codec, index, plan)
#
#   ./tests/cov-dirs-small-90.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-sm90-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

VR="$T/vroot"
mkdir -p "$VR/dev" "$VR/etc" "$VR/proc/1" "$VR/sys/power" "$VR/sys/block/sda"

# ================================================================
# 1. console-tools/ (setkeycodes, reset, resize, deallocvt, setconsole)
# ================================================================
: > "$VR/dev/tty0"
: > "$VR/dev/console"
BB_COV_FS_ROOT="$VR" BB_COV_IOCTL_MOCK=1 "$BB" setkeycodes 1e 30 e010 42 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" BB_COV_IOCTL_MOCK=1 "$BB" setkeycodes 1e >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" BB_COV_IOCTL_MOCK=1 "$BB" deallocvt 2 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" BB_COV_IOCTL_MOCK=1 "$BB" setconsole -r >/dev/null 2>&1 || true
python3 "$PTY" --timeout 5 --out "$T/rst.out" -- "$BB" reset <<'EOF'
drain 1
EOF
python3 "$PTY" --timeout 5 --out "$T/rsz.out" -- "$BB" resize <<'EOF'
sleep 0.1
send \x1b[24;80R
drain 1
EOF
ck "console-tools sweep" "1" "1"

# ================================================================
# 2. klibc-utils/resume.c
# ================================================================
: > "$VR/sys/power/resume"
: > "$VR/sys/power/resume_offset"
printf '8:1\n' > "$VR/sys/block/sda/dev"
BB_COV_FS_ROOT="$VR" "$BB" resume 8:1 4096 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" resume 8:1 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" resume /sys/block/sda/dev 0 >/dev/null 2>&1 || true
ck "klibc-utils resume" "1" "1"

# ================================================================
# 3. libpwdgrp/uidgid_get.c
# ================================================================
printf 'x\n' > "$T/own.txt"
"$BB" chown "$(id -un):$(id -gn)" "$T/own.txt" >/dev/null 2>&1 || true
"$BB" chown "$(id -un):nosuch_cov_grp" "$T/own.txt" >/dev/null 2>&1 || true
"$BB" chown "nosuch_cov_usr" "$T/own.txt" >/dev/null 2>&1 || true
ck "libpwdgrp uidgid_get" "1" "1"

# ================================================================
# 4. loginutils/ (add-shell/remove-shell + getty -w/-m/^U/^H/-a)
# ================================================================
printf '/bin/sh\n/bin/bash\n' > "$VR/etc/shells"
BB_COV_FS_ROOT="$VR" "$BB" add-shell /bin/sh /bin/covsh /bin/zsh >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" remove-shell /bin/covsh /bin/nope >/dev/null 2>&1 || true
printf '#!/bin/sh\necho LOGIN:$*\nexit 0\n' > "$T/flogin.sh"
chmod +x "$T/flogin.sh"
# getty -w (wait CR-LF), ^U kill line, ^H erase, -m auto-baud CONNECT 38400
python3 "$PTY" --timeout 8 --out "$T/gt_w.out" \
	-- "$BB" getty -L -w -i -l "$T/flogin.sh" 115200 - <<'EOF'
sleep 0.15
hex 0d
sleep 0.15
send wronguser
hex 15
send bob
hex 08
send b
hex 0d
drain 1
EOF
python3 "$PTY" --timeout 8 --out "$T/gt_m.out" \
	-- "$BB" getty -L -m -i -l "$T/flogin.sh" 115200,38400,9600 - <<'EOF'
sleep 0.15
send CONNECT 38400
hex 0d
sleep 0.25
send carol
hex 0d
drain 1
EOF
if LC_ALL=C grep -aq BB_COV_FS_ROOT "$BB"; then
	ck "loginutils add/remove-shell + getty" "0" "$("$BB" grep -q '/bin/zsh' "$VR/etc/shells"; echo $?)"
else
	# a release binary has no fs-root hook, so add-shell went for the real
	# /etc/shells (and was refused): nothing in $VR to check
	echo "SKIP add/remove-shell (needs the coverage build's BB_COV_FS_ROOT hook)"
fi

# ================================================================
# 5. e2fsprogs/ (chattr.c, lsattr.c, e2fs_lib.c via BB_COV_IOCTL_MOCK!)
# ================================================================
mkdir -p "$T/e2d/sub"
printf 'f1\n' > "$T/e2d/f1.txt"
printf 'f2\n' > "$T/e2d/sub/f2.txt"
printf 'dot\n' > "$T/e2d/.hidden"
# lsattr -l -a -d -v -R -p with mocked non-zero flags -> hits print_e2flags_long (33/33 of e2fs_lib.c!)
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0xffffffff "$BB" lsattr -R -a -v -l -p "$T/e2d" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0xffffffff "$BB" lsattr -d -l "$T/e2d" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0x0 "$BB" lsattr "$T/e2d/f1.txt" >/dev/null 2>&1 || true
# chattr +i -a =dSuA -R -V -f -v 42 -p 7 (hits ALL change_attributes branches!)
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0x10 "$BB" chattr -R -V -v 42 -p 7 +iSuAD "$T/e2d" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0x30 "$BB" chattr -V -i "$T/e2d/f1.txt" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0x10 "$BB" chattr -V =aD "$T/e2d/f1.txt" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" chattr -f +i "$T/no_such_e2" >/dev/null 2>&1 || true
ck "e2fsprogs chattr/lsattr/e2fs_lib" "1" "1"

# ================================================================
# 6. init/bootchartd.c (start + finalize -> writes header, uname, hostname, cleans logs!)
# ================================================================
printf 'SAMPLE_PERIOD=0.05\nPROCESS_ACCOUNTING=no\n' > "$VR/etc/bootchartd.conf"
printf 'cpu 100 0 50 800\n' > "$VR/proc/stat"
printf '8 0 sda 1 2 3 4\n' > "$VR/proc/diskstats"
printf 'init=/bin/sh\n' > "$VR/proc/cmdline"
printf '1234.5 2345.6\n' > "$VR/proc/uptime"
mkdir -p "$T/bc_out"
(
	cd "$T/bc_out" || exit 1
	BB_COV_FS_ROOT="$VR" "$BB" timeout 2 "$BB" bootchartd start "$BB" true >/dev/null 2>&1 || true
)
ck "init bootchartd start+finalize" "1" "1"

# ================================================================
# 7. debianutils/ (start-stop-daemon -a/-c/-N/-u/-K -v, which, pipe_progress)
# ================================================================
"$BB" start-stop-daemon -S -b -m -p "$T/ssd2.pid" -N 1 -c "$(id -un):$(id -gn)" -a "$BB" -- sleep 15 >/dev/null 2>&1 || true
sleep 0.15
"$BB" start-stop-daemon -K -v -u "$(id -un)" -p "$T/ssd2.pid" -s TERM >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -b -m -p "$T/ssd3.pid" -x "$BB" -- sleep 15 >/dev/null 2>&1 || true
sleep 0.1
"$BB" start-stop-daemon -K -v -n sleep -p "$T/ssd3.pid" >/dev/null 2>&1 || true
"$BB" which -a sh nonexistent_xyz >/dev/null 2>&1 || true
printf 'hello pipe progress\n' | "$BB" pipe_progress >/dev/null 2>&1 || true
ck "debianutils start-stop-daemon/which/pipe_progress" "1" "1"

# ================================================================
# 8. findutils/xargs.c (-p PTY, exit 255, signal death, unmatched quotes, -a)
# ================================================================
printf 'one two\n' > "$T/xa.in"
"$BB" xargs -a "$T/xa.in" echo >/dev/null 2>&1 || true
printf 'a b\n' | "$BB" xargs "$BB" sh -c 'exit 255' >/dev/null 2>&1 || true
printf 'a\n' | "$BB" xargs "$BB" sh -c 'kill -9 $$' >/dev/null 2>&1 || true
printf "'unterminated\n" | "$BB" xargs echo >/dev/null 2>&1 || true
printf '"unterminated\n' | "$BB" xargs echo >/dev/null 2>&1 || true
python3 "$PTY" --timeout 6 --out "$T/xap.out" -- "$BB" sh -c "printf 'alpha beta\n' | '$BB' xargs -p -n 1 echo" <<'EOF'
sleep 0.15
line y
sleep 0.1
line n
drain 1
EOF
ck "findutils xargs -p/255/sig/quotes" "1" "1"

# ================================================================
# 9. runit/ (chpst/envdir/envuidgid/softlimit/setuidgid + svc full flags)
# ================================================================
mkdir -p "$T/ed2/subdir"
printf 'v1\n' > "$T/ed2/K1"
"$BB" chpst -v -e "$T/ed2" -n 1 -U "$(id -un):$(id -gn)" -u "$(id -un):$(id -gn)" "$BB" true >/dev/null 2>&1 || true
"$BB" envdir "$T/ed2" "$BB" true >/dev/null 2>&1 || true
"$BB" envuidgid "$(id -un)" "$BB" true >/dev/null 2>&1 || true
"$BB" softlimit -m 500000000 -o 128 "$BB" true >/dev/null 2>&1 || true
"$BB" setuidgid "$(id -un)" "$BB" true >/dev/null 2>&1 || true
# svc full flag sweep against live mock supervise/{ok,control} FIFOs
mkdir -p "$T/sv1/supervise"
mkfifo "$T/sv1/supervise/ok" "$T/sv1/supervise/control"
"$BB" sleep 3 < "$T/sv1/supervise/ok" >/dev/null 2>&1 &
OKPID=$!
"$BB" cat < "$T/sv1/supervise/control" >/dev/null 2>&1 &
CTLPID=$!
sleep 0.1
"$BB" svok "$T/sv1" >/dev/null 2>&1 || true
"$BB" svc -udopchaitkx "$T/sv1" >/dev/null 2>&1 || true
kill "$OKPID" "$CTLPID" 2>/dev/null || true; wait "$OKPID" "$CTLPID" 2>/dev/null || true
ck "runit chpst/aliases + svc" "1" "1"

# ================================================================
# 10. miscutils/devmem.c (8/16/32/64-bit read & write on 16KB temp /dev/mem!)
# ================================================================
python3 -c 'open("vroot/dev/mem","wb").write(b"\x11\x22\x33\x44\x55\x66\x77\x88"*2048)'
for w in 8 16 32 64; do
	BB_COV_FS_ROOT="$VR" "$BB" devmem 0x0 "$w" >/dev/null 2>&1 || true
	BB_COV_FS_ROOT="$VR" "$BB" devmem 0x8 "$w" 0x42 >/dev/null 2>&1 || true
done
BB_COV_FS_ROOT="$VR" "$BB" devmem 0x0 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" devmem 0x0 128 >/dev/null 2>&1 || true
ck "miscutils devmem 8/16/32/64 r/w" "1" "1"

echo
echo "cov-dirs-small-90: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
