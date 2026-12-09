#!/bin/bash
# Deterministic cross-platform parity probe for `busybox git` & `bb.git`.
# Run on both Darwin and Linux, then `diff -u` the outputs to verify
# identical CLI, --json, plumbing, and Lua behavior across platforms.
set -euo pipefail

BB="${1:?usage: git-cross-platform.sh /path/to/busybox}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export GIT_AUTHOR_NAME="Parity Bot"
export GIT_AUTHOR_EMAIL="bot@example.com"
export GIT_COMMITTER_NAME="Parity Bot"
export GIT_COMMITTER_EMAIL="bot@example.com"
export TZ=UTC

# Fixed timestamps via git commit-tree isn't needed for structural checks;
# we normalize volatile timestamps/temp paths so outputs are 100% comparable.
norm() {
	sed -E \
		-e "s#${TMP}#<TMP>#g" \
		-e 's#\(20[0-9]{2}-[0-9]{2}-[0-9]{2} [0-9:]{8} [A-Z]+\)#(<BUILD_TS>)#g' \
		-e 's#[0-9a-f]{40}#<OID40>#g' \
		-e 's#-g[0-9a-f]{7,8}#-g<OID7>#g' \
		-e 's#(^|[ (\t"'\''])[0-9a-f]{7,8}([ )\t"'\'':]|$)#\1<OID7>\2#g' \
		-e 's#"time":[0-9]+#"time":<TS>#g' \
		-e 's#20[0-9]{2}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2} [+-][0-9]{4}#<DATE>#g' \
		-e 's#(Mon|Tue|Wed|Thu|Fri|Sat|Sun) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [0-9 ]{1,2} [0-9:]{8} 20[0-9]{2} [+-][0-9]{4}#<DATE>#g' \
		-e 's#author-time [0-9]+#author-time <TS>#g'
}

echo "=== version ==="
"$BB" git --version

echo "=== help ==="
"$BB" git --help 2>&1 || true

R="$TMP/repo"
"$BB" git init -q -b main "$R"
"$BB" git -C "$R" config user.name "Parity Bot"
"$BB" git -C "$R" config user.email "bot@example.com"
printf 'one\ntwo\nthree\n' > "$R/a.txt"
printf '*.log\n' > "$R/.gitignore"
"$BB" git -C "$R" add -A
"$BB" git -C "$R" commit -q -m "first commit"
"$BB" git -C "$R" tag v0.1.0
"$BB" git -C "$R" tag -a v0.2.0 -m "annotated tag"

"$BB" git -C "$R" checkout -q -b feat
printf 'one\nTWO\nthree\n' > "$R/a.txt"
printf 'feat line\n' > "$R/f.txt"
"$BB" git -C "$R" add -A
"$BB" git -C "$R" commit -q -m "feat commit"

"$BB" git -C "$R" switch -q main
printf 'main line\n' > "$R/m.txt"
"$BB" git -C "$R" add m.txt
"$BB" git -C "$R" commit -q -m "main commit"

printf 'staged\n' > "$R/s.txt"
"$BB" git -C "$R" add s.txt
printf 'dirty\n' >> "$R/m.txt"
printf 'untracked\n' > "$R/u.txt"
printf 'ign\n' > "$R/x.log"

{
	echo "=== status --porcelain ==="
	"$BB" git -C "$R" status --porcelain
	echo "=== status --json ==="
	"$BB" git -C "$R" status --json
	echo "=== diff --name-status ==="
	"$BB" git -C "$R" diff --name-status
	echo "=== diff --staged --numstat ==="
	"$BB" git -C "$R" diff --staged --numstat
	echo "=== diff --json ==="
	"$BB" git -C "$R" diff --json
	echo "=== diff main..feat --name-status ==="
	"$BB" git -C "$R" diff main..feat --name-status
	echo "=== log --oneline --decorate ==="
	"$BB" git -C "$R" log --oneline --decorate
	echo "=== log --json ==="
	"$BB" git -C "$R" log --json
	echo "=== log -S feat ==="
	"$BB" git -C "$R" log --all -S "feat line" --oneline
	echo "=== show HEAD:a.txt ==="
	"$BB" git -C "$R" show HEAD:a.txt
	echo "=== rev-parse ==="
	"$BB" git -C "$R" rev-parse --abbrev-ref HEAD --is-inside-work-tree --is-bare-repository
	echo "=== branch -v ==="
	"$BB" git -C "$R" branch -v
	echo "=== tag --sort=-v:refname ==="
	"$BB" git -C "$R" tag --sort=-v:refname
	echo "=== ls-files ==="
	"$BB" git -C "$R" ls-files
	echo "=== blame --porcelain a.txt ==="
	"$BB" git -C "$R" blame --porcelain a.txt
	echo "=== describe --tags ==="
	"$BB" git -C "$R" describe --tags
	echo "=== check-ignore x.log ==="
	"$BB" git -C "$R" check-ignore x.log
	echo "=== grep -n line ==="
	"$BB" git -C "$R" grep -n line
	echo "=== cat-file -t HEAD ==="
	"$BB" git -C "$R" cat-file -t HEAD
	echo "=== rev-list --count HEAD ==="
	"$BB" git -C "$R" rev-list --count HEAD
	echo "=== shortlog -sn ==="
	"$BB" git -C "$R" shortlog -sn
	echo "=== for-each-ref ==="
	"$BB" git -C "$R" for-each-ref --format='%(refname:short) %(objecttype)'
	echo "=== symbolic-ref --short HEAD ==="
	"$BB" git -C "$R" symbolic-ref --short HEAD
	echo "=== hash-object --stdin ==="
	printf 'hello world\n' | "$BB" git hash-object --stdin
	echo "=== fsck ==="
	"$BB" git -C "$R" fsck --full && echo "FSCK_OK"
	echo "=== unsupported rc ==="
	set +e
	"$BB" git -C "$R" bisect start 2>&1; echo "rc=$?"
	set -e
	echo "=== lua bb.git ==="
	TEST_REPO="$R" "$BB" lua -e '
		local r = assert(bb.git_open(os.getenv("TEST_REPO")))
		local i = r:info()
		local st = r:status()
		local lg = r:log({limit=2})
		local df = r:diff({staged=true})
		print(i.branch, i.bare, #st.staged, #st.unstaged, #st.untracked, #lg, lg[1].subject, #df, df[1].status, r:is_ignored("x.log"), r:config_get("user.name"))
		r:close()
	'
} | norm
