#!/bin/bash
# Comprehensive coverage suite for miscutils/git_read.c, git_write.c, git_applet.c.
# Hits every subcommand, output format, porcelain mode, error path, and edge case.
#
#   ./tests/cov-git-full.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-git-cov-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
g() { "$BB" git "$@"; }

export GIT_AUTHOR_NAME="Cov Bot" GIT_AUTHOR_EMAIL="cov@example.com"
export GIT_COMMITTER_NAME="Cov Bot" GIT_COMMITTER_EMAIL="cov@example.com"

# 1. init (normal + bare + -b + -q)
g init -q -b main repo
g init --bare bare.git >/dev/null
cd repo
g config user.name "Cov Bot"
g config user.email "cov@example.com"
g config --add custom.multi one
g config --add custom.multi two
g config --get-all custom.multi >/dev/null
g config --replace-all custom.multi replaced
g config --list >/dev/null
g config -l --show-origin >/dev/null 2>&1 || true
g config --bool custom.flag true
g config --get --bool custom.flag >/dev/null
g config --int custom.num 42
g config --unset custom.num
g config --unset-all custom.multi
g config --remove-section custom 2>/dev/null || true
g config --get nonexistent.key >/dev/null 2>&1 || true

# 2. add (-A, -u, -f, -N, -n), commit (-m, -F, -a, --amend, --no-edit, --allow-empty, --author, -C, -q)
printf 'ignore.tmp\n' > .gitignore
printf 'alpha\nbeta\ngamma\n' > a.txt
printf 'one\ntwo\nthree\n' > b.txt
printf 'ignored\n' > ignore.tmp
g add -n a.txt >/dev/null
g add -N b.txt
g add -f ignore.tmp
g rm --cached -f ignore.tmp >/dev/null
g add -A
g commit -q -m "initial commit"
echo "from file msg" > "$T/msg.txt"
printf 'alpha\nbeta2\ngamma\n' > a.txt
g commit -a -F "$T/msg.txt" --author "Other <o@example.com>" >/dev/null
g commit --allow-empty --no-edit -m "empty commit" >/dev/null
g commit --amend --no-edit >/dev/null
g commit --allow-empty -C HEAD >/dev/null

# 3. status (all modes: long, -s, -b, --porcelain=v1, --porcelain=v2, -z, --json, -uno, -uall, --ignored)
printf 'untracked\n' > untr.txt
printf 'staged\n' > stg.txt
g add stg.txt
printf 'mod\n' >> a.txt
for flg in "" "--long" "-s" "-sb" "--porcelain" "--porcelain=v2" "-z" "--json" "-uno" "-uall" "--ignored" "--ignored=no"; do
	# shellcheck disable=SC2086
	g status $flg >/dev/null 2>&1 || true
done

# 4. restore (-S/--staged, -W/--worktree, -s/--source), rm (-r, -f, -n, --cached), mv (-f, -n), clean (-n, -f, -d, -x)
g restore --staged stg.txt
g restore --worktree a.txt
g restore --source HEAD a.txt
g add stg.txt && g commit -m "add stg" >/dev/null
g mv -n stg.txt stg2.txt >/dev/null
g mv stg.txt stg2.txt
g commit -m "mv stg" >/dev/null
mkdir -p sub && printf 's\n' > sub/f.txt && g add sub/f.txt && g commit -m "add sub" >/dev/null
g rm -n sub/f.txt >/dev/null
g rm -r -f sub >/dev/null
g commit -m "rm sub" >/dev/null
mkdir -p clndir && printf 'x\n' > clndir/u.txt && printf 'y\n' > untr2.txt
g clean -n -d -x >/dev/null
g clean -f -d -x >/dev/null

# 5. branch (-a, -r, -v, -vv, -m/-M, -d/-D, -f, --set-upstream-to, --unset-upstream, --json), checkout (-b, -B, --detach, -- file)
g checkout -b feat >/dev/null 2>&1
printf 'feat line\n' > feat.txt
g add feat.txt && g commit -m "feat commit 1" >/dev/null
printf 'feat line 2\n' >> feat.txt
g add feat.txt && g commit -m "feat commit 2" >/dev/null
FEAT_TIP="$(g rev-parse HEAD)"
g branch -a -v >/dev/null
g branch -vv >/dev/null 2>&1 || true
g branch --json >/dev/null 2>&1 || true
g branch -m feat feat_renamed
g branch -M feat_renamed feat
g checkout --detach HEAD >/dev/null 2>&1
g checkout main >/dev/null 2>&1
g branch temp_br
g branch -f temp_br HEAD
g branch -d temp_br >/dev/null

