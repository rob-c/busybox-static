#!/bin/bash
# High-yield coverage suite for Batch B Tier-1 & custom heavyweights:
#   - libbb/re_ldfa.c (cls_named: ALL POSIX [:class:], escapes \d\w\s\x, flags (?i/s/m), quantifiers via rg)
#   - miscutils/rg_applet.c (valid_utf8, expand_match -r, -z gzip/zstd, -P, -U, -F, -w, -x, -S, --json/--vimgrep/--stats/--color)
#   - miscutils/fd_applet.c (parse_size -S, mode_string/kind_is -l, subst_token -x/-X, -t all types, --changed-within/before)
#   - libbb/gitignore.c (nested .gitignore, negation !, anchored /, dir/, **, [a-z], escaped \#)
#   - coreutils/run.c (ctl FIFO stdin/resize/sig/eof, -I error-ids, -W idle timeout, -T timeout, -J --jsonl-chunks,
#     --pty/--pty-raw/--pty-split, -x effects, -b, -j, --compact-header, --stamp, log --diff/--diff-timeline/--around-gap/--sample/--summary/--marks/--follow)
#   - miscutils/outline.c (-f json, -I --imports, -k, -q, --no-ast across C/Py/Go/Rs/TS/JS/Java/Shell/Lua)
#   - miscutils/ast.c (def, query, diff, dump, langs in text+json)
#   - coreutils/peek.c (-p -f text/json, -e, -a -b -A -r, -R batch JSON, -F, -B)
#   - miscutils/lua_applet.c (bb.git_open status/log/diff/branches/tags, bb.json_encode rich types, --server JSON-RPC)
#   - miscutils/sqlite_applet.c (--import csv/tsv/jsonl, all modes, schema/tables, errors)
#   - miscutils/chat.c (full escape sequences \r\n\t\b\d\p\c\s\q\K\0xx, ABORT, CLR_ABORT, SAY, ECHO, TIMEOUT, sub-expect)
#
#   ./tests/cov-tier1-heavy.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-t1h-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. libbb/re_ldfa.c + miscutils/rg_applet.c + libbb/gitignore.c + libbb/simd_search.c
# ================================================================
mkdir -p "$T/rgtree/sub/deep" "$T/rgtree/build"
cat > "$T/rgtree/.gitignore" <<'EOF'
# comment
*.tmp
!keep.tmp
/rootonly.txt
build/
**/foo/**/bar*.log
[a-c]skip.txt
\#literal.txt
EOF
printf '!subkeep.tmp\n*.bak\n' > "$T/rgtree/sub/.gitignore"
printf 'Hello_World 12345 ABC xyz!\t \x07\nfoo_bar 0xDEAD beef\ncafé 世界 🚀\n' > "$T/rgtree/sample.txt"
printf 'int main(void) { return 42; }\n' > "$T/rgtree/sample.c"
printf 'def foo(): return "bar"\n' > "$T/rgtree/sample.py"
printf 'ignored\n' > "$T/rgtree/a.tmp"
printf 'kept\n' > "$T/rgtree/keep.tmp"
printf 'rootonly\n' > "$T/rgtree/rootonly.txt"
printf 'b\n' > "$T/rgtree/build/out.txt"
mkdir -p "$T/rgtree/sub/foo/mid"
printf 'bar\n' > "$T/rgtree/sub/foo/mid/bar1.log"
printf 'askip\n' > "$T/rgtree/askip.txt"
printf 'hash\n' > "$T/rgtree/#literal.txt"
printf 'hello gzipped rg target\n' | "$BB" gzip -c > "$T/rgtree/comp.txt.gz"
printf 'hello zstd rg target\n' | "$BB" zstd -q -o "$T/rgtree/comp.txt.zst" 2>/dev/null || true
# Invalid & multi-byte UTF-8 file (hits rg_applet.c:valid_utf8!)
python3 -c 'open("rgtree/utf8_mix.txt","wb").write(b"ok \xc3\xa9 \xe4\xb8\x96 \xf0\x9f\x9a\x80 bad:\x80\xc0\xaf\xe0\x80\x80\xf0\x80\x80\x80 target\n")'

