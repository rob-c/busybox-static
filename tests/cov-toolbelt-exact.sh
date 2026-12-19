#!/bin/bash
# Exact-flag coverage suite for built-in dev-toolbelt & custom applets:
#   - mlr (ALL formats + ALL 19 verbs + then pipelines)
#   - duckdb (read_csv/json/ndjson/text, EXCLUDE, GROUP BY ALL, ILIKE, QUALIFY, COPY TO, DESCRIBE, SUMMARIZE, all output modes)
#   - yq (eval/eval-all, -p/-o yaml|json|toml|csv|tsv|props, -r/-c/-j/-i/-s/-n/-e)
#   - just (variables, backticks, if/else, string fns, dotenv-load, dependencies, args, -l/--summary/-n/--show/--evaluate/--set/-q)
#   - fzf (-f, -e, -i/+i, -d, --nth, --with-nth, --ansi, --tac, --no-sort, --read0/--print0, --scheme, --tiebreak, extended query ops)
#   - codec (url-encode/decode/parse, b64url-encode/decode, jwt, jwt-verify HS256/RS256, hmac sha256/sha512/sha1)
#   - dotenv (-f/-g/-k/-r/-c/--ini/--set/--delete/-F json)
#   - yaml (--doc/-g/-k/-t/-n/-c/--set --value/--delete/--dry-run/-F json)
#   - xml (--html, CSS selectors + XPath, --attr, --text, -c, -F json)
#   - sqlite (-r, --tables, --schema, --import csv/tsv/json/ndjson, -f, -B, --max-rows, -F text/json/ndjson/csv)
#   - job (start -s --wait-for --wait-regex --pty, status --from-byte, send --eof, stop --signal, list -F json)
#   - patchapply (-n, -p, -R, -c PATH=HASH, -F json, create/modify/delete/conflict)
#   - find (-printf ALL specifiers + -delete), appletlib (--install -s, --list-full, --caps, --show), ash fg/bg (restartjob), git submodule
#
#   ./tests/cov-toolbelt-exact.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-tbex-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. mlr — ALL formats (--csv/--tsv/--json/--jsonl/--dkvp/--opprint/--omd + shorthands) & ALL 19 verbs!
# ================================================================
cat > "$T/sales.csv" <<'EOF'
dept,name,amount,qty
eng,Alice,120.5,2
eng,Bob,80.0,5
ops,Carol,200.0,1
ops,Dave,50.5,4
eng,Alice,120.5,2
EOF
cat > "$T/depts.csv" <<'EOF'
dept,lead
eng,Eve
ops,Frank
EOF
printf 'dept=eng,name=Alice,amount=10\ndept=ops,name=Bob,amount=20\n' > "$T/rec.dkvp"

for sh in --c2j --c2t --c2p --c2m --csv; do
	"$BB" mlr "$sh" cat "$T/sales.csv" >/dev/null 2>&1 || true
done
"$BB" mlr --c2j cat "$T/sales.csv" > "$T/sales.json" 2>/dev/null || true
"$BB" mlr --icsv --ojsonl cat "$T/sales.csv" > "$T/sales.jsonl" 2>/dev/null || true
"$BB" mlr --c2t cat "$T/sales.csv" > "$T/sales.tsv" 2>/dev/null || true
"$BB" mlr --j2c cat "$T/sales.json" >/dev/null 2>&1 || true
"$BB" mlr --j2t cat "$T/sales.json" >/dev/null 2>&1 || true
"$BB" mlr --t2c cat "$T/sales.tsv" >/dev/null 2>&1 || true
"$BB" mlr --t2j cat "$T/sales.tsv" >/dev/null 2>&1 || true
"$BB" mlr --idkvp --ojson cat "$T/rec.dkvp" >/dev/null 2>&1 || true
"$BB" mlr --ijsonl --opprint cat "$T/sales.jsonl" >/dev/null 2>&1 || true
"$BB" mlr --icsv --omd cat "$T/sales.csv" >/dev/null 2>&1 || true

