#!/bin/bash
# Differential parity, round-trip fsck interop, guardrail, Lua bb.git, and
# file:// network tests for busybox-static's built-in `git` applet (libgit2).
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox binary: $BB" >&2; exit 1; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# The fixture repo and the parity oracle below must be the REAL system git, never
# busybox's own `git` applet. If that applet shadowed `git` on PATH this suite
# would build its fixture with, and compare the applet against, itself — and pass
# while testing nothing. Resolve a non-busybox git and route every bare `git`
# through it; calls to "$BB" git (the applet under test) are unaffected.
_sysgit() { local d g o=$IFS; IFS=:; for d in $PATH; do g="$d/git"; [ -x "$g" ] || continue; case "$("$g" --version 2>/dev/null)" in *[Bb]usy[Bb]ox*) continue;; "git version "*) IFS=$o; printf '%s\n' "$g"; return 0;; esac; done; IFS=$o; return 1; }
_SYSGIT="$(_sysgit)" || { echo "git-parity: need a real system git on PATH (only busybox's applet found)" >&2; exit 1; }
git() { "$_SYSGIT" "$@"; }

PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1" >&2; }

assert_eq() {
	local desc="$1" got="$2" exp="$3"
	if [[ "$got" == "$exp" ]]; then ok
	else fail "$desc (got=$(printf '%q' "$got") exp=$(printf '%q' "$exp"))"; fi
}

