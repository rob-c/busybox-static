#!/bin/bash
# Regenerate patches/0223-agent-output-budget-ceiling.patch from the current tree.
#
# The agent-first audit found three contract gaps: applet budgets that existed
# but were not discoverable, a --caps --tools table claiming budgets and cursors
# that did not exist, and a check runner that silently skipped malformed table
# lines (garbage read as "status: ok, total: 0"). This patch closes them with
# one shared ceiling header, budget objects in every real-budget applet, a
# truthful tools table, a rebuilt check (preflight + report budget + --after
# cursor) and a search continuation cursor.
#
# Base construction follows the series' two path eras (see
# docs/gotchas/patch-series-has-two-path-eras.md): patches using a/src/...
# apply at the repo root, bare-path patches inside src/. Root files the patch
# touches (test.sh, tests/, README.md) come from the outer repo's HEAD, because
# no patch carries their pre-change state.
#
#   ./scripts/regen-budget-patch.sh            # defaults: src, patches, .
#   ./scripts/regen-budget-patch.sh SRC PATCHES ROOT
#
# Self-checking: fails if the patch does not re-apply onto the base, or if a
# listed file does not come out byte-for-byte equal to the tree.
set -u
ROOT="${3:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
NEXT=223
OUT="$PATCHES/0223-agent-output-budget-ceiling.patch"

FILES=(
	src/include/output_budget.h
	src/coreutils/peek.c
	src/coreutils/run.c
	src/editors/replace.c
	src/libbb/appletlib.c
	src/miscutils/check.c
	src/miscutils/search.c
	src/miscutils/files.c
	src/miscutils/brief.c
	src/miscutils/ast.c
	src/miscutils/job.c
	src/miscutils/sqlite_applet.c
	src/networking/http.c
	test.sh
	tests/agent-ops.sh
	README.md
	docs/architecture/output-budget-ceiling.md
	docs/gotchas/patch-series-has-two-path-eras.md
	scripts/regen-budget-patch.sh
)

die() { echo "regen: $*" >&2; exit 1; }

# The real system git, never busybox's `git` applet (no `show`, and its
# pathspec handling differs). Pick the first git whose --version is not
# busybox's; fail loudly if only the applet is present.
GIT=
_oldifs=$IFS; IFS=:
for _d in $PATH; do
	_g="$_d/git"
	[ -x "$_g" ] || continue
	case "$("$_g" --version 2>/dev/null)" in
		*[Bb]usy[Bb]ox*) continue ;;
		"git version "*) GIT="$_g"; break ;;
	esac
done
IFS=$_oldifs
[ -n "$GIT" ] || die "no system git on PATH (only busybox's git applet)"

[ -d "$SRC/.git" ] || die "src is not a git tree ($SRC)"
"$GIT" -C "$ROOT" rev-parse --verify HEAD >/dev/null 2>&1 || die "$ROOT is not a git tree"
for p in "$PATCHES"/0"$NEXT"-*.patch; do
	[ -e "$p" ] && [ "$p" != "$OUT" ] && die "$p already uses number $NEXT"
done

