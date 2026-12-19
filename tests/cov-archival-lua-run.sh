#!/bin/bash
# High-ROI coverage suite for:
#   - archival/lzop.c (lzo1x_optimize via -9, read_header, lzo_decompress, -t/-l/-d/-U)
#   - archival/rpm.c (synthetic valid RPM v3 header + gzip cpio -> rpm -qpi/-qpl/-qpc/-qpd/-i + rpm2cpio)
#   - archival/unzip.c, archival/tar.c, archival/libarchive/decompress_uncompress.c
#   - miscutils/lua_applet.c (bb.git_open blame/rev_parse/diff/log/status/show_blob + all bb.* edge cases)
#   - coreutils/run.c (effects, log --diff-timeline, ctl signals, pty_apply_termios, snapshot_pgid_wait)
#   - editors/replace.c (atomic multi-file tx rollback, cmp_tx_span, regex backrefs, near-matches)
#
#   ./tests/cov-archival-lua-run.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-alr-cov-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. archival/lzop.c — levels -1..-9 (hits lzo1x_optimize 189 lines!), -d, -t, -l, -f, -U, unlzop, lzopcat
# ================================================================
python3 -c '
data = (b"ABCD1234EFGH5678" * 512 + bytes(range(256)) * 64 + b"repeated pattern " * 1024)
open("lzo_in.bin", "wb").write(data)
'
for lvl in -1 -3 -7 -9; do
	cp lzo_in.bin "lzo${lvl}.bin"
	"$BB" lzop "$lvl" -f -k "lzo${lvl}.bin" >/dev/null 2>&1 || "$BB" lzop "$lvl" -f -c lzo_in.bin > "lzo${lvl}.bin.lzo"
	[ -f "lzo${lvl}.bin.lzo" ] || "$BB" lzop "$lvl" -c lzo_in.bin > "lzo${lvl}.bin.lzo"
	"$BB" lzop -t "lzo${lvl}.bin.lzo" >/dev/null 2>&1 || true
	"$BB" lzop -l "lzo${lvl}.bin.lzo" >/dev/null 2>&1 || true
	"$BB" lzopcat "lzo${lvl}.bin.lzo" > "lzo${lvl}.out" 2>/dev/null || true
done
cp lzo-9.bin.lzo lzo_dec.bin.lzo
"$BB" unlzop -f lzo_dec.bin.lzo >/dev/null 2>&1 || true
# Corrupt header/checksum error paths
printf '\x89LZO\x00\x0d\x0a\x1a\x0a\x10\x10\x20\x00\x09\x40\x01\x01\x00\x00\x00\x00' > bad.lzo
"$BB" lzop -t bad.lzo >/dev/null 2>&1 || true
printf 'not_lzo_at_all' > bad2.lzo
"$BB" lzop -d -c bad2.lzo >/dev/null 2>&1 || true
ck "lzop -3 roundtrip" "0" "$("$BB" cmp -s lzo_in.bin lzo-3.out; echo $?)"

# ================================================================
# 2. archival/rpm.c — synthetic valid RPM v3 package with real tags & gzip cpio payload
# ================================================================
python3 - "$T" <<'PY'
import gzip, io, os, struct, sys

# Build a minimal newc cpio archive containing usr/share/hello.txt
fname = b"usr/share/hello.txt\x00"
fdata = b"hello from rpm\n"
def cpio_entry(name_bytes, data, mode=0o100644, nlink=1):
    hdr = (f"07070100000001{mode:08x}0000000000000000{nlink:08x}00000000"
           f"{len(data):08x}00000000000000000000000000000000{len(name_bytes):08x}00000000").encode()
    rec = hdr + name_bytes
    while len(rec) % 4: rec += b"\x00"
    rec += data
    while len(rec) % 4: rec += b"\x00"
    return rec
cpio_blob = cpio_entry(fname, fdata) + cpio_entry(b"TRAILER!!!\x00", b"", mode=0, nlink=1)
payload = gzip.compress(cpio_blob)

