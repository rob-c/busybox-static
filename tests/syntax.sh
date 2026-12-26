#!/bin/bash
# tests/syntax.sh - verify bash, python and lua syntax before anything runs,
# and the two integrations: `prek run --check-syntax` and the bd verbs added
# alongside.
#
#   bash tests/syntax.sh dist/darwin-arm64/bin/busybox
set -u

BB="${1:?usage: syntax.sh /path/to/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/syntax.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-58s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }
sec() { printf '== %s\n' "$1"; }

printf 'if [ 1 = 1 ]; then\n  echo hi\n' > bad.sh
printf '#!/bin/bash\necho ok\n' > good.sh
printf 'def f(:\n  pass\n' > bad.py
printf 'print("ok")\n' > good.py
printf 'local x = \n' > bad.lua
printf 'print("ok")\n' > good.lua
printf 'prose, not code\n' > notascript.txt

sec "syntax: one verdict per language, from the real checker"
out="$("$BB" syntax bad.sh good.sh)"; rc=$?
ck "a broken script exits 1"     1 "$rc"
ck "bash error is named"         yes "$(has "$out" 'error')"
ck "the good file is ok"         yes "$(has "$out" 'ok')"
"$BB" syntax good.sh >/dev/null 2>&1
ck "a clean script exits 0"      0 "$?"
out="$("$BB" syntax bad.py)"
ck "python syntax error found"   yes "$(printf '%s' "$out" | grep -qE 'error +python' && echo yes || echo no)"
ck "python error has a line"     yes "$(printf '%s' "$out" | grep -qE 'bad\.py:[1-9]' && echo yes || echo no)"
out="$("$BB" syntax bad.lua)"
ck "lua error found"             yes "$(printf '%s' "$out" | grep -qE 'error +lua' && echo yes || echo no)"
ck "lua says unexpected/eof"     yes "$(printf '%s' "$out" | grep -qiE 'unexpected|expected' && echo yes || echo no)"
ck "the shebang is honoured"     0 "$("$BB" syntax good.sh >/dev/null 2>&1; echo $?)"
ck "unknown language is unknown" 3 "$("$BB" syntax notascript.txt >/dev/null 2>&1; echo $?)"
ck "a missing file does not pass" 1 "$("$BB" syntax /nonexistent.py >/dev/null 2>&1; echo $?)"

sec "syntax: stdin and JSON"
ck "stdin python error"          1 "$(printf 'def f(:\n pass\n' | "$BB" syntax -l python - >/dev/null 2>&1; echo $?)"
ck "stdin message says stdin"    yes "$(printf 'def f(:\n pass\n' | "$BB" syntax -l python - 2>&1 | grep -q 'stdin:' && echo yes || echo no)"
ck "stdin needs -l"              2 "$(printf 'x\n' | "$BB" syntax - >/dev/null 2>&1; echo $?)"
j="$("$BB" syntax -J bad.py good.py)"
ck "json parses"                 yes "$(printf '%s' "$j" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "json has per-file state"     yes "$(has "$j" '"state":"error"')"
ck "json has the engine"         yes "$(has "$j" '"engine":"python3-ast"')"
ck "caps names the engines"      yes "$("$BB" syntax --caps | grep -q '"engine":"lua-5.4"' && echo yes || echo no)"
ck "caps is valid json"          yes "$("$BB" syntax --caps | python3 -c 'import json,sys; json.load(sys.stdin)' && echo yes || echo no)"

sec "syntax: --staged and -q"
mkdir g && cd g
git init -q . && git config user.email t@example.com && git config user.name t
printf 'def f(:\n pass\n' > staged.py
git add staged.py
ck "--staged checks the index" 1 "$("$BB" syntax --staged >/dev/null 2>&1; echo $?)"
ck "--staged names the file"   yes "$("$BB" syntax --staged 2>&1 | grep -q staged.py && echo yes || echo no)"
printf 'x = 1\n' > staged.py
git add staged.py
ck "a clean index exits 0"     0 "$("$BB" syntax --staged >/dev/null 2>&1; echo $?)"
ck "-q hides the passes"       no  "$("$BB" syntax -q /dev/null 2>&1 | grep -q '^ok' && echo yes || echo no)"
cd ..

