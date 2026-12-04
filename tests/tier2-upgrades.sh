#!/bin/bash
# Tests for Tier 2 upgrades: tree flags, .gitignore in files/search/snapshot,
# waitfor --file-match, outline spans/filters/imports, brief -E/--strip-ansi/--head-tail,
# doctor --project, zip/unzip roundtrip.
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

echo "== Tier 2: tree =="
mkdir -p proj/src proj/build proj/.hidden
printf '*.log\nbuild/\n' > proj/.gitignore
printf 'int main(){}\n' > proj/src/app.c
printf 'secret\n' > proj/.hidden/x
printf 'junk\n' > proj/debug.log
printf 'obj\n' > proj/build/app.o

T_JSON="$("$BB" tree --gitignore -J proj)"
ck "tree -J valid json" "0" "$(printf '%s\n' "$T_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "tree --gitignore excludes build" "0" "$(printf '%s\n' "$T_JSON" | "$BB" grep -c 'app.o' || true)"
ck "tree --gitignore excludes .log" "0" "$(printf '%s\n' "$T_JSON" | "$BB" grep -c 'debug.log' || true)"
ck "tree -L 1 limits depth" "0" "$("$BB" tree -L 1 proj | "$BB" grep -c 'app.c' || true)"
ck "tree -a shows dotfiles" "1" "$("$BB" tree -a proj | "$BB" grep -c '\.hidden')"
ck "tree -d dirs only" "0" "$("$BB" tree -d proj | "$BB" grep -c 'app.c' || true)"
ck "tree -I excludes pattern" "0" "$("$BB" tree -I 'src|build' proj | "$BB" grep -c 'app.c' || true)"
ck "tree --noreport omits footer" "0" "$("$BB" tree --noreport proj | "$BB" grep -c 'directories' || true)"

echo "== Tier 2: .gitignore in files / search / snapshot =="
F_IGN="$("$BB" files proj)"
ck "files skips ignored .log" "0" "$(printf '%s\n' "$F_IGN" | "$BB" grep -c 'debug.log' || true)"
ck "files skips ignored build/" "0" "$(printf '%s\n' "$F_IGN" | "$BB" grep -c 'app.o' || true)"
F_ALL="$("$BB" files --no-ignore proj)"
ck "files --no-ignore sees debug.log" "1" "$(printf '%s\n' "$F_ALL" | "$BB" grep -c 'debug.log')"
F_ND="$("$BB" files --format ndjson proj)"
ck "files ndjson first line valid json" "0" "$(printf '%s\n' "$F_ND" | "$BB" head -1 | "$BB" json -c >/dev/null 2>&1; echo $?)"

printf 'NEEDLE_HERE\n' > proj/debug.log
printf 'NEEDLE_HERE\n' > proj/src/app.c
S_IGN="$("$BB" search -F NEEDLE_HERE proj)"
ck "search skips ignored file" "0" "$(printf '%s\n' "$S_IGN" | "$BB" grep -c 'debug.log' || true)"
ck "search finds non-ignored file" "1" "$(printf '%s\n' "$S_IGN" | "$BB" grep -c 'app.c')"
S_ALL="$("$BB" search --no-ignore -F NEEDLE_HERE proj)"
ck "search --no-ignore finds ignored file" "1" "$(printf '%s\n' "$S_ALL" | "$BB" grep -c 'debug.log')"

SNAP_JSON="$("$BB" snapshot -d proj --format json)"
ck "snapshot json valid" "0" "$(printf '%s\n' "$SNAP_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "snapshot skips ignored build/app.o" "0" "$(printf '%s\n' "$SNAP_JSON" | "$BB" grep -c 'app.o' || true)"

