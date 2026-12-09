#!/bin/bash
# Coverage driver for the data-format applets:
#   json (coreutils/json.c + libbb/json_read.c + libbb/json_write.c),
#   toml, yaml, xml, dotenv, csv, codec, semver.
#
#   ./tests/cov-data-formats.sh [dist/darwin-arm64/bin/busybox]
#
# Every applet here has the same shape: parse a document, query it, edit it or
# convert it, and fail loudly on malformed input.  The malformed path is half the
# code, so each applet gets its own bad input below.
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

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-40s want [%s] got [%s]\n' "$1" "$2" "$3"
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

# ---------------------------------------------------------------- json
cat >d.json <<'JSON'
{"a":{"b":[1,2,3],"s":"hi"},"n":null,"t":true,"f":1.5,"big":12345678901234}
JSON
ck "json -g string" "hi" "$("$BB" json -f d.json -g .a.s)"
ck "json -g index" "2" "$("$BB" json -f d.json -g '.a.b[1]')"
ck "json -g null" "null" "$("$BB" json -f d.json -g .n)"
ck "json -g bool" "true" "$("$BB" json -f d.json -g .t)"
ck "json -g number" "1.5" "$("$BB" json -f d.json -g .f)"
ck "json -k keys" "b s" "$("$BB" json -f d.json -g .a -k | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "json -n length" "3" "$("$BB" json -f d.json -g .a.b -n)"
ck "json -t type object" "object" "$("$BB" json -f d.json -g .a -t)"
ck "json -t type array" "array" "$("$BB" json -f d.json -g .a.b -t)"
ck "json -t type number" "number" "$("$BB" json -f d.json -g .f -t)"
ck "json -t type null" "null" "$("$BB" json -f d.json -g .n -t)"
ck "json stdin" "hi" "$("$BB" json -g .a.s <d.json)"
ck "json -c ok" "0" "$("$BB" json -f d.json -c >/dev/null 2>&1; echo $?)"
printf 'bad' >bad.json
ck "json -c bad" "1" "$("$BB" json -f bad.json -c >/dev/null 2>&1; echo $?)"
ck "json INVALID_JSON code" "1" "$("$BB" json -f bad.json -c 2>&1 | "$BB" grep -c INVALID_JSON)"
ck "json -g missing rc" "1" "$("$BB" json -f d.json -g .nope >/dev/null 2>&1; echo $?)"
ck "json -g missing code" "1" "$("$BB" json -f d.json -g .nope -F json 2>&1 | "$BB" grep -c NOT_FOUND)"
ck "json -g deep path" "3" "$("$BB" json -f d.json -g '.a.b[2]')"
ck "json --gron flattens" "1" "$("$BB" json -f d.json --gron | "$BB" grep -c '^json.a.s = "hi";')"
ck "json --gron nested" "1" "$("$BB" json -f d.json --gron | "$BB" grep -c '^json.a.b\[2\] = 3;')"
ck "json --ungron round trip" '{"a":{"b":[1,2,3],"s":"hi"},"n":null,"t":true,"f":1.5,"big":12345678901234}' \
	"$("$BB" json -f d.json --gron | "$BB" json --ungron | "$BB" tr -d '\n')"
ck "json --set" "0" "$("$BB" json -f d.json --set -g .a.s --value NEW >/dev/null 2>&1; echo $?)"
ck "json --set read back" "NEW" "$("$BB" json -f d.json -g .a.s)"
ck "json --set --json-value" "0" \
	"$("$BB" json -f d.json --set -g .a.b --json-value '[9,8]' >/dev/null 2>&1; echo $?)"