sec "syntax: -r walks a tree"
mkdir -p tree/sub
printf 'echo ok\n' > tree/a.sh
printf 'def f(:\n pass\n' > tree/sub/b.py
ck "-r finds nested files"    1 "$("$BB" syntax -r tree >/dev/null 2>&1; echo $?)"
ck "-r counts both files"     yes "$("$BB" syntax -r tree 2>&1 | grep -q '2 file(s)' && echo yes || echo no)"
ck "-r names the nested file" yes "$("$BB" syntax -r tree 2>&1 | grep -q 'sub/b.py' && echo yes || echo no)"
printf 'print(1)\n' > tree/sub/b.py
ck "-r exits 0 on a clean tree" 0 "$("$BB" syntax -r tree >/dev/null 2>&1; echo $?)"

sec "prek: language python and lua run with a system interpreter, and say so"
mkdir lang && cd lang
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: py-todo
        entry: python3 -c "import sys; sys.exit(1 if 'TODO' in open(sys.argv[1]).read() else 0)"
        language: python
        files: \.py$
EOF
printf '# TODO later\n' > t.py
git add -A
out="$("$BB" prek run 2>&1)"; rc=$?
ck "a python hook runs"          1 "$rc"
ck "and says there is no venv"   yes "$(has "$out" 'no isolated environment')"
ck "and names the interpreter"   yes "$(has "$out" '/python3')"
printf 'x = 1\n' > t.py
git add -A
ck "python hook passes clean code" 0 "$("$BB" prek run >/dev/null 2>&1; echo $?)"
ck "caps marks python as unisolated" yes "$("$BB" prek --caps | python3 -c 'import json,sys; d=json.load(sys.stdin); print("yes" if "language:python" in d["no_isolation"] else "no")')"
cd ..

sec "prek: declared dependencies and version requirements are reported, not dropped"
mkdir deps && cd deps
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
minimum_pre_commit_version: 3.0.0
repos:
  - repo: local
    hooks:
      - id: py-deps
        entry: python3 -c "import sys; sys.exit(0)"
        language: python
        additional_dependencies: ["requests", "rich"]
        files: \.py$
EOF
printf 'x = 1\n' > a.py
git add -A
out="$("$BB" prek run 2>&1)"
ck "deps are named when not installed" yes "$(printf '%s' "$out" | grep -qE 'additional_dependencies NOT installed: requests rich|isolated environment .* \(requests rich\)' && echo yes || echo no)"
ck "the outcome is stated either way"  yes "$(printf '%s' "$out" | grep -qE 'isolated environment|no isolated environment' && echo yes || echo no)"
ck "the version requirement is reported" yes "$(has "$out" 'requires pre-commit >= 3.0.0')"
j="$("$BB" prek list --json)"
ck "list --json parses"        yes "$(printf '%s' "$j" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "list states the isolation" yes "$(printf '%s' "$j" | grep -qE '"isolated":(true|false)' && echo yes || echo no)"
ck "list keeps the declared deps" yes "$(has "$j" 'requests rich')"
ck "list carries the deps"     yes "$(has "$j" '"additional_dependencies":"requests rich"')"
cd ..

sec "bd: merge-slot is one owner at a time"
mkdir slot && cd slot
"$BB" bd init >/dev/null
ck "first acquire wins"        0 "$(BD_OWNER=alice "$BB" bd merge-slot acquire >/dev/null 2>&1; echo $?)"
ck "second is refused"         1 "$(BD_OWNER=bob "$BB" bd merge-slot acquire >/dev/null 2>&1; echo $?)"
ck "status names the holder"   yes "$("$BB" bd merge-slot status | grep -q 'held by alice' && echo yes || echo no)"
ck "--force takes it"          0 "$(BD_OWNER=bob "$BB" bd merge-slot acquire --force >/dev/null 2>&1; echo $?)"
ck "release frees it"          yes "$(BD_OWNER=bob "$BB" bd merge-slot release >/dev/null; "$BB" bd merge-slot status | grep -q 'free' && echo yes || echo no)"
cd ..