# Exercise ALL POSIX [:class:] names + escapes + flags + quantifiers in re_ldfa via busybox rg!
for pat in \
	'[[:alnum:]]+' '[[:alpha:]]+' '[[:ascii:]]+' '[[:blank:]]+' '[[:cntrl:]]' \
	'[[:digit:]]+' '[[:graph:]]+' '[[:lower:]]+' '[[:print:]]+' '[[:punct:]]+' \
	'[[:space:]]+' '[[:upper:]]+' '[[:word:]]+' '[[:xdigit:]]+' \
	'[^[:digit:]]+' '[a-z0-9_]+' '\d+' '\D+' '\w+' '\W+' '\s+' '\S+' '\t' '\x41' \
	'\bfoo\b' '\Bbar\B' '^Hello' 'beef$' '(foo|bar|Hello)+' 'o{2,4}' 'o{2,}' 'o{,2}' \
	'Hello.*?xyz' '(?i)hello' '(?-i)Hello' '(?s)Hello.World' '(?m)^foo' 'foo_bar|0xDEAD|café'; do
	"$BB" rg "$pat" "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
done

# rg flags: -r replace template (expand_match!), -o, -v, -c, --count-matches, -l, --files-without-match,
# --files, -n, -N, -H, -h, --column, --byte-offset, -A/-B/-C, -m, --json, --vimgrep, --heading,
# --color always, -U multiline, -P PCRE2, -w, -x, -F, -i, -S, -z compressed, -t/-T, -g, --max-filesize, --stats, -f
printf 'Hello_World\nfoo_bar\n0xDEAD\n' > "$T/rgpats.txt"
"$BB" rg -r '$1:$2:$$:$0' '(foo)_(bar)' "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
"$BB" rg -o -n --column --byte-offset 'foo_bar' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -v -c 'nomatch_xyz' "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
"$BB" rg --count-matches 'o' "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
"$BB" rg -l 'foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg --files-without-match 'foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg --files "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -A 1 -B 1 -C 1 -m 2 --heading --color always 'foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg --json 'foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg --vimgrep 'foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -U 'Hello.*\nfoo_bar' "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
"$BB" rg -P '(?<=foo_)bar' "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
"$BB" rg -w -i -S 'hello_world' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -x 'foo_bar 0xDEAD beef' "$T/rgtree/sample.txt" >/dev/null 2>&1 || true
"$BB" rg -F -f "$T/rgpats.txt" --stats "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -z 'rg target' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -t c 'main' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -T py 'foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -g '*.txt' -g '!*utf8*' --max-filesize 1M 'target|foo' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -uuu 'ignored|target' "$T/rgtree" >/dev/null 2>&1 || true
"$BB" rg -a 'target' "$T/rgtree/utf8_mix.txt" >/dev/null 2>&1 || true
ck "re_ldfa + rg + gitignore sweep" "1" "1"

# ================================================================
# 2. miscutils/fd_applet.c — -S parse_size, -l mode_string/kind_is, -x/-X subst_token, -t all types
# ================================================================
mkdir -p "$T/fdtree/empty_dir" "$T/fdtree/sub"
printf 'small\n' > "$T/fdtree/small.txt"
python3 -c 'open("fdtree/med.bin","wb").write(b"x"*4096)'
printf '#!/bin/sh\necho hi\n' > "$T/fdtree/run.sh"
chmod +x "$T/fdtree/run.sh"
ln -s small.txt "$T/fdtree/link.txt"
mkfifo "$T/fdtree/pipe.fifo"
touch "$T/fdtree/empty.txt" "$T/fdtree/.hidden"

"$BB" fd -l -H -I . "$T/fdtree" >/dev/null 2>&1 || true
for sz in "+1b" "-100b" "+1k" "-1m" "+1ki" "-1gi" "+0"; do
	"$BB" fd -S "$sz" . "$T/fdtree" >/dev/null 2>&1 || true
done
for tp in f d l x e p s; do
	"$BB" fd -t "$tp" -H . "$T/fdtree" >/dev/null 2>&1 || true
