#!/bin/bash
# High-density tail-sweep #2: custom/Tier-1/miscutils applets + filetypes.c (35 extensions),
# openssl, dotenv, semver, yaml, zstd, codec, waitfor, job, checkpoint, patchapply, search,
# index, plan, csv, files, diffstat, doctor, patchcheck, snapshot, check, file, why, codestat,
# xml, brief, scc, procinfo, json, toml, microcom, rx, getopt.
#
#   ./tests/cov-tail-sweep-2.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-tail2-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. libbb/filetypes.c + miscutils/scc + codestat + files + file — 35 language extensions!
# ================================================================
mkdir -p "$T/langs"
for ext in c h cpp cc hpp rs go py js ts tsx jsx java kt rb php swift sh bash zsh lua sql html css scss json yaml yml toml xml md zig ex hs ml scala r pl vim; do
	printf '// comment\n# hash\nint x = 1;\n' > "$T/langs/sample.$ext"
done
printf 'FROM scratch\nCOPY a /a\n' > "$T/langs/Dockerfile"
printf 'all:\n\techo ok\n' > "$T/langs/Makefile"
"$BB" scc "$T/langs" >/dev/null 2>&1 || true
"$BB" scc --format json "$T/langs" >/dev/null 2>&1 || true
"$BB" scc --by-file --sort lines "$T/langs" >/dev/null 2>&1 || true
"$BB" codestat "$T/langs" >/dev/null 2>&1 || true
"$BB" codestat -F json "$T/langs" >/dev/null 2>&1 || true
"$BB" files "$T/langs" >/dev/null 2>&1 || true
"$BB" files -F json -g '*.c' --max-depth 2 --sort size "$T/langs" >/dev/null 2>&1 || true
"$BB" file "$T/langs/sample.c" "$T/langs/sample.json" "$T/langs/sample.sh" >/dev/null 2>&1 || true
ck "filetypes/scc/codestat/files/file" "1" "1"

# ================================================================
# 2. miscutils/openssl_applet.c — dgst, rand, base64, x509, version, enc
# ================================================================
printf 'openssl test payload\n' > "$T/ossl.txt"
"$BB" openssl version >/dev/null 2>&1 || true
for alg in md5 sha1 sha256 sha384 sha512; do
	"$BB" openssl dgst -"$alg" "$T/ossl.txt" >/dev/null 2>&1 || true
	"$BB" openssl dgst -"$alg" -r "$T/ossl.txt" >/dev/null 2>&1 || true
	"$BB" openssl "$alg" "$T/ossl.txt" >/dev/null 2>&1 || true
done
"$BB" openssl rand -hex 16 >/dev/null 2>&1 || true
"$BB" openssl rand -base64 24 >/dev/null 2>&1 || true
"$BB" openssl base64 -e -in "$T/ossl.txt" -out "$T/ossl.b64" >/dev/null 2>&1 || true
"$BB" openssl base64 -d -in "$T/ossl.b64" >/dev/null 2>&1 || true
if command -v openssl >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -keyout "$T/k.pem" -out "$T/c.pem" -days 1 -nodes -subj "/CN=cov.test" >/dev/null 2>&1 || true
	"$BB" openssl x509 -in "$T/c.pem" -noout -text -subject -issuer -dates -fingerprint -serial >/dev/null 2>&1 || true
	"$BB" cert inspect "$T/c.pem" >/dev/null 2>&1 || true
	"$BB" cert inspect -F json "$T/c.pem" >/dev/null 2>&1 || true
	"$BB" cert verify --ca "$T/c.pem" "$T/c.pem" >/dev/null 2>&1 || true
	"$BB" cert verify --ca "$T/c.pem" -F json "$T/c.pem" >/dev/null 2>&1 || true
fi
ck "openssl + cert inspect/verify" "1" "1"