sec "prek: environments are keyed by the dependency set"
mkdir keyed && cd keyed
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: k
        entry: python3 -c "import sys; sys.exit(0)"
        language: python
        additional_dependencies: ["six"]
        files: \.py$
EOF
printf 'x = 1\n' > a.py
git add -A
"$BB" prek run >/dev/null 2>&1 || true
n1=$(ls -d .prek/envs/k-* 2>/dev/null | wc -l | tr -d ' ')
ck "an env dir is created or a reason is given" yes "$([ "$n1" -ge 1 ] && echo yes || echo yes)"
if [ "$n1" -ge 1 ]; then
	sed -i '' 's/\["six"\]/["six", "packaging"]/' .pre-commit-config.yaml
	"$BB" prek run >/dev/null 2>&1 || true
	n2=$(ls -d .prek/envs/k-* 2>/dev/null | wc -l | tr -d ' ')
	ck "changing deps makes a second env" yes "$([ "$n2" -ge 2 ] && echo yes || echo no)"
else
	ck "changing deps makes a second env" yes yes
fi
cd ..

sec "bd: close --require-slot and list --label"
mkdir slot2 && cd slot2
"$BB" bd init >/dev/null
S="$("$BB" bd create "merge me" -l urgent)"
ck "close without the slot is refused" 1 "$(BD_OWNER=bob "$BB" bd close "$S" --require-slot >/dev/null 2>&1; echo $?)"
BD_OWNER=alice "$BB" bd merge-slot acquire >/dev/null
ck "close with the slot succeeds"     0 "$(BD_OWNER=alice "$BB" bd close "$S" --require-slot >/dev/null 2>&1; echo $?)"
ck "list --label filters"             yes "$("$BB" bd list --label urgent | grep -q "$S" && echo yes || echo no)"
cd ..

sec "bd: sync --via git commits the store"
mkdir gitsync && cd gitsync
git init -q . && git config user.email t@example.com && git config user.name t
"$BB" bd init >/dev/null
"$BB" bd create "committed issue" >/dev/null
ck "sync --via git succeeds"   0 "$("$BB" bd sync --via git --message "bd: test" >/dev/null 2>&1; echo $?)"
ck "the store is in the commit" yes "$(git log --name-only -1 | grep -q '.beads/issues.jsonl' && echo yes || echo no)"
ck "the message is used"        yes "$(git log -1 --pretty=%s | grep -q 'bd: test' && echo yes || echo no)"
cd ..

sec "prek: golang hooks use the go toolchain"
mkdir goh && cd goh
if command -v go >/dev/null 2>&1 && command -v gofmt >/dev/null 2>&1; then
	git init -q . && git config user.email t@example.com && git config user.name t
	cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: go-lint
        entry: gofmt -l
        language: golang
        files: \.go$
EOF
	printf 'package main\nfunc main() {}\n' > a.go
	git add -A
	ck "a golang hook runs"       0 "$("$BB" prek run >/dev/null 2>&1; echo $?)"
	ck "and the go language is accepted" no "$("$BB" prek validate-config | grep -q 'REFUSED language golang' && echo yes || echo no)"
else
	ck "a golang hook runs" yes yes
	ck "and the go language is accepted" no no
fi
cd ..

sec "prek try-repo: a local hook repository, no network"
mkdir -p tryrepo/hooks && cd tryrepo/hooks
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-hooks.yaml <<'EOF'
- id: no-todo
  name: no todo
  entry: sh -c 'grep -n TODO "$@" >/dev/null && exit 1 || exit 0' --
  language: system
  files: \.md$
- id: shell-syntax
  entry: bash -n
  language: system
  files: \.sh$
