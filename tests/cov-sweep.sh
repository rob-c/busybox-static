#!/bin/bash
# Broad flag sweep: the applets whose remaining uncovered lines are spread across
# many small branches rather than sitting in one feature.
#
#   ./tests/cov-sweep.sh [dist/darwin-arm64/bin/busybox]
#
# Nothing here asserts specifics beyond a few exit codes; the point is to reach
# code.  Everything is bounded (timeout, or our own pty), because a snippet that
# waits on a terminal or a socket turns a coverage run into a hang.
#
# Two of the biggest single-file wins in the tree live here:
#   * dpkg.c / dpkg_deb.c - driven with a real .deb assembled in the suite (an ar
#     archive of debian-binary + control.tar.gz + data.tar.gz, which is exactly
#     what a .deb is);
#   * stty.c - only reachable with a terminal, so it runs under `run -Y`.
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

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	timeout 20 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# ---------------------------------------------------------------- fixtures
printf 'alpha\nbeta\ngamma\n' >f.txt
"$BB" seq 1 100 >nums.txt
printf 'a\tb\tc\n' >tab.txt
mkdir -p dir/sub
printf 'x\n' >dir/one.txt
printf 'y\n' >dir/sub/two.txt

# ---------------------------------------------------------------- dpkg / dpkg-deb
mkdir -p pkg/DEBIAN pkg/usr/share/demo
printf 'Package: demo\nVersion: 1.0-1\nArchitecture: all\nMaintainer: cov <cov@example>\nDescription: sweep package\n' \
	>pkg/DEBIAN/control
printf 'payload\n' >pkg/usr/share/demo/f.txt
( cd pkg && "$BB" tar -czf ../control.tar.gz -C DEBIAN . && "$BB" tar -czf ../data.tar.gz -C . usr )
printf '2.0\n' >debian-binary
if command -v python3 >/dev/null 2>&1; then
	python3 - <<'PY'
