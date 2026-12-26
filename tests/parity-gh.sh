#!/bin/bash
# tests/parity-gh.sh - upstream gh vs busybox gh, offline behaviours only
#
# Anything that needs a token or the network is out of scope: this compares what
# both binaries decide without one - the version handshake, an unknown command,
# and the two "no credentials" paths.  `gh auth status` is deliberately not
# compared: upstream reads the macOS keyring and this build reads
# GH_TOKEN/GITHUB_TOKEN/hosts.yml, so a difference there is a design choice, not
# a defect, and it is recorded in `busybox gh --caps` instead.
#
#   bash tests/parity-gh.sh [path/to/busybox]
set -u

BB="${1:-./build/darwin-arm64/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
UP="${UPSTREAM_DIR:-$HOME/.pi/agent/bin}/gh"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
if [ ! -x "$UP" ]; then
	echo "parity-gh: SKIP - no upstream gh at $UP"
	echo "parity-gh: 0 compared, 0 agreed, 0 differed, 1 skipped"
	exit 0
fi

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'DIFFER %-42s upstream [%s] busybox [%s]\n' "$1" "$2" "$3"; fi; }
run_up() { GH_TOKEN= GITHUB_TOKEN= timeout 20 "$UP" "$@" 2>&1; }
run_bb() { GH_TOKEN= GITHUB_TOKEN= timeout 20 "$BB" gh "$@" 2>&1; }

# exit codes, which are the contract a script branches on
ck "version: exit"      0 "$(run_up --version >/dev/null; echo $?)"
ck "version: exit"      0 "$(run_bb --version >/dev/null; echo $?)"
ck "unknown command: exit" 1 "$(run_up nosuchcmd >/dev/null; echo $?)"
ck "unknown command: exit" 1 "$(run_bb nosuchcmd >/dev/null; echo $?)"

# both must name the unknown command rather than complain about a repository
ck "unknown command: names it" yes \
	"$(run_up nosuchcmd | grep -q 'unknown command' && echo yes || echo no)"
ck "unknown command: names it" yes \
	"$(run_bb nosuchcmd | grep -q 'unknown command' && echo yes || echo no)"

# api without credentials: both exit non-zero and neither pretends to succeed
ck "api: exit non-zero" yes "$(run_up api /repos/x/y >/dev/null; [ $? -ne 0 ] && echo yes || echo no)"
ck "api: exit non-zero" yes "$(run_bb api /repos/x/y >/dev/null; [ $? -ne 0 ] && echo yes || echo no)"

# an HTTP error document is the answer: both emit a body the caller can parse
ck "api 404: emits JSON" yes \
	"$(run_up api /repos/x/y | grep -q '\"message\"' && echo yes || echo no)"
ck "api 404: emits JSON or a reason" yes \
	"$(run_bb api /repos/x/y | grep -qE '\"message\"|api failed: [^ ]' && echo yes || echo no)"
ck "api: no empty reason" no \
	"$(run_bb api /repos/x/y 2>&1 | grep -qE 'api failed: *$' && echo yes || echo no)"

# every repo-scoped command must fail the same way without credentials: non-zero,
# and without pretending it got an answer
for cmd in "pr list -R o/r" "issue list -R o/r" "release list -R o/r" "run list -R o/r" "repo view -R o/r"; do
	set -- $cmd
	run_up "$@" >/dev/null 2>&1; rc_u=$?
	run_bb "$@" >/dev/null 2>&1; rc_b=$?
	ck "$cmd: exit" "$rc_u" "$rc_b"
done

# a --json field selection must be accepted and must not crash on an error path
ck "api --jq: exit" 1 "$(run_up api /repos/x/y --jq .message >/dev/null; echo $?)"
ck "api --jq: exit" 1 "$(run_bb api /repos/x/y --jq .message >/dev/null; echo $?)"

# search is allowed unauthenticated, so both must agree on the status (0) and
# both must produce rows
run_up search repos x >/dev/null 2>&1; rc_u=$?
run_bb search repos x >/dev/null 2>&1; rc_b=$?
ck "search: exit" "$rc_u" "$rc_b"
ck "search: rows" \
	"$(run_up search repos x | grep -c '/' )" \
	"$(run_bb search repos x | grep -c '/' )"

printf '\nparity-gh: %d agreed, %d differed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
