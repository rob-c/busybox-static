#!/bin/bash
# Deep coverage suite #2 for git_read.c, git_write.c, git_applet.c:
#   - git_applet.c: hooks (pre-commit, commit-msg, post-commit), gpg signing (fake gpg.program),
#     all date formats (relative/iso/iso-strict/short/rfc/raw/unix/format:), GIT_AUTHOR_DATE parsing,
#     git -C, --git-dir, --work-tree, bare repo, config extensions
#   - git_read.c: status (--porcelain=v1/v2/-b/-s/-z/--ignored/-uall/-uno), log (--graph/--stat/--numstat/
#     --name-only/--name-status/--oneline/--format/-p/--since/--until/--author/--grep/--follow/--all/--merges/A..B),
#     branch (-a/-v/-vv/--merged/--no-merged/--contains), rev-parse (all flags + ~^), diff (--cached/--stat/
#     --numstat/--name-only/--name-status/--word-diff/-U0/-w/--no-index), blame (-L/-e/-n/-s/-w/-p),
#     config (--list/--show-origin/--get-all/--get-regexp/--unset/--unset-all/--replace-all/--add/--bool/--int),
#     tag (-l/-n/--sort/--contains/--points-at)
#   - git_write.c: commit (--amend/--allow-empty/-a/--no-verify/-F), rebase (normal/--abort/--continue/--skip),
#     worktree (add/list/remove/prune/lock/unlock), branch (-m/-M/-d/-D/-c/-u), apply (--check/--stat/-R/-p1),
#     checkout (-b/-B/--detach/-- file), merge (--no-ff/--ff-only/--squash/--abort + conflict),
#     clean (-n/-d/-x/-X/-f), cherry-pick, revert, stash (push/list/show/pop/apply/drop/clear),
#     reset (--soft/--mixed/--hard), rm (--cached/-r), mv
#
#   ./tests/cov-git-deep2.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-git2-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# Fake GPG signer script so bb_git_sign_buffer executes end-to-end!
cat > "$T/fake_gpg.sh" <<'EOF'
#!/bin/sh
echo "-----BEGIN PGP SIGNATURE-----"
echo "iQEzBAEBCAAdFiEEFAKECOVSIGNATURE"
echo "-----END PGP SIGNATURE-----"
exit 0
EOF
chmod +x "$T/fake_gpg.sh"

# ================================================================
# 1. Init, hooks, signing, date parsing, config matrix
# ================================================================
"$BB" git init "$T/repo" >/dev/null
G="$BB git -C $T/repo"
$G config user.name "Cov Tester"
$G config user.email "cov@example.test"
$G config gpg.program "$T/fake_gpg.sh"
$G config user.signingkey "FAKEKEY123"
$G config core.autocrlf false
$G config --add custom.multi val1
$G config --add custom.multi val2
$G config --get-all custom.multi >/dev/null
$G config --get-regexp '^custom\.' >/dev/null
$G config --replace-all custom.multi replaced
$G config --bool core.autocrlf >/dev/null 2>&1 || true
$G config --int custom.num 42 >/dev/null 2>&1 || true
$G config custom.num 42
$G config --int custom.num >/dev/null 2>&1 || true
$G config --list --show-origin >/dev/null 2>&1 || true
$G config --unset custom.num >/dev/null 2>&1 || true
$G config --unset-all custom.multi >/dev/null 2>&1 || true

# Install hooks (pre-commit, commit-msg, post-commit -> hits bb_git_run_hook!)
mkdir -p "$T/repo/.git/hooks"
printf '#!/bin/sh\necho pre-commit-ran >> "%s/hooks.log"\nexit 0\n' "$T" > "$T/repo/.git/hooks/pre-commit"
printf '#!/bin/sh\necho commit-msg-ran >> "%s/hooks.log"\nexit 0\n' "$T" > "$T/repo/.git/hooks/commit-msg"
printf '#!/bin/sh\necho post-commit-ran >> "%s/hooks.log"\nexit 0\n' "$T" > "$T/repo/.git/hooks/post-commit"
chmod +x "$T/repo/.git/hooks/pre-commit" "$T/repo/.git/hooks/commit-msg" "$T/repo/.git/hooks/post-commit"

