#!/bin/bash
# tests/parity-bd.sh - the same operations against upstream `bd` and `busybox bd`
#
# The stores are different by design (upstream embeds Dolt, this one writes
# JSONL), so the comparison is behavioural: after the same sequence of commands,
# how many issues exist, what status do they have, what is ready, and what exit
# codes come back.  Ids are generated per store and are never compared.
#
#   bash tests/parity-bd.sh [path/to/busybox]
#
# SKIP when upstream bd is absent: "could not compare" is not parity.
set -u

BB="${1:-./build/darwin-arm64/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
UP="${UPSTREAM_DIR:-$HOME/.pi/agent/bin}/bd"
UPTO="timeout 25"
export BD_NON_INTERACTIVE=1
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
if [ ! -x "$UP" ]; then
	echo "parity-bd: SKIP - no upstream bd at $UP"
	echo "parity-bd: 0 compared, 0 agreed, 0 differed, 1 skipped"
	exit 0
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/paritybd.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'DIFFER %-50s upstream [%s] busybox [%s]\n' "$1" "$2" "$3"; fi; }

# run the same scripted sequence with a given binary, print a terse transcript:
# one line per observation, so two transcripts can be diffed field by field
sequence() { # $1 = binary, $2 = "up"|"bb", $3 = dir
	local bin="$1" tag="$2" dir="$3"
	mkdir -p "$dir" && cd "$dir" || exit 1
	git init -q . 2>/dev/null; git config user.email t@example.com 2>/dev/null; git config user.name t 2>/dev/null
	if [ "$tag" = up ]; then
		$UPTO "$bin" init </dev/null >/dev/null 2>&1 || {
			echo "upstream_blocked=1"
			cd - >/dev/null || exit 1
			return 0
		}
	else
		"$bin" bd init >/dev/null 2>&1
	fi
	# issue A and B, B depends on A
	local a b
	if [ "$tag" = up ]; then
		a="$($UPTO "$bin" create 'alpha issue' -t bug -p 1 2>/dev/null | grep -oE '[A-Za-z0-9._-]+-[a-z0-9]{3,}' | head -1)"
		b="$($UPTO "$bin" create 'beta issue' 2>/dev/null | grep -oE '[A-Za-z0-9._-]+-[a-z0-9]{3,}' | head -1)"
		"$bin" dep add "$b" "$a" >/dev/null 2>&1 || "$bin" link "$b" "$a" >/dev/null 2>&1
	else
		a="$("$bin" bd create 'alpha issue' -t bug -p 1 2>/dev/null | head -1)"
		b="$("$bin" bd create 'beta issue' 2>/dev/null | head -1)"
		"$bin" bd dep add "$b" "$a" >/dev/null 2>&1
	fi
	echo "issues=$([ -n "$a" ] && [ -n "$b" ] && echo 2 || echo 0)"
	# close A, then B should be ready
	if [ "$tag" = up ]; then
		"$bin" close "$a" >/dev/null 2>&1
	else
		"$bin" bd close "$a" >/dev/null 2>&1
	fi
	local ready_n closed_status
	if [ "$tag" = up ]; then
		ready_n="$("$bin" ready --json 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
print(len(d if isinstance(d,list) else d.get("issues",[])))' 2>/dev/null || echo '?')"
		closed_status="$("$bin" show "$a" --json 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
i=(d if isinstance(d,list) else d.get("issues",[]))[0]
print(i.get("status"))' 2>/dev/null || echo '?')"
	else
		ready_n="$("$bin" bd ready -J 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
print(len(d.get("issues",[])))' 2>/dev/null || echo '?')"
		closed_status="$("$bin" bd show "$a" -J 2>/dev/null | python3 -c 'import json,sys
print(json.load(sys.stdin).get("status"))' 2>/dev/null || echo '?')"
	fi
	echo "ready_after_close=$ready_n"
	echo "closed_status=$closed_status"
	# reopen the closed issue: it must come back as open in both
	if [ "$tag" = up ]; then
		"$bin" reopen "$a" >/dev/null 2>&1
		echo "reopened_status=$("$bin" show "$a" --json 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
i=(d if isinstance(d,list) else d.get("issues",[]))[0]
print(i.get("status"))' 2>/dev/null || echo '?')"
		echo "closed_list=$("$bin" list --status closed --json 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
print(len(d if isinstance(d,list) else d.get("issues",[])))' 2>/dev/null || echo '?')"
	else
		"$bin" bd reopen "$a" >/dev/null 2>&1
		echo "reopened_status=$("$bin" bd show "$a" -J 2>/dev/null | python3 -c 'import json,sys
print(json.load(sys.stdin).get("status"))' 2>/dev/null || echo '?')"
		echo "closed_list=$("$bin" bd list -s closed -J 2>/dev/null | python3 -c 'import json,sys
print(len(json.load(sys.stdin).get("issues",[])))' 2>/dev/null || echo '?')"
	fi

	# a bad id must be an error in both
	if [ "$tag" = up ]; then
		"$bin" show nosuchid >/dev/null 2>&1; echo "bad_id_rc=$?"
	else
		"$bin" bd show nosuchid >/dev/null 2>&1; echo "bad_id_rc=$?"
	fi
	cd - >/dev/null || exit 1
}