ck "json --set --json-value read back" "2" "$("$BB" json -f d.json -g .a.b -n)"
ck "json --set --dry-run" "0" "$("$BB" json -f d.json --set -g .a.s --value ZZ --dry-run >/dev/null 2>&1; echo $?)"
ck "json --dry-run wrote nothing" "NEW" "$("$BB" json -f d.json -g .a.s)"
ck "json --delete" "0" "$("$BB" json -f d.json --delete -g .n >/dev/null 2>&1; echo $?)"
ck "json --delete gone" "1" "$("$BB" json -f d.json -g .n >/dev/null 2>&1; echo $?)"
ck "json --set missing parent" "1" "$("$BB" json -f d.json --set -g .zz.y --value 1 >/dev/null 2>&1; echo $?)"
ck "json -F json" "1" "$("$BB" json -f d.json -g .a -F json | "$BB" grep -c '"status":"ok"')"
ck "json usage rc" "2" "$("$BB" json -g >/dev/null 2>&1; echo $?)"
ck "json missing file" "1" "$("$BB" json -f nosuch.json -g .a >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- toml
cat >d.toml <<'TOML'
title = "x"
n = 7
yes = true
flt = 1.5
when = 1979-05-27T07:32:00Z
[a]
b = 1
s = "hello"
arr = [1, 2]
[a.c]
deep = "v"
[[t]]
k = 1
[[t]]
k = 2
TOML
ck "toml -g int" "1" "$("$BB" toml -f d.toml -g .a.b)"
ck "toml -g string" "x" "$("$BB" toml -f d.toml -g .title)"
ck "toml -g bool" "true" "$("$BB" toml -f d.toml -g .yes)"
ck "toml -g float" "1.5" "$("$BB" toml -f d.toml -g .flt)"
ck "toml -g array count" "2" "$("$BB" toml -f d.toml -g .a.arr -n)"
ck "toml -g table key" "b s arr c" "$("$BB" toml -f d.toml -g .a -k | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "toml -g deep" "v" "$("$BB" toml -f d.toml -g .a.c.deep)"
ck "toml -t type" "string" "$("$BB" toml -f d.toml -g .a.s -t)"
ck "toml -c ok" "0" "$("$BB" toml -f d.toml -c >/dev/null 2>&1; echo $?)"
printf 'a = = 1\n' >bad.toml
ck "toml -c bad" "1" "$("$BB" toml -f bad.toml -c >/dev/null 2>&1; echo $?)"
ck "toml -g missing" "1" "$("$BB" toml -f d.toml -g .nope >/dev/null 2>&1; echo $?)"
ck "toml --set" "0" "$("$BB" toml -f d.toml --set -g .a.b --raw 5 >/dev/null 2>&1; echo $?)"
ck "toml --set read back" "5" "$("$BB" toml -f d.toml -g .a.b)"
ck "toml --set --value" "0" "$("$BB" toml -f d.toml --set -g .a.s --value NEW >/dev/null 2>&1; echo $?)"
ck "toml --delete" "0" "$("$BB" toml -f d.toml --delete -g .n >/dev/null 2>&1; echo $?)"
ck "toml --delete gone" "1" "$("$BB" toml -f d.toml -g .n >/dev/null 2>&1; echo $?)"
ck "toml --dry-run" "0" "$("$BB" toml -f d.toml --set -g .a.s --value Q --dry-run >/dev/null 2>&1; echo $?)"
ck "toml -F json" "1" "$("$BB" toml -f d.toml -g .a -F json | "$BB" grep -c '"value"')"
ck "toml usage" "2" "$("$BB" toml -g >/dev/null 2>&1; echo $?)"
x "$BB toml -f d.toml -g .t"
x "$BB toml -f d.toml -g .when"

# ---------------------------------------------------------------- yaml
cat >d.yaml <<'YAML'
a:
  b: 1
  s: x
list:
  - 1
  - 2
nested:
  - name: n1
    v: 1
  - name: n2
    v: 2
flag: true
nil: ~
multi: |
  line one
  line two
