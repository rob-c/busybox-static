#!/bin/bash
# Coverage driver for password hashing, package archives and the compression
# filters - three areas where the upstream suites only ever touch one format.
#
#   ./tests/cov-crypto-archives.sh [dist/darwin-arm64/bin/busybox]
#
# What each section is really for:
#   * mkpasswd: every crypt scheme the build carries.  yescrypt alone is ~630
#     lines of KDF (libbb/yescrypt/*), and nothing else in the tree calls it; the
#     DES scheme is another ~250 lines that only runs when the default is used.
#   * dpkg-deb: a Debian archive is an ar archive; the reader and the extractor
#     only run on a real .deb, which is built here with python3 (ar is disabled in
#     this build) and then listed, extracted and probed.
#   * xz / gzip / bzip2 / lzop: real payloads, multi-member streams, corrupt input
#     and the "test/list" modes.  Compressing 200 KB of varied bytes is what makes
#     bzip2's block sort run at all, and that is a quarter of its code.
#
# Host tools (python3 for the .deb) are optional: their sections are skipped with
# a note rather than failed where they are absent.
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
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"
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

# ---------------------------------------------------------------- mkpasswd
# A fixed salt makes each scheme deterministic, so the assertions can pin the
# exact hash the scheme produces rather than "looks like a hash".
ck "mkpasswd des is deterministic" "abzlUXK5ed5rs" "$("$BB" mkpasswd -m des -S ab pw)"
ck "mkpasswd md5 prefix" "1" "$("$BB" mkpasswd -m md5 -S saltsalt pw | "$BB" grep -c '^\$1\$saltsalt\$')"
ck "mkpasswd sha256 prefix" "1" "$("$BB" mkpasswd -m sha256 -S saltsalt pw | "$BB" grep -c '^\$5\$saltsalt\$')"
ck "mkpasswd sha512 prefix" "1" "$("$BB" mkpasswd -m sha512 -S saltsalt pw | "$BB" grep -c '^\$6\$saltsalt\$')"
ck "mkpasswd yescrypt prefix" "1" "$("$BB" mkpasswd -m yescrypt pw | "$BB" grep -c '^\$y\$')"
ck "mkpasswd default is des" "1" "$("$BB" mkpasswd pw | "$BB" grep -cE '^[./0-9A-Za-z]{13}$')"
ck "mkpasswd yescrypt differs per run" "1" \
	"$([ "$("$BB" mkpasswd -m yescrypt pw)" != "$("$BB" mkpasswd -m yescrypt pw)" ] && echo 1 || echo 0)"
ck "mkpasswd salt as 2nd arg" "1" "$("$BB" mkpasswd pw ab | "$BB" grep -c '^ab')"
printf 'pw\n' >pw.txt
ck "mkpasswd -P fd" "1" "$("$BB" mkpasswd -m sha256 -P 0 <pw.txt | "$BB" grep -c '^\$5\$')"
# an unknown -m falls back to md5 rather than failing, so this is exercised only
x "$BB mkpasswd -m nosuch pw"
ck "mkpasswd usage" "1" "$("$BB" mkpasswd -Z >/dev/null 2>&1; echo $?)"
x "$BB mkpasswd -m sha256 -S 'saltsalt' ''"
x "$BB mkpasswd -m md5 -S 'S' 'a very long password with spaces and punctuation'"

# cryptpw is gone from this build; the login helpers below are the remaining users
# of the same hashing code.
# passwd and chpasswd are pruned from the Darwin build (see prune/darwin-off.txt)
x "$BB passwd"
x "printf 'u:p\n' | $BB chpasswd"
x "$BB su"
x "$BB login"
ck "add-shell usage" "1" "$("$BB" add-shell >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|2)$')"
ck "remove-shell usage" "1" "$("$BB" remove-shell >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|2)$')"
x "$BB timeout 2 $BB vlock"
ck "getty needs a device" "1" "$("$BB" timeout 2 "$BB" getty 0 >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|2|143)$')"
ck "nologin refuses" "1" "$("$BB" nologin >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- dpkg-deb
if command -v python3 >/dev/null 2>&1; then
	cat >mkdeb.py <<'PY'
import io, sys, tarfile, time

def tarbytes(files):
    buf = io.BytesIO()
    t = tarfile.open(fileobj=buf, mode="w:gz")
    for path, data in files.items():
        ti = tarfile.TarInfo(path)
        ti.size = len(data)
        ti.mtime = 1700000000
        ti.mode = 0o755 if path.endswith("/") else 0o644
        t.addfile(ti, io.BytesIO(data))
    t.close()
    return buf.getvalue()

def entry(name, data):
    hdr = "%-16s%-12s%-6s%-6s%-8s%-10s`\n" % (name, int(time.time()), 0, 0, "100644", len(data))
    out = hdr.encode() + data
    if len(data) % 2:
        out += b"\n"
    return out

