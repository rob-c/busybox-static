#!/bin/bash
# Error-path coverage for the applets this project wrote itself.
#
#   ./tests/cov-applet-error-paths.sh [dist/darwin-arm64/bin/busybox]
#
# The functional suites cover these applets' happy paths. What stays uncovered in
# miscutils/ and coreutils/ is the other half of each file: no arguments at all, an
# unknown option, a file that is not there, malformed input, a selector that does not
# parse. Every case below drives an applet down one of those arms, and each arm is a
# separate `bb_show_usage()` / `bb_error_msg_and_die()` in the source.
#
# The table is measured, not assumed. Exit status is pinned per case because
# "rejects bad input" legitimately means 2 (usage) for an option-parsing applet, 1
# (documented failure) for a filtering one, and 0 for a reporter that simply finds
# nothing. When a case starts failing, the applet's behaviour changed: decide whether
# that was intended before updating the number here.
#
# Invariants checked for every case, in addition to the recorded status:
#   * no signal death (rc < 128) -- a bad argument must never crash
#   * stdin is always /dev/null, so nothing can block waiting for input
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-errpaths-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
note() { FAIL=$((FAIL+1)); printf 'FAIL %-42s %s\n' "$1" "$2"; }

# ---------------------------------------------------------------- fixtures
printf 'alpha\nbeta\ngamma\n' > f.txt
printf '{"a":1,"b":[1,2,3],"c":{"d":"x"}}\n' > f.json
printf 'name: app\nreplicas: 2\nports:\n  - 80\n' > f.yaml
printf 'title = "app"\n[server]\nport = 80\n' > f.toml
printf 'A=1\nB=two\n' > f.env
printf '<root><item id="1">x</item></root>\n' > f.xml
printf 'a,b,c\n1,2,3\n' > f.csv
printf '{ this is not json\n' > bad.json
printf 'a: [1, 2\n' > bad.yaml
printf 'a = = 1\n' > bad.toml
printf '<root><unclosed>\n' > bad.xml
printf 'diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n-a\n+b\n' > f.diff
MISS="$T/does-not-exist.txt"

# ---------------------------------------------------------------- cases
# label | want-rc | want-stderr(yes/no) | argv...
while IFS= read -r line; do
	case "$line" in '' | '#'*) continue ;; esac
	# Split on '|' into an array (a plain read would hand the last field the whole
	# remainder, which collapses multi-argument cases into one word).
	IFS='|' read -r -a f <<<"$line"
	label="${f[0]}"; want="${f[1]}"; want_err="${f[2]}"
	set -- "${f[@]:3}"
	errf="$T/e.$$"
	"$BB" "$@" </dev/null >/dev/null 2>"$errf"
	rc=$?
	if [ "$rc" -ge 128 ]; then
		note "$label" "died from signal $((rc - 128))"
	elif [ "$rc" != "$want" ]; then
		note "$label" "want rc=$want got $rc (stderr: $(head -1 "$errf"))"
	elif [ "$want_err" = yes ] && [ ! -s "$errf" ]; then
		note "$label" "rc=$rc but said nothing on stderr"
	elif [ "$want_err" = no ] && [ -s "$errf" ]; then
		note "$label" "rc=$rc but wrote to stderr: $(head -1 "$errf")"
	else
		PASS=$((PASS + 1))
	fi
	rm -f "$errf"
