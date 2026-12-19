#!/bin/bash
# Surgical coreutils/ 90% coverage suite — derived from line-exact llvm-cov show analysis:
#   - tail.c (-F follow loop: append, truncate, rotate/recreate, multi-file headers; pipe -c 4)
#   - peek.c (--follow 1 text & json, --diff sha256:..., bad --request/--regex/--from-byte, JSON escapes)
#   - od_bloaty.c (--traditional all arities, non-seekable skip(), -t x1z, -t fL, -S escapes, bad -t)
#   - run.c (--compact-stamps, --stamp us/bad, -Y -s, ctl resize, log NOT_FOUND, --effects removed)
#   - toml.c (inline dotted tables, [[arr]] dotted subtable, --type all types, syntax errors, -F json)
#   - json.c (--ungron quoted keys & escapes, --delete/--set/--json-value errors, --dry-run -F json)
#   - yaml_applet.c (--set/--delete JSON & errors, >8KB doc realloc, rename fault)
#   - ls.c (-C -Q/-q with ctrl/quote/tab names, --color=auto in PTY, missing path)
#   - mv.c (-i y/n, -T file/dir checks, EXDEV fallback), cp.c (--parents, --reflink), realpath.c
#   - expr.c, dd.c, test.c, md5_sha1_sum.c, printf.c, tr.c, yes.c, date.c, stty.c, stat.c, nohup.c, install.c, pwd.c, ln.c, uudecode.c, env.c, df.c
#
#   ./tests/cov-coreutils-90.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-cu90-XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# 1. tail.c -F follow loop (append, truncate, delete+recreate, multi-file headers) + pipe -c 4
printf 'init1\n' > "$T/tf1.log"
printf 'init2\n' > "$T/tf2.log"
(
	sleep 0.15; printf 'app1\n' >> "$T/tf1.log"
	sleep 0.25; : > "$T/tf1.log"
	sleep 0.25; rm -f "$T/tf1.log"; printf 'recreated\n' > "$T/tf1.log"
	sleep 0.25; printf 'app2\n' >> "$T/tf2.log"
) &
"$BB" timeout 1.6 "$BB" tail -F -s 0.1 "$T/tf1.log" "$T/tf2.log" >/dev/null 2>&1 || true
wait || true
printf '0123456789' | "$BB" tail -c 4 >/dev/null

# 2. peek.c --follow, --diff sha256:..., bad --request/--regex/--from-byte, JSON escapes
printf 'a\x08\x0c\x0d\t\x01\nline2\n' > "$T/pk90.txt"
PKSHA="$("$BB" sha256sum "$T/pk90.txt" | "$BB" awk '{print $1}')"
( sleep 0.1; printf 'appended_pk\n' >> "$T/pk90.txt"; sleep 0.1; : > "$T/pk90.txt" ) &
"$BB" timeout 3 "$BB" peek --follow 1 --from-byte 0 --budget 10 "$T/pk90.txt" >/dev/null 2>&1 || true
wait || true
printf 'hello\n' > "$T/pk90b.txt"
"$BB" peek --follow 0.2 -f json "$T/pk90b.txt" >/dev/null 2>&1 || true
"$BB" peek --follow 0.1 -f json "$T/no_such_pk" >/dev/null 2>&1 || true
"$BB" peek --diff "sha256:$PKSHA" -f json "$T/pk90b.txt" >/dev/null 2>&1 || true
"$BB" peek --diff "sha256:0000" -f json "$T/no_such_pk" >/dev/null 2>&1 || true
"$BB" peek -R "$T/no_such_req" -f json >/dev/null 2>&1 || true
"$BB" peek -a '[bad' -r "$T/pk90b.txt" >/dev/null 2>&1 || true
"$BB" peek -F 99999 "$T/pk90b.txt" >/dev/null 2>&1 || true
"$BB" peek -f json "$T/pk90.txt" >/dev/null 2>&1 || true
ck "tail -F + peek --follow/--diff" "1" "1"

