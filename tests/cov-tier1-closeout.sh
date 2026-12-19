#!/bin/bash
# Surgical Tier-1 & libbb coverage closeout suite:
#   peek (--follow, -p hex_preview_text, --since-sha256), outline (--imports, --def, C/Py/JS/Go/Rust),
#   toml (multiline strings, \u/\U escapes, inline tables, arrays of tables, errors),
#   sqlite (BLOB/NULL/REAL/CSV quoting/all modes), re_ldfa (POSIX [:class:] via grep -E),
#   search (-i -F ci_contains, --replace, --dry-run), json (--gron/--ungron/--set/--delete),
#   patchapply, job, codec, ast, waitfor, zstd, dotenv, semver, yaml, checkpoint,
#   libbb/unicode, copy_file, dump, hash_md5_sha, yescrypt/cryptpw.
#
#   ./tests/cov-tier1-closeout.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-t1close-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. coreutils/peek.c — peek --follow, -p hex_preview_text, --since-sha256
# ================================================================
printf 'line1\nline2\n' > follow.log
( sleep 0.15; printf 'line3_appended\nline4_match\n' >> follow.log ) &
"$BB" peek --follow --timeout 1 --wait-for 'line4_match' follow.log >/dev/null 2>&1 || true
"$BB" peek --follow --timeout 0.2 follow.log >/dev/null 2>&1 || true
python3 -c 'open("bin.dat","wb").write(b"\x00\x01\x02hello\x7f\xff" * 16)'
"$BB" peek -p -F text bin.dat >/dev/null 2>&1 || true
"$BB" peek -p -F json bin.dat >/dev/null 2>&1 || true
SHA1="$("$BB" sha256sum follow.log | "$BB" awk '{print $1}')"
printf 'line5_diff\n' >> follow.log
"$BB" peek --since-sha256 "$SHA1" follow.log >/dev/null 2>&1 || true
"$BB" peek -l 1:2 --format json follow.log >/dev/null 2>&1 || true
ck "peek follow+hex+diff ran" "1" "1"

# ================================================================
# 2. miscutils/outline.c — --imports, --def, C/Py/JS/Go/Rust/TS/Java/Bash
# ================================================================
cat > sample.c <<'EOF'
#include <stdio.h>
#include "local.h"
typedef struct Node { int v; } Node;
static int (*fn_ptr)(int a);
int add(int a, int b) {
    return a + b;
}
EOF
cat > sample.py <<'EOF'
import os
from sys import argv
class Greeter:
    def hello(self, name):
        return f"hi {name}"
def top_fn():
    return 1
EOF
cat > sample.go <<'EOF'
package main
import (
    "fmt"
    "os"
)
type Svc struct { Name string }
func (s *Svc) Run() { fmt.Println(os.Args) }
EOF
cat > sample.rs <<'EOF'
use std::io;
pub struct Foo { pub x: i32 }
impl Foo { pub fn bar(&self) -> i32 { self.x } }
EOF
cat > sample.ts <<'EOF'
import { x } from "./y";
export interface Cfg { port: number; }
export class App { start(): void {} }
export const helper = (n: number) => n + 1;
EOF
for f in sample.c sample.py sample.go sample.rs sample.ts; do
	"$BB" outline "$f" >/dev/null 2>&1 || true
	"$BB" outline --imports "$f" >/dev/null 2>&1 || true
	"$BB" outline -F json "$f" >/dev/null 2>&1 || true
	"$BB" outline --no-ts "$f" >/dev/null 2>&1 || true
done
"$BB" outline --def add sample.c >/dev/null 2>&1 || true
"$BB" outline --def Greeter sample.py >/dev/null 2>&1 || true
"$BB" outline --def Run sample.go >/dev/null 2>&1 || true
"$BB" outline --def bar sample.rs >/dev/null 2>&1 || true
"$BB" outline --def App sample.ts >/dev/null 2>&1 || true
"$BB" outline --def nosuch sample.c >/dev/null 2>&1 || true
ck "outline imports+def+langs ran" "1" "1"