done <<'CASES'
# --- no-args
no-args: peek|2|yes|peek
no-args: replace|2|yes|replace
no-args: outline|2|yes|outline
no-args: why|2|yes|why
no-args: check|0|no|check
no-args: snapshot|0|no|snapshot
no-args: plan|2|yes|plan
no-args: search|2|yes|search
no-args: csv|0|no|csv
no-args: diffstat|0|no|diffstat
no-args: codec|2|yes|codec
no-args: semver|2|yes|semver
no-args: tree|0|no|tree
no-args: mark|2|yes|mark
no-args: gron|0|no|gron
no-args: sd|1|yes|sd
no-args: scc|0|no|scc
no-args: jq|0|no|jq
no-args: yq|0|no|yq
no-args: mlr|0|no|mlr
no-args: difft|1|yes|difft
no-args: ast-grep|1|yes|ast-grep
no-args: just|1|yes|just
no-args: box|2|yes|box
no-args: procinfo|0|no|procinfo
no-args: sqlite|2|yes|sqlite
no-args: toml|0|no|toml
no-args: dotenv|2|yes|dotenv
no-args: xml|1|no|xml
no-args: yaml|1|yes|yaml
no-args: cert|2|yes|cert
no-args: doctor|0|no|doctor
no-args: patchcheck|1|no|patchcheck
no-args: writefile|2|yes|writefile
no-args: files|0|no|files
no-args: file|2|yes|file
no-args: column|0|no|column
no-args: bench|2|yes|bench
no-args: patchapply|1|yes|patchapply
no-args: lua|0|no|lua
no-args: zstd|0|no|zstd
no-args: fswatch|2|yes|fswatch
no-args: codestat|0|no|codestat
no-args: ports|0|no|ports
no-args: http|2|yes|http
no-args: zip|1|yes|zip
no-args: waitfor|2|yes|waitfor
no-args: rg|1|yes|rg
no-args: fd|0|no|fd
no-args: bat|0|no|bat
no-args: fzf|2|yes|fzf
no-args: ninja|1|yes|ninja
no-args: curl|1|yes|curl
no-args: duckdb|0|no|duckdb
no-args: ast|2|yes|ast
no-args: index|2|yes|index
# --- unknown-opt
unknown-opt: peek|2|yes|peek|--definitely-not-an-option-zz
unknown-opt: replace|2|yes|replace|--definitely-not-an-option-zz
unknown-opt: outline|2|yes|outline|--definitely-not-an-option-zz
unknown-opt: why|2|yes|why|--definitely-not-an-option-zz
unknown-opt: check|2|yes|check|--definitely-not-an-option-zz
unknown-opt: snapshot|2|yes|snapshot|--definitely-not-an-option-zz
unknown-opt: plan|2|yes|plan|--definitely-not-an-option-zz
unknown-opt: search|2|yes|search|--definitely-not-an-option-zz
unknown-opt: csv|2|yes|csv|--definitely-not-an-option-zz
unknown-opt: diffstat|2|yes|diffstat|--definitely-not-an-option-zz
unknown-opt: codec|2|yes|codec|--definitely-not-an-option-zz
unknown-opt: semver|2|yes|semver|--definitely-not-an-option-zz
unknown-opt: tree|1|yes|tree|--definitely-not-an-option-zz
unknown-opt: mark|0|no|mark|--definitely-not-an-option-zz
unknown-opt: gron|1|yes|gron|--definitely-not-an-option-zz
unknown-opt: sd|1|yes|sd|--definitely-not-an-option-zz
unknown-opt: scc|1|yes|scc|--definitely-not-an-option-zz
unknown-opt: jq|2|yes|jq|--definitely-not-an-option-zz
unknown-opt: yq|1|yes|yq|--definitely-not-an-option-zz
unknown-opt: mlr|1|yes|mlr|--definitely-not-an-option-zz
unknown-opt: difft|1|yes|difft|--definitely-not-an-option-zz
unknown-opt: ast-grep|1|yes|ast-grep|--definitely-not-an-option-zz
unknown-opt: just|1|yes|just|--definitely-not-an-option-zz
unknown-opt: box|2|yes|box|--definitely-not-an-option-zz
unknown-opt: procinfo|2|yes|procinfo|--definitely-not-an-option-zz
unknown-opt: sqlite|2|yes|sqlite|--definitely-not-an-option-zz
unknown-opt: toml|2|yes|toml|--definitely-not-an-option-zz
unknown-opt: dotenv|2|yes|dotenv|--definitely-not-an-option-zz
unknown-opt: xml|2|yes|xml|--definitely-not-an-option-zz
unknown-opt: yaml|2|yes|yaml|--definitely-not-an-option-zz
unknown-opt: cert|2|yes|cert|--definitely-not-an-option-zz
unknown-opt: doctor|2|yes|doctor|--definitely-not-an-option-zz
unknown-opt: patchcheck|2|yes|patchcheck|--definitely-not-an-option-zz
unknown-opt: writefile|2|yes|writefile|--definitely-not-an-option-zz
unknown-opt: files|2|yes|files|--definitely-not-an-option-zz
unknown-opt: file|2|yes|file|--definitely-not-an-option-zz
unknown-opt: column|2|yes|column|--definitely-not-an-option-zz
unknown-opt: bench|2|yes|bench|--definitely-not-an-option-zz
unknown-opt: patchapply|2|yes|patchapply|--definitely-not-an-option-zz
unknown-opt: lua|2|yes|lua|--definitely-not-an-option-zz
unknown-opt: zstd|2|yes|zstd|--definitely-not-an-option-zz
unknown-opt: fswatch|2|yes|fswatch|--definitely-not-an-option-zz
unknown-opt: codestat|2|yes|codestat|--definitely-not-an-option-zz
unknown-opt: ports|2|yes|ports|--definitely-not-an-option-zz
unknown-opt: http|2|yes|http|--definitely-not-an-option-zz
unknown-opt: zip|1|yes|zip|--definitely-not-an-option-zz
unknown-opt: waitfor|2|yes|waitfor|--definitely-not-an-option-zz
unknown-opt: rg|1|yes|rg|--definitely-not-an-option-zz
unknown-opt: fd|1|yes|fd|--definitely-not-an-option-zz
unknown-opt: bat|1|yes|bat|--definitely-not-an-option-zz
unknown-opt: fzf|2|yes|fzf|--definitely-not-an-option-zz
unknown-opt: ninja|2|yes|ninja|--definitely-not-an-option-zz
unknown-opt: curl|1|yes|curl|--definitely-not-an-option-zz
unknown-opt: duckdb|1|yes|duckdb|--definitely-not-an-option-zz
unknown-opt: ast|2|yes|ast|--definitely-not-an-option-zz
unknown-opt: index|2|yes|index|--definitely-not-an-option-zz
# --- missing-file
missing-file: peek|1|yes|peek|does-not-exist.txt
missing-file: outline|1|yes|outline|does-not-exist.txt
missing-file: tree|0|no|tree|does-not-exist.txt
missing-file: search|1|no|search|does-not-exist.txt
missing-file: scc|1|yes|scc|does-not-exist.txt
missing-file: jq|3|yes|jq|does-not-exist.txt
missing-file: yq|3|yes|yq|does-not-exist.txt
missing-file: mlr|1|yes|mlr|does-not-exist.txt
missing-file: toml|2|yes|toml|does-not-exist.txt
missing-file: dotenv|2|yes|dotenv|does-not-exist.txt
missing-file: xml|1|yes|xml|does-not-exist.txt
missing-file: yaml|1|yes|yaml|does-not-exist.txt
missing-file: gron|1|yes|gron|does-not-exist.txt
missing-file: bat|1|yes|bat|does-not-exist.txt
missing-file: sd|1|yes|sd|does-not-exist.txt
missing-file: diffstat|2|yes|diffstat|does-not-exist.txt
missing-file: file|1|yes|file|does-not-exist.txt
missing-file: column|1|yes|column|does-not-exist.txt
missing-file: patchapply|1|yes|patchapply|does-not-exist.txt
missing-file: zip|1|yes|zip|does-not-exist.txt
missing-file: replace|1|yes|replace|does-not-exist.txt|--old|a|--new|b
missing-file: patchcheck|1|no|patchcheck|-d|no-such-patch-dir
missing-file: sqlite|0|no|sqlite|no-such.sqlite|select 1
missing-file: check|1|yes|check|-f|no-such-rules.txt
missing-file: log|1|yes|log|-D|noruns|nosuchrun
# --- malformed
malformed json|1|no|json|-f|bad.json|-g|.a
malformed json doc|1|no|json|-f|bad.json
malformed yaml|1|yes|yaml|-f|bad.yaml|-g|.a
malformed toml|1|yes|toml|-f|bad.toml|-g|.a
malformed xml|1|no|xml|-f|bad.xml|-s|//item
malformed csv|1|yes|csv|bad.csv
malformed gron|1|yes|gron|bad.json
bad json pointer|1|no|json|-f|f.json|-g|.[[
bad selector to xml|0|no|xml|-f|f.xml|-s|//[
bad jq filter|3|yes|jq|.[|f.json
bad sd regex|1|yes|sd|[|x|f.txt
bad search regex|2|yes|search|[|.
bad rg regex|1|yes|rg|[|.
bad ast-grep regex|1|no|ast-grep|-p|[|f.txt
bad ninja file|1|yes|ninja|-f|bad.json
bad just file|0|no|just|-f|bad.json
bad semver subcmd|2|yes|semver|1.2.3|1.2.4
bad codec subcmd|2|yes|codec|--to|base64|f.txt
bad sqlite statement|1|yes|sqlite|db2.sqlite|not sql at all
# --- ranges
peek bad range|1|yes|peek|-l|nonsense|f.txt
peek inverted range|1|yes|peek|-l|9:2|f.txt
outline bad format|2|yes|outline|-f|nope|f.txt
codec unknown kind|2|yes|codec|nosuchcodec|f.txt
replace no --old|2|yes|replace|f.txt
replace bad --expect|1|yes|replace|f.txt|--old|alpha|--new|x|--expect|nope
replace stale sha256|1|yes|replace|f.txt|--old|alpha|--new|x|--sha256|deadbeef
brief bad format|2|yes|brief|-F|nope|f.txt
scc bad format|0|no|scc|-f|nope|f.txt
files bad type|2|yes|files|--type|q|.
procinfo bad fmt|0|no|procinfo|-F|nope
doctor bad tool|0|no|doctor|-d|nosuchtool
waitfor no mode|2|yes|waitfor
writefile needs content|0|no|writefile|wf.txt
zstd missing input|1|yes|zstd|does-not-exist.txt
ports bad port|2|yes|ports|-p|99999
http needs url|2|yes|http
curl needs url|1|yes|curl
box bad subcommand|2|yes|box|nosuchsubcommand
ast bad subcommand|2|yes|ast|nosuchsubcommand
index bad subcommand|2|yes|index|nosuchsubcommand
plan bad subcommand|2|yes|plan|nosuchsubcommand
job bad subcommand|2|yes|job|nosuchsubcommand
cert bad subcommand|2|yes|cert|nosuchsubcommand
# --- happy
peek reads a file|0|no|peek|-l|1:2|f.txt
peek json output|0|no|peek|-F|json|f.txt
outline reads a file|0|no|outline|f.txt
tree reads a dir|0|no|tree|.
scc reads a dir|0|no|scc|.
json query|0|no|json|-f|f.json|-g|.a
json validate|0|no|json|-f|f.json
yaml query|0|no|yaml|-f|f.yaml|-g|.replicas
toml query|0|no|toml|-f|f.toml|-g|.title
dotenv query|0|no|dotenv|-f|f.env|-g|B
xml selector|0|no|xml|-f|f.xml|-s|//item
csv parse|0|no|csv|f.csv
csv with header|0|no|csv|-H|f.csv
gron json|0|no|gron|f.json
sd replace dry-run|0|no|sd|-p|alpha|ALPHA|f.txt
rg finds a line|0|no|rg|alpha|f.txt
rg json mode|0|no|rg|--json|alpha|f.txt
fd finds a file|0|no|fd|f.txt
bat reads a file|0|no|bat|f.txt
diffstat reads a diff|0|no|diffstat|f.diff
file identifies|0|no|file|f.txt
file mime|0|no|file|--mime|f.txt
writefile creates|0|no|writefile|out.txt|--content|hello
sqlite round trip|0|no|sqlite|db3.sqlite|create table t(x); insert into t values(1);
semver compare|0|no|semver|compare|1.2.3|1.2.4
semver parse|0|no|semver|parse|1.2.3
codec b64url|0|no|codec|b64url-encode|f.txt
lua runs code|0|no|lua|-e|print(1)
files lists|0|no|files|.
codestat|0|no|codestat|.
ports lists|0|no|ports
check runs|0|no|check
procinfo fds|0|no|procinfo|--fds
CASES

echo "applet-error-paths: $PASS pass, $FAIL fail (of $((PASS+FAIL)) checks)"
[[ $FAIL -eq 0 ]]
