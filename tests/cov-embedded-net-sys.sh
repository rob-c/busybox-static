#!/bin/bash
# Coverage driver for the embedded-library and system applets:
#   lua (Lua 5.4 + bb.* helpers), sqlite (SQLite 3), http (Mbed TLS + plain HTTP),
#   cert, waitfor, procinfo, ports, fswatch, zip, zstd.
#
#   ./tests/cov-embedded-net-sys.sh [dist/darwin-arm64/bin/busybox]
#
# Everything network-facing talks to 127.0.0.1 only: the HTTP server here is
# `busybox httpd` itself, started on a port the suite picks and proves free, so
# the suite never depends on an external host and never leaves a listener behind.
#
# The server is started once for the whole suite and killed by the EXIT trap; if
# it cannot bind, the http/waitfor/cert checks are skipped with a note rather
# than failing, because a busy port says nothing about the binary.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
SRV=""
cleanup() {
	[ -n "$SRV" ] && kill "$SRV" >/dev/null 2>&1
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
SKIP=0

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$2" "$3"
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

# ---------------------------------------------------------------- lua
ck "lua -v" "1" "$("$BB" lua -v | "$BB" grep -c '^Lua 5.4')"
ck "lua -e arithmetic" "2" "$("$BB" lua -e 'print(1+1)')"
ck "lua -e twice" "1
2" "$("$BB" lua -e 'print(1)' -e 'print(2)')"
ck "lua os.exit status" "3" "$("$BB" lua -e 'os.exit(3)'; echo $?)"
ck "lua script file" "hi" "$(printf 'print(arg[1])\n' >s.lua; "$BB" lua s.lua hi)"
ck "lua stdin script" "from-stdin" "$(printf 'print("from-stdin")\n' | "$BB" lua -)"
ck "lua syntax error rc" "1" "$("$BB" lua -e 'print(' >/dev/null 2>&1; echo $?)"
ck "lua runtime error rc" "1" "$("$BB" lua -e 'error("boom")' >/dev/null 2>&1; echo $?)"
ck "lua missing script" "1" "$("$BB" lua nosuch.lua >/dev/null 2>&1; echo $?)"
ck "bb.sha256" "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881" \
	"$("$BB" lua -e 'print(bb.sha256("x"))')"
printf 'file-content\n' >lf.txt
ck "bb.readfile" "1" "$("$BB" lua -e 'print(bb.readfile("lf.txt"))' | "$BB" grep -c 'file-content')"
ck "bb.readfile missing is nil" "1" \
	"$("$BB" lua -e 'print(bb.readfile("nope"))' | "$BB" grep -c '^nil')"
ck "bb.writefile" "1" "$("$BB" lua -e 'bb.writefile("lw.txt","hi")'; "$BB" grep -c hi lw.txt)"
ck "bb.json_decode" "1" "$("$BB" lua -e 'local v = bb.json_decode("{\"a\":1}"); print(v.a)' | "$BB" grep -c '^1$')"
ck "bb.json_decode array" "1" "$("$BB" lua -e 'local v = bb.json_decode("[1,2]"); print(v[2])' | "$BB" grep -c '^2$')"
# arrays keep an explicit null sentinel; a top-level null decodes to Lua nil
ck "bb.json null sentinel" "1" \
	"$("$BB" lua -e 'local v = bb.json_decode("[null]"); print(v[1] == bb.null)' | "$BB" grep -c 'true')"
ck "bb.json_decode bad" "1" \
	"$("$BB" lua -e 'print(bb.json_decode("{bad"))' | "$BB" grep -c 'nil')"
ck "bb.json_encode" "1" "$("$BB" lua -e 'print(bb.json_encode({a=1}))' | "$BB" grep -c '"a":1')"
ck "bb.glob" "2" "$("$BB" lua -e 'for _, p in ipairs(bb.glob("*.txt")) do print(p) end' | "$BB" wc -l | tr -d ' ')"
ck "bb.pcre_match" "1" \
	"$("$BB" lua -e 'local m = bb.pcre_match("^a(b+)$","abb"); print(m)' | "$BB" grep -c '^abb$')"
ck "bb.pcre_gsub" "1" "$("$BB" lua -e 'print(bb.pcre_gsub("a+","baaad","X"))' | "$BB" grep -c 'bXd')"
ck "bb.zstd round trip" "1" \
	"$("$BB" lua -e 'local c = bb.zstd_compress("hello"); print(bb.zstd_decompress(c))' | "$BB" grep -c '^hello$')"
ck "bb.sqlite_query" "1" \
	"$("$BB" lua -e 'local r = bb.sqlite_query(":memory:","select 42 as x"); print(r[1].x)' | "$BB" grep -c '^42$')"
ck "bb.treesitter_sexp" "1" \
	"$("$BB" lua -e 'print(bb.treesitter_sexp("c","int x;"))' | "$BB" grep -c 'translation_unit')"
ck "lua -l module" "0" "$(printf 'return {v=7}\n' >mod.lua; "$BB" lua -l mod -e 'print(mod.v)' >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- sqlite
DB="$T/t.db"
ck "sqlite create" "0" "$("$BB" sqlite "$DB" 'create table t(a int, b text)' >/dev/null 2>&1; echo $?)"
ck "sqlite insert" "0" "$("$BB" sqlite "$DB" "insert into t values (1,'x'),(2,'y')" >/dev/null 2>&1; echo $?)"
ck "sqlite select" "1" "$("$BB" sqlite "$DB" "select a from t where b='x'" | "$BB" grep -c '^1$')"
ck "sqlite text format" "1" "$("$BB" sqlite "$DB" 'select * from t' | "$BB" grep -c 'a')"
ck "sqlite -F json" "1" "$("$BB" sqlite -F json "$DB" 'select * from t' | "$BB" grep -c '"a"')"
ck "sqlite -F ndjson" "2" "$("$BB" sqlite -F ndjson "$DB" 'select * from t' | "$BB" grep -c '"a"')"
ck "sqlite -F csv" "1" "$("$BB" sqlite -F csv "$DB" 'select * from t' | "$BB" grep -c '^a')"
ck "sqlite --tables" "1" "$("$BB" sqlite --tables "$DB" | "$BB" grep -c '^t	table$')"
ck "sqlite --schema" "1" "$("$BB" sqlite --schema "$DB" | "$BB" grep -c 'CREATE TABLE')"
ck "sqlite -r readonly select" "0" "$("$BB" sqlite -r "$DB" 'select 1' >/dev/null 2>&1; echo $?)"
ck "sqlite -r readonly write fails" "1" "$("$BB" sqlite -r "$DB" 'insert into t values (3,"z")' >/dev/null 2>&1; echo $?)"
printf 'select count(*) as n from t;\n' >q.sql
ck "sqlite -f FILE" "1" "$("$BB" sqlite -f q.sql "$DB" | "$BB" grep -c '^2$')"
ck "sqlite -f stdin" "1" "$("$BB" sqlite -f - "$DB" <q.sql | "$BB" grep -c '^2$')"
ck "sqlite --max-rows" "2" "$("$BB" sqlite --max-rows 1 "$DB" 'select * from t' | "$BB" wc -l | tr -d ' ')"
# -B stops at the byte budget: the table holds two rows, the JSON says one
ck "sqlite -B budget" "1" "$("$BB" sqlite -B 4 -F json "$DB" 'select * from t' 2>&1 | "$BB" grep -c '"row_count":1')"
x "$BB sqlite -B 4 $DB 'select * from t'"
ck "sqlite json1" "1" "$("$BB" sqlite "$DB" "select json_extract('{\"k\":5}','\$.k') as v" | "$BB" grep -c '^5$')"
ck "sqlite invalid SQL" "1" "$("$BB" sqlite "$DB" 'selct 1' >/dev/null 2>&1; echo $?)"
ck "sqlite usage" "2" "$("$BB" sqlite >/dev/null 2>&1; echo $?)"
printf 'a,b\n1,x\n2,y\n' >imp.csv
ck "sqlite --import csv" "0" "$("$BB" sqlite --import 'c1=imp.csv' "$T/imp.db" 'select count(*) from c1' >/dev/null 2>&1; echo $?)"
ck "sqlite --import csv rows" "1" \
	"$("$BB" sqlite "$T/imp.db" 'select count(*) as n from c1' | "$BB" grep -c '^2$')"
printf 'a\tb\n1\tx\n' >imp.tsv
ck "sqlite --import tsv" "0" "$("$BB" sqlite --import 'c2=imp.tsv' "$T/imp2.db" 'select count(*) from c2' >/dev/null 2>&1; echo $?)"
printf '{"k":1}\n' >imp.ndjson
ck "sqlite --import ndjson" "0" "$("$BB" sqlite --import 'c3=imp.ndjson' "$T/imp3.db" 'select count(*) from c3' >/dev/null 2>&1; echo $?)"
printf '[{"k":1},{"k":2}]\n' >imp.json
ck "sqlite --import json array" "0" "$("$BB" sqlite --import 'c4=imp.json' "$T/imp4.db" 'select count(*) from c4' >/dev/null 2>&1; echo $?)"
x "$BB sqlite --import 'c5=nosuch.csv' $T/imp5.db 'select 1'"

# ---------------------------------------------------------------- local httpd
mkdir -p www
printf 'hello-http\n' >www/index.html
printf 'text-body\n' >www/a.txt
printf 'sub\n' >www/s.txt
mkdir -p www/sub && printf 'nested\n' >www/sub/n.txt
PORT=""
for p in 18901 18902 18903 18904 18905 18906 18907 18908; do
	"$BB" httpd -f -p 127.0.0.1:$p -h www >"httpd.$p.log" 2>&1 &
	SRV=$!
	sleep 0.2
	if "$BB" waitfor --tcp 127.0.0.1:$p --timeout 1 >/dev/null 2>&1; then
		PORT=$p
		break
	fi
	kill "$SRV" >/dev/null 2>&1
	SRV=""
done
if [ -n "$PORT" ]; then
	U="http://127.0.0.1:$PORT"
	ck "http GET body" "text-body" "$("$BB" http "$U/a.txt")"
	ck "http -i shows status" "1" "$("$BB" http -i "$U/a.txt" | "$BB" grep -c '^HTTP/1.1 200')"
	ck "http -F json status" "1" "$("$BB" http -F json "$U/a.txt" | "$BB" grep -c '"status":200')"
	ck "http -F json body" "1" "$("$BB" http -F json "$U/a.txt" | "$BB" grep -c 'text-body')"
	ck "http HEAD" "0" "$("$BB" http -X HEAD "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "http -H header" "0" "$("$BB" http -H 'X-Test: 1' "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "http -X POST" "0" "$("$BB" http -X POST -d 'x=1' "$U/a.txt" >/dev/null 2>&1; echo $?)"
	printf 'body-from-file\n' >post.txt
	ck "http --data-file" "0" "$("$BB" http -X POST --data-file post.txt "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "http -o FILE" "0" "$("$BB" http -o saved.txt "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "http -o wrote body" "1" "$("$BB" grep -c 'text-body' saved.txt)"
	ck "http -B budget" "1" "$("$BB" http -B 4 "$U/a.txt" | "$BB" grep -c 'text')"
	ck "http 404 body" "1" "$("$BB" http "$U/nope" | "$BB" grep -c '404 Not Found</TITLE>')"
	ck "http -f fails on 404" "1" "$("$BB" http -f "$U/nope" >/dev/null 2>&1; echo $?)"
	ck "http -L follows redirect" "0" "$("$BB" http -L "$U/index.html" >/dev/null 2>&1; echo $?)"
	ck "http serves index.html" "1" "$("$BB" http "$U/" | "$BB" grep -c 'hello-http')"
	# http reports a deadline as 3, the same "wrapper timed out" status run uses.
	# Aim it at a listener that accepts and never answers, so the deadline
	# decides and not the host's speed: a loopback GET can finish inside 1 ms
	# (FreeBSD completes a loopback connect synchronously).
	python3 -c 'import socket,sys,time
s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(8)
print(s.getsockname()[1], flush=True); time.sleep(15)' >silent.port &
	SILENT=$!
	for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s silent.port ] && break; sleep 0.1; done
	ck "http -T timeout" "3" \
		"$("$BB" http -T 0.2 "http://127.0.0.1:$(cat silent.port)/a.txt" >/dev/null 2>&1; echo $?)"
	kill "$SILENT" >/dev/null 2>&1
	ck "http connection refused" "1" "$("$BB" http -T 1 http://127.0.0.1:1/x >/dev/null 2>&1; echo $?)"
	ck "http usage" "2" "$("$BB" http >/dev/null 2>&1; echo $?)"

	# waitfor against the same server
	ck "waitfor --tcp" "1" "$("$BB" waitfor --tcp 127.0.0.1:$PORT --timeout 3 | "$BB" grep -c 'ready=true')"
	ck "waitfor --http" "1" "$("$BB" waitfor --http "$U/a.txt" --timeout 3 | "$BB" grep -c 'status=200')"
	ck "waitfor --http -e 404" "1" "$("$BB" waitfor --http "$U/nope" -e 404 --timeout 3 | "$BB" grep -c 'status=404')"
	ck "waitfor --file" "1" "$("$BB" waitfor --file www/a.txt --timeout 3 | "$BB" grep -c 'ready=true')"
	ck "waitfor --glob" "1" "$("$BB" waitfor --glob 'www/*.txt' --timeout 3 | "$BB" grep -c 'ready=true')"
	ck "waitfor --exec" "1" "$("$BB" waitfor --exec true --timeout 2 | "$BB" grep -c 'ready=true')"
	ck "waitfor --file-match" "1" \
		"$("$BB" waitfor --file-match www/a.txt --literal text-body --timeout 3 | "$BB" grep -c 'ready=true')"
	ck "waitfor --file-match absent timeout" "3" \
		"$("$BB" waitfor --file-match www/a.txt --literal nosuchliteral --timeout 0.3 >/dev/null 2>&1; echo $?)"
	ck "waitfor timeout rc" "3" "$("$BB" waitfor --file nosuch.file --timeout 0.2 >/dev/null 2>&1; echo $?)"
	ck "waitfor TIMEOUT code" "1" \
		"$("$BB" waitfor --file nosuch.file --timeout 0.2 -F json | "$BB" grep -c 'TIMEOUT')"
	ck "waitfor usage" "2" "$("$BB" waitfor >/dev/null 2>&1; echo $?)"

	# ports sees our listener
	ck "ports -p finds listener" "1" "$("$BB" ports -p "$PORT" | "$BB" grep -c "LISTEN")"
	ck "ports -F json" "1" "$("$BB" ports -F json | "$BB" grep -c '"sockets"')"
	ck "ports -a includes more" "1" "$([ "$("$BB" ports -a | "$BB" wc -l)" -gt 1 ] && echo 1)"
	ck "ports --pid" "0" "$("$BB" ports --pid $$ >/dev/null 2>&1; echo $?)"
else
	SKIP=$((SKIP + 24))
	echo "skip: no loopback port free for busybox httpd; http/waitfor/ports checks skipped"
fi

# waitfor --unix needs something listening on a unix socket; python3 is the only
# portable way to make one here, so the check is skipped when it is absent.
if command -v python3 >/dev/null 2>&1; then
	cat >"$T/unixsrv.py" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(sys.argv[1])
s.listen(4)
time.sleep(30)
PY
	python3 "$T/unixsrv.py" "$T/sock" >/dev/null 2>&1 &
	UNIXSRV=$!
	sleep 0.4
	ck "waitfor --unix" "1" "$("$BB" waitfor --unix "$T/sock" --timeout 3 | "$BB" grep -c 'ready=true')"
	kill $UNIXSRV >/dev/null 2>&1
else
	SKIP=$((SKIP + 1))
	echo "skip: python3 is absent; waitfor --unix skipped"
fi

# ---------------------------------------------------------------- cert
if command -v openssl >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 2 -nodes \
		-subj '/CN=test.local' -addext 'subjectAltName=DNS:test.local' >/dev/null 2>&1
	ck "cert inspect text" "1" "$("$BB" cert inspect cert.pem | "$BB" grep -c '^subject=CN=test.local')"
	ck "cert inspect -F json" "1" "$("$BB" cert inspect -F json cert.pem | "$BB" grep -c '"subject"')"
	ck "cert inspect sanity" "1" "$("$BB" cert inspect -F json cert.pem | "$BB" grep -c 'test.local')"
	ck "cert verify self-signed" "0" "$("$BB" cert verify --ca cert.pem cert.pem >/dev/null 2>&1; echo $?)"
	ck "cert inspect garbage" "1" "$(printf 'not a cert' >bad.pem; "$BB" cert inspect bad.pem >/dev/null 2>&1; echo $?)"
	ck "cert inspect missing" "1" "$("$BB" cert inspect nosuch.pem >/dev/null 2>&1; echo $?)"
	ck "cert usage" "2" "$("$BB" cert >/dev/null 2>&1; echo $?)"
	openssl x509 -in cert.pem -outform DER -out cert.der >/dev/null 2>&1
	ck "cert inspect DER" "0" "$("$BB" cert inspect cert.der >/dev/null 2>&1; echo $?)"
else
	SKIP=$((SKIP + 7))
	echo "skip: openssl is absent; cert checks skipped"
fi

# ---------------------------------------------------------------- procinfo
ck "procinfo self" "1" "$("$BB" procinfo $$ | "$BB" grep -c '^pid=')"
ck "procinfo --fds" "1" "$("$BB" procinfo --fds $$ | "$BB" grep -c 'fd 0')"
ck "procinfo --tree" "1" "$([ "$("$BB" procinfo --tree $$ | "$BB" wc -l | tr -d ' ')" -ge 1 ] && echo 1)"
ck "procinfo -F json" "1" "$("$BB" procinfo -F json $$ | "$BB" grep -c '"processes"')"
ck "procinfo unknown pid" "1" "$("$BB" procinfo 999999 >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- fswatch
printf 'init\n' >watch.txt
(
	"$BB" fswatch --once -T 5 watch.txt >fs.out 2>&1
) &
FWPID=$!
sleep 0.3
printf 'changed\n' >watch.txt
wait $FWPID 2>/dev/null
ck "fswatch --once event" "1" "$("$BB" grep -c 'watch.txt' fs.out)"
# a path that does not exist is a usage error; a timeout needs a real, quiet file
ck "fswatch missing path rc" "2" "$("$BB" fswatch --once -T 0.2 untouched.zzz >/dev/null 2>&1; echo $?)"
ck "fswatch timeout rc" "3" "$("$BB" fswatch --once -T 0.2 watch.txt >/dev/null 2>&1; echo $?)"
ck "fswatch -F json" "1" "$(printf 'init\n' >w2.txt; ("$BB" fswatch --once -T 5 -F json w2.txt >fs2.out 2>&1) & sleep 0.3; printf 'x\n' >w2.txt; wait; "$BB" grep -c '"event"' fs2.out)"
ck "fswatch -r quiet timeout" "3" "$("$BB" fswatch -r --once -T 0.2 . >/dev/null 2>&1; echo $?)"
x "$BB fswatch -T 0.2 ."
ck "fswatch usage" "2" "$("$BB" fswatch >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- zip / zstd
mkdir -p zdir/sub && printf 'one\n' >zdir/a.txt && printf 'two\n' >zdir/sub/b.txt
ck "zip create" "0" "$("$BB" zip -q z1.zip zdir/a.txt >/dev/null 2>&1; echo $?)"
ck "zip -r" "0" "$("$BB" zip -q -r zr.zip zdir >/dev/null 2>&1; echo $?)"
ck "zip -j junk paths" "0" "$("$BB" zip -q -j zj.zip zdir/sub/b.txt >/dev/null 2>&1; echo $?)"
ck "zip -0 store" "0" "$("$BB" zip -q -0 z0.zip zdir/a.txt >/dev/null 2>&1; echo $?)"
ck "zip -9 deflate" "0" "$("$BB" zip -q -9 z9.zip zdir/a.txt >/dev/null 2>&1; echo $?)"
ck "unzip -l lists" "1" "$("$BB" unzip -l zr.zip | "$BB" grep -c 'a.txt')"
ck "unzip -p prints" "one" "$("$BB" unzip -p z1.zip zdir/a.txt)"
ck "unzip -d extracts" "0" "$(mkdir -p outz; "$BB" unzip -q -o -d outz zr.zip >/dev/null 2>&1; echo $?)"
ck "unzip extracted file" "1" "$("$BB" grep -c one outz/zdir/a.txt)"
ck "unzip -t tests" "0" "$("$BB" unzip -t z1.zip >/dev/null 2>&1; echo $?)"
ck "unzip corrupt archive" "1" "$(printf 'notazip' >zbad.zip; "$BB" unzip -t zbad.zip >/dev/null 2>&1; echo $?)"
ck "zstd compress file" "0" "$("$BB" zstd -q zdir/a.txt >/dev/null 2>&1; echo $?)"
ck "zstd -c stdout" "1" "$("$BB" zstd -c zdir/a.txt | "$BB" zstd -d -c | "$BB" grep -c one)"
ck "zstd -19" "1" "$("$BB" zstd -19 -c zdir/a.txt | "$BB" zstd -d -c | "$BB" grep -c one)"
ck "zstd -o FILE" "0" "$("$BB" zstd -q -o zz.zst zdir/a.txt >/dev/null 2>&1; echo $?)"
ck "zstd -d -o" "1" "$("$BB" zstd -d -c zz.zst | "$BB" grep -c one)"
ck "zstd stdin pipe" "1" "$(printf 'piped\n' | "$BB" zstd -c | "$BB" zstd -d -c | "$BB" grep -c piped)"
ck "zstd --rm removes input" "1" "$(cp zdir/a.txt rmme.txt; "$BB" zstd -q --rm rmme.txt; "$BB" test -e rmme.txt; echo $?)"
ck "zstd corrupt frame" "1" "$(printf 'garbage' | "$BB" zstd -d -c >/dev/null 2>&1; echo $?)"
ck "zstdcat" "1" "$("$BB" zstdcat zz.zst | "$BB" grep -c one)"
ck "unzstd" "1" "$("$BB" unzstd -c zz.zst | "$BB" grep -c one)"

echo
echo "cov-embedded-net-sys: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths, $SKIP skipped"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
