#!/bin/bash
# tests/managed-dropins.sh - Comprehensive test suite for native BusyBox
# drop-in replacements for pi-managed-tools:
#   1. bd          (local JSONL issue tracker with beads surface)
#   2. prek        (pre-commit hook runner + native built-in hooks + pygrep/fail)
#   3. shellcheck  (static shell-script linter via tree-sitter-bash + lexical)
#   4. gh          (GitHub REST CLI via embedded Mbed TLS + libjq)
#
# Usage:
#   bash tests/managed-dropins.sh dist/darwin-arm64/bin/busybox
#   bash tests/managed-dropins.sh build/linux-arm64/busybox
set -u

BB="${1:?usage: managed-dropins.sh /path/to/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/managed-dropins.XXXXXX")" || exit 1
MOCK_PID=""
cleanup() {
    [ -n "$MOCK_PID" ] && kill "$MOCK_PID" 2>/dev/null || true
    rm -rf "$T"
}
trap cleanup EXIT

PASS=0
FAIL=0
ck() {
    if [ "$2" = "$3" ]; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL %-58s want [%s] got [%s]\n' "$1" "$2" "$3"
    fi
}
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }
sec() { printf '\n== %s ==\n' "$1"; }

# ====================================================================
sec "0. --caps feature advertisement & semver --version"
# ====================================================================
CAPS="$("$BB" --caps --format json)"
for feat in bd prek shellcheck gh; do
    ck "caps advertises $feat" yes "$(has "$CAPS" "\"$feat\"")"
done
ck "bd --version semver"         yes "$( "$BB" bd --version | grep -qE '[0-9]+\.[0-9]+\.[0-9]+' && echo yes || echo no )"
ck "prek --version semver"       yes "$( "$BB" prek --version | grep -qE '[0-9]+\.[0-9]+\.[0-9]+' && echo yes || echo no )"
ck "shellcheck --version semver" yes "$( "$BB" shellcheck --version | grep -qE '[0-9]+\.[0-9]+\.[0-9]+' && echo yes || echo no )"
ck "gh --version semver"         yes "$( "$BB" gh --version | grep -qE '[0-9]+\.[0-9]+\.[0-9]+' && echo yes || echo no )"
ck "shellcheck --caps json"      yes "$(has "$("$BB" shellcheck --caps)" '"applet":"shellcheck"')"
ck "gh --caps json"              yes "$(has "$("$BB" gh --caps)" '"applet":"gh"')"

# ====================================================================
sec "1. bd: enhanced issue tracker workflow"
# ====================================================================
mkdir -p "$T/bdwork" && cd "$T/bdwork"
"$BB" bd init >/dev/null
ID1="$("$BB" bd q "Implement TLS 1.3 ALPN" -t feature -p 1 -l net -l tls)"
ID2="$("$BB" bd create "Write TLS regression tests" -t task -p 2 -a alice -d "Cover ALPN + mTLS")"
ID3="$("$BB" bd create "Fix DNS leak in proxy" -t bug -p 0 -l net)"
ck "bd q returns id"             yes "$(printf '%s' "$ID1" | grep -qE '^bd-[0-9a-f]{6}$' && echo yes || echo no)"
"$BB" bd dep add "$ID2" "$ID1" >/dev/null
ck "bd blocked contains ID2"     yes "$(has "$("$BB" bd blocked)" "$ID2")"
ck "bd ready excludes ID2"       no  "$(has "$("$BB" bd ready)" "$ID2")"
ck "bd graph shows edge"         yes "$(has "$("$BB" bd graph)" "$ID2")"
"$BB" bd comment "$ID1" "Started handshake refactor" >/dev/null
ck "bd comment recorded"         yes "$(has "$("$BB" bd show "$ID1")" "Started handshake refactor")"
ck "bd search finds ALPN"        yes "$(has "$("$BB" bd search ALPN)" "$ID1")"
ck "bd search --json valid"      yes "$(has "$("$BB" bd search tls --json)" '"command":"search"')"
ck "bd query finds bug"          yes "$(has "$("$BB" bd query "DNS leak")" "$ID3")"
"$BB" bd close "$ID1" --reason "merged" >/dev/null
ck "closing ID1 readies ID2"     yes "$(has "$("$BB" bd ready)" "$ID2")"
"$BB" bd reopen "$ID1" >/dev/null
ck "reopen returns ID1 to open"  yes "$(has "$("$BB" bd show "$ID1" --json)" '"status":"open"')"
ck "reopen re-blocks ID2"        yes "$(has "$("$BB" bd blocked)" "$ID2")"
ck "bd status alias works"       yes "$(has "$("$BB" bd status)" "total 3")"
"$BB" bd --readonly create "Nope" >/dev/null 2>&1
ck "bd --readonly blocks writes" 2 "$?"
ck "bd --readonly allows reads"  yes "$(has "$("$BB" bd --readonly list --json)" '"count":3')"

