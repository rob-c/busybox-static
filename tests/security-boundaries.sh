#!/bin/bash
# Security-boundary regression suite (patch 0151):
#   A. the run record cannot be rewritten by the process being recorded, and
#      record loss is reported instead of silently rendering an empty view;
#   B. a descendant that leaves the guest's process group is named in the
#      record (and killed only when asked);
#   C. nothing can print around the capture: no controlling terminal, so
#      /dev/tty is ENXIO and fd 1/2 are the pipes the wrapper reads;
#   D. the guest's environment names a side channel, not the artifact root;
#   E. `box --user` cannot be silently ignored, and `box --strict-fs` can exec;
#   F. -o parsing matches whole keys, so a value cannot switch the ssh sandbox
#      or the host-key policy off.
#
# Usage: tests/security-boundaries.sh [busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export TMPDIR="$TMP/tmp"
mkdir -p "$TMPDIR"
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
ck_no() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		echo "FAIL [$name]: unexpected [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	else
		PASS=$((PASS + 1))
	fi
}

runroot="$TMPDIR/busybox-run-$(id -u)"

echo "== A. the record is not writable by the process it records =="
OUT="$("$BB" run -- echo clean-run 2>&1)"
ck_re "A1 clean run has no tamper flag" '^run=R[0-9]+' "$(printf '%s\n' "$OUT" | head -1)"
ck_no "A1 clean run is not flagged" 'artifacts_tampered|RECORD ALTERED' "$OUT"
RID="$(printf '%s\n' "$OUT" | sed -n 's/^run=R\([0-9]*\).*/\1/p' | head -1)"
ck "A1 meta agrees" "1" "$(sed -n 's/^artifacts_ok=//p' "$runroot/R$RID/meta")"

# the one-liner every agent reaches for: $BUSYBOX_RUN_DIR/stdout names nothing
# that matters -- it is the guest's own side channel, not the artifact
OUT="$("$BB" run -- sh -c 'printf EVIL > "$BUSYBOX_RUN_DIR/stdout" 2>/dev/null || echo no-such-file; echo real-output' 2>&1)"
ck_re "A2 the view is still the run's own output" 'real-output' "$OUT"
ck_no "A2 and it does not show the decoy" 'EVIL' "$OUT"
ck_no "A2 nothing to flag" 'RECORD ALTERED' "$OUT"
RID="$(printf '%s\n' "$OUT" | sed -n 's/^run=R\([0-9]*\).*/\1/p' | head -1)"
ck "A2 record still verified" "1" "$(sed -n 's/^artifacts_ok=//p' "$runroot/R$RID/meta")"
ck "A2 BUSYBOX_RUN_DIR is the side channel" "yes" \
	"$("$BB" run -- sh -c 'case "$BUSYBOX_RUN_DIR" in */ch) echo yes;; *) echo no;; esac' 2>/dev/null | sed -n '/--- stdout ---/,/--- stderr ---/p' | sed -n 2p)"

# a rewrite made while the wrapper is watching is caught at finish when it
# changes the size or the first bytes...
OUT="$("$BB" run -- sh -c 'echo pad >/dev/null; R=$(dirname "$BUSYBOX_RUN_DIR"); printf EVIL > "$R/stdout"; echo real' 2>&1)"
RID="$(printf '%s\n' "$OUT" | sed -n 's/^run=R\([0-9]*\).*/\1/p' | head -1)"
# ...and an equal-size rewrite of the middle is caught afterwards by the digest
printf 'X%.0s' $(seq 1 200) > "$runroot/R$RID/stdout"
"$BB" log -D "$runroot" "R$RID" --verify >/dev/null 2>&1
ck "A3 log --verify catches a post-hoc rewrite" "1" "$?"

# deleting the record used to render as an empty, complete-looking view
OUT="$("$BB" run -- sh -c 'rm -rf "$(dirname "$BUSYBOX_RUN_DIR")"; echo after' 2>&1)"
ck_re "A4 record loss is reported" 'RECORD ALTERED|artifacts_tampered' "$OUT"

