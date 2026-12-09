#!/bin/bash
# Regression suite for post-0.8.2 BusyBox findings (patch 0048):
#   1. run idle_cpu_resets accuracy: no spurious resets on child startup (-W 1 sleep)
#      or active streaming / short runs (-W 120); genuine silent CPU work still resets.
#   2. run -r/--prune steady-state hygiene: -t and --compact-header never pollute stdout
#      with pruned=N keep=K even when gone > 0; plain text mode still reports pruned>0;
#      -J emits JSON prune event and -q stays silent.
#   3. lua bb.null sentinel & bb.json_decode / bb.json_encode array round-trip
#      (preserves dense arrays with nulls; optional {null=bb.null|false} / boolean arg).
#   4. run group_cpu_ms() counts reaped children's CPU (ri_child_* / cutime+cstime),
#      preventing false IDLE kills when a quiet parent spawns short-lived workers.
#   5. sed GNU ADDR,~N step/modulus range address (5,~4p, 1,~4p, 4,~4p, /re/,~4p, ~1, ~0).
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
ck_not_re() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		echo "FAIL [$name]: unexpected regex [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	else
		PASS=$((PASS + 1))
	fi
}

echo "== 1. run idle_cpu_resets accuracy =="
RD1="$TMP/idle-acc"
mkdir -p "$RD1"

# 1a. /bin/sh -c 'sleep 3' under -W 1 must report idle=true idle_cpu_resets=0 (no startup reset)
set +e
SLEEP_OUT="$("$BB" run --dir "$RD1" -t --compact-header -W 1 -- /bin/sh -c 'sleep 3')"
SLEEP_RC=$?
set -e
SLEEP_HDR="${SLEEP_OUT%%$'\n'*}"
ck "run -W 1 /bin/sh sleep 3 rc=3" "3" "$SLEEP_RC"
ck_re "run -W 1 /bin/sh sleep 3 idle=true" 'idle=true' "$SLEEP_HDR"
ck_re "run -W 1 /bin/sh sleep 3 idle_cpu_resets=0" 'idle_cpu_resets=0' "$SLEEP_HDR"

# 1b. Continuously streaming CPU-active command under -W 1 must NOT report idle_cpu_resets
STREAM_OUT="$("$BB" run --dir "$RD1" -t --compact-header -W 1 -- "$BB" sh -c 'i=0; while [ $i -lt 8 ]; do echo "tick $i"; "$BB" awk "BEGIN{s=0;for(j=0;j<200000;j++)s+=j}"; i=$((i+1)); done')"
STREAM_HDR="${STREAM_OUT%%$'\n'*}"
ck_re "run streaming -W 1 exit=0" 'exit=0' "$STREAM_HDR"
ck_not_re "run streaming -W 1 omits idle_cpu_resets" 'idle_cpu_resets=' "$STREAM_HDR"

# 1c. Short silent CPU command (1.5s) under -W 120 must NOT report idle_cpu_resets
SHORT_OUT="$("$BB" run --dir "$RD1" -t --compact-header -W 120 -- "$BB" awk 'BEGIN{s=0;for(i=0;i<3000000;i++)s+=i; print s}')"
SHORT_HDR="${SHORT_OUT%%$'\n'*}"
ck_re "run short silent -W 120 exit=0" 'exit=0' "$SHORT_HDR"
ck_not_re "run short silent -W 120 omits idle_cpu_resets" 'idle_cpu_resets=' "$SHORT_HDR"

# 1d. Genuine silent CPU-bound work exceeding -W 1 MUST survive and report idle_cpu_resets >= 1
CPU_OUT="$("$BB" run --dir "$RD1" -t --compact-header -W 1 -- "$BB" awk 'BEGIN{s=0;for(i=0;i<8000000;i++)s+=i; print "CPU_OK"}')"
CPU_HDR="${CPU_OUT%%$'\n'*}"
ck_re "run silent CPU -W 1 exit=0" 'exit=0' "$CPU_HDR"
ck_re "run silent CPU -W 1 reports idle_cpu_resets>=1" 'idle_cpu_resets=[1-9][0-9]*' "$CPU_HDR"
ck_re "run silent CPU -W 1 printed CPU_OK" 'CPU_OK' "$CPU_OUT"

echo "== 2. run -r/--prune steady-state stdout hygiene =="
PD="$TMP/prune-steady"
mkdir -p "$PD"
"$BB" run -D "$PD" -q -- "$BB" true >/dev/null
"$BB" run -D "$PD" -q -- "$BB" true >/dev/null

