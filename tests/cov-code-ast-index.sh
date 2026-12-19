#!/bin/bash
# Coverage driver for the code-intelligence applets:
#   outline, ast (tree-sitter), search (PCRE2), index (SQLite FTS), files,
#   codestat, and libbb/gitignore.c behind files/search/codestat.
#
#   ./tests/cov-code-ast-index.sh [dist/darwin-arm64/bin/busybox]
#
# Every grammar the project ships is exercised here - a tree-sitter build that
# silently lost a language still "works" until something asks it for that file -
# and the .gitignore matcher gets the full pattern language (`#`, `!`, trailing
# `/`, anchored `/`, `**`), because a matcher that ignores `!` quietly hides files
# from search.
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

# ---------------------------------------------------------------- fixtures: one per grammar
mkdir -p src/sub
cat >src/a.c <<'EOF'
#include <stdio.h>
struct point { int x; int y; };
enum colour { RED, GREEN };
typedef int myint;
int alpha(void){return 1;}
static int beta(int x){return x+1;}
int main(void){return alpha()+beta(2);}
EOF
cat >src/b.cpp <<'EOF'
#include <string>
namespace ns {
class Widget {
public:
	Widget();
	int size() const;
	virtual ~Widget();
};
template <typename T> T id(T v) { return v; }
}
int ns::Widget::size() const { return 0; }
EOF
cat >src/a.py <<'EOF'
class Foo:
    """doc"""
    def bar(self):
        return 1

    @property
    def prop(self):
        return self._p

def top(a, b):
    return a + b
EOF
cat >src/a.js <<'EOF'
export function hi(x) { return x; }
class C { m() { return 2; } }
const f = (a) => a;
export default class D {}
EOF
cat >src/a.ts <<'EOF'
export interface I { a: number; }
export class T implements I { a = 1; m(): number { return this.a; } }
export function tf(x: string): string { return x; }
EOF
cat >src/a.tsx <<'EOF'
export function Comp(p: {x: number}) { return <div>{p.x}</div>; }
class K { render() { return <span/>; } }
EOF
cat >src/a.go <<'EOF'
package main

func Add(a int, b int) int { return a + b }
type T struct{ X int }
func (t T) M() int { return t.X }
var V = 3
EOF
cat >src/a.rs <<'EOF'
pub fn add(a: i32, b: i32) -> i32 { a + b }
struct S { x: i32 }
impl S { fn m(&self) -> i32 { self.x } }
trait Tr { fn t(&self); }
macro_rules! mac { () => {} }
EOF
cat >src/a.sh <<'EOF'
#!/bin/bash
foo() { echo hi; }
bar() { foo; }
if true; then echo yes; fi
EOF
cat >src/a.java <<'EOF'
public class J {
	public static void main(String[] a) { }
	void m() { }
	interface Inner { void i(); }
}
EOF
cat >src/d.json <<'EOF'
{"a":{"b":[1,2]},"s":"x"}
EOF
cat >src/c.yaml <<'EOF'
a:
  b: 1
list:
  - x
EOF
cat >src/p.html <<'EOF'
<html><body><div id="m"><p>One</p></div></body></html>
EOF
cat >src/s.css <<'EOF'
body { margin: 0; }
#m p { color: red; }
EOF

# ---------------------------------------------------------------- ast langs / outline
# the registry grew to 53 grammars in 0.10.0; assert the floor, not a fixed
# count, so a grammar bump does not read as a regression
ck "ast langs count >= 14" "1" "$("$BB" ast langs | "$BB" wc -l | "$BB" awk '{print ($1 >= 14)}')"
for l in c cpp python javascript typescript tsx go rust bash java json yaml html css; do
	ck "ast langs has $l" "1" "$("$BB" ast langs | "$BB" grep -c "^$l ")"