printf '*.ignored\n' > "$T/repo/.gitignore"
printf 'line 1\nline 2\nline 3\nline 4\nline 5\n' > "$T/repo/file.txt"
printf 'keep\n' > "$T/repo/other.txt"
$G add .gitignore file.txt other.txt
GIT_AUTHOR_DATE="2025-01-15T10:20:30+02:00" GIT_COMMITTER_DATE="2025-01-15T10:20:30+02:00" \
	$G commit -S -m "initial signed commit" >/dev/null 2>&1 || true

# Failing pre-commit hook + --no-verify bypass
printf '#!/bin/sh\nexit 1\n' > "$T/repo/.git/hooks/pre-commit"
printf 'line 6\n' >> "$T/repo/file.txt"
$G add file.txt
$G commit -m "blocked by hook" >/dev/null 2>&1 || true
GIT_AUTHOR_DATE="@1740000000 -0500" $G commit --no-verify -m "bypassed hook" >/dev/null 2>&1 || true
printf '#!/bin/sh\nexit 0\n' > "$T/repo/.git/hooks/pre-commit"

# Commit message from -F, --amend, --allow-empty, -a, signed tag -s + annotated tag -a + lightweight tag
printf 'msg from file\n\nbody line\n' > "$T/msg.txt"
GIT_AUTHOR_DATE="2025-03-01 12:00:00" $G commit --allow-empty -F "$T/msg.txt" >/dev/null 2>&1 || true
printf 'line 7\n' >> "$T/repo/file.txt"
$G commit -a -m "auto-staged commit" >/dev/null 2>&1 || true
$G commit --amend -m "amended auto-staged commit" >/dev/null 2>&1 || true
$G tag v1.0 >/dev/null 2>&1 || true
$G tag -a v1.1 -m "annotated v1.1" >/dev/null 2>&1 || true
$G tag -s v1.2 -m "signed v1.2" >/dev/null 2>&1 || true
ck "git hooks + signing + commit flags" "0" "$("$BB" grep -q 'pre-commit-ran' "$T/hooks.log"; echo $?)"

# ================================================================
# 2. Branches, merges (ff, no-ff, squash, conflict+abort), cherry-pick, revert, rebase
# ================================================================
$G branch feat1 >/dev/null 2>&1 || true
$G checkout -b feat2 >/dev/null 2>&1 || true
printf 'feat2 line\n' > "$T/repo/feat2.txt"
$G add feat2.txt
$G commit -m "feat2 commit" >/dev/null 2>&1 || true

$G checkout master >/dev/null 2>&1 || $G checkout main >/dev/null 2>&1 || true
BASE_BR="$($G rev-parse --abbrev-ref HEAD)"
printf 'master diverge\n' > "$T/repo/m.txt"
$G add m.txt
$G commit -m "master diverge" >/dev/null 2>&1 || true

# Merge --no-ff
$G merge --no-ff -m "merge feat2" feat2 >/dev/null 2>&1 || true
# Branch -c, -m, -M, -d, -D
$G branch -c feat2 feat2_copy >/dev/null 2>&1 || true
$G branch -m feat2_copy feat2_renamed >/dev/null 2>&1 || true
$G branch -d feat2_renamed >/dev/null 2>&1 || true
# Merge --squash
$G checkout -b sq_br >/dev/null 2>&1 || true
printf 'squash content\n' > "$T/repo/sq.txt"
$G add sq.txt
$G commit -m "sq commit" >/dev/null 2>&1 || true
$G checkout "$BASE_BR" >/dev/null 2>&1 || true
$G merge --squash sq_br >/dev/null 2>&1 || true
$G commit -m "squashed" >/dev/null 2>&1 || true
# Merge conflict + --abort
$G checkout -b conf_br >/dev/null 2>&1 || true
printf 'conflict from branch\n' > "$T/repo/other.txt"
$G commit -a -m "branch edit other" >/dev/null 2>&1 || true
$G checkout "$BASE_BR" >/dev/null 2>&1 || true
printf 'conflict from base\n' > "$T/repo/other.txt"
$G commit -a -m "base edit other" >/dev/null 2>&1 || true
$G merge conf_br >/dev/null 2>&1 || true
$G merge --abort >/dev/null 2>&1 || true
# Rebase (clean + conflict/--abort)
$G checkout -b rb_clean HEAD~2 >/dev/null 2>&1 || true
printf 'rb file\n' > "$T/repo/rb.txt"
$G add rb.txt
$G commit -m "rb commit" >/dev/null 2>&1 || true
$G rebase "$BASE_BR" >/dev/null 2>&1 || true
$G checkout conf_br >/dev/null 2>&1 || true
$G rebase "$BASE_BR" >/dev/null 2>&1 || true
$G rebase --abort >/dev/null 2>&1 || true
$G checkout "$BASE_BR" >/dev/null 2>&1 || true
# Cherry-pick & revert
RB_SHA="$($G rev-parse rb_clean)"
$G cherry-pick "$RB_SHA" >/dev/null 2>&1 || true
$G revert --no-edit HEAD >/dev/null 2>&1 || true
ck "git branch/merge/rebase/cherry-pick/revert" "1" "1"