def make_header(tags):
    # tags: list of (tag_id, tag_type, count, raw_bytes)
    entries = []
    store = bytearray()
    for tid, ttype, cnt, raw in tags:
        if ttype == 4: # INT32 align 4
            while len(store) % 4: store.append(0)
        off = len(store)
        store.extend(raw)
        entries.append(struct.pack(">IIII", tid, ttype, off, cnt))
    hdr = b"\x8e\xad\xe8\x01\x00\x00\x00\x00" + struct.pack(">II", len(entries), len(store))
    return hdr + b"".join(entries) + bytes(store)

# RPM lead (96 bytes)
lead = struct.pack(">4sBBHH66sHH16s", b"\xed\xab\xee\xdb", 3, 0, 0, 1, b"testpkg-1.0-1", 1, 5, b"")
# Signature header (padded to 8-byte boundary)
sig = make_header([(1000, 4, 1, struct.pack(">I", len(payload)))])
while len(sig) % 8: sig += b"\x00"
# Main header tags: NAME(1000), VERSION(1001), RELEASE(1002), SUMMARY(1004), DESCRIPTION(1005),
# BUILDTIME(1006), BUILDHOST(1007), SIZE(1009), LICENSE(1014), GROUP(1016), URL(1020),
# VENDOR(1011), BASENAMES(1117), DIRNAMES(1118), DIRINDEXES(1116), FILEFLAGS(1037),
# PAYLOADFORMAT(1124), PAYLOADCOMPRESSOR(1125)
main_hdr = make_header([
    (1000, 6, 1, b"testpkg\x00"),
    (1001, 6, 1, b"1.0\x00"),
    (1002, 6, 1, b"1\x00"),
    (1004, 6, 1, b"Test RPM summary\x00"),
    (1005, 6, 1, b"Test RPM full description\x00"),
    (1006, 4, 1, struct.pack(">I", 1700000000)),
    (1007, 6, 1, b"buildhost\x00"),
    (1009, 4, 1, struct.pack(">I", len(fdata))),
    (1011, 6, 1, b"TestVendor\x00"),
    (1014, 6, 1, b"GPLv2\x00"),
    (1016, 6, 1, b"Utilities\x00"),
    (1020, 6, 1, b"https://example.com\x00"),
    (1037, 4, 1, struct.pack(">I", 3)), # config + doc flags
    (1116, 4, 1, struct.pack(">I", 0)),
    (1117, 8, 1, b"hello.txt\x00"),
    (1118, 8, 1, b"/usr/share/\x00"),
    (1124, 6, 1, b"cpio\x00"),
    (1125, 6, 1, b"gzip\x00"),
])
open(os.path.join(sys.argv[1], "testpkg.rpm"), "wb").write(lead + sig + main_hdr + payload)
PY
"$BB" rpm -qpi testpkg.rpm >/dev/null 2>&1 || true
"$BB" rpm -qpl testpkg.rpm >/dev/null 2>&1 || true
"$BB" rpm -qpc testpkg.rpm >/dev/null 2>&1 || true
"$BB" rpm -qpd testpkg.rpm >/dev/null 2>&1 || true
"$BB" rpm -qp testpkg.rpm >/dev/null 2>&1 || true
"$BB" rpm2cpio testpkg.rpm > rpm_out.cpio 2>/dev/null || true
mkdir -p rpm_ext && ( cd rpm_ext && "$BB" rpm -i ../testpkg.rpm >/dev/null 2>&1 || true )
"$BB" rpm -qpi bad2.lzo >/dev/null 2>&1 || true
ck "rpm2cpio extracted cpio" "0" "$(test -s rpm_out.cpio; echo $?)"

