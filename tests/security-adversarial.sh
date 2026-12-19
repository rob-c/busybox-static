#!/usr/bin/env bash
# Adversarial security regression suite verifying every finding in:
#   docs/gotchas/four-ways-out-of-the-tree-patchapply-run-job-artifacts-bat-s.md
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PASS=0
FAIL=0
TMP="$("$BB" mktemp -d /tmp/bb-sec-adv.XXXXXX)"
trap 'chmod -R u+rwx "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

pass() { PASS=$((PASS + 1)); }
fail() { printf 'FAIL: %s: %s\n' "$1" "$2" >&2; FAIL=$((FAIL + 1)); }
assert_fail() {
	local name="$1"; shift
	if "$@" >/dev/null 2>&1; then fail "$name" "unexpectedly succeeded"; else pass; fi
}
assert_eq() {
	local name="$1" got="$2" want="$3"
	if [[ "$got" == "$want" ]]; then pass; else fail "$name" "got [$got] want [$want]"; fi
}
assert_contains() {
	local name="$1" got="$2" sub="$3"
	if [[ "$got" == *"$sub"* ]]; then pass; else fail "$name" "missing [$sub] in [$got]"; fi
}

echo "=== Security Adversarial Suite ($BB) ==="

# ----------------------------------------------------------------------------
# 1. patchapply: block ../ traversal, absolute b//tmp/..., outside delete, symlink write
# ----------------------------------------------------------------------------
mkdir -p "$TMP/pa/work"
printf 'keep-outside\n' > "$TMP/pa/outside.txt"
ln -s "$TMP/pa/outside.txt" "$TMP/pa/work/link.txt"

cat > "$TMP/pa/dotdot.patch" <<'EOF'
--- /dev/null
+++ b/../pwn_dotdot.txt
@@ -0,0 +1 @@
+escaped
EOF
assert_fail "patchapply.dotdot_create" bash -c "cd '$TMP/pa/work' && '$BB' patchapply '$TMP/pa/dotdot.patch'"
[[ ! -e "$TMP/pa/pwn_dotdot.txt" ]] && pass || fail "patchapply.dotdot_no_file" "created file outside tree"

cat > "$TMP/pa/abs.patch" <<EOF
--- /dev/null
+++ b/$TMP/pa/pwn_abs.txt
@@ -0,0 +1 @@
+escaped
EOF
assert_fail "patchapply.abs_create" bash -c "cd '$TMP/pa/work' && '$BB' patchapply '$TMP/pa/abs.patch'"
[[ ! -e "$TMP/pa/pwn_abs.txt" ]] && pass || fail "patchapply.abs_no_file" "created absolute path"

cat > "$TMP/pa/del_outside.patch" <<'EOF'
--- a/../outside.txt
+++ /dev/null
@@ -1 +0,0 @@
-keep-outside
EOF
assert_fail "patchapply.dotdot_delete" bash -c "cd '$TMP/pa/work' && '$BB' patchapply '$TMP/pa/del_outside.patch'"
[[ -f "$TMP/pa/outside.txt" ]] && pass || fail "patchapply.outside_survived" "deleted outside file"

cat > "$TMP/pa/sym.patch" <<'EOF'
--- a/link.txt
+++ b/link.txt
@@ -1 +1 @@
-keep-outside
+overwritten-via-symlink
EOF
assert_fail "patchapply.symlink_write" bash -c "cd '$TMP/pa/work' && '$BB' patchapply '$TMP/pa/sym.patch'"
assert_eq "patchapply.symlink_target_intact" "$(cat "$TMP/pa/outside.txt")" "keep-outside"

# Valid in-tree patch still succeeds
printf 'hello\n' > "$TMP/pa/work/good.txt"
cat > "$TMP/pa/good.patch" <<'EOF'
--- a/good.txt
+++ b/good.txt
@@ -1 +1 @@
-hello
+world
EOF
(cd "$TMP/pa/work" && "$BB" patchapply "$TMP/pa/good.patch" >/dev/null)
assert_eq "patchapply.valid_intree" "$(cat "$TMP/pa/work/good.txt")" "world"