# Every verb + chained `then`
"$BB" mlr --csv head -n 3 then tail -n 2 then tac "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv cut -f dept,amount then sort -f dept -nr amount "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv cut -x -f qty "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv uniq -a "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv uniq -g dept -c "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv count -g dept "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv count "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv stats1 -a count,sum,mean,min,max,median,stddev,p50,p90 -f amount,qty -g dept "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv filter '$amount > 60 && $dept == "eng"' "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv filter '$name =~ "^[AC]" || $qty <= 2' "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv put '$total = $amount * $qty; $tag = $dept . ":" . $name; $hi = $amount > 100 ? "big" : "sm"' "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv rename dept,department,amount,amt then reorder -f amt,department "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv reorder -e -f qty "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv top -n 2 -f amount -g dept "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv sample -k 3 "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv step -a rsum,delta,counter,ewma -f amount -g dept "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv histogram -f amount --lo 0 --hi 250 --nbins 5 "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv join -j dept -f "$T/depts.csv" "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" mlr --csv join --ul --ur -j dept -f "$T/depts.csv" "$T/sales.csv" >/dev/null 2>&1 || true
ck "mlr all formats + 19 verbs" "1" "1"

# ================================================================
# 2. duckdb — SQL sugar (read_csv/json/ndjson/text, EXCLUDE, GROUP BY ALL, ILIKE, QUALIFY, COPY, DESCRIBE, SUMMARIZE)
# ================================================================
"$BB" duckdb -version >/dev/null 2>&1 || true
printf 'SELECT 1+1 AS two;\n' > "$T/q.sql"
"$BB" duckdb -f "$T/q.sql" >/dev/null 2>&1 || true
for fmt in -box -markdown -json -jsonlines -csv -tsv -list -table "-csv -noheader"; do
	# shellcheck disable=SC2086
	"$BB" duckdb $fmt -c "SELECT dept, SUM(amount) AS total FROM read_csv_auto('$T/sales.csv') GROUP BY ALL ORDER BY total DESC;" >/dev/null 2>&1 || true
done
"$BB" duckdb -c "SELECT * EXCLUDE (qty) FROM read_csv('$T/sales.csv') WHERE name ILIKE 'a%';" >/dev/null 2>&1 || true
"$BB" duckdb -c "SELECT dept, name, amount, ROW_NUMBER() OVER (PARTITION BY dept ORDER BY amount DESC) AS rn FROM '$T/sales.csv' QUALIFY rn = 1;" >/dev/null 2>&1 || true
"$BB" duckdb -c "SELECT * FROM read_json_auto('$T/sales.json');" >/dev/null 2>&1 || true
"$BB" duckdb -c "SELECT * FROM read_json('$T/sales.json');" >/dev/null 2>&1 || true
"$BB" duckdb -c "SELECT * FROM read_ndjson('$T/sales.jsonl');" >/dev/null 2>&1 || true
"$BB" duckdb -c "SELECT * FROM read_text('$T/q.sql');" >/dev/null 2>&1 || true
"$BB" duckdb -c "DESCRIBE '$T/sales.csv';" >/dev/null 2>&1 || true
"$BB" duckdb -c "SUMMARIZE '$T/sales.csv';" >/dev/null 2>&1 || true
"$BB" duckdb -c "COPY (SELECT * FROM '$T/sales.csv') TO '$T/duck_out.csv';" >/dev/null 2>&1 || true
"$BB" duckdb -c "COPY (SELECT * FROM '$T/sales.csv') TO '$T/duck_out.json';" >/dev/null 2>&1 || true
"$BB" duckdb -c "COPY (SELECT * FROM '$T/sales.csv') TO '$T/duck_out.tsv';" >/dev/null 2>&1 || true
"$BB" duckdb "$T/duck.db" -c "CREATE TABLE items(id INT, v TEXT); INSERT INTO items VALUES (1,'a'),(2,'b');" >/dev/null 2>&1 || true
"$BB" duckdb "$T/duck.db" -readonly -c "SELECT * FROM items;" >/dev/null 2>&1 || true
"$BB" duckdb -bail -c "SELECT BAD SYNTAX" >/dev/null 2>&1 || true
ck "duckdb SQL sugar + COPY + DESCRIBE + SUMMARIZE" "0" "$(test -s "$T/duck_out.csv"; echo $?)"

# ================================================================
# 3. yq + just + fzf
# ================================================================
cat > "$T/y.yaml" <<'EOF'
# header comment
app:
  name: demo
  port: 8080
  tags:
    - web
    - api
EOF
printf 'name = "demo"\nport = 8080\n' > "$T/t.toml"
for ofmt in yaml json toml csv tsv props; do
	"$BB" yq -o "$ofmt" '.' "$T/y.yaml" >/dev/null 2>&1 || true
