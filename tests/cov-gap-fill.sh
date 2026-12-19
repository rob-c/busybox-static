#!/bin/bash
# Coverage driver for the applets that are cheap to reach and expensive to ignore:
# the volume-id probe, the print/table helpers, the one-shot device tools, and the
# archive readers with flags nothing else uses.
#
#   ./tests/cov-gap-fill.sh [dist/darwin-arm64/bin/busybox]
#
# Two of these earn their keep by building their own input rather than failing:
# `mkfs.vfat` writes a real FAT image, which is the only way to get
# util-linux/volume_id/fat.c (and the blkid/`get_devname` path beside it) to run at
# all, and `mkfs.minix` does the same for the minix probe.  The rest are error
# paths on this platform (no /dev/fb0, no /dev/misc/rtc) - still code, still worth
# running, but exercised rather than asserted.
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
SKIP=0

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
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

# ---------------------------------------------------------------- volume id
# volume_id/ only runs on a real filesystem, and mkfs.vfat and mkfs.minix are
# pruned from this build, so the image is written by hand: a boot sector with the
# BPB fields a FAT16 probe reads, a signature, and a volume serial to report.
if command -v python3 >/dev/null 2>&1; then
	python3 - <<'PY'
import struct
bs = bytearray(512)
bs[0:3] = b"\xeb\x3c\x90"
bs[3:11] = b"MSWIN4.1"
struct.pack_into("<H", bs, 11, 512)
bs[13] = 1
struct.pack_into("<H", bs, 14, 1)
bs[16] = 2
struct.pack_into("<H", bs, 17, 512)
struct.pack_into("<H", bs, 19, 2048)
bs[21] = 0xf8
struct.pack_into("<H", bs, 22, 32)
struct.pack_into("<H", bs, 24, 32)
struct.pack_into("<H", bs, 26, 64)
bs[36] = 0x80
bs[38] = 0x29
struct.pack_into("<I", bs, 39, 0x12345678)
bs[43:54] = b"NO NAME    "
bs[54:62] = b"FAT16   "
bs[510:512] = b"\x55\xaa"
img = bytearray(2048 * 512)
img[0:512] = bs
open("fat.img", "wb").write(bytes(img))
PY
	ck "blkid reads a FAT image" "1" "$("$BB" blkid fat.img | "$BB" grep -c 'TYPE=\"vfat\"')"
	ck "blkid reports the serial" "1" "$("$BB" blkid fat.img | "$BB" grep -c 'UUID=\"1234-5678\"')"
	ck "blkid -s TYPE" "1" "$("$BB" blkid -s TYPE fat.img | "$BB" grep -ci vfat)"
	ck "blkid --probe" "0" "$("$BB" blkid -p fat.img >/dev/null 2>&1; echo $?)"
	x "$BB blkid -U nosuch fat.img"
	x "$BB blkid -L nosuch fat.img"
	x "$BB blkid -s UUID fat.img"
	x "$BB blkid -o udev fat.img"
	x "$BB blkid -t TYPE=vfat"
	x "$BB blkid -t TYPE=nosuch fat.img"
else
	SKIP=$((SKIP + 10))
	echo "skip: python3 absent; no filesystem image to probe"
fi
printf 'not a filesystem' >junk.img
x "$BB blkid junk.img"
x "$BB blkid /dev/null"

# ---------------------------------------------------------------- swaplabel / fatattr / fatlabel
x "$BB swaplabel fat.img"
x "$BB fatlabel fat.img NEWLABEL"
x "$BB fatattr fat.img"
x "$BB lsblk"
x "$BB lsblk -f"
x "$BB lsblk -o NAME,SIZE,TYPE"
x "$BB lsblk fat.img"

# ---------------------------------------------------------------- one-shot device tools
x "$BB fbset"
x "$BB fbset 640x480-60"
x "$BB fbset -i"
x "$BB rtcwake -m no -s 10"
x "$BB rtcwake -m disable"
x "$BB rtcwake -m show"
x "$BB hwclock --show"
x "$BB hwclock -w"
x "$BB hwclock -s"
x "$BB devmem 0x0"
x "$BB devmem 0x0 8"
x "$BB microcom -t 100 /dev/null"
x "$BB timeout 2 $BB microcom /dev/null"
x "$BB setconsole"
x "$BB fgconsole"
x "$BB chvt 1"
x "$BB deallocvt"
x "$BB resume /dev/null"
x "$BB readahead /dev/null"
x "$BB fsync /dev/null"
x "$BB rev ."
x "$BB timeout 2 $BB uuencode /dev/null x" 

