#!/bin/bash
# tests/parity-prek.sh - the same repository, both binaries, compare the outcomes
#
# Command-name coverage (tests/subset-coverage.sh) says a verb exists. It says
# nothing about whether it *behaves* the same. This runs upstream `prek` and
# `busybox prek` over one fixture repo and compares: which hooks ran, which
# passed or failed, and the process exit status.
#
#   bash tests/parity-prek.sh [path/to/busybox]
#
# Upstream is looked up in $UPSTREAM_DIR (default ~/.pi/agent/bin). Without it
# the suite reports SKIP rather than a pass - "could not compare" is not parity.
set -u

BB="${1:-./build/darwin-arm64/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
UP="${UPSTREAM_DIR:-$HOME/.pi/agent/bin}/prek"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
if [ ! -x "$UP" ]; then
	echo "parity-prek: SKIP - no upstream prek at $UP"
	echo "parity-prek: 0 compared, 0 agreed, 0 differed, 1 skipped"
	exit 0
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/parity.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT

# Both binaries must see the same git, or the comparison measures the git applet
# rather than prek.  A shim puts this build's git first on PATH.
mkdir -p "$T/bin" && ln -sf "$BB" "$T/bin/git"
export PATH="$T/bin:$PATH"

pass=0 fail=0 skip=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'DIFFER %-52s upstream [%s] busybox [%s]\n' "$1" "$2" "$3"; fi; }

# one fixture, one hook set: a passing hook, a failing hook, and a filtering hook
mk() {
	mkdir -p "$1" && cd "$1" || exit 1
	git init -q . && git config user.email t@example.com && git config user.name t
	cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: passes
        name: passes
        entry: true
        language: system
        files: \.py$
      - id: fails
        name: fails
        entry: "false"
        language: system
        files: \.py$
        stages: [manual]
      - id: filtered
        name: filtered
        entry: true
        language: system
        files: \.rs$
EOF
	printf 'x = 1\n' > a.py
	printf 'y\n' > b.txt
	git add -A
	cd - >/dev/null || exit 1
}

# run one hook by id so a failing hook cannot mask the comparison of the others
for hook in passes filtered; do
	mk "$T/up-$hook"
	out_up="$(cd "$T/up-$hook" && "$UP" run "$hook" 2>&1)"; rc_up=$?
	mk "$T/bb-$hook"
	out_bb="$(cd "$T/bb-$hook" && "$BB" prek run "$hook" 2>&1)"; rc_bb=$?
	ck "$hook: exit status" "$rc_up" "$rc_bb"
	ck "$hook: reports the hook" "$(printf '%s' "$out_up" | grep -c "$hook")" \
		"$(printf '%s' "$out_bb" | grep -c "$hook")"
done

# a hook that fails must fail both, with the same status.  The fixture is built
# with that hook in place: appending to a finished YAML gives both binaries an
# invalid config, which tests the parser rather than the run.
mkfail() {
	mkdir -p "$1" && cd "$1" || exit 1
	git init -q . && git config user.email t@example.com && git config user.name t
	cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: really-fails
        name: really-fails
        entry: "false"
        language: system
        files: \.py$
EOF
	printf 'x = 1\n' > a.py
	git add -A
	cd - >/dev/null || exit 1
}
mkfail "$T/up-fail"
out_up="$(cd "$T/up-fail" && "$UP" run really-fails 2>&1)"; rc_up=$?
mkfail "$T/bb-fail"
out_bb="$(cd "$T/bb-fail" && "$BB" prek run really-fails 2>&1)"; rc_bb=$?
ck "failing hook: exit status" "$rc_up" "$rc_bb"

# validate-config must agree on a clean config
mk "$T/up-val"
rc_up=0; (cd "$T/up-val" && "$UP" validate-config >/dev/null 2>&1) || rc_up=$?
mk "$T/bb-val"
rc_bb=0; (cd "$T/bb-val" && "$BB" prek validate-config >/dev/null 2>&1) || rc_bb=$?
ck "validate-config: exit status" "$rc_up" "$rc_bb"

# --all-files, an exclude pattern, and pass_filenames: false are three contracts
# that decide which hook sees which file
mkfiles() {
	mkdir -p "$1" && cd "$1" || exit 1
	git init -q . && git config user.email t@example.com && git config user.name t
	cat > .pre-commit-config.yaml <<'EOF'
repos:
  - repo: local
    hooks:
      - id: excl
        name: excl
        entry: sh -c 'grep -l NEEDLE "$@" >/dev/null && exit 1 || exit 0' --
        language: system
        files: \.py$
        exclude: skipme\.py$
      - id: nofiles
        name: nofiles
        entry: "true"
        language: system
        files: \.py$
        pass_filenames: false
        always_run: true
EOF
	printf 'NEEDLE = 1\n' > a.py
	printf 'NEEDLE = 2\n' > skipme.py
	printf 'clean\n' > b.txt
	git add -A
	cd - >/dev/null || exit 1
}
mkfiles "$T/up-excl"; rc_up=0; (cd "$T/up-excl" && "$UP" run excl >/dev/null 2>&1) || rc_up=$?
mkfiles "$T/bb-excl"; rc_bb=0; (cd "$T/bb-excl" && "$BB" prek run excl >/dev/null 2>&1) || rc_bb=$?
ck "exclude: the excluded file does not fail the hook" "$rc_up" "$rc_bb"

mkfiles "$T/up-nofiles"; rc_up=0; (cd "$T/up-nofiles" && "$UP" run nofiles >/dev/null 2>&1) || rc_up=$?
mkfiles "$T/bb-nofiles"; rc_bb=0; (cd "$T/bb-nofiles" && "$BB" prek run nofiles >/dev/null 2>&1) || rc_bb=$?
ck "pass_filenames: false still runs" "$rc_up" "$rc_bb"

"$UP" run --all-files >/dev/null 2>&1; rc_up=$?
"$BB" prek run --all-files >/dev/null 2>&1; rc_bb=$?
ck "--all-files: exit" "$rc_up" "$rc_bb"

# both must list the same hook ids.  Upstream 0.6.2 has no `list --json`, so the
# comparison uses the plain listing on both sides and extracts ids generically.
mk "$T/up-list"
ids_up="$(cd "$T/up-list" && "$UP" list 2>/dev/null | grep -oE '\b(passes|fails|filtered)\b' | sort -u | tr '\n' ' ')"
mk "$T/bb-list"
ids_bb="$(cd "$T/bb-list" && "$BB" prek list 2>/dev/null | grep -oE '\b(passes|fails|filtered)\b' | sort -u | tr '\n' ' ')"
ck "list: same hook ids" "$ids_up" "$ids_bb"

printf '\nparity-prek: %d agreed, %d differed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