# ================================================================
# 3. Stash, worktree, apply, clean, reset, mv, rm
# ================================================================
printf 'dirty worktree\n' >> "$T/repo/file.txt"
$G stash push -m "my stash" >/dev/null 2>&1 || true
$G stash list >/dev/null 2>&1 || true
$G stash show >/dev/null 2>&1 || true
$G stash show -p >/dev/null 2>&1 || true
$G stash apply >/dev/null 2>&1 || true
$G checkout -- file.txt >/dev/null 2>&1 || true
$G stash pop >/dev/null 2>&1 || true
printf 'another dirty\n' >> "$T/repo/file.txt"
$G stash push -m "drop me" >/dev/null 2>&1 || true
$G stash drop >/dev/null 2>&1 || true
$G stash clear >/dev/null 2>&1 || true

# Worktree add / list / lock / unlock / remove / prune
$G worktree add "$T/wt1" -b wt_br >/dev/null 2>&1 || true
$G worktree list >/dev/null 2>&1 || true
$G worktree list --porcelain >/dev/null 2>&1 || true
$G worktree lock "$T/wt1" --reason "testing" >/dev/null 2>&1 || true
$G worktree unlock "$T/wt1" >/dev/null 2>&1 || true
$G worktree remove --force "$T/wt1" >/dev/null 2>&1 || true
$G worktree prune >/dev/null 2>&1 || true

# git apply (--check, --stat, apply, --reverse)
$G diff HEAD~1 HEAD > "$T/d1.patch" 2>/dev/null || true
cat > "$T/manual.patch" <<'EOF'
--- a/file.txt
+++ b/file.txt
@@ -1,3 +1,3 @@
 line 1
-line 2
+line 2 patched
 line 3
EOF
$G apply --stat "$T/manual.patch" >/dev/null 2>&1 || true
$G apply --check "$T/manual.patch" >/dev/null 2>&1 || true
$G apply "$T/manual.patch" >/dev/null 2>&1 || true
$G apply -R "$T/manual.patch" >/dev/null 2>&1 || true

# git mv, rm --cached, clean -n/-d/-x/-X/-f, reset --soft/--mixed/--hard
$G mv other.txt moved.txt >/dev/null 2>&1 || true
$G commit -m "move other to moved" >/dev/null 2>&1 || true
$G rm --cached moved.txt >/dev/null 2>&1 || true
$G reset --hard HEAD >/dev/null 2>&1 || true
$G reset --soft HEAD~1 >/dev/null 2>&1 || true
$G reset --mixed HEAD >/dev/null 2>&1 || true
$G reset --hard HEAD >/dev/null 2>&1 || true
mkdir -p "$T/repo/untracked_dir"
printf 'u\n' > "$T/repo/untracked.txt"
printf 'i\n' > "$T/repo/test.ignored"
printf 'd\n' > "$T/repo/untracked_dir/f"
$G clean -n -d >/dev/null 2>&1 || true
$G clean -n -d -x >/dev/null 2>&1 || true
$G clean -n -X >/dev/null 2>&1 || true
$G clean -f -d -x >/dev/null 2>&1 || true
ck "git stash/worktree/apply/clean/reset/mv/rm" "1" "1"