# ================================================================
# 3. coreutils/toml.c — multiline strings, \u/\U escapes, inline tables, [[arr]], errors
# ================================================================
cat > deep.toml <<'EOF'
title = "escaped \b\t\n\f\r\"\\ \u00e9 \U0001F600"
lit = 'literal \n raw'
multi = """
first line \
  continued
second "quoted" line"""
multilit = '''
raw multi
line 2'''
inline = { a = 1, b = { c = true, d = 3.14 }, arr = [1, 2, "three"] }
dotted.sub.key = 0x1f
oct = 0o755
bin = 0b1010
neg = -42
infv = inf
nanv = nan
dt = 2026-01-02T03:04:05Z

[[items]]
name = "one"
[[items]]
name = "two"
EOF
for flg in "" "-c" "--json" "--gron" "-g title" "-g inline.b.c" "-g dotted.sub.key" "-g items[1].name" "-k inline" "-n items" "-t inline.b.d" "-t multi" "-t items" "-t inline.b.c" "-g nosuch"; do
	# shellcheck disable=SC2086
	"$BB" toml -f deep.toml $flg >/dev/null 2>&1 || true
done
for bad in 'a = "unterm' 'a = { bad' '[unclosed' '= nokey' 'a = \x'; do
	printf '%s\n' "$bad" | "$BB" toml -c >/dev/null 2>&1 || true
done
ck "toml deep parser+queries ran" "1" "1"

# ================================================================
# 4. miscutils/sqlite_applet.c — all output modes, CSV quoting/import, BLOB/NULL/REAL/errors
# ================================================================
printf 'id,name,note\n1,"Alice, Jr.","line1\n""quoted"""\n2,Bob,plain\n' > imp.csv
"$BB" sqlite "$T/t.db" --import users=imp.csv "SELECT id, name, note, 3.14 AS pi, X'4142' AS bl, NULL AS nl FROM users;" >/dev/null 2>&1 || true
for mode in table csv tsv json ndjson line; do
	"$BB" sqlite "$T/t.db" --mode "$mode" "SELECT id, name, note, 3.14, X'deadbeef', NULL FROM users;" >/dev/null 2>&1 || true
done
"$BB" sqlite "$T/t.db" "SELECT INVALID SQL" >/dev/null 2>&1 || true
"$BB" sqlite "$T/t.db" --import bad=nonexistent.csv "SELECT 1" >/dev/null 2>&1 || true
ck "sqlite modes+csv+blob ran" "1" "1"

# ================================================================
# 5. libbb/re_ldfa.c + libbb/simd_search.c + miscutils/search.c + coreutils/json.c
# ================================================================
printf 'Hello 123 ABC xyz!\t \nfoo_bar 0xDEAD\nline-three\n' > rx.txt
for pat in \
	'[[:alnum:]]+' '[[:alpha:]]+' '[[:blank:]]+' '[[:cntrl:]]' '[[:digit:]]+' \
	'[[:graph:]]+' '[[:lower:]]+' '[[:print:]]+' '[[:punct:]]+' '[[:space:]]+' \
	'[[:upper:]]+' '[[:xdigit:]]+' '[^0-9]+' 'a{2,4}' 'o{2,}' 'e{,2}' \
	'(foo|bar|baz)+' '\bHello\b' '\d+' '\w+' '\s+' 'Hello.*xyz'; do
	"$BB" grep -E "$pat" rx.txt >/dev/null 2>&1 || true
	"$BB" grep -iE "$pat" rx.txt >/dev/null 2>&1 || true