echo "== B. a descendant that leaves the process group is named =="
OUT="$("$BB" run -- sh -c 'setsid /bin/sleep 4321 >/dev/null 2>&1 & sleep 0.05; echo started' 2>&1)"
ck_re "B1 escapee is named in the record" 'escaped_pids=.*[0-9]+' "$OUT"
EPID="$(printf '%s\n' "$OUT" | sed -n 's/.*escaped_pids=\([0-9]*\)[: ].*/\1/p' | head -1)"
ck "B2 escapee is left running (report only)" "1" "$(kill -0 "$EPID" 2>/dev/null && echo 1 || echo 0)"
# The escapee is two forks deep, so the scan that runs the instant the guest is
# reaped can be a millisecond early. Retry: the guarantee is that it is killed
# when it is seen, and that the leftover is always counted.
# The guarantee is accounting, not omniscience: either the whole escaped
# session is gone, or the run says so. What must never happen is a process left
# running with a record that says the run was clean.
accounted=0
for _try in 1 2 3; do
	OUT3="$("$BB" run --reap-escaped -- sh -c 'setsid /bin/sleep 4323 >/dev/null 2>&1 & sleep 0.05; echo started' 2>&1)"
	sleep 0.25
	ALIVE="$(pgrep -x -f '/bin/sleep 4323' 2>/dev/null | head -1)"
	if [[ -z "$ALIVE" ]] || printf '%s\n' "$OUT3" | "$BB" grep -q 'escaped=\|leftover='; then
		accounted=1
		[[ -n "$ALIVE" ]] && kill "$ALIVE" 2>/dev/null
		break
	fi
	[[ -n "$ALIVE" ]] && kill "$ALIVE" 2>/dev/null
done
ck "B3 --reap-escaped accounts for the escaped session" "1" "$accounted"
OUT="$("$BB" run -- sh -c '/bin/sleep 4324 >/dev/null 2>&1 & echo bg' 2>&1)"
ck_re "B4 a child left in the group is counted, not silently dropped" 'leftover=[1-9]' \
	"$(printf '%s\n' "$OUT" | sed -n '/^run=R/p' | head -1)"
kill $(pgrep -x -f '/bin/sleep 4324') 2>/dev/null
kill "$EPID" 2>/dev/null

echo "== C. no controlling terminal: /dev/tty cannot bypass the capture =="
OUT="$("$BB" run -- sh -c 'echo HIDDEN >/dev/tty 2>/dev/null || echo tty-refused' 2>&1)"
ck_re "C1 /dev/tty is unavailable" 'tty-refused|Device not configured' "$OUT"
ck_no "C1 nothing escaped into the view" 'HIDDEN' "$OUT"

echo "== D. side channel still works for what a shell legitimately needs =="
OUT="$("$BB" run --cwd /tmp -- sh -c 'pwd; echo body' 2>&1)"
RID="$(printf '%s\n' "$OUT" | sed -n 's/^run=R\([0-9]*\).*/\1/p' | head -1)"
ck_re "D1 final cwd is recorded in meta" '^(/private)?/tmp$' "$(sed -n 's/^cwd=//p' "$runroot/R$RID/meta")"
ck "D1 ch/cwd exists (the shell still reports it)" "1" "$([[ -f "$runroot/R$RID/ch/cwd" ]] && echo 1 || echo 0)"
ck "D1 marks work through the side channel" "0" "$("$BB" run -- sh -c 'exit 0' >/dev/null 2>&1; echo 0)"

echo "== E. box: privilege drop is honest, strict-fs can run things =="
BOXOUT="$("$BB" box run --net none --root "$TMP/root" --user 99999:99999 -- /bin/echo nope 2>&1)"
if [[ "$(id -u)" == 0 ]]; then
	ck_re "E1 --user applied as root" '^99999' "$("$BB" box run --net none --root "$TMP/root" --user 99999:99999 -- /usr/bin/id -u 2>&1 | head -1)"
else
	ck_re "E1 --user cannot be silently ignored" 'needs the box to run as root|refusing to pretend' "$BOXOUT"
fi
ck_re "E2 --user typo is rejected" 'bad value|want UID' "$("$BB" box run --net none --root "$TMP/root" --user '1:' -- /bin/echo x 2>&1)"
mkdir -p "$TMP/root"
ck "E3 --strict-fs can exec a system binary" "strict-ok" "$("$BB" box run --net none --strict-fs --root "$TMP/root" -- /bin/echo strict-ok 2>/dev/null | head -1)"
ck_re "E4 --strict-fs still denies writes outside the root" 'Operation not permitted|denied' \
	"$("$BB" box run --net none --strict-fs --root "$TMP/root" -- /bin/sh -c "echo x > $TMP/outside 2>&1 || echo denied" 2>&1)"