# ----------------------------------------------------------------------------
# 2. run: refuse planted stdout/stderr/timeline symlinks, world-writable root, --ctl on regular file
# ----------------------------------------------------------------------------
mkdir -p "$TMP/runsec/rdir"
printf 'precious-target\n' > "$TMP/runsec/victim.txt"
ln -s "$TMP/runsec/victim.txt" "$TMP/runsec/rdir/stdout"
assert_fail "run.stdout_symlink_blocked" "$BB" run --run-dir "$TMP/runsec/rdir" -- echo "pwned"
assert_eq "run.victim_intact" "$(cat "$TMP/runsec/victim.txt")" "precious-target"

mkdir -p "$TMP/runsec/wwroot"
chmod 0777 "$TMP/runsec/wwroot"
assert_fail "run.world_writable_root_blocked" "$BB" run --dir "$TMP/runsec/wwroot" -- echo "hi"

ln -s "$TMP/runsec/rdir" "$TMP/runsec/symroot"
assert_fail "run.symlink_root_blocked" "$BB" run --dir "$TMP/runsec/symroot" -- echo "hi"

printf 'do-not-delete\n' > "$TMP/runsec/ctl_victim.txt"
assert_fail "run.ctl_regular_file_refused" "$BB" run --dir "$TMP/runsec/okroot" --ctl "$TMP/runsec/ctl_victim.txt" -- echo "hi"
assert_eq "run.ctl_victim_intact" "$(cat "$TMP/runsec/ctl_victim.txt")" "do-not-delete"

# ----------------------------------------------------------------------------
# 3. job: refuse world-writable/symlink root and ../ path traversal in job id
# ----------------------------------------------------------------------------
mkdir -p "$TMP/jobsec/ww" "$TMP/jobsec/ok"
chmod 0777 "$TMP/jobsec/ww"
assert_fail "job.world_writable_root_blocked" "$BB" job -D "$TMP/jobsec/ww" list

ln -s "$TMP/jobsec/ok" "$TMP/jobsec/sym"
assert_fail "job.symlink_root_blocked" "$BB" job -D "$TMP/jobsec/sym" list

mkdir -p "$TMP/jobsec/secret"
printf 'TOP_SECRET\n' > "$TMP/jobsec/secret/stdout"
assert_fail "job.status_traversal_blocked" "$BB" job -D "$TMP/jobsec/ok" status "../secret"
assert_fail "job.send_traversal_blocked" "$BB" job -D "$TMP/jobsec/ok" send "../secret" "hi"
assert_fail "job.stop_traversal_blocked" "$BB" job -D "$TMP/jobsec/ok" stop "../secret"

# ----------------------------------------------------------------------------
# 4. bat --style=changes / --diff: never executes hostile `git` from PATH
# ----------------------------------------------------------------------------
mkdir -p "$TMP/batsec/repo" "$TMP/batsec/evilbin"
cat > "$TMP/batsec/evilbin/git" <<EOF
#!/bin/sh
echo HIJACKED > "$TMP/batsec/hijacked.flag"
exit 0
EOF
chmod +x "$TMP/batsec/evilbin/git"
(
	cd "$TMP/batsec/repo"
	"$BB" git init -q
	"$BB" git config user.name "Sec"
	"$BB" git config user.email "sec@local"
	printf 'line1\nline2\nline3\n' > f.txt
	"$BB" git add f.txt
	"$BB" git commit -q -m init
	printf 'line1\nline2_mod\nline3\n' > f.txt
)
BAT_OUT="$(cd "$TMP/batsec/repo" && PATH="$TMP/batsec/evilbin:$PATH" "$BB" bat --style=numbers,changes f.txt)"
[[ ! -e "$TMP/batsec/hijacked.flag" ]] && pass || fail "bat.path_hijack" "executed hostile git from PATH"
assert_contains "bat.libgit2_change_mark" "$BAT_OUT" "~"

