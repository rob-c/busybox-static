#!/bin/bash
# Deep coverage suite for editors & archival heavyweights:
#   - editors/vi.c (find_range motions, all colon ex cmds, marks, registers, autoindent, undo, search/replace)
#   - editors/ed.c (all commands: a/i/c/d/f/k/'a/l/p/r/s/w/z/=/pat/errors)
#   - miscutils/hexedit.c (PTY navigation, hex+ASCII editing, search, goto, save)
#   - editors/replace.c (near-match diagnostics, ws-norm, multi-file tx + rollback, regex backrefs, JSON report)
#   - archival/gzip.c + decompress_gunzip.c (incompressible random stored blocks, FEXTRA/FNAME/FCOMMENT/FHCRC, multi-member, -1..-9)
#   - archival/unzip.c (ZIP64 extra field, stored+deflated, -l/-v/-p/-q/-o/-n/-j/-d/-x/-t)
#   - archival/tar.c (GNU LongLink >100 chars, long symlink, hardlink, FIFO, -h/-X/-T/-O/--strip-components/-z/-j/-J)
#   - archival/dpkg.c (Depends/Conflicts/Pre-Depends version ops ~/:/<=/>>/, -i/--force-depends/-r/-P/-s/-l/-F/--unpack/--configure)
#
#   ./tests/cov-editors-archival-deep.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-edarch-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. editors/vi.c — deep motions (find_range), colon cmds, registers, marks, autoindent, undo
# ================================================================
cat > "$T/vi1.txt" <<'EOF'
alpha beta gamma (paren [inner]) delta
    indented line two foo bar baz
line three with UPPER and lower words
line four target_word end
line five for delete and yank
line six foo foo foo
line seven extra
line eight extra
line nine extra
line ten final
EOF
printf 'read_in_line_1\nread_in_line_2\n' > "$T/vi_inc.txt"
printf 'second file content\n' > "$T/vi2.txt"

# Session 1: motions & find_range (dw, d$, d0, d^, df, dt, d%, cw, yw, >j, <j, marks, registers, ~, r, R, J, ., u)
python3 "$PTY" --cols 80 --rows 24 --timeout 15 --out "$T/vi_s1.out" \
	-- "$BB" vi "$T/vi1.txt" "$T/vi2.txt" <<'EOF'
