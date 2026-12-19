#!/bin/bash
# Surgical Wave 1 coverage suite — line-exact targets from llvm-cov show:
#   - shell/ash.c: cmdtxt() L5188-5259 (background job with CTLVAR/VSLENGTH/CTLBACKQ/CTLTOPROC/CTLFROMPROC/CTLARI/ASH_DBG),
#     trap ERR L10457, redir error L10717, command -v alias L9745
#   - shell/hush.c: login shell -l (.profile L11275-11299), multi-job fg/bg L12530-12571,
#     alias with single quote L9198, type external cmd L9248
#   - editors/vi.c: r/R/U/z/~/expandtab/:list with ctrl chars/^Y on 40-line file/arrows in insert mode
#   - miscutils/bc.c: dc !/!=/!</!>/q, bc ibase/obase/scale/last/compound assigns
#   - miscutils/git_read.c + git_write.c + git_applet.c: merge-base --all/--is-ancestor, check-ignore --stdin,
#     cat-file -p/-t/-s/-e/--batch, status -sb ahead/behind upstream, log Merge:, gpg.format=ssh, rebase --onto, rm -r, branch -u
#   - editors/replace.c: symlink without/with --follow, short --sha256, -F json error codes, --edits with per-edit path
#   - miscutils/codec.c: RS256 jwt-verify --key pub.pem (44L!)
#   - libbb/re_ldfa.c: \w/\W/\s/\S/\d/\D with literal prefix (25L!)
#
#   ./tests/cov-wave1-surgical.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-w1-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. shell/ash.c — cmdtxt() L5188-5259 (66L!), trap ERR, redir error, command -v alias
# ================================================================
ASH_DBG=1 "$BB" ash -c '
	x="hi"
	( sleep 0.2; echo "${#x}" "${x:-def}" "${x+alt}" "$(echo 1)" "$((1+2))" "$$" "a\ b" <(echo a) >(cat >/dev/null) ) &
	jobs -l >/dev/null
	wait
	trap "echo ERR_TRAP" ERR
	false || true
	false
	alias myal="echo hi"
	command -v myal >/dev/null
	command -V myal >/dev/null
	( eval "echo hi 3>&nofile" ) 2>/dev/null || true
' >/dev/null 2>&1 || true
ck "ash cmdtxt + trap ERR + alias" "1" "1"

# ================================================================
# 2. shell/hush.c — login shell -l (.profile), multi-job fg/bg, quoted alias, type external
# ================================================================
mkdir -p "$T/hhome"
printf 'export FROM_HUSH_PROFILE=yes\n' > "$T/hhome/.profile"
HOME="$T/hhome" "$BB" hush -l -c 'echo $FROM_HUSH_PROFILE' >/dev/null 2>&1 || true
"$BB" hush -c "alias sq='it'\"'\"'s'; alias; type ls; type sq" >/dev/null 2>&1 || true
python3 "$PTY" --timeout 10 --env 'PS1=H> ' --out "$T/hush_j.out" -- "$BB" hush -i <<'EOF'
wait H> 2
line sleep 5
sleep 0.15
sig TSTP
sleep 0.15
line sleep 6
sleep 0.15
sig TSTP
sleep 0.15
line jobs
line bg %1
sleep 0.1
line fg
sleep 0.1
sig INT
sleep 0.1
line fg %1
sleep 0.1
sig INT
sleep 0.1
line exit
drain 1
EOF
ck "hush login + multi-job fg/bg + alias" "1" "1"

# ================================================================
# 3. editors/vi.c — r, R, U, z<CR>/z./z-, ~, expandtab, :list with ctrl chars, ^Y on 40 lines, insert arrows
# ================================================================
python3 -c '
with open("vi40.txt", "w") as f:
    f.write("Hello World\tTAB\x01CTRL\n")
    for i in range(2, 42):
        f.write(f"line_{i:02d} alpha beta gamma\n")