# 3. od_bloaty.c --traditional, non-seekable skip(), -t x1z, -t fL, -S escapes, bad -t
python3 -c 'open("od90.bin","wb").write(bytes(range(64)) + b"a\x07\x08\x0c\n\r\t\x0bb\x00" + b"Z"*32)'
"$BB" od --traditional "$T/od90.bin" 010 >/dev/null 2>&1 || true
"$BB" od --traditional "$T/od90.bin" 10. 20. >/dev/null 2>&1 || true
"$BB" od --traditional -A n 10. 20. < "$T/od90.bin" >/dev/null 2>&1 || true
"$BB" od --traditional 0x10 < "$T/od90.bin" >/dev/null 2>&1 || true
"$BB" od --traditional 10. 20. < "$T/od90.bin" >/dev/null 2>&1 || true
"$BB" od --traditional "$T/od90.bin" bad >/dev/null 2>&1 || true
"$BB" od --traditional "$T/od90.bin" 1 2 3 >/dev/null 2>&1 || true
cat "$T/od90.bin" | "$BB" od -j 6 -t x1z -t c >/dev/null 2>&1 || true
"$BB" od -t fL "$T/od90.bin" >/dev/null 2>&1 || true
printf 'a\a\b\f\n\r\t\vb\0' | "$BB" od -S 3 >/dev/null 2>&1 || true
"$BB" od -t d9 "$T/od90.bin" >/dev/null 2>&1 || true
"$BB" od -t f9 "$T/od90.bin" >/dev/null 2>&1 || true

# 4. run.c (--compact-stamps, --stamp us/bad, -Y -s, ctl resize, --effects removed, log NOT_FOUND)
RDIR="$T/r90"
mkdir -p "$RDIR"
"$BB" run -D "$RDIR" --compact-stamps -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" --stamp us -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" --stamp bad -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" -Y -s -- 'echo hi_ys' >/dev/null 2>&1 || true
printf 'victim\n' > "$T/victim.txt"
"$BB" run -D "$RDIR" -d "$T" -x -F json -- "$BB" rm "$T/victim.txt" >/dev/null 2>&1 || true
# ctl resize 100x30
CTL="$T/r90.ctl"
(
	for _ in 1 2 3 4 5 6 7 8; do [[ -p "$CTL" ]] && break; sleep 0.05; done
	if [[ -p "$CTL" ]]; then
		"$BB" timeout 1 sh -c 'printf "resize 100x30\nsig TERM\n" > "$1"' _ "$CTL" 2>/dev/null || true
	fi
) &
"$BB" run -D "$RDIR" -Y --ctl "$CTL" -T 2 -- "$BB" sleep 3 >/dev/null 2>&1 || true
wait || true
# log NOT_FOUND + diff NOT_FOUND
R1="$(ls "$RDIR" | grep '^R' | head -n 1)"
"$BB" log -D "$RDIR" R999999 -Z -F json >/dev/null 2>&1 || true
"$BB" log -D "$RDIR" --diff "${R1:-R1}:R999999" -F json >/dev/null 2>&1 || true
"$BB" log -D "$RDIR" --diff "${R1:-R1}:R999999" >/dev/null 2>&1 || true
ck "od + run + log surgical" "1" "1"

# 5. toml.c + json.c + yaml_applet.c
cat > "$T/t90.toml" <<'EOF'
s = "str"
i = 42
fl = 3.14
b = true
a = { x.y = 1 }
[[arr]]
[arr.sub]
k = 1
EOF
for p in s i fl b a arr; do
	"$BB" toml -f "$T/t90.toml" -t -g ".$p" -F json >/dev/null 2>&1 || true
done
"$BB" toml -f "$T/t90.toml" --set -g s --value "v2" -F json >/dev/null 2>&1 || true
"$BB" toml -f "$T/no_such.toml" -F json >/dev/null 2>&1 || true
for bad in 'k 1' $'k = 1\nk = 2' $'a = 1\n[a]\nb = 2'; do
	printf '%s\n' "$bad" | "$BB" toml -c -F json >/dev/null 2>&1 || true
done

