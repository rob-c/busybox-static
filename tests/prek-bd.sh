#!/bin/bash
# tests/prek-bd.sh - the two drop-in candidates for pi-managed-tools:
#   bd   - local JSONL issue tracker with the beads command surface
#   prek - pre-commit hook runner for language: system / script
#
# Both must be honest about their subset: what they refuse is asserted as
# loudly as what they do.
#
#   bash tests/prek-bd.sh dist/darwin-arm64/bin/busybox
set -u

BB="${1:?usage: prek-bd.sh /path/to/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
"$BB" --list | tr ' ' '\n' | grep -qx bd || { echo "bd not in this build" >&2; exit 2; }
"$BB" --list | tr ' ' '\n' | grep -qx prek || { echo "prek not in this build" >&2; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/prekbd.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-56s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }
sec() { printf '== %s\n' "$1"; }

# ------------------------------------------------------------------ bd
sec "bd: a local JSONL store with the beads surface"
"$BB" bd init >/dev/null
ck "store created"        yes "$([ -f .beads/issues.jsonl ] && echo yes || echo no)"
ck "config has a prefix"  yes "$(has "$(cat .beads/config)" 'prefix=')"
A="$("$BB" bd create "Cache invalidation is wrong" -t bug -p 1 -l cache)"
B="$("$BB" bd create "Document the cache" -t task -p 3)"
ck "ids are prefixed"     yes "$(printf '%s' "$A" | grep -qE '^bd-[0-9a-f]{6}$' && echo yes || echo no)"
ck "two distinct ids"     yes "$([ "$A" != "$B" ] && echo yes || echo no)"
ck "list shows both"      2 "$("$BB" bd list -J | python3 -c 'import json,sys; d=json.load(sys.stdin); print(len(d["issues"]))')"
ck "json is schema 1"     yes "$("$BB" bd list -J | grep -q '"schema":1' && echo yes || echo no)"
ck "bug type recorded"    bug "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["type"])')"
ck "priority recorded"    1 "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["priority"])')"
ck "label recorded"       cache "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["labels"][0])')"

sec "bd: dependencies gate readiness"
"$BB" bd dep add "$B" "$A" >/dev/null
ck "blocked lists B"      yes "$(has "$("$BB" bd blocked)" "$B")"
ck "ready excludes B"     no  "$(has "$("$BB" bd ready)" "$B")"
ck "cycle is refused"     2 "$("$BB" bd dep add "$A" "$B" >/dev/null 2>&1; echo $?)"
"$BB" bd close "$A" --reason "fixed" >/dev/null
ck "closing the blocker readies B" yes "$(has "$("$BB" bd ready)" "$B")"
ck "closed_at is set"     yes "$("$BB" bd show "$A" -J | grep -q '"closed_at"' && echo yes || echo no)"
ck "reason recorded"      fixed "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["close_reason"])')"
ck "dep rm works"         0 "$("$BB" bd dep rm "$B" "$A" >/dev/null; echo $?)"

sec "bd: update, stats, export, import, sync"
"$BB" bd update "$B" --title "Document the cache better" -s in_progress >/dev/null
ck "update changed status" in_progress "$("$BB" bd show "$B" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])')"
ck "stats counts closed"   yes "$("$BB" bd stats | grep -qE 'closed 1' && echo yes || echo no)"
"$BB" bd export -o out.jsonl
ck "export wrote a file"   yes "$([ -s out.jsonl ] && echo yes || echo no)"
ck "export is valid JSONL" yes "$(python3 -c 'import json,sys; [json.loads(l) for l in open("out.jsonl") if l.strip()]' && echo yes || echo no)"
ck "import refuses dupes"  0 "$("$BB" bd import out.jsonl | grep -q 'refused 2 duplicate' && echo 0 || echo 1)"
cp .beads/issues.jsonl before.jsonl
"$BB" bd sync >/dev/null
ck "sync is idempotent"    yes "$(cmp -s before.jsonl .beads/issues.jsonl && echo yes || echo no)"
ck "store sorted by id"    yes "$(python3 -c '
import json
ids=[json.loads(l)["id"] for l in open(".beads/issues.jsonl") if l.strip()]
print("yes" if ids==sorted(ids) else "no")')"
ck "bd --caps names its gaps" yes "$("$BB" bd --caps | grep -q 'dolt-sync-daemon' && echo yes || echo no)"
ck "bd --caps is valid json"  yes "$("$BB" bd --caps | python3 -c 'import json,sys; json.load(sys.stdin)' && echo yes || echo no)"