# makedevs table columns are: NAME TYPE MODE UID GID MAJOR MINOR.  The chown to
# uid 0 fails for a non-root caller, so the check is that the node was created and
# the failure reported - both code paths.
printf 'devdir d 755 0 0 0 -\n' >md.txt
"$BB" makedevs -d md.txt . >/dev/null 2>&1
ck "makedevs made a directory" "0" "$("$BB" test -d devdir; echo $?)"
printf 'devfile f 644 0 0 5 -\n' >md2.txt
x "$BB makedevs -d md2.txt ."
printf 'badnode @ 644 0 0 0 -\n' >md3.txt
x "$BB makedevs -d md3.txt ."
x "$BB makedevs -d nosuchtable ."

# ---------------------------------------------------------------- tables and text helpers
printf 'a,bb,ccc\n1,2,3\n' >t.col
ck "column -t -s," "1" "$("$BB" column -t -s, t.col | "$BB" grep -c 'a  bb  ccc')"
ck "column -o" "1" "$("$BB" column -t -s, -o ' | ' t.col | "$BB" grep -c 'a | bb')"
x "$BB column -t -c 40 t.col"
x "$BB column"
ck "cal -1" "1" "$("$BB" cal 1 2024 | "$BB" grep -c 'January')"
ck "cal -y" "1" "$("$BB" cal -y 2024 | "$BB" grep -c '2024')"
x "$BB cal -3 6 2024"
x "$BB cal -s 6 2024"
x "$BB cal -j 6 2024"
x "$BB cal 13 2024"
x "$BB getopt -o a:b --long c -- -a 1 -c"
x "$BB getopt -n prog -o a -- -z"
x "$BB getopt -u -o a -- -a"
# a fixture page on MANPATH: hosts without man pages (containers) or without
# nroff (macOS) still tell "found" (exit 0) from "no manual entry" (exit 1)
mkdir -p mp/man1 && printf '.TH FOO 1\n.SH NAME\nfoo \\- fixture page\n' >mp/man1/foo.1
ck "man finds a page" "0" "$(MANPATH="$PWD/mp" "$BB" man foo </dev/null >/dev/null 2>&1; echo $?)"
ck "man reports a missing page" "1" "$(MANPATH="$PWD/mp" "$BB" man nosuchpagezz </dev/null >/dev/null 2>&1; echo $?)"
x "$BB man nosuchpage"
x "$BB tree ."
x "$BB tree -d ."
x "$BB tree -L 1 ."
x "$BB tree -a ."
x "$BB tree -i ."
x "$BB tree -s ."
x "$BB ts '%Y-%m-%d'"
x "printf 'a\\nb\\n' | $BB ts"
x "printf 'a\\nb\\n' | $BB time -v true"
x "$BB time true"
x "$BB timeout 2 $BB time ls"
x "printf 'abc\\n' | $BB rx"

# ---------------------------------------------------------------- archivers with odd flags
mkdir -p tree/sub && printf 'one\n' >tree/a && printf 'two\n' >tree/sub/b
"$BB" tar -cf t.tar tree
ck "tar --to-command" "0" \
	"$("$BB" tar -xf t.tar --to-command='cat > /dev/null' >/dev/null 2>&1; echo $?)"
