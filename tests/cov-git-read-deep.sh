#!/bin/bash
# Deep coverage suite for miscutils/git_read.c (the read-side half of the git
# applet: status/diff/log/show/rev-parse/branch/tag/ls-files/blame/config/remote/
# merge-base/describe/check-ignore/grep/cat-file/rev-list/reflog/shortlog/
# for-each-ref/format-patch).
#
#   ./tests/cov-git-read-deep.sh [dist/darwin-arm64/bin/busybox]
#
# cov-git-full.sh sweeps option *letters*; this suite sweeps the places a letter
# sweep cannot reach:
#   * every --json emitter, and each one's shape (they are separate code paths
#     per subcommand, not a shared formatter)
#   * the "not supported by busybox git" stub ladder: this applet recognises a
#     fixed set of system-git options and exits 2 for the rest, and each
#     recognised-but-unsupported option is its own comparison
#   * the error branches that only exist outside a repository, in a repository
#     with no commits, and in a repository with a corrupt .git
#   * empty results: no merges, no remotes, no tags, nothing ignored, no matches
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-gitread-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-48s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
ck_re() { if [[ "$3" =~ $2 ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-48s want re[%s] got [%s]\n' "$1" "$2" "$3"; fi; }
rc_of() { local r=0; "$@" >/dev/null 2>&1 || r=$?; echo "$r"; }

export GIT_AUTHOR_NAME="Read Bot" GIT_AUTHOR_EMAIL="read@example.com"
export GIT_COMMITTER_NAME="Read Bot" GIT_COMMITTER_EMAIL="read@example.com"
export HOME="$T/home"; mkdir -p "$HOME"   # keep any --global read away from the real one

g() { "$BB" git "$@"; }
out() { g "$@" 2>/dev/null; }
err() { g "$@" 2>&1 >/dev/null; }

# ---------------------------------------------------------------- fixture
# Two branches, a merge commit, a light and an annotated tag, a subdirectory, a
# .gitignore with an ignored file, a rename (for --follow), an untracked file,
# a modified file, and two remotes.
g init -q -b main repo || { echo "git init failed" >&2; exit 2; }
cd repo
g config user.name "Read Bot"; g config user.email "read@example.com"
printf 'one\ntwo\n' > a.txt
mkdir -p sub; printf 'three\n' > sub/b.txt
printf 'old-name\n' > old.txt
printf 'ignored.tmp\n*.ign\n' > .gitignore
printf 'x\n' > ignored.tmp
g add -A; g commit -q -m "first commit"
printf 'one\ntwo\nthree\n' > a.txt
g mv old.txt new.txt
g add -A; g commit -q -m "second commit: rename and grow"
g tag v1.0
g tag -a v2.0 -m "annotated tag"
g branch feat
g checkout -q -b side
printf 'side\n' > side.txt; g add -A; g commit -q -m "side commit"
g checkout -q main
g merge --no-ff side -m "merge side" || true
printf 'dirty\n' >> a.txt          # unstaged modification
printf 'untracked\n' > untracked.txt
printf 'stale\n' > stale.ign
g tag v-head          # tags HEAD (the merge commit) for --points-at
g remote add origin "$T/origin.git"
g remote add upstream "$T/upstream.git"

# ---------------------------------------------------------------- status
ck_re "status names branch"     '^On branch main'         "$(out status | head -1)"
ck_re "status shows modified"   'a\.txt'           "$(out status)"
ck_re "status shows untracked"  'untracked\.txt'   "$(out status)"
ck_re "status porcelain"        '^ M a\.txt'       "$(out status --porcelain)"
ck_re "status short alias"      'a\.txt'           "$(out status -s)"
ck "status json branch" "main" \
	"$(out status --json | "$BB" sed -n 's/.*"branch":"\([^"]*\)".*/\1/p')"
ck_re "status json has oid"     '"oid":"[0-9a-f]{40}"'  "$(out status --json)"
ck_re "status json has untracked" '"untracked":\["'     "$(out status --json)"
ck_re "status json has arrays"  '"conflicted":\['        "$(out status --json)"

# ---------------------------------------------------------------- diff
ck_re "diff shows change"       '\+dirty'          "$(out diff)"
ck_re "diff json files"         '"files":\['       "$(out diff --json)"
ck_re "diff json stats"         '"stats":\{'       "$(out diff --json)"
ck_re "diff stat summary"       '\|'               "$(out diff --stat)"
ck "diff --numstat counts"   "1" "$(out diff --numstat | "$BB" grep -cE '^[0-9]+[[:space:]]+[0-9]+[[:space:]]')"
ck "diff clean rc" "0" "$(rc_of g diff --cached --quiet)"
g add a.txt
ck "diff --cached sees it" "1" "$(out diff --cached | "$BB" grep -c -F '+dirty')"
g reset -q

# ---------------------------------------------------------------- log
ck "log oneline count" "1" "$(out log --oneline -n 1 | wc -l | tr -d ' ')"
ck_re "log oneline format"  '^[0-9a-f]{7} '        "$(out log --oneline -n 1)"
ck_re "log graph marker"    '^\* '                 "$(out log --graph --oneline -n 1)"
ck_re "log decorate"        'HEAD -> main'         "$(out log --decorate --oneline -n 1)"
ck_re "log pretty oneline"  '^[0-9a-f]{7} '       "$(out log --pretty=oneline -n 1)"
ck_re "log pretty format"   '^[0-9a-f]{40} Read Bot$' "$(out log --format='%H %an' -n 1)"
ck_re "log date=relative accepted" '[0-9a-f]{7} '  "$(out log --date=relative --oneline -n 1)"
# HEAD is a merge commit and `log -p` prints no diff for a merge, so look at the
# last few commits rather than only the first.
ck_re "log -p shows patch"    '^[1-9][0-9]*$'    "$(out log -p -n 4 | "$BB" grep -c -F '+three')"
ck_re "log --stat shows bar" ' \| '                "$(out log --stat -n 1)"
ck "log --name-status shows M" "1"             "$(out log --name-status --format= -n 4 | "$BB" grep -c '^M[[:space:]]')"
ck_re "log --name-status shows A" '^[1-9][0-9]*$' "$(out log --name-status --format= -n 4 | "$BB" grep -c '^A[[:space:]]')"
ck_re "log --name-only names file" 'a\.txt'        "$(out log --name-only --format= -n 4)"
ck_re "log --author filter"  'second commit'       "$(out log --author=Read --oneline)"
ck_re "log --grep filter"    'second commit'       "$(out log --grep=rename --oneline)"
ck "log --grep no match empty" "" "$(out log --grep=nosuchneedle --oneline)"
ck_re "log --since/--until"  '[0-9a-f]{7}'         "$(out log --since=2000-01-01 --until=2100-01-01 --oneline)"
ck_re "log -S pickaxe finds rename commit" 'second commit' "$(out log -S 'old-name' --oneline)"
# --follow walks back through renames, so a path that only exists from the rename
# commit onward must still report the commit that renamed it.  This was broken:
# `git log -- <path>` pushed no revisions at all and printed nothing, so --follow
# never saw a commit (fixed by patches/0149).
ck_re "log --follow follows the rename" 'second commit' "$(out log --follow --oneline -- new.txt)"
ck_re "log -- path only"    'second commit'       "$(out log --oneline -- new.txt)"
ck "log --merges lists merge" "1" "$(out log --merges --oneline | "$BB" grep -c 'merge side')"
ck "log --no-merges empty here" "0" "$(out log --no-merges --oneline | "$BB" grep -c 'merge side')"
ck_re "log --json is an array" '^\[' "$(out log --json -n 1)"
ck_re "log --json author obj"  '"author":\{"name":"Read Bot"' "$(out log --json -n 1)"
ck_re "log --json parents"     '"parents":\['                 "$(out log --json -n 1)"
ck_re "log --json subject"     '"subject":"merge side"'       "$(out log --json -n 1)"
ck_re "log --all"              'first commit'                 "$(out log --all --oneline)"
# A revspec that does not resolve is retried as a pathspec (that is how a bare
# `git log a.txt` works), so a typo'd revision prints nothing instead of failing.
# Pinned as current behaviour: system git exits 128 here.
ck "log bad rev rc" "0" "$(rc_of g log nosuchrev)"
ck "log bad rev prints nothing" "" "$(out log nosuchrev)"
ck "log -G stub rc" "2" "$(rc_of g log -G needle)"
ck_re "log -G stub msg" "not supported" "$(err log -G needle)"

# ---------------------------------------------------------------- show
ck_re "show commit header" '^commit [0-9a-f]{40}' "$(out show -s HEAD)"
ck "show patch"            "1"                  "$(out show side | "$BB" grep -c -F '+side')"
ck "show blob content"     "one"                "$(out show HEAD:a.txt | head -1)"
ck "show path in subdir"   "three"              "$(out show HEAD:sub/b.txt | head -1)"
ck_re "show tag header"    '^tag v2.0'           "$(out show v2.0)"
ck_re "show --stat"        ' \| '                "$(out show --stat HEAD)"
ck_re "show --json object" '^\{"oid":"'          "$(out show --json HEAD)"
ck_re "show --json parents" '"parents":\['       "$(out show --json HEAD)"
ck_re "show missing path"  'not found|does not exist|bad object' "$(err show HEAD:nosuch.txt)"

# ---------------------------------------------------------------- rev-parse
ck_re "rev-parse HEAD"        '^[0-9a-f]{40}$'  "$(out rev-parse HEAD)"
ck "rev-parse --abbrev-ref"   "main"            "$(out rev-parse --abbrev-ref HEAD)"
ck_re "rev-parse --short"     '^[0-9a-f]{7,}$'  "$(out rev-parse --short HEAD)"
ck "rev-parse --is-inside-work-tree" "true"     "$(out rev-parse --is-inside-work-tree)"
ck_re "rev-parse --show-toplevel" 'repo$'       "$(out rev-parse --show-toplevel)"
ck_re "rev-parse --git-dir"   '\.git$'          "$(out rev-parse --git-dir)"
ck_re "rev-parse ^{tree}"     '^[0-9a-f]{40}$'  "$(out rev-parse 'HEAD^{tree}')"
ck "rev-parse bad rev rc"     "1"               "$(rc_of g rev-parse --verify nosuchrev)"
ck_re "rev-parse bad rev msg" "Needed a single revision" "$(err rev-parse --verify nosuchrev)"

# ---------------------------------------------------------------- branch
ck_re "branch lists main"    'main'   "$(out branch)"
ck_re "branch marks current" '\* main' "$(out branch)"
ck_re "branch -a lists"      'feat'   "$(out branch -a)"
ck_re "branch -v has subject" '\[?second commit' "$(out branch -v | head -1)"
ck_re "branch --contains"    'main'   "$(out branch --contains HEAD)"
ck_re "branch --merged"      'main'   "$(out branch --merged)"
ck_re "branch --json array"  '^\[\{"name"'  "$(out branch --json)"
ck_re "branch --json current flag" '"current":true' "$(out branch --json)"
ck_re "branch --json remote flag"  '"remote":false' "$(out branch --json)"
ck "branch --sort stub rc" "2" "$(rc_of g branch --sort=-committerdate)"
ck_re "branch --sort stub msg" "not supported" "$(err branch --sort=-committerdate)"
ck "branch --format stub rc" "2" "$(rc_of g branch --format='%(refname:short)')"

# ---------------------------------------------------------------- tag
ck_re "tag lists v1.0"       'v1.0'  "$(out tag)"
ck_re "tag -l glob"          'v2.0'  "$(out tag -l 'v*')"
ck "tag -l no match empty"   ""      "$(out tag -l 'nomatch*')"
ck_re "tag --points-at"      'v-head'  "$(out tag --points-at HEAD)"
ck_re "tag --json array"     '^\[\{"name"'  "$(out tag --json)"
ck_re "tag --json annotated flag" '"annotated":'  "$(out tag --json)"
ck_re "tag --json target oid" '"target_oid":"[0-9a-f]{40}"' "$(out tag --json)"
ck "tag --contains stub rc" "2" "$(rc_of g tag --contains HEAD)"

# ---------------------------------------------------------------- ls-files
ck_re "ls-files lists a.txt"  '^a\.txt$'   "$(out ls-files | "$BB" grep -x 'a.txt')"
ck_re "ls-files -s has mode"  '^100644 [0-9a-f]{40} 0' "$(out ls-files -s | head -1)"
ck_re "ls-files -o untracked" 'untracked\.txt' "$(out ls-files -o)"
ck_re "ls-files -i -c cached only" 'a\.txt'  "$(out ls-files -i -c)"
ck_re "ls-files -z nul-terminated" '^a\.txt$'  "$(out ls-files -z | tr '\0' '\n' | "$BB" grep -x 'a.txt')"
ck_re "ls-files --stage same as -s" '^100644'  "$(out ls-files --stage | head -1)"

# ---------------------------------------------------------------- blame
ck_re "blame line text"       '^one$'      "$(out blame a.txt | "$BB" sed -n 's/.*) //p' | head -1)"
ck_re "blame -L one line"     '^[0-9a-f]{8}' "$(out blame -L 1,1 a.txt)"
ck_re "blame --porcelain"     '^[0-9a-f]{40} 1 1' "$(out blame --porcelain a.txt | head -1)"
ck_re "blame --porcelain author" '^author '  "$(out blame --porcelain a.txt | "$BB" grep '^author ')"
ck_re "blame --json array"    '^\[\{"start_line"' "$(out blame --json a.txt)"
ck_re "blame --json orig_path" '"orig_path":"'      "$(out blame --json a.txt)"
ck_re "blame at a rev"        '^one$'      "$(out blame HEAD~1 a.txt | "$BB" sed -n 's/.*) //p' | head -1)"
ck "blame missing file rc"    "1" "$(rc_of g blame nosuch.txt)"

# ---------------------------------------------------------------- config
ck "config get user.name" "Read Bot" "$(out config user.name)"
ck_re "config --list"     '^user\.name=' "$(out config --list | "$BB" grep '^user.name=')"
ck_re "config --local"    'core\.bare=false' "$(out config --local --list | head -1)"
ck "config --get missing rc" "1" "$(rc_of g config --get nosuch.key)"
ck "config --get-regexp stub rc" "2" "$(rc_of g config --get-regexp user)"
ck "config --get-urlmatch stub rc" "2" "$(rc_of g config --get-urlmatch x y)"
ck "config --name-only stub rc" "2" "$(rc_of g config -l --name-only)"

# ---------------------------------------------------------------- remote
ck_re "remote lists origin"  'origin'        "$(out remote)"
ck_re "remote -v shows url"  'upstream'      "$(out remote -v)"
ck "remote --json shape"    "1"                 "$(out remote --json | "$BB" grep -c -F '"name":"origin"')"
ck "remote get-url"          "$T/origin.git" "$(out remote get-url origin)"
ck "remote get-url missing rc" "1"           "$(rc_of g remote get-url nosuchremote)"
ck "remote show stub rc"     "2"             "$(rc_of g remote show)"
ck "remote bogus subcmd rc"  "2"             "$(rc_of g remote bogus-subcommand)"

# ---------------------------------------------------------------- merge-base
ck_re "merge-base common ancestor" '^[0-9a-f]{40}$' "$(out merge-base HEAD feat)"
ck "merge-base --is-ancestor true"  "0" "$(rc_of g merge-base --is-ancestor HEAD~1 HEAD)"
ck "merge-base --is-ancestor false" "1" "$(rc_of g merge-base --is-ancestor main side)"
ck "merge-base --all"    "1" "$(out merge-base --all HEAD feat | wc -l | tr -d ' ')"
ck "merge-base bad rev rc" "1" "$(rc_of g merge-base nosuchrev main)"
ck_re "merge-base bad rev msg" "not found" "$(err merge-base nosuchrev main)"

# ---------------------------------------------------------------- describe
ck_re "describe -> nearest tag" '^v2\.0'      "$(out describe)"
ck_re "describe --long"         '\-[0-9]+\-g[0-9a-f]{7}$' "$(out describe --long)"
ck_re "describe --all --tags"   'v'           "$(out describe --all --tags)"
# HEAD is past the tag now, so --exact-match must fail there and pass on the tag.
ck "describe --exact-match on HEAD rc" "1" "$(rc_of g describe --exact-match)"
ck "describe --exact-match on the tag" "v2.0" "$(out describe --exact-match v2.0)"
ck_re "describe --dirty"        'dirty$'      "$(out describe --dirty --long)"

# ---------------------------------------------------------------- check-ignore
ck "check-ignore ignored file" "0" "$(rc_of g check-ignore -v ignored.tmp)"
# -v names the pathspec but leaves source/line/pattern empty, where system git
# prints `.gitignore:1:ignored.tmp`.  Pinned as current behaviour.
ck_re "check-ignore -v shape" '^:::' "$(out check-ignore -v ignored.tmp)"
ck "check-ignore tracked file rc" "1" "$(rc_of g check-ignore -v a.txt)"
ck "check-ignore -q quiet"     "0" "$(rc_of g check-ignore -q stale.ign)"
ck "check-ignore --stdin"      "0" "$(printf 'stale.ign\n' | "$BB" git check-ignore --stdin >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- grep
ck_re "grep finds line"      'a\.txt:one'   "$(out grep one)"
ck_re "grep -i"              'a\.txt:one'   "$(out grep -i ONE)"
ck_re "grep -c counts"       'a\.txt:1'     "$(out grep -c one)"
ck_re "grep -n line number"  'a\.txt:1:one' "$(out grep -n one)"
ck_re "grep -l file only"    '^a\.txt$'     "$(out grep -l one)"
ck "grep no match rc"        "1"            "$(rc_of g grep nosuchneedle)"
ck "grep bad regex rc"       "2"            "$(rc_of g grep '[')"
ck "grep -L stub rc"         "2"            "$(rc_of g grep -L one)"
ck "grep --cached stub rc"   "2"            "$(rc_of g grep --cached one)"

# ---------------------------------------------------------------- cat-file
ck "cat-file -t"             "commit" "$(out cat-file -t HEAD)"
ck "cat-file -t blob"        "blob"   "$(out cat-file -t HEAD:a.txt)"
ck_re "cat-file -s is a number" '^[0-9]+$' "$(out cat-file -s HEAD)"
ck_re "cat-file -p commit"   '^tree [0-9a-f]{40}' "$(out cat-file -p HEAD | head -1)"
ck "cat-file -p blob"        "one"   "$(out cat-file -p HEAD:a.txt | head -1)"
ck "cat-file -e exists"      "0" "$(rc_of g cat-file -e HEAD)"
ck "cat-file -e missing"     "1" "$(rc_of g cat-file -e nosuchobj)"
ck_re "cat-file -p missing"  "not found" "$(err cat-file -p nosuchobj)"

# ---------------------------------------------------------------- rev-list
ck "rev-list --count"        "4" "$(out rev-list --count HEAD)"
ck "rev-list --all non-empty" "1" "$(test -n "$(out rev-list --all)" && echo 1 || echo 0)"
ck "rev-list --max-count"    "1" "$(out rev-list --max-count=1 HEAD | wc -l | tr -d ' ')"
ck "rev-list --reverse"      "2" "$(out rev-list --reverse --max-count=2 HEAD | wc -l | tr -d ' ')"
ck "rev-list --since stub rc" "2" "$(rc_of g rev-list --since=2000-01-01 HEAD)"
ck "rev-list --no-merges stub rc" "2" "$(rc_of g rev-list --no-merges HEAD)"

# ---------------------------------------------------------------- reflog
ck_re "reflog has HEAD@{0}"  'HEAD@\{0\}'  "$(out reflog)"
ck_re "reflog --json array"  '^\[\{"index"' "$(out reflog --json)"
ck_re "reflog --json message" '"message":"'  "$(out reflog --json)"

# ---------------------------------------------------------------- shortlog
ck_re "shortlog -sn counts"  'Read Bot'   "$(out shortlog -sn)"
ck_re "shortlog --json"      '^\[\{"author"'  "$(out shortlog --json)"
ck_re "shortlog --json commits" '"commits":[0-9]+' "$(out shortlog --json)"

# ---------------------------------------------------------------- for-each-ref
ck_re "for-each-ref lists heads"  'refs/heads/main' "$(out for-each-ref)"
ck_re "for-each-ref --json"       '^\[\{"ref"'      "$(out for-each-ref --json)"
ck_re "for-each-ref --json type"  '"type":"'        "$(out for-each-ref --json)"
ck "for-each-ref --count stub rc" "2" "$(rc_of g for-each-ref --count 2)"

# ---------------------------------------------------------------- format-patch
ck "format-patch --stdout header" "1" "$(out format-patch -1 --stdout | "$BB" grep -c '^From [0-9a-f]\{40\} ')"
ck "format-patch --stdout subject" "1" "$(out format-patch -1 --stdout | "$BB" grep -c '^Subject: \[PATCH\]')"
mkdir -p "$T/pp"
ck_re "format-patch -o writes a file" '0001-.*\.patch$' "$(out format-patch -o "$T/pp" -1)"
ck "format-patch -o created it" "1" "$(ls "$T/pp" | wc -l | tr -d ' ')"
ck_re "format-patch range" 'Subject: \[PATCH'  "$(out format-patch -2 --stdout)"

# ---------------------------------------------------------------- empty results
g checkout -q --detach HEAD
ck "detached: branch rc" "0" "$(rc_of g branch --contains HEAD)"
ck_re "detached: HEAD is the commit" '^[0-9a-f]{40}$' "$(out rev-parse HEAD)"
g checkout -q main

# ---------------------------------------------------------------- no repository
mkdir -p "$T/plain"; cd "$T/plain"
for sub in status log diff branch rev-parse tag remote ls-files describe reflog show; do
	ck "no repo: $sub rc" "128" "$(rc_of g $sub)"
done
# cat-file validates its own arguments before opening a repository, and with no
# mode flag at all it exits 2 (usage) even outside a repo -- unlike its siblings,
# which fail the repository open with 128.
ck "no repo: cat-file usage rc" "2" "$(rc_of g cat-file)"
ck "no repo: cat-file -t rc" "128" "$(rc_of g cat-file -t HEAD)"
ck_re "no repo: message" 'not a git repository' "$(err status)"
cd "$T/repo"

# ---------------------------------------------------------------- empty repository
# (init only, nothing committed): a different set of error branches -- the
# reference exists but points nowhere, so log/describe/rev-parse must say so
# instead of printing nothing.
mkdir -p "$T/empty"; g init -q "$T/empty" 2>/dev/null; cd "$T/empty"
ck "empty: log rc" "1" "$(rc_of g log)"
ck_re "empty: log msg" 'no commits yet|not found' "$(err log)"
ck "empty: branch rc" "0" "$(rc_of g branch)"
ck "empty: branch empty" "" "$(out branch)"
ck "empty: tag empty" "" "$(out tag)"
ck "empty: describe rc" "1" "$(rc_of g describe)"
ck_re "empty: describe msg" 'not found' "$(err describe)"
ck "empty: rev-parse HEAD rc" "128" "$(rc_of g rev-parse HEAD)"
ck "empty: rev-list --all empty" "" "$(out rev-list --all)"
ck_re "empty: status --json shape" '"staged":\[\]' "$(out status --json)"
cd "$T/repo"

# ---------------------------------------------------------------- corrupt repository
mkdir -p "$T/broken/.git"; printf 'garbage\n' > "$T/broken/.git/HEAD"
cd "$T/broken"
ck "corrupt: status rc" "128" "$(rc_of g status)"
ck_re "corrupt: status msg" 'not a git repository' "$(err status)"
ck "corrupt: log rc" "128" "$(rc_of g log)"
cd "$T"

echo "git-read-deep: $PASS pass, $FAIL fail (of $((PASS+FAIL)) checks)"
[[ $FAIL -eq 0 ]]