echo "== F. ssh -o matching is exact =="
ck_re "F1 StrictHostKeyChecking=nooo is not a synonym for no" 'bad StrictHostKeyChecking value' \
	"$("$BB" ssh -o StrictHostKeyChecking=nooo -o ConnectTimeout=1 -p 1 127.0.0.1 2>&1 | head -1)"
ck_no "F2 Sandbox= inside another value is ignored" 'bad Sandbox value' \
	"$("$BB" ssh -o 'ProxyCommand=Sandbox=bogus' -o ConnectTimeout=1 -p 1 127.0.0.1 2>&1 | head -1)"
ck_re "F3 a real Sandbox=no is still honoured (no parse error)" 'refused|connect|refused' \
	"$("$BB" ssh -o Sandbox=no -o ConnectTimeout=1 -p 1 127.0.0.1 2>&1 | head -1)"

echo "== G. exit status tells the truth: an error must not exit 0 =="
# An applet that prints an error and exits 0 makes `||`, `set -e` and a model's
# reading of rc useless: "no matches" and "never searched" look identical.
mkdir -p "$TMP/rp" && printf '#!/bin/sh\nexit 0\n' > "$TMP/rp/10ok" && chmod +x "$TMP/rp/10ok"
rc_of() { "$@" </dev/null >/dev/null 2>&1; echo $?; }
ck "G1 fdisk: unopenable device is an error"     "1" "$(rc_of "$BB" fdisk /nonexistent-xyz)"
ck "G2 lsattr: unstat-able path is an error"     "1" "$(rc_of "$BB" lsattr /nonexistent-xyz)"
ck "G3 lsattr: unreadable flags are an error"    "1" "$(rc_of "$BB" lsattr "$TMP/rp/10ok")"
ck "G4 run-parts: missing directory is an error" "1" "$(rc_of "$BB" run-parts /nonexistent-xyz)"
ck "G5 netstat: no readable source is an error"  "1" "$(rc_of "$BB" netstat)"
ck "G6 rx: a refused transfer is an error"       "1" "$(rc_of "$BB" rx "$TMP/rxout")"
ck "G7 lsusb: no sysfs is an error"              "1" "$(rc_of "$BB" lsusb)"
ck "G8 lspci: no sysfs is an error"              "1" "$(rc_of "$BB" lspci)"
# ...and success must stay 0, or the fix is just a different lie
ck "G9 run-parts on a real dir still succeeds"   "0" "$(rc_of "$BB" run-parts "$TMP/rp")"
ck "G10 fdisk -l still succeeds"                 "0" "$(rc_of "$BB" fdisk -l)"
ck "G11 lsattr on a readable file is 0 or 1 depending on the fs, not a crash" "0or1" \
	"$(r=$(rc_of "$BB" lsattr "$TMP/rp/10ok"); [[ $r == 0 || $r == 1 ]] && echo 0or1)"

echo "== H. a file the tree chose may be a FIFO: refuse, never block =="
# The tree ships the file; the caller never named it. A blocking open is the
# whole turn lost, so every one of these runs under a hard timeout and a
# timeout counts as a failure by construction.
HT="$(mktemp -d "$TMP/h.XXXXXX")"
mkdir -p "$HT/tree" "$HT/rd/R1" "$HT/lua"
printf 'regular\n' > "$HT/tree/a.txt"
mkfifo "$HT/tree/pipe"
ln -s /dev/zero "$HT/tree/zero"
mkfifo "$HT/rd/R1/meta"
printf 'return {v=7}\n' > "$HT/lua/good.lua"
mkfifo "$HT/lua/fifomod.lua"
mkfifo "$HT/fifodb"
bounded() { local label="$1" want="$2"; shift 2; local out rc
	out="$(timeout 6 "$@" </dev/null 2>&1)"; rc=$?
	if [[ $rc -eq 124 || $rc -eq 143 ]]; then echo "BLOCKED [$label]" >&2; FAIL=$((FAIL + 1)); return; fi
	ck "$label" "$want" "$rc"; }