# ====================================================================
sec "2. prek: native built-in hooks, pygrep, fail, list, cache"
# ====================================================================
mkdir -p "$T/prekwork" && cd "$T/prekwork"
cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: https://github.com/pre-commit/pre-commit-hooks
    rev: v5.0.0
    hooks:
      - id: trailing-whitespace
      - id: end-of-file-fixer
      - id: check-json
        files: \.json$
      - id: check-yaml
        files: \.ya?ml$
      - id: check-merge-conflict
      - id: detect-private-key
      - id: mixed-line-ending
  - repo: local
    hooks:
      - id: no-todo
        entry: "TODO_FORBIDDEN"
        language: pygrep
        files: \.txt$
      - id: no-env-files
        entry: "Do not commit .env files"
        language: fail
        files: \.env$
EOF

ck "prek validate-config passes builtins" 0 "$("$BB" prek validate-config >/dev/null 2>&1; echo $?)"
ck "prek list names builtin hooks"        yes "$(has "$("$BB" prek list)" "trailing-whitespace")"
ck "prek list --json valid"               yes "$(has "$("$BB" prek list --json)" '"language":"builtin"')"
ck "prek cache dir prints .prek"          ".prek" "$("$BB" prek cache dir)"

# Create files with deliberate defects
printf 'hello world   \nno-newline' > bad_ws.txt
printf '{"bad": [1, 2, }\n' > bad.json
printf '{"ok": true}\n' > good.json
printf 'key: [unclosed\n' > bad.yaml
printf 'key: value\n' > good.yaml
printf '<<<<<<< HEAD\nfoo\n=======\nbar\n>>>>>>> main\n' > conflict.txt
printf '%s\n' '-----BEGIN RSA PRIVATE KEY-----' > secret.pem
printf 'line1\r\nline2\n' > mixed.txt
printf 'clean line\n' > clean.txt
printf 'contains TODO_FORBIDDEN marker\n' > todo.txt
printf 'SECRET=1\n' > app.env

"$BB" prek run trailing-whitespace --files bad_ws.txt >/dev/null 2>&1
ck "trailing-whitespace flags & fixes" 1 "$?"
"$BB" prek run trailing-whitespace --files bad_ws.txt >/dev/null 2>&1
ck "trailing-whitespace passes on re-run" 0 "$?"

"$BB" prek run end-of-file-fixer --files bad_ws.txt >/dev/null 2>&1
ck "end-of-file-fixer flags & fixes" 1 "$?"
"$BB" prek run end-of-file-fixer --files bad_ws.txt >/dev/null 2>&1
ck "end-of-file-fixer passes on re-run" 0 "$?"

"$BB" prek run check-json --files bad.json >/dev/null 2>&1
ck "check-json catches broken json" 1 "$?"
"$BB" prek run check-json --files good.json >/dev/null 2>&1
ck "check-json accepts valid json" 0 "$?"

"$BB" prek run check-yaml --files bad.yaml >/dev/null 2>&1
ck "check-yaml catches broken yaml" 1 "$?"
"$BB" prek run check-yaml --files good.yaml >/dev/null 2>&1
ck "check-yaml accepts valid yaml" 0 "$?"