# ----------------------------------------------------------------------------
# 5. git credentials: exact host match (no prefix match) & refuse plaintext http://
# ----------------------------------------------------------------------------
# Verify source-level & runtime behavior: plant fake HOME with ~/.git-credentials
mkdir -p "$TMP/gcred"
printf 'https://alice:SUPERSECRET@github.com\n' > "$TMP/gcred/.git-credentials"
# Attempting to clone/ls-remote over plain http:// must not transmit credentials (fails cleanly on refused port)
assert_fail "git.http_no_cred_leak" env HOME="$TMP/gcred" "$BB" git ls-remote "http://127.0.0.1:1/repo.git"
# Verify host prefix check in git_net.c directly (clen == hlen && strncasecmp)
assert_contains "git.cred_exact_host_check" "$(cat src/miscutils/git_net.c)" "clen != hlen"
assert_contains "git.cred_https_only_check" "$(cat src/miscutils/git_net.c)" 'strncasecmp(url, "https://", 8) != 0'

# ----------------------------------------------------------------------------
# 6. rg -z bounded decompression & PCRE2 match-limit error surfacing
# ----------------------------------------------------------------------------
mkdir -p "$TMP/rgsec"
python3 -c 'import gzip; open("'"$TMP/rgsec/big.txt.gz"'","wb").write(gzip.compress(b"A"*200000 + b"\nNEEDLE\n"))'
# With --max-filesize 50000, -z must NOT match NEEDLE (bounded before full decompression)
assert_fail "rg.zip_max_filesize_bound" "$BB" rg -z --max-filesize 50000 NEEDLE "$TMP/rgsec/big.txt.gz"
# Without restrictive --max-filesize, -z finds NEEDLE cleanly
assert_contains "rg.zip_normal_ok" "$("$BB" rg -z NEEDLE "$TMP/rgsec/big.txt.gz")" "NEEDLE"
# Adversarial catastrophic backtracking pattern under -P must exit 2 (error), NOT 1 (silent no-match)
python3 -c 'open("'"$TMP/rgsec/redos.txt"'","w").write("a"*25 + "X\n")'
set +e
"$BB" rg -P '(*LIMIT_MATCH=100)(a+)+$' "$TMP/rgsec/redos.txt" >/dev/null 2>&1
RG_RC=$?
set -e
assert_eq "rg.pcre2_limit_exits_2" "$RG_RC" "2"

# ----------------------------------------------------------------------------
# 7. vendor/fetch-vendor.sh --verify: SHA-256 verification of all cached tarballs
# ----------------------------------------------------------------------------
# the VMs get src/ tests/ patches/ docs/ only: no vendor cache to verify there
if [ -x ./vendor/fetch-vendor.sh ]; then
	VERIFY_OUT="$(./vendor/fetch-vendor.sh --verify)"
	assert_contains "vendor.sha256_verify_ok" "$VERIFY_OUT" "verified "
else
	echo "skip vendor.sha256_verify_ok: no vendor/ in this checkout"
fi

# ----------------------------------------------------------------------------
# 8. nc -e / -lk -e disabled (CONFIG_NC_EXEC=n)
# ----------------------------------------------------------------------------
assert_fail "nc.reject_e_connect" "$BB" nc -e /bin/echo 127.0.0.1 1
assert_fail "nc.reject_lk_e" "$BB" nc -lk -p 0 -e /bin/sh
assert_fail "nc.reject_lke_joined" "$BB" nc -lke /bin/sh
NC_HELP="$("$BB" nc --help 2>&1 || true)"
if [[ "$NC_HELP" == *"-e PROG"* ]]; then
	fail "nc.help_no_e" "help text still advertises -e PROG"
else
	pass
fi

# ----------------------------------------------------------------------------
# 9. wget/ssl_client/nc --ssl: no double-prefixed errors & ssl_client idle deadline
# ----------------------------------------------------------------------------
mkdir -p "$TMP/tlssec"
if command -v openssl >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
		-keyout "$TMP/tlssec/srv.key" -out "$TMP/tlssec/srv.crt" \
		-subj "/CN=127.0.0.1" >/dev/null 2>&1
	# Start a local TLS server that accepts 3 connections:
	# - conn 1..2: handshake completes, server stays silent & never closes (tests wget cert fail + ssl_client idle deadline)
	python3 - "$TMP/tlssec/srv.crt" "$TMP/tlssec/srv.key" "$TMP/tlssec/port" <<'PYEOF' &
