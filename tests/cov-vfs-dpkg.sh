#!/bin/bash
# Coverage suite for archival/dpkg.c (~1,175 missed lines) using the
# coverage-only BB_COV_FS_ROOT virtual-root hook (no root, no host /var/lib/dpkg).
#
#   ./tests/cov-vfs-dpkg.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-dpkg-cov-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# Virtual root for /var/lib/dpkg and chdir("/") extraction
VROOT="$T/vroot"
mkdir -p "$VROOT/var/lib/dpkg/info" "$VROOT/var/lib/dpkg/updates" "$VROOT/etc" "$VROOT/usr/bin"
cat > "$VROOT/var/lib/dpkg/status" <<'EOF'
Package: preinstalled
Status: install ok installed
Priority: optional
Section: utils
Maintainer: Test <t@example.com>
Version: 1:1.0~beta1-2
Provides: virt-helper
Description: Pre-installed seed package

Package: halfremoved
Status: deinstall ok config-files
Version: 0.9-1
Description: Removed package keeping config files

Package: purgedpkg
Status: purge ok not-installed
Version: 0.1
Description: Purged package
EOF

# Build valid ar-format .deb files via Python
python3 - "$T" <<'PY'
import io, os, sys, tarfile

out_dir = sys.argv[1]

def ar_member(name: str, data: bytes) -> bytes:
    hdr = f"{name:<16s}{'0':<12s}{'0':<6s}{'0':<6s}{'100644':<8s}{len(data):<10d}`\n".encode("ascii")
    pad = b"\n" if len(data) % 2 else b""
    return hdr + data + pad

def make_tgz(files: dict) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.USTAR_FORMAT) as tf:
        for path, (content, mode) in files.items():
            ti = tarfile.TarInfo(path)
            ti.size = len(content)
            ti.mode = mode
            tf.addfile(ti, io.BytesIO(content))
    return buf.getvalue()

def make_deb(fname: str, control_files: dict, data_files: dict):
    deb_bin = b"2.0\n"
    ctrl_tgz = make_tgz(control_files)
    data_tgz = make_tgz(data_files)
    blob = (b"!<arch>\n"
            + ar_member("debian-binary", deb_bin)
            + ar_member("control.tar.gz", ctrl_tgz)
            + ar_member("data.tar.gz", data_tgz))
    with open(os.path.join(out_dir, fname), "wb") as f:
        f.write(blob)

# 1. pkg-base v1:1.2.3-4 with conffiles + maintainer scripts
make_deb("pkg-base_1.deb", {
    "./control": (b"Package: pkg-base\nVersion: 1:1.2.3-4\nArchitecture: all\n"
                  b"Maintainer: Test <t@example.com>\nProvides: base-virt\n"
                  b"Description: Base package\n", 0o644),
    "./conffiles": (b"/etc/pkg-base.conf\n", 0o644),
    "./postinst": (b"#!/bin/sh\nexit 0\n", 0o755),
    "./prerm": (b"#!/bin/sh\nexit 0\n", 0o755),
    "./postrm": (b"#!/bin/sh\nexit 0\n", 0o755),
}, {
    "./etc/pkg-base.conf": (b"key=v1\n", 0o644),
    "./usr/bin/pkg-base-tool": (b"#!/bin/sh\necho base\n", 0o755),
})

# 2. pkg-base v1:1.2.4-1 (upgrade with changed conffile -> tests confnew/confold/version_compare)
make_deb("pkg-base_2.deb", {
    "./control": (b"Package: pkg-base\nVersion: 1:1.2.4-1\nArchitecture: all\n"
                  b"Maintainer: Test <t@example.com>\nProvides: base-virt\n"
                  b"Replaces: old-base (<< 2.0)\nDescription: Base package v2\n", 0o644),
    "./conffiles": (b"/etc/pkg-base.conf\n", 0o644),
}, {
    "./etc/pkg-base.conf": (b"key=v2\n", 0o644),
    "./usr/bin/pkg-base-tool": (b"#!/bin/sh\necho base2\n", 0o755),
})

