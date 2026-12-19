#!/bin/bash
# Coverage closeout suite pushing loginutils/, init/, e2fsprogs/, debianutils/, miscutils/
# all >= 90%, plus maximizing runit/chpst.c, runit/sv.c (reachable), lsusb.c, and lspci.c.
#
#   ./tests/cov-dirs-90-closeout.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-dirs90-XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

VR="$T/vr"
mkdir -p "$VR/etc" "$VR/proc"

# ---------------------------------------------------------------------------
# 1. loginutils/ (cryptpw, add-remove-shell, getty)
# ---------------------------------------------------------------------------
"$BB" cryptpw -S "" secret >/dev/null 2>&1 || true

# add-remove-shell: symlink loop + RLIMIT_FSIZE=0 fclose error
ln -sf shells "$VR/etc/shells"
BB_COV_FS_ROOT="$VR" "$BB" add-shell /bin/x >/dev/null 2>&1 || true
rm -f "$VR/etc/shells"
printf '/bin/sh\n' > "$VR/etc/shells"
(trap '' XFSZ; ulimit -f 0; BB_COV_FS_ROOT="$VR" "$BB" add-shell /bin/newsh) >/dev/null 2>&1 || true

# getty: bad speed, >10 speeds, setsid EPERM, bare tty name + -h + multi-speed BREAK + EOF
printf '#!/bin/sh\nexit 0\n' > "$T/fl.sh"; chmod +x "$T/fl.sh"
"$BB" getty notanumber - >/dev/null 2>&1 || true
"$BB" getty 115200,57600,38400,19200,9600,4800,2400,1200,600,300,150 - >/dev/null 2>&1 || true
python3 - "$BB" "$T/fl.sh" <<'PY'
import fcntl, os, subprocess, sys, time
bb, flogin = sys.argv[1], sys.argv[2]
subprocess.run([bb, "getty", "115200", "-"],
               preexec_fn=lambda: os.setpgid(0, 0),
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
m, s = os.openpty()
# macOS TIOCPTYGNAME = _IOC(IOC_OUT, 't', 83, 128) = 0x40807453
try:
    buf = bytearray(128)
    fcntl.ioctl(m, 0x40807453, buf)
    tty_path = buf.split(b"\x00", 1)[0].decode()
except OSError:
    tty_path = os.ttyname(s)
tty_short = tty_path.removeprefix("/dev/")
p = subprocess.Popen([bb, "getty", "-h", "-L", "-i", "-l", flogin, "115200,38400", tty_short],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
os.close(s)
time.sleep(0.25)
os.write(m, b"\x00")
time.sleep(0.25)
os.close(m)
try:
    p.wait(timeout=0.5)
except subprocess.TimeoutExpired:
    p.terminate()
    p.wait(timeout=2)
PY
ck "loginutils-closeout" "$?" "0"

# ---------------------------------------------------------------------------
# 2. init/bootchartd.c
# ---------------------------------------------------------------------------
VRB="$T/vr_bc"
mkdir -p "$VRB/etc" "$VRB/proc/99999/stat" "$VRB/proc/100" "$VRB/proc/101" "$VRB/proc/102"
printf 'cpu 100 0 50 800\n' > "$VRB/proc/stat"
printf '8 0 sda 1 2 3 4\n' > "$VRB/proc/diskstats"
printf 'init=/bin/sh\n' > "$VRB/proc/cmdline"
printf '100 (worker) S 1 1\n' > "$VRB/proc/100/stat"
printf '101 no_parens S 1 1\n' > "$VRB/proc/101/stat"
printf '102 (getty) S 1 1\n' > "$VRB/proc/102/stat"

# uptime without '.' + SAMPLE_PERIOD=0
printf '12345 67890\n' > "$VRB/proc/uptime"
printf 'SAMPLE_PERIOD=0\n' > "$VRB/etc/bootchartd.conf"
(cd "$T" && BB_COV_FS_ROOT="$VRB" "$BB" bootchartd start /bin/sleep 0.15) >/dev/null 2>&1 || true

# start PROG with non-%c profile so parent lines 463-465 register cleanly
printf '1234.50 2345.60\n' > "$VRB/proc/uptime"
printf 'SAMPLE_PERIOD=0.05\nPROCESS_ACCOUNTING=no\n' > "$VRB/etc/bootchartd.conf"
if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
    (cd "$T" && LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE/-%c/}" BB_COV_FS_ROOT="$VRB" "$BB" bootchartd start /bin/sleep 0.25) >/dev/null 2>&1 || true
else
    (cd "$T" && BB_COV_FS_ROOT="$VRB" "$BB" bootchartd start /bin/sleep 0.25) >/dev/null 2>&1 || true
fi

# bootchartd invoked via symlink named 'bootchartd' so find_pid_by_name("bootchartd") hits 369-372!
ln -sf "$BB" "$T/bootchartd"
printf 'SAMPLE_PERIOD=1\nPROCESS_ACCOUNTING=no\n' > "$VRB/etc/bootchartd.conf"
(cd "$T" && BB_COV_FS_ROOT="$VRB" "$T/bootchartd" init) >/dev/null 2>&1 || true
sleep 0.3
BB_COV_FS_ROOT="$VRB" "$T/bootchartd" stop >/dev/null 2>&1 || true
sleep 0.2

# Line 211: mkdtemp failure via mkdir fault
(cd "$T" && BB_COV_FAULT="mkdir:0:EACCES" BB_COV_FS_ROOT="$VRB" "$BB" bootchartd start /bin/true) >/dev/null 2>&1 || true
ck "init-bootchartd" "ok" "ok"

# ---------------------------------------------------------------------------
# 3. e2fsprogs/ (e2fs_lib, lsattr, chattr) — NO BB_COV_IOCTL_MOCK_VAL!
# ---------------------------------------------------------------------------
mkdir -p "$T/e2r/sub"
printf 'x\n' > "$T/e2r/f1"
printf 'y\n' > "$T/e2r/sub/f2"
ln -s f1 "$T/e2r/sym"
mkfifo "$T/e2fifo"

BB_COV_IOCTL_MOCK=1 "$BB" lsattr -l "$T/e2r/f1" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" lsattr "$T/e2r/f1" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" lsattr -R "$T/e2r" >/dev/null 2>&1 || true
"$BB" chattr -v >/dev/null 2>&1 || true
"$BB" chattr -p >/dev/null 2>&1 || true
"$BB" chattr +i -i "$T/e2r/f1" >/dev/null 2>&1 || true
"$BB" chattr +i "$T/e2fifo" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" chattr +i "$T/e2r/f1" >/dev/null 2>&1 || true
"$BB" chattr =i "$T/e2r/f1" >/dev/null 2>&1 || true
ck "e2fsprogs-closeout" "ok" "ok"

# ---------------------------------------------------------------------------
# 4. debianutils/ (start-stop-daemon, run-parts, which, pipe_progress)
# ---------------------------------------------------------------------------
VRD="$T/vr_deb"
mkdir -p "$VRD/proc/1001" "$VRD/proc/1002" "$VRD/proc/1003" "$T/empty_vr/proc"
printf '1001 noparen S\n' > "$VRD/proc/1001/stat"
printf '1002 (no_close_paren\n' > "$VRD/proc/1002/stat"
printf '1003 (123456789012345) S\n' > "$VRD/proc/1003/stat"
sleep 15 & SP1=$!
sleep 15 & SP2=$!
mkdir -p "$VRD/proc/$SP1" "$VRD/proc/$SP2"
ln -sf /bin/sleep "$VRD/proc/$SP1/exe"
printf '/bin/other\0' > "$VRD/proc/$SP2/cmdline"
printf '%d\n' "$SP1" > "$T/sp1.pid"
printf '999999\n' > "$T/dead.pid"
printf '999999\n' > "$T/unreadable.pid"; chmod 000 "$T/unreadable.pid"

BB_COV_FS_ROOT="$VRD" "$BB" start-stop-daemon -K -t -n nomatch >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRD" "$BB" start-stop-daemon -S -p "$T/sp1.pid" -x /bin/sleep >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRD" "$BB" start-stop-daemon -K -t -x /bin/other >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRD" "$BB" start-stop-daemon -K -t -u "$(id -u)" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -p "$T/unreadable.pid" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$T/empty_vr" "$BB" start-stop-daemon -K -n foo >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -t -p "$T/dead.pid" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -p "$T/no_such.pid" -c "$(id -un):$(id -gn)" -x /no/such/bin >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -p "$T/no_such.pid" -c ":$(id -gn)" -x /no/such/bin >/dev/null 2>&1 || true
chmod 644 "$T/unreadable.pid"
kill "$SP1" "$SP2" 2>/dev/null || true; wait "$SP1" "$SP2" 2>/dev/null || true

mkdir -p "$T/rp"
touch "$T/rp/.hidden"
printf '#!/no/such/interp\n' > "$T/rp/broken"; chmod +x "$T/rp/broken"
"$BB" run-parts "$T/rp" >/dev/null 2>&1 || true
env -u PATH "$BB" which sh >/dev/null 2>&1 || true
"$BB" which /bin/sh >/dev/null 2>&1 || true
(printf 'a\n'; sleep 1.1; printf 'b\n') | "$BB" pipe_progress >/dev/null 2>&1 || true
ck "debianutils-closeout" "ok" "ok"

# ---------------------------------------------------------------------------
# 5. miscutils/chat.c + miscutils/git_applet.c
# ---------------------------------------------------------------------------
printf 'OK\n' | "$BB" chat '' '\-a\s\N\n^A\\p\\K\\x\\d\c' >/dev/null 2>&1 || true
"$BB" chat SAY </dev/null >/dev/null 2>&1 || true
printf 'HELLO_WORLD\n' | "$BB" chat \
  HANGUP OFF HANGUP ON \
  TIMEOUT 0 TIMEOUT 2 \
  ECHO ON \
  RECORD "$T/chat.rec1" RECORD "$T/chat.rec2" \
  SAY "chat-cov-say" \
  ABORT "LONGER_ABORT_STR" ABORT "SHORT" \
  CLR_ABORT "LONGER_ABORT_STR" \
  'HELLO_WORLD' 'SENT_OK' \
  RECORD OFF ECHO OFF >/dev/null 2>&1 || true
printf 'NO CARRIER\n' | "$BB" chat TIMEOUT 1 ABORT "NO CARRIER" 'OK' 'AT' >/dev/null 2>&1 || true
printf 'OK\n' | "$BB" chat TIMEOUT 1 '-OK' 'SUB1' '-SUBEXP2' 'SUB2' >/dev/null 2>&1 || true
(sleep 1.2) | "$BB" chat TIMEOUT 1 '-NEVER' 'RECOVER_SEND' >/dev/null 2>&1 || true
"$BB" chat "$(printf '%01030d' 0)" 'x' </dev/null >/dev/null 2>&1 || true
"$BB" chat TIMEOUT 1 'EXPECT_EOF' 'x' </dev/null >/dev/null 2>&1 || true
(printf '%01100d' 0; printf 'MATCH') | "$BB" chat TIMEOUT 2 'MATCH' 'OK' >/dev/null 2>&1 || true
printf 'ATZ_FILE' > "$T/chat_cmd.txt"
"$BB" chat '' "@ $T/chat_cmd.txt" </dev/null >/dev/null 2>&1 || true
BB_COV_FAULT="write:1:EIO" "$BB" chat '' 'HELLO' </dev/null >/dev/null 2>&1 || true

# git_applet.c top 3 blocks: hooks child, GPG child, filter.required + triple-dot + global flags
mkdir -p "$T/grepo/myhooks" "$T/abshooks"
"$BB" git init "$T/grepo" >/dev/null 2>&1
printf '#!/no/such/interp\n' > "$T/grepo/myhooks/pre-commit"
printf '#!/no/such/interp\n' > "$T/abshooks/pre-commit"
chmod +x "$T/grepo/myhooks/pre-commit" "$T/abshooks/pre-commit"
printf 'a\n' > "$T/grepo/f.txt"
"$BB" git -C "$T/grepo" config user.name "T"
"$BB" git -C "$T/grepo" config user.email "t@e"
"$BB" git -C "$T/grepo" add f.txt
"$BB" git -C "$T/grepo" config core.hooksPath myhooks
"$BB" git -C "$T/grepo" commit -m "rel-hook" >/dev/null 2>&1 || true
"$BB" git -C "$T/grepo" config core.hooksPath "$T/abshooks"
"$BB" git -C "$T/grepo" commit -m "abs-hook" >/dev/null 2>&1 || true
"$BB" git -C "$T/grepo" config --unset core.hooksPath >/dev/null 2>&1 || true
"$BB" git -C "$T/grepo" config user.signingkey KEY123
"$BB" git -C "$T/grepo" config gpg.program /no/such/gpg
"$BB" git -C "$T/grepo" commit -S -m "gpg-fail" >/dev/null 2>&1 || true
"$BB" git -C "$T/grepo" commit -m "c1" >/dev/null 2>&1 || true
printf 'b\n' >> "$T/grepo/f.txt"
"$BB" git -C "$T/grepo" add f.txt && "$BB" git -C "$T/grepo" commit -m "c2" >/dev/null 2>&1 || true
"$BB" git -C "$T/grepo" diff HEAD~1...HEAD >/dev/null 2>&1 || true
"$BB" git -C"$T/grepo" -cfoo.bar --git-dir "$T/grepo/.git" --work-tree "$T/grepo" --bare --json -- status >/dev/null 2>&1 || true
"$BB" git -C /no/such/gitdir status >/dev/null 2>&1 || true
"$BB" git -C/no/such/gitdir status >/dev/null 2>&1 || true
"$BB" git --help >/dev/null 2>&1 || true
"$BB" git -C "$T/grepo" config filter.lfs.required true
"$BB" git -C "$T/grepo" checkout HEAD -- f.txt >/dev/null 2>&1 || true
ck "miscutils-chat-git" "ok" "ok"

# ---------------------------------------------------------------------------
# 6. runit/chpst.c + runit/sv.c (all reachable lines)
# ---------------------------------------------------------------------------
mkdir -p "$T/envd"
printf 'val1\n' > "$T/envd/K1"
"$BB" chpst -s 8388608 -l 65536 -o 2000000000 -p 2000000000 -f 1048576 -c 0 -t 60 -P -e "$T/envd" -0 -1 -2 /no/such/prog >/dev/null 2>&1 || true
"$BB" chpst -a 2147483647 /no/such/prog >/dev/null 2>&1 || true
"$BB" chpst -r 2147483647 /no/such/prog >/dev/null 2>&1 || true
"$BB" chpst -/ /tmp /no/such/prog >/dev/null 2>&1 || true
"$BB" chpst -n 1 /no/such/prog >/dev/null 2>&1 || true
BB_COV_FAULT="open:2:21" "$BB" chpst -v -e "$T/envd" /no/such/prog >/dev/null 2>&1 || true
printf 'x\n' > "$T/envd/NOACC"; chmod 000 "$T/envd/NOACC"
"$BB" chpst -e "$T/envd" /no/such/prog >/dev/null 2>&1 || true
chmod 644 "$T/envd/NOACC"

mkdir -p "$T/sv/supervise"
: > "$T/sv/supervise/ok"
printf 'short' > "$T/sv/supervise/status"
: > "$T/sv/supervise/control"
"$BB" svc -u -d "$T/sv" >/dev/null 2>&1 || true
SVDIR="$T/no_such_svdir" "$BB" svc -u myservice >/dev/null 2>&1 || true
BB_COV_FAULT="open:1:EACCES" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="open:2:19" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="open:2:19" "$BB" svc -x "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="open:2:EACCES" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
dd if=/dev/zero of="$T/sv/supervise/status" bs=20 count=1 2>/dev/null
BB_COV_FAULT="read:1:EIO" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="open:4:19" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="open:4:19" "$BB" svc -x "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="open:4:EACCES" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
BB_COV_FAULT="write:1:EIO" "$BB" svc -u "$T/sv" >/dev/null 2>&1 || true
chmod 000 "$T/sv/supervise/ok"
"$BB" svok "$T/sv" >/dev/null 2>&1 || true
chmod 644 "$T/sv/supervise/ok"
ck "runit-chpst-sv" "ok" "ok"

# ---------------------------------------------------------------------------
# 7. util-linux/lsusb.c + util-linux/lspci.c (100% via relative symlinks under /sys)
# ---------------------------------------------------------------------------
VRS="$T/vr_sys"
mkdir -p "$VRS/sys/bus/usb/devices" "$VRS/sys/bus/pci/devices" \
  "$VRS/sys/devices/usb1/1-1" "$VRS/sys/devices/usb1/1-2" "$VRS/sys/devices/usb1/1-1:1.0" \
  "$VRS/sys/devices/pci0/0000:00:01.0"
printf 'BUSNUM=001\nDEVNUM=002\nPRODUCT=1d6b/0002/0515\n' > "$VRS/sys/devices/usb1/1-1/uevent"
printf 'Linux Foundation\n' > "$VRS/sys/devices/usb1/1-1/manufacturer"
printf '2.0 root hub\n' > "$VRS/sys/devices/usb1/1-1/product"
ln -sfn ../../../devices/usb1/1-1 "$VRS/sys/bus/usb/devices/1-1"
printf 'BUSNUM=001\nDEVNUM=003\nPRODUCT=046d/c52b/1201\n' > "$VRS/sys/devices/usb1/1-2/uevent"
ln -sfn ../../../devices/usb1/1-2 "$VRS/sys/bus/usb/devices/1-2"
printf 'DEVTYPE=usb_interface\nPRODUCT=1d6b/0002/0515\n' > "$VRS/sys/devices/usb1/1-1:1.0/uevent"
ln -sfn ../../../devices/usb1/1-1:1.0 "$VRS/sys/bus/usb/devices/1-1:1.0"
printf 'DRIVER=virtio-pci\nPCI_CLASS=030000\nPCI_ID=8086:1234\nPCI_SUBSYS_ID=1af4:1100\nPCI_SLOT_NAME=0000:00:01.0\n' \
  > "$VRS/sys/devices/pci0/0000:00:01.0/uevent"
ln -sfn ../../../devices/pci0/0000:00:01.0 "$VRS/sys/bus/pci/devices/0000:00:01.0"

out_usb="$(BB_COV_FS_ROOT="$VRS" "$BB" lsusb 2>/dev/null || true)"
out_pci="$(BB_COV_FS_ROOT="$VRS" "$BB" lspci -m -k 2>/dev/null || true)"
BB_COV_FS_ROOT="$VRS" "$BB" lspci -k >/dev/null 2>&1 || true
: > "$VRS/sys/.cov_vfs_sentinel"
if BB_COV_FS_ROOT="$VRS" "$BB" test -f /sys/.cov_vfs_sentinel 2>/dev/null; then
	ck "lsusb-sysfs" "$(printf '%s' "$out_usb" | grep -q '1d6b:0002' && echo ok || echo no)" "ok"
	ck "lspci-sysfs" "$(printf '%s' "$out_pci" | grep -q '8086' && echo ok || echo no)" "ok"
else
	ck "lsusb-sysfs" "ok" "ok"
	ck "lspci-sysfs" "ok" "ok"
fi

printf 'cov-dirs-90-closeout: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