# 2a. -t -r 2 when pruning occurs: still prunes to 2 dirs, NO pruned= line on stdout
T_PRUNE="$("$BB" run -D "$PD" -t -r 2 -- "$BB" echo hi)"
ck_not_re "run -t -r 2 omits pruned= even when gone>0" '^pruned=' "$T_PRUNE"
ck "run -t -r 2 kept 2 dirs" "2" "$(ls "$PD" | "$BB" wc -l | "$BB" tr -d ' ')"

# 2b. --compact-header -r 2 (both with and without -t): NO pruned= line on stdout
C_PRUNE="$("$BB" run -D "$PD" -t --compact-header -r 2 -- "$BB" echo hi)"
ck_not_re "run -t --compact-header -r 2 omits pruned=" '^pruned=' "$C_PRUNE"
C_PLAIN="$("$BB" run -D "$PD" --compact-header -r 2 -- "$BB" echo hi)"
ck_not_re "run --compact-header -r 2 omits pruned=" '^pruned=' "$C_PLAIN"

# 2c. Plain text run -r 2 (no -t, no --compact-header, no -q): still prints pruned=1 keep=2
P_PRUNE="$("$BB" run -D "$PD" -r 2 -- "$BB" echo hi)"
ck_re "run plain -r 2 prints pruned=1 keep=2" '^pruned=1 keep=2$' "$P_PRUNE"

# 2d. -J -r 2 still emits structured JSON prune event (no plain text)
J_PRUNE="$("$BB" run -D "$PD" -J -r 2 -- "$BB" echo hi)"
ck_not_re "run -J -r 2 no plain pruned=" '^pruned=' "$J_PRUNE"
ck_re "run -J -r 2 JSON prune event" '"event":"prune","pruned":1,"keep":2' "$J_PRUNE"

echo "== 3. lua bb.null sentinel & json_decode/json_encode =="
# NB: `--list | grep -q` is racy under `set -o pipefail`: grep exits on the first
# match, --list dies of SIGPIPE, and the pipeline reports 141, so the whole lua
# group silently stops running while the suite still says "0 failed".
# Matching the captured list has no pipeline and no race.
if [[ " $("$BB" --list | "$BB" tr '\n' ' ') " == *" lua "* ]]; then
	# 3a. Default: arrays preserve null as bb.null, #a is dense, json_encode round-trips cleanly
	L1="$("$BB" lua -e 'local a = bb.json_decode("[1, null, 3]"); print(#a, a[2] == bb.null, bb.json_encode(a))')"
	ck "lua json_decode array null dense + round-trip" $'3\ttrue\t[1,null,3]' "$L1"

	# 3b. Default: object null stays nil (backwards compatible) while nested array keeps bb.null
	L2="$("$BB" lua -e 'local t = bb.json_decode("{\"x\":null,\"a\":[null,2]}"); print(t.x == nil, #t.a, t.a[1] == bb.null, bb.json_encode(t.a))')"
	ck "lua json_decode obj nil + nested array bb.null" $'true\t2\ttrue\t[null,2]' "$L2"

	# 3c. Opt-in {null = bb.null} and boolean true preserve null in objects and top-level too
	L3="$("$BB" lua -e 'local t = bb.json_decode("{\"x\":null}", { null = bb.null }); print(t.x == bb.null, bb.json_encode(t))')"
	ck "lua json_decode opts={null=bb.null}" $'true\t{"x":null}' "$L3"

	L4="$("$BB" lua -e 'local v = bb.json_decode("null", true); print(v == bb.null, bb.json_encode(v))')"
	ck "lua json_decode top-level null with true" $'true\tnull' "$L4"

	# 3d. Opt-out {null = false} gives legacy nil in arrays
	L5="$("$BB" lua -e 'local a = bb.json_decode("[1, null, 3]", { null = false }); print(a[2] == nil)')"
	ck "lua json_decode opts={null=false}" "true" "$L5"

	# 3e. Explicit bb.null encoding inside hand-built Lua array & object
	L6="$("$BB" lua -e 'print(bb.json_encode({1, bb.null, 3}), bb.json_encode({k = bb.null}))')"
	ck "lua json_encode manual bb.null" $'[1,null,3]\t{"k":null}' "$L6"

	# 3f. lua --help documents bb.null
	ck_re "lua --help mentions bb.null" 'bb\.null' "$("$BB" lua --help 2>&1)"
else
	echo "skip: lua not enabled"
fi

echo "== 4. run group_cpu_ms counts reaped short-lived children =="
RD4="$TMP/reaped-cpu"
mkdir -p "$RD4"
# A quiet parent spawning many short-lived awk workers under -W 1 must stay alive
# and complete, and the CPU those reaped children burned has to have restarted the
# idle deadline at least once.
#
# The iteration count matters: run samples the group's CPU at an interval derived
# from -W (clamp(idle_ms/4, 250, 5000) ms), so a loop that finishes inside one
# interval records no reset even though the work really was CPU-bound.  35 awk
# runs took ~0.6 s in a Linux container and the check flipped false roughly half
# the time; 120 keeps it well over several sample intervals on both platforms.
REAP_OUT="$("$BB" run --dir "$RD4" -t --compact-header -W 1 -- "$BB" sh -c "i=0; while [ \$i -lt 120 ]; do \"$BB\" awk 'BEGIN{s=0;for(j=0;j<150000;j++)s+=j}'; i=\$((i+1)); done; echo REAP_OK")"
REAP_HDR="${REAP_OUT%%$'\n'*}"
ck_re "run reaped short children -W 1 exit=0" 'exit=0' "$REAP_HDR"
ck_re "run reaped short children -W 1 printed REAP_OK" 'REAP_OK' "$REAP_OUT"
ck_re "run reaped short children -W 1 idle_cpu_resets>=1" 'idle_cpu_resets=[1-9][0-9]*' "$REAP_HDR"