make_base() { # $1 = destination dir
	local d="$1" p n
	mkdir -p "$d/src"
	"$GIT" -C "$SRC" archive HEAD | tar -x -C "$d/src" || die "cannot export src HEAD"
	for p in "$PATCHES"/0*.patch; do
		n="$(basename "$p")"; n="${n%%-*}"
		[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
		if grep -q '^diff --git a/src/' "$p"; then
			# newer era: paths are repo-root-relative (a/src/..., a/tests/...)
			(cd "$d" && patch -f -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1)
		else
			# older era: paths are busybox-tree-relative (a/coreutils/...)
			(cd "$d/src" && patch -f -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1)
		fi
	done
	find "$d" -name '*.rej' -delete; find "$d" -name '*.orig' -delete
	# Root files this patch touches: their pre-change state lives in the outer
	# repo (no patch carries test.sh or tests/agent-ops.sh history).
	mkdir -p "$d/tests" "$d/docs/architecture" "$d/scripts"
	"$GIT" -C "$ROOT" show HEAD:test.sh >"$d/test.sh" 2>/dev/null || : >"$d/test.sh"
	"$GIT" -C "$ROOT" show HEAD:tests/agent-ops.sh >"$d/tests/agent-ops.sh" 2>/dev/null || : >"$d/tests/agent-ops.sh"
	"$GIT" -C "$ROOT" show HEAD:README.md >"$d/README.md" 2>/dev/null || : >"$d/README.md"
}

preamble() {
	cat <<'PROSE'
Subject: [PATCH] agent output contract: shared byte ceiling, budget objects, cursors, truthful --tools

The binary's agent contract had three gaps, found by running an agent-first
audit over every model-facing surface:

  1. Every budgeted applet had a -B-style flag, but nothing answered "what
     ceiling actually bounded this output?" -- a harness had to guess, and an
     operator had no way to cap a whole session.
  2. busybox --caps --tools advertised "budget":true for applets with no
     budget mechanism at all (outline, patchapply, bench, csv, index, box,
     rg, fd) and said nothing about which continuation cursor a tool accepts.
  3. check skipped malformed case-table lines silently, so a garbage table
     reported "status: ok, total: 0" and a hung agent never learned its
     fixture file was wrong.

This patch:

  * adds src/include/output_budget.h: bb_obudget_apply() computes
    min(flag_or_default, env) from BUSYBOX_MAX_OUTPUT_BYTES -- the env can
    lower any budget, never raise one, 0/unparseable is ignored -- and
    bb_obudget_json() prints "budget":{"bytes":N,"source":"env|flag|default"};
  * wires both into every applet with a real budget mechanism: peek (per-file
    footer + text budget=N), search, files, brief, http, sqlite (keeping its
    0-means-no-limit reading), ast, job status, run and log views (both
    --max-bytes parses), and replace (--max-diff-bytes);
  * rebuilds check to the contract: the table is validated whole before
    anything runs (INVALID_ARGUMENT with the 1-based line number), the report
    takes --max-output-bytes (upper-bound precheck per case, always at least
    one case shown, truncation reported as data with a next.after cursor),
    --after NAME resumes past a cursor without re-running earlier cases, and
    a cursor that no longer exists is STALE_INPUT (exit 1);
  * gives search the same resume discipline: a truncated report carries
    "next":{"path":...,"line":N} (text: next=--after PATH:LINE on stdout,
    replacing the bare stderr note), --after PATH:LINE skips whole files
    before the cursor without reading them, resumes above the cursor line in
    the cursor file, and a cursor naming a missing file is STALE_INPUT;
  * makes --caps --tools the truth table: each row gains the cursor kind it
    accepts (next: from_byte | after | after_path | run_id | none) and
    budget:true only where a real mechanism exists;
  * documents the ceiling in README.md and
    docs/architecture/output-budget-ceiling.md.

Applet footers keep their existing fields and cursor shapes byte-for-byte
("shown_bytes", "truncated", "next":{"from_byte":N}, "unprocessed"); the
budget object is additive at the end of each JSON envelope, so schema 1
consumers that ignore unknown fields keep working.

Note on the diff size: the series has two path eras and src is a shallow
clone of current upstream, so reconstruction of some earlier patches is
partial; for the files this patch lists, the diff carries whatever the base
was missing plus the changes above, which is what keeps base + series ==
tree true for these files (verified byte-for-byte by the regen script).

tests/agent-ops.sh section P (37 checks) and test.sh (+29 checks) cover the
ceiling semantics (caps a bigger flag, never raises, applies alone, junk
ignored), all three budget sources in JSON, the truthful tools rows,
check's preflight/truncate/resume/stale paths, and search's cursor
truncate/resume/stale paths. 1336 passed, 0 failed on darwin-arm64 (was
1299; test.sh 231, was 202). Size: measured against the pre-patch build of
the same tree, inside the 5% budget.
PROSE
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
make_base "$T"
cd "$T"
"$GIT" init -q; "$GIT" config user.email x@x; "$GIT" config user.name x
"$GIT" add -A; "$GIT" commit -qm base

# overlay the listed files whole
for f in "${FILES[@]}"; do
	[ -f "$ROOT/$f" ] || die "missing $ROOT/$f"
	mkdir -p "$(dirname "$f")"
	cp "$ROOT/$f" "$f"
done

# emit
"$GIT" add -A
{ preamble; echo; "$GIT" diff --cached; } > "$OUT"
touched="$(grep -E '^diff --git ' "$OUT" | sed -E 's#^diff --git a/([^ ]+) .*#\1#' | sort)"
extra="$(comm -23 <(echo "$touched") <(printf '%s\n' "${FILES[@]}" | sort))"
[ -z "$extra" ] || die "LEAK: patch touches unlisted files: $extra"
missing="$(comm -13 <(echo "$touched") <(printf '%s\n' "${FILES[@]}" | sort))"
[ -z "$missing" ] || die "HOLE: listed files with no diff hunks: $missing"

# self-check on a fresh base: whole files reproduce the tree byte-for-byte
V="$(mktemp -d)"
make_base "$V"
(
	cd "$V" || exit 1
	patch -f -p1 -N --no-backup-if-mismatch <"$OUT" >/dev/null || { echo "regen: patch does not apply onto base" >&2; exit 1; }
	for f in "${FILES[@]}"; do
		cmp -s "$f" "$ROOT/$f" || { echo "regen: reconstructed $f != tree" >&2; exit 1; }
	done
) || { rm -rf "$V"; die "verification failed"; }
rm -rf "$V"

echo "regen: wrote $OUT"
"$GIT" diff --cached --stat | sed 's/^/regen:   /'