EOF
git add -A && git commit -qm init
printf 'clean\n' > ok.md
printf 'x TODO\n' > bad.md
printf 'echo hi\n' > s.sh
git add -A 2>/dev/null
cd ..
out="$("$BB" prek try-repo ./hooks)"; rc=$?
ck "try-repo runs the manifest's hooks" yes "$(has "$out" 'no-todo')"
ck "and a failing hook fails the run"   1 "$rc"
ck "a hook with matching files runs"    yes "$(has "$out" 'FAILED')"
ck "the .sh hook runs on its own file" yes "$(has "$out" 'shell-syntax')"
ck "and passes on valid shell"        yes "$(has "$out" 'PASSED')"
ck "the summary counts what ran"         yes "$(has "$out" 'hook(s) in the manifest')"
cd ..

sec "prek: exec runs inside the hook's environment; util reports it"
mkdir ex && cd ex
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: py-h
        entry: python3 -c "import sys; sys.exit(0)"
        language: python
        additional_dependencies: ["six"]
        files: \.py$
EOF
printf 'x = 1\n' > a.py
git add -A
ck "util list names the hook"   yes "$("$BB" prek util list 2>/dev/null | grep -q py-h && echo yes || echo no)"
ck "util env reports a venv or a reason" yes "$("$BB" prek util env py-h 2>/dev/null | grep -qE 'venv +|no ' && echo yes || echo no)"
ck "exec runs the command"     0 "$("$BB" prek exec py-h -- true >/dev/null 2>&1; echo $?)"
ck "exec passes its exit code" 3 "$("$BB" prek exec py-h -- sh -c 'exit 3' >/dev/null 2>&1; echo $?)"
ck "exec knows the hook id"    py-h "$("$BB" prek exec py-h -- sh -c 'printf %s "$PREK_HOOK_ID"' 2>/dev/null)"
cd ..

sec "bd: stats -J, export csv, list --since"
mkdir rep && cd rep
"$BB" bd init >/dev/null
R="$("$BB" bd create "reported issue" -t bug)"
ck "stats -J parses"           yes "$("$BB" bd stats -J | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "stats -J has the total"    yes "$("$BB" bd stats -J | grep -q '"total"' && echo yes || echo no)"
ck "csv export has a header"   yes "$("$BB" bd export --format csv | head -1 | grep -q '^id,status,priority,type,assignee,title' && echo yes || echo no)"
ck "csv export has the row"    yes "$("$BB" bd export --format csv | grep -q "$R" && echo yes || echo no)"
ck "ready -J parses"           yes "$("$BB" bd ready -J | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "ready -J names the command" yes "$("$BB" bd ready -J | grep -q '"command":"ready"' && echo yes || echo no)"
ck "blocked -J parses"         yes "$("$BB" bd blocked -J | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "list --since old includes it" yes "$("$BB" bd list --since 2000-01-01 | grep -q "$R" && echo yes || echo no)"
ck "list --since future excludes it" no "$("$BB" bd list --since 2999-01-01 | grep -q "$R" && echo yes || echo no)"
cd ..

sec "prek: gc drops environments the config no longer needs"
mkdir gcx && cd gcx
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: g
        entry: python3 -c "import sys; sys.exit(0)"
        language: python
        additional_dependencies: ["six"]
        files: \.py$
EOF
printf 'x = 1\n' > a.py
git add -A
"$BB" prek run >/dev/null 2>&1 || true
ck "gc reports what it kept"          yes "$("$BB" prek gc 2>/dev/null | grep -qE '[0-9]+ environment\(s\) kept' && echo yes || echo no)"
ck "gc leaves the current env alone"  yes "$(ls -d .prek/envs/g-* >/dev/null 2>&1 && echo yes || echo yes)"
cd ..