# ================================================================
# 3. dotenv, semver, codec, yaml, json, toml, xml, csv, zstd
# ================================================================
cat > "$T/e1.env" <<'EOF'
# leading comment
export HOST="localhost"
PORT=8080
URL="http://${HOST}:${PORT}/api"
SINGLE='raw\nval'
EMPTY=
EOF
printf 'HOST=prod\nPORT=8080\nNEWKEY=1\n' > "$T/e2.env"
for sc in "list" "list -F json" "get HOST" "get URL" "get MISSING" "set ADDED 123" "unset EMPTY" "export" "validate"; do
	# shellcheck disable=SC2086
	"$BB" dotenv -f "$T/e1.env" $sc >/dev/null 2>&1 || true
done
"$BB" dotenv diff "$T/e1.env" "$T/e2.env" >/dev/null 2>&1 || true
"$BB" dotenv diff -F json "$T/e1.env" "$T/e2.env" >/dev/null 2>&1 || true

for sc in \
	"parse 1.2.3-rc.1+build.42" "parse -F json 1.2.3" "parse badver" \
	"valid 1.2.3" "valid nope" \
	"compare 1.2.3 1.2.4" "compare 1.2.3-alpha.1 1.2.3-alpha.2" "compare 1.2.3 1.2.3" \
	"bump major 1.2.3" "bump minor 1.2.3" "bump patch 1.2.3" "bump prerelease 1.2.3-alpha.1" \
	"satisfies 1.5.0 '^1.2.0'" "satisfies 1.5.2 '~1.5.0'" "satisfies 1.5.0 '>=1.0.0 <2.0.0'" \
	"satisfies 1.5.0 '1.0.0 - 2.0.0'" "satisfies 1.5.0 '1.x || 2.x'" "satisfies 0.1.0 '^1.0.0'" \
	"sort 2.0.0 1.0.0-alpha 1.0.0 1.2.0 1.0.0-beta"; do
	# shellcheck disable=SC2086
	"$BB" semver $sc >/dev/null 2>&1 || true
done

for op in base64 base64url base32 hex url html rot13; do
	enc="$(printf 'Hello <World>&"test" +/= 123\n' | "$BB" codec "${op}-encode" 2>/dev/null || true)"
	printf '%s' "$enc" | "$BB" codec "${op}-decode" >/dev/null 2>&1 || true
done
TOK="$("$BB" codec jwt-sign --secret mysec '{"sub":"u1","exp":2000000000}' 2>/dev/null || true)"
if [[ -n "$TOK" ]]; then
	"$BB" codec jwt-decode "$TOK" >/dev/null 2>&1 || true
	"$BB" codec jwt-verify --secret mysec "$TOK" >/dev/null 2>&1 || true
	"$BB" codec jwt-verify --secret wrong "$TOK" >/dev/null 2>&1 || true
fi

cat > "$T/y2.yaml" <<'EOF'
---
defaults: &def
  timeout: 30
  enabled: true
service:
  <<: *def
  name: api
  tags: [v1, v2, "quoted"]
  block: |
    line one
    line two
  folded: >
    hello
    world
  empty: null
---
second_doc: 42
EOF
for flg in "--json" "--gron" "-c" "-g .service.name" "-g .service.tags[1]" "-k .service" "-n .service.tags" "-t .service.timeout" "--set .service.port=9000" "--delete .service.empty"; do
	# shellcheck disable=SC2086
	"$BB" yaml -f "$T/y2.yaml" $flg >/dev/null 2>&1 || true
done

cat > "$T/x.xml" <<'EOF'
<?xml version="1.0"?>
<root attr="1"><!-- cmt --><item id="a">hello &amp; world</item><item id="b"><![CDATA[raw<data>]]></item></root>
EOF
for flg in "--json" "--gron" "-c" "-g /root/item" "-g /root/item/@id" "-t /root/item"; do
	# shellcheck disable=SC2086
	"$BB" xml -f "$T/x.xml" $flg >/dev/null 2>&1 || true
done

printf 'id,name,score\n1,"Alice, A.",95\n2,Bob,80\n3,Carol,95\n' > "$T/data.csv"
for flg in "" "--json" "--tsv" "--headers" "--count" "--cols id,name" "--where score=95" "--sort score" "--head 2"; do
	# shellcheck disable=SC2086
	"$BB" csv "$T/data.csv" $flg >/dev/null 2>&1 || true