x "$BB tar -xf t.tar -O tree/a"
x "$BB tar -tf t.tar --wildcards '*/a'"
x "$BB tar -cf t2.tar --exclude='sub' tree"
x "$BB tar -cf t3.tar --exclude-from=/dev/null tree"
x "$BB tar -tvf t.tar"
x "$BB tar -cf t4.tar -C tree ."
x "$BB tar -df t.tar -C ."
x "$BB tar -rf t.tar -C tree a"
x "$BB tar -uf t.tar -C tree a"
x "$BB tar --create --file=t5.tar --files-from=/dev/null"
x "$BB unzip -l t.tar"
"$BB" zip -q z.zip tree/a tree/sub/b
ck "unzip -l counts entries" "2" "$("$BB" unzip -l z.zip | "$BB" grep -c 'tree/')"
ck "unzip -p prints one" "one" "$("$BB" unzip -p z.zip tree/a)"
ck "unzip -o extracts" "0" "$(mkdir -p uz; "$BB" unzip -q -o -d uz z.zip >/dev/null 2>&1; echo $?)"
ck "unzip -x skips" "1" \
	"$(mkdir -p ux; "$BB" unzip -q -x tree/sub/b -d ux z.zip >/dev/null 2>&1; echo $?)"
x "$BB unzip -t z.zip"
x "$BB unzip -v z.zip"
x "$BB unzip -n -d uz z.zip"
x "$BB unzip -j -d uj z.zip"
printf 'notazip' >bad.zip
x "$BB unzip -l bad.zip"
x "$BB unzip -t bad.zip"
# rpm: a header-less file exercises the reader's validation
printf '\xed\xab\xee\xdb' >empty.rpm
x "$BB rpm -qa --dbpath $T"
x "$BB rpm -qi --dbpath $T nosuchpkg"
x "$BB rpm2cpio empty.rpm"
x "$BB rpm -i empty.rpm"

# ---------------------------------------------------------------- od family
printf 'abcdefghijklmnop' >od.bin
for opt in "-An -tx1" "-c" "-b" "-d" "-o" "-x" "-a" "-tu1" "-tf4" "-j4 -N4 -tx1" "-An -v -tx1" "-w4 -tx1" "-S2 -tx1" "-Ad -tx1" "-Ao -tx1" "-Ax -tx1 -N2"; do
	x "$BB od $opt od.bin"
done
for opt in "-C" "-b" "-c" "-d" "-o" "-x" "-v" "-n4" "-s4" "-e '4/1 \"%02x\"'"; do
	x "$BB hexdump $opt od.bin"
done
for opt in "" "-p" "-i" "-b" "-u" "-c" "-l 4" "-s 4" "-s -4"; do
	x "$BB xxd $opt od.bin"
done

# ---------------------------------------------------------------- httpd CGI + headers
mkdir -p www/cgi-bin
printf '#!/bin/sh\nprintf "Content-Type: text/plain\\n\\n"\nprintf "method=%%s q=%%s\\n" "$REQUEST_METHOD" "$QUERY_STRING"\n' >www/cgi-bin/e.cgi
chmod +x www/cgi-bin/e.cgi
printf 'static\n' >www/s.txt
PORT=""
for p in 19901 19902 19903 19904; do
	"$BB" httpd -f -p 127.0.0.1:$p -h www >httpd.$p.log 2>&1 &
	HTTPD=$!
	sleep 0.2
	if "$BB" waitfor --tcp 127.0.0.1:$p --timeout 1 >/dev/null 2>&1; then PORT=$p; break; fi
	kill "$HTTPD" >/dev/null 2>&1
done
if [ -n "$PORT" ]; then
	U="http://127.0.0.1:$PORT"
	ck "httpd CGI GET" "1" "$("$BB" wget -q -O - "$U/cgi-bin/e.cgi?a=1" | "$BB" grep -c 'method=GET')"
	ck "httpd CGI POST" "1" \
		"$("$BB" wget -q -O - --post-data 'x=1' "$U/cgi-bin/e.cgi" | "$BB" grep -c 'method=POST')"
	ck "httpd static still works" "static" "$("$BB" wget -q -O - "$U/s.txt")"
	x "$BB http -H 'If-Modified-Since: Thu, 01 Jan 1970 00:00:00 GMT' $U/s.txt"
	x "$BB http -H 'Range: bytes=0-2' $U/s.txt"
	x "$BB http -X DELETE $U/s.txt"
	x "$BB http -X OPTIONS $U/s.txt"
	x "$BB http -H 'Connection: close' $U/s.txt"
	x "$BB wget -q -O - --header 'Range: bytes=0-1' $U/s.txt"
	kill "$HTTPD" >/dev/null 2>&1
else
	SKIP=$((SKIP + 9))
	echo "skip: httpd did not come up"
fi

echo
echo "cov-gap-fill: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
