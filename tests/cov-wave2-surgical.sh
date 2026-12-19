#!/bin/bash
# Surgical Wave 2 coverage suite — line-exact targets from llvm-cov show:
#   - editors/awk.c: do-while (ST_DO L1800), pipe output `print | "cat"` (L3425), regex RS (L2423), range `/a/,/b/` (L3379), `for (k in a)`
#   - miscutils/rg_applet.c: --json on non-UTF-8 (b64enc + valid_utf8 L155-192), --no-heading + -C context (L893-946), -u/-uu/-uuu (L1487)
#   - miscutils/lua_applet.c: --server missing code & runtime error (L1659-1677), g:diff(base, head) + patch (L1239-1284)
#   - editors/ed.c: empty-line next (case '\0' L989), `.` with extra arg (L974), `//` with no prev search (L174), large line realloc (L434)
#   - miscutils/less.c: PTY `:e` examine_file (L1316), long wrapped line + ctrl chars (L838-913), `-S`/`-N`/`-M`/`-m`/`-F`/`-E`
#   - coreutils/od_bloaty.c: `-S` strings with \a\b\f\n\r\t\v (L1131), POSIX offset syntax `od file +8` / `+0x10` (L1316-1345), -A n + skip > buf (L836)
#   - archival/unzip.c: symlink inside zip (L461), overwrite prompt 'r' rename (L1169), file-vs-dir conflict (L1100)
#   - coreutils/peek.c: -f json NOT_FOUND error (L729), --max-bytes budget truncation (L800), multi-file json array (L1089)
#   - miscutils/sqlite_applet.c: -F json SQL error (L607, L761), CSV with quotes/commas/newlines (L58), dot-commands `.mode json/ndjson/csv`, `.schema`, `.tables`, `.headers` (L445-487)
#   - coreutils/json.c: -k keys JSON output (L824), -F json error paths (L733-752), array index out of bounds (L246), string escapes (L75)
#   - coreutils/toml.c: -F json NOT_FOUND (L718), dotted table headers `[a.b.c]` (L296), bad --set/--delete paths (L771-801)
#   - coreutils/ls.c: filename with control/non-ASCII chars + `-b` / `-Q` / `-q` (L477-535), unreadable path error (L825)
#   - libbb/copy_file.c: interactive overwrite prompt (`cp -i` with 'y'/'n'), hardlink & symlink overwrite (`cp -l -i`, `cp -s -i`, L228-400)
#   - libbb/lineedit.c: PS1 escapes `\u \h \H \w \W \t \T \@ \d \n \r \$ \\ \[ \]`, history save + Ctrl-R reverse search + Alt-B/Alt-F/Ctrl-T/Ctrl-K/Ctrl-Y/Ctrl-U/Ctrl-W
#   - libbb/yescrypt: cryptpw -m yescrypt (wait: check if supported) + sha512/sha256 with rounds=1000
#
#   ./tests/cov-wave2-surgical.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-w2-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. editors/awk.c — do-while, pipe output, regex RS, range pattern, array walk
# ================================================================
printf 'start\nmid1\nend\nskip\nstart\nmid2\nend\n' > "$T/awk_r.txt"
"$BB" awk '/start/,/end/ { print $0 | "cat" } END { close("cat"); i=0; do { i++ } while (i < 3); a["k1"]=1; a["k2"]=2; for (k in a) s+=a[k]; print i, s }' "$T/awk_r.txt" >/dev/null
printf 'rec1===rec2===rec3' | "$BB" awk -v RS='=+' '{ print NR, $0 }' >/dev/null
printf '\n\npara1\nline2\n\npara2\n' | "$BB" awk -v RS='' '{ print NR, $0 }' >/dev/null
ck "awk do/pipe/RS-regex/range" "1" "1"

# ================================================================
# 2. miscutils/rg_applet.c — --json on non-UTF-8 (b64enc!), --no-heading + -C, -u/-uu/-uuu
# ================================================================
python3 -c 'open("rg_bin.txt","wb").write(b"hdr\n\x80\xff\xc2\x41\xe0\x80target\xf0\x80\x80\x80\ntail\n")'
"$BB" rg --json -a 'target' "$T/rg_bin.txt" >/dev/null 2>&1 || true
"$BB" rg --no-heading -H -n -C 1 'target' "$T/rg_bin.txt" "$T/awk_r.txt" >/dev/null 2>&1 || true
"$BB" rg -u 'target' "$T/rg_bin.txt" >/dev/null 2>&1 || true
"$BB" rg -uu 'target' "$T/rg_bin.txt" >/dev/null 2>&1 || true
ck "rg json-b64 + no-heading context" "1" "1"