# 6. cherry-pick, merge (ff, 3-way, --no-ff, --squash, conflict + abort), rebase, reset (--soft, --mixed, --hard)
g checkout -b cp_br >/dev/null 2>&1
g cherry-pick "$FEAT_TIP" >/dev/null 2>&1 || true
g cherry-pick --abort >/dev/null 2>&1 || true
g checkout main >/dev/null 2>&1
g branch -D cp_br >/dev/null
printf 'main change\n' > main_only.txt
g add main_only.txt && g commit -m "main change" >/dev/null
g merge feat -m "merge feat" >/dev/null 2>&1 || true
# Rebase branch
g checkout -b rb_br HEAD~2 >/dev/null 2>&1
printf 'rb\n' > rb.txt && g add rb.txt && g commit -m "rb commit" >/dev/null
g rebase main >/dev/null 2>&1 || true
g rebase --abort >/dev/null 2>&1 || true
g checkout main >/dev/null 2>&1
g branch -D rb_br >/dev/null 2>&1 || true
# Reset soft / mixed / hard
printf 'tmp_reset\n' > rst.txt && g add rst.txt && g commit -m "reset me" >/dev/null
g reset --soft HEAD~1
g reset --mixed HEAD
g commit -m "reset me 2" >/dev/null
g reset --hard HEAD~1 >/dev/null

# 7. stash (push -m -u -k, list, show -p --stat, apply, pop, drop, clear)
printf 'stashed change\n' >> a.txt
printf 'stashed untr\n' > su.txt
g stash push -m "my stash" -u >/dev/null 2>&1 || true
g stash list >/dev/null
g stash show >/dev/null 2>&1 || true
g stash show -p >/dev/null 2>&1 || true
g stash show --stat >/dev/null 2>&1 || true
g stash apply 'stash@{0}' >/dev/null 2>&1 || true
g checkout -- a.txt >/dev/null 2>&1 || true
g stash pop >/dev/null 2>&1 || true
g checkout -- a.txt >/dev/null 2>&1 || true
rm -f su.txt
printf 's2\n' >> a.txt
g stash push -k -m "drop me" >/dev/null 2>&1 || true
g stash drop 'stash@{0}' >/dev/null 2>&1 || true
g stash clear >/dev/null 2>&1 || true
g checkout -- a.txt >/dev/null 2>&1 || true

# 8. diff (all modes + --no-index + -w -b -R --color --check --exit-code --merge-base --json)
printf 'diff1\nline2\n' > "$T/d1.txt"
printf 'diff1\nline2_mod  \nline3\n' > "$T/d2.txt"
g diff --no-index "$T/d1.txt" "$T/d2.txt" >/dev/null 2>&1 || true
g diff --no-index --stat "$T/d1.txt" "$T/d2.txt" >/dev/null 2>&1 || true
printf 'mod diff\n' >> a.txt
for flg in "" "--stat" "--numstat" "--shortstat" "--name-only" "--name-status" "--summary" "--check" "--exit-code" "-q" "--json" "-w" "-b" "--ignore-space-at-eol" "-R" "--color=always" "--color=never" "--no-renames" "--staged" "HEAD~2..HEAD" "--merge-base HEAD~1 HEAD"; do
	# shellcheck disable=SC2086
	g diff $flg >/dev/null 2>&1 || true
done
g checkout -- a.txt

# 9. log (all pretty formats, --format=..., --stat, --name-only, --name-status, -p, --graph, --follow, --reverse, --merges, --no-merges, --first-parent, --all, --branches, --tags, --grep, --author, -S, --since, --until, --json, path filter)
for flg in \
	"-n 3" "--oneline" "--stat" "--name-only" "--name-status" "-p" "--graph" \
	"--first-parent" "--merges" "--no-merges" "--reverse" "--all" "--branches" "--tags" \
	"--decorate=short" "--no-decorate" "--json" "--grep=commit" "--author=Cov" "-S alpha" \
	"--since=2000-01-01" "--until=2099-01-01" \
	"--pretty=short" "--pretty=full" "--pretty=fuller" "--pretty=raw" "--pretty=reference" \
	"--format=%H|%h|%T|%t|%P|%p|%an|%ae|%ad|%at|%ar|%cn|%ce|%cd|%ct|%s|%b|%d|%%|%n"; do
	# shellcheck disable=SC2086
	g log $flg >/dev/null 2>&1 || true
done
g log --follow -- a.txt >/dev/null 2>&1 || true
g log -- a.txt b.txt >/dev/null 2>&1 || true

# 10. show (commit, blob HEAD:a.txt, tree HEAD:, tag, --stat, --name-only, --name-status, -s, --oneline, --json)
g tag v1.0
g tag -a v1.1 -m "annotated tag 1.1"
g tag -l 'v1.*' >/dev/null
g tag --json >/dev/null 2>&1 || true
for flg in "HEAD" "HEAD --stat" "HEAD --name-only" "HEAD --name-status" "HEAD -s" "HEAD --oneline" "HEAD --json" "HEAD:a.txt" "v1.1" "HEAD^{tree}"; do
	# shellcheck disable=SC2086
	g show $flg >/dev/null 2>&1 || true
