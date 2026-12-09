#!/bin/bash
# Verification suite for 0.9.0 usage-driven latency optimizations:
#   1. ash EV_EXIT in-process self-exec for non-NOFORK applets (sed/awk/grep/pipelines)
#   2. sed -n 'A,Bp' early-exit fast path (exact parity + large-file speed)
#   3. job kqueue/inotify event-driven start & wait_for
#   4. run posix_spawn, inline stream scan, buffered timeline, O(1) .seq, prune qsort
#   5. ARMv8 hardware SHA-256 exact NIST/shasum parity
#   6. lua --server persistent NDJSON stdio coprocess
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

PASS=0
FAIL=0
ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-54s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

echo "== 1. ash EV_EXIT in-process self-exec =="
printf 'alpha\nbeta\ngamma\n' > "$T/in.txt"
ck "sh -c single sed" "BETA" "$("$BB" sh -c "$BB sed -n '2s/beta/BETA/p' '$T/in.txt'")"
ck "sh -c single awk" "3" "$("$BB" sh -c "$BB awk 'END{print NR}' '$T/in.txt'")"
ck "sh -c single grep" "beta" "$("$BB" sh -c "$BB grep beta '$T/in.txt'")"
ck "sh -c pipeline of busybox applets" "GAMMA" "$("$BB" sh -c "$BB cat '$T/in.txt' | $BB grep gamma | $BB tr a-z A-Z")"
ck "sh -c chain ending in sed" "ok|beta" "$("$BB" sh -c "printf 'ok|'; $BB sed -n '2p' '$T/in.txt'")"
"$BB" sh -c "$BB sed 's/alpha/ONE/' '$T/in.txt' > '$T/redir.txt'"
ck "sh -c EV_EXIT with stdout redirect" "ONE" "$("$BB" head -n 1 "$T/redir.txt")"
ck "sh -c EV_EXIT preserves temp env var" "val42" "$("$BB" sh -c "MY_EV_VAR=val42 $BB awk 'BEGIN{print ENVIRON[\"MY_EV_VAR\"]}'")"
ck "sh -c nested sh still works (not in-proc)" "nested_ok" "$("$BB" sh -c "$BB sh -c 'echo nested_ok'")"
set +e
"$BB" sh -c "$BB grep NOMATCH '$T/in.txt'" >/dev/null 2>&1
RC_G=$?
set -e
ck "sh -c EV_EXIT propagates non-zero exit" "1" "$RC_G"
# Verify PATH non-shadowing still holds for non-NOFORK applets
mkdir -p "$T/fakebin"
cat <<'EOF' > "$T/fakebin/sed"
#!/bin/sh
echo "CUSTOM_SED"
EOF
chmod +x "$T/fakebin/sed"
ck "sh -c EV_EXIT never shadows PATH sed" "CUSTOM_SED" "$(PATH="$T/fakebin:$PATH" "$BB" sh -c 'sed')"

