#!/bin/bash
# Breadth sweep: every applet in the binary is invoked three ways - no argument,
# --help, and an unknown option - from a scratch directory, each under a hard
# timeout.
#
#   ./tests/cov-applet-sweep.sh [dist/darwin-arm64/bin/busybox]
#
# Why this is worth its own file: a build with 300+ applets has 300+ getopt32
# tables, usage paths and "invalid option" branches, and none of the targeted
# suites touches most of them. This sweep walks all of them for a couple of
# thousand lines of cheap coverage, and it is the only place that notices an
# applet that crashes on empty input.
#
# Safety rules, because this pokes every applet:
#   * the cwd is a fresh mktemp -d, so nothing here can touch the caller's tree;
#   * anything that could block (daemons, editors, pagers, logins) is in DENY and
#     is simply not run - a hang would cost more than the lines are worth;
#   * anything that could write to a device or reformat a filesystem is in DENY
#     for the same reason;
#   * every invocation gets timeout 2 and stdin from /dev/null.
#
# A crash (SIGSEGV/SIGBUS/SIGABRT) is reported and fails the suite; an applet
# that merely exits non-zero is doing exactly what it should with bad input.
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
RUNS=0
SIGNALS=0
SKIPPED=0

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

# Applets not to poke: daemons that block or bind privileged ports, editors and
# pagers that want a terminal, logins that want a password, and anything that
# writes to a device or a filesystem.
DENY="
init linuxrc halt poweroff reboot shutdown
inetd telnetd ftpd httpd fakeidentd tftpd udpsvd tcpsvd
syslogd klogd logread runsvdir getty login sulogin su passwd chpasswd
adduser addgroup deluser add-shell remove-shell vlock
vi less more ed hexedit man watch top nmeter microcom chat ts script
mount umount swapon swapoff mdev mkswap mkfs.minix mkfs.vfat fsck
fdisk fdformat mke2fs tune2fs blkid swaplabel fsck.ext2
hctosys hwclock rtcwake setconsole setkeycodes chvt deallocvt openvt fgconsole
devmem i2cdetect i2cget i2cset klogd lpd lpq lpr lp
nologin start-stop-daemon bootchartd resume run-init nuke minips
ssl_server rdate ping ping6 traceroute nc tftp telnet ftpget ftpput wget
cat dd tee sh ash hush lua sqlite bc dc awk sed replace writefile
rm rm -rf mv cp ln install chmod chown chgrp mkdir rmdir truncate shred
"

denied() {
	case " $(echo $DENY) " in
	*" $1 "*) return 0 ;;
	esac
	return 1
}

# one_sweep <applet> : run the three probes, count a crash
one_sweep() {
	local a="$1"
	denied "$a" && { SKIPPED=$((SKIPPED + 1)); return 0; }
	local probe rc
	for probe in "" "--help" "-Zbogus-option"; do
		RUNS=$((RUNS + 1))
		# shellcheck disable=SC2086
		"$BB" timeout 2 "$BB" $a $probe </dev/null >/dev/null 2>&1
		rc=$?
		case $rc in
		132 | 133 | 134 | 135 | 136 | 138 | 139)
			SIGNALS=$((SIGNALS + 1))
			printf 'CRASH rc=%d: %s %s\n' "$rc" "$a" "$probe"
			;;
		esac
	done
}

# fixtures the sweep can safely see
printf 'a\nb\nc\n' >f.txt
mkdir -p d

"$BB" --list >applets.txt
ck "applet list is non-empty" "1" "$([ "$("$BB" wc -l <applets.txt | "$BB" tr -d ' ')" -gt 100 ] && echo 1)"

while IFS= read -r a; do
	[ -n "$a" ] || continue
	one_sweep "$a"
done <applets.txt

# a few second-pass probes that need an argument to reach real code
x() {
	local snip="$1"
	RUNS=$((RUNS + 1))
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
x "$BB timeout 2 $BB hexdump f.txt"
x "$BB timeout 2 $BB od d"
x "$BB timeout 2 $BB strings f.txt"
x "$BB timeout 2 $BB tree d"
x "$BB timeout 2 $BB ts '%Y' "
x "$BB timeout 2 $BB pipe_progress < f.txt"
x "$BB timeout 2 $BB xxd -s 0 -l 2 f.txt"
x "$BB timeout 2 $BB sum f.txt"
x "$BB timeout 2 $BB crc32 f.txt"
x "$BB timeout 2 $BB ascii"
x "$BB timeout 2 $BB mim f.txt"
x "$BB timeout 2 $BB rx f.txt"
x "$BB timeout 2 $BB uuidgen"
x "$BB timeout 2 $BB volname /dev/null"
x "$BB timeout 2 $BB swaplabel /dev/null"
x "$BB timeout 2 $BB blkid /dev/null"
x "$BB timeout 2 $BB lspci"
x "$BB timeout 2 $BB lsscsi"
x "$BB timeout 2 $BB lsusb"
x "$BB timeout 2 $BB lsblk"
x "$BB timeout 2 $BB fbset"
x "$BB timeout 2 $BB fatattr f.txt"
x "$BB timeout 2 $BB fatlabel /dev/null"
x "$BB timeout 2 $BB ranlib 2>/dev/null"
x "$BB timeout 2 $BB svok ."
x "$BB timeout 2 $BB msg 2>/dev/null"
x "$BB timeout 2 $BB mesg"
x "$BB timeout 2 $BB logname"
x "$BB timeout 2 $BB hostid"
x "$BB timeout 2 $BB tty"
x "$BB timeout 2 $BB clear"
x "$BB timeout 2 $BB reset"
x "$BB timeout 2 $BB resize"
x "$BB timeout 2 $BB ttysize"
x "$BB timeout 2 $BB arch"
x "$BB timeout 2 $BB dnsdomainname"
x "$BB timeout 2 $BB nproc"
x "$BB timeout 2 $BB nohup true"
x "$BB timeout 2 $BB nice true"
x "$BB timeout 2 $BB setsid true"
x "$BB timeout 2 $BB envdir . true"
x "$BB timeout 2 $BB envuidgid nobody true"
x "$BB timeout 2 $BB chpst true"
x "$BB timeout 2 $BB softlimit true"
x "$BB timeout 2 $BB setuidgid nobody true"
x "$BB timeout 2 $BB chroot . true"
x "$BB timeout 2 $BB sysctl -a"
x "$BB timeout 2 $BB readahead f.txt"
x "$BB timeout 2 $BB flock -n f.txt true"
x "$BB timeout 2 $BB mountpoint ."
x "$BB timeout 2 $BB printenv PATH"
x "$BB timeout 2 $BB less --help"
x "$BB timeout 2 $BB more --help"

echo
echo "cov-applet-sweep: $PASS passed, $FAIL failed, $RUNS probes, $SKIPPED applets skipped, $SIGNALS crashes"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