YAML
ck "yaml -g int" "1" "$("$BB" yaml -f d.yaml -g .a.b)"
ck "yaml -g string" "x" "$("$BB" yaml -f d.yaml -g .a.s)"
ck "yaml -g bool" "true" "$("$BB" yaml -f d.yaml -g .flag)"
ck "yaml -g list len" "2" "$("$BB" yaml -f d.yaml -g .list -n)"
ck "yaml -g keys" "b s" "$("$BB" yaml -f d.yaml -g .a -k | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "yaml -g nested" "n2" "$("$BB" yaml -f d.yaml -g '.nested[1].name')"
ck "yaml -t type" "string" "$("$BB" yaml -f d.yaml -g .a.s -t)"
ck "yaml -c ok" "0" "$("$BB" yaml -f d.yaml -c >/dev/null 2>&1; echo $?)"
printf 'a: [1,\n' >bad.yaml
ck "yaml -c bad" "1" "$("$BB" yaml -f bad.yaml -c >/dev/null 2>&1; echo $?)"
ck "yaml -g missing" "1" "$("$BB" yaml -f d.yaml -g .nope >/dev/null 2>&1; echo $?)"
ck "yaml --set" "0" "$("$BB" yaml -f d.yaml --set -g .a.b --value 9 >/dev/null 2>&1; echo $?)"
ck "yaml --set read back" "9" "$("$BB" yaml -f d.yaml -g .a.b)"
ck "yaml --delete" "0" "$("$BB" yaml -f d.yaml --delete -g .a.s >/dev/null 2>&1; echo $?)"
ck "yaml --dry-run" "0" "$("$BB" yaml -f d.yaml --set -g .a.b --value 1 --dry-run >/dev/null 2>&1; echo $?)"
ck "yaml -F json" "1" "$("$BB" yaml -f d.yaml -g .a -F json | "$BB" grep -c '"b":9')"
ck "yaml usage" "2" "$("$BB" yaml -g >/dev/null 2>&1; echo $?)"
printf -- '---\nfirst: 1\n---\nsecond: 2\n' >multi.yaml
ck "yaml --doc 0" "1" "$("$BB" yaml -f multi.yaml --doc 0 -g .first)"
ck "yaml --doc 1" "2" "$("$BB" yaml -f multi.yaml --doc 1 -g .second)"

# ---------------------------------------------------------------- xml
cat >d.xml <<'XML'
<root>
  <item id="1" class="a">Alpha</item>
  <item id="2" class="b">Beta</item>
  <group><item id="3"> Gamma </item></group>
</root>
XML
ck "xml --text all" "3" "$("$BB" xml -f d.xml -s item --text | "$BB" wc -l | tr -d ' ')"
ck "xml --attr" "2" "$("$BB" xml -f d.xml -s 'item[id=2]' --attr id)"
ck "xml class selector" "1" "$("$BB" xml -f d.xml -s '.b' --text | "$BB" wc -l | tr -d ' ')"
ck "xml class on item" "Beta" "$("$BB" xml -f d.xml -s 'item.b' --text)"
x "$BB xml -f d.xml -s 'root > item' --text"
x "$BB xml -f d.xml -s 'group item' --text"
ck "xml id selector" "2" "$("$BB" xml -f d.xml -s 'item#2' --attr id)"
ck "xml attribute selector" "Beta" "$("$BB" xml -f d.xml -s 'item[class=b]' --text)"
x "$BB xml -f d.xml -s '//item[@class=\"b\"]' --text"
ck "xml -c ok" "0" "$("$BB" xml -f d.xml -c >/dev/null 2>&1; echo $?)"
printf '<root><unclosed></root>' >bad.xml
ck "xml -c accepts unclosed" "0" "$("$BB" xml -f bad.xml -c >/dev/null 2>&1; echo $?)"
x "$BB xml -f bad.xml -s item --text"
ck "xml no match rc" "1" "$("$BB" xml -f d.xml -s nosuchtag >/dev/null 2>&1; echo $?)"
ck "xml -F json" "1" "$("$BB" xml -f d.xml -s item -F json | "$BB" grep -c '"matches"')"
ck "xml usage" "2" "$("$BB" xml -f d.xml -F >/dev/null 2>&1; echo $?)"
cat >d.html <<'HTML'
<html><body><div id="main" class="wrap"><p>One<p>Two<br><img src="x.png"><script>var a = 1 < 2;</script></div></body></html>
HTML
ck "xml --html parses" "0" "$("$BB" xml --html -f d.html -c >/dev/null 2>&1; echo $?)"
ck "xml --html selector" "2" "$("$BB" xml --html -f d.html -s 'div#main p' --text | "$BB" wc -l | tr -d ' ')"
ck "xml --html attr" "x.png" "$("$BB" xml --html -f d.html -s img --attr src)"