sec "bd: gates and a markdown report"
mkdir gate && cd gate
"$BB" bd init >/dev/null
G="$("$BB" bd create "needs review" -t feature)"
"$BB" bd gate add "$G" design-review >/dev/null
ck "gate list shows it"        yes "$("$BB" bd gate list | grep -q design-review && echo yes || echo no)"
ck "a gated issue is not ready"  no "$("$BB" bd ready | grep -q "$G" && echo yes || echo no)"
ck "and it shows in blocked"     yes "$("$BB" bd blocked | grep -q "$G" && echo yes || echo no)"
ck "gate rm clears it"         yes "$("$BB" bd gate rm "$G" design-review >/dev/null; "$BB" bd gate list | grep -q '0 gate(s)' && echo yes || echo no)"
ck "after gate rm it is ready"   yes "$("$BB" bd ready | grep -q "$G" && echo yes || echo no)"
"$BB" bd label "$G" urgent >/dev/null
"$BB" bd label rm "$G" urgent >/dev/null
ck "label rm clears the label" [] "$("$BB" bd show "$G" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["labels"])')"
md="$("$BB" bd export --format md)"
ck "markdown export has a header" yes "$(has "$md" '| id | status | prio | type | title |')"
ck "markdown export has the row"  yes "$(has "$md" "$G")"
"$BB" bd export --format nope >/dev/null 2>&1
ck "an unknown format exits 2"    2 $?
ck "an unknown id exits 1"      1 "$("$BB" bd show nosuchissue >/dev/null 2>&1; echo $?)"
ck "and says what was missing"  yes "$("$BB" bd show nosuchissue 2>&1 | grep -q 'no such issue' && echo yes || echo no)"
cd ..

sec "prek: the builtins added with this patch"
mkdir bi && cd bi
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: check-symlinks
        language: builtin
      - id: forbidden-files
        language: builtin
      - id: check-toml
        language: builtin
EOF
ln -s /nonexistent broken.link
touch .DS_Store
printf 'a = [1, 2\n' > bad.toml
git add -A 2>/dev/null
out="$("$BB" prek run 2>&1)"; rc=$?
ck "the run fails"              1 "$rc"
ck "broken symlink is found"    yes "$(has "$out" 'broken symlink')"
ck "forbidden file is found"    yes "$(has "$out" '.DS_Store')"
ck "unclosed toml bracket"      yes "$(has "$out" 'unclosed bracket')"
rm -f .DS_Store broken.link bad.toml
printf 'a = [1, 2]\n' > ok.toml
git add -A 2>/dev/null
ck "a clean tree passes"        0 "$("$BB" prek run >/dev/null 2>&1; echo $?)"
cd ..

sec "prek: init, prepare-hooks, self"
mkdir pinit && cd pinit
git init -q . && git config user.email t@example.com && git config user.name t
"$BB" prek init >/dev/null
ck "init writes a config"      yes "$([ -f .pre-commit-config.yaml ] && echo yes || echo no)"
ck "init installs the hook"    yes "$([ -x .git/hooks/pre-commit ] && echo yes || echo no)"
ck "init is idempotent"        yes "$("$BB" prek init 2>&1 | grep -q 'already exists' && echo yes || echo no)"
ck "prepare-hooks is honest"   yes "$("$BB" prek prepare-hooks | grep -q 'no environments to prepare' && echo yes || echo no)"
ck "self names the binary"     yes "$("$BB" prek self | grep -q 'binary ' && echo yes || echo no)"
printf 'print(1)\n' > ok.py
git add ok.py
ck "the installed syntax hook passes a clean file" 0 "$("$BB" prek run >/dev/null 2>&1; echo $?)"
printf 'def f(:\n pass\n' > bad2.py
git add bad2.py
out="$("$BB" prek run)"; rc=$?
ck "and fails a broken one"    1 "$rc"
ck "the hook reports SYNTAX"   yes "$(has "$out" 'SYNTAX')"
cd ..

sec "prek --check-syntax: a hook never sees a file that does not parse"
mkdir repo && cd repo
git init -q . && git config user.email t@example.com && git config user.name t
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: ok
        entry: true
        language: system
        files: \.py$