echo "== 2. sed -n 'A,Bp' early-exit parity =="
"$BB" seq 1 20 > "$T/seq20.txt"
ck "sed -n single line 5p" "5" "$("$BB" sed -n '5p' "$T/seq20.txt")"
ck "sed -n range 3,5p" "3 4 5" "$("$BB" sed -n '3,5p' "$T/seq20.txt" | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed -n relative range 10,+2p" "10 11 12" "$("$BB" sed -n '10,+2p' "$T/seq20.txt" | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed -n reversed range 5,3p" "5" "$("$BB" sed -n '5,3p' "$T/seq20.txt")"
ck "sed -n multi-range 2p;4,5p" "2 4 5" "$("$BB" sed -n '2p;4,5p' "$T/seq20.txt" | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "sed -n past EOF 18,99p" "18 19 20" "$("$BB" sed -n '18,99p' "$T/seq20.txt" | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
printf 'line1\nline2_no_nl' > "$T/nonl.txt"
ck "sed -n no trailing nl on stop line" "line2_no_nl" "$("$BB" sed -n '2p' "$T/nonl.txt")"
# Still handles $ (no early exit) and multi-file missing-file error
ck "sed -n \$p still works" "20" "$("$BB" sed -n '$p' "$T/seq20.txt")"
set +e
"$BB" sed -n '1,2p' "$T/seq20.txt" "$T/does_not_exist.txt" >/dev/null 2>&1
RC_MF=$?
set -e
ck "sed -n multi-file still errors on missing 2nd file" "1" "$RC_MF"

echo "== 3. job event-driven start & wait_for =="
JROOT="$T/jobs"
JOUT=$("$BB" job -D "$JROOT" start --wait-for READY --wait-s 3 -F json -- "$BB" sh -c 'echo READY; sleep 0.2; echo DONE')
ck "job start --wait-for READY matched" "matched" "$(printf '%s' "$JOUT" | "$BB" json -g .wait_reason)"
JID=$(printf '%s' "$JOUT" | "$BB" json -g .job)
JST=$("$BB" job -D "$JROOT" status "$JID" --wait-for DONE --wait-s 3 -F json)
ck "job status --wait-for DONE matched" "matched" "$(printf '%s' "$JST" | "$BB" json -g .wait_reason)"
set +e
JEX=$("$BB" job -D "$JROOT" start --wait-for NEVER --wait-s 3 -F json -- "$BB" sh -c 'echo hi')
JEX_RC=$?
set -e
ck "job start exits 1 when process exits before needle" "1" "$JEX_RC"
ck "job start wait_reason=exited" "exited" "$(printf '%s' "$JEX" | "$BB" json -g .wait_reason)"

echo "== 4. run posix_spawn, inline scan, buffered timeline, .seq =="
RROOT="$T/runs"
ROUT=$("$BB" run -D "$RROOT" -F json -- "$BB" sh -c 'printf "l1\nl2\n"; printf "e1" >&2')
ck "run inline out_lines" "2" "$(printf '%s' "$ROUT" | "$BB" json -g .stdout_lines)"
ck "run inline out_bytes" "6" "$(printf '%s' "$ROUT" | "$BB" json -g .stdout_bytes)"
ck "run inline err_lines (no final nl)" "1" "$(printf '%s' "$ROUT" | "$BB" json -g .stderr_lines)"
ck "run inline err_bytes" "2" "$(printf '%s' "$ROUT" | "$BB" json -g .stderr_bytes)"
ck "run .seq file created" "1" "$([ -f "$RROOT/.seq" ] && echo 1 || echo 0)"
# Second run gets R2 via .seq
R2=$("$BB" run -D "$RROOT" -F json -- "$BB" true)
ck "run .seq increments to R2" "R2" "$(printf '%s' "$R2" | "$BB" json -g .run)"
# Binary stream detection inline
RBIN=$("$BB" run -D "$RROOT" -F json -- "$BB" sh -c 'printf "a\000b"')
ck "run inline binary detection" "true" "$(printf '%s' "$RBIN" | "$BB" json -g .binary)"
# Buffered timeline flush completeness (2000 lines)
RTL=$("$BB" run -D "$RROOT" -t --compact-header -- "$BB" seq 1 2000)
RTL_ID=$(printf '%s\n' "$RTL" | "$BB" sed -n '1s/^run=\(R[0-9]*\).*/\1/p')
ck "run -t buffered timeline has all 2000 lines" "2000" "$("$BB" wc -l < "$RROOT/$RTL_ID/timeline" | "$BB" tr -d ' ')"
# Prune with qsort
for n in 1 2 3 4 5; do
	"$BB" run -D "$RROOT" -r 3 --compact-header -- "$BB" true >/dev/null
done
RCNT=$(ls -d "$RROOT"/R* | "$BB" wc -l | "$BB" tr -d ' ')
ck "run -r 3 keeps 3 runs" "3" "$RCNT"

echo "== 5. ARMv8 hardware SHA-256 exact NIST & ref parity =="
ref_sha256() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$@" | awk '{print $1}'
	else
		sha256sum "$@" | awk '{print $1}'
	fi
}
ck "sha256 empty" "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" "$(printf '' | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "sha256 'abc'" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(printf 'abc' | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "sha256 55B" "$(printf '%055d' 0 | ref_sha256)" "$(printf '%055d' 0 | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "sha256 56B" "$(printf '%056d' 0 | ref_sha256)" "$(printf '%056d' 0 | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "sha256 63B" "$(printf '%063d' 0 | ref_sha256)" "$(printf '%063d' 0 | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "sha256 64B" "$(printf '%064d' 0 | ref_sha256)" "$(printf '%064d' 0 | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "sha256 65B" "$(printf '%065d' 0 | ref_sha256)" "$(printf '%065d' 0 | "$BB" sha256sum | "$BB" awk '{print $1}')"
dd if=/dev/urandom of="$T/rand.bin" bs=1024 count=256 2>/dev/null
ck "sha256 256KB random matches ref" "$(ref_sha256 "$T/rand.bin")" "$("$BB" sha256sum "$T/rand.bin" | "$BB" awk '{print $1}')"

echo "== 6. lua --server persistent NDJSON coprocess =="
mkdir -p "$T/sub"
printf 'hello_sub' > "$T/sub/f.txt"
cat <<EOF > "$T/reqs.ndjson"
{"id":1,"code":"x = 99; print('hi', 1+1); return {a=x, b=bb.null}"}
{"id":"two","code":"return x == nil"}
{"id":3,"code":"return bb.readfile('f.txt')","cwd":"$T/sub"}
{"id":4,"code":"return bb.readfile('f.txt')"}
{"id":5,"code":"error('boom')"}
not valid json
{"id":6,"code":"local t = {}; t.self = t; return t"}
{"id":7,"code":"local t = {v=1}; for i=1,55 do t = {c=t} end; return #bb.json_encode(t) > 200"}
{"id":8,"code":"return bb.sha256('abc')"}
EOF
"$BB" lua --server < "$T/reqs.ndjson" > "$T/resps.ndjson"
ck "lua --server returned 9 lines" "9" "$("$BB" wc -l < "$T/resps.ndjson" | "$BB" tr -d ' ')"
L1=$("$BB" sed -n '1p' "$T/resps.ndjson")
L2=$("$BB" sed -n '2p' "$T/resps.ndjson")
L3=$("$BB" sed -n '3p' "$T/resps.ndjson")
L4=$("$BB" sed -n '4p' "$T/resps.ndjson")
L5=$("$BB" sed -n '5p' "$T/resps.ndjson")
L6=$("$BB" sed -n '6p' "$T/resps.ndjson")
L7=$("$BB" sed -n '7p' "$T/resps.ndjson")
L8=$("$BB" sed -n '8p' "$T/resps.ndjson")
L9=$("$BB" sed -n '9p' "$T/resps.ndjson")
ck "req 1 ok + result.a" "true|99" "$(printf '%s' "$L1" | "$BB" json -g .ok)|$(printf '%s' "$L1" | "$BB" json -g .result.a)"
ck "req 1 stdout captured" "$(printf 'hi\t2')" "$(printf '%s' "$L1" | "$BB" json -g .stdout)"
ck "req 2 _ENV isolated (x == nil)" "true" "$(printf '%s' "$L2" | "$BB" json -g .result)"
ck "req 3 cwd override works" "hello_sub" "$(printf '%s' "$L3" | "$BB" json -g .result)"
ck "req 4 cwd restored (f.txt nil)" "null" "$(printf '%s' "$L4" | "$BB" json -g .result)"
ck "req 5 runtime error ok=false" "false" "$(printf '%s' "$L5" | "$BB" json -g .ok)"
ck "req 6 invalid JSON ok=false" "false" "$(printf '%s' "$L6" | "$BB" json -g .ok)"
ck "req 7 cyclic table caught cleanly (no crash)" "false" "$(printf '%s' "$L7" | "$BB" json -g .ok)"
ck "req 8 55-level nested table encodes cleanly" "true" "$(printf '%s' "$L8" | "$BB" json -g .result)"
ck "req 9 recovers after errors + hw sha256" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(printf '%s' "$L9" | "$BB" json -g .result)"

echo
echo "========================================"
echo "perf-0.9.0: $PASS passed, $FAIL failed"
echo "========================================"
[[ "$FAIL" -eq 0 ]]
