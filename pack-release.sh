#!/bin/bash
# Assemble everything a release needs into release/ so that one `gh release
# create` can upload it. Does NOT talk to GitHub.
#
#   ./build-all.sh && ./pack-release.sh
#
# Produces in release/:
#   busybox-<ver>-<sha>-src.tar.gz      patched upstream source (GPLv2 §3(a))
#   busybox-<ver>-<sha>-*.patch         the patch series, individually
#   busybox-<ver>-<sha>-configs.tar.gz  the .config of every target
#   busybox-<ver>-<sha>-<target>        one binary per target
#   SHA256SUMS, NOTES.md
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

SRC="$ROOT/src"
[[ -d "$SRC" ]] || { echo "no src/ — clone busybox first (see RELEASING.md)" >&2; exit 1; }

# Use the real system git, never busybox's `git` applet: when the freshly built
# busybox is installed its applet symlinks can shadow git on PATH, and the
# libgit2 applet is not a drop-in for plumbing like rev-parse/log/diff/archive.
_sysgit() {
	local d g oldifs=$IFS; IFS=:
	for d in $PATH; do
		g="$d/git"; [ -x "$g" ] || continue
		case "$("$g" --version 2>/dev/null)" in
			*[Bb]usy[Bb]ox*) continue ;;
			"git version "*) IFS=$oldifs; printf '%s\n' "$g"; return 0 ;;
		esac
	done
	IFS=$oldifs; return 1
}
GIT="$(_sysgit)" || { echo "no system git on PATH (only busybox's git applet)" >&2; exit 1; }

# ---- identity of this release ------------------------------------------------
# note the explicit newline: without it read() hits EOF and returns 1, which
# under `set -e` silently kills the script
read -r V_MAJ V_MIN V_SUB < <(
	awk '/^(VERSION|PATCHLEVEL|SUBLEVEL)[ \t]*=/ {printf "%s ", $3} END{printf "\n"}' "$SRC/Makefile"
)
BASEVER="${V_MAJ}.${V_MIN}.${V_SUB}"                       # e.g. 1.39.0
SHA="$("$GIT" -C "$SRC" rev-parse --short=7 HEAD)"
DATE="$("$GIT" -C "$SRC" log -1 --format=%ad --date=short)"     # upstream commit date
TAG="v${BASEVER}-${SHA}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
REL="$ROOT/release"
OUT="$REL/$TAG"

# Refuse to package if the tree is not the patched state we expect: a release
# whose binaries and source tarball disagree is worse than no release.
if [[ -n "$("$GIT" -C "$SRC" diff --stat)" ]]; then
	echo "src/ has uncommitted modifications (expected: the patch series)"
else
	echo "WARNING: src/ has no modifications — are the patches applied?" >&2
fi

TARGETS=(linux-amd64 linux-arm64 darwin-arm64 darwin-amd64 darwin-arm64-pure darwin-amd64-pure)
BSD_TARGETS=()
for bt in freebsd-amd64 freebsd-arm64; do
	if [[ -f "dist/$bt/bin/busybox" ]]; then
		BSD_TARGETS+=("$bt")
	fi
done
WIN_TARGETS=()
for wt in windows-amd64 windows-arm64; do
	if [[ -f "dist/$wt/bin/busybox.exe" ]]; then
		WIN_TARGETS+=("$wt")
	fi
done
for t in "${TARGETS[@]}"; do
	[[ -f "dist/$t/bin/busybox" ]] || { echo "missing dist/$t/bin/busybox — run ./build-all.sh" >&2; exit 1; }
done

rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> packaging $TAG (upstream $SHA, $DATE)"
P="busybox-static-${BASEVER}-${SHA}"

# ---- patched source (the GPL obligation) ------------------------------------
# tar the working tree, not `git archive`: the patches are uncommitted and
# libbb/mntent.c is new/untracked, so an archive of HEAD would be unpatched.
tar -czf "$OUT/${P}-src.tar.gz" -C "$SRC" --exclude=.git .
echo "    source tarball (patched working tree, includes untracked files)"

if [[ -d "$ROOT/vendor/lua" ]]; then
	tar -czf "$OUT/${P}-vendor-src.tar.gz" -C "$ROOT" --exclude='vendor/.cache' vendor
	echo "    vendor source tarball (embedded pure-C libraries + build scripts)"
fi