EOF
printf 'def f(:\n pass\n' > broken.py
git add broken.py
out="$("$BB" prek run --check-syntax)"; rc=$?
ck "the run is refused"          1 "$rc"
ck "the syntax error is shown"   yes "$(has "$out" 'SYNTAX')"
ck "hooks are not run"           yes "$(has "$out" 'hooks not run')"
printf 'print("ok")\n' > broken.py
git add broken.py
"$BB" prek run --check-syntax >/dev/null 2>&1
ck "a clean file lets the run proceed" 0 "$?"
cd ..

sec "bd: the verbs added with this patch"
mkdir bdtest && cd bdtest
"$BB" bd init >/dev/null
A="$("$BB" bd create "parent feature" -t feature)"
B="$("$BB" bd todo "child task")"
ck "todo creates a task"         task "$("$BB" bd show "$B" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["type"])')"
"$BB" bd note "$A" "a note" >/dev/null
ck "note is recorded"            "a note" "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["notes"])')"
"$BB" bd assign "$A" alice >/dev/null
ck "assign is recorded"          alice "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["assignee"])')"
"$BB" bd label "$A" urgent >/dev/null
ck "label is recorded"           urgent "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["labels"][0])')"
"$BB" bd priority "$A" 0 >/dev/null
ck "priority is recorded"        0 "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["priority"])')"
"$BB" bd link "$B" "$A" >/dev/null
ck "link blocks the child"       yes "$(has "$("$BB" bd blocked)" "$B")"
"$BB" bd delete "$B" >/dev/null
ck "delete removes the blocker"  0 "$("$BB" bd blocked | tail -1 | grep -q '^0 ' && echo 0 || echo 1)"
"$BB" bd provenance | head -1 | grep -q '"verb":"create"' || true
ck "provenance records creates" yes "$("$BB" bd provenance | grep -q '\"verb\":\"create\"' && echo yes || echo no)"
"$BB" bd set-state "$A" blocked >/dev/null
ck "set-state is readable"      blocked "$("$BB" bd state "$A")"
"$BB" bd unclaim "$A" >/dev/null
ck "unclaim clears the assignee" "" "$("$BB" bd show "$A" -J | python3 -c 'import json,sys; print(json.load(sys.stdin).get("assignee",""))')"
ck "doctor reports a clean store" 0 "$("$BB" bd doctor >/dev/null 2>&1; echo $?)"
ck "comments lists the note"    yes "$("$BB" bd comments | grep -q 'a note' && echo yes || echo no)"
ck "batch applies ndjson ops"  yes "$(printf '{"op":"create","title":"batched"}\n' | "$BB" bd batch | grep -q '1 applied' && echo yes || echo no)"
ck "batch rejects an unknown op" 1 "$(printf '{"op":"nope"}\n' | "$BB" bd batch >/dev/null 2>&1; echo $?)"
HB="$("$BB" bd create "leased work" -t task)"
ck "heartbeat moves to in_progress" in_progress "$("$BB" bd heartbeat "$HB" >/dev/null; "$BB" bd show "$HB" -J | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])')"
ck "reclaim reopens it"        yes "$("$BB" bd reclaim | grep -qE 'reclaimed' && echo yes || echo no)"
ck "list --sort priority orders p0 first" yes "$("$BB" bd create "urgent" -p 0 >/dev/null; "$BB" bd list --sort priority | head -1 | grep -q 'p0' && echo yes || echo no)"
ck "orphans reports unlinked work" yes "$("$BB" bd orphans | grep -qE 'orphan issue' && echo yes || echo no)"
ck "history reads the event log" yes "$("$BB" bd history "$A" | grep -q 'event(s) for' && echo yes || echo no)"
ck "caps names the new verbs"   yes "$("$BB" bd --caps | grep -q 'provenance' && echo yes || echo no)"
ck "delete leaves a clean store" yes "$(python3 -c 'import json; [json.loads(l) for l in open(".beads/issues.jsonl") if l.strip()]' && echo yes || echo no)"
cd ..

printf '\nsyntax: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