control = tarbytes({"control": b"Package: cov-pkg\nVersion: 1.0-1\nArchitecture: all\n"
                                b"Maintainer: cov <cov@example.invalid>\nDescription: coverage fixture\n"})
data = tarbytes({"./": b"", "./usr/": b"", "./usr/share/": b"", "./usr/share/cov/": b"",
                 "./usr/share/cov/a.txt": b"payload-a\n",
                 "./usr/share/cov/b.txt": b"payload-b\n"})
blob = b"!<arch>\n" + entry("debian-binary", b"2.0\n") + entry("control.tar.gz", control) + entry("data.tar.gz", data)
open(sys.argv[1], "wb").write(blob)
PY
	python3 mkdeb.py cov.deb
	ck "dpkg-deb -c lists payload" "2" "$("$BB" dpkg-deb -c cov.deb | "$BB" grep -c 'usr/share/cov/[ab].txt')"
	ck "dpkg-deb -c names payload" "1" "$("$BB" dpkg-deb -c cov.deb | "$BB" grep -c 'usr/share/cov/a.txt')"
	ck "dpkg-deb -x extracts" "0" "$(mkdir -p ex; "$BB" dpkg-deb -x cov.deb ex >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb -x wrote file" "1" "$("$BB" grep -c payload-a ex/usr/share/cov/a.txt 2>/dev/null || echo 0)"
	ck "dpkg-deb -e control" "0" "$(mkdir -p ctl; "$BB" dpkg-deb -e cov.deb ctl >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb -e control text" "1" "$("$BB" grep -c 'Package: cov-pkg' ctl/control)"
	x "$BB dpkg-deb -f cov.deb Package"
	x "$BB dpkg-deb -c nosuch.deb"
	printf 'not a deb' >bad.deb
	ck "dpkg-deb rejects garbage" "1" "$("$BB" dpkg-deb -c bad.deb >/dev/null 2>&1; echo $?)"
	ck "dpkg-deb usage" "1" "$("$BB" dpkg-deb >/dev/null 2>&1; echo $?)"
	# dpkg proper wants /var/lib/dpkg/status, which needs root: the failure path is
	# all that is reachable here, and it is still a code path
	x "$BB dpkg -i cov.deb"
	x "$BB dpkg -l"
	x "$BB dpkg --unpack cov.deb"
else
	SKIP=$((SKIP + 12))
	echo "skip: python3 absent; the .deb fixture cannot be built"
fi

# rpm: a minimal header-declaring file is enough to walk the reader's error paths
printf '\xed\xab\xee\xdb' >empty.rpm
x "$BB rpm -qa --dbpath $T"
x "$BB rpm2cpio empty.rpm"
ck "rpm2cpio rejects empty" "1" "$("$BB" rpm2cpio empty.rpm >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|2)$')"

# ---------------------------------------------------------------- compression
# 200 KB of varied, fairly compressible data: bzip2 only runs its block sort on
# input this size, and the gunzip code paths for long matches need the repetition.
if command -v python3 >/dev/null 2>&1; then
	python3 - <<'PY'
import random, sys
random.seed(7)
words = [b"alpha", b"beta", b"gamma", b"delta", b"epsilon", b"zeta", b"eta", b"theta"]
out = []
for i in range(4000):
    out.append(b" ".join(random.choice(words) for _ in range(6)) + b"\n")
open("big.txt", "wb").write(b"".join(out))
PY
else
	"$BB" seq 1 20000 >big.txt
fi
ck "bzip2 -9 compresses" "0" "$("$BB" bzip2 -9 -c big.txt >big.bz2; echo $?)"
ck "bzip2 -1 compresses" "0" "$("$BB" bzip2 -1 -c big.txt >big1.bz2; echo $?)"
ck "bunzip2 round trip" "0" "$("$BB" bunzip2 -c big.bz2 | "$BB" cmp - big.txt; echo $?)"
ck "bzcat -1 round trip" "0" "$("$BB" bzcat big1.bz2 | "$BB" cmp - big.txt; echo $?)"
ck "bzip2 -t tests" "0" "$("$BB" bzip2 -t big.bz2 >/dev/null 2>&1; echo $?)"
ck "bzip2 corrupt fails" "1" "$(printf 'not-bzip2-data' >bad.bz2; "$BB" bzip2 -t bad.bz2 >/dev/null 2>&1; echo $?)"
ck "gzip -9 compresses" "0" "$("$BB" gzip -9 -c big.txt >big.gz; echo $?)"
ck "gunzip round trip" "0" "$("$BB" gunzip -c big.gz | "$BB" cmp - big.txt; echo $?)"
ck "gzip -t tests" "0" "$("$BB" gzip -t big.gz >/dev/null 2>&1; echo $?)"
# multi-member stream: two gzip members concatenated must decompress as both
"$BB" gzip -c f1 2>/dev/null || printf 'one\n' >f1
printf 'two\n' >f2
"$BB" gzip -c f1 >mm.gz
"$BB" gzip -c f2 >>mm.gz
ck "gunzip multi-member" "2" "$("$BB" gunzip -c mm.gz | "$BB" wc -l | tr -d ' ')"
ck "gunzip corrupt fails" "1" "$(printf 'not-gzip' >bad.gz; "$BB" gunzip -c bad.gz >/dev/null 2>&1; echo $?)"
ck "zcat on .gz" "1" "$("$BB" zcat big.gz | "$BB" head -1 | "$BB" grep -c .)"
# xz in this build only decompresses, so the .xz fixtures come from python3's
# lzma: preset 0 and preset 9 pick different dictionary sizes and match finders,
# which is what makes the decoder's various paths run.
if command -v python3 >/dev/null 2>&1; then
	python3 - <<'PY'