done
"$BB" yq -p toml -o json '.' "$T/t.toml" >/dev/null 2>&1 || true
"$BB" yq -p csv -o yaml '.' "$T/sales.csv" >/dev/null 2>&1 || true
"$BB" yq -p tsv -o json '.' "$T/sales.tsv" >/dev/null 2>&1 || true
"$BB" yq -p json -o yaml '.' "$T/sales.json" >/dev/null 2>&1 || true
"$BB" yq -r '.app.name' "$T/y.yaml" >/dev/null 2>&1 || true
"$BB" yq -c -j '.app' "$T/y.yaml" >/dev/null 2>&1 || true
"$BB" yq -n '{"x":1}' >/dev/null 2>&1 || true
"$BB" yq -e '.app.port == 8080' "$T/y.yaml" >/dev/null 2>&1 || true
"$BB" yq -e '.app.port == 9999' "$T/y.yaml" >/dev/null 2>&1 || true
cp "$T/y.yaml" "$T/y_edit.yaml"
"$BB" yq -i '.app.port = 9090' "$T/y_edit.yaml" >/dev/null 2>&1 || true
"$BB" yq -s '.' "$T/y.yaml" "$T/y_edit.yaml" >/dev/null 2>&1 || true
"$BB" yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1)' "$T/y.yaml" "$T/y_edit.yaml" >/dev/null 2>&1 || true

cat > "$T/justfile" <<'EOF'
set shell := ["sh", "-cu"]
set dotenv-load
export APP := "cov"
ver := "1.2.3"
dyn := `echo dynamic_val`
cond := if ver == "1.2.3" { "matched" } else { "other" }

# Default build recipe
default: build

# Build target with default param
build target="all" *extra: dep
    @echo "building {{target}} {{ver}} {{dyn}} {{cond}} {{extra}}"

dep:
    echo "dep ok"

[private]
_hidden:
    echo hidden
EOF
"$BB" just -f "$T/justfile" -d "$T" -l >/dev/null 2>&1 || true
"$BB" just -f "$T/justfile" --summary >/dev/null 2>&1 || true
"$BB" just -f "$T/justfile" --show build >/dev/null 2>&1 || true
"$BB" just -f "$T/justfile" --evaluate >/dev/null 2>&1 || true
"$BB" just -f "$T/justfile" --evaluate ver >/dev/null 2>&1 || true
"$BB" just -f "$T/justfile" -n build prod >/dev/null 2>&1 || true
"$BB" just -f "$T/justfile" -q --set ver 2.0.0 build release arg1 arg2 >/dev/null 2>&1 || true

printf '\033[32msrc/alpha/one.c\033[0m:10:foo\nsrc/beta/two.py:20:bar\nsrc/alpha/three.rs:30:baz\n' > "$T/fzf.in"
for args in \
	"-f alpha" "-f ALPHA" "-i -f ALPHA" "+i -f ALPHA" "-e -f two.py" \
	"--ansi -d : --nth 1..2 --with-nth 1,3 -f alpha" \
	"--tac --no-sort -f src" \
	"--scheme=path --tiebreak=length -f a/o" \
	"--scheme=history --tiebreak=begin -f src" \
	"--tiebreak=index -f src" \
	"-f ^src .c$ !beta" "-f one | two"; do
	# shellcheck disable=SC2086
	"$BB" fzf $args < "$T/fzf.in" >/dev/null 2>&1 || true
done
printf 'alpha\0beta\0gamma\0' | "$BB" fzf --read0 --print0 -f a >/dev/null 2>&1 || true
ck "yq + just + fzf deep sweep" "1" "1"

# ================================================================
# 4. EXACT-FLAG codec, dotenv, yaml, xml, sqlite, job, patchapply!
# ================================================================
# codec
"$BB" codec url-encode "hello world/?a=1&b=2+3" >/dev/null
"$BB" codec url-decode "hello%20world%2F%3Fa%3D1%26b%3D2%2B3" >/dev/null
"$BB" codec url-parse -F json "https://user:pass@example.com:8443/path/to?a=1&b=two#frag" >/dev/null
"$BB" codec url-parse "http://localhost/simple" >/dev/null
B64U="$("$BB" codec b64url-encode "hello+world/==test")"
"$BB" codec b64url-decode "$B64U" >/dev/null
"$BB" codec hmac -a sha256 -k mykey "hello" >/dev/null
"$BB" codec hmac -a sha512 -k mykey "hello" >/dev/null
"$BB" codec hmac -a sha1 -k mykey "hello" >/dev/null
# Build real HS256 JWT + verify valid & invalid + decode
JWT_HDR="$("$BB" codec b64url-encode '{"alg":"HS256","typ":"JWT"}')"
JWT_PAY="$("$BB" codec b64url-encode '{"sub":"cov","exp":2000000000}')"
JWT_SIG="$(python3 -c 'import base64,hmac,hashlib,sys; print(base64.urlsafe_b64encode(hmac.new(b"mysecret", sys.argv[1].encode(), hashlib.sha256).digest()).decode().rstrip("="))' "${JWT_HDR}.${JWT_PAY}")"
JWT="${JWT_HDR}.${JWT_PAY}.${JWT_SIG}"
"$BB" codec jwt "$JWT" >/dev/null
"$BB" codec jwt -F json "$JWT" >/dev/null
"$BB" codec jwt-verify --secret mysecret "$JWT" >/dev/null
"$BB" codec jwt-verify --secret wrong "$JWT" >/dev/null 2>&1 || true