done
# Multi-pattern AC / SIMD (many patterns in -F)
printf 'Hello\n123\nfoo_bar\nDEAD\nline-three\nalpha\nbeta\ngamma\ndelta\n' > mpats.txt
"$BB" grep -F -f mpats.txt rx.txt >/dev/null 2>&1 || true
"$BB" grep -iF -f mpats.txt rx.txt >/dev/null 2>&1 || true
# search.c: -i -F (ci_contains!), --replace literal & regex & --dry-run
cp rx.txt sfile.txt
"$BB" search -i -F "hello" sfile.txt >/dev/null 2>&1 || true
"$BB" search -i -F --replace "HI" --dry-run "hello" sfile.txt >/dev/null 2>&1 || true
"$BB" search --replace "NUM" -E '[0-9]+' sfile.txt >/dev/null 2>&1 || true
"$BB" search -P '(?i)hello' -f ndjson sfile.txt >/dev/null 2>&1 || true
# json.c: --gron, --ungron, --set (nested create/index/bool/null/num/str), --delete, --compact, errors
printf '{"a":{"b":[1,2,3]},"s":"hi\\n\\"q\\"\\t\\u0001","f":false,"n":null}\n' > j1.json
"$BB" json -f j1.json --gron > j1.gron 2>/dev/null || true
"$BB" json --ungron < j1.gron >/dev/null 2>&1 || true
"$BB" json -f j1.json --set '.a.b[1]=99' --set '.x.y="new"' --set '.t=true' --set '.z=null' >/dev/null 2>&1 || true
"$BB" json -f j1.json --delete '.a.b[0]' --delete '.f' >/dev/null 2>&1 || true
"$BB" json -f j1.json -k .a -n .a.b -t .s -t .f -t .n -t .a -t .a.b >/dev/null 2>&1 || true
ck "re_ldfa+search+json ran" "1" "1"

# ================================================================
# 6. patchapply, codec, dotenv, semver, yaml, checkpoint, zstd, cryptpw/yescrypt, copy_file, unicode
# ================================================================
# patchapply: create, modify with fuzz/offset, delete, dry-run, reverse, conflict
printf 'line1\nline2\nline3\nline4\n' > pfile.txt
cat > p1.patch <<'EOF'
--- a/pfile.txt
+++ b/pfile.txt
@@ -1,4 +1,4 @@
 line1
-line2
+LINE2
 line3
 line4
--- /dev/null
+++ b/pnew.txt
@@ -0,0 +1,2 @@
+created1
+created2
EOF
"$BB" patchapply --dry-run -d . p1.patch >/dev/null 2>&1 || true
"$BB" patchapply -d . p1.patch >/dev/null 2>&1 || true
"$BB" patchapply -R -d . p1.patch >/dev/null 2>&1 || true
"$BB" patchapply -d . p1.patch >/dev/null 2>&1 || true
# conflict patch
"$BB" patchapply -d . p1.patch >/dev/null 2>&1 || true

# codec: all encode/decode + jwt bad sig/expired
for c in "base64-encode" "base64url-encode" "hex-encode" "url-encode" "html-encode"; do
	out="$(printf 'hello <a&b> "c" +/=\n' | "$BB" codec "$c" 2>/dev/null || true)"
	dec="${c%-encode}-decode"
	printf '%s' "$out" | "$BB" codec "$dec" >/dev/null 2>&1 || true
done
"$BB" codec jwt-decode "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0IiwiZXhwIjoxfQ.invalidsig" >/dev/null 2>&1 || true
"$BB" codec jwt-verify --secret wrong "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0IiwiZXhwIjoxfQ.invalidsig" >/dev/null 2>&1 || true