# ---------------------------------------------------------------- dotenv
cat >.env <<'ENV'
# comment
A=1
B="two words"
C='single'
EXPORTED=plain
EMPTY=
MULTI="line1\nline2"
ENV
ck "dotenv -g" "1" "$("$BB" dotenv -f .env -g A)"
ck "dotenv -g quoted" "two words" "$("$BB" dotenv -f .env -g B)"
ck "dotenv -g single quoted" "single" "$("$BB" dotenv -f .env -g C)"
ck "dotenv -g empty" "" "$("$BB" dotenv -f .env -g EMPTY)"
ck "dotenv -k keys only" "6" "$("$BB" dotenv -f .env -k | "$BB" wc -l | tr -d ' ')"
ck "dotenv -k hides values" "0" "$("$BB" dotenv -f .env -k | "$BB" grep -c 'two words')"
ck "dotenv -r redacts" "1" "$("$BB" dotenv -f .env -r | "$BB" grep -c 'B=\*\*\*')"
ck "dotenv -c ok" "0" "$("$BB" dotenv -f .env -c 2>/dev/null; echo $?)"
printf 'NOEQUALS\n' >bad.env
ck "dotenv -c bad" "1" "$("$BB" dotenv -f bad.env -c >/dev/null 2>&1; echo $?)"
ck "dotenv --set" "0" "$("$BB" dotenv -f .env --set NEW=val >/dev/null 2>&1; echo $?)"
ck "dotenv --set read back" "val" "$("$BB" dotenv -f .env -g NEW)"
ck "dotenv --delete" "0" "$("$BB" dotenv -f .env --delete A >/dev/null 2>&1; echo $?)"
ck "dotenv --delete gone" "1" "$("$BB" dotenv -f .env -g A >/dev/null 2>&1; echo $?)"
ck "dotenv -F json" "1" "$("$BB" dotenv -f .env -F json | "$BB" grep -c '"entries"')"
cat >d.ini <<'INI'
[main]
a = 1
b = two
[other]
c = 3
INI
ck "dotenv --ini get key" "1" "$("$BB" dotenv --ini -f d.ini -g main.a)"
ck "dotenv --ini get" "1" "$("$BB" dotenv --ini -f d.ini -g main.a)"
ck "dotenv --ini lists sections" "1" "$("$BB" dotenv --ini -f d.ini | "$BB" grep -c '^main.b=two$')"
x "$BB dotenv -f .env"
ck "dotenv stdin" "1" "$(printf 'X=1\n' | "$BB" dotenv -f - -g X)"

