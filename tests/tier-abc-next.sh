#!/bin/bash
# Comprehensive tests for Tiers A, B, and C:
#   Tier A: peek --around/--from-byte, tar --zstd / .tar.zst, run -t --brief,
#           run --ctl, --jsonl-chunks idle_ms, job start/status/send/stop/list
#   Tier B: ast (def/query/diff/dump/langs, 14 grammars), outline C++/Java,
#           lua bb.* (pcre, zstd, sqlite, treesitter, glob), sqlite --import,
#           index (build/sym/search/stats)
#   Tier C: yaml, json --gron/--ungron, cert inspect/verify, codec jwt-verify,
#           xml/html selectors, fswatch, codestat, procinfo, search --replace
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

PASS=0
FAIL=0
ck() {
	local name="$1" want="$2" got="$3"
	if [[ "$got" == "$want" ]]; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: want [$want], got [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}
ck_re() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: expected regex [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}

echo "== Tier A: peek, tar --zstd, run -t --brief, run --ctl, job =="
printf 'alpha\nbeta\ngamma\n' > pk.txt
ck "peek rejects --around + --from-byte rc=2" "2" "$("$BB" peek --around beta --from-byte 2 pk.txt >/dev/null 2>&1; echo $?)"

mkdir -p tsrc && printf 'hello tar zstd\n' > tsrc/hello.txt
"$BB" tar --zstd -cf out.tar.zst tsrc
mkdir -p tout1 tout2
"$BB" tar -xf out.tar.zst -C tout1
ck "tar auto-detect .tar.zst" "hello tar zstd" "$(cat tout1/tsrc/hello.txt)"
"$BB" tar -acf auto.tar.zst tsrc
"$BB" tar --zstd -xf auto.tar.zst -C tout2
ck "tar -acf .tar.zst + --zstd -xf" "hello tar zstd" "$(cat tout2/tsrc/hello.txt)"

TB="$("$BB" run -t --brief both -- "$BB" sh -c 'for i in 1 2 3 4 5; do echo same; done; echo end')"
ck_re "run -t --brief collapses repeats" '\(5x ' "$TB"
ck_re "run -t --brief keeps trailing line" 'end' "$TB"

JLC="$("$BB" run --jsonl-chunks -- "$BB" sh -c 'printf "prompt> "; sleep 0.15; printf "ok\n"')"
ck_re "run --jsonl-chunks emits idle_ms" '"idle_ms":[0-9]+' "$JLC"

# job start / status / send / stop / list (exercises run --ctl!)
JROOT="$TMP/jroot"
JS="$("$BB" job -D "$JROOT" start -F json --wait-for READY --wait-s 3 -- "$BB" sh -c 'echo READY; read line; echo "GOT:$line"; sleep 5')"
ck "job start json valid" "0" "$(printf '%s\n' "$JS" | "$BB" json -c >/dev/null 2>&1; echo $?)"
JID="$(printf '%s\n' "$JS" | "$BB" json -g .job)"
ck "job start matched READY" "true" "$(printf '%s\n' "$JS" | "$BB" json -g .matched)"
"$BB" job -D "$JROOT" send "$JID" "hello-ctl"
JST="$("$BB" job -D "$JROOT" status "$JID" --wait-for "GOT:hello-ctl" --wait-s 3 -F json)"
ck "job send+status received stdin over ctl.sock" "true" "$(printf '%s\n' "$JST" | "$BB" json -g .matched)"
JL="$("$BB" job -D "$JROOT" list -F json)"
ck "job list json valid" "0" "$(printf '%s\n' "$JL" | "$BB" json -c >/dev/null 2>&1; echo $?)"
"$BB" job -D "$JROOT" stop "$JID" -F json >/dev/null
JST2="$("$BB" job -D "$JROOT" status "$JID" -F json)"
ck "job stop ended process" "false" "$(printf '%s\n' "$JST2" | "$BB" json -g .running)"

echo "== Tier B: ast, outline C++/Java, lua bb.*, sqlite --import, index =="
# floor, not a fixed count: 0.10.0 ships 53 grammars
ck "ast langs >= 14" "1" "$("$BB" ast langs | "$BB" wc -l | "$BB" awk '{print ($1 >= 14)}')"

cat > v1.py <<'EOF'
def keep(x):
    return x

def change(x):
    return x + 1

def gone():
    return 0
EOF
cat > v2.py <<'EOF'
def keep(x):
    return x

def change(x):
    return x + 2

def added(y):
    return y * 3
EOF
ADEF="$("$BB" ast def v1.py change -F json)"
ck "ast def json valid" "0" "$(printf '%s\n' "$ADEF" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "ast def matches count=1" "1" "$(printf '%s\n' "$ADEF" | "$BB" json -g .count)"
ck_re "ast def includes sha256 version" '"version":"sha256:[0-9a-f]{64}"' "$ADEF"

ADIFF="$("$BB" ast diff v1.py v2.py -F json)"
ck "ast diff json valid" "0" "$(printf '%s\n' "$ADIFF" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "ast diff added=1" "1" "$(printf '%s\n' "$ADIFF" | "$BB" json -g .added)"
ck "ast diff removed=1" "1" "$(printf '%s\n' "$ADIFF" | "$BB" json -g .removed)"
ck "ast diff modified=1" "1" "$(printf '%s\n' "$ADIFF" | "$BB" json -g .modified)"

AQ="$("$BB" ast query '(function_definition name: (identifier) @fn)' v1.py)"
ck "ast query finds 3 python fns" "3" "$(printf '%s\n' "$AQ" | "$BB" wc -l | "$BB" tr -d ' ')"
ck_re "ast dump produces sexp" 'function_definition' "$("$BB" ast dump v1.py)"

cat > demo.cpp <<'EOF'
class Widget {
public:
    int render(int x) { return x + 1; }
};
EOF
cat > Demo.java <<'EOF'
public class Demo {
    public int calc(int a) { return a * 2; }
}
EOF
ck_re "outline C++ class Widget" ':class:.*Widget' "$("$BB" outline demo.cpp)"
ck_re "outline Java class Demo" ':class:.*Demo' "$("$BB" outline Demo.java)"
ck_re "outline Java method calc" ':function:.*calc' "$("$BB" outline Demo.java)"

# Lua expanded bb.* bindings
ck "lua bb.pcre_match" "42" "$("$BB" lua -e 'local m, g = bb.pcre_match("id=(\\d+)", "user id=42 ok"); print(g)')"
ck "lua bb.pcre_gsub" "a-X-b-X" "$("$BB" lua -e 'local s = bb.pcre_gsub("\\d+", "a-12-b-345", "X"); print(s)')"
ck "lua bb.zstd roundtrip" "hello-zstd" "$("$BB" lua -e 'local c = bb.zstd_compress("hello-zstd"); print(bb.zstd_decompress(c))')"
ck "lua bb.sqlite_query" "20" "$("$BB" lua -e 'local r = bb.sqlite_query(":memory:", "CREATE TABLE t(v INT); INSERT INTO t VALUES(20); SELECT v FROM t;"); print(r[1].v)')"
ck_re "lua bb.treesitter_sexp" 'function_definition' "$("$BB" lua -e 'print(bb.treesitter_sexp("python", "def f(): pass"))')"
ck "lua bb.glob" "2" "$("$BB" lua -e 'print(#bb.glob("v*.py"))')"

# sqlite --import CSV + NDJSON
printf 'name,score\nalice,10\nbob,25\n' > scores.csv
printf '{"user":"alice","ok":true}\n{"user":"bob","ok":false}\n' > events.ndjson
SQI="$("$BB" sqlite :memory: --import scores=scores.csv --import ev=events.ndjson -F json "SELECT s.name, s.score FROM scores s JOIN ev e ON s.name=e.user WHERE e.ok=1;")"
ck "sqlite --import join valid json" "0" "$(printf '%s\n' "$SQI" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "sqlite --import result alice" "alice" "$(printf '%s\n' "$SQI" | "$BB" json -g '.rows[0][0]')"
ck "sqlite --import result 10" "10" "$(printf '%s\n' "$SQI" | "$BB" json -g '.rows[0][1]')"

# index build / sym / search / stats
mkdir -p idxrepo
cp v1.py demo.cpp Demo.java idxrepo/
IB="$("$BB" index -d idx.db build idxrepo -F json)"
ck "index build json valid" "0" "$(printf '%s\n' "$IB" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "index build indexed 3 files" "3" "$(printf '%s\n' "$IB" | "$BB" json -g .indexed)"
IB2="$("$BB" index -d idx.db build idxrepo -F json)"
ck "index incremental skips unchanged" "3" "$(printf '%s\n' "$IB2" | "$BB" json -g .skipped)"
ISYM="$("$BB" index -d idx.db sym Widget -F json)"
ck "index sym finds Widget" "1" "$(printf '%s\n' "$ISYM" | "$BB" json -g .count)"
IFTS="$("$BB" index -d idx.db search render -F json)"
ck "index FTS5 search finds render" "1" "$(printf '%s\n' "$IFTS" | "$BB" json -g .count)"

echo "== Tier C: yaml, json --gron, cert, jwt-verify, xml, fswatch, codestat, procinfo, search --replace =="
cat > cfg.yaml <<'EOF'
service:
  name: api
  port: 8080
  tags:
    - fast
    - static
---
env: prod
EOF
ck "yaml -c validates" "0" "$("$BB" yaml -c -f cfg.yaml; echo $?)"
ck "yaml -g .service.name" "api" "$("$BB" yaml -f cfg.yaml -g .service.name)"
ck "yaml -g .service.tags[1]" "static" "$("$BB" yaml -f cfg.yaml -g '.service.tags[1]')"
ck "yaml --doc 1" "prod" "$("$BB" yaml -f cfg.yaml --doc 1 -g .env)"
YJSON="$("$BB" yaml -f cfg.yaml -F json)"
ck "yaml -F json valid json" "0" "$(printf '%s\n' "$YJSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
"$BB" yaml -f cfg.yaml --set -g .service.port --value 9090 >/dev/null
ck "yaml --set updated port" "9090" "$("$BB" yaml -f cfg.yaml -g .service.port)"
"$BB" yaml -f cfg.yaml --delete -g .service.name >/dev/null
ck "yaml --delete removed name" "1" "$("$BB" yaml -f cfg.yaml -g .service.name >/dev/null 2>&1; echo $?)"

# json --gron & --ungron roundtrip
GRON="$(printf '{"a":{"b":[1,2]},"ok":true}\n' | "$BB" json --gron)"
ck_re "json --gron flattens array" 'json\.a\.b\[1\] = 2;' "$GRON"
UNGRON="$(printf '%s\n' "$GRON" | "$BB" json --ungron)"
ck "json --ungron valid json" "0" "$(printf '%s\n' "$UNGRON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "json --ungron preserved a.b[1]" "2" "$(printf '%s\n' "$UNGRON" | "$BB" json -g '.a.b[1]')"

# codec jwt-verify (HS256)
JH="$("$BB" codec b64url-encode '{"alg":"HS256","typ":"JWT"}')"
JP="$("$BB" codec b64url-encode '{"sub":"alice"}')"
HEXMAC="$("$BB" codec hmac -a sha256 -k mysecret "${JH}.${JP}")"
SIGB64="$("$BB" lua -e "local h='${HEXMAC}'; local b=h:gsub('..',function(c) return string.char(tonumber(c,16)) end); io.write(b)" | "$BB" codec b64url-encode)"
TOK="${JH}.${JP}.${SIGB64}"
ck "codec jwt-verify HS256 valid" "0" "$("$BB" codec jwt-verify --secret mysecret "$TOK" >/dev/null; echo $?)"
ck "codec jwt-verify HS256 rejects wrong secret" "1" "$("$BB" codec jwt-verify --secret wrong "$TOK" >/dev/null; echo $?)"

# cert inspect + verify with self-signed cert via openssl (if available)
if command -v openssl >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 30 -nodes -subj "/CN=busybox.test" 2>/dev/null
	C_JSON="$("$BB" cert inspect -F json cert.pem)"
	ck "cert inspect json valid" "0" "$(printf '%s\n' "$C_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
	ck_re "cert inspect subject CN" 'busybox\.test' "$C_JSON"
	ck "cert inspect not expired" "false" "$(printf '%s\n' "$C_JSON" | "$BB" json -g .expired)"
	ck "cert verify self-signed against itself" "0" "$("$BB" cert verify --ca cert.pem --host busybox.test cert.pem >/dev/null; echo $?)"
fi

# xml + html
cat > junit.xml <<'EOF'
<?xml version="1.0"?>
<testsuite name="unit">
  <testcase name="t1"/>
  <testcase name="t2"><failure message="boom">trace</failure></testcase>
</testsuite>
EOF
ck "xml XPath //testcase[@name=t2] failure" "boom" "$("$BB" xml -f junit.xml -s '//testcase[@name="t2"]/failure' --attr message)"
cat > page.html <<'EOF'
<!doctype html><html><body><br><div id="main"><a class="btn primary" href="https://example.com">Go &amp; Run</a></div></body></html>
EOF
ck "xml --html CSS selector attr" "https://example.com" "$("$BB" xml --html -f page.html -s '#main > a.primary' --attr href)"
ck "xml --html CSS selector text + entity" "Go & Run" "$("$BB" xml --html -f page.html -s 'div a.btn' --text)"

# fswatch --once
printf 'init\n' > watch.txt
(sleep 0.15; printf 'changed\n' >> watch.txt) &
WPID=$!
FW_OUT="$("$BB" fswatch --once -T 5 -F json watch.txt)"
wait "$WPID" || true
ck "fswatch --once json valid" "0" "$(printf '%s\n' "$FW_OUT" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "fswatch --once event modified" "modified" "$(printf '%s\n' "$FW_OUT" | "$BB" json -g .event)"

# codestat
CS_JSON="$("$BB" codestat -F json idxrepo)"
ck "codestat json valid" "0" "$(printf '%s\n' "$CS_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "codestat total files=3" "3" "$(printf '%s\n' "$CS_JSON" | "$BB" json -g .total.files)"

# procinfo
PI_JSON="$("$BB" procinfo --fds -F json $$)"
ck "procinfo json valid" "0" "$(printf '%s\n' "$PI_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "procinfo count=1" "1" "$(printf '%s\n' "$PI_JSON" | "$BB" json -g .count)"

# search --replace (PCRE2 capture + --dry-run)
mkdir -p rdir && printf 'val_10 and val_20\n' > rdir/a.txt
SR_DRY="$("$BB" search -P --replace 'item_$1' --dry-run 'val_(\d+)' rdir -f json)"
ck "search --replace --dry-run leaves file untouched" "val_10 and val_20" "$(cat rdir/a.txt)"
"$BB" search -P --replace 'item_$1' 'val_(\d+)' rdir >/dev/null
ck "search --replace PCRE2 capture applied" "item_10 and item_20" "$(cat rdir/a.txt)"

echo "tier-abc-next: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