echo "== Tier 2: waitfor --file-match =="
printf 'starting...\n' > wf.log
(sleep 0.15; printf 'SERVER_LISTENING_9999\n' >> wf.log) &
WPID=$!
WF_OUT="$("$BB" waitfor --file-match wf.log --literal SERVER_LISTENING_9999 -T 5 --format json)"
wait "$WPID" || true
ck "waitfor --file-match valid json" "0" "$(printf '%s\n' "$WF_OUT" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "waitfor --file-match ok" "ok" "$(printf '%s\n' "$WF_OUT" | "$BB" json -g .status)"

echo "== Tier 2: outline spans, filters, imports =="
cat > sample.py <<'EOF'
import os
from sys import argv

class Greeter:
    def hello(self, name):
        return f"hi {name}"

def helper(x):
    return x + 1
EOF
O_JSON="$("$BB" outline -f json -I sample.py)"
ck "outline json valid" "0" "$(printf '%s\n' "$O_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "outline includes end_line" '"end_line":[0-9]+' "$O_JSON"
ck_re "outline includes end_byte" '"end_byte":[0-9]+' "$O_JSON"
ck_re "outline -I includes import" '"kind":"import"' "$O_JSON"
O_K="$("$BB" outline -k class sample.py)"
ck "outline -k class finds Greeter" "1" "$(printf '%s\n' "$O_K" | "$BB" grep -c 'Greeter')"
ck "outline -k class excludes helper" "0" "$(printf '%s\n' "$O_K" | "$BB" grep -c 'helper' || true)"
O_Q="$("$BB" outline -q help sample.py)"
ck "outline -q finds helper" "1" "$(printf '%s\n' "$O_Q" | "$BB" grep -c 'helper')"

echo "== Tier 2: brief -E / --strip-ansi / --head-tail =="
printf '\033[31mERROR_123\033[0m: bad\ninfo: ok\n' > b.log
B_ANSI="$("$BB" brief --strip-ansi b.log)"
ck "brief --strip-ansi removes escape" "0" "$(printf '%s' "$B_ANSI" | "$BB" grep -c $'\033' || true)"
B_ERE="$("$BB" brief -E -o 'ERROR_[0-9]+' b.log)"
ck "brief -E matches ERE" "1" "$(printf '%s\n' "$B_ERE" | "$BB" grep -c 'ERROR_123')"
B_HT="$(seq 1 200 | "$BB" brief --head-tail -B 200)"
ck "brief --head-tail includes line 1" "1" "$(printf '%s\n' "$B_HT" | "$BB" grep -cx '1')"
ck "brief --head-tail includes line 200" "1" "$(printf '%s\n' "$B_HT" | "$BB" grep -cx '200')"

echo "== Tier 2: doctor --project =="
mkdir -p myproj && printf '{"name":"demo"}\n' > myproj/package.json
DOC_JSON="$(cd myproj && "$BB" doctor --project --format json)"
ck "doctor --project valid json" "0" "$(printf '%s\n' "$DOC_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "doctor --project detects package.json" 'package\.json' "$DOC_JSON"

echo "== Tier 2: zip + unzip roundtrip =="
mkdir -p zsrc/sub
printf 'hello busybox zip\n' > zsrc/a.txt
printf 'repeated repeated repeated repeated repeated text!\n' > zsrc/sub/b.txt
"$BB" zip -r -q out.zip zsrc
mkdir -p zout
"$BB" unzip -q out.zip -d zout
ck "zip/unzip a.txt identical" "$(cat zsrc/a.txt)" "$(cat zout/zsrc/a.txt)"
ck "zip/unzip sub/b.txt identical" "$(cat zsrc/sub/b.txt)" "$(cat zout/zsrc/sub/b.txt)"

# Store mode -0 and junk paths -j
"$BB" zip -0 -j -q flat.zip zsrc/a.txt zsrc/sub/b.txt
mkdir -p zflat
"$BB" unzip -q flat.zip -d zflat
ck "zip -0 -j flat a.txt" "$(cat zsrc/a.txt)" "$(cat zflat/a.txt)"
ck "zip -0 -j flat b.txt" "$(cat zsrc/sub/b.txt)" "$(cat zflat/b.txt)"

echo "tier2-upgrades: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