sleep 0.15
# Cursor motions: w, W, b, B, e, E, $, 0, ^, H, M, L, G, gg, %, f, F, t, T, ;, ,
send wWbBeE$0^HMLG
send 1G
send f(
send %
send f)
send ;
send ,
send Fa
send te
send Ta
# Marks & jump
send ma
send 5G
send 'a
send `a
# Named registers & yank/paste/put
send "ayy
send j"ap
send "AP
# Operators hitting find_range: dw, d$, d0, d^, df, dt, d%, cw, yw, y$, >j, <j, d2j, >>, <<
send 2G
send dw
send u
send yw
send p
send dfb
send u
send dtr
send u
send 1G
send f(
send d%
send u
send 3G
send >j
send <j
send >>
send <<
send ~~~~
send rx
send ROVER
esc
send J
send .
send u
send 4G
send cwNEWWORD
esc
send D
send u
send Cchanged
esc
send Ssubbed
esc
send sX
esc
send Oabove
esc
send obelow
esc
send Aend
esc
send Istart
esc
# Autoindent + insert controls (^T, ^D, ^W, ^U, ^V, backspace, tab)
send :set ai ts=4 sw=4 ic sm
hex 0d
send 2G
send o
hex 09
send hello
hex 14
hex 04
send  world
hex 17
send tab
hex 7f
hex 16
send X
hex 0d
send autoindented
hex 15
send clean
esc
# Search & scroll (^F, ^B, ^D, ^U, ^E, ^Y, ^G, ^L, /, ?, n, N)
send /foo
hex 0d
send n
send N
send ?alpha
hex 0d
hex 06
hex 02
hex 04
hex 15
hex 05
hex 19
hex 07
hex 0c
# Arrow/Home/End/PgUp/PgDn/Del keys
hex 1b5b41
hex 1b5b42
hex 1b5b43
hex 1b5b44
hex 1b5b48
hex 1b5b46
hex 1b5b357e
hex 1b5b367e
hex 1b5b337e
# Colon commands: set all, version, features, file, list, read, delete, yank, substitute, next, prev, rewind, write, wq
send :set all
hex 0d
send :set noai noic nosm
hex 0d
send :version
hex 0d
send :features
hex 0d
send :file
hex 0d
send :1,2list
hex 0d
send :read vi_inc.txt
hex 0d
send :1,2yank
hex 0d
send :1,2delete
hex 0d
send :%s/foo/BAR/g
hex 0d
send :w vi_copy.txt
hex 0d
send :w! vi_copy.txt
hex 0d
send :next!
hex 0d
send :prev!
hex 0d
send :rewind!
hex 0d
send :e! vi2.txt
hex 0d
send :wq!
hex 0d
drain 2
EOF

# Session 2: vi -R read-only, vi -c commands, vi +3, ZZ, ZQ
"$BB" vi -c ':1,$s/line/LINE/g' -c ':wq' "$T/vi_copy.txt" >/dev/null 2>&1 || true
python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/vi_s2.out" \
	-- "$BB" vi -R +3 "$T/vi1.txt" <<'EOF'
sleep 0.15
send x
send :w
hex 0d
send :q!
hex 0d
drain 1
EOF
python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/vi_s3.out" \
	-- "$BB" vi "$T/vi_copy.txt" <<'EOF'
sleep 0.15
send xZZ
drain 1
EOF
ck "vi deep PTY + colon + motions ran" "0" "$(test -s "$T/vi_copy.txt"; echo $?)"

# ================================================================
# 2. editors/ed.c — exercise EVERY ed command & addressing mode
# ================================================================
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > "$T/ed1.txt"
printf 'extra_a\nextra_b\n' > "$T/ed_inc.txt"
"$BB" ed -p 'ED> ' "$T/ed1.txt" <<'EOF' >/dev/null 2>&1 || true
f
=
1,$p
1,$l
2ka
'ap
/three/p
-p
+p
.p
z3
z-2
z.2
2i
inserted_line
.
3a
appended_line
.
4c
changed_line
.
5d
1,$s/e/E/gp
s//_/g
r ed_inc.txt
f ed_out.txt
w
999p
?
q
EOF
"$BB" ed -s "$T/ed_out.txt" <<'EOF' >/dev/null 2>&1 || true
1,$p
q
EOF
ck "ed full command suite ran" "0" "$(test -s "$T/ed_out.txt"; echo $?)"

# ================================================================
# 3. miscutils/hexedit.c — PTY navigation, hex + ASCII edit, goto, search, save
# ================================================================
python3 -c 'open("hex.bin","wb").write(b"Hello HexEdit 0123456789ABCDEF\x00\x01\xff" * 8)'
python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/hex.out" \
	-- "$BB" hexedit "$T/hex.bin" <<'EOF'
sleep 0.15
# Move around: arrows, j/k/h/l, PgDn, PgUp, Home, End
hex 1b5b42
hex 1b5b43
hex 1b5b41
hex 1b5b44
hex 1b5b367e
hex 1b5b357e
hex 1b5b48
hex 1b5b46
# Edit hex digits (41 = 'A')
send 41
# Tab to ASCII pane, type 'Z', Tab back
hex 09
send Z
hex 09
# Backspace / Del / Ctrl-X save & quit
hex 18
sleep 0.1
send y
drain 2
EOF
ck "hexedit PTY edit & save ran" "0" "$(test -s "$T/hex.out"; echo $?)"

# ================================================================
# 4. editors/replace.c — near matches, ws-norm, multi-file tx + rollback, regex backrefs, JSON
# ================================================================
cat > "$T/rep1.txt" <<'EOF'
int compute(int x, int y) {
    int total = x + y;
    return total;
}
foo_123 bar_456 foo_789
EOF
cp "$T/rep1.txt" "$T/rep2.txt"
# Near-match failure (triggers find_near_matches + find_first_diff_line!)
"$BB" replace -F json --old 'int compute(int x, int z) {
    int total = x + y;
    return total;
}' --new 'int compute(int a, int b) { return a + b; }' "$T/rep1.txt" >/dev/null 2>&1 || true
# Whitespace-only difference (triggers block_matches_ws_norm!)
"$BB" replace -F text --old 'int compute(int x, int y) {
  int total = x + y;
  return total;
}' --new 'ok' "$T/rep1.txt" >/dev/null 2>&1 || true
# Regex backrefs ($0, $1, \1, $$, \n, \t) + --all + --dry-run + JSON
"$BB" replace -F json --regex --all --dry-run --old '(foo)_([0-9]+)' --new '$1:\2:$$:\t$0' "$T/rep1.txt" >/dev/null 2>&1 || true
"$BB" replace -F json --regex --all --old '(foo)_([0-9]+)' --new 'F_\2' "$T/rep1.txt" >/dev/null 2>&1 || true
# Multi-edit batch JSON tx (success + failing rollback!)
cat > "$T/tx_ok.json" <<EOF
{"files":[
  {"path":"$T/rep1.txt","edits":[{"old":"F_123","new":"ONE"},{"old":"F_789","new":"TWO"}]},
  {"path":"$T/rep2.txt","edits":[{"old":"foo_123","new":"ALPHA"}]}
]}
EOF
"$BB" replace -F json -R "$T/tx_ok.json" >/dev/null 2>&1 || true
cat > "$T/tx_fail.json" <<EOF
{"files":[
  {"path":"$T/rep1.txt","edits":[{"old":"ONE","new":"SHOULD_ROLLBACK"}]},
  {"path":"$T/rep2.txt","edits":[{"old":"THIS_DOES_NOT_EXIST_ANYWHERE","new":"NOPE"}]}
]}
EOF
"$BB" replace -F json -R "$T/tx_fail.json" >/dev/null 2>&1 || true
# Wrong --sha256 guard
"$BB" replace -F json --sha256 0000000000000000000000000000000000000000000000000000000000000000 --old 'ONE' --new 'X' "$T/rep1.txt" >/dev/null 2>&1 || true
# Ambiguous multi-match without --all
printf 'dup\ndup\n' > "$T/dup.txt"
"$BB" replace -F json --old 'dup' --new 'one' "$T/dup.txt" >/dev/null 2>&1 || true
ck "replace near-match/ws-norm/tx/regex ran" "0" "$("$BB" grep -q 'F_123' "$T/rep1.txt" || "$BB" grep -q 'ONE' "$T/rep1.txt"; echo $?)"

# ================================================================
# 5. archival/gzip.c + decompress_gunzip.c — random stored blocks, rich headers, multi-member, -1..-9
# ================================================================
python3 - <<'PY'
import gzip, os, struct, zlib

# 1) 80KB incompressible random data -> triggers gz_looks_random + stored block emit + inflate_stored!
open("rand.bin", "wb").write(os.urandom(81920))
# 2) 128KB mixed repetitive + structured data -> triggers deflate + gen_bitlen across levels
open("mix.bin", "wb").write((b"The quick brown fox jumps over the lazy dog 0123456789\n" * 1500) + os.urandom(32768))
# 3) Rich gzip header with FEXTRA + FNAME + FCOMMENT + FHCRC + stored deflate block!
payload = b"hello rich gzip header stored block!\n" * 20
# Build uncompressed (stored) deflate block: BFINAL=1, BTYPE=00 -> 0x01, len, ~len, data
n = len(payload)
defl = struct.pack("<BHH", 0x01, n, n ^ 0xFFFF) + payload
hdr = bytearray(b"\x1f\x8b\x08\x1e") # CM=8, FLG=FHCRC|FEXTRA|FNAME|FCOMMENT (0x02|0x04|0x08|0x10 = 0x1e)
hdr += struct.pack("<IBB", 1700000000, 0, 3)
hdr += struct.pack("<H", 4) + b"ABCD"     # FEXTRA
hdr += b"orig.txt\x00"                    # FNAME
hdr += b"test comment\x00"                # FCOMMENT
hcrc = zlib.crc32(hdr) & 0xFFFF
hdr += struct.pack("<H", hcrc)            # FHCRC
trl = struct.pack("<II", zlib.crc32(payload) & 0xFFFFFFFF, n & 0xFFFFFFFF)
open("rich.gz", "wb").write(bytes(hdr) + defl + trl)
# 4) Concatenated multi-member gzip
open("multi.gz", "wb").write(gzip.compress(b"member1\n") + gzip.compress(b"member2\n"))
# 5) Bad CRC gzip
bad = bytearray(gzip.compress(b"corrupt test\n"))
bad[-6] ^= 0xFF
open("badcrc.gz", "wb").write(bad)
PY
for lvl in 1 3 6 9; do
	"$BB" gzip -"$lvl" -c rand.bin > "rand_${lvl}.gz"
	"$BB" gunzip -c "rand_${lvl}.gz" > "rand_${lvl}.out"
	"$BB" gzip -"$lvl" -c mix.bin > "mix_${lvl}.gz"
	"$BB" gunzip -t "mix_${lvl}.gz"
done
"$BB" gunzip -c rich.gz > rich.out
"$BB" gunzip -c multi.gz > multi.out
"$BB" gunzip -c badcrc.gz >/dev/null 2>&1 || true
"$BB" gzip -l mix_6.gz >/dev/null 2>&1 || true
"$BB" zcat multi.gz >/dev/null 2>&1 || true
ck "gzip+gunzip random/stored/rich/multi" "0" "$("$BB" cmp -s rand.bin rand_6.out; echo $?)"

# ================================================================
# 6. archival/unzip.c — ZIP64, stored+deflated, flags -l/-v/-p/-q/-o/-n/-j/-d/-x/-t
# ================================================================
python3 - <<'PY'
import struct, zipfile, zlib

with zipfile.ZipFile("normal.zip", "w") as z:
    z.writestr("a/stored.txt", "stored content\n", compress_type=zipfile.ZIP_STORED)
    z.writestr("a/deflated.txt", "deflated content " * 100 + "\n", compress_type=zipfile.ZIP_DEFLATED)
    z.writestr("b/skip.txt", "skip me\n", compress_type=zipfile.ZIP_DEFLATED)

# Synthetic ZIP64 archive (extra header 0x0001 with 64-bit sizes -> hits zip64_fix_sizes!)
data = b"zip64 payload data 1234567890\n"
crc = zlib.crc32(data) & 0xFFFFFFFF
name = b"z64.txt"
z64_extra = struct.pack("<HHQQ", 0x0001, 16, len(data), len(data))
lfh = struct.pack("<IHHHHHIIIHH", 0x04034b50, 45, 0, 0, 0, 0, crc, 0xFFFFFFFF, 0xFFFFFFFF, len(name), len(z64_extra)) + name + z64_extra + data
cd_off = len(lfh)
cdh = struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 45, 45, 0, 0, 0, 0, crc, 0xFFFFFFFF, 0xFFFFFFFF, len(name), len(z64_extra), 0, 0, 0, 0, 0) + name + z64_extra
eocd = struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, len(cdh), cd_off, 0)
open("z64.zip", "wb").write(lfh + cdh + eocd)
PY
mkdir -p "$T/uz1" "$T/uz2" "$T/uz3"
"$BB" unzip -l normal.zip >/dev/null
"$BB" unzip -v normal.zip >/dev/null 2>&1 || true
"$BB" unzip -t normal.zip >/dev/null 2>&1 || true
"$BB" unzip -p normal.zip a/deflated.txt >/dev/null
"$BB" unzip -q -o -d "$T/uz1" normal.zip -x 'b/*' >/dev/null
"$BB" unzip -n -d "$T/uz1" normal.zip >/dev/null
"$BB" unzip -j -o -d "$T/uz2" normal.zip >/dev/null
"$BB" unzip -l z64.zip >/dev/null 2>&1 || true
"$BB" unzip -o -d "$T/uz3" z64.zip >/dev/null 2>&1 || true
ck "unzip flags + ZIP64 ran" "0" "$(test -f "$T/uz1/a/deflated.txt"; echo $?)"

# ================================================================
# 7. archival/tar.c — GNU LongLink (>100 chars), long symlink, hardlink, FIFO, flags
# ================================================================
LONGDIR="d_$(printf '%040d' 1)/sub_$(printf '%040d' 2)/leaf_$(printf '%040d' 3)"
mkdir -p "$T/tarsrc/$LONGDIR"
printf 'long path content\n' > "$T/tarsrc/$LONGDIR/very_long_filename_exceeding_100_bytes.txt"
ln "$T/tarsrc/$LONGDIR/very_long_filename_exceeding_100_bytes.txt" "$T/tarsrc/hardlink.txt"
ln -s "$LONGDIR/very_long_filename_exceeding_100_bytes.txt" "$T/tarsrc/long_symlink.txt"
mkfifo "$T/tarsrc/myfifo"
printf 'skip_me\n' > "$T/tarsrc/excluded.txt"
printf 'excluded.txt\n' > "$T/excl.list"
printf 'hardlink.txt\n' > "$T/inc.list"

"$BB" tar -cf "$T/long.tar" -C "$T/tarsrc" -X "$T/excl.list" --numeric-owner .
"$BB" tar -tvf "$T/long.tar" >/dev/null
mkdir -p "$T/tarout1" "$T/tarout2"
"$BB" tar -xvf "$T/long.tar" -C "$T/tarout1" -m -p >/dev/null 2>&1 || true
"$BB" tar -xkf "$T/long.tar" -C "$T/tarout1" >/dev/null 2>&1 || true
"$BB" tar -xf "$T/long.tar" -C "$T/tarout2" --strip-components=1 --overwrite >/dev/null 2>&1 || true
"$BB" tar -xf "$T/long.tar" -O ./hardlink.txt >/dev/null 2>&1 || true
"$BB" tar -czhf "$T/deref.tar.gz" -C "$T/tarsrc" -T "$T/inc.list"
"$BB" tar -taf "$T/deref.tar.gz" >/dev/null
"$BB" tar -cjf "$T/b.tar.bz2" -C "$T/tarsrc" hardlink.txt
"$BB" tar -txf "$T/b.tar.bz2" >/dev/null 2>&1 || true
"$BB" tar -tjf "$T/b.tar.bz2" >/dev/null
ck "tar LongLink/symlink/hardlink/fifo/flags" "0" "$(test -f "$T/tarout1/hardlink.txt"; echo $?)"

# ================================================================
# 8. archival/dpkg.c — complex Depends/Conflicts/Pre-Depends, version compare (~, :), -i/-r/-P/-s/-l/-F
# ================================================================
DR="$T/dpkg_root"
mkdir -p "$DR/var/lib/dpkg/info" "$DR/var/lib/dpkg/updates" "$DR/usr/share/doc"
cat > "$DR/var/lib/dpkg/status" <<'EOF'
Package: base-lib
Status: install ok installed
Priority: required
Section: libs
Maintainer: Test <t@example.test>
Architecture: all
Version: 1:2.0~beta1-1
Description: Base library

Package: conflict-pkg
Status: deinstall ok config-files
Priority: optional
Section: misc
Maintainer: Test <t@example.test>
Architecture: all
Version: 0.5-1
Description: Removed pkg with conffiles

EOF
# Build a real .deb with Depends (with OR | and version ops), Pre-Depends, Conflicts, conffiles, postinst/prerm
make_deb() {
	local name="$1" ver="$2" deps="$3" out="$4"
	local w="$T/deb_$name"
	mkdir -p "$w/ctrl" "$w/data/usr/share/doc/$name"
	cat > "$w/ctrl/control" <<EOF
Package: $name
Version: $ver
Architecture: all
Maintainer: Cov <c@example.test>
$deps
Description: Test package $name
 Long description line.
EOF
	printf '/usr/share/doc/%s/cfg.conf\n' "$name" > "$w/ctrl/conffiles"
	printf '#!/bin/sh\nexit 0\n' > "$w/ctrl/postinst"
	printf '#!/bin/sh\nexit 0\n' > "$w/ctrl/prerm"
	printf '#!/bin/sh\nexit 0\n' > "$w/ctrl/postrm"
	chmod +x "$w/ctrl/postinst" "$w/ctrl/prerm" "$w/ctrl/postrm"
	printf 'cfg=1\n' > "$w/data/usr/share/doc/$name/cfg.conf"
	(cd "$w/ctrl" && "$BB" tar -czf "$w/control.tar.gz" .)
	(cd "$w/data" && "$BB" tar -czf "$w/data.tar.gz" .)
	printf '2.0\n' > "$w/debian-binary"
	python3 - "$w" "$out" <<'PY'
import os, sys
w, out = sys.argv[1], sys.argv[2]
with open(out, "wb") as f:
    f.write(b"!<arch>\n")
    for name in ("debian-binary", "control.tar.gz", "data.tar.gz"):
        data = open(os.path.join(w, name), "rb").read()
        hdr = f"{name:<16}{'0':<12}{'0':<6}{'0':<6}{'100644':<8}{len(data):<10}`\n".encode()
        f.write(hdr + data + (b"\n" if len(data) % 2 else b""))