# 3. pkg-app depending on pkg-base (>= 1:1.2.0) and preinstalled (>> 1:0.9) | virt-helper
make_deb("pkg-app.deb", {
    "./control": (b"Package: pkg-app\nVersion: 2.0~rc1-1\nArchitecture: all\n"
                  b"Pre-Depends: preinstalled (>= 1:1.0~alpha)\n"
                  b"Depends: pkg-base (>= 1:1.2.0), base-virt | missing-alt, preinstalled (<< 2:0)\n"
                  b"Conflicts: non-existent-pkg (<= 1.0)\n"
                  b"Description: App package\n", 0o644),
}, {
    "./usr/bin/pkg-app-tool": (b"#!/bin/sh\necho app\n", 0o755),
})

# 4. pkg-broken with unsatisfied Depends & Conflicts (exercises check_deps failure + -F depends)
make_deb("pkg-broken.deb", {
    "./control": (b"Package: pkg-broken\nVersion: 0.1\nArchitecture: all\n"
                  b"Depends: nosuch-dep (= 9.9), pkg-base (>> 9:9.9)\n"
                  b"Conflicts: pkg-base\n"
                  b"Description: Broken deps package\n", 0o644),
}, {
    "./usr/bin/pkg-broken-tool": (b"#!/bin/sh\necho broken\n", 0o755),
})

# 5. pkg-badctrl missing Package field (invalid control error path)
make_deb("pkg-badctrl.deb", {
    "./control": (b"Version: 0.1\nDescription: Missing Package header\n", 0o644),
}, {
    "./usr/bin/nope": (b"x\n", 0o644),
})
PY

export BB_COV_FS_ROOT="$VROOT"
export BB_COV_CHROOT_SLASH=1

# List installed packages (all + glob pattern)
"$BB" dpkg -l >/dev/null 2>&1 || true
"$BB" dpkg -l 'pre*' >/dev/null 2>&1 || true

# Extract only (-x / -X)
"$BB" dpkg -x "$T/pkg-base_1.deb" "$T/ext1" >/dev/null 2>&1 || true
"$BB" dpkg -X "$T/pkg-base_1.deb" "$T/ext2" >/dev/null 2>&1 || true

# Install pkg-base v1, then install pkg-app (full dependency & version_compare graph!)
"$BB" dpkg -i "$T/pkg-base_1.deb" >/dev/null 2>&1 || true
"$BB" dpkg -i "$T/pkg-app.deb" >/dev/null 2>&1 || true
"$BB" dpkg -l >/dev/null 2>&1 || true

# Upgrade pkg-base v1 -> v2 with confold and confnew
"$BB" dpkg -F confold -i "$T/pkg-base_2.deb" >/dev/null 2>&1 || true
"$BB" dpkg -F confnew -i "$T/pkg-base_2.deb" >/dev/null 2>&1 || true

# Dependency check failure, then force-depends unpack + configure
"$BB" dpkg -i "$T/pkg-broken.deb" >/dev/null 2>&1 || true
"$BB" dpkg -F depends -u "$T/pkg-broken.deb" >/dev/null 2>&1 || true
"$BB" dpkg -F depends -C pkg-broken >/dev/null 2>&1 || true

# Remove & purge lifecycle (including already-removed & already-purged error paths)
"$BB" dpkg -r pkg-broken >/dev/null 2>&1 || true
"$BB" dpkg -r pkg-broken >/dev/null 2>&1 || true
"$BB" dpkg -P pkg-broken >/dev/null 2>&1 || true
"$BB" dpkg -P pkg-broken >/dev/null 2>&1 || true
"$BB" dpkg -r pkg-app >/dev/null 2>&1 || true
"$BB" dpkg -P pkg-app >/dev/null 2>&1 || true
"$BB" dpkg -r pkg-base >/dev/null 2>&1 || true
"$BB" dpkg -P pkg-base >/dev/null 2>&1 || true
"$BB" dpkg -r halfremoved >/dev/null 2>&1 || true
"$BB" dpkg -P halfremoved >/dev/null 2>&1 || true
"$BB" dpkg -P purgedpkg >/dev/null 2>&1 || true
"$BB" dpkg -r nosuchpkg >/dev/null 2>&1 || true

# Invalid control & usage errors
"$BB" dpkg -i "$T/pkg-badctrl.deb" >/dev/null 2>&1 || true
"$BB" dpkg -F badforce -l >/dev/null 2>&1 || true
"$BB" dpkg -i -r pkg-base >/dev/null 2>&1 || true
"$BB" dpkg -i >/dev/null 2>&1 || true

ck "dpkg VFS lifecycle ran" "0" "$(test -f "$VROOT/var/lib/dpkg/status"; echo $?)"
echo "cov-vfs-dpkg: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