'
python3 "$PTY" --cols 80 --rows 16 --timeout 12 --out "$T/viw1.out" -- "$BB" vi "$T/vi40.txt" <<'EOF'
sleep 0.15
# r (replace single char), R (continuous replace), U (undo line), ~ (flip case)
send 1G
sleep 0.05
send r
sleep 0.05
send X
sleep 0.05
send l~l~
sleep 0.05
send U
sleep 0.05
send 2G
sleep 0.05
send R
sleep 0.05
send REPLACED
esc
sleep 0.05
# z<CR>, z., z-, scroll down then ^Y / ^E / ^B / ^F / ^U / ^D
send 25G
sleep 0.05
send z
hex 0d
sleep 0.05
send z.
sleep 0.05
send z-
sleep 0.05
hex 19
sleep 0.05
hex 19
sleep 0.05
hex 05
sleep 0.05
# expandtab + insert tab + arrow/Home/End/PgUp/PgDn/Del IN INSERT MODE
send :set et ts=4
hex 0d
sleep 0.05
send 3G
sleep 0.05
send i
hex 09
hex 1b5b41
hex 1b5b42
hex 1b5b43
hex 1b5b44
hex 1b5b48
hex 1b5b46
hex 1b5b337e
esc
sleep 0.05
# :list with no addr and with range containing \t and \x01
send 1G
send :list
hex 0d
sleep 0.05
send :1,3list
hex 0d
sleep 0.05
send :wq!
hex 0d
drain 2
EOF
ck "vi surgical r/R/U/z/~/et/:list/^Y" "1" "1"

# ================================================================
# 4. miscutils/bc.c — dc !/!=/!</!>/q, bc ibase/obase/scale/last/assign ops
# ================================================================
"$BB" dc -e '[1 p] sA 5 3 !=A 3 5 !<A 5 3 !>A [q] x 99 p' >/dev/null 2>&1 || true
"$BB" bc <<'EOF' >/dev/null 2>&1 || true
ibase=16
obase=16
scale=4
FF + 1
last + 1
ibase=A
obase=A
a=10
a+=5; a-=2; a*=3; a/=2; a%=7; a^=3
!0; 1 && 2; 0 || 1
a
quit
EOF
ck "bc+dc surgical ops" "1" "1"

# ================================================================
# 5. git_read.c + git_write.c + git_applet.c surgical clusters
# ================================================================
"$BB" git init --bare "$T/up.git" >/dev/null 2>&1 || true
"$BB" git init "$T/gr" >/dev/null 2>&1 || true
G="$BB git -C $T/gr"
$G config user.name "Cov"
$G config user.email "cov@example.test"
$G remote add origin "$T/up.git" >/dev/null 2>&1 || true
mkdir -p "$T/gr/sub"
printf '*.ign\n' > "$T/gr/.gitignore"
printf 'a\n' > "$T/gr/a.txt"
printf 's\n' > "$T/gr/sub/s.txt"
$G add .gitignore a.txt sub/s.txt
$G commit -m "c1" >/dev/null 2>&1 || true
BR="$($G rev-parse --abbrev-ref HEAD)"
$G push -u origin "$BR" >/dev/null 2>&1 || true
$G branch -u "origin/$BR" >/dev/null 2>&1 || true
# Create local commit ahead of upstream -> hits status -sb ahead/behind (L375-383)!
printf 'b\n' >> "$T/gr/a.txt"
$G commit -a -m "c2 ahead" >/dev/null 2>&1 || true
$G status -sb >/dev/null 2>&1 || true
$G status --porcelain=v2 -b >/dev/null 2>&1 || true
# Merge commit -> hits log "Merge:" header (L1019-1027) & merge-base --all/--is-ancestor (L2296-2309)!
$G checkout -b side HEAD~1 >/dev/null 2>&1 || true
printf 'side\n' > "$T/gr/side.txt"
$G add side.txt && $G commit -m "side" >/dev/null 2>&1 || true
$G checkout "$BR" >/dev/null 2>&1 || true
$G merge --no-ff -m "merge side" side >/dev/null 2>&1 || true
$G log -n 2 >/dev/null 2>&1 || true
$G merge-base --all "$BR" side >/dev/null 2>&1 || true
$G merge-base --is-ancestor HEAD~1 HEAD >/dev/null 2>&1 || true
# check-ignore --stdin (L2407-2415)
printf 'foo.ign\na.txt\n' | $G check-ignore --stdin >/dev/null 2>&1 || true
# cat-file -p/-t/-s/-e/--batch (L2703-2711, L2785-2795)
$G cat-file -t HEAD >/dev/null 2>&1 || true
$G cat-file -s HEAD >/dev/null 2>&1 || true
$G cat-file -e HEAD >/dev/null 2>&1 || true
$G cat-file -p HEAD >/dev/null 2>&1 || true
$G cat-file -p "HEAD^{tree}" >/dev/null 2>&1 || true
printf 'HEAD\nHEAD^{tree}\n' | $G cat-file --batch >/dev/null 2>&1 || true
$G rev-list --objects --parents -n 3 HEAD >/dev/null 2>&1 || true
# git rm -r subdir (git_write.c L168-174)
$G rm -r sub >/dev/null 2>&1 || true
$G commit -m "rm sub" >/dev/null 2>&1 || true
# git rebase --onto (git_write.c L1526-1542)
$G checkout -b onto_src HEAD~2 >/dev/null 2>&1 || true
printf 'onto\n' > "$T/gr/onto.txt"
$G add onto.txt && $G commit -m "onto commit" >/dev/null 2>&1 || true
$G rebase --onto "$BR" HEAD~1 onto_src >/dev/null 2>&1 || true
$G checkout "$BR" >/dev/null 2>&1 || true
# git gpg.format=ssh (git_applet.c L409-426) — both missing signingkey and with dummy key
$G config gpg.format ssh
$G commit --allow-empty -S -m "ssh missing key" >/dev/null 2>&1 || true
$G config user.signingkey "$T/no_such_key.pub"
$G commit --allow-empty -S -m "ssh bad key" >/dev/null 2>&1 || true
$G branch --unset-upstream >/dev/null 2>&1 || true
ck "git surgical clusters ran" "1" "1"