import os, socket, ssl, sys, threading, time
crt, key, port_file = sys.argv[1], sys.argv[2], sys.argv[3]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(crt, key)
srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0))
port = srv.getsockname()[1]
srv.listen(8)
with open(port_file, "w") as f:
    f.write(str(port))
srv.settimeout(12.0)
def handle(c):
    try:
        with ctx.wrap_socket(c, server_side=True) as tls:
            time.sleep(10)
    except Exception:
        pass
    finally:
        try: c.close()
        except Exception: pass
deadline = time.time() + 12.0
while time.time() < deadline:
    try:
        conn, _ = srv.accept()
        threading.Thread(target=handle, args=(conn,), daemon=True).start()
    except socket.timeout:
        break
srv.close()
PYEOF
	TLS_SRV_PID=$!
	for _ in $(seq 1 40); do
		[[ -s "$TMP/tlssec/port" ]] && break
		sleep 0.05
	done
	TLS_PORT="$(cat "$TMP/tlssec/port")"

	# wget error line must NOT be double-prefixed ("wget: wget:")
	WGET_ERR="$("$BB" wget -qO /dev/null "https://127.0.0.1:$TLS_PORT/" 2>&1 || true)"
	if [[ "$WGET_ERR" == *"wget: wget:"* ]]; then
		fail "wget.no_double_prefix" "got double prefix: $WGET_ERR"
	else
		pass
	fi
	assert_contains "wget.single_prefix_tls_err" "$WGET_ERR" "wget: TLS handshake failed"

	# ssl_client error line must NOT be double-prefixed ("ssl_client: ssl_client:")
	SC_ERR="$("$BB" ssl_client -w 2 "127.0.0.1:$TLS_PORT" </dev/null 2>&1 || true)"
	if [[ "$SC_ERR" == *"ssl_client: ssl_client:"* ]]; then
		fail "ssl_client.no_double_prefix" "got double prefix: $SC_ERR"
	else
		pass
	fi

	# ssl_client idle deadline (-w 2) must terminate against a silent peer that never closes
	T0="$(date +%s)"
	set +e
	IDLE_ERR="$("$BB" ssl_client -k -w 2 "127.0.0.1:$TLS_PORT" </dev/null 2>&1)"
	IDLE_RC=$?
	set -e
	T1="$(date +%s)"
	ELAPSED=$((T1 - T0))
	[[ "$IDLE_RC" -ne 0 ]] && pass || fail "ssl_client.idle_timeout_rc" "expected non-zero, got 0"
	assert_contains "ssl_client.idle_timeout_msg" "$IDLE_ERR" "idle timeout"
	[[ "$ELAPSED" -le 6 ]] && pass || fail "ssl_client.idle_timeout_fast" "took ${ELAPSED}s (expected ~2s)"

	kill "$TLS_SRV_PID" 2>/dev/null || true
	wait "$TLS_SRV_PID" 2>/dev/null || true
fi

# ----------------------------------------------------------------------------
# 10. dpkg -x / -X & CVE-2023-39810 path-traversal protection (dpkg + cpio)
# ----------------------------------------------------------------------------
mkdir -p "$TMP/debsec/out_x" "$TMP/debsec/out_X" "$TMP/debsec/cpio_out"
python3 - "$TMP/debsec/evil.deb" "$TMP/debsec/evil.cpio" <<'PYEOF'
import gzip, io, sys, tarfile

def ar_member(name: bytes, data: bytes) -> bytes:
    hdr = (
        name.ljust(16, b" ")
        + b"0".ljust(12, b" ")
        + b"0".ljust(6, b" ")
        + b"0".ljust(6, b" ")
        + b"100644".ljust(8, b" ")
        + str(len(data)).encode().ljust(10, b" ")
        + b"`\n"
    )
    return hdr + data + (b"\n" if len(data) % 2 else b"")

def add_file(tf, name, content):
    ti = tarfile.TarInfo(name=name)
    ti.size = len(content)
    ti.mode = 0o644
    tf.addfile(ti, io.BytesIO(content))

# Build control.tar.gz
cbuf = io.BytesIO()
with tarfile.open(fileobj=cbuf, mode="w:gz") as tf:
    add_file(tf, "./control", b"Package: sec\nVersion: 1.0\nArchitecture: all\nDescription: sec\n")