def ar(members, out):
    with open(out, 'wb') as f:
        f.write(b'!<arch>\n')
        for name, data in members:
            f.write(f"{name:<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode())
            f.write(data)
            if len(data) % 2:
                f.write(b'\n')
ar([('debian-binary', open('debian-binary','rb').read()),
    ('control.tar.gz', open('control.tar.gz','rb').read()),
    ('data.tar.gz', open('data.tar.gz','rb').read())], 'demo.deb')
PY
	ck "dpkg-deb -c lists" "1" "$("$BB" dpkg-deb -c demo.deb | "$BB" grep -c 'usr/share/demo/f.txt')"
	ck "dpkg-deb -f control" "1" "$("$BB" dpkg-deb -f demo.deb | "$BB" grep -c '^Package: demo')"
	# -f takes no field argument: it prints the whole control file
	ck "dpkg-deb -f shows Version" "1" "$("$BB" dpkg-deb -f demo.deb | "$BB" grep -c '^Version: 1.0-1')"
	ck "dpkg-deb -e control files" "0" "$("$BB" dpkg-deb -e demo.deb ctlout >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb -e wrote control" "1" "$("$BB" grep -c '^Package: demo' ctlout/control)"
	ck "dpkg-deb -x extracts" "0" "$("$BB" dpkg-deb -x demo.deb xroot >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb -x content" "payload" "$("$BB" cat xroot/usr/share/demo/f.txt)"
	ck "dpkg-deb -X verbose" "0" "$("$BB" dpkg-deb -X demo.deb xroot2 >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb -x without dir fails" "1" "$("$BB" dpkg-deb -x demo.deb >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb corrupt rc" "1" "$(printf 'not a deb\n' >bad.deb; "$BB" dpkg-deb -c bad.deb >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb missing file" "1" "$("$BB" dpkg-deb -c nosuch.deb >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb usage rc" "1" "$("$BB" dpkg-deb >/dev/null 2>&1; echo $?)"
	x '$BB dpkg-deb -c demo.deb /nonexistent/dir'
	x '$BB dpkg-deb -f demo.deb NosuchField'
	x '$BB dpkg-deb --help'
	# dpkg itself wants /var/lib/dpkg; without it every path is the error branch,
	# which is still most of the argument handling
	x '$BB dpkg -l'
	x '$BB dpkg -i demo.deb'
	x '$BB dpkg --unpack demo.deb'
	x '$BB dpkg -r demo'
	x '$BB dpkg -P demo'
	x '$BB dpkg --help'
	x '$BB dpkg'
fi

# ---------------------------------------------------------------- stty (needs a tty)
# BSD layout on Darwin ("lflags:"), the POSIX/GNU one elsewhere ("icanon")
ck "stty -a under a pty" "1" \
	"$("$BB" run -Y -q -- sh -c 'stty -a' 2>/dev/null | "$BB" grep -m1 -cE 'lflags|icanon')"
# -g: Darwin's gfmt1:<flag>=<hex> form, or upstream's colon-separated hex
ck "stty -g under a pty" "1" \
	"$("$BB" run -Y -q -- sh -c 'stty -g' 2>/dev/null | "$BB" grep -cE '^gfmt1:|^[0-9a-f]+(:[0-9a-f]+){10,}')"
ck "stty size" "1" \
	"$("$BB" run -Y -q --pty-size 100x40 -- sh -c 'stty size' 2>/dev/null | "$BB" grep -c '40 100')"
for opt in 'sane' 'raw' 'cooked' 'echo' '-echo' 'icanon' '-icanon' 'cs8' 'clocal' 'brkint' 'opost' 'onlcr' 'inlcr' '-inlcr'; do
	x "$BB run -Y -q -- sh -c 'stty $opt && stty -a'"
done
x "$BB stty -F /dev/null"
x "$BB stty -a < /dev/null"
x "$BB stty nosuchsetting < /dev/null"
x '$BB stty --help'

# ---------------------------------------------------------------- hexedit / time / man
x "printf 'ABCDEFGH' > he.txt; echo -e '\\x01x\\x11\\x7f' | $BB hexedit he.txt"
x "$BB hexedit nosuchfile.bin"
x '$BB hexedit --help'
ck "time reports real" "1" "$("$BB" time "$BB" true 2>&1 | "$BB" grep -ci 'real')"
x '$BB time'
x '$BB time -v true'
x "printf '\\n' | $BB man ls"
x "MANPATH=$T $BB man nosuchcommand"
x '$BB man'
x '$BB man --help'

# ---------------------------------------------------------------- misc small applets
x '$BB od -t x1z nums.txt'
x '$BB od -t c nums.txt'
x '$BB od -t a nums.txt'
x '$BB od -j 10 -N 20 -A x -t x2 nums.txt'
x '$BB od -w 8 nums.txt'
x '$BB od --help'
x '$BB hexdump -e "\"%07.7_Ax\\n\"" -e "\"%07.7_ax  \" 8/1 \"%02x \" \"\\n\"\"" nums.txt'
x '$BB hexdump -f /dev/null nums.txt'
x '$BB hd -n 32 nums.txt'
x '$BB dc <<< "2 3 + p"'
x '$BB dc -e "10k 1 3 / p"'
x '$BB bc -l <<< "scale=4; 1/3"'
x '$BB bc -q <<< "obase=16; 255"'
x '$BB bc --help'
x '$BB fold -w 3 -b f.txt'
x '$BB fmt -w 10 f.txt'
x '$BB cut -d: -f1 /etc/passwd'
x '$BB expand -t1 tab.txt'
x '$BB unexpand tab.txt'
x '$BB pr nums.txt'
x '$BB paste -s -d: nums.txt'
x '$BB tac nums.txt'
x '$BB shuf -n 3 nums.txt'
x '$BB seq -w 1 5'
x '$BB split -b 10 nums.txt sp.'
x '$BB csplit nums.txt 10'
x '$BB truncate -s 10 nums.txt'
x '$BB fallocate -l 1024 f.txt'
x '$BB shred -n 1 -z f.txt'
x '$BB stat -c "%n %s %F" f.txt'
x '$BB stat -f /'
x '$BB df -P'
x '$BB du -a dir'
x '$BB ls -la --color=always dir'
x '$BB ls -R --time-style=long-iso dir'
x '$BB realpath -s f.txt'
x '$BB readlink -f dir/../f.txt'
x '$BB install -m 600 -t /tmp f.txt'
x '$BB mkfifo fifo2'
x '$BB mknod dev c 1 3'
x '$BB mknod dev2 b 1 3'
x '$BB makedevs -d "/dev/x c 1 3 0 -" mkroot'
x '$BB mktemp -d -p .'
x '$BB mktemp -u /tmp/cov.XXXXXX'
x '$BB chattr +i f.txt'
x '$BB chattr -i f.txt'
x '$BB lsattr f.txt'
x '$BB lsattr dir'
x '$BB getfattr f.txt'
x '$BB setfattr -n user.x -v 1 f.txt'
x '$BB logger -t cov hello'
x '$BB logger -p daemon.info hello'
x '$BB lpd'
x '$BB lpq'
x '$BB lpr f.txt'
x '$BB run-parts --test /etc'
x '$BB run-parts --list /etc'
x '$BB run-parts --regex ".*" --test /etc'
x '$BB tempfile'
x '$BB tempfile -d .'
x '$BB which ls sh nosuchcmd'
x '$BB start-stop-daemon --help'
x '$BB start-stop-daemon --stop --exec /nonexistent'
x '$BB start-stop-daemon --start --exec /bin/sleep -- 0.1'
x '$BB start-stop-daemon --stop --pidfile /nonexistent'
x '$BB freeramdisk /dev/null'
x '$BB fbset -i'
x '$BB fbset --help'
x '$BB chroot . /nonexistent'
x '$BB chroot --userspec=0:0 . /bin/true'
x '$BB setpriv --help'
x '$BB password_q 2>/dev/null'
x '$BB cryptpw -m des -S aa secret'
x '$BB pwdx 1'
x '$BB sysctl -a'
x '$BB sysctl -w net.ipv4.ip_forward=1'
x '$BB sysctl kern.ostype'
x '$BB sysctl --help'
x '$BB vmstat -w 1 1'
x '$BB vmstat -n 1 1'
x '$BB mpstat -A 1 1'
x '$BB mpstat -P ALL 1 1'
x '$BB mpstat -I SUM 1 1'
x '$BB mpstat --help'
x '$BB top -b -n 1 -m'
x '$BB top -b -n 1 -H'
x '$BB fuser -m -v .'
x '$BB fuser -4 -v 1/tcp'
x '$BB fuser --help'
x '$BB ifconfig -a'
x '$BB ifconfig lo0 127.0.0.1 netmask 255.0.0.0'
x '$BB ifconfig nosuch0 10.0.0.1'
x '$BB ip link show lo0'
x '$BB ip -6 addr'
x '$BB ip route add 10.1.1.0/24 dev lo0'
x '$BB ip route del 10.1.1.0/24'
x '$BB nslookup -type=MX example.com 127.0.0.1'
x '$BB ping -c 1 -W 1 -s 32 127.0.0.1'
x '$BB ping -c 1 -q 127.0.0.1'
x '$BB nc -l -p 0 -w 1'
x '$BB nc -v 127.0.0.1 1'
x '$BB nc -zvu 127.0.0.1 1'
x '$BB nc -w 1 -i 1 127.0.0.1 1'
x '$BB nc_bloaty --help'

# ---------------------------------------------------------------- archival odds and ends
"$BB" seq 1 2000 >big.txt
x "$BB lzop -c big.txt > big.lzo"
x "$BB lzopcat big.lzo | $BB head -1"
x "$BB unlzop -c big.lzo | $BB head -1"
x "$BB lzop -9 -c big.txt > big9.lzo"
x "$BB lzop -l big.lzo"
x "$BB gzip -t big.gz"
x "$BB gzip -9 -c big.txt > big9.gz"
x "$BB gunzip -c big9.gz | $BB head -1"
x "$BB bzip2 -9 -c big.txt > big9.bz2"
x "$BB bunzip2 -c big9.bz2 | $BB head -1"
x "$BB bzip2 -t big9.bz2"
x "$BB xz -e -c big.txt > big.xz"
x "$BB unxz -c big.xz | $BB head -1"
x "$BB xz -l big.xz"
x "$BB unzip -v"
x "$BB unzip -o -q -d uz dir/nonexistent.zip"
"$BB" zip -q -r zsrc.zip dir
ck "unzip -l on a real archive" "1" "$("$BB" unzip -l zsrc.zip | "$BB" grep -c 'one.txt')"
ck "unzip -p prints a member" "x" "$("$BB" unzip -p zsrc.zip dir/one.txt)"
x "$BB unzip -d uz2 zsrc.zip"
x "$BB unzip -o -d uz3 zsrc.zip"
x "$BB unzip -n -d uz4 zsrc.zip"
x "$BB unzip -x dir/one.txt -d uz5 zsrc.zip"
x "$BB unzip -t zsrc.zip"
x "$BB unzip --help"
x "$BB cpio --help"
printf 'dir/one.txt\n' | "$BB" cpio -o -H newc > c.cpio 2>/dev/null
x "$BB cpio -itv < c.cpio"
x "$BB cpio -i --to-stdout < c.cpio"
x "$BB rpm -q nosuchpackage"
x "$BB rpm -ql nosuchpackage"
x "$BB rpm -i nosuch.rpm"
x "$BB rpm --help"
x "$BB rpm2cpio nosuch.rpm"

echo
echo "cov-sweep: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
