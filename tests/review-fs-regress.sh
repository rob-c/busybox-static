#!/bin/bash
# Regression PoCs for FS-1/FS-2/FS-3/tar -k (adversarial review fixes)
BB="${1:?busybox}"
[[ "$BB" != /* ]] && BB="$PWD/$BB"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
P=0; F=0
ok() { if [ "$2" = 1 ]; then P=$((P+1)); else F=$((F+1)); echo "FAIL: $1 ${3:-}"; fi; }

python3 - <<'PY'
import tarfile, zipfile, io, os, struct
# FS-2: deferred symlink s -> ../outside/secret, hardlink h -> s ; then overwrite tar with regular h
t = tarfile.open("t_hl_sym.tar", "w")
ti = tarfile.TarInfo("s"); ti.type = tarfile.SYMTYPE; ti.linkname = "../outside/secret"; t.addfile(ti)
ti = tarfile.TarInfo("h"); ti.type = tarfile.LNKTYPE; ti.linkname = "s"; t.addfile(ti)
t.close()
t = tarfile.open("t_over_h.tar", "w")
d = b"PWNED\n"; ti = tarfile.TarInfo("h"); ti.size = len(d); t.addfile(ti, io.BytesIO(d)); t.close()
# tar -k: symlink member named victim
t = tarfile.open("t_k.tar", "w")
ti = tarfile.TarInfo("victim"); ti.type = tarfile.SYMTYPE; ti.linkname = "/etc/hosts"; t.addfile(ti); t.close()
# FS-3: zip1 symlink d -> ../outside ; zip2 d/escaped.txt
z = zipfile.ZipFile("z1.zip", "w")
zi = zipfile.ZipInfo("d"); zi.create_system = 3; zi.external_attr = (0o120777 << 16); z.writestr(zi, "../outside"); z.close()
z = zipfile.ZipFile("z2.zip", "w"); z.writestr("d/escaped.txt", "pwned\n"); z.close()
# FS-1: cpio newc hardlink to ../outside/secret
def newc(name, ino, nlink, data, mode=0o100644):
    nb = name.encode() + b"\0"
    hdr = b"070701" + b"".join(b"%08X" % v for v in (ino, mode, 0, 0, nlink, 0, len(data), 0, 0, 0, 0, len(nb), 0))
    rec = hdr + nb
    rec += b"\0" * ((4 - len(rec) % 4) % 4)
    rec += data + b"\0" * ((4 - len(data) % 4) % 4)
    return rec
blob = newc("../outside/secret", 7, 2, b"") + newc("h", 7, 2, b"cpio-data\n") + newc("TRAILER!!!", 0, 1, b"", 0)
open("c_hard.cpio", "wb").write(blob)
PY

# FS-2
mkdir -p outside x2; printf 'secret\n' > outside/secret
(cd x2 && "$BB" tar -xf ../t_hl_sym.tar >/dev/null 2>&1; "$BB" tar --overwrite -xf ../t_over_h.tar >/dev/null 2>&1)
ok "FS-2 hardlink-through-symlink does not modify outside" "$([ "$(cat outside/secret)" = secret ] && echo 1 || echo 0)" "secret=$(cat outside/secret)"
ok "FS-2 h not same inode as outside" "$([ "$("$BB" stat -c %i outside/secret)" != "$("$BB" stat -c %i x2/h)" ] && echo 1 || echo 0)"

# FS-1
mkdir -p x1/sub; printf 'secret\n' > outside/secret
(cd x1/sub && "$BB" cpio -id < ../../c_hard.cpio >/dev/null 2>&1)
ok "FS-1 cpio hardlink not linked to outside" "$([ "$("$BB" stat -c %h outside/secret)" = 1 ] && echo 1 || echo 0)" "nlink=$("$BB" stat -c %h outside/secret)"
ok "FS-1 outside content intact" "$([ "$(cat outside/secret)" = secret ] && echo 1 || echo 0)"

# FS-3
mkdir -p x3; rm -f outside/escaped.txt
(cd x3 && "$BB" unzip -o -q ../z1.zip >/dev/null 2>&1; "$BB" unzip -o -q ../z2.zip >/dev/null 2>&1)
ok "FS-3 unzip refuses write through symlinked parent" "$([ ! -e outside/escaped.txt ] && echo 1 || echo 0)"
mkdir -p x3b; ln -s ../outside x3b/d
(cd x3b && "$BB" unzip -o -q ../z2.zip >/dev/null 2>&1)
ok "FS-3 unzip refuses pre-existing symlinked parent" "$([ ! -e outside/escaped.txt ] && echo 1 || echo 0)"

# tar -k keeps existing file
mkdir -p xk; printf 'keep\n' > xk/victim
(cd xk && "$BB" tar -k -xf ../t_k.tar >/dev/null 2>&1)
ok "tar -k keeps existing file" "$([ ! -L xk/victim ] && [ "$(cat xk/victim)" = keep ] && echo 1 || echo 0)"
# without -k, symlink replaces (GNU semantics)
mkdir -p xr; printf 'old\n' > xr/victim
(cd xr && "$BB" tar -xf ../t_k.tar >/dev/null 2>&1)
ok "tar (no -k) replaces with symlink member" "$([ -L xr/victim ] && echo 1 || echo 0)"

echo "fs-review-regress: $P passed, $F failed"
[ "$F" = 0 ]