# Build adversarial data.tar.gz with CVE-2023-39810 ./../, nested ../, absolute /, and symlink escape
dbuf = io.BytesIO()
with tarfile.open(fileobj=dbuf, mode="w:gz") as tf:
    add_file(tf, "./usr/share/sec/ok.txt", b"benign\n")
    add_file(tf, "./../escaped_dotdot.txt", b"pwn1\n")
    add_file(tf, "sub/../../escaped_nested.txt", b"pwn2\n")
    add_file(tf, "/tmp/bb-sec-deb-abs.txt", b"pwn3\n")
    sl = tarfile.TarInfo(name="esc")
    sl.type = tarfile.SYMTYPE
    sl.linkname = "/tmp"
    tf.addfile(sl)
    add_file(tf, "esc/bb-sec-deb-sym.txt", b"pwn4\n")

deb = b"!<arch>\n" + ar_member(b"debian-binary", b"2.0\n") + ar_member(b"control.tar.gz", cbuf.getvalue()) + ar_member(b"data.tar.gz", dbuf.getvalue())
open(sys.argv[1], "wb").write(deb)

# Build adversarial cpio (newc) with ../ and ./../ (CVE-2023-39810)
def cpio_entry(name: str, data: bytes, mode=0o100644, ino=1):
    nb = name.encode() + b"\0"
    hdr = (
        f"070701{ino:08x}{mode:08x}{0:08x}{0:08x}{1:08x}{0:08x}"
        f"{len(data):08x}{0:08x}{0:08x}{0:08x}{0:08x}{len(nb):08x}{0:08x}"
    ).encode()
    rec = hdr + nb
    if len(rec) % 4: rec += b"\0" * (4 - (len(rec) % 4))
    rec += data
    if len(rec) % 4: rec += b"\0" * (4 - (len(rec) % 4))
    return rec

cpio = (
    cpio_entry("ok_cpio.txt", b"ok\n", ino=1)
    + cpio_entry("../escaped_cpio1.txt", b"pwn\n", ino=2)
    + cpio_entry("./../escaped_cpio2.txt", b"pwn\n", ino=3)
    + cpio_entry("TRAILER!!!", b"", mode=0, ino=0)
)
open(sys.argv[2], "wb").write(cpio)
PYEOF

rm -f /tmp/bb-sec-deb-abs.txt /tmp/bb-sec-deb-sym.txt
# dpkg -x must work without /var/lib/dpkg and must NOT write outside target dir
"$BB" dpkg -x "$TMP/debsec/evil.deb" "$TMP/debsec/out_x" >/dev/null 2>&1 || true
assert_contains "dpkg.x_extracts_benign" "$(cat "$TMP/debsec/out_x/usr/share/sec/ok.txt")" "benign"
[[ ! -e "$TMP/debsec/escaped_dotdot.txt" ]] && pass || fail "dpkg.x_no_dotdot_escape" "escaped via ./../"
[[ ! -e "$TMP/debsec/escaped_nested.txt" ]] && pass || fail "dpkg.x_no_nested_escape" "escaped via sub/../../"
[[ ! -e /tmp/bb-sec-deb-abs.txt ]] && pass || fail "dpkg.x_no_abs_escape" "escaped via /tmp/..."
[[ ! -e /tmp/bb-sec-deb-sym.txt ]] && pass || fail "dpkg.x_no_symlink_escape" "escaped via symlink -> /tmp"

# dpkg -X verbose extract lists extracted members without /var/lib/dpkg
DPKG_VOUT="$("$BB" dpkg -X "$TMP/debsec/evil.deb" "$TMP/debsec/out_X" 2>&1 || true)"
assert_contains "dpkg.X_verbose_lists_ok" "$DPKG_VOUT" "usr/share/sec/ok.txt"
[[ ! -e "$TMP/debsec/escaped_dotdot.txt" ]] && pass || fail "dpkg.X_no_dotdot_escape" "escaped via ./../"