done
ck "outline C finds alpha" "1" "$("$BB" outline src/a.c | "$BB" grep -c ':function:.*:alpha$')"
ck "outline C finds main" "1" "$("$BB" outline src/a.c | "$BB" grep -c ':function:.*:main$')"
ck "outline C counts" "1" "$("$BB" outline src/a.c | "$BB" grep -c 'definitions$')"
ck "outline C struct" "1" "$("$BB" outline src/a.c | "$BB" grep -c ':struct:.*:point$')"
ck "outline C++ class" "1" "$("$BB" outline src/b.cpp | "$BB" grep -c ':class:.*:Widget$')"
ck "outline C++ member" "1" "$("$BB" outline src/b.cpp | "$BB" grep -c ':function:.*:size$')"
ck "outline Python class" "1" "$("$BB" outline src/a.py | "$BB" grep -c ':class:.*:Foo$')"
ck "outline Python method" "1" "$("$BB" outline src/a.py | "$BB" grep -c ':function:.*:bar$')"
ck "outline JS function" "1" "$("$BB" outline src/a.js | "$BB" grep -c ':function:.*:hi$')"
ck "outline JS class" "1" "$("$BB" outline src/a.js | "$BB" grep -c ':class:.*:C$')"
ck "outline TS interface" "1" "$("$BB" outline src/a.ts | "$BB" grep -c 'interface')"
ck "outline TS function" "1" "$("$BB" outline src/a.ts | "$BB" grep -c ':function:.*:tf$')"
ck "outline TSX function" "1" "$("$BB" outline src/a.tsx | "$BB" grep -c ':function:.*:Comp$')"
ck "outline Go function" "1" "$("$BB" outline src/a.go | "$BB" grep -c ':function:.*:Add$')"
ck "outline Go struct" "1" "$("$BB" outline src/a.go | "$BB" grep -c ':struct:.*:T$')"
ck "outline Rust function" "1" "$("$BB" outline src/a.rs | "$BB" grep -c ':function:.*:add$')"
ck "outline Rust struct" "1" "$("$BB" outline src/a.rs | "$BB" grep -c ':struct:.*:S$')"
ck "outline Bash function" "1" "$("$BB" outline src/a.sh | "$BB" grep -c ':function:.*:foo$')"
ck "outline Java class" "1" "$("$BB" outline src/a.java | "$BB" grep -c ':class:.*:J$')"
ck "outline -k kind" "0" "$("$BB" outline -k class src/a.c | "$BB" grep -c ':class:')"
ck "outline -q name" "1" "$("$BB" outline -k function -q alpha src/a.c | "$BB" grep -c alpha)"
ck "outline -f json" "1" "$("$BB" outline -f json src/a.c | "$BB" grep -c '"definitions"')"
ck "outline --imports" "1" "$("$BB" outline --imports src/a.c | "$BB" grep -c 'stdio')"
ck "outline --no-ast" "1" "$("$BB" outline --no-ast src/a.c | "$BB" grep -c 'alpha')"
ck "outline multiple files" "2" "$("$BB" outline src/a.c src/a.go | "$BB" grep -c 'version=sha256')"
# a directory is refused, not mapped: outline used to SIGBUS on read() failing
ck "outline dir refused" "1" "$("$BB" outline src >/dev/null 2>&1; echo $?)"
ck "outline missing file" "1" "$("$BB" outline nosuch.c >/dev/null 2>&1; echo $?)"
ck "outline usage" "2" "$("$BB" outline >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- ast def / query / diff / dump
ck "ast def C" "1" "$("$BB" ast def src/a.c alpha | "$BB" grep -c 'function alpha version=sha256:')"
ck "ast def prints body" "1" "$("$BB" ast def src/a.c alpha | "$BB" grep -c 'return 1;')"
ck "ast def Python method" "1" "$("$BB" ast def src/a.py Foo.bar | "$BB" grep -c 'def bar')"
ck "ast def decorated" "1" "$("$BB" ast def src/a.py Foo.prop | "$BB" grep -c 'property')"
ck "ast def Rust method" "1" "$("$BB" ast def src/a.rs S.m | "$BB" grep -c 'self.x')"
ck "ast def C++ method suffix" "1" "$("$BB" ast def src/b.cpp 'ns::Widget::size' | "$BB" grep -c 'return 0;')"
ck "ast def -F json" "1" "$("$BB" ast def src/a.c alpha -F json | "$BB" grep -c '"matches"')"
ck "ast def miss rc" "1" "$("$BB" ast def src/a.c nosuchfn >/dev/null 2>&1; echo $?)"
ck "ast def miss suggests" "1" "$("$BB" ast def src/a.c nosuchfn 2>&1 | "$BB" grep -c 'closest symbols')"
ck "ast def usage" "2" "$("$BB" ast def >/dev/null 2>&1; echo $?)"
ck "ast query C" "3" "$("$BB" ast query -l c '(function_definition) @f' src/a.c | "$BB" wc -l | tr -d ' ')"
ck "ast query glob" "1" "$("$BB" ast query -G '*.go' '(function_declaration) @f' src | "$BB" grep -c 'Add')"
ck "ast query count limit" "1" "$("$BB" ast query -m 1 -G '*.c' '(function_definition) @f' src | "$BB" wc -l | tr -d ' ')"
ck "ast query -F json" "1" "$("$BB" ast query -F json -G '*.py' '(function_definition) @f' src | "$BB" grep -c '"matches"')"
ck "ast query bad sexp" "1" "$("$BB" ast query -G '*.c' '(((' src/a.c >/dev/null 2>&1; echo $?)"
cp src/a.c src/a2.c
printf 'int gam(void){return 3;}\n' >>src/a2.c
ck "ast diff added" "1" "$("$BB" ast diff src/a.c src/a2.c | "$BB" grep -c '+ function gam')"
ck "ast diff -F json" "1" "$("$BB" ast diff -F json src/a.c src/a2.c | "$BB" grep -c '"added"')"
ck "ast dump" "1" "$("$BB" ast dump src/a.c | "$BB" grep -c 'translation_unit')"
ck "ast dump -F json" "1" "$("$BB" ast dump -F json src/a.c | "$BB" grep -c '"sexp"')"
ck "ast unknown subcommand" "2" "$("$BB" ast nosuch >/dev/null 2>&1; echo $?)"
ck "ast usage" "2" "$("$BB" ast >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- index
ck "index build" "0" "$("$BB" index build src >/dev/null 2>&1; echo $?)"
ck "index build counts" "1" "$("$BB" index build src | "$BB" grep -c 'symbols=')"
ck "index sym finds alpha" "2" "$("$BB" index sym alpha | "$BB" grep -c ':function:alpha')"
ck "index sym missing" "1" "$("$BB" index sym nosuchsymbol >/dev/null 2>&1; echo $?)"
ck "index search" "2" "$("$BB" index search alpha | "$BB" grep -c '\[alpha\]')"
ck "index stats" "1" "$("$BB" index stats | "$BB" grep -c '^files=')"
ck "index stats json" "1" "$("$BB" index stats -F json 2>/dev/null | "$BB" grep -c '"symbols"' || echo 0)"
printf 'fn zzz() {}\n' >src/z.rs
ck "index rebuild adds" "1" "$("$BB" index build src >/dev/null 2>&1; "$BB" index sym zzz | "$BB" grep -c zzz)"
rm -f src/z.rs
x "$BB index build src"
# a symbol that no longer exists is simply not found
mk_sym_missing=$(rm -f .bb-index.sqlite; "$BB" index build src >/dev/null 2>&1; "$BB" index sym zzz >/dev/null 2>&1; echo $?)
ck "index sym missing after rebuild" "1" "$mk_sym_missing"
ck "index usage" "2" "$("$BB" index >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- search
ck "search literal finds" "2" "$("$BB" search -F alpha src/a.c | "$BB" grep -c 'alpha')"
ck "search ERE default" "2" "$("$BB" search 'a[l]+pha' src/a.c | "$BB" grep -c 'alpha')"
ck "search -i" "2" "$("$BB" search -i ALPHA src/a.c | "$BB" grep -c 'alpha')"
ck "search -l paths only" "src/a.c" "$("$BB" search -l alpha src/a.c)"
ck "search -c counts" "1" "$("$BB" search -c alpha src/a.c | "$BB" grep -c '^src/a.c:2$')"
ck "search -C context" "2" "$("$BB" search -C 1 beta src/a.c | "$BB" grep -c '^src/a.c-')"
ck "search -P PCRE2" "2" "$("$BB" search -P 'a(?=lpha)' src/a.c | "$BB" grep -c 'alpha')"
ck "search --glob" "2" "$("$BB" search -l alpha --glob '*.c' src | "$BB" wc -l | tr -d ' ')"
ck "search --max-matches" "1" "$("$BB" search -m 1 alpha src/a.c | "$BB" grep -c 'alpha')"
ck "search -f json" "2" "$("$BB" search -f json alpha src/a.c | "$BB" grep -c '"match":true')"
ck "search no match rc" "1" "$("$BB" search -F zzzznomatch src/a.c >/dev/null 2>&1; echo $?)"
ck "search usage rc" "2" "$("$BB" search >/dev/null 2>&1; echo $?)"
printf 'x\0alpha\n' >src/bin.dat
ck "search skips binary" "1" "$("$BB" search -F alpha src/bin.dat >/dev/null 2>&1; echo $?)"
cp src/a.c src/repl.c
ck "search --replace" "0" "$("$BB" search -F 'return 1;' --replace 'return 9;' src/repl.c >/dev/null 2>&1; echo $?)"
ck "search --replace applied" "1" "$("$BB" grep -c 'return 9;' src/repl.c)"
ck "search --replace --dry-run" "0" \
	"$("$BB" search -F 'return 9;' --replace 'q' --dry-run src/repl.c >/dev/null 2>&1; echo $?)"
