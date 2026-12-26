#!/bin/bash
# tests/subset-coverage.sh - how much of each upstream tool the busybox subset covers
#
# The plan calls four tools "absorbed as subsets". A category is not a
# measurement, so this counts the surface: the upstream binary's own help lists
# its commands, our applet's --caps lists ours, and the script prints
# covered / total with the missing names.
#
# shellcheck is counted differently: its rules are SCxxxx codes, so the upstream
# binary's codes come from its strings and ours from the applet source. That is
# "codes present", not "codes implemented identically" - the plan says so.
#
#   bash tests/subset-coverage.sh [--json]
#
# Upstream binaries are looked up in $UPSTREAM_DIR (default ~/.pi/agent/bin).
# A missing one is reported as unknown, never as full coverage.
set -u

BB="${BB:-./build/darwin-arm64/busybox}"
UP="${UPSTREAM_DIR:-$HOME/.pi/agent/bin}"
JSON=0
[ "${1:-}" = "--json" ] && JSON=1

[ -x "$BB" ] || { echo "not executable: $BB (set BB=)" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/cov.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT

# our advertised list for an applet, one name per line
ours() {
	"$BB" "$1" --caps 2>/dev/null | python3 -c '
import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
names = d.get("supported") or d.get("features") or []
for n in names:
    if isinstance(n, str) and ":" not in n and " " not in n:
        print(n)
'
}

# upstream command names from its --help: lines like "  name:   text" or "  name    text"
theirs() {
	local tool="$1"
	if [ ! -x "$UP/$tool" ]; then
		return 1
	fi
	if [ "$tool" = prek ]; then
		"$UP/$tool" --help 2>&1 | awk '
			/^Commands:/ {inside=1; next}
			inside && /^[^ ]/ {inside=0}
			inside && /^  [a-z][a-z0-9-]*[ ]{2,}/ {gsub(/ .*/,"",$1); print $1}'
		return 0
	fi
	if [ "$tool" = bd ]; then
		"$UP/$tool" --help 2>&1 | awk '
			/^[A-Z][A-Za-z &]+:$/ {inside=1; next}
			/^Usage:/ {inside=0}
			inside && /^  [a-z][a-z0-9-]*[ ]{2,}/ {print $1}'
		return 0
	fi
	"$UP/$tool" --help 2>&1 | awk '/^  [a-z][a-z0-9-]*:/ {sub(/:.*/,"",$1); print $1}'
}

report_line() { # tool covered total missing_csv
	if [ "$JSON" = 1 ]; then
		printf '{"tool":"%s","covered":%s,"total":%s,"missing":"%s"}' \
			"$1" "$2" "$3" "$(printf '%s' "$4" | sed 's/"/\\"/g')"
	else
		printf '%-11s %3s/%-3s %s\n' "$1" "$2" "$3" "$(printf '%s' "$4" | cut -c1-96)"
	fi
}

[ "$JSON" = 1 ] && printf '{"schema":1,"upstream":"%s","tools":[' "$UP"
first=1
sep() { if [ "$JSON" = 1 ]; then [ "$first" = 1 ] && first=0 || printf ','; fi; }

# ---------------------------------------------------------------- command sets
for tool in gh prek bd; do
	if ! theirs "$tool" > "$T/$tool.up" 2>/dev/null || [ ! -s "$T/$tool.up" ]; then
		sep; report_line "$tool" 0 0 "upstream binary not found in $UP (unknown, not zero)"
		continue
	fi
	ours "$tool" > "$T/$tool.ours" 2>/dev/null || : > "$T/$tool.ours"
	sort -u "$T/$tool.up" -o "$T/$tool.up"
	sort -u "$T/$tool.ours" -o "$T/$tool.ours"
	covered=$(comm -12 "$T/$tool.up" "$T/$tool.ours" | wc -l | tr -d ' ')
	total=$(wc -l < "$T/$tool.up" | tr -d ' ')
	missing=$(comm -23 "$T/$tool.up" "$T/$tool.ours" | tr '\n' ' ')
	sep; report_line "$tool" "$covered" "$total" "$missing"
done

# ---------------------------------------------------------------- shellcheck
# Codes come from a differential run on a small corpus, not from strings: the
# upstream binary is a stripped Haskell build where the codes are not literal.
if [ -x "$UP/shellcheck" ]; then
	mkdir -p "$T/corpus"
	cat > "$T/corpus/quote.sh" <<'EOS'
#!/bin/bash
x=$1
echo $x
for f in $(ls /tmp); do echo $f; done
if [ $x = 1 ]; then echo yes; fi
cd /tmp; rm -rf *
EOS
	cat > "$T/corpus/style.sh" <<'EOS'
#!/bin/bash
y=`date`
local z=$(echo hi)
echo "$y$z"
EOS
	upcodes=0; ourcodes=0; shared=0
	for f in "$T"/corpus/*.sh; do
		"$UP/shellcheck" -f gcc "$f" 2>/dev/null | grep -oE 'SC[0-9]{4}' | sort -u > "$f.up"
		BB_GRAMMARS="${BB_GRAMMARS:-$UP/libbb_grammars.dylib}" "$BB" shellcheck -f gcc "$f" \
			2>/dev/null | grep -oE 'SC[0-9]{4}' | sort -u > "$f.ours"
	done
	cat "$T"/corpus/*.up | sort -u > "$T/sc.up"
	cat "$T"/corpus/*.ours | sort -u > "$T/sc.ours"
	if [ -s "$T/sc.up" ]; then
		upcodes=$(wc -l < "$T/sc.up" | tr -d ' ')
		ourcodes=$(wc -l < "$T/sc.ours" | tr -d ' ')
		shared=$(comm -12 "$T/sc.up" "$T/sc.ours" | wc -l | tr -d ' ')
		missing=$(comm -23 "$T/sc.up" "$T/sc.ours" | tr '
' ' ')
		sep; report_line shellcheck "$shared" "$upcodes" "$missing (found $ourcodes code(s) in total)"
	else
		sep; report_line shellcheck 0 0 "upstream produced no codes on the corpus"
	fi

	# a linter that cannot build the AST must not exit 0
	if "$BB" shellcheck "$T/corpus/quote.sh" >/dev/null 2>&1; then
		sep; report_line "shellcheck!" 0 1 "WITHOUT the grammar sidecar it exits 0: silent pass"
	else
		sep; report_line "shellcheck!" 1 1 "without the sidecar it exits non-zero and says why"
	fi
else
	sep; report_line shellcheck 0 0 "upstream binary not found in $UP"
fi

[ "$JSON" = 1 ] && printf ']}\n'

if [ "$JSON" = 0 ]; then
	cat <<'NOTE'

covered/total is the command surface this applet advertises against the
upstream binary's own --help listing. It says nothing about how faithfully a
covered command behaves: `gh pr merge` existing in both is not parity.
shellcheck counts SCxxxx codes present in each binary/source, not identical
diagnostics. Treat the numbers as a floor and run the tool on real input before
dropping the upstream binary.
NOTE
fi