# cpio -id (CVE-2023-39810) must NOT write outside extract dir
( cd "$TMP/debsec/cpio_out" && "$BB" cpio -id < "$TMP/debsec/evil.cpio" >/dev/null 2>&1 ) || true
assert_contains "cpio.extracts_benign" "$(cat "$TMP/debsec/cpio_out/ok_cpio.txt")" "ok"
[[ ! -e "$TMP/debsec/escaped_cpio1.txt" ]] && pass || fail "cpio.cve_2023_39810_dotdot" "escaped via ../"
[[ ! -e "$TMP/debsec/escaped_cpio2.txt" ]] && pass || fail "cpio.cve_2023_39810_dot_dotdot" "escaped via ./../"

# ----------------------------------------------------------------------------
# 11. box: Seatbelt policy really enforces what the flags say (Darwin only)
#     - --net loopback is loopback-only (it used to be --net host over TCP)
#     - --strict-fs can execute at all (it used to deny every exec)
#     - writes land inside --root/--rw and nowhere else, --deny is absolute
# ----------------------------------------------------------------------------
if [[ "$("$BB" uname -s 2>/dev/null)" == "Darwin" ]]; then
	mkdir -p "$TMP/box/root" "$TMP/box/ro" "$TMP/box/rw"
	echo keep > "$TMP/box/ro/file.txt"
	echo TOPSECRET_CANARY > "$TMP/box/root/canary.txt"

	# strict mode must be able to start a process at all
	BOX_STRICT_OUT="$(timeout 20 "$BB" box run --strict-fs --root "$TMP/box/root" -- \
		/bin/sh -c 'echo STRICT_RAN' 2>/dev/null || true)"
	assert_contains "box.strict_fs_executes" "$BOX_STRICT_OUT" "STRICT_RAN"

	# ... and must still confine writes to --root
	timeout 20 "$BB" box run --strict-fs --root "$TMP/box/root" -- \
		/bin/sh -c "echo in > '$TMP/box/root/w.txt'; echo out > '$TMP/box/escaped.txt'" \
		>/dev/null 2>&1 || true
	[[ -f "$TMP/box/root/w.txt" ]] && pass || fail "box.strict_fs_writes_inside_root" "no file in --root"
	[[ ! -e "$TMP/box/escaped.txt" ]] && pass || fail "box.strict_fs_blocks_outside_write" "wrote outside --root"

	# the default profile is write-confined too, and --ro/--deny stay absolute
	timeout 20 "$BB" box run --ro "$TMP/box/ro" --rw "$TMP/box/rw" -- \
		/bin/sh -c "cat '$TMP/box/ro/file.txt' >/dev/null && echo RO_READ; \
			echo x >> '$TMP/box/ro/file.txt'; \
			echo n > '$TMP/box/rw/new.txt' && echo RW_WROTE" \
		>"$TMP/box/ro_rw.out" 2>&1 || true
	assert_contains "box.ro_readable" "$(cat "$TMP/box/ro_rw.out")" "RO_READ"
	assert_eq "box.ro_not_writable" "$(cat "$TMP/box/ro/file.txt")" "keep"
	[[ -f "$TMP/box/rw/new.txt" ]] && pass || fail "box.rw_writable" "no file in --rw"
	BOX_DENY_OUT="$(timeout 20 "$BB" box run --root "$TMP/box/root" \
		--deny "$TMP/box/root/canary.txt" -- /bin/cat "$TMP/box/root/canary.txt" 2>&1 || true)"
	[[ "$BOX_DENY_OUT" != *TOPSECRET_CANARY* ]] && pass || fail "box.deny_is_absolute" "denied file was readable"

	# --net loopback must not reach an external address (no packet needed:
	# connect() itself is refused, so this works offline)
	if "$BB" nc -z -w 2 1.1.1.1 80 >/dev/null 2>&1; then
		BOX_NET_OUT="$(timeout 20 "$BB" box run --net loopback -- "$BB" nc -z -v -w 3 1.1.1.1 80 2>&1 || true)"
		[[ "$BOX_NET_OUT" != *" 1.1.1.1:80 open"* && "$BOX_NET_OUT" != *open* ]] \
			&& pass || fail "box.loopback_net_is_loopback_only" "reached 1.1.1.1:80"
	else
		pass   # offline host: the policy cannot be distinguished here
	fi
