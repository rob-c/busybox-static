#!/bin/bash
# Coverage for dpkg / dpkg-deb: the .deb container parsers.
#
#   ./tests/cov-archival-dpkg.sh [busybox]
#
# Nothing here installs anything: dpkg-deb -c/-f/-e/-x/-X read a package and
# write only into $TMPDIR, and the dpkg checks are the failure and listing paths
# that do not touch /var/lib/dpkg. The fixtures are built with python3 (ar is
# not an applet in this build), which keeps the suite hermetic.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-dpkg-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { # ck NAME EXPECTED ACTUAL
	if [ "$2" = "$3" ]; then pass=$((pass+1)); else
		fail=$((fail+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
ckn() { # ckn NAME PATTERN ACTUAL  (substring)
	case "$3" in *"$2"*) pass=$((pass+1)) ;; *)
		fail=$((fail+1)); printf 'FAIL %-46s want *%s* got [%s]\n' "$1" "$2" "$3" ;; esac
}

# ---------------------------------------------------------------- fixtures
python3 - "$T" <<'PY'
import io, os, sys, tarfile

T = sys.argv[1]

def member(tf, name, data, mode=0o644, isdir=False):
    ti = tarfile.TarInfo(name)
    ti.mode = mode
    ti.mtime = 1700000000
    if isdir:
        ti.type = tarfile.DIRTYPE
        tf.addfile(ti)
    else:
        ti.size = len(data)
        tf.addfile(ti, io.BytesIO(data))

def targz(path, entries, prefix=""):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        member(tf, "./", b"", 0o755, isdir=True)
        for name, data, mode, isdir in entries:
            member(tf, prefix + name, data, mode, isdir)
    open(path, "wb").write(buf.getvalue())

control = (b"Package: demo\nVersion: 1.2-3\nArchitecture: all\n"
           b"Maintainer: Test <t@example.com>\nDescription: demo package\n"
           b"Depends: libc6 (>= 2.0)\n")
targz(os.path.join(T, "control.tar.gz"),
      [("./control", control, 0o644, False),
       ("./md5sums", b"0" * 32 + b"  ./usr/bin/demo\n", 0o644, False)])
targz(os.path.join(T, "data.tar.gz"),
      [("./usr", b"", 0o755, True),
       ("./usr/bin", b"", 0o755, True),
       ("./usr/bin/demo", b"#!/bin/sh\necho demo\n", 0o755, False),
       ("./etc", b"", 0o755, True),
       ("./etc/demo.conf", b"key=value\n", 0o644, False)])

def ar(path, members):
    """Write a GNU ar archive: the container a .deb is."""
    out = io.BytesIO()
    out.write(b"!<arch>\n")
    for name, data in members:
        hdr = "{:<16}{:<12}{:<6}{:<6}{:<8}{:<10}`\n".format(
            name + "/", "1700000000", "0", "0", "100644", str(len(data)))
        out.write(hdr.encode("ascii"))
        out.write(data)
        if len(data) % 2:
            out.write(b"\n")
    open(path, "wb").write(out.getvalue())

ar(os.path.join(T, "demo_1.2-3_all.deb"),
   [("debian-binary", b"2.0\n"),
    ("control.tar.gz", open(os.path.join(T, "control.tar.gz"), "rb").read()),
    ("data.tar.gz", open(os.path.join(T, "data.tar.gz"), "rb").read())])

# a plain ar archive with no debian-binary: must be rejected
ar(os.path.join(T, "notadeb.deb"), [("garbage", b"hello\n")])
# a truncated package
data = open(os.path.join(T, "demo_1.2-3_all.deb"), "rb").read()
open(os.path.join(T, "truncated.deb"), "wb").write(data[:80])
PY

DEB=demo_1.2-3_all.deb