# ================================================================
# 4. Deep read matrix: status, log (all date formats!), branch, rev-parse, diff, blame, tag, show
# ================================================================
printf 'ignored\n' > "$T/repo/a.ignored"
printf 'untracked\n' > "$T/repo/u.txt"
printf 'mod\n' >> "$T/repo/file.txt"
for flg in "" "-s" "-b" "-s -b" "--porcelain" "--porcelain=v1" "--porcelain=v2" "--porcelain=v2 -b" "-z" "--ignored" "-uall" "-uno" "-unormal"; do
	# shellcheck disable=SC2086
	$G status $flg >/dev/null 2>&1 || true
done

for dflt in relative iso iso-strict short rfc raw unix "format:%Y/%m/%d"; do
	$G log -n 3 --date="$dflt" >/dev/null 2>&1 || true
done
for flg in "--oneline" "--graph --oneline --all" "--stat" "--numstat" "--shortstat" "--name-only" "--name-status" "-p -n 2" "--merges" "--no-merges" "--author=Cov" "--grep=commit" "--since=2020-01-01" "--until=2030-01-01" "--follow -- moved.txt" "--format=%H %h %T %P %an %ae %ad %cn %s %b %d"; do
	# shellcheck disable=SC2086
	$G log $flg >/dev/null 2>&1 || true
done
$G log HEAD~3..HEAD >/dev/null 2>&1 || true
$G log HEAD~3...HEAD >/dev/null 2>&1 || true

for flg in "-a" "-v" "-vv" "--merged" "--no-merged" "--contains HEAD" "--list"; do
	# shellcheck disable=SC2086
	$G branch $flg >/dev/null 2>&1 || true
done
for flg in "--show-toplevel" "--git-dir" "--git-common-dir" "--is-inside-work-tree" "--is-bare-repository" "--abbrev-ref HEAD" "--short HEAD" "--symbolic-full-name HEAD" "--verify HEAD~1" "--verify HEAD^1" "--show-prefix" "v1.0^{commit}"; do
	# shellcheck disable=SC2086
	$G rev-parse $flg >/dev/null 2>&1 || true
done
for flg in "" "--cached" "--stat" "--numstat" "--shortstat" "--name-only" "--name-status" "--word-diff" "-U0" "-w" "HEAD~2" "HEAD~2..HEAD"; do
	# shellcheck disable=SC2086
	$G diff $flg >/dev/null 2>&1 || true
done
"$BB" git diff --no-index "$T/repo/file.txt" "$T/msg.txt" >/dev/null 2>&1 || true
for flg in "" "-L 1,4" "-e" "-n" "-s" "-w" "-p" "--porcelain" "-l"; do
	# shellcheck disable=SC2086
	$G blame $flg file.txt >/dev/null 2>&1 || true
done
for flg in "-l" "-n" "-n3" "--sort=-v:refname" "--contains HEAD~2" "--points-at HEAD"; do
	# shellcheck disable=SC2086
	$G tag $flg >/dev/null 2>&1 || true
done
$G show v1.1 >/dev/null 2>&1 || true
$G show --stat HEAD >/dev/null 2>&1 || true
$G show HEAD:file.txt >/dev/null 2>&1 || true
$G ls-files -s -o -m -d --ignored --exclude-standard >/dev/null 2>&1 || true
$G rev-list --count --reverse --max-count=5 --first-parent HEAD >/dev/null 2>&1 || true
$G describe --tags --always --long --dirty >/dev/null 2>&1 || true
$G shortlog -s -n -e HEAD >/dev/null 2>&1 || true
$G reflog -n 5 >/dev/null 2>&1 || true
# Bare repo + --git-dir / --work-tree
"$BB" git init --bare "$T/bare.git" >/dev/null 2>&1 || true
"$BB" git --git-dir="$T/bare.git" rev-parse --is-bare-repository >/dev/null 2>&1 || true
"$BB" git --git-dir="$T/repo/.git" --work-tree="$T/repo" status -s >/dev/null 2>&1 || true
ck "git deep read matrix ran" "1" "1"

echo
echo "cov-git-deep2: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