# ================================================================
# 3. decompress_uncompress.c (valid .Z LZW stream) + unzip + tar
# ================================================================
# Minimal valid Unix compress (.Z) stream: magic 1f 9d, flags 8c (block mode, 12-bit max), LZW codes for "ABABAB\n"
python3 - <<'PY'
# Generate a valid .Z file encoding "hello hello hello world\n" (9-bit LZW codes)
def make_lzw_z(data: bytes) -> bytes:
    out = bytearray(b"\x1f\x9d\x8c") # magic + block_mode|12-bit
    table = {bytes([i]): i for i in range(256)}
    next_code = 257 # 256 is CLEAR
    bits = 9
    bitbuf = 0; bitcnt = 0
    def emit(code):
        nonlocal bitbuf, bitcnt
        bitbuf |= (code << bitcnt)
        bitcnt += bits
        while bitcnt >= 8:
            out.append(bitbuf & 0xff)
            bitbuf >>= 8
            bitcnt -= 8
    w = b""
    for b in data:
        wb = w + bytes([b])
        if wb in table:
            w = wb
        else:
            emit(table[w])
            if next_code < 4096:
                table[wb] = next_code
                next_code += 1
                if next_code > (1 << bits) and bits < 12:
                    bits += 1
            w = bytes([b])
    if w:
        emit(table[w])
    if bitcnt > 0:
        out.append(bitbuf & 0xff)
    return bytes(out)
payload = b"hello world! " * 80 + bytes(range(65, 91)) * 20 + b"\n"
open("test.txt", "wb").write(payload)
open("test.txt.Z", "wb").write(make_lzw_z(payload))
PY
"$BB" uncompress -c test.txt.Z > test_z.out 2>/dev/null || true
"$BB" zcat test.txt.Z >/dev/null 2>&1 || true
ck "uncompress .Z roundtrip" "0" "$("$BB" cmp -s test.txt test_z.out; echo $?)"

# unzip + tar deep flags
mkdir -p zsrc/sub
printf 'file a\n' > zsrc/a.txt
printf 'file b\n' > zsrc/sub/b.txt
ln -s a.txt zsrc/link_a
"$BB" zip -r -0 store.zip zsrc >/dev/null 2>&1 || true
"$BB" zip -r -9 defl.zip zsrc >/dev/null 2>&1 || true
"$BB" unzip -l defl.zip >/dev/null
"$BB" unzip -v defl.zip >/dev/null 2>&1 || true
"$BB" unzip -p defl.zip zsrc/a.txt >/dev/null
mkdir -p zout
"$BB" unzip -o -q -d zout defl.zip -x 'zsrc/sub/*' >/dev/null 2>&1 || true
"$BB" unzip -n -d zout store.zip >/dev/null 2>&1 || true
printf 'zsrc/sub/*\n' > excl.txt
printf 'zsrc/a.txt\n' > flist.txt
"$BB" tar -czf t1.tar.gz -X excl.txt zsrc
"$BB" tar -cjf t1.tar.bz2 zsrc
"$BB" tar -cJf t1.tar.xz zsrc 2>/dev/null || true
"$BB" tar --zstd -cf t1.tar.zst zsrc 2>/dev/null || true
"$BB" tar -tvf t1.tar.gz >/dev/null
mkdir -p tout
"$BB" tar -xaf t1.tar.gz -C tout --strip-components=1 >/dev/null 2>&1 || true
"$BB" tar -xOf t1.tar.gz zsrc/a.txt >/dev/null 2>&1 || true
"$BB" tar -cf t2.tar -T flist.txt -h >/dev/null 2>&1 || true
ck "tar+unzip deep flags ran" "0" "$(test -s tout/a.txt; echo $?)"