# ---------------------------------------------------------------- prek
sec "prek: a real git repo, system hooks only"
mkdir repo && cd repo
git init -q . && git config user.email t@example.com && git config user.name t
"$BB" prek sample-config > .pre-commit-config.yaml
ck "sample-config parses" 0 "$("$BB" prek validate-config >/dev/null 2>&1; echo $?)"
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: ok-hook
        entry: true
        language: system
        files: \.md$
      - id: fail-hook
        entry: false
        language: system
        files: \.md$
      - id: rust-hook
        entry: cargo clippy
        language: rust
        files: \.rs$
      - id: py-hook
        entry: python3 -c "import sys; sys.exit(0)"
        language: python
        files: \.py$
      - id: always
        entry: true
        language: system
        files: ^nothing-matches$
        always_run: true
EOF
printf 'hello\n' > a.md
printf 'x\n' > b.py
git add a.md
ck "validate exits 1 when it refuses a hook" 1 "$("$BB" prek validate-config >/dev/null 2>&1; echo $?)"
ck "a rust hook is refused"   yes "$("$BB" prek validate-config | grep -q 'REFUSED language rust' && echo yes || echo no)"
ck "a python hook is not refused" no "$("$BB" prek validate-config | grep -q 'REFUSED language python' && echo yes || echo no)"
out="$("$BB" prek run)"; rc=$?
ck "a failing hook fails the run" 1 "$rc"
ck "the passing hook is named"    yes "$(has "$out" 'ok-hook')"
ck "the refused hook says why"    yes "$(has "$out" 'needs a runtime this build does not host')"
ck "the python hook says it is unisolated" yes "$(has "$("$BB" prek run py-hook --files b.py 2>&1)" 'no isolated environment')"
ck "always_run runs with no files" yes "$(has "$out" 'always')"
"$BB" prek run ok-hook >/dev/null 2>&1
ck "a single hook run passes"     0 "$?"
ck "all-files mode runs"          1 "$("$BB" prek run --all-files >/dev/null 2>&1; echo $?)"
ck "files mode takes explicit files" 1 "$("$BB" prek run --files b.py >/dev/null 2>&1; echo $?)"

sec "prek: hook installation is scoped to its own file"
"$BB" prek install -t pre-commit >/dev/null
ck "hook exists"           yes "$([ -x .git/hooks/pre-commit ] && echo yes || echo no)"
ck "hook calls hook-impl"  yes "$(has "$(cat .git/hooks/pre-commit)" 'prek hook-impl --hook-type pre-commit')"
ck "hook names an abs path" yes "$(grep -q "exec '/" .git/hooks/pre-commit && echo yes || echo no)"
"$BB" prek uninstall -t pre-commit >/dev/null
ck "uninstall removes it"  no  "$([ -f .git/hooks/pre-commit ] && echo yes || echo no)"
printf '#!/bin/sh\necho mine\n' > .git/hooks/pre-commit
"$BB" prek uninstall -t pre-commit >/dev/null
ck "a foreign hook is left alone" yes "$([ -f .git/hooks/pre-commit ] && echo yes || echo no)"
rm -f .git/hooks/pre-commit

sec "prek: caps and cache housekeeping"
ck "caps lists refused languages" yes "$("$BB" prek --caps | grep -q 'language:python' && echo yes || echo no)"
ck "caps is valid json"           yes "$("$BB" prek --caps | python3 -c 'import json,sys; json.load(sys.stdin)' && echo yes || echo no)"
mkdir -p .prek && : > .prek/state
ck "clean removes the cache"      yes "$("$BB" prek clean >/dev/null; [ -d .prek ] && echo no || echo yes)"
ck "gc on a clean tree says so"   yes "$("$BB" prek gc | grep -qE 'nothing to (do|collect)' && echo yes || echo no)"

sec "provider advertisement"
ck "caps advertises bd"    yes "$("$BB" --caps --format json | python3 -c 'import json,sys; print("yes" if "bd" in json.load(sys.stdin)["features"] else "no")')"
ck "caps advertises prek"  yes "$("$BB" --caps --format json | python3 -c 'import json,sys; print("yes" if "prek" in json.load(sys.stdin)["features"] else "no")')"

printf '\nprek-bd: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