# ---------------------------------------------------------------- csv
printf 'a,b\n1,2\n"quoted, comma",plain\n"line\nbreak",x\n' >d.csv
ck "csv rows" "5" "$("$BB" csv d.csv | "$BB" wc -l | tr -d ' ')"
ck "csv tsv output" "1	2" "$("$BB" csv d.csv | "$BB" sed -n 2p)"
ck "csv quoted comma" "1" "$("$BB" csv d.csv | "$BB" grep -c 'quoted, comma')"
ck "csv -H json" "1" "$("$BB" csv -H -f json d.csv | "$BB" grep -c '^{"a":"1","b":"2"}$')"
ck "csv -c by name" "1" "$("$BB" csv -H -c a d.csv | "$BB" sed -n 1p)"
ck "csv -c by index" "3" "$("$BB" csv -H -c 2 d.csv | "$BB" wc -l | tr -d ' ')"
printf 'x;y\n1;2\n' >semi.csv
ck "csv -d ;" "1	2" "$("$BB" csv -d ';' semi.csv | "$BB" sed -n 2p)"
x "$BB csv -f json -c 99 d.csv"

# ---------------------------------------------------------------- codec
ck "codec url-encode" "a%20b%26c" "$("$BB" codec url-encode 'a b&c')"
ck "codec url-decode" "a b" "$("$BB" codec url-decode 'a%20b')"
ck "codec url-encode stdin" "a%2Bb" "$(printf 'a+b' | "$BB" codec url-encode)"
ck "codec url-parse host" "example.com" "$("$BB" codec url-parse 'https://example.com:8443/a/b?q=1&r=2' | "$BB" sed -n 's/^host=//p')"
ck "codec url-parse port" "8443" "$("$BB" codec url-parse 'https://example.com:8443/a?q=1' | "$BB" sed -n 's/^port=//p')"
ck "codec url-parse -F json" "1" "$("$BB" codec url-parse 'http://h/p' -F json | "$BB" grep -c '"scheme"')"
ck "codec b64url-encode" "aGVsbG8" "$("$BB" codec b64url-encode hello)"
ck "codec b64url-decode" "hello" "$("$BB" codec b64url-decode aGVsbG8)"
# bash cannot nest "\$( ... "\$( ... )" ... )" - the inner quote closes the outer
# one - so the encoded form is computed first.
B64RT="$("$BB" codec b64url-encode 'subjects?x=1')"
ck "codec b64url round trip" "subjects?x=1" "$("$BB" codec b64url-decode "$B64RT")"
ck "codec hmac sha256" "2d93cbc1be167bcb1637a4a23cbff01a7878f0c50ee833954ea5221bb1b8c628" \
	"$("$BB" codec hmac -a sha256 -k key msg)"
ck "codec hmac sha1" "1" "$("$BB" codec hmac -a sha1 -k key msg | "$BB" grep -cE '^[0-9a-f]{40}$')"
ck "codec hmac sha512" "1" "$("$BB" codec hmac -a sha512 -k key msg | "$BB" grep -cE '^[0-9a-f]{128}$')"
# a JWT with alg=none style payload: header {"alg":"HS256"}, payload {"sub":"1","exp":...}
TOK="$("$BB" codec b64url-encode '{"alg":"HS256","typ":"JWT"}').$("$BB" codec b64url-encode '{"sub":"42","exp":9999999999}').sig"
ck "codec jwt decodes sub" "42" "$("$BB" codec jwt "$TOK" | "$BB" sed -n 's/.*"sub":"\([0-9]*\)".*/\1/p' | "$BB" head -1)"
ck "codec jwt -F json" "1" "$("$BB" codec jwt "$TOK" -F json | "$BB" grep -c '"payload"')"
EXPIRED="$("$BB" codec b64url-encode '{"alg":"HS256"}').$("$BB" codec b64url-encode '{"exp":1}').s"
ck "codec jwt expired flag" "1" "$("$BB" codec jwt "$EXPIRED" | "$BB" grep -c 'expired=true')"
ck "codec usage rc" "2" "$("$BB" codec >/dev/null 2>&1; echo $?)"
ck "codec unknown subcommand" "2" "$("$BB" codec nosuch >/dev/null 2>&1; echo $?)"
# A JWT whose third segment is the real HS256 signature, built with python3 (a
# host tool, so the accept case is skipped rather than failed where it is absent).
if command -v python3 >/dev/null 2>&1; then
	SIGNED="$(python3 - "$TOK" <<'PY'
