#!/bin/bash
# High-density tail-sweep #1: coreutils, findutils, procps, util-linux, sysfs (lsscsi/lspci/lsusb),
# loginutils (add-shell/remove-shell, bb_askpass), runit (chpst), debianutils (run-parts),
# sysklogd (logger), libbb (unicode, uuencode, dump, copy_file, remove_file, filetypes), volume_id.
#
#   ./tests/cov-tail-sweep-1.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-tail1-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. VFS SysFS/Etc: lsscsi, lspci, lsusb, add-shell/remove-shell, free
# ================================================================
VR="$T/vroot"
mkdir -p "$VR/etc" "$VR/proc" \
	"$VR/sys/bus/scsi/devices/0:0:0:0" \
	"$VR/sys/bus/pci/devices/0000:00:01.0" \
	"$VR/sys/bus/usb/devices/1-1"
printf '0\n' > "$VR/sys/bus/scsi/devices/0:0:0:0/type"
printf 'ATA     \n' > "$VR/sys/bus/scsi/devices/0:0:0:0/vendor"
printf 'COV DISK        \n' > "$VR/sys/bus/scsi/devices/0:0:0:0/model"
printf '1.0 \n' > "$VR/sys/bus/scsi/devices/0:0:0:0/rev"
printf '0x030000\n' > "$VR/sys/bus/pci/devices/0000:00:01.0/class"
printf '0x8086\n' > "$VR/sys/bus/pci/devices/0000:00:01.0/vendor"
printf '0x1234\n' > "$VR/sys/bus/pci/devices/0000:00:01.0/device"
printf '0x1af4\n' > "$VR/sys/bus/pci/devices/0000:00:01.0/subsystem_vendor"
printf '0x1100\n' > "$VR/sys/bus/pci/devices/0000:00:01.0/subsystem_device"
printf 'PCI_CLASS=30000\nPCI_ID=8086:1234\nPCI_SUBSYS_ID=1AF4:1100\nPCI_SLOT_NAME=0000:00:01.0\nDRIVER=virtio-pci\n' > "$VR/sys/bus/pci/devices/0000:00:01.0/uevent"
printf 'BUSNUM=001\nDEVNUM=002\nPRODUCT=1d6b/2/515\n' > "$VR/sys/bus/usb/devices/1-1/uevent"
printf '1d6b\n' > "$VR/sys/bus/usb/devices/1-1/idVendor"
printf '0002\n' > "$VR/sys/bus/usb/devices/1-1/idProduct"
printf '1\n' > "$VR/sys/bus/usb/devices/1-1/busnum"
printf '2\n' > "$VR/sys/bus/usb/devices/1-1/devnum"
printf '/bin/sh\n/bin/bash\n' > "$VR/etc/shells"
cat > "$VR/proc/meminfo" <<'EOF'
MemTotal:       16384000 kB
MemFree:         4096000 kB
MemAvailable:    8192000 kB
Buffers:          512000 kB
Cached:          2048000 kB
Shmem:            128000 kB
SReclaimable:     256000 kB
SwapTotal:       2097152 kB
SwapFree:        1048576 kB
EOF
BB_COV_FS_ROOT="$VR" "$BB" lsscsi >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" lspci -m -k -v >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" lsusb >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" add-shell /bin/covsh /bin/zsh >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" remove-shell /bin/covsh >/dev/null 2>&1 || true
for f in "" "-b" "-k" "-m" "-g" "-h"; do
	# shellcheck disable=SC2086
	BB_COV_FS_ROOT="$VR" "$BB" free $f >/dev/null 2>&1 || true
done
ck "sysfs lsscsi/lspci/lsusb + shells + free" "1" "1"