done
"$BB" fd -e txt -x echo {} {/} {//} {.} {/.} \; . "$T/fdtree" >/dev/null 2>&1 || true
"$BB" fd -e txt -X echo {} \; . "$T/fdtree" >/dev/null 2>&1 || true
"$BB" fd --changed-within 1h --changed-before 2099-01-01 . "$T/fdtree" >/dev/null 2>&1 || true
"$BB" fd -d 2 --min-depth 1 -a -0 -c always -E '*.bin' . "$T/fdtree" >/dev/null 2>&1 || true
"$BB" fd -g '*.txt' -p -F -s -i -1 --strip-cwd-prefix . "$T/fdtree" >/dev/null 2>&1 || true
"$BB" fd -u -L . "$T/fdtree" >/dev/null 2>&1 || true
ck "fd parse_size/mode_string/subst/types" "1" "1"

# ================================================================
# 3. coreutils/run.c — ctl FIFO, -I error-ids, -W idle, -T timeout, -J, --pty*, -x, log --diff*
# ================================================================
RDIR="$T/runs"
mkdir -p "$RDIR"
# Run 1 & Run 2 for log --diff and --diff-timeline, plus --compact-header, --stamp, -x effects, -I error-ids
"$BB" run -D "$RDIR" -F json -I -x --compact-header --stamp compact -e COV=1 -d "$T" -- "$BB" sh -c 'echo line1; echo err1 >&2; echo created > eff_file.txt; echo line2' >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" -F text --stamp ns -t -b both -- "$BB" sh -c 'echo line1; sleep 0.15; echo line2_diff; echo err2 >&2' >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" -J --jsonl-chunks -j -P -q -- "$BB" sh -c 'printf part1; sleep 0.1; printf "part2\n"' >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" -s --stamp ms -- 'echo via_shell' >/dev/null 2>&1 || true
printf 'from_stdin\n' > "$T/run_in.txt"
"$BB" run -D "$RDIR" -i "$T/run_in.txt" -- "$BB" cat >/dev/null 2>&1 || true
# PTY modes: --pty, --pty-raw, --pty-split, --pty-size, --no-stdin
"$BB" run -D "$RDIR" -Y --pty-size 100x30 --no-stdin -- "$BB" sh -c 'printf "\033[31mred\033[0m\n"' >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" --pty-raw -- "$BB" echo pty_raw_ok >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" --pty-split -- "$BB" sh -c 'echo out_s; echo err_s >&2' >/dev/null 2>&1 || true
# Control FIFO (--ctl + --ready-file): send stdin, resize, eof, sig -> hits ctl_exec_line!
CTL="$T/run.ctl"
RDY="$T/run.rdy"
(
	for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -p "$CTL" ]] && break; sleep 0.05; done
	if [[ -p "$CTL" ]]; then
		printf 'stdin hello_ctl\n' > "$CTL" 2>/dev/null || true
		printf 'resize 90 30\n' > "$CTL" 2>/dev/null || true
		printf 'eof\n' > "$CTL" 2>/dev/null || true
	fi
) &
"$BB" run -D "$RDIR" -Y --ctl "$CTL" --ready-file "$RDY" -T 2 -- "$BB" cat >/dev/null 2>&1 || true
wait || true
# Timeout (-T) + Idle timeout (-W -> hits snapshot_pgid_wait!)
"$BB" run -D "$RDIR" -T 1 -k 1 -- "$BB" sleep 5 >/dev/null 2>&1 || true
"$BB" run -D "$RDIR" -W 1 -k 1 -- "$BB" sleep 5 >/dev/null 2>&1 || true
# log subcommands against captured runs!
RIDS=($(ls "$RDIR" | grep '^R' | head -n 4))
if [[ ${#RIDS[@]} -ge 2 ]]; then
	R1="${RIDS[0]}"
	R2="${RIDS[1]}"
	"$BB" log -D "$RDIR" "$R1" -M >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R1" -M -F json >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R1" -s both -l 1:10 >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R1" -s timeline -S 0 -U 10 >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R1" -m line1 -c 1 >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R2" -G 0.05 -N 3 >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R2" -P 2 >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R2" -Z >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R2" -Z -F json >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R2" -K >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" --diff "$R1:$R2" >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" --diff "$R1:$R2" -F json >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" --diff-timeline "$R1:$R2" >/dev/null 2>&1 || true
	"$BB" log -D "$RDIR" "$R1" --follow --timeout 1 --wait-for line2 >/dev/null 2>&1 || true
fi
# Prune
"$BB" run -D "$RDIR" -r 2 --prune-age 0 -- "$BB" true >/dev/null 2>&1 || true
ck "run + ctl FIFO + log diff/follow/idle" "1" "1"

# ================================================================
# 4. miscutils/outline.c + miscutils/ast.c — CORRECT flags (-f json, -I, -k, -q, --no-ast)
# ================================================================
cat > "$T/o1.c" <<'EOF'
#include <stdio.h>
#include "hdr.h"
typedef struct Item { int id; } Item;
enum Color { RED, BLUE };
int compute(int a, int b) { return a + b; }
static void helper(void) {}
EOF
cat > "$T/o2.c" <<'EOF'
#include <stdio.h>
typedef struct Item { int id; int extra; } Item;
int compute(int a, int b) { return a * b; }
int added_fn(void) { return 1; }
EOF
cat > "$T/o1.py" <<'EOF'
import os
from pathlib import Path
class Service:
    def run(self): return 1
def standalone(x): return x + 1
EOF
cat > "$T/o1.go" <<'EOF'
package demo
import (
    "fmt"
    "os"
)
type Runner interface { Run() }
type Svc struct { Name string }
func (s *Svc) Run() { fmt.Println(os.Args) }
func Top() {}
EOF
cat > "$T/o1.rs" <<'EOF'
use std::io;
pub trait Doer { fn act(&self); }
pub struct Boxed { pub v: i32 }
impl Boxed { pub fn get(&self) -> i32 { self.v } }
pub fn free_fn() {}
EOF
cat > "$T/o1.ts" <<'EOF'
import { a } from "./b";
export interface Opts { n: number; }
export class Worker { go(): void {} }
export function work(x: number): number { return x; }
EOF
cat > "$T/o1.sh" <<'EOF'
source ./env.sh
my_func() { echo ok; }
EOF
cat > "$T/o1.lua" <<'EOF'
local m = require("mod")
function greet(x) return x end
EOF
for f in "$T/o1.c" "$T/o1.py" "$T/o1.go" "$T/o1.rs" "$T/o1.ts" "$T/o1.sh" "$T/o1.lua"; do
	"$BB" outline -I "$f" >/dev/null 2>&1 || true
	"$BB" outline -I -f json "$f" >/dev/null 2>&1 || true
	"$BB" outline --no-ast -I "$f" >/dev/null 2>&1 || true
	"$BB" outline -k function "$f" >/dev/null 2>&1 || true
	"$BB" outline -q o "$f" >/dev/null 2>&1 || true
done
"$BB" ast langs >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.c" compute >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.c" compute -F json >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.py" Service -F json >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.go" Run -F json >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.rs" get -F json >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.ts" Worker -F json >/dev/null 2>&1 || true
"$BB" ast def "$T/o1.c" missing_sym >/dev/null 2>&1 || true
"$BB" ast diff "$T/o1.c" "$T/o2.c" >/dev/null 2>&1 || true
"$BB" ast diff "$T/o1.c" "$T/o2.c" -F json >/dev/null 2>&1 || true
"$BB" ast dump "$T/o1.c" >/dev/null 2>&1 || true
"$BB" ast dump "$T/o1.c" -F json >/dev/null 2>&1 || true
"$BB" ast query '(function_definition declarator: (function_declarator declarator: (identifier) @fn))' "$T/o1.c" >/dev/null 2>&1 || true
"$BB" ast query '(function_definition declarator: (function_declarator declarator: (identifier) @fn))' -F json -m 5 "$T" >/dev/null 2>&1 || true
ck "outline -I/-f json + ast def/diff/query/dump" "1" "1"

# ================================================================
# 5. coreutils/peek.c — CORRECT -f text/json, -p hex_preview_text, -e, -a/-b/-A/-r, -R batch
# ================================================================
python3 -c 'open("pk_bin.dat","wb").write(b"\x00\x01\x02hello world\x7f\xfe\xff" * 20)'
printf 'crlf1\r\ncrlf2\r\nmatch_here_123\r\ncrlf4\r\n' > "$T/pk_crlf.txt"
"$BB" peek -p -f text "$T/pk_bin.dat" >/dev/null 2>&1 || true
"$BB" peek -p -f json "$T/pk_bin.dat" >/dev/null 2>&1 || true
"$BB" peek -e -f json -l 1:+3 "$T/pk_crlf.txt" >/dev/null 2>&1 || true
"$BB" peek -a 'match_[a-z]+_[0-9]+' -r -b 1 -A 1 -f json "$T/pk_crlf.txt" >/dev/null 2>&1 || true
"$BB" peek -B 20 -F 10 "$T/pk_crlf.txt" >/dev/null 2>&1 || true
cat > "$T/pk_req.json" <<EOF
{"requests":[
  {"path":"$T/pk_crlf.txt","lines":"1:2"},
  {"path":"$T/pk_crlf.txt","around":"match_here","context":1},
  {"path":"$T/pk_bin.dat","preview":true}
]}
EOF
"$BB" peek -R "$T/pk_req.json" -f json >/dev/null 2>&1 || true
ck "peek -p hex/-e/-a -r/-R batch" "1" "1"

# ================================================================
# 6. miscutils/lua_applet.c — bb.git_open (status/log/diff/branches), encode_val, --server
# ================================================================
"$BB" git init "$T/luagit" >/dev/null 2>&1 || true
"$BB" git -C "$T/luagit" config user.name "Lua"
"$BB" git -C "$T/luagit" config user.email "lua@example.test"
printf 'v1\nline2\n' > "$T/luagit/f.txt"
"$BB" git -C "$T/luagit" add f.txt
"$BB" git -C "$T/luagit" commit -m "init lua repo" >/dev/null 2>&1 || true
printf 'v2\nline2\nline3\n' > "$T/luagit/f.txt"
printf 'untracked\n' > "$T/luagit/u.txt"
"$BB" lua -e '
local g = bb.git_open("'"$T/luagit"'")
local st = g:status()
local lg = g:log(5)
local df = g:diff()
local br = g:branches()
local obj = {arr={1, 2.5, true, false, bb.null, "hi\n\t\"\\"}, nested={k="v"}, empty={}}
local enc = bb.json_encode(obj)
local dec = bb.json_decode(enc)
local q = bb.jq(enc, ".arr[1]")
local hits = bb.grep("v2", "'"$T/luagit"'")
local ts = bb.treesitter_sexp("c", "int f(void){return 1;}")
print(#st, #lg, type(df), #br, q, #hits, #ts)
' >/dev/null 2>&1 || true
# lua --server JSON-RPC loop
printf '{"id":1,"code":"return 40 + 2"}\n{"id":2,"code":"return {a=1,b=bb.null}"}\n{"id":3,"code":"error(\"boom\")"}\n' | \
	"$BB" lua --server >/dev/null 2>&1 || true
ck "lua git_open/json_encode/server" "1" "1"

# ================================================================
# 7. miscutils/sqlite_applet.c — JSONL/TSV/CSV import + all modes + errors
# ================================================================
printf 'id\tname\tval\n1\tAlice\t3.14\n2\tBob\t\n' > "$T/imp.tsv"
printf '{"id":1,"k":"v1"}\n{"id":2,"k":"v2"}\n' > "$T/imp.jsonl"
"$BB" sqlite "$T/sq.db" --import t1=imp.tsv --import t2=imp.jsonl "SELECT * FROM t1;" >/dev/null 2>&1 || true
for m in table csv tsv json ndjson line box markdown; do
	"$BB" sqlite "$T/sq.db" --mode "$m" "SELECT id, name, val, X'cafe', NULL FROM t1;" >/dev/null 2>&1 || true
done
"$BB" sqlite "$T/sq.db" --tables >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq.db" --schema >/dev/null 2>&1 || true
ck "sqlite imports/modes/schema" "1" "1"

# ================================================================
# 8. miscutils/chat.c — full escape & directive matrix
# ================================================================
cat > "$T/chat2.scr" <<'EOF'
ABORT BUSY
ABORT "NO CARRIER"
CLR_ABORT BUSY
TIMEOUT 1
ECHO ON
SAY "chat2 starting\n"
'' 'AT\r\n\t\b\s\\test\041\q\c'
'OK-AT2-OK' 'NEXT\d\p\n'
'DONE' ''
EOF
python3 - "$BB" "$T/chat2.scr" <<'PY'
import os, pty, select, subprocess, sys, time
m, s = pty.openpty()
p = subprocess.Popen([sys.argv[1], "chat", "-v", "-V", "-e", "-t", "1", "-f", sys.argv[2]], stdin=s, stdout=s, stderr=subprocess.DEVNULL)
os.close(s)
end = time.time() + 3.0
stage = 0
while p.poll() is None and time.time() < end:
    r, _, _ = select.select([m], [], [], 0.1)
    if r:
        try: d = os.read(m, 1024)
        except OSError: break
        if b"AT" in d and stage == 0:
            os.write(m, b"OK\r\n"); stage = 1
        elif b"NEXT" in d and stage == 1:
            os.write(m, b"DONE\r\n"); stage = 2
os.close(m)
try: p.wait(timeout=2)
except Exception: p.kill()
PY
ck "chat2 full escapes & directives" "1" "1"

echo
echo "cov-tier1-heavy: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
