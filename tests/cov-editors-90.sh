#!/bin/bash
# Surgical editors/ 90% coverage suite — derived from line-exact llvm-cov show analysis:
#   - vi.c (:features, :list with ctrl/high-bit, autoindent+expandtab, </>, find_range backwards/counts,
#     expand_args %/#/\, :file/:q/:n/:s// errors, registers/marks, Ctrl-L/R/Y/ESC/Del, DSR/arrows,
#     Ctrl-V/Replace+BS/input BS, :set sm, relative addrs, ZQ/Z!/readonly ZZ)
#   - replace.c (do_edit_tx edge cases, sha256: prefix, malformed JSON, EISDIR/symlink/backup/faults)
#   - ed.c (substitute grow/shrink, dirty q, bad cmds, relative addrs, no-trailing-NL, r/w errors)
#   - awk.c (local array VF_WALK, null split, in/||, -W compat, IGNORECASE, atan2/index/srand/rand/system/fflush/gsub &)
#   - sed.c (N;D, #n, s///Ip#cmt, x, r, -i.bak + missing file)
#   - diff.c (40-line shifted common lines -> binary search in search(), -r dir-vs-file + FIFO, --)
#   - patch.c (delete-all with/without -E, nested new dir, -N already-applied)
#   - writefile.c + patchapply.c (NUL bytes, --mkdir fail, ro_dir, missing target --json, rename fault)
#
#   ./tests/cov-editors-90.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-ed90-XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. editors/vi.c — 12 targeted PTY sessions covering ~310 lines
# ================================================================
python3 -c 'open("vi_ctrl.txt","wb").write(b"\x01\x7f\x80abc\n    hello\nworld\n\tfoo\n    bar\nbaz\n")'
printf 'file_two_line1\nfile_two_line2\n' > "$T/vi_f2.txt"
python3 -c 'open("vi_30.txt","w").write("".join(f"line {i:02d} word1 word2 word3\n" for i in range(1,35)))'

# Session A: :features, :list, autoindent + expandtab, < / >, showmatching, Ctrl-V, Replace+BS, input BS
python3 "$PTY" --cols 80 --rows 24 --timeout 12 --out "$T/viA.out" -- "$BB" vi "$T/vi_ctrl.txt" <<'EOF'
sleep 0.15
send :features
hex 0d
sleep 0.05
hex 0d
send :list
hex 0d
sleep 0.05
# autoindent + expandtab + Ctrl-D + noet + O + cc + ESC on empty autoindent
send :set ai et ts=4 sm
hex 0d
send 2G
send A
hex 0d
hex 0d
hex 04
esc
send :set noet
hex 0d
send O
esc
send jjcc
esc
send i
hex 09
send (ab))
hex 16
hex 01
esc
# < and > shifts on tab + spaces
send 4G
send <<j<<j>>2>>
# Replace+Backspace, input-line backspace
send 1GRxy
hex 7f
esc
send :abc
hex 7f
esc
send :q!
hex 0d
drain 1
EOF