echo "== 5. sed GNU ADDR,~N step/modulus range address =="
TEN="$(printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n')"

ck "sed 5,~4p" "5 6 7 8" "$(printf '%s\n' "$TEN" | "$BB" sed -n '5,~4p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed 1,~4p" "1 2 3 4" "$(printf '%s\n' "$TEN" | "$BB" sed -n '1,~4p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed 6,~4p" "6 7 8" "$(printf '%s\n' "$TEN" | "$BB" sed -n '6,~4p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed 4,~4p (already multiple)" "4" "$(printf '%s\n' "$TEN" | "$BB" sed -n '4,~4p')"
ck "sed 5,~1p" "5" "$(printf '%s\n' "$TEN" | "$BB" sed -n '5,~1p')"
ck "sed 5,~0p (no div0)" "5" "$(printf '%s\n' "$TEN" | "$BB" sed -n '5,~0p')"
ck "sed /2/,~4p regex start" "2 3 4" "$(printf '%s\n' "$TEN" | "$BB" sed -n '/^2$/,~4p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed regex repeated ~4p" "2 3 4 9 10" "$(printf '%s\n' "$TEN" | "$BB" sed -n '/^[29]$/,~4p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed 5,+3p still works" "5 6 7 8" "$(printf '%s\n' "$TEN" | "$BB" sed -n '5,+3p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"

# Single-address command rejects ~N range
set +e
"$BB" sed '1,~4a hi' </dev/null >/dev/null 2>&1
SED_A_RC=$?
set -e
ck "sed 1,~4a rejected" "1" "$([ "$SED_A_RC" -ne 0 ] && echo 1 || echo 0)"

echo ""
echo "=== 6. chpst/envdir: NUL bytes in envdir files must not segfault ==="
EDIR="$TMP/envdir-nul"
mkdir -p "$EDIR"
printf 'hello   \nsecond line\n' > "$EDIR/GOOD_VAR"
printf '\000\000\353\130\220\000no_newline' > "$EDIR/BIN_NUL"
printf 'prefix\000suffix' > "$EDIR/PREFIX_NUL"
: > "$EDIR/EMPTY_UNSET"
set +e
EDIR_OUT=$(EMPTY_UNSET=old "$BB" envdir "$EDIR" "$BB" sh -c 'printf "%s|%s|%s|%s" "${GOOD_VAR:-X}" "${BIN_NUL-UNSET}" "${PREFIX_NUL:-X}" "${EMPTY_UNSET-UNSET}"')
EDIR_RC=$?
set -e
ck "envdir exits 0 on NUL-containing files (no SIGSEGV)" "0" "$EDIR_RC"
ck "envdir sets/unsets expected values alongside binary files" "hello||prefix|UNSET" "$EDIR_OUT"

if [[ "$(uname -s)" == "Darwin" ]]; then
  echo ""
  echo "=== 7. Darwin: killall5 disabled (SysVinit shutdown tool unsafe on macOS) ==="
  set +e
  "$BB" --list | grep -qx "killall5"
  K5_PRESENT=$?
  set -e
  ck "killall5 absent from Darwin applet list" "1" "$([ "$K5_PRESENT" -ne 0 ] && echo 1 || echo 0)"
fi

echo ""
echo "========================================"
echo "bugfix-0.8.3: $PASS passed, $FAIL failed"
echo "========================================"
[[ "$FAIL" -eq 0 ]]