sequence "$UP" up "$T/up"  > "$T/up.txt"  2>/dev/null
sequence "$BB" bb "$T/bb"  > "$T/bb.txt"  2>/dev/null

field() { sed -n "s/^$2=//p" "$1"; }

if [ -z "$(field "$T/up.txt" issues)" ]; then
	echo "parity-bd: SKIP - upstream bd did not start here (bd init is interactive;"
	echo "parity-bd:        set BD_NON_INTERACTIVE=1 or feed it answers on stdin)"
	echo "parity-bd: 0 compared, 0 agreed, 0 differed, 1 skipped"
	exit 0
fi
for f in issues ready_after_close closed_status reopened_status closed_list bad_id_rc; do
	ck "$f" "$(field "$T/up.txt" "$f")" "$(field "$T/bb.txt" "$f")"
done

# ---- interop: an export from one store must import into the other ----------
# upstream writes `issue_type`/`owner`/`_type`; this build reads both spellings
# and can emit beads' spelling with --compat beads.
mkdir -p "$T/iop-up" && cd "$T/iop-up" || exit 1
git init -q . 2>/dev/null; git config user.email t@example.com 2>/dev/null
$UPTO "$UP" init </dev/null >/dev/null 2>&1
$UPTO "$UP" create "interop one" -t bug -p 1 >/dev/null 2>&1
$UPTO "$UP" create "interop two" >/dev/null 2>&1
$UPTO "$UP" export > "$T/up.jsonl" 2>/dev/null
up_lines=$(grep -c . "$T/up.jsonl" 2>/dev/null || echo 0)
cd - >/dev/null || exit 1

mkdir -p "$T/iop-bb" && cd "$T/iop-bb" || exit 1
git init -q . 2>/dev/null; git config user.email t@example.com 2>/dev/null
"$BB" bd init >/dev/null 2>&1
"$BB" bd import "$T/up.jsonl" > "$T/import.out" 2>&1
our_imported=$(grep -oE 'imported [0-9]+' "$T/import.out" | awk '{print $2}')
ck "upstream export imports into busybox bd" "$up_lines" "${our_imported:-0}"
ck "and keeps the issue type" bug \
	"$("$BB" bd list -J | python3 -c 'import json,sys
d=json.load(sys.stdin)
i=[x for x in d["issues"] if x["title"]=="interop one"]
print(i[0]["type"] if i else "missing")' 2>/dev/null || echo '?')"

"$BB" bd export --compat beads > "$T/bb.jsonl" 2>/dev/null
ck "compat export uses beads field names" yes \
	"$(grep -q '"issue_type"' "$T/bb.jsonl" && grep -q '"_type":"issue"' "$T/bb.jsonl" && echo yes || echo no)"
cd - >/dev/null || exit 1

mkdir -p "$T/iop-up2" && cd "$T/iop-up2" || exit 1
git init -q . 2>/dev/null; git config user.email t@example.com 2>/dev/null
$UPTO "$UP" init </dev/null >/dev/null 2>&1
$UPTO "$UP" import "$T/bb.jsonl" >/dev/null 2>&1
ck "busybox export imports into upstream bd" "$up_lines" \
	"$($UPTO "$UP" list --json 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
print(len(d if isinstance(d,list) else d.get("issues",[])))' 2>/dev/null || echo '?')"
cd - >/dev/null || exit 1

printf '\nparity-bd: %d agreed, %d differed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