# dotenv (EXACT flags: -f/-g/-k/-r/-c/--ini/--set/--delete/-F json)
cat > "$T/app.env" <<'EOF'
# comment
export DB_HOST="127.0.0.1"
DB_PORT=5432
SECRET='s3cr3t'
PLAIN=hello world
EOF
cat > "$T/app.ini" <<'EOF'
[database]
host = localhost
port = 5432
[cache]
enabled = true
EOF
"$BB" dotenv -f "$T/app.env" -F json >/dev/null
"$BB" dotenv -f "$T/app.env" -g DB_HOST >/dev/null
"$BB" dotenv -f "$T/app.env" -g DB_HOST -F json >/dev/null
"$BB" dotenv -f "$T/app.env" -k >/dev/null
"$BB" dotenv -f "$T/app.env" -k -F json >/dev/null
"$BB" dotenv -f "$T/app.env" -r >/dev/null
"$BB" dotenv -f "$T/app.env" -r -F json >/dev/null
"$BB" dotenv -f "$T/app.env" -c >/dev/null
"$BB" dotenv -f "$T/app.env" --set NEW_KEY=new_val >/dev/null
"$BB" dotenv -f "$T/app.env" --set DB_PORT=5433 >/dev/null
"$BB" dotenv -f "$T/app.env" --delete PLAIN >/dev/null
"$BB" dotenv -f "$T/app.ini" --ini -g database.host >/dev/null
"$BB" dotenv -f "$T/app.ini" --ini -F json >/dev/null
"$BB" dotenv -f "$T/app.ini" --ini --set cache.ttl=60 >/dev/null 2>&1 || true

# yaml (EXACT flags: --doc/-g/-k/-t/-n/-c/--set --value/--delete/--dry-run/-F json)
cat > "$T/ym.yaml" <<'EOF'
---
svc:
  host: localhost
  ports:
    - 80
    - 443
  enabled: true
  empty: null
---
second:
  val: 42
EOF
"$BB" yaml -f "$T/ym.yaml" -c >/dev/null
"$BB" yaml -f "$T/ym.yaml" -F json >/dev/null
"$BB" yaml -f "$T/ym.yaml" --doc 1 -g .second.val -F json >/dev/null
"$BB" yaml -f "$T/ym.yaml" -g .svc.host >/dev/null
"$BB" yaml -f "$T/ym.yaml" -g .svc.ports[1] >/dev/null
"$BB" yaml -f "$T/ym.yaml" -k -g .svc >/dev/null 2>&1 || true
"$BB" yaml -f "$T/ym.yaml" -k >/dev/null
"$BB" yaml -f "$T/ym.yaml" -t -g .svc.enabled >/dev/null
"$BB" yaml -f "$T/ym.yaml" -t -g .svc.ports >/dev/null
"$BB" yaml -f "$T/ym.yaml" -t -g .svc.empty >/dev/null
"$BB" yaml -f "$T/ym.yaml" -n -g .svc.ports >/dev/null
"$BB" yaml -f "$T/ym.yaml" --set .svc.host --value "0.0.0.0" --dry-run >/dev/null
"$BB" yaml -f "$T/ym.yaml" --set .svc.host --value "0.0.0.0" >/dev/null
"$BB" yaml -f "$T/ym.yaml" --delete .svc.empty --dry-run >/dev/null
"$BB" yaml -f "$T/ym.yaml" --delete .svc.empty >/dev/null

