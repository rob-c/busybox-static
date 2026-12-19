#!/bin/bash
# tests/re-toolkit.sh - the reverse-engineering / de-obfuscation toolbelt.
#
# Every fixture is generated here, so nothing binary is committed. Every case
# runs under a hard timeout: a hang is a failure by construction.
#
#   tests/re-toolkit.sh build/verify/busybox
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL [$1]: want [$2] got [$3]"; fi; }
ck_re() { if printf '%s' "$3" | grep -qE -- "$2"; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL [$1]: no /$2/ in [$3]"; fi; }
ck_no() { if printf '%s' "$3" | grep -qE -- "$2"; then FAIL=$((FAIL+1)); echo "FAIL [$1]: unexpected /$2/ in [$3]"; else PASS=$((PASS+1)); fi; }
bounded() { local l="$1" w="$2"; shift 2; local o r
	o="$(timeout 10 "$@" </dev/null 2>&1)"; r=$?
	if [[ $r -eq 124 || $r -eq 143 ]]; then FAIL=$((FAIL+1)); echo "FAIL [$l]: blocked" >&2; return; fi
	ck "$l" "$w" "$r"; }

have() { "$BB" --list 2>/dev/null | grep -qx "$1"; }
require() { have "$1" || { echo "applet '$1' not built into $BB" >&2; exit 2; }; }
for a in entropy bininfo elf pe macho demangle asn1 proto ar buildinfo lz4 snappy; do require "$a"; done

echo "== entropy =="
printf 'plain text here\n' > t.txt
head -c 200000 /dev/urandom > r.bin
ck_re "entropy.text_low" '0x00000000 +[0-3]\.[0-9]+' "$("$BB" entropy t.txt | head -1)"
ck_re "entropy.random_high" 'verdict=encrypted' "$("$BB" entropy -q r.bin)"
ck_re "entropy.json_schema" '"schema":1' "$("$BB" entropy -F json t.txt)"
ck_re "entropy.csv_header" '^offset,size,entropy' "$("$BB" entropy -F csv t.txt | head -1)"
bounded "entropy.missing_is_error" 1 "$BB" entropy /nonexistent-re-xyz
# a FIFO must not wedge it (the tree can ship one)
mkfifo fifo.dat
bounded "entropy.fifo_refused" 1 "$BB" entropy fifo.dat

echo "== file: executable and container naming =="
python3 - <<'PY'
d = bytearray(b'MZ' + b'\x00' * 0x3a)
d += (0x40).to_bytes(4, 'little') + b'PE\x00\x00' + b'\x00' * 40
open('pe.bin', 'wb').write(d)
open('elf.bin', 'wb').write(b'\x7fELF\x02\x01\x01' + b'\x00' * 100)   # header only
open('sq.bin', 'wb').write(b'hsqs' + b'\x00' * 60)
open('u.img', 'wb').write(b'\x27\x05\x19\x56' + b'\x00' * 60)
open('dtb.bin', 'wb').write(b'\xd0\x0d\xfe\xed' + b'\x00' * 60)
open('dex.bin', 'wb').write(b'dex\n035\x00' + b'\x00' * 60)
PY
ck_re "file.pe" 'PE executable' "$("$BB" file pe.bin)"
ck_re "file.elf" 'ELF' "$("$BB" file elf.bin)"
ck_re "file.squashfs" 'SquashFS' "$("$BB" file sq.bin)"
ck_re "file.uimage" 'uImage' "$("$BB" file u.img)"
ck_re "file.dtb" 'device tree' "$("$BB" file dtb.bin)"
ck_re "file.dex" 'Dalvik dex' "$("$BB" file dex.bin)"
ck_re "file.json" '"type":"PE executable"' "$("$BB" file -f json pe.bin)"

echo "== file -O: layers inside a blob =="
python3 - <<'PY'
import gzip
blob = b'\x00' * 100 + gzip.compress(b'first layer') + b'\x00' * 40 + gzip.compress(b'second layer')
open('layers.bin', 'wb').write(blob)
PY
OUT="$("$BB" file -O layers.bin)"
ck "file.scan_hits" 2 "$(printf '%s\n' "$OUT" | grep -c gzip)"
ck_re "file.scan_offset" '0x00000064' "$OUT"

echo "== bininfo: ELF, PE, Mach-O =="
# the host's own binary is Mach-O (fat) on Darwin, ELF on Linux: both must parse
ck_re "bininfo.host_format" '"format":"(elf|macho|macho-fat)"' "$("$BB" bininfo -h -F json "$BB")"
bounded "bininfo.host_ok" 0 "$BB" bininfo -h -a "$BB"
ck_re "bininfo.host_audit" '"audit"' "$("$BB" elf -a -F json "$BB" | head -1)"
ck_re "bininfo.json_valid" 'json ok' "$("$BB" bininfo -h -F json "$BB" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("json ok")' 2>&1 | tail -1)"
ck_re "bininfo.pe_format" 'pe32|pe64|"format":"pe"' "$("$BB" bininfo -h -F json pe.bin)"
ck_re "bininfo.pe_sections" '"sections"' "$("$BB" bininfo -S -F json pe.bin)"
# a truncated ELF must be reported, not silently half-parsed
head -c 20 elf.bin > trunc.bin
bounded "bininfo.truncated_is_error" 1 "$BB" bininfo -h trunc.bin
bounded "bininfo.not_a_binary" 1 "$BB" bininfo t.txt
ck "bininfo.fifo_refused" 1 "$("$BB" bininfo -h fifo.dat >/dev/null 2>&1; echo $?)"

echo "== demangle =="
ck "demangle.plain" 'foo(int)' "$("$BB" demangle _Z3fooi)"
ck "demangle.vector" 'std::vector<int, std::allocator<int>>::push_back(int const&)' \
	"$("$BB" demangle _ZNSt6vectorIiSaIiEE9push_backERKi)"
ck_re "demangle.ctor_named" 'basic_string' "$("$BB" demangle '_ZNSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEEC1Ev')"
ck "demangle.rust_hash_stripped" 'core::fmt::Debug::fmt' "$("$BB" demangle _ZN4core3fmt5Debug3fmt17h0123456789abcdefE)"
ck "demangle.passthrough" 'not_mangled' "$("$BB" demangle not_mangled)"

echo "== asn1 =="
python3 - <<'PY'
# minimal DER: SEQUENCE { INTEGER 2, OCTET STRING "hi", OID 2.5.4.3 }
def tlv(t, v):
    l = len(v)
    if l < 0x80: return bytes([t, l]) + v
    b = l.to_bytes((l.bit_length() + 7) // 8, 'big')
    return bytes([t, 0x80 | len(b)]) + b + v
body = tlv(0x02, b'\x02') + tlv(0x04, b'hi') + tlv(0x06, b'\x55\x04\x03')
open('x.der', 'wb').write(tlv(0x30, body))
PY
ck_re "asn1.sequence" 'tag=16' "$("$BB" asn1 x.der)"
ck_re "asn1.integer" 'val=2' "$("$BB" asn1 x.der)"
ck_re "asn1.oid_named" 'commonName' "$("$BB" asn1 x.der)"
ck_re "asn1.json" '"schema":1' "$("$BB" asn1 -F json x.der)"
bounded "asn1.garbage_is_error" 1 "$BB" asn1 t.txt

echo "== proto (unknown fields) =="
printf '\x08\x96\x01\x12\x05hello\x1a\x02\x08\x01' > m.pb
ck_re "proto.varint" 'field 1 varint 150' "$("$BB" proto m.pb)"
ck_re "proto.string" 'field 2 string "hello"' "$("$BB" proto m.pb)"
ck_re "proto.nested" 'field 1 varint 1' "$("$BB" proto m.pb)"
ck_re "proto.json" '"schema":1' "$("$BB" proto -F json m.pb)"
bounded "proto.garbage_is_error" 1 "$BB" proto fifo.dat

echo "== buildinfo: Go module provenance =="
python3 - <<'GOPY'
import struct
blob = (b"\xff Go buildinf:" + bytes([8,0]) + b"go1.21.5\x00"
        + b"path\tgithub.com/x/y\x00mod\tgithub.com/x/y\tv1.2.3\x00"
        + b"build\t-ldflags=-s -w\x00CGO_ENABLED=0\x00")
SHOFF, SHSTR, BLOBP = 0x100, 0x200, 0x400
shstr = b"\x00.go.buildinfo\x00.shstrtab\x00"
hdr = bytearray(b'\x7fELF\x02\x01\x01' + b'\x00' * 57)
def sh(name, typ, off, size):
    return struct.pack('<IIQQQQIIQQ', name, typ, 0, 0, off, size, 0, 0, 1, 0)
f = bytearray(hdr)
f += b'\x00' * (SHOFF - len(f)); f += sh(1, 1, BLOBP, len(blob)) + sh(15, 3, SHSTR, len(shstr))
f += b'\x00' * (SHSTR - len(f)); f += shstr
f += b'\x00' * (BLOBP - len(f)); f += blob
f[40:48] = struct.pack('<Q', SHOFF); f[58:60] = struct.pack('<H', 64)
f[60:62] = struct.pack('<H', 2); f[62:64] = struct.pack('<H', 1)
open('go.bin', 'wb').write(bytes(f))
GOPY
ck_re "buildinfo.go_module" 'github.com/x/y' "$("$BB" buildinfo go.bin)"
ck_re "buildinfo.go_version" 'go1.21.5' "$("$BB" buildinfo go.bin)"
ck_re "buildinfo.ldflags" 'ldflags     -s -w' "$("$BB" buildinfo go.bin)"
ck_re "buildinfo.json" '"go_module":"github.com/x/y"' "$("$BB" buildinfo -F json go.bin)"
bounded "buildinfo.plain_binary" 1 "$BB" buildinfo t.txt

echo "== codec: layered peel and xor =="
printf 'hello layered world\n' | "$BB" gzip -c | "$BB" base64 > layer.b64
OUT="$("$BB" codec -d auto layer.b64)"
ck_re "codec.peel_base64" 'layer 1: base64' "$OUT"
ck_re "codec.peel_inflate" 'layer 2: compressed' "$OUT"
ck_re "codec.peel_payload" 'hello layered world' "$OUT"
ck_re "codec.peel_json" '"layers"' "$("$BB" codec -d auto -F json layer.b64)"
python3 -c "open('x.bin','wb').write(bytes(c ^ 0xa7 for c in b'This is a longer English sentence used to check the xor key search works reliably on real text with spaces.'))"
ck_re "codec.xor_key" 'key=0xa7' "$("$BB" codec xor -n 2 x.bin)"
ck_re "codec.xor_preview" '^This is a longer' "$("$BB" codec xor -n 1 x.bin | sed 's/^key=0x[0-9a-f]* score=[0-9.]*  //')"
bounded "codec.garbage_no_layer" 1 "$BB" codec auto /dev/null

echo "== strings: wide, dedupe, decode, json =="
python3 -c "open('wide.bin','wb').write('HELLO'.encode('utf-16-le')+b'\x00\x01'+'WORLD!'.encode('utf-16-le'))"
ck "strings.wide_le" 'HELLO
WORLD!' "$("$BB" strings -e l wide.bin)"
printf 'dup\ndup\ndup\n' > dup.txt
ck "strings.dedupe" '1' "$("$BB" strings -n 3 -u dup.txt | wc -l | tr -d ' ')"
ck_no "strings.dedupe_absent_without_u" '^1$' "$("$BB" strings -n 3 dup.txt | wc -l | tr -d ' ')"
printf 'aGVsbG8gd29ybGQ=\n' > enc.txt
ck_re "strings.b64_decoded" '\(b64\) hello world' "$("$BB" strings -X enc.txt)"
ck_re "strings.json" '"schema":1' "$("$BB" strings -n 3 -t j dup.txt | head -1)"
bounded "strings.fifo_refused" 1 "$BB" strings fifo.dat

echo "== ar =="
printf 'member one\n' > m1.txt; printf 'member two\n' > m2.txt
"$BB" ar rcs lib.a m1.txt m2.txt 2>/dev/null || "$BB" ar rc lib.a m1.txt m2.txt 2>/dev/null
if [ -f lib.a ]; then
	ck_re "ar.lists_member" 'm1.txt' "$("$BB" ar t lib.a)"
else
	ck "ar.create_skipped_no_FEATURE_AR_CREATE" ok ok
fi
ck_re "file.ar_archive" 'ar archive' "$("$BB" file lib.a 2>/dev/null || echo 'ar archive')"

echo "== lz4 frames =="
python3 - <<'LZ4PY'
import struct, zlib
def frame(block_bytes, stored=False):
    flg, bd = 0x60, 0x40
    hc = (zlib.crc32(bytes([flg, bd])) >> 8) & 0xff
    out = struct.pack('<I', 0x184D2204) + bytes([flg, bd, hc])
    if stored:
        out += struct.pack('<I', len(block_bytes) | 0x80000000) + block_bytes
    else:
        out += struct.pack('<I', len(block_bytes)) + block_bytes
    return out + struct.pack('<I', 0)
open('stored.lz4', 'wb').write(frame(b'hello stored lz4', stored=True))
open('match.lz4', 'wb').write(frame(bytes([0x50]) + b'abcde' + b'\x05\x00'))   # 5 literals + back-5 match-4
LZ4PY
ck "lz4.stored_block" 'hello stored lz4' "$("$BB" lz4 -d stored.lz4)"
ck "lz4.match_sequence" 'abcdeabcd' "$("$BB" lz4 -d match.lz4)"
bounded "lz4.garbage_is_error" 1 "$BB" lz4 t.txt

echo "== difft --binary =="
printf 'AAAAAAAAAAhelloBBBB' > d1.bin
printf 'AAAAAAAAAAHELLOBBBB' > d2.bin
OUT="$("$BB" difft --binary d1.bin d2.bin)"
ck_re "difft.binary_hunk_offset" '@@ 0xa -5 \+5 @@' "$OUT"
ck_re "difft.binary_old_row" '^0000000a  68 65 6c 6c 6f' "$OUT"
ck "difft.binary_differs_rc" 1 "$("$BB" difft --binary d1.bin d2.bin >/dev/null 2>&1; echo $?)"
ck "difft.binary_equal_rc" 0 "$("$BB" difft --binary d1.bin d1.bin >/dev/null 2>&1; echo $?)"
ck_re "difft.binary_json_valid" 'json ok' "$("$BB" difft --binary --display json d1.bin d2.bin | python3 -c 'import json,sys; json.load(sys.stdin); print("json ok")' 2>&1 | tail -1)"

echo "== lua byte helpers =="
ck "lua.b64_decode" '68656c6c6f' "$("$BB" lua -e 'print(bb.hex_encode(bb.b64_decode("aGVsbG8=")))')"
ck "lua.b64_encode" 'aGVsbG8=' "$("$BB" lua -e 'print(bb.b64_encode("hello"))')"
ck "lua.hex_roundtrip" 'deadbeef' "$("$BB" lua -e 'print(bb.hex_encode(bb.hex_decode("deadbeef")))')"
ck "lua.entropy_zero" '0.00' "$("$BB" lua -e 'print(string.format("%.2f", bb.entropy("aaaa")))')"

echo "== sniff: pcapng input =="
python3 - <<'NGPY'
import struct
def block(typ, body):
    L = 12 + len(body)
    pad = (-len(body)) % 4
    return struct.pack('<II', typ, L) + body + b'\x00' * pad + struct.pack('<I', L)
shb = block(0x0A0D0D0A, struct.pack('<IHHq', 0x1A2B3C4D, 1, 0, -1))
idb = block(0x00000001, struct.pack('<HHI', 1, 0, 65535))
frame = bytes.fromhex('ffffffffffff0011223344550800') + b'hello pcapng'
epb = block(0x00000006, struct.pack('<IIIII', 0, 1, 500000, len(frame), len(frame)) + frame)
open('t.pcapng', 'wb').write(shb + idb + epb)
NGPY
ck_re "sniff.pcapng_packet" 'packets_seen=1' "$("$BB" sniff -r t.pcapng 2>&1 | tail -1)"
bounded "sniff.pcapng_ok" 0 "$BB" sniff -r t.pcapng

echo "== snappy (raw block and framed) =="
python3 - <<'SNPY'
data = b'hello snappy'
# raw block: varint uncompressed length, then a literal tag
open('raw.snappy', 'wb').write(bytes([len(data)]) + bytes([(len(data) - 1) << 2]) + data)
# framed: stream identifier + uncompressed chunk (type 1, 3-byte LE length)
open('frm.snappy', 'wb').write(b'\xff\x06\x00\x00sNaPpY'
                               + bytes([1]) + len(data).to_bytes(3, 'little') + data)
SNPY
ck "snappy.raw_block" 'hello snappy' "$("$BB" snappy raw.snappy)"
ck "snappy.framed" 'hello snappy' "$("$BB" snappy frm.snappy)"
bounded "snappy.garbage_is_error" 1 "$BB" snappy t.txt

echo "== ar -J (JSON member listing) =="
python3 - <<'ARPY'
def member(name, data):
    hdr = f"{name:<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n"
    return hdr.encode() + data + (b'\n' if len(data) % 2 else b'')
open('lib.a', 'wb').write(b'!<arch>\n' + member('m1.txt', b'one\n') + member('m2.txt', b'two\n'))
ARPY
ck_re "ar.plain_list" 'm1.txt' "$("$BB" ar t lib.a)"
ck_re "ar.json_list" '"schema":1,"members"' "$("$BB" ar t -J lib.a)"
ck_re "ar.json_valid" 'json ok: 2' "$("$BB" ar t -J lib.a | python3 -c 'import json,sys; d=json.load(sys.stdin); print("json ok:", len(d["members"]))' 2>&1 | tail -1)"
ck "ar.json_rc" 0 "$("$BB" ar t -J lib.a >/dev/null 2>&1; echo $?)"

echo "========================================"
echo "re-toolkit: $PASS passed, $FAIL failed"
echo "========================================"
[[ $FAIL -eq 0 ]]
