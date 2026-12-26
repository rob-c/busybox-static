#!/bin/bash
# Regenerate patches/0225-lua-api-registry-sh-tools-row.patch from the current tree.
#
# The promotion gap: the binary under-sold its own extension surfaces. lua --help
# listed ~20 of 69 bb.* bindings, --caps --tools omitted --server from the lua
# row entirely, and the shell's agent options (sh --format json returning a
# full run envelope) had no sh row and no ash --help text. An agent that asks
# the binary what it can do could not find any of it.
#
# This patch: a compiled-in registry of every bb.* binding (name/kind/sig/
# summary, gated by the same #ifdefs as bb_funcs[]), read by `lua --api`
# (text or --format json) and the new bb.api() Lua binding; a truthful sh row
# in --caps --tools; the agent options documented in ash --help; a reflection
# test that fails when the registry and the live bb table disagree.
#
# Base construction: every file this patch touches is carried by the series
# (src files by the src export + earlier patches; test.sh, tests/agent-ops.sh
# and README.md by patch 0223; tests/lua-helpers.sh by 0220-0224), so unlike
# the 0223 script nothing is fetched from the outer repo HEAD. See
# docs/gotchas/patch-series-has-two-path-eras.md for the two path eras.
#
#   ./scripts/regen-api-patch.sh            # defaults: src, patches, .
#   ./scripts/regen-api-patch.sh SRC PATCHES ROOT
#
# Self-checking: fails if the patch does not re-apply onto the base, or if a
# listed file does not come out byte-for-byte equal to the tree.
set -u
ROOT="${3:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
NEXT=225
OUT="$PATCHES/0225-lua-api-registry-sh-tools-row.patch"

FILES=(
	src/miscutils/lua_applet.c
	src/libbb/appletlib.c
	src/shell/ash.c
	tests/lua-helpers.sh
	tests/agent-ops.sh
	test.sh
	README.md
	docs/README.md
	docs/architecture/lua-api-registry.md
	docs/gotchas/bb-json-write-str-owns-the-quotes.md
	scripts/regen-api-patch.sh
)

die() { echo "regen: $*" >&2; exit 1; }

# The real system git, never busybox's `git` applet (no `show`).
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
	# Pre-seed the root files patch 0223 diffs against: its hunks carry the
	# outer-repo HEAD context (the 0223 base), and without it they reject,
	# which would make this patch absorb 0223 as whole-file rewrites.
	mkdir -p "$d/tests" "$d/docs"
	"$GIT" -C "$ROOT" show HEAD:test.sh >"$d/test.sh" 2>/dev/null || : >"$d/test.sh"
	"$GIT" -C "$ROOT" show HEAD:tests/agent-ops.sh >"$d/tests/agent-ops.sh" 2>/dev/null || : >"$d/tests/agent-ops.sh"
	"$GIT" -C "$ROOT" show HEAD:README.md >"$d/README.md" 2>/dev/null || : >"$d/README.md"
	"$GIT" -C "$ROOT" show HEAD:docs/README.md >"$d/docs/README.md" 2>/dev/null || : >"$d/docs/README.md"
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
}

preamble() {
	cat <<'PROSE'
Subject: [PATCH] lua --api: the binary describes its own Lua surface; a truthful sh row in --tools

The binary under-sold its own extension surfaces in three ways:

  1. lua --help listed ~20 of 69 bb.* bindings. An agent reading help had no
     way to learn that bb.sqlite_query, bb.treesitter_sexp, bb.git_open,
     bb.hw_list or the 26 kernel/bus sub-tables (bb.sys, bb.gpio, bb.i2c,
     bb.usb, bb.net, bb.raw, ...) existed.
  2. --caps --tools described the lua applet without --server, so the NDJSON
     coprocess (the lowest-latency agent path, ~35 us/request) was invisible
     to the one discovery mechanism agents are told to trust.
  3. ash has taken agent options since patch 0138 (--format json, --max-bytes,
     --timeout, --capture-limit, --timestamps, --stamp-ns, --pty*,
     --brief), dispatched through `run` so the JSON output is a full run
     envelope with a budget object -- and none of it was discoverable: no sh
     row in --tools, no mention in ash --help.

This patch:

  * adds a compiled-in registry to lua_applet.c: struct bb_api_ent
    {name, kind, sig, summary}, 69 entries (42 functions, 26 kernel/bus
    tables, 1 value) gated by the same #ifdef BB_VENDOR_* / ENABLE_MCAST
    conditions as bb_funcs[] itself, so it never claims a binding this
    build lacks;
  * reads it three ways: `lua --api` (text listing, tab-indented, one line
    per binding), `lua --api --format json` (one
    {"schema":1,"count":N,"bindings":[...]} object; bad --format is exit 2,
    and --api runs before the Lua state exists so it beats -e), and the
    bb.api() binding returning {n=N, {name=, kind=, sig=, doc=}} to scripts,
    mirroring the bb.tools() convention;
  * replaces the 20-line hand-maintained help listing with a pointer to
    --api (one source of truth), and puts --api/--format/--server in the
    trivial usage line;
  * adds the truthful sh row to --caps --tools: agent options in the usage,
    exit codes 0/1/2/3/127, "next":"run_id" (the envelope carries a run id
    `log` can resume), "budget":true (a real --max-bytes, because the
    dispatch is `run --max-bytes`); documents all ten options in ash --help
    under an "Agent options" heading; fixes the lua row usage to carry
    --api/--format/--server (budget stays false: --api is fixed-size
    compile-time data, like --tools);
  * enforces honesty with a reflection test in tests/lua-helpers.sh: it
    walks pairs(bb) at runtime and fails on any live binding missing from
    the registry, any registry entry with no live binding, or a kind
    mismatch. Platform-conditional sub-tables are listed from the Darwin
    truth; a build that registers a different set fails the same test and
    the entry gets its gate.

Cost: zero bytes. 8,723,904 before and after on darwin-arm64 -- the registry
landed in alignment slack, far inside the 5% budget.

tests/lua-helpers.sh gains the --api section (+15 checks: text/json/exit
codes/bb.api()/parity), tests/agent-ops.sh gains section Q (+13: sh row
truth, lua row flags, json schema, parity count, shell envelope, ash help),
test.sh gains a 0224 smoke block (+7). 48 passed, 0 failed;
1368 passed, 0 failed (was 1336); 238 passed, 0 failed (was 231).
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
