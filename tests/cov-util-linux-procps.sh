#!/bin/bash
# Coverage driver for util-linux/ and procps/.
#
#   ./tests/cov-util-linux-procps.sh [dist/darwin-arm64/bin/busybox]
#
# Same shape as tests/cov-archival-coreutils.sh: this is a sweep over flags no
# existing suite runs, not a conformance test.  A snippet that dies on a signal is
# a real crash and fails the suite; a snippet that merely prints an error is doing
# its job (the error branch is code too).
#
# Two things worth knowing before editing:
#   * a handful of util-linux applets are pruned from the Darwin build
#     (chrt, ionice, taskset, mkswap, mdev, -see prune/darwin-off.txt), so they are
#     exercised through the "applet not found" path here rather than pretended to;
#   * anything that can block forever (top, watch, nmeter, more) is bounded by our
#     own `timeout`, never by a bare sleep - an orphan holding the capture open
#     hangs the whole coverage run and looks exactly like a broken test.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
cleanup() {
	pkill -f "$T/" >/dev/null 2>&1 || true
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SIGNALS=0

ck() { # ck <name> <want> <got>
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-34s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() { # x <snippet> - run for coverage; only a crash is a failure
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	(
		eval "$snip"
	) </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# ---------------------------------------------------------------- fixtures
printf 'alpha\nbeta\ngamma\n' > f1.txt
printf 'a\tb\nc\td\n' > tab.txt
seq 1 100 > nums.txt
mkdir -p sub/deeper
printf 'x\n' > sub/keep.txt

# A 1 MiB image with a real MBR: one primary FAT16 partition starting at LBA 2048.
# fdisk only reads it, never writes it (CONFIG_FEATURE_FDISK_WRITABLE=n on Darwin).
python3 - "$T/mbr.img" <<'PY'
import struct, sys
size = 1 << 20
img = bytearray(size)
# partition entry 1 at offset 446
img[446:462] = struct.pack('<B3sB3sII', 0x80, b'\x01\x01\x00', 0x0e, b'\xfe\xff\xff', 2048, 1024)
img[510:512] = b'\x55\xaa'
open(sys.argv[1], 'wb').write(bytes(img))
PY
# A GPT-ish image: protective MBR plus the "EFI PART" header at LBA 1.
python3 - "$T/gpt.img" <<'PY'
import struct, sys
img = bytearray(1 << 20)
img[446:462] = struct.pack('<B3sB3sII', 0x00, b'\x00\x02\x00', 0xee, b'\xff\xff\xff', 1, 2047)
img[510:512] = b'\x55\xaa'
img[512:520] = b'EFI PART'
open(sys.argv[1], 'wb').write(bytes(img))
PY

# ---------------------------------------------------------------- util-linux
x "$BB cal"
x "$BB cal 2 2024"
x "$BB cal -y"
x "$BB cal -y 1970"
x "$BB cal -h"
x "$BB cal -3"
x "$BB cal -s 2 2024"
x "$BB cal -m"
x "$BB cal 13 2024"
x "$BB getopt ab: -a -b x"
x "$BB getopt -o ab: -- -a -b x"
x "$BB getopt -l alpha,beta: -o '' -- --alpha --beta=v"
x "$BB getopt -q -o a -- -z 2>/dev/null"
x "$BB getopt -Q -o a -- -a"
x "$BB getopt -u -o a -- -a"
x "$BB getopt -s bash -o a -- -a"
x "$BB getopt -n prog -o a,b -- -a"
x "$BB getopt -T"
x "$BB getopt -a -l foo -- -foo"
x "$BB rev f1.txt"
x "$BB rev -0 f1.txt"
x "$BB setconsole 2>/dev/null"
x "$BB fgconsole"
x "$BB chvt 1"
x "$BB deallocvt 1"
x "$BB setkeycodes 00 01"
x "$BB fbset"
x "$BB rtcwake -m disable"
x "$BB hwclock -r"
x "$BB hwclock -w"
x "$BB swapon -a"
x "$BB swapoff -a"
x "$BB floppy 2>/dev/null"
x "$BB fdformat /dev/null"
x "$BB setenforce 2>/dev/null"
x "$BB mkswap /dev/null"
x "$BB blkid"
x "$BB blkid /dev/null"
x "$BB blkid mbr.img"
x "$BB mdev -s"
x "$BB mount"
x "$BB mount -a 2>/dev/null"
x "$BB mount -t nosuchfs /dev/null /tmp"
x "$BB umount /nonexistent"
x "$BB mountpoint ."
x "$BB mountpoint /nope"
x "$BB mountpoint -q ."
x "$BB flock -n /dev/null true"
x "$BB flock -s /dev/null true"
x "$BB flock -x /dev/null true"
x "$BB flock -u 9 9>/dev/null"
x "$BB flock -n -w 1 lockfile -c true"
x "$BB flock lockfile $BB true"
x "$BB flock -x lockfile $BB sh -c 'exit 3'"
x "$BB setsid $BB true"
x "$BB setsid -w $BB true"
x "$BB setsid -c $BB true"
x "$BB script -q -c 'true' typescript.out"
x "$BB script -q -a -c 'true' typescript.out"
x "$BB script -q -t -c 'true' typescript.out"
x "$BB scriptreplay -t timing.out typescript.out"
x "$BB more f1.txt"
x "$BB more +2 f1.txt"
x "$BB more -2 f1.txt"
x "$BB hexdump -C f1.txt"
x "$BB hexdump -b f1.txt"
x "$BB hexdump -c f1.txt"
x "$BB hexdump -d f1.txt"
x "$BB hexdump -o f1.txt"
x "$BB hexdump -x f1.txt"
x "$BB hexdump -v -e '1/1 \"%02X \"' f1.txt"
x "$BB hexdump -s 2 -n 3 -C f1.txt"
x "$BB fallocate -l 8192 fal.bin"
x "$BB fallocate -o 4096 -l 4096 fal.bin"
x "$BB fallocate -d fal.bin"
x "$BB fallocate -l 1K -o 1K k2.bin"
x "$BB rename f1.txt f1renamed.txt"
x "$BB rename f1 f2 f1renamed.txt"
x "$BB cal 2>/dev/null | $BB swapoff 2>/dev/null"
x "$BB fdisk -l"
x "$BB fdisk -l mbr.img"
x "$BB fdisk -l gpt.img"
x "$BB fdisk -s mbr.img"
x "$BB fdisk -u -l mbr.img"
x "$BB fdisk -b 2048 -l mbr.img"
x "$BB fdisk -C 10 -H 4 -S 32 -l mbr.img"
x "$BB fdisk -t dos -l gpt.img"
x "$BB fdisk -l /dev/null"
x "$BB fdisk -l nosuchfile"
x "$BB fdformat -n /dev/null"
x "$BB makedevs -d 'dir d 755 0 0 0 -' mdevt 2>/dev/null"
x "$BB chroot . $BB true 2>/dev/null"
x "$BB chroot . /nonexistent"
x "$BB chpst -u nobody true 2>/dev/null"
x "$BB envdir . $BB true"
x "$BB envuidgid nobody $BB true"
x "$BB setuidgid nobody $BB true"
# 1 MB left FreeBSD's malloc no room to start (SIGABRT before main)
x "$BB softlimit -m 64000000 $BB true"
x "$BB bootchartd 2>/dev/null"
x "$BB readahead f1.txt"
x "$BB setsid $BB readahead -f f1.txt"
x "$BB fsync f1.txt"

# ---------------------------------------------------------------- procps
x "$BB ps"
x "$BB ps -o pid,ppid,user,comm,args,vsz,rss,stat"
x "$BB ps -o pid=,comm="
x "$BB ps -o badcolumn"
x "$BB ps -T"
x "$BB ps -o args,stat,time,ni"
x "$BB ps -o tty=TTY"
x "$BB top -b -n 1"
x "$BB top -b -n 1 -d 1"
x "$BB top -b -n 2 -d 0.1"
x "$BB timeout 5 $BB top -b -m -n 1"   # -m alone never ends (no -n)
x "$BB top -b -H -n 1"
x "$BB timeout 1 $BB top -b -n 1"
x "$BB uptime"
x "$BB free"
x "$BB free -m"
x "$BB free -k"
x "$BB free -g"
x "$BB free -t"
x "$BB vmstat"
x "$BB vmstat 1 2"
x "$BB vmstat -n 1 1"
x "$BB vmstat -w"
x "$BB mpstat"
x "$BB mpstat -A"
x "$BB mpstat -u -P ALL 1 1"
x "$BB mpstat 1 1"
x "$BB iostat"
x "$BB iostat -c"
x "$BB iostat -d"
x "$BB iostat -t -z -k"
x "$BB iostat -m 1 1"
x "$BB timeout 1 $BB nmeter '%c %m' 2>/dev/null"
x "$BB timeout 1 $BB nmeter '%c'"
x "$BB pidof sh"
x "$BB pidof -s sh"
x "$BB pidof -o 1 sh"
x "$BB pidof nosuchprocessname"
x "$BB pstree"
x "$BB pstree -p"
x "$BB pstree -p 1"
x "$BB pstree $(id -un)"
x "$BB pstree 999999"
x "$BB pgrep sh"
x "$BB pgrep -l sh"
x "$BB pgrep -a sh"
x "$BB pgrep -f sh"
x "$BB pgrep -n sh"
x "$BB pgrep -o sh"
x "$BB pgrep -v sh"
x "$BB pgrep -x sh"
x "$BB pgrep -s 0"
x "$BB pgrep -P 1 sh"
x "$BB pgrep -l nosuchprocessname"
x "$BB lsof"
x "$BB lsof 2>/dev/null | $BB head -5"
x "$BB pwdx $$"
x "$BB pwdx 1"
x "$BB pwdx 999999"
x "$BB fuser /dev/null"
x "$BB fuser -m ."
x "$BB fuser -s /dev/null"
x "$BB fuser -4 /dev/null"
x "$BB fuser 22/tcp"
# watch never exits on its own: our timeout sends the SIGTERM, and the rc=143 it
# leaves behind is normal (see the signal filter in x()).
x "$BB timeout 1 $BB watch -n 1 -t true"
x "$BB timeout 1 $BB watch -n 0.1 $BB true"
x "$BB timeout 1 $BB watch -n 0.1 -c true"
x "$BB watch --help"

# a child of our own to point the process tools at
"$BB" sleep 30 >/dev/null 2>&1 &
CHILD=$!
sleep 0.2
x "$BB pgrep -l 'sleep'"
x "$BB pgrep -f \"$BB sleep 30\""
x "$BB pgrep -P $$ sleep"
x "$BB ps -o pid,pid,args | $BB grep -c sleep"
x "$BB pstree -p $CHILD"
x "$BB pwdx $CHILD"
x "$BB lsof -p $CHILD 2>/dev/null"
x "$BB renice -n 1 -p $CHILD"
x "$BB renice 0 -p $CHILD"
x "$BB renice 0 -g $CHILD"
# NEVER run `renice -u $(id -un)` — it alters priority of every user process on the host.
x "$BB renice -n 0 $CHILD"
# -f: run as "busybox sleep", the child's process name (Linux comm) is busybox
ck "child is listed by pgrep" "1" "$("$BB" pgrep -f -P $$ 'sleep 30' | "$BB" wc -l | tr -d ' ')"
x "$BB kill -0 $CHILD"
x "$BB kill -CONT $CHILD"
x "$BB killall -q nosuchprocessname"
# NEVER run `killall5 -0` (or any live signal): killall5 calls kill(-1, SIGSTOP)
# which suspends EVERY process owned by the current user on macOS (Finder, Dock,
# WindowServer agents, Terminal, pi, agy) and can freeze/crash the desktop session!
x "$BB killall5 --help"
x "$BB killall5 -NOSUCHSIG"
x "$BB pkill -q nosuchprocessname"
x "$BB pkill -0 -P $$ sleep"
x "$BB kill -TERM $CHILD"
{ wait $CHILD; } 2>/dev/null
ck "kill -TERM ended the child" "1" "$("$BB" kill -0 $CHILD 2>/dev/null; echo $?)"

# process-tool error paths
x "$BB kill -9 999999"
x "$BB kill nosuchpid"
x "$BB renice 0 -p 999999"
x "$BB pstree 999999"
x "$BB pwdx 999999"
x "$BB pgrep -P 999999 sleep"

echo
echo "cov-util-linux-procps: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