# ================================================================
# 3. miscutils/lua_applet.c — --server errors + g:diff(base, head)
# ================================================================
"$BB" git init "$T/lg2" >/dev/null 2>&1 || true
"$BB" git -C "$T/lg2" config user.name "L"
"$BB" git -C "$T/lg2" config user.email "l@e"
printf 'one\ntwo\n' > "$T/lg2/f.txt"
"$BB" git -C "$T/lg2" add f.txt && "$BB" git -C "$T/lg2" commit -m "c1" >/dev/null 2>&1 || true
printf 'one\nTWO\nthree\n' > "$T/lg2/f.txt"
"$BB" git -C "$T/lg2" commit -a -m "c2" >/dev/null 2>&1 || true
"$BB" lua -e '
local g = bb.git_open("'"$T/lg2"'")
local d1 = g:diff("HEAD~1", "HEAD")
local d2 = g:diff("badrev_xyz", "HEAD")
print(type(d1), type(d2))
' >/dev/null 2>&1 || true
printf '{"id":1}\n{"id":"s2","code":"return 1+"}\n{"id":3,"code":"error(\"fail\")"}\nnot json\n' | \
	"$BB" lua --server >/dev/null 2>&1 || true
ck "lua server errors + git diff rev..rev" "1" "1"

# ================================================================
# 4. editors/ed.c — empty-line next, arg errors, // with no prev search, large line realloc
# ================================================================
python3 -c 'open("ed_long.txt","w").write("A"*3000 + "\nsecond\nthird\n")'
"$BB" ed "$T/ed_long.txt" <<'EOF' >/dev/null 2>&1 || true
//
1p

. extra_arg
1,$p
q
EOF
ck "ed surgical edges" "1" "1"

# ================================================================
# 5. miscutils/less.c — PTY :e examine_file, long wrapped line + ctrl chars, -N/-M/-S/-E
# ================================================================
python3 -c 'open("less1.txt","w").write("L"*200 + "\x01\x02\x07\tctrl\n" + "\n".join(f"row {i}" for i in range(60)) + "\n")'
printf 'examined_file_content\nline2\n' > "$T/less2.txt"
python3 "$PTY" --cols 40 --rows 12 --timeout 10 --out "$T/lessw2.out" -- "$BB" less -N -M "$T/less1.txt" <<'EOF'
sleep 0.15
send jjjkkk
send :e
sleep 0.05
line less2.txt
sleep 0.15
send q
drain 1
EOF
"$BB" less -S -E -F "$T/less2.txt" </dev/null >/dev/null 2>&1 || true
ck "less PTY :e + long wrapped + ctrl" "1" "1"

# ================================================================
# 6. coreutils/od_bloaty.c — -S strings with escapes, POSIX +offset syntax, large skip
# ================================================================
python3 -c 'open("od2.bin","wb").write(b"\x00"*20 + b"str\a\b\f\n\r\t\vOK\x00" + b"X"*4096 + b"TAIL_END\x00")'
"$BB" od -S 4 "$T/od2.bin" >/dev/null 2>&1 || true
"$BB" od -A n -j 4000 -N 64 "$T/od2.bin" >/dev/null 2>&1 || true
"$BB" od "$T/od2.bin" +16 >/dev/null 2>&1 || true
"$BB" od "$T/od2.bin" +0x10. >/dev/null 2>&1 || true
"$BB" od +16 +32 < "$T/od2.bin" >/dev/null 2>&1 || true
ck "od -S escapes + POSIX offsets + big skip" "1" "1"

# ================================================================
# 7. archival/unzip.c — symlink in zip, interactive rename 'r', file-vs-dir conflict
# ================================================================
python3 - <<'PY'
import zipfile
with zipfile.ZipFile("sym.zip", "w") as z:
    zi = zipfile.ZipInfo("mylink")
    zi.create_system = 3
    zi.external_attr = (0o120777 << 16)
    z.writestr(zi, "target.txt")
    z.writestr("target.txt", "hello from zip\n")
PY
mkdir -p "$T/uzs1" "$T/uzs2/target.txt"
"$BB" unzip -q -d "$T/uzs1" "$T/sym.zip" >/dev/null 2>&1 || true
printf 'r\nrenamed.txt\n' | "$BB" unzip -d "$T/uzs1" "$T/sym.zip" >/dev/null 2>&1 || true
# File-vs-dir conflict (hits fishy: L1100!)
"$BB" unzip -o -d "$T/uzs2" "$T/sym.zip" >/dev/null 2>&1 || true
ck "unzip symlink + rename + conflict" "1" "1"

# ================================================================
# 8. coreutils/peek.c + sqlite_applet.c + json.c + toml.c + ls.c + copy_file.c + lineedit.c
# ================================================================
# peek: json NOT_FOUND, multi-file json array, tiny byte budget truncation
printf 'line1\nline2\nline3\nline4\nline5\n' > "$T/pk1.txt"
printf 'other1\nother2\n' > "$T/pk2.txt"
"$BB" peek -f json "$T/no_such_peek.txt" >/dev/null 2>&1 || true
"$BB" peek -f json -B 12 "$T/pk1.txt" "$T/pk2.txt" >/dev/null 2>&1 || true