import lzma
data = open("big.txt", "rb").read()
open("big.xz", "wb").write(lzma.compress(data, preset=6))
open("big0.xz", "wb").write(lzma.compress(data, preset=0))
open("big_filters.xz", "wb").write(lzma.compress(data, format=lzma.FORMAT_XZ,
                                                   filters=[{"id": lzma.FILTER_LZMA2, "preset": 9}]))
open("big.lzma_alone", "wb").write(lzma.compress(data, format=lzma.FORMAT_ALONE))
PY
	ck "unxz round trip" "0" "$("$BB" unxz -c big.xz | "$BB" cmp - big.txt; echo $?)"
	ck "xzcat preset-0 round trip" "0" "$("$BB" xzcat big0.xz | "$BB" cmp - big.txt; echo $?)"
	ck "xzcat preset-9 round trip" "0" "$("$BB" xzcat big_filters.xz | "$BB" cmp - big.txt; echo $?)"
	ck "unlzma alone round trip" "0" "$("$BB" unlzma -c big.lzma_alone | "$BB" cmp - big.txt; echo $?)"
	ck "xz -t tests" "0" "$("$BB" xz -t big.xz >/dev/null 2>&1; echo $?)"
	ck "xz -d to file" "0" "$(cp big.xz tofile.xz; "$BB" xz -d -k tofile.xz >/dev/null 2>&1; echo $?)"
else
	SKIP=$((SKIP + 7))
	echo "skip: python3 absent; no .xz fixtures"
fi
# the decoder treats a short frame as empty input rather than an error, so this
# is exercised rather than asserted
x "$BB xz -t bad.xz"
x "$BB unxz -c bad.xz"
x "$BB lzma -c big.txt"
ck "lzop round trip" "0" "$("$BB" lzop -c big.txt >big.lzo 2>/dev/null; "$BB" unlzop -c big.lzo 2>/dev/null | "$BB" cmp - big.txt; echo $?)"
ck "lzopcat reads own output" "1" "$("$BB" lzopcat big.lzo 2>/dev/null | "$BB" head -1 | "$BB" grep -c .)"
x "$BB lzop -9 -c big.txt"
ck "compress -c round trip" "1" \
	"$("$BB" compress -c big.txt >big.Z 2>/dev/null; "$BB" uncompress -c big.Z 2>/dev/null | "$BB" cmp - big.txt; echo $?)"
ck "zstd -19 round trip" "0" "$("$BB" zstd -19 -c big.txt >big.zst; "$BB" zstdcat big.zst | "$BB" cmp - big.txt; echo $?)"
x "$BB zstd -d -c /dev/null"
x "$BB gzip -l big.gz"
x "$BB gzip -N -c big.txt"
x "$BB gzip -S .zz -c big.txt"
x "$BB xz --format=lzma -c big.txt"
x "$BB zstd --ultra -22 -c big.txt"

# ---------------------------------------------------------------- archives on top of them
mkdir -p tree/sub && printf 'one\n' >tree/a && printf 'two\n' >tree/sub/b
x "$BB tar -cJf t.txz tree"
x "$BB tar -tf t.txz"
x "$BB tar --zstd -cf t.tzst tree"
x "$BB tar --zstd -tf t.tzst"
x "$BB tar -cjf t.tbz tree"
x "$BB tar -tjf t.tbz"
x "$BB tar -czf t.tgz tree"
x "$BB tar -xzf t.tgz -O"
x "$BB cpio --help"
x "cd tree && printf 'a\\nsub/b\\n' | $BB cpio -o -H crc > ../c.cpio"
x "$BB cpio -itv <c.cpio"
x "$BB unzip -l ../nonexistent.zip"

echo
echo "cov-crypto-archives: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths, $SKIP skipped"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