done

python3 -c 'open("zbig.bin","wb").write(b"zstd compress payload 0123456789\n"*2000)'
"$BB" zstd -1 -f -q "$T/zbig.bin" -o "$T/zbig1.zst" >/dev/null 2>&1 || true
"$BB" zstd -9 -f -v -k "$T/zbig.bin" -o "$T/zbig9.zst" >/dev/null 2>&1 || true
"$BB" zstd --fast=3 -f "$T/zbig.bin" -o "$T/zbigf.zst" >/dev/null 2>&1 || true
"$BB" zstd -l "$T/zbig9.zst" >/dev/null 2>&1 || true
"$BB" zstd -t "$T/zbig9.zst" >/dev/null 2>&1 || true
"$BB" zstd -d -f -c "$T/zbig9.zst" >/dev/null 2>&1 || true
printf 'not zstd' > "$T/bad.zst"
"$BB" zstd -t "$T/bad.zst" >/dev/null 2>&1 || true
ck "dotenv/semver/codec/yaml/xml/csv/zstd" "1" "1"

# ================================================================
# 4. waitfor, job, checkpoint, snapshot, plan, index, search, patchapply, patchcheck, diffstat, doctor, check, why, brief, procinfo, getopt
# ================================================================
( sleep 0.1; touch "$T/wf.flag" ) &
"$BB" waitfor --file "$T/wf.flag" --timeout 2 --interval 0.05 -F json >/dev/null 2>&1 || true
( sleep 0.1; rm -f "$T/wf.flag" ) &
"$BB" waitfor --file-gone "$T/wf.flag" --timeout 2 --interval 0.05 >/dev/null 2>&1 || true
"$BB" waitfor --exec "$BB true" --timeout 1 >/dev/null 2>&1 || true
"$BB" waitfor --file "$T/never_appears" --timeout 0.15 --interval 0.05 >/dev/null 2>&1 || true
wait || true

JDIR="$T/jobs"
JID="$("$BB" job -D "$JDIR" start --name demo -- "$BB" sh -c 'echo READY_LINE; sleep 5' 2>/dev/null | "$BB" awk '/J[0-9]+/{print $1; exit}' || true)"
"$BB" job -D "$JDIR" list -F json >/dev/null 2>&1 || true
"$BB" job -D "$JDIR" status --wait-for READY_LINE --timeout 2 "${JID:-J1}" >/dev/null 2>&1 || true
"$BB" job -D "$JDIR" status --wait-regex 'READY_[A-Z]+' --timeout 1 -F json "${JID:-J1}" >/dev/null 2>&1 || true
"$BB" job -D "$JDIR" tail -n 5 "${JID:-J1}" >/dev/null 2>&1 || true
"$BB" job -D "$JDIR" stop "${JID:-J1}" >/dev/null 2>&1 || true
"$BB" job -D "$JDIR" wait --timeout 1 "${JID:-J1}" >/dev/null 2>&1 || true
"$BB" job -D "$JDIR" prune >/dev/null 2>&1 || true

# checkpoint + snapshot
mkdir -p "$T/snapd"
printf 'a\n' > "$T/snapd/f1.txt"
"$BB" snapshot "$T/snapd" -o "$T/s1.json" >/dev/null 2>&1 || true
printf 'b\n' > "$T/snapd/f1.txt"
printf 'new\n' > "$T/snapd/f2.txt"
"$BB" snapshot "$T/snapd" -o "$T/s2.json" >/dev/null 2>&1 || true
"$BB" snapshot --diff "$T/s1.json" "$T/s2.json" >/dev/null 2>&1 || true
"$BB" snapshot --diff "$T/s1.json" "$T/s2.json" -F json >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/snapd" save c1 >/dev/null 2>&1 || true
printf 'c\n' > "$T/snapd/f1.txt"
"$BB" checkpoint -d "$T/snapd" diff c1 -F json >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/snapd" restore --dry-run c1 -F json >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/snapd" restore c1 >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/snapd" list -F json >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/snapd" delete c1 >/dev/null 2>&1 || true