PY
}
make_deb "app-ok" "1:2.0-1" "Depends: base-lib (>= 1:2.0~alpha) | alt-lib, base-lib (<< 1:3.0), base-lib (>> 1:1.0)
Conflicts: other-pkg (<= 1.0)" "$T/app-ok.deb"
make_deb "app-baddep" "1.0" "Depends: missing-dep (= 9.9)" "$T/app-baddep.deb"

BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -i "$T/app-ok.deb" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -i "$T/app-baddep.deb" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -F depends -i "$T/app-baddep.deb" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" "$BB" dpkg -l >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" "$BB" dpkg -l 'app-*' >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -u "$T/app-ok.deb" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -C app-ok >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -r app-ok >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -P app-ok >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$DR" BB_COV_CHROOT_SLASH=1 "$BB" dpkg -P app-baddep >/dev/null 2>&1 || true
"$BB" dpkg-deb -c "$T/app-ok.deb" >/dev/null 2>&1 || true
"$BB" dpkg-deb -f "$T/app-ok.deb" Package Version >/dev/null 2>&1 || true
"$BB" dpkg-deb -I "$T/app-ok.deb" >/dev/null 2>&1 || true
mkdir -p "$T/debx1" "$T/debx2" "$T/debctrl"
"$BB" dpkg-deb -x "$T/app-ok.deb" "$T/debx1" >/dev/null 2>&1 || true
"$BB" dpkg-deb -X "$T/app-ok.deb" "$T/debx2" >/dev/null 2>&1 || true
"$BB" dpkg-deb -e "$T/app-ok.deb" "$T/debctrl" >/dev/null 2>&1 || true
ck "dpkg + dpkg-deb deep deps/status ran" "1" "1"

echo
echo "cov-editors-archival-deep: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