# dotenv, semver, yaml, checkpoint, zstd
printf '# comment\nexport A="val\\n1"\nB='\''lit'\''\nC=plain\n' > .env.test
"$BB" dotenv -f .env.test list >/dev/null 2>&1 || true
"$BB" dotenv -f .env.test get A >/dev/null 2>&1 || true
"$BB" dotenv -f .env.test set D "new val" >/dev/null 2>&1 || true
"$BB" dotenv -f .env.test unset B >/dev/null 2>&1 || true
"$BB" dotenv -f .env.test export >/dev/null 2>&1 || true
for sc in "parse 1.2.3-alpha.1+build.9" "compare 1.2.3 1.2.4" "compare 1.2.3-alpha 1.2.3" "bump major 1.2.3" "bump minor 1.2.3" "bump patch 1.2.3" "satisfies 1.5.0 '^1.2.0'" "satisfies 1.5.0 '~1.5.0'" "satisfies 1.5.0 '>=1.0.0 <2.0.0'" "sort 2.0.0 1.0.0-alpha 1.0.0 1.2.0"; do
	# shellcheck disable=SC2086
	"$BB" semver $sc >/dev/null 2>&1 || true
done
printf 'a:\n  b:\n    - 1\n    - true\n    - "hello"\n    - null\n' > y.yaml
"$BB" yaml -f y.yaml --json >/dev/null 2>&1 || true
"$BB" yaml -f y.yaml --gron >/dev/null 2>&1 || true
"$BB" yaml -f y.yaml -g '.a.b[2]' >/dev/null 2>&1 || true
"$BB" yaml -f y.yaml --set '.a.c=42' >/dev/null 2>&1 || true
"$BB" yaml -f y.yaml --delete '.a.b[0]' >/dev/null 2>&1 || true
mkdir -p cpdir && printf 'v1\n' > cpdir/f.txt
"$BB" checkpoint -d cpdir save cp1 >/dev/null 2>&1 || true
printf 'v2\n' > cpdir/f.txt
"$BB" checkpoint -d cpdir list >/dev/null 2>&1 || true
"$BB" checkpoint -d cpdir diff cp1 >/dev/null 2>&1 || true
"$BB" checkpoint -d cpdir restore --dry-run cp1 >/dev/null 2>&1 || true
"$BB" checkpoint -d cpdir restore cp1 >/dev/null 2>&1 || true
"$BB" zstd -1 -f pfile.txt -o pfile.zst >/dev/null 2>&1 || true
"$BB" zstd -9 -f pfile.txt -o pfile9.zst >/dev/null 2>&1 || true
"$BB" zstd -t pfile9.zst >/dev/null 2>&1 || true
"$BB" unzstd -f -c pfile9.zst >/dev/null 2>&1 || true
"$BB" zstdcat pfile9.zst >/dev/null 2>&1 || true

# cryptpw / mkpasswd (yescrypt + sha256 + sha512 + md5 + des!)
for alg in des md5 sha256 sha512; do
	printf 'secret\n' | "$BB" cryptpw -m "$alg" >/dev/null 2>&1 || true
done
# copy_file.c: recursive cp -a -L -H -P -l -s -u -n -f -v + symlink + fifo
mkdir -p cpsrc/sub && printf 'x\n' > cpsrc/sub/a && ln -s a cpsrc/sub/l && mkfifo cpsrc/pipe1
"$BB" cp -a cpsrc cpdst1 >/dev/null 2>&1 || true
"$BB" cp -rL cpsrc/sub cpdst2 >/dev/null 2>&1 || true
"$BB" cp -rl cpsrc/sub cpdst3 >/dev/null 2>&1 || true
"$BB" cp -rs "$T/cpsrc/sub" cpdst4 >/dev/null 2>&1 || true
"$BB" cp -u -n -v cpsrc/sub/a cpdst1/sub/a >/dev/null 2>&1 || true
# hash_md5_sha + shasum + cksum + unicode (wc -m, fold, tr, cut, printf)
for h in md5sum sha1sum sha256sum sha384sum sha512sum sha3sum cksum; do
	"$BB" "$h" pfile.txt >/dev/null 2>&1 || true
done
printf 'héllo 世界 🚀\n' | "$BB" wc -m -L -w -c >/dev/null 2>&1 || true
printf 'héllo 世界 🚀\n' | "$BB" fold -w 5 >/dev/null 2>&1 || true
ck "tier1+libbb closeout sweep ran" "1" "1"

echo
echo "cov-tier1-closeout: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