"$BB" prek run check-merge-conflict --files conflict.txt >/dev/null 2>&1
ck "check-merge-conflict catches markers" 1 "$?"
"$BB" prek run check-merge-conflict --files clean.txt >/dev/null 2>&1
ck "check-merge-conflict passes clean" 0 "$?"

"$BB" prek run detect-private-key --files secret.pem >/dev/null 2>&1
ck "detect-private-key catches PEM" 1 "$?"
"$BB" prek run detect-private-key --files clean.txt >/dev/null 2>&1
ck "detect-private-key passes clean" 0 "$?"

"$BB" prek run mixed-line-ending --files mixed.txt >/dev/null 2>&1
ck "mixed-line-ending catches CRLF+LF" 1 "$?"
"$BB" prek run mixed-line-ending --files clean.txt >/dev/null 2>&1
ck "mixed-line-ending passes clean" 0 "$?"

"$BB" prek run no-todo --files todo.txt >/dev/null 2>&1
ck "language:pygrep catches pattern" 1 "$?"
"$BB" prek run no-todo --files clean.txt >/dev/null 2>&1
ck "language:pygrep passes clean" 0 "$?"

"$BB" prek run no-env-files --files app.env >/dev/null 2>&1
ck "language:fail fails matched file" 1 "$?"

printf 'hooks:\n  - id: demo\n' > .pre-commit-hooks.yaml
ck "validate-manifest passes" 0 "$("$BB" prek validate-manifest >/dev/null 2>&1; echo $?)"

# ====================================================================
sec "3. shellcheck: static bash/sh linter"
# ====================================================================
mkdir -p "$T/scwork" && cd "$T/scwork"

cat > clean.sh <<'EOF'
#!/bin/sh
set -eu
name="world"
printf 'hello %s\n' "$name"
EOF
"$BB" shellcheck clean.sh >/dev/null 2>&1
ck "shellcheck clean script exits 0" 0 "$?"

cat > dirty.sh <<'EOF'
#!/bin/bash
unused_var=123
x = 5
echo $HOME
val=$(echo $(date))
old=`uname -s`
local y=$(pwd)
cd /tmp
read line
cat file.txt | grep foo
rm -rf $dir/
echo hi 2>&1 >/dev/null
echo $@
echo $10
EOF
SC_GCC="$("$BB" shellcheck -f gcc dirty.sh)"
SC_RC=$?
ck "shellcheck dirty script exits 1"   1 "$SC_RC"
ck "detects SC2086 unquoted var"       yes "$(has "$SC_GCC" "SC2086")"
ck "detects SC2006 backticks"          yes "$(has "$SC_GCC" "SC2006")"
ck "detects SC2155 declare+assign"     yes "$(has "$SC_GCC" "SC2155")"
ck "detects SC2164 cd without check"   yes "$(has "$SC_GCC" "SC2164")"
ck "detects SC2162 read without -r"    yes "$(has "$SC_GCC" "SC2162")"
ck "detects SC2002 useless cat"        yes "$(has "$SC_GCC" "SC2002")"
ck "detects SC2115 rm -rf unquoted"    yes "$(has "$SC_GCC" "SC2115")"
ck "detects SC2069 2>&1 before >"      yes "$(has "$SC_GCC" "SC2069")"
ck "detects SC2068 unquoted \$@"       yes "$(has "$SC_GCC" "SC2068")"
ck "detects SC1068 spaced assignment"  yes "$(has "$SC_GCC" "SC1068")"
ck "detects SC1037 \$10 braces"        yes "$(has "$SC_GCC" "SC1037")"
ck "detects SC2034 unused var"         yes "$(has "$SC_GCC" "SC2034")"

SC_JSON="$("$BB" shellcheck -f json dirty.sh)"
ck "shellcheck -f json emits array"    yes "$(has "$SC_JSON" '"code":2086')"
SC_JSON1="$("$BB" shellcheck -f json1 dirty.sh)"
ck "shellcheck -f json1 wraps comments" yes "$(has "$SC_JSON1" '{"comments":[')"