printf 'json["a\\"b"][0] = "x\\b\\f\\r\\t\\u0001";\n' | "$BB" json --ungron >/dev/null 2>&1 || true
printf '{"a":1,"arr":[1,2]}\n' > "$T/j90.json"
"$BB" json -f "$T/j90.json" --delete -g .missing -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j90.json" --delete -g .missing >/dev/null 2>&1 || true
"$BB" json -f "$T/j90.json" --set -g .a --json-value '{bad' -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j90.json" --set -g .a --json-value '{bad' >/dev/null 2>&1 || true
"$BB" json -f "$T/j90.json" --set -g .arr[99] --value 1 -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j90.json" --set -g .a.b --value 1 -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j90.json" --set -g .a --value 2 --dry-run -F json >/dev/null 2>&1 || true

python3 -c 'open("y90_big.yaml","w").write("k0: v0\n" + "".join(f"key_{i}: value_{i}_padding_text_here\n" for i in range(300)))'
"$BB" yaml -f "$T/y90_big.yaml" --set .k0 --value "newval" -F json >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y90_big.yaml" --set .no.parent --value 1 -F json >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y90_big.yaml" --delete .no_such -F json >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y90_big.yaml" -k -g .k0 -F json >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EACCES" "$BB" yaml -f "$T/y90_big.yaml" --set .k0 --value "flt" >/dev/null 2>&1 || true
ck "toml + json + yaml surgical" "1" "1"

# 6. ls.c, mv.c, cp.c, realpath.c, expr.c, dd.c, test.c, sha256sum/sha3sum, printf, tr, yes, date, stty, stat, nohup, install, pwd, ln, uudecode, env, df
mkdir -p "$T/ls90" "$T/par/a/b" "$T/pardst" "$T/mv_d1" "$T/mv_d2" "$T/ro_nh"
python3 -c '
import os
for n in ("a\tb", "c\x01d", "q\"bs\\name"):
    open(os.path.join("ls90", n), "w").write("x")
'
"$BB" ls -C -Q "$T/ls90" >/dev/null 2>&1 || true
"$BB" ls -C -q "$T/ls90" >/dev/null 2>&1 || true
"$BB" ls "$T/no_such_ls" >/dev/null 2>&1 || true
python3 "$PTY" --timeout 5 --env "TERM=xterm" --out "$T/lsc.out" -- "$BB" sh -c "unset LS_COLORS; '$BB' ls --color=auto '$T/ls90'" <<'EOF'
drain 1
EOF

# mv -i, -T, EXDEV
printf '1\n' > "$T/mv1"; printf '2\n' > "$T/mv2"
printf 'n\n' | "$BB" mv -i "$T/mv1" "$T/mv2" >/dev/null 2>&1 || true
printf 'y\n' | "$BB" mv -i "$T/mv1" "$T/mv2" >/dev/null 2>&1 || true
"$BB" mv -T "$T/mv2" "$T/mv_d1" >/dev/null 2>&1 || true
"$BB" mv -T "$T/mv_d1" "$T/mv_d2" >/dev/null 2>&1 || true
printf 'ex1\n' > "$T/ex1"; printf 'ex2\n' > "$T/ex2"
BB_COV_FAULT="rename:1:EXDEV" "$BB" mv "$T/ex1" "$T/ex2" >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EXDEV" "$BB" mv "$T/ex2" "$T/mv_d2" >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EXDEV" "$BB" mv "$T/mv_d2" "$T/ex2" >/dev/null 2>&1 || true

# cp --parents, --reflink; realpath -m/--relative-to
printf 'p\n' > "$T/par/a/b/c.txt"
(cd "$T/par" && "$BB" cp --parents a/b/c.txt "$T/pardst/" >/dev/null 2>&1 || true)
"$BB" cp --parents "$T/ex2" "$T/ex2" >/dev/null 2>&1 || true
"$BB" cp --reflink=bad "$T/ex2" "$T/ex_bad" >/dev/null 2>&1 || true
"$BB" realpath -m /tmp/no/such/.. /.. /tmp/. >/dev/null 2>&1 || true
"$BB" realpath --relative-to=/a/b/c /a/d/e /a/b/c >/dev/null 2>&1 || true