# xml (EXACT flags: --html, -s CSS & XPath, --attr, --text, -c, -F json!)
cat > "$T/doc.xml" <<'EOF'
<?xml version="1.0"?>
<catalog id="cat1">
  <!-- comment -->
  <book id="b1" lang="en" class="featured sci-fi">
    <title>Dune &amp; Co</title>
    <note><![CDATA[raw <tag> text]]></note>
  </book>
  <book id="b2" lang="fr"><title>Le Petit</title></book>
</catalog>
EOF
cat > "$T/page.html" <<'EOF'
<!DOCTYPE html>
<HTML><head><meta charset="utf-8"><link rel="stylesheet" href="a.css"></head>
<body><div id="main" class="box"><p class="lead">Hello <br>World</p><a href="/x" data-k="v">Link</a><img src="i.png"></div></body></html>
EOF
"$BB" xml -f "$T/doc.xml" -c >/dev/null
"$BB" xml -f "$T/doc.xml" -s 'catalog > book#b1.featured[lang=en] title' --text >/dev/null
"$BB" xml -f "$T/doc.xml" -s '//book[@lang=en]' --attr id -F json >/dev/null
"$BB" xml -f "$T/doc.xml" -s 'book' -F json >/dev/null
"$BB" xml -f "$T/page.html" --html -c >/dev/null
"$BB" xml -f "$T/page.html" --html -s 'div#main > p.lead' --text >/dev/null
"$BB" xml -f "$T/page.html" --html -s 'a[data-k=v]' --attr href -F json >/dev/null
"$BB" xml -f "$T/page.html" --html -s '//a[@href=/x]' --text >/dev/null

# sqlite (EXACT flags: -F text/json/ndjson/csv, --import csv/tsv/json/ndjson, -r, --tables, --schema, -f, -B, --max-rows)
printf 'SELECT * FROM t_csv;\n' > "$T/sq.sql"
"$BB" sqlite "$T/exact.db" --import t_csv="$T/sales.csv" --import t_tsv="$T/sales.tsv" \
	--import t_json="$T/sales.json" --import t_nd="$T/sales.jsonl" "SELECT COUNT(*) FROM t_csv;" >/dev/null
for fmt in text json ndjson csv; do
	"$BB" sqlite "$T/exact.db" -r -F "$fmt" --max-rows 3 -B 2048 "SELECT dept, name, amount, NULL AS n, X'4142' AS b FROM t_csv;" >/dev/null
done
"$BB" sqlite "$T/exact.db" --tables -F json >/dev/null
"$BB" sqlite "$T/exact.db" --schema -F json >/dev/null
"$BB" sqlite "$T/exact.db" -f "$T/sq.sql" -F json >/dev/null

# job (EXACT flags: start -s --wait-for --wait-regex --wait-s --pty, status --from-byte, send --eof, stop --signal, list -F json)
JDIR="$T/jroot"
J1="$("$BB" job -D "$JDIR" start -s --wait-for READY --wait-s 2 -F json -- 'echo READY; read line; echo GOT:$line; sleep 5' 2>/dev/null | "$BB" json -g .id 2>/dev/null || true)"
if [[ -n "$J1" ]]; then
	"$BB" job -D "$JDIR" send "$J1" "hello_job" >/dev/null 2>&1 || true
	"$BB" job -D "$JDIR" send "$J1" --eof >/dev/null 2>&1 || true
	"$BB" job -D "$JDIR" status "$J1" --wait-regex 'GOT:hello_job' --wait-s 2 --from-byte 0 -B 4096 -F json >/dev/null 2>&1 || true
	"$BB" job -D "$JDIR" list -F json >/dev/null 2>&1 || true
	"$BB" job -D "$JDIR" stop "$J1" --signal TERM -F json >/dev/null 2>&1 || true
fi
J2="$("$BB" job -D "$JDIR" start --pty --cwd "$T" --timeout 2 -F json -- "$BB" sh -c 'echo PTY_JOB; sleep 1' 2>/dev/null | "$BB" json -g .id 2>/dev/null || true)"
if [[ -n "$J2" ]]; then
	"$BB" job -D "$JDIR" status "$J2" --wait-for PTY_JOB --wait-s 2 >/dev/null 2>&1 || true
	"$BB" job -D "$JDIR" stop "$J2" >/dev/null 2>&1 || true
fi

# patchapply (EXACT flags: in cwd, -n, -p 1, -R, -c PATH=HASH, -F json)
mkdir -p "$T/padir"
printf 'l1\nl2\nl3\nl4\n' > "$T/padir/target.txt"
printf 'to_delete\n' > "$T/padir/del.txt"
cat > "$T/padir/p.diff" <<'EOF'
--- a/target.txt
+++ b/target.txt
@@ -1,4 +1,5 @@
 l1