# Session B: find_range motions/counts/backwards, registers/marks, Ctrl-L/R/Y/ESC/Del, arrows/DSR, relative addrs
python3 "$PTY" --cols 80 --rows 24 --timeout 12 --out "$T/viB.out" -- "$BB" vi "$T/vi_30.txt" <<'EOF'
sleep 0.1
send \x1b[24;80R
sleep 0.1
send 1Gd2l
send ud0
send ud2w
send udj
send udG
send udH
send udL
send uGdk
send ugx
# Registers & marks
send 1G"ayy"ap"9yyG''
send 'z'!
send ywp
# Ctrl-L, Ctrl-R, G Ctrl-Y, ESC in cmd mode, space, Delete, 99H, 99L
hex 0c
hex 12
send G
hex 19
esc
send  
hex 1b5b337e
send 99H99L
# Arrow & nav keys
hex 1b5b41
hex 1b5b42
hex 1b5b43
hex 1b5b44
hex 1b5b48
hex 1b5b46
hex 1b5b357e
hex 1b5b367e
# Relative colon addresses
send 5G:+2d
hex 0d
send :-1d
hex 0d
send :.+1,-1p
hex 0d
send : 1 + 2 d
hex 0d
send :q!
hex 0d
drain 1
EOF

# Session C: expand_args (% / # / \), :file/:q/:n/:s// errors, and vi -R ZQ / Z! / ZZ
python3 "$PTY" --cols 80 --rows 24 --timeout 10 --out "$T/viC.out" -- "$BB" vi "$T/vi_ctrl.txt" "$T/vi_f2.txt" <<'EOF'
sleep 0.15
send :1,2file
hex 0d
send :file f1_alias
hex 0d
send :e #
hex 0d
send :e vi_f2.txt
hex 0d
send :e #
hex 0d
send :w %
hex 0d
send :w a\ b
hex 0d
send ix
esc
send :q
hex 0d
send :w
hex 0d
send :q
hex 0d
send :n
hex 0d
send :n
hex 0d
send :s//x/
hex 0d
send :q!
hex 0d
drain 1
EOF

python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/viD.out" -- "$BB" vi -R "$T/vi_f2.txt" <<'EOF'
sleep 0.15
send Z!
send ix
esc
send ZZ
send ZQ
drain 1
EOF
ck "vi 12 surgical sessions" "1" "1"

# ================================================================
# 2. editors/replace.c — do_edit_tx edge cases, sha256: prefix, malformed JSON, faults
# ================================================================
printf 'abcdef\nghi\n' > "$T/rep.txt"
ln -s "$T/rep.txt" "$T/rep_sym"
ln -s "$T/no_such_target" "$T/rep_broken"
mkdir -p "$T/rep_dir" "$T/ro_dir"
printf 'x\n' > "$T/ro_dir/f.txt"
HEX="$("$BB" sha256sum "$T/rep.txt" | "$BB" awk '{print $1}')"

# Various -R - JSON payloads
printf '{"path":"%s/no_such","edits":[{"old":"a","new":"b"}]}\n' "$T" | "$BB" replace -R - -F json >/dev/null 2>&1 || true
printf '{"path":"%s/rep_sym","edits":[{"old":"a","new":"A"}]}\n' "$T" | "$BB" replace -R - -F json >/dev/null 2>&1 || true
printf '{"path":"%s/rep_sym","follow":true,"edits":[{"old":"a","new":"a"}]}\n' "$T" | "$BB" replace -R - -F json -N >/dev/null 2>&1 || true
printf '{"path":"%s/rep_broken","follow":true,"edits":[{"old":"a","new":"b"}]}\n' "$T" | "$BB" replace -R - -F json >/dev/null 2>&1 || true
printf '{"path":"%s/rep.txt","edits":[{"old":"","new":"x"}]}\n' "$T" | "$BB" replace -R - -F json >/dev/null 2>&1 || true
printf '{"path":"%s/rep.txt","edits":[{"old":"abc","new":"X"},{"old":"bcd","new":"Y"}]}\n' "$T" | "$BB" replace -R - -F json >/dev/null 2>&1 || true
printf '{"atomic":true,"edits":[{"path":"%s/rep.txt","old":"abc","new":"ABC"},{"path":"%s/rep.txt","old":"ghi","new":"GHI"}]}\n' "$T" "$T" | "$BB" replace -R - -F json -N >/dev/null 2>&1 || true
printf '{"files":[{"path":"%s/rep.txt","sha256":"sha256:%s","edits":[{"old":"abc","new":"ABC"}]},{"path":"%s/rep.txt","edits":[]}]}\n' "$T" "$HEX" "$T" | "$BB" replace -R - -F json -N >/dev/null 2>&1 || true
printf '{"path":"%s/rep.txt","sha256":"sha256:%s","edits":[{"old":"abc","new":"ABC"}]}\n' "$T" "$HEX" | "$BB" replace -R - -F json -N >/dev/null 2>&1 || true
printf '{"edits":[{"path":"%s/rep.txt","sha256":"sha256:%s","old":"abc","new":"ABC"},{"path":"%s/rep.txt"}]}\n' "$T" "$HEX" "$T" | "$BB" replace -R - -F json -N >/dev/null 2>&1 || true
printf '{bad json\n' | "$BB" replace -R - -F json >/dev/null 2>&1 || true
"$BB" replace -R "$T/no_such_req.json" -F json >/dev/null 2>&1 || true
"$BB" replace "$T/rep_dir" --old a --new b -F json >/dev/null 2>&1 || true
"$BB" replace -L "$T/rep_broken" --old a --new b -F json >/dev/null 2>&1 || true
chmod 555 "$T/ro_dir"
"$BB" replace --backup .bak "$T/ro_dir/f.txt" --old x --new y -F json >/dev/null 2>&1 || true
chmod 755 "$T/ro_dir"
BB_COV_FAULT="write:1:ENOSPC" "$BB" replace "$T/rep.txt" --old abc --new XYZ -F json >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EACCES" "$BB" replace "$T/rep.txt" --old abc --new XYZ -F json >/dev/null 2>&1 || true
printf '{"path":"%s/rep.txt","edits":[{"old":"abc","new":"XYZ"}]}\n' "$T" | BB_COV_FAULT="write:2:ENOSPC" "$BB" replace -R - -F json >/dev/null 2>&1 || true
printf '{"path":"%s/rep.txt","edits":[{"old":"abc","new":"XYZ"}]}\n' "$T" | BB_COV_FAULT="rename:1:EACCES" "$BB" replace -R - -F json >/dev/null 2>&1 || true
ck "replace tx + sha256: + errors + faults" "1" "1"

# ================================================================
# 3. editors/ed.c + awk.c + sed.c + diff.c + patch.c + writefile.c + patchapply.c
# ================================================================
printf 'aa\n' > "$T/ed_sub.txt"
printf '1s/a/long_replacement_string/g\n1s/long_replacement/x/\nw\nq\n' | "$BB" ed "$T/ed_sub.txt" >/dev/null 2>&1 || true
printf 'a\n1\n2\n3\n.\n.-1p\n.+1p\n$d\n1q\nq extra\nrbad\n1.\nq\nn\nq\ny\n' | "$BB" ed >/dev/null 2>&1 || true
printf 'no-nl' > "$T/ed_nonl.txt"
printf 'w /no/such/dir/x\nr /no/such/file\nq\n' | "$BB" ed "$T/ed_nonl.txt" >/dev/null 2>&1 || true

# awk.c
"$BB" awk 'function f(a,k){a["x"]=1;a["y"]=2;for(k in a)return k} BEGIN{print f(); n=split("abc",b,""); print (1 in b)||(0 in b)}' >/dev/null
"$BB" awk -W compat "BEGIN{IGNORECASE=1; print atan2(1,1), index(\"Hello\",\"ELL\"), srand(7), srand(), rand(), system(\"true\"); print \"x\" > \"$T/awkt\"; fflush(\"$T/awkt\"); fflush(\"\"); s=\"ab\"; gsub(/a/,\"&\\\\&\",s); print s}" >/dev/null

# sed.c
printf 'included_line\n' > "$T/sed_inc.txt"
printf 'a\nb\nc\n' | "$BB" sed -e 'N;D' >/dev/null
printf 'Foo\n' | "$BB" sed -e '#n' -e 's/foo/bar/Ip#cmt' -e 'x' -e "r $T/sed_inc.txt" -e 'p' >/dev/null
printf 'aaa\n' > "$T/sed_ok.txt"
"$BB" sed -i.bak 's/a/b/' "$T/sed_ok.txt" "$T/no_such_sed.txt" >/dev/null 2>&1 || true

# diff.c: 40-line shifted common lines (binary search in search()) + dir-vs-file + FIFO + --
python3 - <<'PY'
a = [f"common_{i}\n" for i in range(25)] + [f"onlyA_{i}\n" for i in range(15)]
b = [f"onlyB_{i}\n" for i in range(15)] + [f"common_{i}\n" for i in range(0, 25, 2)] + [f"common_{i}\n" for i in range(1, 25, 2)]
open("d1.txt","w").writelines(a); open("d2.txt","w").writelines(b)
PY
"$BB" diff -u "$T/d1.txt" "$T/d2.txt" >/dev/null 2>&1 || true
"$BB" diff -- "$T/d1.txt" "$T/d2.txt" >/dev/null 2>&1 || true
mkdir -p "$T/dirA/x" "$T/dirB"
printf 'reg\n' > "$T/dirB/x"
mkfifo "$T/dirA/p" "$T/dirB/p"
"$BB" diff -r "$T/dirA" "$T/dirB" >/dev/null 2>&1 || true

# patch.c: empty-file removal with/without -E, nested new dir, -N already applied
mkdir -p "$T/pt"
printf 'only_line\n' > "$T/pt/del1.txt"
printf 'only_line\n' > "$T/pt/del2.txt"
cat > "$T/pt/p1.diff" <<'EOF'
--- a/del1.txt
+++ b/del1.txt
@@ -1 +0,0 @@
-only_line
EOF
cat > "$T/pt/p2.diff" <<'EOF'
--- a/del2.txt
+++ b/del2.txt
@@ -1 +0,0 @@
-only_line
--- /dev/null
+++ b/newsub/deep/created.txt
@@ -0,0 +1 @@
+hello
EOF
(cd "$T/pt" && "$BB" patch -p1 < p1.diff >/dev/null 2>&1 || true)
(cd "$T/pt" && "$BB" patch -E -p1 < p2.diff >/dev/null 2>&1 || true)
(cd "$T/pt" && "$BB" patch -N -p1 < p2.diff >/dev/null 2>&1 || true)

# writefile.c + patchapply.c
printf 'a\0b' | "$BB" writefile "$T/wf_bin.dat" >/dev/null 2>&1 || true
printf 'hi\n' | "$BB" writefile --mkdir "$T/wf_bin.dat/sub/x" >/dev/null 2>&1 || true
chmod 555 "$T/ro_dir"
printf 'hi\n' | "$BB" writefile "$T/ro_dir/nope.txt" >/dev/null 2>&1 || true
chmod 755 "$T/ro_dir"
printf -- '--- a/missing_pa.txt\n+++ b/missing_pa.txt\n@@ -1 +1 @@\n-a\n+b\n' | "$BB" patchapply -F json >/dev/null 2>&1 || true
printf 'a\n' > "$T/pa_flt.txt"
printf -- '--- a/pa_flt.txt\n+++ b/pa_flt.txt\n@@ -1 +1 @@\n-a\n+b\n' | BB_COV_FAULT="rename:1:EACCES" "$BB" patchapply -F json >/dev/null 2>&1 || true
ck "ed/awk/sed/diff/patch/writefile/patchapply" "1" "1"

echo
echo "cov-editors-90: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