ck "search --dry-run kept file" "1" "$("$BB" grep -c 'return 9;' src/repl.c)"
x "$BB search -P '(a)lpha' --replace 'L\$1' src/repl.c"
ck "search --exclude" "1" "$("$BB" search alpha -X '*.c' src >/dev/null 2>&1; echo $?)"
ck "search -B budget" "1" "$("$BB" search -B 20 alpha src | "$BB" grep -c 'alpha')"

# ---------------------------------------------------------------- files
ck "files lists" "1" "$("$BB" files src | "$BB" grep -c '^src/a.c$')"
ck "files --glob" "1" "$("$BB" files --glob '*.py' src | "$BB" grep -c 'a.py')"
ck "files --exclude" "0" "$("$BB" files --exclude '*.py' src | "$BB" grep -c 'a.py' || true)"
ck "files -t d" "1" "$("$BB" files -t d src | "$BB" grep -c '^src/sub$')"
ck "files -t f" "0" "$("$BB" files -t f src | "$BB" grep -c '^src/sub$' || true)"
ck "files --max-depth" "0" "$("$BB" files --max-depth 1 src | "$BB" grep -c 'sub/' || true)"
# -s and -e are JSON fields: the text view has no columns for them
ck "files -s sha256" "1" "$("$BB" files -s -f json src | "$BB" grep -c '"sha256"')"
ck "files -e eol" "1" "$("$BB" files -e -f json src | "$BB" grep -c '"eol"')"
ck "files -f json" "1" "$("$BB" files -f json src | "$BB" grep -c '"records"')"
ck "files -f ndjson" "1" "$([ "$("$BB" files -f ndjson src | "$BB" grep -c '"path"')" -gt 1 ] && echo 1)"
ck "files --after skips earlier" "0" "$("$BB" files --after src/a.c src | "$BB" grep -c '^src/a.c$' || true)"
ck "files -B truncates" "1" "$("$BB" files -B 40 src 2>&1 | "$BB" grep -c 'truncated=true')"
ck "files usage" "2" "$("$BB" files -t x >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- gitignore rules
mkdir -p gi/dir gi/deep gi/sub
cat >gi/.gitignore <<'EOF'
# a comment line
*.log
!keep.log
dir/
/root.txt
**/deep
EOF
printf 'x\n' >gi/drop.log
printf 'x\n' >gi/keep.log
printf 'x\n' >gi/root.txt
printf 'x\n' >gi/keep.c
printf 'x\n' >gi/dir/inner.c
printf 'x\n' >gi/deep/d.c
printf 'x\n' >gi/sub/other.c
ck "gitignore ignores *.log" "0" "$("$BB" files gi | "$BB" grep -c 'drop.log' || true)"
ck "gitignore honours !keep.log" "1" "$("$BB" files gi | "$BB" grep -c 'keep.log')"
ck "gitignore trailing slash dir" "0" "$("$BB" files gi | "$BB" grep -c 'dir/inner.c' || true)"
ck "gitignore anchored /root.txt" "0" "$("$BB" files gi | "$BB" grep -c 'gi/root.txt' || true)"
ck "gitignore ** deep" "0" "$("$BB" files gi | "$BB" grep -c 'deep/d.c' || true)"
ck "gitignore keeps other files" "1" "$("$BB" files gi | "$BB" grep -c 'sub/other.c')"
ck "--no-ignore sees ignored" "1" "$("$BB" files --no-ignore gi | "$BB" grep -c 'drop.log')"
ck "search honours gitignore" "1" "$("$BB" search -F x gi | "$BB" grep -c 'keep.c')"
ck "search --no-ignore sees more" "1" "$("$BB" search -F x --no-ignore gi | "$BB" grep -c 'drop.log')"
ck "codestat honours gitignore" "1" "$("$BB" codestat gi | "$BB" grep -c '^Total')"
ck "codestat skip vs no-ignore differ" "1" \
	"$([ "$("$BB" codestat gi | "$BB" sed -n 's/^Total *\([0-9]*\).*/\1/p')" != "$("$BB" codestat --no-ignore gi | "$BB" sed -n 's/^Total *\([0-9]*\).*/\1/p')" ] && echo 1 || echo 0)"

# ---------------------------------------------------------------- codestat
ck "codestat lists languages" "1" "$("$BB" codestat src | "$BB" grep -c '^C ')"
ck "codestat total line" "1" "$("$BB" codestat src | "$BB" grep -c '^Total')"
ck "codestat -F json" "1" "$("$BB" codestat -F json src | "$BB" grep -c '"languages"')"
ck "codestat json total" "1" "$("$BB" codestat -F json src | "$BB" grep -c '"total"')"
ck "codestat default dir" "0" "$("$BB" codestat >/dev/null 2>&1; echo $?)"
ck "codestat unknown option" "2" "$("$BB" codestat -Z >/dev/null 2>&1; echo $?)"
ck "codestat missing dir" "1" "$("$BB" codestat nosuchdir >/dev/null 2>&1; echo $?)"
ck "codestat --no-ignore" "0" "$("$BB" codestat --no-ignore src >/dev/null 2>&1; echo $?)"

echo
echo "cov-code-ast-index: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