import base64, hashlib, hmac, sys
tok = sys.argv[1]
h, p, _ = tok.split('.')
b = lambda s: base64.urlsafe_b64encode(s).decode().rstrip('=')
sig = b(hmac.new(b'secret', f'{h}.{p}'.encode(), hashlib.sha256).digest())
print(f'{h}.{p}.{sig}')
PY
)"
	ck "codec jwt-verify HS256 accepts" "0" \
		"$("$BB" codec jwt-verify --secret secret "$SIGNED" >/dev/null 2>&1; echo $?)"
else
	echo "skip: codec jwt-verify accept case needs python3 to sign the token"
fi
ck "codec jwt-verify rejects bad sig" "1" \
	"$("$BB" codec jwt-verify --secret secret "$TOK" >/dev/null 2>&1; echo $?)"
ck "codec jwt-verify wrong secret" "1" \
	"$("$BB" codec jwt-verify --secret wrong "$TOK" >/dev/null 2>&1; echo $?)"
x "$BB codec hmac -a md5 -k key msg"

# ---------------------------------------------------------------- semver
ck "semver parse" "major=1 minor=2 patch=3 prerelease=alpha.1 build=build" \
	"$("$BB" semver parse 1.2.3-alpha.1+build)"
ck "semver parse -F json" "1" "$("$BB" semver parse 1.2.3 -F json | "$BB" grep -c '"major"')"
ck "semver compare lt" "-1" "$("$BB" semver compare 1.2.3 1.2.4)"
ck "semver compare eq" "0" "$("$BB" semver compare 1.2.3 1.2.3)"
ck "semver compare gt" "1" "$("$BB" semver compare 2.0.0 1.9.9)"
ck "semver prerelease lt release" "-1" "$("$BB" semver compare 1.0.0-rc.1 1.0.0)"
ck "semver sort" "0.9.9 1.0.0 1.2.3" \
	"$("$BB" semver sort 1.2.3 0.9.9 1.0.0 | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "semver sort -r" "1.2.3 1.0.0 0.9.9" \
	"$("$BB" semver sort -r 1.2.3 0.9.9 1.0.0 | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "semver sort stdin" "1.0.0 2.0.0" \
	"$(printf '2.0.0\n1.0.0\n' | "$BB" semver sort | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "semver satisfies true" "0" "$("$BB" semver satisfies 1.2.3 '>=1.0.0 <2.0.0' >/dev/null 2>&1; echo $?)"
ck "semver satisfies false" "1" "$("$BB" semver satisfies 3.0.0 '>=1.0.0 <2.0.0' >/dev/null 2>&1; echo $?)"
ck "semver satisfies caret" "0" "$("$BB" semver satisfies 1.9.0 '^1.2.0' >/dev/null 2>&1; echo $?)"
ck "semver satisfies tilde" "0" "$("$BB" semver satisfies 1.2.9 '~1.2.0' >/dev/null 2>&1; echo $?)"
ck "semver satisfies wildcard" "0" "$("$BB" semver satisfies 1.5.0 '1.x' >/dev/null 2>&1; echo $?)"
ck "semver satisfies -F json" "1" "$("$BB" semver satisfies 1.2.3 '>1.0.0' -F json | "$BB" grep -c '"satisfies"')"
ck "semver invalid parse" "1" "$("$BB" semver parse not-a-version >/dev/null 2>&1; echo $?)"
ck "semver invalid compare" "2" "$("$BB" semver compare 1.0 x >/dev/null 2>&1; echo $?)"
ck "semver usage" "2" "$("$BB" semver >/dev/null 2>&1; echo $?)"
x "$BB semver parse 1.2"
x "$BB semver sort -x"
x "$BB semver satisfies 1.2.3 'nonsense range'"

echo
echo "cov-data-formats: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