assert_rc() {
	local desc="$1" got="$2" exp="$3"
	if [[ "$got" == "$exp" ]]; then ok
	else fail "$desc (rc=$got exp=$exp)"; fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------------------
# 1. Version, --caps, and platform link invariants
# ---------------------------------------------------------------------------
ver="$("$BB" git --version)"
[[ "$ver" == *"busybox"*"libgit2"* ]] && ok || fail "git --version: $ver"

caps="$("$BB" --caps --format json)"
echo "$caps" | grep -q '"git"' && ok || fail "--caps missing git feature"

# ---------------------------------------------------------------------------
# 2. Build fixture repo with upstream git & compare Phase 1 read commands
# ---------------------------------------------------------------------------
R="$TMP/repo"
mkdir -p "$R"
git -C "$R" init -b main -q
git -C "$R" config user.name "Test User"
git -C "$R" config user.email "test@example.com"

printf 'alpha\nbeta\ngamma\n' > "$R/a.txt"
printf 'line1\nline2\nline3\n' > "$R/b.txt"
printf '*.log\nignored_dir/\n' > "$R/.gitignore"
mkdir -p "$R/sub"
printf 'hello world\nfoo bar\n' > "$R/sub/c.txt"
git -C "$R" add -A
git -C "$R" commit -q -m "initial commit"
git -C "$R" tag v0.1.0
git -C "$R" tag -a v0.2.0 -m "annotated release"

git -C "$R" checkout -q -b feat
printf 'alpha\nBETA\ngamma\n' > "$R/a.txt"
printf 'new file\n' > "$R/feat.txt"
git -C "$R" add -A
git -C "$R" commit -q -m "feat change"

git -C "$R" checkout -q main
printf 'line1\nLINE2\nline3\n' > "$R/b.txt"
git -C "$R" add b.txt
git -C "$R" commit -q -m "main update"

# Add dirty worktree + staged + untracked + ignored state
printf 'staged\n' > "$R/staged.txt"
git -C "$R" add staged.txt
printf 'unstaged edit\n' >> "$R/b.txt"
printf 'untracked\n' > "$R/untracked.txt"
printf 'secret\n' > "$R/debug.log"

# status --porcelain parity
assert_eq "status --porcelain" \
	"$("$BB" git -C "$R" status --porcelain)" \
	"$(git -C "$R" status --porcelain)"

# status --json
st_json="$("$BB" git -C "$R" status --json)"
echo "$st_json" | "$BB" jq -e '.branch == "main" and (.staged | length == 1) and (.unstaged | length == 1) and (.untracked | length == 1)' >/dev/null \
	&& ok || fail "status --json: $st_json"

# rev-parse parity
assert_eq "rev-parse HEAD" \
	"$("$BB" git -C "$R" rev-parse HEAD)" \
	"$(git -C "$R" rev-parse HEAD)"
assert_eq "rev-parse --short HEAD" \
	"$("$BB" git -C "$R" rev-parse --short HEAD)" \
	"$(git -C "$R" rev-parse --short HEAD)"
assert_eq "rev-parse --abbrev-ref HEAD" \
	"$("$BB" git -C "$R" rev-parse --abbrev-ref HEAD)" \
	"$(git -C "$R" rev-parse --abbrev-ref HEAD)"
assert_eq "rev-parse --is-inside-work-tree" \
	"$("$BB" git -C "$R" rev-parse --is-inside-work-tree)" \
	"$(git -C "$R" rev-parse --is-inside-work-tree)"

# diff parity
assert_eq "diff --name-only" \
	"$("$BB" git -C "$R" diff --name-only)" \
	"$(git -C "$R" diff --name-only)"
assert_eq "diff --staged --name-status" \
	"$("$BB" git -C "$R" diff --staged --name-status)" \
	"$(git -C "$R" diff --staged --name-status)"
assert_eq "diff main..feat --name-status" \
	"$("$BB" git -C "$R" diff main..feat --name-status)" \
	"$(git -C "$R" diff main..feat --name-status)"
assert_eq "diff --numstat" \
	"$("$BB" git -C "$R" diff --numstat)" \
	"$(git -C "$R" diff --numstat)"

set +e
"$BB" git -C "$R" diff --quiet; rc=$?
set -e
assert_rc "diff --quiet dirty" "$rc" 1

# log parity
assert_eq "log --oneline" \
	"$("$BB" git -C "$R" log --oneline)" \
	"$(git -C "$R" log --oneline)"
assert_eq "log -n 1 --format=%H:%s" \
	"$("$BB" git -C "$R" log -n 1 --format=%H:%s)" \
	"$(git -C "$R" log -n 1 --format=%H:%s)"
log_json="$("$BB" git -C "$R" log -n 2 --json)"
echo "$log_json" | "$BB" jq -e 'length == 2 and .[0].subject == "main update"' >/dev/null \
	&& ok || fail "log --json: $log_json"

# show blob parity
assert_eq "show HEAD:a.txt" \
	"$("$BB" git -C "$R" show HEAD:a.txt)" \
	"$(git -C "$R" show HEAD:a.txt)"

# branch & tag parity
assert_eq "branch --show-current" \
	"$("$BB" git -C "$R" branch --show-current)" \
	"$(git -C "$R" branch --show-current)"
assert_eq "branch" \
	"$("$BB" git -C "$R" branch)" \
	"$(git -C "$R" branch)"
assert_eq "tag -l" \
	"$("$BB" git -C "$R" tag -l)" \
	"$(git -C "$R" tag -l)"
assert_eq "tag --sort=-v:refname" \
	"$("$BB" git -C "$R" tag --sort=-v:refname)" \
	"$(git -C "$R" tag --sort=-v:refname)"

# ls-files, blame, merge-base, describe, check-ignore, grep, cat-file, rev-list
assert_eq "ls-files" \
	"$("$BB" git -C "$R" ls-files)" \
	"$(git -C "$R" ls-files)"
assert_eq "merge-base main feat" \
	"$("$BB" git -C "$R" merge-base main feat)" \
	"$(git -C "$R" merge-base main feat)"
assert_eq "describe --tags" \
	"$("$BB" git -C "$R" describe --tags)" \
	"$(git -C "$R" describe --tags)"
assert_eq "check-ignore debug.log" \
	"$("$BB" git -C "$R" check-ignore debug.log)" \
	"$(git -C "$R" check-ignore debug.log)"
assert_eq "grep -n foo" \
	"$("$BB" git -C "$R" grep -n foo)" \
	"$(git -C "$R" grep -n foo)"
assert_eq "cat-file -t HEAD" \
	"$("$BB" git -C "$R" cat-file -t HEAD)" \
	"$(git -C "$R" cat-file -t HEAD)"
assert_eq "rev-list --count HEAD" \
	"$("$BB" git -C "$R" rev-list --count HEAD)" \
	"$(git -C "$R" rev-list --count HEAD)"

blame_json="$("$BB" git -C "$R" blame --json a.txt)"
echo "$blame_json" | "$BB" jq -e 'length >= 1 and .[0].author == "Test User"' >/dev/null \
	&& ok || fail "blame --json: $blame_json"

# ---------------------------------------------------------------------------
# 3. Phase 2 Write + Round-Trip Interop (`git fsck --full --strict`)
# ---------------------------------------------------------------------------
W="$TMP/write_repo"
"$BB" git init -q -b main "$W"
"$BB" git -C "$W" config user.name "BB Author"
"$BB" git -C "$W" config user.email "bb@example.com"
printf 'one\ntwo\nthree\n' > "$W/f.txt"
"$BB" git -C "$W" add f.txt
"$BB" git -C "$W" commit -q -m "first"

"$BB" git -C "$W" checkout -q -b topic
printf 'one\nTWO\nthree\n' > "$W/f.txt"
printf 'extra\n' > "$W/g.txt"
"$BB" git -C "$W" add -A
"$BB" git -C "$W" commit -q -m "topic work"

"$BB" git -C "$W" switch -q main
"$BB" git -C "$W" merge --ff-only topic >/dev/null
assert_eq "ff merge log" "$("$BB" git -C "$W" log -n 1 --format=%s)" "topic work"

# stash push + pop
printf 'stashed\n' >> "$W/f.txt"
"$BB" git -C "$W" stash push -m "wip" >/dev/null
assert_eq "stash cleaned worktree" "$("$BB" git -C "$W" status --porcelain)" ""
"$BB" git -C "$W" stash pop >/dev/null
"$BB" git -C "$W" checkout -- f.txt

# apply --check and -R
"$BB" git -C "$W" diff HEAD~1 HEAD > "$TMP/p.patch"
"$BB" git -C "$W" apply --check -R "$TMP/p.patch" && ok || fail "apply --check -R"

# archive --format=tar
"$BB" git -C "$W" archive --format=tar --prefix=pkg/ HEAD -o "$TMP/out.tar"
tar -tf "$TMP/out.tar" | grep -q '^pkg/f.txt$' && ok || fail "archive tar contents"

# tag & branch delete
"$BB" git -C "$W" tag -a v1.0.0 -m "release 1"
"$BB" git -C "$W" branch -d topic

# Upstream git fsck verification!
git -C "$W" fsck --full --strict >/dev/null 2>&1 && ok || fail "upstream git fsck failed on busybox-created repo"

# ---------------------------------------------------------------------------
# 4. Hooks Execution, Signing, Guardrails, and Advanced Drop-In Subcommands
# ---------------------------------------------------------------------------
# 4a. Real pre-commit hook execution (blocks on exit 1, succeeds on exit 0, bypasses on --no-verify)
mkdir -p "$W/.git/hooks"
printf '#!/bin/sh\nexit 1\n' > "$W/.git/hooks/pre-commit"
chmod +x "$W/.git/hooks/pre-commit"
printf 'hook test\n' > "$W/h.txt"
"$BB" git -C "$W" add h.txt
set +e
"$BB" git -C "$W" commit -q -m "should block" 2>/dev/null; rc=$?
set -e
assert_rc "pre-commit hook exit 1 aborts commit" "$rc" 1

# commit-msg hook mutates commit message
printf '#!/bin/sh\nexit 0\n' > "$W/.git/hooks/pre-commit"
printf '#!/bin/sh\necho " [hooked]" >> "$1"\n' > "$W/.git/hooks/commit-msg"
chmod +x "$W/.git/hooks/commit-msg"
"$BB" git -C "$W" commit -q -m "hooked commit" && ok || fail "commit with passing hooks failed"
"$BB" git -C "$W" log -n 1 --format=%B | grep -q '\[hooked\]' && ok || fail "commit-msg hook did not mutate message"
rm -f "$W/.git/hooks/pre-commit" "$W/.git/hooks/commit-msg"

# 4b. commit.gpgsign=true with fake signing program (proves end-to-end signed commit creation)
"$BB" git -C "$W" config commit.gpgsign true
"$BB" git -C "$W" config gpg.program "/bin/sh"
# --no-gpg-sign bypasses cleanly
printf 'sign test\n' > "$W/s.txt"
"$BB" git -C "$W" add s.txt
"$BB" git -C "$W" commit -q --no-gpg-sign -m "no-gpg-sign ok" && ok || fail "commit --no-gpg-sign failed"
# Fake gpg wrapper returning armored signature
cat > "$TMP/fake-gpg" <<'EOF'
#!/bin/sh
cat >/dev/null
printf -- '-----BEGIN PGP SIGNATURE-----\nFAKE\n-----END PGP SIGNATURE-----\n'
EOF
chmod +x "$TMP/fake-gpg"
"$BB" git -C "$W" config gpg.program "$TMP/fake-gpg"
printf 'signed\n' > "$W/signed.txt"
"$BB" git -C "$W" add signed.txt
"$BB" git -C "$W" commit -q -m "signed commit" && ok || fail "signed commit via gpg.program failed"
"$BB" git -C "$W" cat-file -p HEAD | grep -q 'gpgsig -----BEGIN PGP SIGNATURE-----' && ok || fail "signed commit missing gpgsig header"
"$BB" git -C "$W" config --unset commit.gpgsign
"$BB" git -C "$W" config --unset gpg.program

# 4c. Rebase + pull --rebase + reflog + shortlog + for-each-ref + format-patch + worktree + plumbing
"$BB" git -C "$W" checkout -q -b rb-feat
printf 'rb1\n' > "$W/rb1.txt"
"$BB" git -C "$W" add rb1.txt
"$BB" git -C "$W" commit -q -m "rb commit 1"
"$BB" git -C "$W" switch -q main
printf 'main-ahead\n' > "$W/main_ahead.txt"
"$BB" git -C "$W" add main_ahead.txt
"$BB" git -C "$W" commit -q -m "main ahead"
"$BB" git -C "$W" switch -q rb-feat
"$BB" git -C "$W" rebase main && ok || fail "git rebase main failed"
assert_eq "rebase replayed onto main" \
	"$("$BB" git -C "$W" rev-parse HEAD~1)" \
	"$("$BB" git -C "$W" rev-parse main)"
"$BB" git -C "$W" switch -q main
"$BB" git -C "$W" branch -D rb-feat

# reflog, shortlog, for-each-ref, format-patch, hash-object, symbolic-ref, update-ref, fsck
"$BB" git -C "$W" reflog -n 3 | grep -q 'HEAD@{0}' && ok || fail "reflog failed"
"$BB" git -C "$W" shortlog -sn | grep -q 'BB Author' && ok || fail "shortlog failed"
"$BB" git -C "$W" for-each-ref --format='%(refname:short)' refs/heads | grep -q '^main$' && ok || fail "for-each-ref failed"
fp_out="$("$BB" git -C "$W" format-patch -1 --stdout)"
[[ "$fp_out" == *"Subject: [PATCH]"* ]] && ok || fail "format-patch failed"
assert_eq "symbolic-ref --short HEAD" "$("$BB" git -C "$W" symbolic-ref --short HEAD)" "main"
assert_eq "hash-object --stdin" \
	"$(printf 'hello\n' | "$BB" git hash-object --stdin)" \
	"$(printf 'hello\n' | git hash-object --stdin)"
"$BB" git -C "$W" fsck --full && ok || fail "busybox git fsck failed"

# worktree add / list / remove
WT="$TMP/wt1"
"$BB" git -C "$W" worktree add -b wt-br "$WT" && ok || fail "worktree add failed"
"$BB" git -C "$W" worktree list | grep -q 'wt-br' && ok || fail "worktree list failed"
"$BB" git -C "$W" worktree remove --force wt-br && ok || fail "worktree remove failed"
"$BB" git -C "$W" branch -D wt-br

# log --decorate, --since, -S pickaxe
[[ "$("$BB" git -C "$W" log -n 1 --oneline --decorate)" == *"HEAD -> main"* ]] && ok || fail "log --decorate failed"
[[ "$("$BB" git -C "$W" log --since="1 day ago" --oneline)" == *"main ahead"* ]] && ok || fail "log --since failed"
[[ "$("$BB" git -C "$W" log -S "main-ahead" --oneline)" == *"main ahead"* ]] && ok || fail "log -S pickaxe failed"

# unsupported subcmd still exits 2
set +e
"$BB" git -C "$W" bisect start 2>/dev/null; rc=$?
set -e
assert_rc "unsupported subcmd exits 2" "$rc" 2

# 4d. Unsupported repo extension (reftable)
RT="$TMP/reftable_repo"
mkdir -p "$RT/.git"
printf 'ref: refs/heads/.invalid\n' > "$RT/.git/HEAD"
printf '[core]\n\trepositoryformatversion = 1\n[extensions]\n\trefStorage = reftable\n' > "$RT/.git/config"
set +e
"$BB" git -C "$RT" status 2>/dev/null; rc=$?
set -e
assert_rc "reftable repo refused with rc=2" "$rc" 2

# Final upstream git fsck after all rebase/signed/worktree writes!
git -C "$W" fsck --full --strict >/dev/null 2>&1 && ok || fail "final upstream git fsck failed"

# ---------------------------------------------------------------------------
# 5. Phase 3 Network (file:// clone, ls-remote, fetch, push)
# ---------------------------------------------------------------------------
BARE="$TMP/origin.git"
"$BB" git init -q --bare -b main "$BARE"
"$BB" git -C "$W" remote add origin "file://$BARE"
"$BB" git -C "$W" push -q origin main
assert_eq "ls-remote heads" \
	"$("$BB" git ls-remote --heads "file://$BARE" | awk '{print $2}')" \
	"refs/heads/main"

CLONE="$TMP/cloned"
"$BB" git clone -q "file://$BARE" "$CLONE"
assert_eq "cloned HEAD matches" \
	"$("$BB" git -C "$CLONE" rev-parse HEAD)" \
	"$("$BB" git -C "$W" rev-parse HEAD)"

# ---------------------------------------------------------------------------
# 6. Lua bb.git.* bindings
# ---------------------------------------------------------------------------
lua_out="$(TEST_REPO="$R" "$BB" lua -e '
local r, err = bb.git_open(os.getenv("TEST_REPO"))
assert(r, err)
local info = r:info()
assert(info.branch == "main", "branch=" .. tostring(info.branch))
local st = r:status()
assert(#st.staged == 1 and #st.unstaged == 1 and #st.untracked == 1)
local lg = r:log({limit = 2})
assert(#lg == 2 and lg[1].subject == "main update")
local df = r:diff({staged = true})
assert(#df == 1 and df[1].status == "A")
local bl = r:show_blob("HEAD:a.txt")
assert(bl == "alpha\nbeta\ngamma\n")
local br = r:branches()
assert(#br == 2)
local tg = r:tags("v*")
assert(#tg == 2)
assert(r:is_ignored("debug.log") == true)
assert(r:config_get("user.name") == "Test User")
r:close()
print("LUA_OK")
')"
assert_eq "Lua bb.git API" "$lua_out" "LUA_OK"

echo "git-parity: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