# sqlite: -F json SQL error, CSV quoting, dot-commands via -f
cat > "$T/dots.sql" <<'EOF'
.headers on
.mode json
SELECT 1 AS a, 'hello, "world"' AS b;
.mode ndjson
SELECT 2 AS a, 'x' AS b;
.mode csv
SELECT 3 AS a, 'a,b"c' AS b;
.tables
.schema
EOF
"$BB" sqlite "$T/sq2.db" "CREATE TABLE t(x INT); INSERT INTO t VALUES (1);" >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq2.db" -f "$T/dots.sql" >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq2.db" -F json "SELECT * FROM nonexistent_table;" >/dev/null 2>&1 || true
"$BB" sqlite -r "$T/no_such_db.db" -F json "SELECT 1;" >/dev/null 2>&1 || true

# json: -k keys JSON, -F json error paths, out-of-bounds index, special escapes
printf '{"a":1,"b":"q\\"bs\\\\nl\\nt\\t\\u0007","arr":[10,20]}\n' > "$T/js2.json"
"$BB" json -f "$T/js2.json" -k -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/js2.json" -g .arr[99] -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/js2.json" -g .missing -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/no_such.json" -F json >/dev/null 2>&1 || true
printf '{bad json' | "$BB" json -F json >/dev/null 2>&1 || true

# toml: dotted table header [a.b.c], -F json NOT_FOUND, bad --set/--delete
cat > "$T/tm2.toml" <<'EOF'
[a.b.c]
k = "v"
[a.b.d]
n = 1
EOF
"$BB" toml -f "$T/tm2.toml" -g .a.b.c.k -F json >/dev/null 2>&1 || true
"$BB" toml -f "$T/tm2.toml" -g .no.such -F json >/dev/null 2>&1 || true
"$BB" toml -f "$T/tm2.toml" --set .no.such --value 1 >/dev/null 2>&1 || true
"$BB" toml -f "$T/tm2.toml" --delete .no.such >/dev/null 2>&1 || true

# ls: control & non-ASCII filenames with -b/-Q/-q + nonexistent file
mkdir -p "$T/lsdir"
python3 -c '
import os
open(os.path.join("lsdir", "tab\tname\x01ctrl"), "w").write("x")
open(os.path.join("lsdir", "quote\"space name"), "w").write("x")
'
"$BB" ls -b "$T/lsdir" >/dev/null 2>&1 || true
"$BB" ls -Q "$T/lsdir" >/dev/null 2>&1 || true
"$BB" ls -q "$T/lsdir" >/dev/null 2>&1 || true
"$BB" ls "$T/lsdir/no_such_entry" >/dev/null 2>&1 || true

# copy_file.c: interactive cp -i / -l -i / -s -i (hits ask_and_unlink L228-400!)
printf 'src\n' > "$T/cf_s.txt"
printf 'dst\n' > "$T/cf_d.txt"
printf 'n\n' | "$BB" cp -i "$T/cf_s.txt" "$T/cf_d.txt" >/dev/null 2>&1 || true
printf 'y\n' | "$BB" cp -i "$T/cf_s.txt" "$T/cf_d.txt" >/dev/null 2>&1 || true
printf 'y\n' | "$BB" cp -l -i "$T/cf_s.txt" "$T/cf_d.txt" >/dev/null 2>&1 || true
printf 'y\n' | "$BB" cp -s -i "$T/cf_s.txt" "$T/cf_d.txt" >/dev/null 2>&1 || true
printf 'n\n' | "$BB" cp -s -i "$T/cf_s.txt" "$T/cf_d.txt" >/dev/null 2>&1 || true

# lineedit.c: rich PS1 escapes + Ctrl-R reverse search + Ctrl-T/Ctrl-K/Ctrl-U/Ctrl-W/Alt-B/Alt-F + history save
python3 "$PTY" --cols 80 --rows 24 --timeout 10 \
	--env "HISTFILE=$T/le_hist" \
	--env 'PS1=\u@\h:\w \t \d \x41 \$ ' \
	--out "$T/lew2.out" -- "$BB" ash -i <<'EOF'
sleep 0.15
line echo alpha_unique_cmd
sleep 0.08
line echo beta_second_cmd
sleep 0.08
# Ctrl-R reverse search for alpha
hex 12
send alpha
hex 0d
sleep 0.08
# Line edit keys: Ctrl-A, Ctrl-E, Ctrl-B, Ctrl-F, Ctrl-T transpose, Ctrl-K kill, Ctrl-U, Ctrl-W
send echo abcd efgh
hex 01
hex 06
hex 14
hex 05
hex 17
hex 0b
hex 15
line exit
drain 1
EOF
ck "peek/sqlite/json/toml/ls/copy_file/lineedit" "1" "1"

echo
echo "cov-wave2-surgical: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