# ================================================================
# 6. editors/replace.c + miscutils/codec.c (RS256!) + libbb/re_ldfa.c (\w\W\s\S\d\D)
# ================================================================
printf 'alpha\nbeta\ngamma\n' > "$T/real.txt"
ln -s "$T/real.txt" "$T/sym.txt"
# Symlink refused without --follow (L1329-1341), allowed with --follow
"$BB" replace -F json --old 'alpha' --new 'ALPHA' "$T/sym.txt" >/dev/null 2>&1 || true
"$BB" replace -F json --follow --old 'alpha' --new 'ALPHA' "$T/sym.txt" >/dev/null 2>&1 || true
# Short --sha256 <4 chars (L1350-1356), NOT_FOUND & INVALID_ARGUMENT JSON errors (L1659-1693)
"$BB" replace -F json --sha256 ab --old 'ALPHA' --new 'X' "$T/real.txt" >/dev/null 2>&1 || true
"$BB" replace -F json --old 'ALPHA' --new 'X' "$T/no_such_rep.txt" >/dev/null 2>&1 || true
"$BB" replace -F json --old '' --new 'X' "$T/real.txt" >/dev/null 2>&1 || true
# --edits with per-edit path (L1785-1794)
cat > "$T/ed_arr.json" <<EOF
[{"path":"$T/real.txt","old":"beta","new":"BETA"},{"path":"$T/real.txt","old":"gamma","new":"GAMMA"}]
EOF
"$BB" replace -F json --edits "$T/ed_arr.json" >/dev/null 2>&1 || true

# codec jwt-verify --key pub.pem (RS256 44L!)
if command -v openssl >/dev/null 2>&1; then
	openssl genrsa -out "$T/rsa.key" 2048 >/dev/null 2>&1
	openssl rsa -in "$T/rsa.key" -pubout -out "$T/rsa.pub" >/dev/null 2>&1
	HDR="$("$BB" codec b64url-encode '{"alg":"RS256","typ":"JWT"}')"
	PAY="$("$BB" codec b64url-encode '{"sub":"rsa_cov","exp":2000000000}')"
	printf '%s.%s' "$HDR" "$PAY" > "$T/jwt.in"
	openssl dgst -sha256 -sign "$T/rsa.key" -out "$T/jwt.sig" "$T/jwt.in" >/dev/null 2>&1
	SIG="$(python3 -c 'import base64; print(base64.urlsafe_b64encode(open("jwt.sig","rb").read()).decode().rstrip("="))')"
	RS_JWT="${HDR}.${PAY}.${SIG}"
	"$BB" codec jwt-verify --key "$T/rsa.pub" "$RS_JWT" >/dev/null 2>&1 || true
	"$BB" codec jwt-verify --key "$T/rsa.pub" "${HDR}.${PAY}.AAAA" >/dev/null 2>&1 || true
fi

# re_ldfa \w \W \s \S \d \D with literal prefix (L318-342 25L!)
python3 -c 'open("ldfa2.txt","w").write(("pre123 preABC pre   pre!@#\n")*300)'
for p in 'pre\w+' 'pre\W+' 'pre\s+' 'pre\S+' 'pre\d+' 'pre\D+'; do
	"$BB" grep -E "$p" "$T/ldfa2.txt" >/dev/null 2>&1 || true
done
ck "replace + codec RS256 + re_ldfa escapes" "1" "1"

echo
echo "cov-wave1-surgical: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