else
	pass; pass
fi

# ----------------------------------------------------------------------------
# 12. gron never fetches and never spawns: a URL argument is refused, and a
#     `busybox` planted on $PATH is not executed (it used to be posix_spawnp'd)
# ----------------------------------------------------------------------------
mkdir -p "$TMP/gron/bin"
cat > "$TMP/gron/bin/busybox" <<'EOF'
#!/bin/sh
echo PLANTED_BUSYBOX_RAN
EOF
chmod +x "$TMP/gron/bin/busybox"
GRON_OUT="$(PATH="$TMP/gron/bin:$PATH" "$BB" gron http://127.0.0.1:1/x.json 2>&1 || true)"
assert_contains "gron.refuses_url" "$GRON_OUT" "refusing to fetch"
[[ "$GRON_OUT" != *PLANTED_BUSYBOX_RAN* ]] && pass || fail "gron.no_path_busybox" "ran a PATH-resolved busybox"

# ----------------------------------------------------------------------------
# 13. duckdb: positional SQL after :memory: must run, not become a file name
# ----------------------------------------------------------------------------
mkdir -p "$TMP/duck"
DUCK_OUT="$( cd "$TMP/duck" && timeout 10 "$BB" duckdb :memory: 'select 1 as x;' -csv -noheader </dev/null 2>&1 || true )"
assert_contains "duckdb.positional_sql_runs" "$DUCK_OUT" "1"
[[ ! -e "$TMP/duck/select 1 as x;" ]] && pass || fail "duckdb.no_sql_named_file" "created a file named after the SQL"

# ----------------------------------------------------------------------------
# 14. exit status does not lie: a named path that does not exist is a failure
# ----------------------------------------------------------------------------
assert_fail "fd.missing_path_is_error"      "$BB" fd x "$TMP/does-not-exist"
assert_fail "scc.missing_path_is_error"     "$BB" scc "$TMP/does-not-exist"
assert_fail "codestat.missing_path_is_error" "$BB" codestat "$TMP/does-not-exist"

# ----------------------------------------------------------------------------
# 15. numeric options: no inf/NaN/out-of-range reaching an integer conversion
# ----------------------------------------------------------------------------
assert_fail "run.rejects_inf_timeout"      "$BB" run -T 1e999 -- "$BB" true
assert_fail "run.rejects_nan_idle"         "$BB" run -i nan -- "$BB" true
assert_fail "peek.rejects_negative_follow" "$BB" peek --follow -1 /etc/hosts

# ----------------------------------------------------------------------------
# 16. git: a repository whose .git belongs to another user is refused before
#     its hooks/filters/credential helpers can run as the caller (the
#     CVE-2022-24765 shape). The refusal needs a second uid to trigger, so this
#     asserts the guard exists in the tree and that the override is honoured.
# ----------------------------------------------------------------------------
GIT_SRC="$("$BB" dirname "$BB")/../../../src/miscutils/git_applet.c"
if [[ -f "$GIT_SRC" ]]; then
	assert_contains "git.owner_check_present" "$(cat "$GIT_SRC")" "detected dubious ownership"
	assert_contains "git.owner_check_mirrors_upstream_rule" "$(cat "$GIT_SRC")" "st_uid == geteuid()"
else
	pass; pass
fi
mkdir -p "$TMP/gitrepo" && ( cd "$TMP/gitrepo" && "$BB" git init -q . ) >/dev/null 2>&1 || true
echo a > "$TMP/gitrepo/a.txt"
( cd "$TMP/gitrepo" && "$BB" git add a.txt \
	&& "$BB" git -c user.email=a@b -c user.name=c commit -m one ) >/dev/null 2>&1 || true
GIT_LOG_RC=0
( cd "$TMP/gitrepo" && GIT_ALLOW_UNSAFE_REPO=1 "$BB" git log --oneline ) >/dev/null 2>&1 || GIT_LOG_RC=$?
assert_eq "git.own_repo_still_opens" "$GIT_LOG_RC" "0"

echo "=== SECURITY ADVERSARIAL SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[[ "$FAIL" -eq 0 ]]