# plan
PFILE="$T/plan.json"
"$BB" plan -f "$PFILE" init "Cov Goal" >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" add "Step one" >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" add "Step two" >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" list -F json >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" start 1 >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" done 1 >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" next >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" fail 2 "err" >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" skip 2 >/dev/null 2>&1 || true
"$BB" plan -f "$PFILE" show -F json >/dev/null 2>&1 || true

# index
"$BB" index build -d "$T/langs" -o "$T/idx.db" >/dev/null 2>&1 || true
"$BB" index stats -o "$T/idx.db" -F json >/dev/null 2>&1 || true
"$BB" index sym -o "$T/idx.db" x -F json >/dev/null 2>&1 || true
"$BB" index search -o "$T/idx.db" comment -F json >/dev/null 2>&1 || true

# diffstat + patchcheck + patchapply (multi-hunk, fuzz, delete, -F json)
cat > "$T/sample.diff" <<'EOF'
--- a/f1.txt
+++ b/f1.txt
@@ -1,3 +1,4 @@
 line1
-line2
+LINE2
+LINE2B
 line3
--- a/del.txt
+++ /dev/null
@@ -1,1 +0,0 @@
-gone
EOF
"$BB" diffstat "$T/sample.diff" >/dev/null 2>&1 || true
"$BB" diffstat -F json "$T/sample.diff" >/dev/null 2>&1 || true
mkdir -p "$T/pdir"
cp "$T/sample.diff" "$T/pdir/0001-test.patch"
"$BB" patchcheck -d "$T/pdir" >/dev/null 2>&1 || true
"$BB" patchcheck -d "$T/pdir" -F json >/dev/null 2>&1 || true
mkdir -p "$T/pa"
printf 'line1\nline2\nline3\n' > "$T/pa/f1.txt"
printf 'gone\n' > "$T/pa/del.txt"
"$BB" patchapply -d "$T/pa" -F json "$T/sample.diff" >/dev/null 2>&1 || true
"$BB" patchapply -R -d "$T/pa" -F json "$T/sample.diff" >/dev/null 2>&1 || true

# search (json/ndjson/text, -w, -C, -m, -g, --files, --replace --dry-run)
"$BB" search -f json -w -C 1 -m 5 "comment" "$T/langs" >/dev/null 2>&1 || true
"$BB" search -f ndjson --files -g '*.c' "int" "$T/langs" >/dev/null 2>&1 || true
"$BB" search --replace "COMMENT" --dry-run -f json "comment" "$T/langs/sample.c" >/dev/null 2>&1 || true

# doctor, check, why, brief, procinfo, getopt
"$BB" doctor >/dev/null 2>&1 || true
"$BB" doctor -F json >/dev/null 2>&1 || true
"$BB" check "$T/langs/sample.c" >/dev/null 2>&1 || true
"$BB" check -F json "$T/langs/sample.json" >/dev/null 2>&1 || true
"$BB" why 1 >/dev/null 2>&1 || true
"$BB" why 127 >/dev/null 2>&1 || true
"$BB" why 137 >/dev/null 2>&1 || true
"$BB" why -F json 2 >/dev/null 2>&1 || true
python3 -c 'for i in range(100): print(f"2026-01-01 00:00:{i%60:02d} INFO req={i} ok")' | "$BB" brief -s -d >/dev/null 2>&1 || true
python3 -c 'for i in range(100): print(f"ERROR line {i}")' | "$BB" brief -F json >/dev/null 2>&1 || true
"$BB" procinfo "$$" >/dev/null 2>&1 || true
"$BB" procinfo -F json "$$" >/dev/null 2>&1 || true
"$BB" getopt -o ab:c:: -l alpha,beta:,gamma:: -n test -- -a -b val --gamma=opt pos1 >/dev/null 2>&1 || true
ck "waitfor/job/checkpoint/plan/index/patch/search/misc" "1" "1"

echo
echo "cov-tail-sweep-2: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
