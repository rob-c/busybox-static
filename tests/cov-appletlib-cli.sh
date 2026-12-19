#!/bin/bash
# Coverage suite for libbb/appletlib.c -- the multi-call CLI itself:
# `busybox` with no arguments, --help/--version/--list/--list-full, --show,
# --caps (plain / --tools / --format json / bad args), --install (-s and
# hardlinks, absolute and missing and relative DIR), --error-ids, applet
# dispatch through a symlink, and the "applet not found" paths.
#
#   ./tests/cov-appletlib-cli.sh [dist/darwin-arm64/bin/busybox]
#
# appletlib.c is 1,667 lines and most of busybox_main() is never reached by the
# functional suites: they all invoke an applet and leave.  Everything below runs
# the binary as a *multi-call binary* instead.
#
# Never run `busybox --install` without a DIR: with no argument it installs into
# /usr/bin, /usr/sbin, /bin and /sbin (observed: EPERM on macOS, and rc=0 anyway,
# so a test would pass while trying to write system directories).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-appletlib-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { # ck <name> <want> <got>
	if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi
}
ck_re() { # ck_re <name> <ere> <got>
	if [[ "$3" =~ $2 ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want re[%s] got [%s]\n' "$1" "$2" "$3"; fi
}
rc_of() { local r=0; "$@" >/dev/null 2>&1 || r=$?; echo "$r"; }

# ---------------------------------------------------------------- no-argument form
# `busybox` and `busybox --help` both print the long banner and exit 0.  rc=0 with
# no applet named is the only case where the binary exits successfully without
# doing work, so it is worth pinning: a regression here breaks every
# "did busybox even start" probe in the scripts/ tree.
out=$("$BB" 2>/dev/null)
ck "no args rc"        "0" "$(rc_of "$BB")"
ck_re "no args banner" 'multi-call binary' "$out"
ck_re "no args install line" 'busybox --install \[-s\] \[DIR\]' "$out"
ck "same as --help"    "$out" "$("$BB" --help 2>/dev/null)"
# `-h` is not a busybox option: it is looked up as an applet name and missed.
ck "-h is not an option" "127" "$(rc_of "$BB" -h)"

# ---------------------------------------------------------------- --version / --list
ck_re "--version banner" '^BusyBox v[0-9]' "$("$BB" --version 2>/dev/null)"
# `--version` only wins when it is the whole command line: with a word after it,
# `--version` is read as an applet NAME (`busybox --version ls` -> not found).
ck "--version alone rc" "0" "$(rc_of "$BB" --version)"
ck "--version plus a word is an applet" "127" "$(rc_of "$BB" --version ls)"
ck_re "--version plus a word msg" '^--version: applet not found' \
	"$("$BB" --version ls 2>&1 >/dev/null)"

list=$("$BB" --list 2>/dev/null)
ck "--list has ls"  "1" "$(printf '%s\n' "$list" | grep -cx ls)"
ck "--list has sh"  "1" "$(printf '%s\n' "$list" | grep -cx sh)"
ck "--list has no dupes" "" "$(printf '%s\n' "$list" | sort | uniq -d)"
ck_re "--list-full is path-prefixed" '^(usr/)?(s?bin)/' "$("$BB" --list-full 2>/dev/null | head -1)"
ck "--list-full count == --list count" \
	"$(printf '%s\n' "$list" | wc -l | tr -d ' ')" \
	"$("$BB" --list-full 2>/dev/null | wc -l | tr -d ' ')"
# Trailing words after --list are ignored rather than treated as applets.
ck "--list ignores extra args" "$(printf '%s\n' "$list" | wc -l | tr -d ' ')" \
	"$("$BB" --list-full --help 2>/dev/null | wc -l | tr -d ' ')"

# ---------------------------------------------------------------- --show
# --show looks up a PACKED SCRIPT, not an applet: this build packs none, so every
# name (including an applet's) misses and dies.  The lookup-failure branch is the
# only reachable half of --show here; the rest needs PACKED_SCRIPTS, which this
# config does not generate (see the coverage ledger).
ck "--show applet name rc" "1" "$(rc_of "$BB" --show ls)"
ck_re "--show applet name msg" "script 'ls' not found" "$("$BB" --show ls 2>&1 >/dev/null)"
ck "--show missing rc" "1" "$(rc_of "$BB" --show nope)"
ck_re "--show missing msg" "script 'nope' not found" "$("$BB" --show nope 2>&1 >/dev/null)"
ck_re "--show no arg" 'requires an argument' "$("$BB" --show 2>&1 >/dev/null)"
ck "--show no arg rc" "1" "$(rc_of "$BB" --show)"

# ---------------------------------------------------------------- --caps
caps=$("$BB" --caps 2>/dev/null)
ck_re "--caps text form" 'applets=[0-9]+' "$caps"
caps_json=$("$BB" --caps --format json 2>/dev/null)
ck_re "--caps json schema" '^\{"schema":1' "$caps_json"
ck_re "--caps json names"  '"names":\[' "$caps_json"
ck_re "--caps json features" '"features":\[' "$caps_json"
ck_re "--caps json build size" '"build":\{"size":[0-9]+\}' "$caps_json"
# The JSON count must agree with --list: they read the same applet table, and a
# disagreement means one of the two paths never ran.
ck "--caps count == --list count" \
	"$(printf '%s\n' "$list" | wc -l | tr -d ' ')" \
	"$(printf '%s' "$caps_json" | "$BB" sed -n 's/.*"count":\([0-9]*\).*/\1/p')"
ck_re "--caps --tools ndjson" '^\{"schema":1,"name":"' "$("$BB" --caps --tools 2>/dev/null | head -1)"
ck_re "--caps --tools has usage" '"usage":"' "$("$BB" --caps --tools 2>/dev/null | head -1)"
ck_re "--caps --tools has exit codes" '"exit_codes":"' "$("$BB" --caps --tools 2>/dev/null | head -1)"
ck "--caps --tools count is stable" \
	"$("$BB" --caps --tools 2>/dev/null | wc -l | tr -d ' ')" \
	"$("$BB" --caps --tools 2>/dev/null | wc -l | tr -d ' ')"
ck "--caps --format bogus rc" "1" "$(rc_of "$BB" --caps --format bogus)"
ck_re "--caps --format bogus msg" 'format needs json' "$("$BB" --caps --format bogus 2>&1 >/dev/null)"
ck "--caps --bogus rc" "1" "$(rc_of "$BB" --caps --bogus)"
ck_re "--caps --bogus msg" "unknown argument '--bogus'" "$("$BB" --caps --bogus 2>&1 >/dev/null)"

# ---------------------------------------------------------------- --install
# Symlinks (-s) and hardlinks, always into a directory this test created: with no
# DIR the binary installs into the system bin directories.
mkdir -p inst_s inst_h
"$BB" --install -s "$T/inst_s" >/dev/null 2>&1
ck "install -s made links"   "yes" "$(test -L inst_s/ls && echo yes || echo no)"
ck "install -s points at bb" "yes" \
	"$([[ "$(readlink inst_s/ls)" == "$BB" ]] && echo yes || echo no)"
ck "install -s ls runs"      "0" "$(rc_of inst_s/ls "$T")"
"$BB" --install "$T/inst_h" >/dev/null 2>&1
ck "install hardlink exists" "yes" "$(test -f inst_h/cat && echo yes || echo no)"
ck "install hardlink shares inode" "yes" \
	"$([[ "$(ls -i inst_h/cat | awk '{print $1}')" == "$(ls -i "$BB" | awk '{print $1}')" ]] && echo yes || echo no)"
# Missing DIR: the install loop reports per-applet errors and still exits 0.
out=$("$BB" --install -s "$T/does-not-exist" 2>&1)
ck "install missing dir rc"  "0" "$(rc_of "$BB" --install -s "$T/does-not-exist")"
ck_re "install missing dir msg" 'No such file or directory' "$out"
# Relative DIR is accepted (it is joined, not validated) and fails the same way.
ck "install relative dir rc" "0" "$(rc_of "$BB" --install -s rel-nope)"

# ---------------------------------------------------------------- --error-ids
# Ids go to stdout, messages to stderr: the split is the whole point of the flag.
ck "error-ids stdout only"  "hi" "$("$BB" --error-ids echo hi 2>/dev/null)"
ck "error-ids keeps rc"     "3"  "$(rc_of "$BB" --error-ids sh -c 'exit 3')"
ck "error-ids no arg rc"    "1"  "$(rc_of "$BB" --error-ids)"
ck_re "error-ids no arg msg" 'requires an argument' "$("$BB" --error-ids 2>&1 >/dev/null)"
ck "error-ids needs a word" "127" "$(rc_of "$BB" --error-ids nope-not-an-applet)"

# ---------------------------------------------------------------- dispatch
# A symlink named after an applet is the normal installation shape and a different
# code path from `busybox ls`: lbb_main derives the applet from argv[0].
mkdir -p d
ln -s "$BB" d/ls
ck "symlink dispatch" "0" "$(rc_of d/ls "$T")"
ck_re "symlink dispatch output" 'inst_s' "$(d/ls "$T" 2>/dev/null)"
ln -s "$BB" d/busybox
ck "symlink named busybox still multi-call" "0" "$(rc_of d/busybox --version)"
# dd is an applet that installs signal handlers and touches stdin/stdout plumbing.
ck "dispatch dd piping" "1" "$(printf 'x' | "$BB" dd bs=1 count=1 2>/dev/null | wc -c | tr -d ' ')"

# ---------------------------------------------------------------- not found
ck "unknown applet rc" "127" "$(rc_of "$BB" bogusapplet)"
ck_re "unknown applet msg" 'bogusapplet: applet not found' "$("$BB" bogusapplet 2>&1 >/dev/null)"
# `--` is not special: it is an applet name too, and missing.
ck "-- is an applet name" "127" "$(rc_of "$BB" -- ls /nonexistent-zz)"
ck_re "-- not-found msg" '^--: applet not found' "$("$BB" -- ls 2>&1 >/dev/null)"
# A name close to a real one still misses; the suggestion path must not crash.
ck "near-miss applet rc" "127" "$(rc_of "$BB" lsss)"
ck "empty applet rc" "127" "$(rc_of "$BB" '')"

# ---------------------------------------------------------------- applet-level help
# `--help APPLET` is the multi-call form; `APPLET --help` is handled inside the
# applet and prints the busybox banner first.  Both exit 0.
ck_re "--help APPLET" 'Usage: ls' "$("$BB" --help ls 2>/dev/null)"
ck "--help APPLET rc" "0" "$(rc_of "$BB" --help ls)"
ck_re "APPLET --help prints usage" 'Usage: ls' "$("$BB" ls --help 2>&1)"
ck_re "APPLET --help prints banner" 'multi-call binary' "$("$BB" ls --help 2>&1)"
ck "APPLET --help rc" "0" "$(rc_of "$BB" ls --help)"
ck "--help unknown applet rc" "127" "$(rc_of "$BB" --help bogusapplet)"
ck_re "--help unknown applet msg" 'bogusapplet: applet not found' "$("$BB" --help bogusapplet 2>&1 >/dev/null)"

echo "appletlib-cli: $PASS pass, $FAIL fail (of $((PASS+FAIL)) checks)"
[[ $FAIL -eq 0 ]]