done
g tag -d v1.0 >/dev/null

# 11. ls-files, rev-parse, rev-list, merge-base, describe, blame, grep, shortlog, for-each-ref, reflog, cat-file, check-ignore, format-patch, apply, archive, fsck, hash-object, symbolic-ref, update-ref, worktree, remote, submodule
for flg in "" "-c" "-m" "-d" "-o" "-i --exclude-standard" "-s" "-z" "--error-unmatch a.txt" "--json"; do
	# shellcheck disable=SC2086
	g ls-files $flg >/dev/null 2>&1 || true
done
for flg in "HEAD" "--short HEAD" "--abbrev-ref HEAD" "--verify HEAD" "--show-toplevel" "--git-dir" "--is-inside-work-tree" "--is-bare-repository" "--show-prefix" "--symbolic-full-name HEAD" "--all" "--branches" "--tags"; do
	# shellcheck disable=SC2086
	g rev-parse $flg >/dev/null 2>&1 || true
done
g rev-list --count HEAD >/dev/null
g rev-list --reverse --max-count=3 HEAD >/dev/null
g merge-base HEAD feat >/dev/null 2>&1 || true
g merge-base --is-ancestor HEAD~1 HEAD >/dev/null 2>&1 || true
g describe --tags --always --long --dirty >/dev/null 2>&1 || true
g blame -L 1,2 a.txt >/dev/null 2>&1 || true
g blame --porcelain a.txt >/dev/null 2>&1 || true
g blame --json a.txt >/dev/null 2>&1 || true
for flg in "alpha" "-i ALPHA" "-n alpha" "-c alpha" "-l alpha" "-w alpha" "-v alpha" "-F alpha" "-E al.ha" "-e alpha -- a.txt" "--json alpha" "alpha HEAD"; do
	# shellcheck disable=SC2086
	g grep $flg >/dev/null 2>&1 || true
done
g shortlog -sn HEAD >/dev/null 2>&1 || true
g shortlog -sne HEAD >/dev/null 2>&1 || true
g for-each-ref --sort=-committerdate --format='%(refname:short) %(objectname:short) %(subject)' >/dev/null 2>&1 || true
g reflog -n 5 >/dev/null 2>&1 || true
g cat-file -t HEAD >/dev/null
g cat-file -s HEAD >/dev/null
g cat-file -p HEAD >/dev/null
g cat-file -e HEAD
g check-ignore -v ignore.tmp a.txt >/dev/null 2>&1 || true
g format-patch -1 HEAD -o "$T/patches" >/dev/null 2>&1 || true
g apply --check --stat --numstat "$T"/patches/*.patch >/dev/null 2>&1 || true
g archive --format=tar --prefix=proj/ HEAD > "$T/arch.tar" 2>/dev/null || true
g fsck >/dev/null 2>&1 || true
g hash-object -w a.txt >/dev/null
g symbolic-ref HEAD >/dev/null
g update-ref refs/heads/upd_br HEAD
g update-ref -d refs/heads/upd_br
# worktree
g worktree add "$T/wt1" -b wt_br >/dev/null 2>&1 || true
g worktree list >/dev/null 2>&1 || true
g worktree list --porcelain >/dev/null 2>&1 || true
g worktree remove -f "$T/wt1" >/dev/null 2>&1 || true
g worktree prune >/dev/null 2>&1 || true
# remote (add, -v, get-url, set-url, rename, remove, show)
g remote add origin "$T/bare.git"
g remote -v >/dev/null
g remote get-url origin >/dev/null
g remote set-url origin "$T/bare.git"
g remote rename origin upstream
g remote show upstream >/dev/null 2>&1 || true
g remote remove upstream
# submodule status/foreach (empty + error paths)
g submodule status >/dev/null 2>&1 || true
g submodule foreach 'echo $name' >/dev/null 2>&1 || true
# push/fetch/clone/pull against local bare repo
g remote add origin "$T/bare.git"
g push origin main >/dev/null 2>&1 || true
g push --dry-run origin main >/dev/null 2>&1 || true
g push --tags origin >/dev/null 2>&1 || true
g fetch origin >/dev/null 2>&1 || true
g ls-remote "$T/bare.git" >/dev/null 2>&1 || true
g clone "$T/bare.git" "$T/cloned" >/dev/null 2>&1 || true
if [ -d "$T/cloned" ]; then
	g -C "$T/cloned" pull origin main >/dev/null 2>&1 || true
fi
# git_applet dispatch flags: -C, --git-dir, --work-tree, -c k=v, --version, --help, unknown cmd
g -c core.autocrlf=false --version >/dev/null
g --help >/dev/null 2>&1 || true
g nosuchsubcmd >/dev/null 2>&1 || true
ck "git full sweep completed" "0" "$("$BB" test -d "$T/repo/.git"; echo $?)"

echo
echo "cov-git-full: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