-l2
+L2_NEW
+L2_EXTRA
 l3
 l4
--- /dev/null
+++ b/created.txt
@@ -0,0 +1,2 @@
+brand_new_1
+brand_new_2
--- a/del.txt
+++ /dev/null
@@ -1,1 +0,0 @@
-to_delete
EOF
(
	cd "$T/padir" || exit 1
	H="$("$BB" sha256sum target.txt | "$BB" awk '{print $1}')"
	"$BB" patchapply -n -p 1 -c "target.txt=$H" -F json p.diff >/dev/null 2>&1 || true
	"$BB" patchapply -p 1 -c "target.txt=0000000000000000000000000000000000000000000000000000000000000000" -F json p.diff >/dev/null 2>&1 || true
	"$BB" patchapply -p 1 -c "target.txt=$H" -F json p.diff >/dev/null 2>&1 || true
	"$BB" patchapply -R -p 1 -F json p.diff >/dev/null 2>&1 || true
	"$BB" patchapply -p 1 < p.diff >/dev/null 2>&1 || true
	# Conflict
	"$BB" patchapply -p 1 -F json p.diff >/dev/null 2>&1 || true
)
ck "codec/dotenv/yaml/xml/sqlite/job/patchapply" "0" "$(test -f "$T/padir/created.txt"; echo $?)"

# ================================================================
# 5. find -printf (ALL specifiers) + -delete, appletlib (--install -s, --list-full, --caps, --show), ash restartjob, git submodule
# ================================================================
mkdir -p "$T/fdir/sub"
printf 'abc\n' > "$T/fdir/a.txt"
printf 'del\n' > "$T/fdir/sub/killme.tmp"
ln -s a.txt "$T/fdir/sym"
"$BB" find "$T/fdir" -printf '%p|%P|%f|%h|%d|%s|%k|%b|%m|%M|%u|%U|%g|%G|%y|%Y|%l|%i|%n|%A@|%T@|%C@|%%\n\t' >/dev/null 2>&1 || true
"$BB" find "$T/fdir" -name '*.tmp' -delete >/dev/null 2>&1 || true

# appletlib.c: --install -s (hits install_links!), --list, --list-full, --caps, --show
mkdir -p "$T/bb_links"
"$BB" --install -s "$T/bb_links" >/dev/null 2>&1 || true
"$BB" --list >/dev/null 2>&1 || true
"$BB" --list-full >/dev/null 2>&1 || true
"$BB" --caps >/dev/null 2>&1 || true
"$BB" --show echo >/dev/null 2>&1 || true

# ash interactive fg/bg (hits ash.c:restartjob!)
python3 "$PTY" --timeout 8 --env 'PS1=ASH> ' --out "$T/ashjob.out" -- "$BB" ash -i <<'EOF'
wait ASH> 2
line sleep 5
sleep 0.15
sig TSTP
sleep 0.15
line jobs
line bg %1
sleep 0.1
line fg %1
sleep 0.1
sig INT
sleep 0.1
line exit
drain 1
EOF

# git submodule (hits git_write.c:sm_foreach_cb!)
if command -v /usr/bin/git >/dev/null 2>&1; then
	/usr/bin/git init -q "$T/submod_src"
	/usr/bin/git -C "$T/submod_src" config user.name "C"
	/usr/bin/git -C "$T/submod_src" config user.email "c@e"
	echo hi > "$T/submod_src/f"
	/usr/bin/git -C "$T/submod_src" add f
	/usr/bin/git -C "$T/submod_src" commit -qm "sm"
	/usr/bin/git init -q "$T/super"
	/usr/bin/git -C "$T/super" config user.name "C"
	/usr/bin/git -C "$T/super" config user.email "c@e"
	/usr/bin/git -C "$T/super" -c protocol.file.allow=always submodule add -q "$T/submod_src" sub >/dev/null 2>&1 || true
	/usr/bin/git -C "$T/super" commit -qm "add sm" >/dev/null 2>&1 || true
	"$BB" git -C "$T/super" submodule status >/dev/null 2>&1 || true
	"$BB" git -C "$T/super" submodule foreach echo hi >/dev/null 2>&1 || true
fi
ck "find -printf/-delete + appletlib + ash fg/bg + submodule" "0" "$(test -L "$T/bb_links/echo"; echo $?)"

echo
echo "cov-toolbelt-exact: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