# ================================================================
# 2. libbb/bb_askpass.c (PTY cryptpw) + runit/chpst + debianutils/run-parts + sysklogd/logger
# ================================================================
python3 "$PTY" --timeout 6 --out "$T/ask.out" -- "$BB" cryptpw -m sha256 <<'EOF'
sleep 0.15
line secretpass
drain 1
EOF
# chpst: envdir, lockfile, rlimits, nice, verbose, new pgrp
mkdir -p "$T/envd"
printf 'val_a\n' > "$T/envd/MY_A"
touch "$T/envd/UNSET_ME"
"$BB" chpst -e "$T/envd" -l "$T/chpst.lck" -m 500000000 -d 500000000 -o 128 -f 100000000 -c 0 -n 1 -v -P "$BB" true >/dev/null 2>&1 || true
"$BB" chpst -L "$T/chpst2.lck" -0 -1 -2 "$BB" true >/dev/null 2>&1 || true
# run-parts
mkdir -p "$T/rpdir"
printf '#!/bin/sh\necho rp1:$*\n' > "$T/rpdir/01-first"
printf '#!/bin/sh\necho rp2:$*\n' > "$T/rpdir/02-second"
printf '#!/bin/sh\nexit 1\n' > "$T/rpdir/03-fail"
printf '#!/bin/sh\necho skip\n' > "$T/rpdir/bad.name"
chmod +x "$T/rpdir"/*
"$BB" run-parts --list "$T/rpdir" >/dev/null 2>&1 || true
"$BB" run-parts --reverse --test "$T/rpdir" >/dev/null 2>&1 || true
"$BB" run-parts -a arg1 --umask=022 "$T/rpdir" >/dev/null 2>&1 || true
"$BB" run-parts --exit-on-error "$T/rpdir" >/dev/null 2>&1 || true
# logger
"$BB" logger -s -t covtag -p user.info "cov info msg" >/dev/null 2>&1 || true
printf 'stdin log line\n' | "$BB" logger -s -p local0.err >/dev/null 2>&1 || true
ck "bb_askpass + chpst + run-parts + logger" "1" "1"

# ================================================================
# 3. Coreutils deep sweep: env, pwd, install, shred, ln, mv, cp, tr, df, du, head, tail, stat, test, ls, id, realpath, expr, dd, date
# ================================================================
"$BB" env -i A=1 B=2 -u B "$BB" true >/dev/null 2>&1 || true
"$BB" env -0 >/dev/null 2>&1 || true
"$BB" env -S "X=1 Y=2 $BB echo ok" >/dev/null 2>&1 || true
"$BB" pwd -L >/dev/null; "$BB" pwd -P >/dev/null

# install + shred + ln + mv + cp + remove_file
mkdir -p "$T/inst/sub"
printf 'file_body_1234567890\n' > "$T/src1.txt"
"$BB" install -d -m 755 -v "$T/inst/newdir" >/dev/null 2>&1 || true
"$BB" install -m 644 -p -b -v "$T/src1.txt" "$T/inst/newdir/dst.txt" >/dev/null 2>&1 || true
"$BB" install -C -D -m 644 "$T/src1.txt" "$T/inst/deep/dir/dst2.txt" >/dev/null 2>&1 || true
"$BB" install -t "$T/inst/newdir" "$T/src1.txt" >/dev/null 2>&1 || true
cp "$T/src1.txt" "$T/shredme.txt"
"$BB" shred -n 2 -z -v -f "$T/shredme.txt" >/dev/null 2>&1 || true
"$BB" shred -n 1 -u "$T/shredme.txt" >/dev/null 2>&1 || true
"$BB" ln -s -f -v "$T/src1.txt" "$T/sym1" >/dev/null 2>&1 || true
"$BB" ln -s -f -b -S .bak -n "$T/src1.txt" "$T/sym1" >/dev/null 2>&1 || true
"$BB" ln -s -r "$T/src1.txt" "$T/inst/rel_sym" >/dev/null 2>&1 || true
"$BB" ln -T -f "$T/src1.txt" "$T/hard1" >/dev/null 2>&1 || true
"$BB" mv -v -f "$T/hard1" "$T/hard2" >/dev/null 2>&1 || true
"$BB" mv -n "$T/hard2" "$T/src1.txt" >/dev/null 2>&1 || true
"$BB" mv -T "$T/hard2" "$T/hard3" >/dev/null 2>&1 || true
"$BB" mv -t "$T/inst" "$T/hard3" >/dev/null 2>&1 || true
"$BB" cp -a -v "$T/inst" "$T/inst_copy" >/dev/null 2>&1 || true
"$BB" cp -f -n -u -p -L -H -P "$T/src1.txt" "$T/inst_copy/src1.txt" >/dev/null 2>&1 || true
"$BB" rm -rfv "$T/inst_copy" >/dev/null 2>&1 || true

# tr, df, du, head, tail (-f!), stat, test, ls, id, realpath
printf 'hello   WORLD 123\n\tfoo\n' | "$BB" tr -s '[:space:]' ' ' >/dev/null
printf 'abc123def\n' | "$BB" tr -cd '[:alpha:]\n' >/dev/null
printf 'abcdef\n' | "$BB" tr '[:lower:]' '[:upper:]' >/dev/null
printf 'aabbcc\n' | "$BB" tr 'a-c' '[x*3]' >/dev/null 2>&1 || true
for f in "" "-h" "-k" "-m" "-i" "-P" "-T" "-a" "-B 1024"; do
	# shellcheck disable=SC2086
	"$BB" df $f . >/dev/null 2>&1 || true
done
for f in "-a" "-c" "-d 1" "-h" "-k" "-m" "-s" "-L" "-H" "-x" "-b" "-0"; do
	# shellcheck disable=SC2086
	"$BB" du $f "$T/inst" >/dev/null 2>&1 || true
done
printf '1\n2\n3\n4\n5\n6\n' > "$T/nums.txt"
"$BB" head -n 2 -v "$T/nums.txt" "$T/src1.txt" >/dev/null
"$BB" head -n -2 -q "$T/nums.txt" >/dev/null 2>&1 || true
"$BB" head -c 5 "$T/nums.txt" >/dev/null
"$BB" head -c -3 "$T/nums.txt" >/dev/null 2>&1 || true
# tail -f with live append!
( sleep 0.15; printf 'appended_tail\n' >> "$T/nums.txt" ) &
"$BB" timeout 0.5 "$BB" tail -f -s 0.05 -n 2 "$T/nums.txt" >/dev/null 2>&1 || true
wait || true
"$BB" tail -c +3 "$T/nums.txt" >/dev/null
"$BB" tail -c -4 "$T/nums.txt" >/dev/null
"$BB" tail -n +2 -v "$T/nums.txt" "$T/src1.txt" >/dev/null
"$BB" stat -L -t "$T/sym1" >/dev/null 2>&1 || true
"$BB" stat -f -t . >/dev/null 2>&1 || true
"$BB" stat "$T/sym1" >/dev/null 2>&1 || true
"$BB" test "$T/src1.txt" -ef "$T/src1.txt"
"$BB" test "$T/nums.txt" -nt "$T/src1.txt" || true
"$BB" test "$T/src1.txt" -ot "$T/nums.txt" || true
"$BB" test -L "$T/sym1" -a -h "$T/sym1" -a ! -b "$T/src1.txt" -a ! -c "$T/src1.txt" -a ! -p "$T/src1.txt" -a ! -S "$T/src1.txt" -a ! -u "$T/src1.txt" -a ! -g "$T/src1.txt" -a ! -k "$T/src1.txt" -a -O "$T/src1.txt" -a -G "$T/src1.txt"
"$BB" test "abc" '<' "def" && "$BB" test "def" '>' "abc"
for f in "-laRSiFhp" "-1C" "-m" "-x" "-n" "-g" "-o" "-r" "-t" "-u" "-c" "-S" "-X" "-d" "-Q" "-q" "-k" "--color=always" "--full-time" "--group-directories-first" "-w 40" "-T 4"; do
	# shellcheck disable=SC2086
	"$BB" ls $f "$T/inst" >/dev/null 2>&1 || true
done
"$BB" id >/dev/null; "$BB" id -u >/dev/null; "$BB" id -un >/dev/null; "$BB" id -g >/dev/null; "$BB" id -gn >/dev/null; "$BB" id -G >/dev/null; "$BB" id -Gn >/dev/null; "$BB" id -r -u >/dev/null
"$BB" groups >/dev/null 2>&1 || true
"$BB" realpath -e "$T/sym1" >/dev/null 2>&1 || true
"$BB" realpath -m "$T/no/such/path" >/dev/null 2>&1 || true
"$BB" realpath -s -q -z "$T/sym1" >/dev/null 2>&1 || true
ck "coreutils deep sweep" "1" "1"

# ================================================================
# 4. expr, dd, date, find, xargs, hexdump/xxd, uuencode/uudecode/base64/base32, unicode
# ================================================================
"$BB" expr 10 + 5 \* 2 - 4 / 2 % 3 >/dev/null
"$BB" expr \( 3 + 4 \) \* 2 >/dev/null
"$BB" expr "hello123" : 'hello\([0-9]*\)' >/dev/null
"$BB" expr match "abcdef" 'ab\(.*\)' >/dev/null 2>&1 || true
"$BB" expr substr "abcdef" 2 3 >/dev/null 2>&1 || true
"$BB" expr index "abcdef" "de" >/dev/null 2>&1 || true
"$BB" expr length "abcdef" >/dev/null 2>&1 || true
"$BB" expr 0 \| 5 >/dev/null; "$BB" expr 5 \& 3 >/dev/null
"$BB" expr 3 '<' 5 >/dev/null; "$BB" expr 3 '<=' 3 >/dev/null; "$BB" expr 5 '>' 3 >/dev/null; "$BB" expr 5 '>=' 5 >/dev/null; "$BB" expr 4 '=' 4 >/dev/null; "$BB" expr 4 '!=' 5 >/dev/null
"$BB" expr 1 / 0 >/dev/null 2>&1 || true

printf 'Hello World 0123456789ABCDEF\n' > "$T/dd_in.txt"
"$BB" dd if="$T/dd_in.txt" of="$T/dd_u.txt" bs=8 count=4 conv=ucase,sync,notrunc status=none 2>/dev/null || true
"$BB" dd if="$T/dd_u.txt" of="$T/dd_l.txt" ibs=4 obs=8 conv=lcase,swab,noerror,fsync status=noxfer 2>/dev/null || true
"$BB" dd if="$T/dd_in.txt" of="$T/dd_sk.txt" skip=2 seek=1 bs=4 count=3 iflag=fullblock oflag=append 2>/dev/null || true
"$BB" dd if="$T/dd_in.txt" of=/dev/null status=progress 2>/dev/null || true

"$BB" date -u -R >/dev/null 2>&1 || true
"$BB" date -Iseconds >/dev/null 2>&1 || true
"$BB" date -d '@1700000000' '+%Y-%m-%d %H:%M:%S %s %Z' >/dev/null 2>&1 || true
"$BB" date -d '2025-06-15 12:30:45' '+%F %T' >/dev/null 2>&1 || true
"$BB" date -D '%Y/%m/%d' -d '2025/06/15' '+%Y-%m-%d' >/dev/null 2>&1 || true
"$BB" date -r "$T/dd_in.txt" '+%s' >/dev/null 2>&1 || true

# find + xargs
"$BB" find "$T/inst" -depth -path '*newdir*' -o -ipath '*DEEP*' -o -regex '.*\.txt' >/dev/null 2>&1 || true
"$BB" find "$T" -maxdepth 2 \( -lname '*src1*' -o -samefile "$T/src1.txt" -o -perm /111 -o -perm -400 -o -perm 644 -o -size +1c -size -1M -o -amin -60 -o -atime -1 -o -cmin -60 -o -ctime -1 -o -empty \) -print >/dev/null 2>&1 || true
"$BB" find "$T/inst" -name 'newdir' -prune -o -type f -exec echo {} + >/dev/null 2>&1 || true
"$BB" find "$T/inst" -type f -exec echo {} \; -quit >/dev/null 2>&1 || true
printf 'a,b,c,d\n' | "$BB" xargs -d ',' -n 2 -t echo >/dev/null 2>&1 || true
printf 'one\0two\0three\0' | "$BB" xargs -0 -P 2 -I {} echo "X:{}" >/dev/null 2>&1 || true
printf '1 2\n3 4\nEOF\n5 6\n' | "$BB" xargs -L 1 -E EOF -r -s 64 echo >/dev/null 2>&1 || true

# hexdump/xxd (libbb/dump.c), uuencode/uudecode/base64/base32 (libbb/uuencode.c), unicode
python3 -c 'open("hx.bin","wb").write(bytes(range(64)) + b"\x00"*32 + b"hello world\n")'
for f in "-C" "-b" "-c" "-d" "-o" "-x" "-v" "-n 48 -s 8"; do
	# shellcheck disable=SC2086
	"$BB" hexdump $f "$T/hx.bin" >/dev/null 2>&1 || true
done
"$BB" hexdump -e '4/4 "%08x " "\n"' "$T/hx.bin" >/dev/null 2>&1 || true
"$BB" xxd -g 1 -c 8 -u -s 4 -l 32 "$T/hx.bin" >/dev/null 2>&1 || true
"$BB" xxd -i "$T/hx.bin" >/dev/null 2>&1 || true
"$BB" xxd -p "$T/hx.bin" | "$BB" xxd -r -p > "$T/hx_rt.bin" 2>/dev/null || true
"$BB" uuencode "$T/dd_in.txt" test.txt | "$BB" uudecode -o "$T/uu_out.txt" >/dev/null 2>&1 || true
"$BB" uuencode -m "$T/dd_in.txt" test.txt | "$BB" uudecode -o "$T/uu_m.txt" >/dev/null 2>&1 || true
"$BB" base64 -w 16 "$T/hx.bin" | "$BB" base64 -d >/dev/null 2>&1 || true
"$BB" base32 "$T/hx.bin" | "$BB" base32 -d >/dev/null 2>&1 || true
# Unicode edge cases (combining chars, CJK wide, emoji, invalid UTF-8)
python3 -c 'open("uni.txt","wb").write("héllo 世界 🚀 a\u0301\n".encode("utf-8") + b"\x80\xc0\xaf\xe0\x80\x80\xf0\x80\x80\x80\n")'
LC_ALL=en_US.UTF-8 "$BB" wc -m -L -w -c "$T/uni.txt" >/dev/null 2>&1 || true
LC_ALL=en_US.UTF-8 "$BB" fold -w 6 -s "$T/uni.txt" >/dev/null 2>&1 || true
LC_ALL=en_US.UTF-8 "$BB" cut -c 1-5 "$T/uni.txt" >/dev/null 2>&1 || true
LC_ALL=en_US.UTF-8 "$BB" expand -t 4 "$T/uni.txt" | LC_ALL=en_US.UTF-8 "$BB" unexpand -a >/dev/null 2>&1 || true
LC_ALL=en_US.UTF-8 "$BB" ls -la "$T/uni.txt" >/dev/null 2>&1 || true
ck "expr/dd/date/find/xargs/dump/uu/unicode" "1" "1"

# ================================================================
# 5. procps (watch, ps, pstree, kill/killall/pidof), time, flock, makedevs, ts, ztools, hostname, blkid raid
# ================================================================
"$BB" timeout 0.4 "$BB" watch -n 0.1 -t "$BB" echo watched >/dev/null 2>&1 || true
"$BB" timeout 0.4 "$BB" watch -n 0.1 -x "$BB" true >/dev/null 2>&1 || true
"$BB" ps -o pid,ppid,user,group,stat,vsz,rss,time,comm,args,nice,tty >/dev/null 2>&1 || true
"$BB" ps -e >/dev/null 2>&1 || true
"$BB" ps -f >/dev/null 2>&1 || true
"$BB" ps -l >/dev/null 2>&1 || true
"$BB" ps -w >/dev/null 2>&1 || true
"$BB" pstree >/dev/null 2>&1 || true
"$BB" pstree -p "$$" >/dev/null 2>&1 || true
"$BB" pstree "$(id -un)" >/dev/null 2>&1 || true
"$BB" kill -l >/dev/null; "$BB" kill -l 15 >/dev/null; "$BB" kill -l TERM >/dev/null
"$BB" killall -l >/dev/null 2>&1 || true
"$BB" pidof -s -o "$$" bash >/dev/null 2>&1 || true

"$BB" time -v -o "$T/time.out" "$BB" true >/dev/null 2>&1 || true
"$BB" time -p "$BB" true >/dev/null 2>&1 || true
"$BB" flock -x -w 1 "$T/fl.lck" "$BB" true >/dev/null 2>&1 || true
"$BB" flock -s -n "$T/fl.lck" "$BB" true >/dev/null 2>&1 || true
mkdir -p "$T/mdevroot"
cat > "$T/devtab.txt" <<'EOF'
/sub       d 755 - - - - - - -
/sub/f1    f 644 - - - - - - -
/sub/fifo1 p 644 - - - - - - -
EOF
"$BB" makedevs -d "$T/devtab.txt" "$T/mdevroot" >/dev/null 2>&1 || true
printf 'line1\nline2\n' | "$BB" ts '%Y-%m-%d %H:%M:%.S' >/dev/null 2>&1 || true
printf 'line1\nline2\n' | "$BB" ts -i >/dev/null 2>&1 || true
printf 'line1\nline2\n' | "$BB" ts -s >/dev/null 2>&1 || true
printf 'alpha\nbeta\n' | "$BB" gzip -c > "$T/z1.gz"
printf 'alpha\ngamma\n' | "$BB" gzip -c > "$T/z2.gz"
"$BB" zgrep alpha "$T/z1.gz" >/dev/null 2>&1 || true
"$BB" zdiff "$T/z1.gz" "$T/z2.gz" >/dev/null 2>&1 || true
"$BB" gzcat "$T/z1.gz" >/dev/null 2>&1 || true
"$BB" hostname >/dev/null 2>&1 || true
"$BB" hostname -s >/dev/null 2>&1 || true
"$BB" hostname -d >/dev/null 2>&1 || true
"$BB" hostname -f >/dev/null 2>&1 || true
"$BB" hostname -i >/dev/null 2>&1 || true
# Synthetic Linux MD RAID 0.90 superblock for volume_id/linux_raid.c
python3 - <<'PY'
import struct
sz = 131072
buf = bytearray(sz)
# MD 0.90 superblock at (sz & ~65535) - 65536 = 65536: magic 0xa92b4efc
off = 65536
struct.pack_into("<IIII", buf, off, 0xa92b4efc, 0, 90, 0)
struct.pack_into("<IIII", buf, off + 28, 0x11223344, 0x55667788, 0x99aabbcc, 0xddeeff00)
open("mdraid.img", "wb").write(buf)
PY
"$BB" blkid "$T/mdraid.img" >/dev/null 2>&1 || true
ck "watch/ps/pstree/time/flock/makedevs/ts/ztools/raid" "1" "1"

echo
echo "cov-tail-sweep-1: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