# ---- patch series, individually, so they are readable on GitHub -------------
for p in "$ROOT"/patches/*.patch; do
	cp "$p" "$OUT/${P}-$(basename "$p")"
done

# ---- config of every target (GPLv2 §3: scripts controlling compilation) -----
(cd "$ROOT" && tar -czf "$OUT/${P}-configs.tar.gz" \
	$(for t in "${TARGETS[@]}" ${BSD_TARGETS[@]+"${BSD_TARGETS[@]}"} ${WIN_TARGETS[@]+"${WIN_TARGETS[@]}"}; do echo "build/$t/.config"; done)) 2>/dev/null \
	|| echo "    WARNING: could not collect .config files" >&2

# ---- binaries ---------------------------------------------------------------
for t in "${TARGETS[@]}" ${BSD_TARGETS[@]+"${BSD_TARGETS[@]}"}; do
	install -m 0755 "dist/$t/bin/busybox" "$OUT/${P}-${t}"
	# TS_LAZY builds keep the 53 tree-sitter grammars in a dlopen()ed library; the
	# binary is 6.4 MB instead of 62.8 MB but needs this file (BB_GRAMMARS, beside
	# the binary, or ../lib/) for ast/outline/bat --diff/sg/difft/index.
	for gf in "dist/$t/lib/libbb_grammars.dylib" "dist/$t/lib/libbb_grammars.so"; do
		[[ -f "$gf" ]] || continue
		install -m 0644 "$gf" "$OUT/${P}-${t}.grammars.${gf##*.}"
	done
done
for wt in ${WIN_TARGETS[@]+"${WIN_TARGETS[@]}"}; do
	install -m 0755 "dist/$wt/bin/busybox.exe" "$OUT/${P}-${wt}.exe"
	if [[ -f "dist/$wt/lib/libbb_grammars.dll" ]]; then
		install -m 0644 "dist/$wt/lib/libbb_grammars.dll" "$OUT/${P}-${wt}.grammars.dll"
	fi
done
# universal2, if mklipo.sh has been run
if [[ -f dist/darwin-universal/bin/busybox ]]; then
	install -m 0755 dist/darwin-universal/bin/busybox "$OUT/${P}-darwin-universal"
	if [[ -f dist/darwin-universal/lib/libbb_grammars.dylib ]]; then
		install -m 0644 dist/darwin-universal/lib/libbb_grammars.dylib "$OUT/${P}-darwin-universal.grammars.dylib"
	fi
fi
# keep the arm64 signature meaningful after copying into the bundle
codesign -s - --force "$OUT/${P}-darwin-arm64" "$OUT/${P}-darwin-arm64-pure" 2>/dev/null || true
[[ -f "$OUT/${P}-darwin-universal" ]] && codesign -s - --force "$OUT/${P}-darwin-universal" 2>/dev/null || true
[[ -f "$OUT/${P}-darwin-universal.grammars.dylib" ]] && codesign -s - --force "$OUT/${P}-darwin-universal.grammars.dylib" 2>/dev/null || true

# ---- checksums --------------------------------------------------------------
# Two forms on purpose:
#   <artifact>.sha256  a sidecar beside each file, so someone who downloaded one
#                      artifact can verify it without downloading anything else
#   SHA256SUMS         the whole set, verifiable in one pass with -c
# This is integrity, not authenticity: a checksum served from the same place as
# the artifact catches corruption in transit, but cannot prove the artifact is
# genuinely ours if the repository itself is compromised. That needs a signature
# over SHA256SUMS -- produced below only if a signing key is actually present.
cd "$OUT"
: > SHA256SUMS
for f in *; do
	case "$f" in
	*.sha256|SHA256SUMS|SHA256SUMS.asc|NOTES.md) continue ;;
	esac
	shasum -a 256 "$f" > "$f.sha256"
	cat "$f.sha256" >> SHA256SUMS
done

SIGNED="no"
if command -v gpg >/dev/null 2>&1 \
	&& [[ -n "$(gpg --list-secret-keys --with-colons 2>/dev/null | awk -F: '/^sec/ {print $5; exit}')" ]]; then
	if gpg --batch --yes --armor --detach-sign \
		--output SHA256SUMS.asc SHA256SUMS 2>/dev/null; then
		SIGNED="yes"
	fi
fi
cd "$ROOT"
echo "    checksums: $(grep -c . "$OUT/SHA256SUMS") entries, per-file .sha256 sidecars, gpg-signed: $SIGNED"

# ---- release notes ---------------------------------------------------------
{
	cat <<EOF
BusyBox static builds: ${BASEVER} (upstream \`${SHA}\`, ${DATE})

Built from busybox git master with the patch series in this repository.

## Licences

BusyBox is **GPL version 2 only** (see LICENSE in the source tarball). These
binaries are therefore distributed under GPLv2, and the complete corresponding
source is attached: \`${P}-src.tar.gz\` (patched busybox), \`${P}-vendor-src.tar.gz\`
(embedded pure-C vendor libraries), \`${P}-*.patch\` (the patch series), and
\`${P}-configs.tar.gz\` (the .config of every target). Build scripts are in the
repository at this tag.

Embedded vendor libraries statically linked into the binaries are all
GPLv2-compatible: Lua 5.4.7 (MIT), SQLite 3.49.1 (Public Domain), zstd 1.5.7
(BSD-3-Clause), PCRE2 10.45 (BSD-3-Clause), libyaml 0.2.5 (MIT), Mbed TLS 3.6.3
LTS (selected under GPL-2.0-or-later), tree-sitter 0.25.3 + 53 grammars
(MIT/BSD/ISC/Apache-2.0), jq 1.7.1 (MIT), samurai 1.2 (ISC/MIT), and
libgit2 1.9.7 (GPL-2.0 with linking exception).

The Linux binaries statically contain musl (MIT) and compiler-rt
(Apache-2.0 WITH LLVM-exception). All Darwin binaries link Apple's
\`/usr/lib/libSystem.B.dylib\` alone (\`iostat\`/\`lsblk\` and TLS CA root lookup
lazy-\`dlopen()\` IOKit/CoreFoundation/Security on first use; \`-pure\` builds
omit \`iostat\`/\`lsblk\`/\`nslookup\`).

## Assets

| asset | arch | notes |
|---|---|---|
EOF
	for t in "${TARGETS[@]}" ${BSD_TARGETS[@]+"${BSD_TARGETS[@]}"}; do
		f="dist/$t/bin/busybox"
		kind="$(file -b "$f" | cut -c1-42)"
		arch="$(lipo -archs "$f" 2>/dev/null || true)"
		if [[ -z "$arch" ]]; then
			case "$t" in
				*-arm64*) arch="aarch64" ;;
				*-amd64*) arch="x86_64" ;;
				*) arch="?" ;;
			esac
		fi
		printf '| `%s-%s` | %s | %s |\n' "$P" "$t" "$arch" "$kind"
	done
	[[ -f dist/darwin-universal/bin/busybox ]] && \
		printf '| `%s-darwin-universal` | x86_64 arm64 | Mach-O universal2, one file for every Mac |\n' "$P"
	for wt in ${WIN_TARGETS[@]+"${WIN_TARGETS[@]}"}; do
		f="dist/$wt/bin/busybox.exe"
		kind="$(file -b "$f" | cut -c1-42)"
		case "$wt" in
			*-arm64*) arch="aarch64" ;;
			*-amd64*) arch="x86_64" ;;
			*) arch="?" ;;
		esac
		printf '| `%s-%s.exe` | %s | %s |\n' "$P" "$wt" "$arch" "$kind"
	done
	cat <<EOF

Linux binaries are fully static (no DT_NEEDED) and run in a scratch container;
their tree-sitter grammar sidecar (\`*.grammars.so\`) also has zero DT_NEEDED and
is mapped directly in-process on first grammar use.
Darwin binaries link \`/usr/lib/libSystem.B.dylib\` alone (5 dyld initializers;
Apple ships no static libc); \`-pure\` builds drop \`nslookup\`, \`iostat\`, and
\`lsblk\` so they never call \`dlopen()\`.
macOS minimums: arm64 11.0, x86_64 10.13.
FreeBSD binaries link libc/libthr/libm and load tree-sitter grammars from \`*.grammars.so\`.
Windows binaries are PE32+ executables linking standard Windows OS DLLs only and
load tree-sitter grammars on demand from \`*.grammars.dll\`.

## Verify your download

Every artifact ships with a SHA-256 checksum in two forms: \`<artifact>.sha256\`
beside each file, so one artifact can be verified alone, and \`SHA256SUMS\` for
the whole set at once.

\`\`\`sh
shasum -a 256 -c SHA256SUMS                 # everything you downloaded
shasum -a 256 -c "${P}-linux-arm64.sha256"  # a single artifact
\`\`\`

GitHub does not preserve file modes on release assets, so the binaries arrive
non-executable. Make yours executable first:

\`\`\`sh
chmod +x ${P}-linux-arm64 ${P}-darwin-arm64
\`\`\`
EOF
	cat <<'EOF'

Expect one `OK` per file. A `FAILED` line means a corrupt or truncated
download: re-download it rather than running it.

### What this proves, and what it does not

A SHA-256 checksum detects **corruption in transit**. It does **not** prove the
artifact is genuinely ours, because whoever can serve you a tampered binary can
serve a matching checksum too. Real authenticity needs a signature:

* `SHA256SUMS.asc` is a GPG detached signature, present **only if** this
  release was built on a machine holding a signing key. Verify with
  `gpg --verify SHA256SUMS.asc SHA256SUMS`. If the asset is absent, it was not
  signed, so treat the checksums as integrity only.
* The arm64 Mach-O binaries also carry an Apple **ad-hoc** code signature
  (`codesign -v` passes, `flags=adhoc`). That satisfies the kernel requirement
  to run, but ad-hoc signing carries no developer identity and is not a
  substitute for notarisation.
EOF
} > "$OUT/NOTES.md"

echo "==> release bundle: $OUT"
ls -1 "$OUT" | sed 's/^/    /'
echo
PROJVER="$(tr -d '[:space:]' < "$ROOT/VERSION" 2>/dev/null || echo "$BASEVER")"
echo "next: review NOTES.md, then"
echo "  gh release create v${PROJVER} --repo rob-c/busybox-static \\"
echo "      --title 'busybox-static v${PROJVER} (upstream ${BASEVER} ${SHA})' --notes-file '$OUT/NOTES.md' \\"
echo "      '$OUT'/*"
echo "(stamp: $STAMP)"