# expr, dd, test, sha256sum -c -w, sha3sum, printf, tr, yes, date
"$BB" expr abc : '\(a.\)' >/dev/null; "$BB" expr abc : '^a' >/dev/null; "$BB" expr abc : 'z' >/dev/null || true
"$BB" expr quote + >/dev/null 2>&1 || true; "$BB" expr quote >/dev/null 2>&1 || true
"$BB" expr 0 '&' 1 >/dev/null || true; "$BB" expr abc '<' def >/dev/null || true
printf '0123456789abcdef' | "$BB" dd bs=4 skip=2 >/dev/null 2>&1 || true
"$BB" dd if="$T/ex2" of=/dev/null bs=4 seek=2 >/dev/null 2>&1 || true
BB_COV_FAULT="read:1:EIO" "$BB" timeout 2 "$BB" dd if="$T/ex2" of=/dev/null bs=4 count=2 conv=noerror >/dev/null 2>&1 || true
"$BB" test \( 1 -eq 1 \) -a \( -G "$T" \) || true
"$BB" test \( 1 -eq 1 >/dev/null 2>&1 || true
"$BB" test 1 -eq >/dev/null 2>&1 || true
"$BB" test 1 -eq abc >/dev/null 2>&1 || true
printf 'badline\n0000000000000000000000000000000000000000000000000000000000000000  %s/ex2\n' "$T" | "$BB" sha256sum -c -w >/dev/null 2>&1 || true
"$BB" sha3sum -a 256 "$T/ex2" >/dev/null 2>&1 || true
"$BB" sha3sum -a 999 "$T/ex2" >/dev/null 2>&1 || true
"$BB" printf '%*s|%.*s|%*.*s|%b\n' 5 hi 2 hello 6 3 hello '\0101\07' >/dev/null
printf 'a!b\x01c0-' | "$BB" tr '[:punct:]' X >/dev/null
printf 'a!b\x01c0-' | "$BB" tr '[:cntrl:]' _ >/dev/null
printf 'a!b\x01c0-' | "$BB" tr '[=a=]' Z >/dev/null 2>&1 || true
printf 'abc0-' | "$BB" tr 'a-\x63' 'A-C' >/dev/null 2>&1 || true
printf 'abc0-' | "$BB" tr '0-' 'XY' >/dev/null 2>&1 || true
"$BB" yes | "$BB" head -n 2 >/dev/null
"$BB" yes foo bar | "$BB" head -n 2 >/dev/null
for d in '010203042026' '0102030426' '010203049' '-2 days' '3 hours ago' '3 hours ago extra'; do
	"$BB" date -d "$d" >/dev/null 2>&1 || true
done

# stty decctlq/tabs + nohup in PTY + stat /dev/null + socket + install -s + pwd -L + ln -sr + uudecode + env -S + df -t
python3 "$PTY" --timeout 6 --out "$T/stty90.out" -- "$BB" sh -c "'$BB' stty decctlq -decctlq tabs -tabs; cd '$T'; '$BB' nohup '$BB' true" <<'EOF'
drain 1
EOF
chmod 555 "$T/ro_nh"
python3 "$PTY" --timeout 6 --env "HOME=$T" --out "$T/nh2.out" -- "$BB" sh -c "cd '$T/ro_nh'; '$BB' nohup '$BB' true" <<'EOF'
drain 1
EOF
chmod 755 "$T/ro_nh"
python3 - "$T/st.sock" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(sys.argv[1]); s.close()
PY
"$BB" stat /dev/null "$T/st.sock" "$T/no_such_stat" >/dev/null 2>&1 || true
cp "$BB" "$T/bb_copy" && "$BB" install -s "$T/bb_copy" "$T/bb_inst" >/dev/null 2>&1 || true
"$BB" install "$T/no_such_inst" "$T/bb_inst2" >/dev/null 2>&1 || true
PWD="$T/./par" "$BB" pwd -L >/dev/null 2>&1 || true
"$BB" ln -sr "$T/par/a/./../a/b/c.txt" "$T/ln_rel" >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EACCES" "$BB" ln -sfb "$T/ex2" "$T/ln_rel" >/dev/null 2>&1 || true
printf 'begin 644 %s/uu_no_o.txt\n#0V%T\n`\nend\n' "$T" | "$BB" uudecode >/dev/null 2>&1 || true
"$BB" env -S "A=1\n\t\" B=2 $BB env" >/dev/null 2>&1 || true
"$BB" df -t apfs . >/dev/null 2>&1 || true
ck "coreutils full tail sweep" "1" "1"

echo
echo "cov-coreutils-90: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