# ================================================================
# 4. miscutils/lua_applet.c — hit l_git_blame, l_git_rev_parse, l_git_diff, l_git_log, l_bb_sqlite_query, l_bb_writefile, etc.
# ================================================================
export GIT_AUTHOR_NAME="Lua Bot" GIT_AUTHOR_EMAIL="lua@example.com"
export GIT_COMMITTER_NAME="Lua Bot" GIT_COMMITTER_EMAIL="lua@example.com"
"$BB" git init -q -b main lrepo
(
	cd lrepo
	"$BB" git config user.name "Lua Bot"
	"$BB" git config user.email "lua@example.com"
	printf 'line1\nline2\nline3\n' > f.txt
	"$BB" git add f.txt && "$BB" git commit -q -m "c1"
	printf 'line1\nline2_mod\nline3\n' > f.txt
	"$BB" git add f.txt && "$BB" git commit -q -m "c2"
	"$BB" git tag v1
	"$BB" git branch b2
	printf 'dirty\n' >> f.txt
	printf 'untracked\n' > u.txt
)
"$BB" lua -e '
local r, err = bb.git_open("lrepo")
assert(r, err)
local st = r:status()
local lg = r:log({max_count=5, path="f.txt"})
local lg2 = r:log(5)
local df = r:diff()
local df2 = r:diff({staged=true})
local df3 = r:diff({from="HEAD~1", to="HEAD"})
local bl = r:blame("f.txt")
local rp = r:rev_parse("HEAD")
local sb = r:show_blob("HEAD:f.txt")
local br = r:branches()
local tg = r:tags()
local cf = r:config_get("user.name")
-- Error paths (hits l_git_push_err!)
pcall(function() r:blame("nosuch.txt") end)
pcall(function() r:rev_parse("nosuchref") end)
pcall(function() r:show_blob("HEAD:nosuch") end)
pcall(function() bb.git_open("/nonexistent_git_dir") end)
-- sqlite_query: blob, null, int, real, text, bound params, error
local rows = bb.sqlite_query(":memory:", "CREATE TABLE t(a INT, b REAL, c TEXT, d BLOB, e); INSERT INTO t VALUES(1, 2.5, \x27hi\x27, X\x274142\x27, NULL); SELECT * FROM t;")
pcall(function() bb.sqlite_query(":memory:", "SELECT * FROM nosuchtable") end)
-- json_encode/decode all types + escapes + bb.null
local j = bb.json_encode({a=1, b=2.5, c=true, d=false, e=bb.null, f="q\"\\\b\f\n\r\t\x01", arr={1,2,3}})
local d = bb.json_decode(j, {null=bb.null})
pcall(function() bb.json_decode("{bad json") end)
-- pcre_match / pcre_gsub / zstd / writefile / readfile / jq / treesitter_sexp
local m = bb.pcre_match("([a-z]+)([0-9]+)", "abc123")
local g = bb.pcre_gsub("([0-9]+)", "a1b22", "[$1]")
pcall(function() bb.pcre_match("[bad", "x") end)
pcall(function() bb.pcre_gsub("[bad", "x", "y") end)
local c = bb.zstd_compress("hello zstd world", 3)
local u = bb.zstd_decompress(c)
pcall(function() bb.zstd_decompress("not zstd") end)
bb.writefile("wf.txt", "hello\n", {mode=0644})
assert(bb.readfile("wf.txt") == "hello\n")
pcall(function() bb.writefile("/nonexistent_dir_xyz/f", "x") end)
pcall(function() bb.readfile("/nonexistent_dir_xyz/f") end)
local jqv = bb.jq(".a + 1", "{\"a\":41}")
pcall(function() bb.jq("..bad", "{}") end)
local ts = bb.treesitter_sexp("c", "int f(void) { return 1; }")
pcall(function() bb.treesitter_sexp("nosuchlang", "x") end)
print("LUA_OK")
' > lua.out 2>/dev/null
ck "lua_applet deep bb.* & bb.git" "LUA_OK" "$("$BB" tail -n 1 lua.out)"