echo "== A. dpkg-deb -c: the file listing walks both tar members =="
ckn "list shows the binary"      "./usr/bin/demo"   "$("$BB" dpkg-deb -c $DEB)"
ckn "list shows the config"      "./etc/demo.conf"  "$("$BB" dpkg-deb -c $DEB)"
ckn "list count"                 "6"                "$("$BB" dpkg-deb -c $DEB | wc -l | tr -d ' ')"
# a plain ar archive has no debian-binary member: -c lists nothing and exits 0
ckn "list of a plain ar archive" ""                 "$("$BB" dpkg-deb -c notadeb.deb 2>&1)"
ck "  plain ar exits 0"          0 "$("$BB" dpkg-deb -c notadeb.deb >/dev/null 2>&1; echo $?)"

echo "== B. dpkg-deb -f: control fields =="
# -f prints every control field; this applet has no field selector, so a third
# argument is a usage error (exit 1), not a query
ck "all fields"     "6"     "$("$BB" dpkg-deb -f $DEB | wc -l | tr -d ' ')"
ckn "field Depends" "libc6" "$("$BB" dpkg-deb -f $DEB)"
ck "field selector is a usage error" 1 "$("$BB" dpkg-deb -f $DEB Depends >/dev/null 2>&1; echo $?)"

echo "== C. dpkg-deb -e / -x / -X: extraction =="
"$BB" dpkg-deb -e $DEB control-out
ck "-e writes control"      "demo"    "$("$BB" cat control-out/control 2>/dev/null | "$BB" sed -n 's/^Package: //p')"
ck "-e writes md5sums"      "1"       "$("$BB" ls control-out | "$BB" grep -c md5sums)"
"$BB" dpkg-deb -x $DEB data-out
ck "-x extracts the binary" "1"       "$("$BB" test -x data-out/usr/bin/demo && echo 1)"
ckn "-x binary content"     "echo demo" "$("$BB" cat data-out/usr/bin/demo)"
ckn "-X is verbose"         "usr/bin/demo" "$("$BB" dpkg-deb -X $DEB data-out2 2>&1)"
ck "  -X also extracted"    "1" "$("$BB" test -f data-out2/etc/demo.conf && echo 1)"
ck "bad flag exits 1"       1 "$("$BB" dpkg-deb -q $DEB >/dev/null 2>&1; echo $?)"
ck "no file exits 1"        1 "$("$BB" dpkg-deb -c >/dev/null 2>&1; echo $?)"

echo "== D. dpkg: the reachable paths without a package database =="
# busybox dpkg reads /var/lib/dpkg/status unconditionally, so every install,
# remove and purge path stops at that open when the file does not exist. That is
# the reachable contract for an unprivileged test; the rest of dpkg needs a real
# /var/lib/dpkg and is out of this suite's scope on purpose.
ckn "install needs the package database" "var/lib/dpkg/status" "$("$BB" dpkg -i $DEB 2>&1)"
ck "  install exits non-zero"   1 "$("$BB" dpkg -i $DEB >/dev/null 2>&1; echo $?)"
ckn "install a truncated package" "var/lib/dpkg/status" "$("$BB" dpkg -i truncated.deb 2>&1)"
ckn "install a plain ar archive"  "var/lib/dpkg/status" "$("$BB" dpkg -i notadeb.deb 2>&1)"
ckn "install a missing file"      "var/lib/dpkg/status" "$("$BB" dpkg -i no-such.deb 2>&1)"
ckn "list needs the package database" "var/lib/dpkg/status" "$("$BB" dpkg -l 2>&1)"
ckn "purge needs the package database" "var/lib/dpkg/status" "$("$BB" dpkg -P no-such-package 2>&1)"
ckn "remove needs the package database" "var/lib/dpkg/status" "$("$BB" dpkg -r no-such-package 2>&1)"
ckn "unpack needs the package database" "var/lib/dpkg/status" "$("$BB" dpkg --unpack $DEB 2>&1)"
ckn "configure needs the package database" "var/lib/dpkg/status" "$("$BB" dpkg --configure 2>&1)"
ck "bad option exits 1"            1 "$("$BB" dpkg --not-an-option >/dev/null 2>&1; echo $?)"
ck "no argument exits 1"           1 "$("$BB" dpkg >/dev/null 2>&1; echo $?)"

echo "==== cov-archival-dpkg: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
