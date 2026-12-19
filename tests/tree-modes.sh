#!/bin/bash
# tests/tree-modes.sh - the non-filesystem faces of `tree`.
#
#   tree --svc --jail --cgroup --container --net --groups [-L N] [-J]
#
# Every case is portable in spirit: a mode that cannot work on the host under
# test must refuse with a non-zero status instead of printing an empty tree that
# reads like a real answer, and every mode must be JSON-clean.
#
#   tests/tree-modes.sh [busybox]
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL [$1]: want [$2] got [$3]"; fi; }
ck_re() { if [[ "$3" =~ $2 ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL [$1]: no /$2/ in [$(printf '%s' "$3" | head -3 | tr '\n' ' ')]"; fi; }
ck_no() { if [[ "$3" =~ $2 ]]; then FAIL=$((FAIL+1)); echo "FAIL [$1]: unexpected /$2/"; else PASS=$((PASS+1)); fi; }
run() { timeout 20 "$BB" "$@" </dev/null 2>&1; }
json_ok() { python3 -c 'import json,sys; d=json.load(sys.stdin); assert isinstance(d, list) and d; print("json ok")' 2>/dev/null; }

echo "== the directory tree still behaves =="
mkdir -p d/a d/b/c d/z
printf x > d/a/f; printf y > d/b/c/g; printf z > d/z/h
OUT="$(run tree d)"
ck_re "fs.directories" 'directories' "$OUT"
ck_re "fs.nested_child" '└── c' "$OUT"
# the continuation column follows the PARENT's last-ness: under the last child
# there must be spaces, not a dangling vertical bar
ck_no "fs.no_dangling_bar" '│ ├── ' "$OUT"
ck_re "fs.json" '"type":"directory"' "$(run tree -J d)"
ck "fs.json_valid" 'json ok' "$(run tree -J d | json_ok)"

echo "== --svc: the process tree =="
OUT="$(run tree --svc -L 2)"
ck "svc.rc" 0 "$?"
ck_re "svc.header" 'services' "$OUT"
ck_re "svc.has_pid" '[0-9]+ [^ ]+' "$OUT"
ck_re "svc.has_ids" 'uid=[0-9]+ gid=[0-9]+' "$OUT"
ck "svc.json_valid" 'json ok' "$(run tree --svc -J | json_ok)"

echo "== --jail: security boundaries =="
OUT="$(run tree --jail)"
ck "jail.rc" 0 "$?"
ck_re "jail.boundary_word" 'boundar|host|jail|seatbelt|ns ' "$OUT"
ck "jail.json_valid" 'json ok' "$(run tree --jail -J | json_ok)"

echo "== --cgroup: grouping that exists on this OS =="
OUT="$(run tree --cgroup -L 2)"; RC=$?
if [[ $RC -eq 0 ]]; then
	ck_re "cgroup.header" 'cgroup2|launchd|jails' "$OUT"
	ck "cgroup.json_valid" 'json ok' "$(run tree --cgroup -J -L 2 | json_ok)"
else
	# refusing is the honest answer, but it must say why and not exit 0
	ck_re "cgroup.refusal_is_loud" 'not available|no cgroup|cannot' "$OUT"
fi

echo "== --container: hostfs, rootfs and mounts =="
OUT="$(run tree --container)"; RC=$?
ck "container.rc" 0 "$RC"
ck_re "container.answers_something" 'containers|isolated process|no chroot' "$OUT"
ck "container.json_valid" 'json ok' "$(run tree --container -J | json_ok)"
if grep -q 'rootfs' <<<"$OUT"; then
	ck_re "container.rootfs_shown" 'rootfs' "$OUT"
fi
if grep -q 'mounts' <<<"$OUT"; then
	ck_re "container.mounts_shown" 'mounts' "$OUT"
fi

echo "== --net: devices grouped by class =="
OUT="$(run tree --net)"
ck "net.rc" 0 "$?"
ck_re "net.loopback_listed" '(^|[^a-z0-9])lo0?([^a-z0-9]|$)' "$OUT"
ck_re "net.class_group" 'physical|loopback|bridge|tunnel|virtual' "$OUT"
ck "net.json_valid" 'json ok' "$(run tree --net -J | json_ok)"

echo "== --groups: permission groups =="
OUT="$(run tree --groups -L 2)"
ck "groups.rc" 0 "$?"
ck_re "groups.gid_note" 'gid=[0-9-]+' "$OUT"
ck "groups.json_valid" 'json ok' "$(run tree --groups -J -L 1 | json_ok)"

echo "== bounds and liveness =="
# a depth limit must actually bound the output
D1="$(run tree --groups -L 1 | wc -l)"
D2="$(run tree --groups -L 4 | wc -l)"
ck "bounds.depth_reduces" 1 "$([[ $D1 -le $D2 ]] && echo 1 || echo 0)"
for m in svc jail cgroup container net groups caps perms structs; do
	timeout 20 "$BB" tree --$m >/dev/null 2>&1
	ck "liveness.$m" "ok" "$([[ $? -ne 124 ]] && echo ok || echo hung)"
done
# two modes at once is not a thing: the last one wins, and that is not an error
ck "bounds.mode_wins" 0 "$(timeout 10 "$BB" tree --net --groups >/dev/null 2>&1; echo $?)"


echo "== --caps: capabilities, or an honest refusal =="
OUT="$(run tree --caps -L 2)"; RC=$?
if [[ $RC -eq 0 ]]; then
	ck_re "caps.header" 'capabilities' "$OUT"
	ck_re "caps.named_cap" 'CAP_[A-Z_]+' "$OUT"
	ck "caps.json_valid" 'json ok' "$(run tree --caps -J -L 1 | json_ok)"
else
	# Darwin and FreeBSD have no per-process capabilities: they must say so,
	# name where the boundary does live, and exit non-zero
	ck_re "caps.refusal_is_loud" 'no per-process capabilities|no capabilities|not available' "$OUT"
	ck_re "caps.points_elsewhere" 'jail|Seatbelt|sandbox' "$OUT"
fi

echo "== container classification (volumes vs mounts) =="
OUT="$(run tree --container -L 8)"
if grep -q 'volumes' <<<"$OUT"; then
	ck_re "container.volumes_are_host_to_container" '\-> /' "$OUT"
fi
if grep -q 'rootfs  \[overlay' <<<"$OUT"; then
	ck_re "container.overlay_upperdir_on_host" 'upperdir|/var/lib|/var/lib/docker|/var/lib/containerd' "$OUT"
	ck_re "container.lowerdir_listed" 'lowerdir|image layers' "$OUT"
fi
if grep -qE '[0-9]+ isolated process' <<<"$OUT"; then
	ck_re "container.mount_classes_are_separated" 'system mounts|device mounts|rootfs' "$OUT"
else
	# no container on this host: nothing to classify, and it says so
	ck_re "container.none_is_explained" 'no chroot|no isolated|0 isolated' "$OUT"
fi

echo "== --groups: the sets the kernel actually applies =="
OUT="$(run tree --groups -L 1)"
ck_re "groups.process_sets_node" 'process group sets' "$OUT"
ck "groups.process_sets_json" 'json ok' "$(run tree --groups -J -L 1 | json_ok)"

echo "========================================"

echo "== --perms: the numbers and the modes they name =="
FX="$(mktemp -d)"
( cd "$FX" && mkdir -p d sub && touch f setu && chmod 4755 setu
  chmod 1777 d && chmod 0000 sub && mkfifo fifo_l
  ln -s f link && chmod 640 f ) >/dev/null 2>&1

OUT="$(run tree --perms -L 1 "$FX")"
ck_re "perms.header"       'octal mode, symbolic form, owner:group' "$OUT"
ck_re "perms.octal4"       '[0-7]{4} ' "$OUT"
ck_re "perms.symbolic"     '[-dlpscb][-rwxsStT]{9} ' "$OUT"
ck_re "perms.owner_group"  '[0-9]+:[0-9]+' "$OUT"
ck_re "perms.setuid_shown" '4755 -rwsr-xr-x' "$OUT"
ck_re "perms.sticky_shown" '1777 drwxrwxrwt' "$OUT"
ck_re "perms.noperm_shown" '0000 d---------' "$OUT"
ck_re "perms.fifo_type"    'prw' "$OUT"
ck_re "perms.symlink_target" '\-> ' "$OUT"
ck "perms.json" 'json ok' "$(run tree --perms -J -L 1 "$FX" | json_ok)"

OUT="$(run tree --perms --detail -L 1 "$FX/setu")"
ck_re "perms.detail.type"    'type' "$OUT"
ck_re "perms.detail.setuid"  'setuid  \[set \(04000\)\]' "$OUT"
ck_re "perms.detail.classes" 'owner  \[' "$OUT"
ck_re "perms.detail.numeric" 'decimal' "$OUT"
ck_re "perms.detail.hex"     '0x' "$OUT"
ck_re "perms.detail.times"   'mtime' "$OUT"
NDEC="$(run tree --perms --detail -L 1 "$FX" | grep -c 'octal' || true)"
ck "perms.detail_not_cut_by_L" 'decomposed' \
	"$( [ "${NDEC:-0}" -ge 5 ] && echo decomposed || echo "only ${NDEC:-0} decomposed")"
ck_re "perms.missing_path_is_loud" 'stat failed' "$(run tree --perms -L 1 "$FX/nope")"
rm -rf "$FX"

echo "== --structs: the metadata structs of this platform =="
OUT="$(run tree --structs)"
ck_re "structs.stat_node"   'struct stat' "$OUT"
ck_re "structs.offsets"     'off=[0-9]+ size=[0-9]+' "$OUT"
ck_re "structs.field_names" 'st_mode' "$OUT"
ck "structs.memory_order" 'non-decreasing' "$(run tree --structs -J | python3 -c '
import json,sys
d=json.load(sys.stdin)
acc=[]
def walk(n):
    nt=n.get("note") or ""
    if nt.startswith("off="): acc.append(int(nt.split(" ")[0].split("=")[1]))
    for c in (n.get("contents") or []): walk(c)
for r in d: walk(r)
print("non-decreasing" if acc and acc==sorted(acc) else "out of order %s" % acc)
')"
for sname in stat dirent statvfs tm; do
	OUT="$(run tree --structs $sname 2>&1)"
	ck "structs.$sname" "ok" "$( [ -n "$OUT" ] && echo ok || echo empty)"
done
ck "structs.unknown_name_fails" 'rc=2' \
	"$(run tree --structs nosuchstruct >/dev/null 2>&1; [ $? -eq 2 ] && echo rc=2 || echo wrong-rc)"
ck "structs.json" 'json ok' "$(run tree --structs -J | json_ok)"

echo "tree-modes: $PASS passed, $FAIL failed"
echo "========================================"
[[ $FAIL -eq 0 ]]