cat > disabled.sh <<'EOF'
#!/bin/sh
# shellcheck disable=SC2086
echo $HOME
EOF
"$BB" shellcheck disabled.sh >/dev/null 2>&1
ck "respects # shellcheck disable" 0 "$?"

cat > bashism.sh <<'EOF'
#!/bin/sh
if [[ "$1" == "ok" ]]; then
    local x=1
    echo "$x"
fi
EOF
SC_SH="$("$BB" shellcheck -f gcc bashism.sh)"
ck "POSIX sh catches SC3010 [[ ]]" yes "$(has "$SC_SH" "SC3010")"
ck "POSIX sh catches SC3043 local" yes "$(has "$SC_SH" "SC3043")"

SC_EXC="$("$BB" shellcheck -f gcc -e SC3010,SC3043 bashism.sh)"
ck "-e excludes listed SC codes" 0 "$?"

# ====================================================================
sec "4. gh: GitHub REST CLI against local mock API"
# ====================================================================
if command -v python3 >/dev/null 2>&1; then
    mkdir -p "$T/ghwork/.git" && cd "$T/ghwork"
    cat > .git/config <<'EOF'
[remote "origin"]
	url = git@github.com:octocat/hello-world.git
EOF
    cat > "$T/mock_gh.py" <<'PYEOF'
import http.server, json, sys, urllib.parse

STATE = {"uploaded": []}

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send_json(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)
    def do_GET(self):
        p = urllib.parse.urlparse(self.path).path
        acc = self.headers.get("Accept", "")
        if p == "/user":
            self.send_json(200, {"login": "octocat"})
        elif p == "/repos/octocat/hello-world":
            self.send_json(200, {"full_name": "octocat/hello-world", "description": "Demo repo", "default_branch": "main"})
        elif p == "/repos/octocat/hello-world/pulls":
            self.send_json(200, [{"number": 42, "state": "open", "title": "Add native applets"}])
        elif p == "/repos/octocat/hello-world/pulls/42":
            if "diff" in acc:
                b = b"diff --git a/a.c b/a.c\n+hello\n"
                self.send_response(200)
                self.send_header("Content-Length", str(len(b)))
                self.end_headers()
                self.wfile.write(b)
            else:
                self.send_json(200, {"number": 42, "state": "open", "title": "Add native applets", "body": "Implements bd/prek/sc/gh"})
        elif p == "/repos/octocat/hello-world/issues":
            self.send_json(200, [{"number": 7, "state": "open", "title": "Track progress"}])
        elif p == "/repos/octocat/hello-world/releases":
            self.send_json(200, [{"tag_name": "v0.12.0", "name": "Release 0.12.0", "published_at": "2026-12-21T00:00:00Z"}])
        elif p == "/repos/octocat/hello-world/actions/runs":
            self.send_json(200, {"workflow_runs": [{"id": 999, "status": "completed", "conclusion": "success", "name": "CI", "head_branch": "main"}]})
        elif p == "/search/repositories":
            self.send_json(200, {"items": [{"full_name": "octocat/hello-world", "description": "Demo repo"}]})
        elif p == "/debug/uploads":
            self.send_json(200, STATE["uploaded"])
        else:
            self.send_json(404, {"message": "not found: " + p})
    def do_POST(self):
        ln = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(ln)
        u = urllib.parse.urlparse(self.path)
        p = u.path
        if p == "/repos/octocat/hello-world/issues":
            d = json.loads(body)
            self.send_json(201, {"number": 8, "title": d.get("title"), "html_url": "https://github.com/octocat/hello-world/issues/8"})
        elif p == "/repos/octocat/hello-world/issues/7/comments":
            self.send_json(201, {"html_url": "https://github.com/octocat/hello-world/issues/7#issuecomment-1"})
        elif p == "/repos/octocat/hello-world/releases":
            d = json.loads(body)
            port = self.server.server_port
            self.send_json(201, {
                "tag_name": d.get("tag_name"),
                "html_url": "https://github.com/octocat/hello-world/releases/tag/" + d.get("tag_name", ""),
                "upload_url": f"http://127.0.0.1:{port}/upload{{?name,label}}"
            })
        elif p == "/upload":
            qs = urllib.parse.parse_qs(u.query)
            STATE["uploaded"].append({"name": qs.get("name", [""])[0], "size": len(body)})
            self.send_json(201, {"state": "uploaded"})
        elif p == "/repos/octocat/hello-world/actions/runs/999/rerun":
            self.send_json(201, {})
        else:
            self.send_json(200, {"echo": p})
    def do_PATCH(self):
        ln = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(ln)
        d = json.loads(body)
        self.send_json(200, {"state": d.get("state")})
    def do_PUT(self):
        ln = int(self.headers.get("Content-Length", "0"))
        self.rfile.read(ln)
        self.send_json(200, {"merged": True})

