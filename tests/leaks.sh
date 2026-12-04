#!/bin/sh
# Leak report for one busybox binary.
#
#   ./tests/leaks.sh dist/darwin-arm64/bin/busybox          # uses /usr/bin/leaks
#   ASAN_OPTIONS=detect_leaks=1 ./tests/leaks.sh /tmp/asan/busybox  # Linux ASan
#
# Each case runs in a fresh temporary tree under the platform detector; a line
# "LEAK <case> <bytes>" names every case that leaked, and the summary counts
# them. On Linux the binary must be built with -fsanitize=address (the tree's
# `make CC="gcc -fsanitize=address -g"`); on Darwin it goes through
# `leaks --atExit`. The script never fails the build by itself: it reports.
export LC_ALL=C
BB="${1:-}"
[ -n "$BB" ] || { echo "usage: $0 /path/to/busybox" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 2; }

T="${TMPDIR:-/tmp}/leaks.$$"
rm -rf "$T"; mkdir -p "$T" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

# fixtures
printf 'alpha\nbeta\nalpha beta\n' > f.txt
printf 'alpha\nbeta\nalpha beta\n' > h.txt
printf 'one\ntwo\nthree\n' > lines.txt
printf 'a,b\n1,2\n' > t.csv
printf '{"a":1}\n' > j.json
printf 'hello\n' > hello.txt
printf 'a.txt | echo hi | 0 | hi\n' > cases.txt
: > empty.txt
mkdir -p d/sub
printf 'x\n' > d/x.txt

os=$(uname -s)
detector=""
if [ "$os" = Darwin ]; then
	command -v leaks >/dev/null || { echo "leaks(1) not found"; exit 2; }
	detector=leaks
else
	# Linux: rely on the ASan build's LeakSanitizer.
	detector=asan
fi

run_case() { # name argv...
	name="$1"; shift
	if [ "$detector" = leaks ]; then
		out=$(leaks --atExit -- "$BB" "$@" 2>&1 </dev/null)
	else
		out=$(ASAN_OPTIONS=detect_leaks=1:exitcode=0 "$BB" "$@" 2>&1 </dev/null)
	fi
	n=$(printf '%s' "$out" | sed -n 's/.*: \([0-9][0-9]*\) leak[s]* for \([0-9][0-9]*\) total.*/\1/p' | head -1)
	b=$(printf '%s' "$out" | sed -n 's/.*: \([0-9][0-9]*\) leak[s]* for \([0-9][0-9]*\) total.*/\2/p' | head -1)
	if [ "$detector" = asan ]; then
		if printf '%s' "$out" | grep -q 'LeakSanitizer'; then
			b=$(printf '%s' "$out" | sed -n 's/^SUMMARY: AddressSanitizer: \([0-9][0-9]*\) byte.*/\1/p' | head -1)
			n=${b:-?}
		else
			n=0; b=0
		fi
	fi
	[ "$n" != 0 ] && printf 'LEAK %-14s %s bytes\n' "$name" "${b:-?}"
	leaks=$((leaks + ${n:-0}))
}

leaks=0
run_case cat cat f.txt
run_case ls ls d
run_case stat stat f.txt
run_case wc wc -l f.txt
run_case head head -1 f.txt
run_case tail tail -1 f.txt
run_case grep grep alpha f.txt
run_case sed sed s/alpha/A/ f.txt
run_case awk awk '{print $1}' f.txt
run_case sort sort f.txt
run_case uniq uniq f.txt
run_case cut cut -c1 f.txt
run_case dd dd if=f.txt of=/dev/null
run_case xxd xxd f.txt
run_case hexdump hexdump -C f.txt
run_case od od -An -tx1 f.txt
run_case strings strings f.txt
run_case sha256sum sha256sum f.txt
run_case base64 base64 f.txt
run_case date date -u -d @0
run_case seq seq 1 3
run_case find find d -name x.txt
run_case du du -s d
run_case df df .
run_case cp cp f.txt g.txt
run_case mv mv g.txt h2.txt
run_case ln ln -s f.txt l
run_case readlink readlink l
run_case touch touch t
run_case tar tar -cf a.tar f.txt
run_case gzip gzip -c f.txt
run_case xz xz -c f.txt
run_case json json -f j.json -g .a
run_case files files d
run_case search search alpha d
run_case file file f.txt
run_case peek peek f.txt
run_case outline outline f.txt
run_case column column -t f.txt
run_case mark mark hello.txt
run_case brief brief f.txt
run_case why why peek
run_case caps --caps
run_case plan plan -p plan.tsv add task
run_case checkpoint checkpoint save f.txt
run_case check check -f cases.txt
run_case csv csv -H t.csv
run_case diff diff -u f.txt h.txt
run_case cmp cmp f.txt h.txt
run_case patchcheck patchcheck -d /dev/null

echo "leaks: $leaks"