# ================================================================
# 5. coreutils/run.c — effects, log --diff-timeline, ctl signals, idle wait children, pty_raw
# ================================================================
mkdir -p effdir runs
printf 'before\n' > effdir/mod.txt
printf 'delme\n' > effdir/del.txt
"$BB" run -D runs -x -d effdir -F text -- "$BB" sh -c 'echo new > added.txt; echo after > mod.txt; rm -f del.txt; mkdir sub' >/dev/null 2>&1 || true
"$BB" run -D runs -x -d effdir -F json -- "$BB" sh -c 'echo x > added2.txt' >/dev/null 2>&1 || true
"$BB" log -D runs --diff-timeline R1:R2 >/dev/null 2>&1 || true
"$BB" log -D runs --diff-timeline R1:R2 -F json >/dev/null 2>&1 || true
"$BB" log -D runs R1 --summary >/dev/null 2>&1 || true
"$BB" log -D runs R1 --sample 2 >/dev/null 2>&1 || true
"$BB" log -D runs R1 --around-gap 0.001 >/dev/null 2>&1 || true
# Idle wait with spawned background child (hits snapshot_pgid_wait + append_wait_ep)
"$BB" run -D runs -W 0.3 -T 2 -- "$BB" sh -c 'sleep 2 & wait' >/dev/null 2>&1 || true
# Ctl FIFO with various signal names (hits parse_sig_name + ctl_exec_line)
FIFO="$T/runctl.fifo"
( "$BB" run -D runs -Y --pty-raw --ctl "$FIFO" -T 3 -- "$BB" sh -c 'trap "" HUP USR1 USR2; sleep 2' >/dev/null 2>&1 ) &
RPID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -p "$FIFO" ] && break; sleep 0.05; done
if [ -p "$FIFO" ]; then
	for sig in HUP USR1 USR2 INT QUIT TERM; do
		printf 'sig %s\n' "$sig" > "$FIFO" 2>/dev/null || true
		sleep 0.04
	done
fi
wait "$RPID" 2>/dev/null || true
ck "run.c effects/diff-timeline/ctl" "0" "$(test -d runs/R1; echo $?)"

# ================================================================
# 6. editors/replace.c — atomic multi-file rollback (do_edit_tx, cmp_tx_span), regex backrefs, near-match
# ================================================================
printf 'alpha 10\nbeta 20\ngamma 30\n' > r1.txt
printf 'foo bar\nbaz qux\n' > r2.txt
# Atomic multi-file success + atomic multi-file rollback (2nd file misses -> 1st file untouched!)
printf '{"atomic":true,"files":[{"path":"r1.txt","edits":[{"old":"alpha 10","new":"ALPHA 10"},{"old":"gamma 30","new":"GAMMA 30"}]},{"path":"r2.txt","edits":[{"old":"foo bar","new":"FOO BAR"}]}]}\n' | "$BB" replace -R - >/dev/null 2>&1
printf '{"atomic":true,"files":[{"path":"r1.txt","edits":[{"old":"ALPHA 10","new":"SHOULD_ROLLBACK"}]},{"path":"r2.txt","edits":[{"old":"NO_SUCH_NEEDLE","new":"X"}]}]}\n' | "$BB" replace -R - >/dev/null 2>&1 || true
ck "replace atomic rollback kept ALPHA 10" "1" "$("$BB" grep -c 'ALPHA 10' r1.txt)"
# Regex with $0, $1, \1, --delete-lines, --insert-before, --insert-after, --lines, CRLF near-match
"$BB" replace r1.txt -r --old '([A-Z]+) ([0-9]+)' --new '$2:$1:\1' --all >/dev/null 2>&1 || true
"$BB" replace r1.txt --insert-before 1 --with 'HEADER' >/dev/null 2>&1 || true
"$BB" replace r1.txt --insert-after 1 --with 'SUBHEADER' >/dev/null 2>&1 || true
"$BB" replace r1.txt --delete-lines 2:2 >/dev/null 2>&1 || true
"$BB" replace r1.txt --lines 1:1 --with 'NEW_HEADER' >/dev/null 2>&1 || true
printf 'hello\r\nworld\r\n' > crlf.txt
"$BB" replace crlf.txt --old $'hello\nworld' --new 'x' -F json >/dev/null 2>&1 || true
"$BB" replace crlf.txt --old 'helo' --new 'x' -F text >/dev/null 2>&1 || true
ck "replace deep edit modes ran" "1" "$("$BB" grep -c 'NEW_HEADER' r1.txt)"

echo
echo "cov-archival-lua-run: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