srv = http.server.HTTPServer(("127.0.0.1", 0), H)
with open(sys.argv[1], "w") as f:
    f.write(str(srv.server_port))
srv.serve_forever()
PYEOF
    python3 "$T/mock_gh.py" "$T/gh_port" &
    MOCK_PID=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        [ -s "$T/gh_port" ] && break
        sleep 0.1
    done
    PORT="$(cat "$T/gh_port")"
    export GH_API_URL="http://127.0.0.1:$PORT"
    export GH_TOKEN="ghp_test_token_123"

    ck "gh auth token"             "ghp_test_token_123" "$("$BB" gh auth token)"
    ck "gh auth status"            yes "$(has "$("$BB" gh auth status)" "octocat")"
    ck "gh repo view auto-detect"  yes "$(has "$("$BB" gh repo view)" "octocat/hello-world")"
    ck "gh pr list table"          yes "$(has "$("$BB" gh pr list)" "Add native applets")"
    ck "gh pr list --json --jq"    "Add native applets" "$("$BB" gh pr list --json number,title -q '.[0].title')"
    ck "gh pr view 42"             yes "$(has "$("$BB" gh pr view 42)" "Implements bd/prek/sc/gh")"
    ck "gh pr diff 42"             yes "$(has "$("$BB" gh pr diff 42)" "diff --git")"
    ck "gh pr merge 42"            yes "$(has "$("$BB" gh pr merge 42)" "Merged PR #42")"
    ck "gh api {owner}/{repo}"     "42" "$("$BB" gh api repos/{owner}/{repo}/pulls -q '.[0].number')"
    ck "gh issue list"             yes "$(has "$("$BB" gh issue list)" "Track progress")"
    ck "gh issue create"           "https://github.com/octocat/hello-world/issues/8" "$("$BB" gh issue create --title "New bug" --body "Details")"
    ck "gh issue comment"          yes "$(has "$("$BB" gh issue comment 7 --body "LGTM")" "issuecomment-1")"
    ck "gh issue close"            yes "$(has "$("$BB" gh issue close 7)" "closed")"
    ck "gh release list"           yes "$(has "$("$BB" gh release list)" "v0.12.0")"
    printf 'binary-payload' > "$T/ghwork/app.tar.gz"
    printf 'Release notes body\n' > "$T/ghwork/notes.md"
    REL_OUT="$("$BB" gh release create v0.13.0 "$T/ghwork/app.tar.gz" --title "v0.13.0" -F "$T/ghwork/notes.md")"
    ck "gh release create url"     yes "$(has "$REL_OUT" "releases/tag/v0.13.0")"
    UP_OUT="$("$BB" gh api /debug/uploads -q '.[0].name')"
    ck "gh release uploaded asset" "app.tar.gz" "$UP_OUT"
    ck "gh run list"               yes "$(has "$("$BB" gh run list)" "success")"
    ck "gh run rerun"              yes "$(has "$("$BB" gh run rerun 999)" "rerun requested")"
    ck "gh search repos"           yes "$(has "$("$BB" gh search repos busybox)" "octocat/hello-world")"
else
    echo "SKIP gh live mock API tests (python3 not installed)"
fi

printf '\nmanaged-dropins: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