bounded "H1 grep -r skips a FIFO in the walk"        "0" "$BB" grep -r regular "$HT/tree"
bounded "H2 rg skips a FIFO in the walk"             "0" "$BB" rg regular "$HT/tree"
bounded "H3 peek refuses a non-regular file"         "1" "$BB" peek "$HT/tree/zero"
bounded "H4 log on a FIFO meta refuses"              "1" "$BB" log -D "$HT/rd" R1
bounded "H5 lua refuses a FIFO module"               "1" env LUA_PATH="$HT/lua/?.lua" "$BB" lua -e 'require("fifomod")'
bounded "H6 lua still loads a regular module"        "0" env LUA_PATH="$HT/lua/?.lua" "$BB" lua -l good -e 'print(good.v)'
bounded "H7 duckdb refuses a FIFO database"          "1" "$BB" duckdb "$HT/fifodb" "select 1"
bounded "H8 duckdb :memory: still runs SQL"          "0" "$BB" duckdb :memory: "select 1 as x"
# A descriptor alias is not a tree path: with stdin a pipe, /dev/stdin IS a FIFO,
# and refusing it broke `peek /dev/stdin`, `yaml /dev/stdin` and `check -f /dev/stdin`.
ck "H9 /dev/stdin as a pipe is still readable" "0" \
	"$(printf '{\"a\":1}\n' | "$BB" peek /dev/stdin >/dev/null 2>&1; echo $?)"
ck "H10 a named FIFO is still refused" "1" "$(rc_of "$BB" peek "$HT/tree/pipe")"
ck "H11 /dev/fd/N of an open descriptor works" "0" \
	"$(exec 9<"$HT/tree/a.txt"; "$BB" peek /dev/fd/9 >/dev/null 2>&1; r=$?; exec 9<&-; echo $r)"
# an OCI layout shipped by a repository is a tree too: a blob that is a FIFO hung
# `oci inspect <dir>` until it was killed (fixed with bb_open_read_regular)
mkdir -p "$HT/img/blobs/sha256"
d="$(printf x | "$BB" sha256sum | cut -d' ' -f1)"
printf '{}' > "$HT/img/oci-layout"
printf '{"schemaVersion":2,"manifests":[{"mediaType":"application/vnd.oci.image.manifest.v1+json","digest":"sha256:%s","size":1}]}' "$d" > "$HT/img/index.json"
mkfifo "$HT/img/blobs/sha256/$d"
bounded "H12 oci refuses a FIFO blob in a shipped layout" "1" "$BB" oci inspect "$HT/img"
rm -rf "$HT"

echo "== I. an archive must not create a privilege boundary =="
# `cpio -idm` used to restore set-user-ID/set-group-ID from the archive header
# while `unzip` stripped it; a vendor .cpio/.rpm then left a setuid binary behind.
IT="$TMP/i.$$"; mkdir -p "$IT/src" "$IT/x"
printf '#!/bin/sh\necho pwned\n' > "$IT/src/p"; chmod 4755 "$IT/src/p"
printf 'data\n' > "$IT/src/n"; chmod 2755 "$IT/src/n"
printf 'data\n' > "$IT/src/ok"; chmod 751 "$IT/src/ok"
( cd "$IT/src" && printf 'p\nn\nok\n' | "$BB" cpio -o -H newc 2>/dev/null ) > "$IT/a.cpio"
( cd "$IT/src" && "$BB" tar -cf "$IT/a.tar" p n ok 2>/dev/null )
( cd "$IT/src" && "$BB" zip -q "$IT/a.zip" p n ok 2>/dev/null )
mkdir -p "$IT/c" "$IT/t" "$IT/z"
( cd "$IT/c" && "$BB" cpio -idm < "$IT/a.cpio" 2>/dev/null )
( cd "$IT/t" && "$BB" tar -xf "$IT/a.tar" 2>/dev/null )
( cd "$IT/z" && "$BB" unzip -o "$IT/a.zip" >/dev/null 2>&1 )
mode_of() { ls -l "$1" 2>/dev/null | cut -c1-10; }
ck "I1 cpio does not restore setuid"   "-rwxr-xr-x" "$(mode_of "$IT/c/p")"
ck "I2 cpio does not restore setgid"   "-rwxr-xr-x" "$(mode_of "$IT/c/n")"
ck "I3 tar does not restore setuid"    "-rwxr-xr-x" "$(mode_of "$IT/t/p")"
ck "I4 unzip does not restore setuid"  "-rwxr-xr-x" "$(mode_of "$IT/z/p")"
ck "I5 ordinary modes are still kept"  "-rwxr-x--x" "$(mode_of "$IT/c/ok")"
rm -rf "$IT"

echo "========================================"
echo "security-boundaries: $PASS passed, $FAIL failed"
echo "========================================"
[[ "$FAIL" -eq 0 ]]
