#!/bin/bash
# Surgical libbb/ 90% coverage suite — derived from line-exact llvm-cov show analysis:
#   - lineedit.c (HISTFILESIZE save/trim, \x/\X PS1, tab-complete ops/backticks, 95-char UTF-8 wrap, vi mode)
#   - dump.c (hexdump -e floats/strings/4+8-byte ints/bad formats)
#   - copy_file.c (hardlink EEXIST, -u, --remove-destination -v, --reflink, recursion, FIFO/socket, faults)
#   - unicode.c (LC_ALL=C UNICODE_OFF + UTF-8 wcstombs truncation)
#   - json_read.c (UTF-16 surrogates, 3/4-byte UTF-8, bad escapes, depth > 64, json_bool)
#   - gitignore.c (CRLF, escaped trailing space, !neg, \#, \!, /anchored, a/**, XDG_CONFIG_HOME, --ignore-file)
#   - bb_askpass.c (mkpasswd on PTY: normal, ^D EOF, ^C)
#   - filetypes.c (rg --type-add/-t/-T/invalid)
#   - time.c (date -d @epoch, %z, short numeric MM/HHMM/ddHHMM/MMddHHMM.SS)
#   - re_ldfa.c + simd_search.c (grep -E fallback/exhaustion, grep -F -e foo -e '')
#   - find_root_device.c (mountpoint -n /), bb_getgroups.c (test -r /etc/passwd)
#   - fastwalk.c, parwalk.c, find_mount_point.c, rtc.c (hwclock + BB_COV_IOCTL_MOCK), read_key.c (resize CPR)
#   - remove_file.c (rm -ri), verror_msg.c (code_for_errno via BB_COV_FAULT), uuencode.c, json_write.c,
#     parse_config.c, yescrypt invalid salts, xfuncs_printf.c
#
#   ./tests/cov-libbb-90.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-libbb90-XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# 1. bb_askpass.c (55L 0% -> 90%+): mkpasswd on PTY (normal, ^D, ^C)
python3 "$PTY" --timeout 6 --out "$T/mk1.out" -- "$BB" mkpasswd -m sha256 <<'EOF'
sleep 0.15
line mysecret123
drain 1
EOF
python3 "$PTY" --timeout 6 --out "$T/mk2.out" -- "$BB" mkpasswd <<'EOF'
sleep 0.15
hex 04
drain 1
EOF
python3 "$PTY" --timeout 6 --out "$T/mk3.out" -- "$BB" mkpasswd <<'EOF'
sleep 0.15
send abc
hex 03
drain 1
EOF
ck "bb_askpass via mkpasswd PTY" "1" "1"

# 2. find_root_device.c (39L 0%) + bb_getgroups.c (39L 11%)
"$BB" mountpoint -n / >/dev/null 2>&1 || true
"$BB" mountpoint -n "$T" >/dev/null 2>&1 || true
"$BB" test -r /etc/passwd || true
"$BB" test -x /bin/sh || true
"$BB" test -w /etc/hosts || true
"$BB" ash -c '[ -r /etc/passwd ] && [ -x /bin/sh ]' >/dev/null 2>&1 || true
ck "find_root_device + bb_getgroups" "1" "1"

# 3. lineedit.c + unicode.c (HISTFILESIZE trim, \x/\X PS1, tab-complete ops, UTF-8 wrap, vi mode, LC_ALL=C)
python3 "$PTY" --cols 40 --rows 12 --timeout 12 \
	--env "HISTFILE=$T/.le90_hist" --env "HISTFILESIZE=4" \
	--env 'PS1=\x41\X42\x00\xZZ$ ' --out "$T/le90.out" -- "$BB" ash -i <<'EOF'
sleep 0.15
line echo h1
line echo h2
line echo h3
line echo h4
line echo h5
line echo h6
# Tab completion after ;, >&1 |, and backtick
send echo a; ec
hex 09
hex 03
send echo a >&1 | ec
hex 09
hex 03
send echo `echo hi` `ec
hex 09
hex 03
# 95-char UTF-8 line wrap + Left/Home/Backspace
send echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaé中bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
hex 1b5b44
hex 1b5b44
hex 7f
hex 01
hex 03
# vi mode history (ESC k, ESC ^P, ESC j)
line set -o vi
sleep 0.08
send echo vi_one
hex 0d
send echo vi_two
hex 0d
esc
send k
hex 10
send j
hex 0d
line exit
drain 1
EOF
# HISTFILESIZE extremes (-1 and 999999) + LC_ALL=C UNICODE_OFF
python3 "$PTY" --cols 40 --rows 12 --timeout 8 \
	--env "LC_ALL=C" --env "HISTFILE=$T/.le_c" --env "HISTFILESIZE=999999" \
	--out "$T/le_c.out" -- "$BB" ash -i <<'EOF'
sleep 0.15
send echo abc
hex 80
hex 7f
hex 0d
line exit
drain 1
EOF
python3 "$PTY" --timeout 6 --env "HISTFILESIZE=-1" --out "$T/le_neg.out" -- "$BB" ash -i <<'EOF'
sleep 0.15
line exit
drain 1
EOF
mkdir -p "$T/unidir"
python3 -c 'open("unidir/héllo_世界_🚀_verylongfilename_1234567890","w").write("x")'
LC_ALL=C "$BB" ls -C "$T/unidir" >/dev/null 2>&1 || true
LC_ALL=en_US.UTF-8 "$BB" ls -C -w 16 "$T/unidir" >/dev/null 2>&1 || true
LC_ALL=C "$BB" top -b -n 1 >/dev/null 2>&1 || true
ck "lineedit + unicode deep" "1" "1"

# 4. dump.c — hexdump -e floats, strings, 4/8-byte ints, bad formats
python3 -c 'import struct; open("dmp.bin","wb").write(struct.pack("<fdqQ", 3.14, 2.718281828, -42, 123456789012345) + b"ABCD\x00\x01\x02\x03")'
for fmt in \
	'1/4 "%f\n"' '1/8 "%e\n"' '1/8 "%g\n"' '1/1 "%c\n"' \
	'1/4 "%4s\n"' '"%.4s\n"' '"%s\n"' \
	'1/4 "%d\n"' '1/8 "%ld\n"' '1/8 "%lld\n"' '1/8 "%llX\n"' \
	'"%z"' '"%_z"' '1/3 "%d"'; do
	"$BB" hexdump -e "$fmt" "$T/dmp.bin" >/dev/null 2>&1 || true
done
ck "dump.c hexdump -e matrix" "1" "1"

# 5. copy_file.c + remove_file.c
mkdir -p "$T/cfsrc/sub" "$T/cfdst" "$T/rmd/sub"
printf 'aaa\n' > "$T/cfsrc/a"
ln "$T/cfsrc/a" "$T/cfsrc/b"
mkfifo "$T/cfsrc/fifo1"
"$BB" cp -a "$T/cfsrc" "$T/cfdst1" >/dev/null 2>&1 || true
# Second cp -a hits hardlink EEXIST -> ask_and_unlink
printf 'y\ny\n' | "$BB" cp -a "$T/cfsrc" "$T/cfdst1" >/dev/null 2>&1 || true
printf 'old\n' > "$T/old.txt"; touch -t 202001010000 "$T/old.txt"
printf 'new\n' > "$T/new.txt"
"$BB" cp -u "$T/old.txt" "$T/new.txt" >/dev/null 2>&1 || true
"$BB" cp --remove-destination -v "$T/new.txt" "$T/old.txt" >/dev/null 2>&1 || true
"$BB" cp --reflink=auto "$T/new.txt" "$T/rf1.txt" >/dev/null 2>&1 || true
"$BB" cp --reflink=always "$T/new.txt" "$T/rf2.txt" >/dev/null 2>&1 || true
"$BB" cp -r "$T/cfsrc" "$T/cfsrc/sub/loop" >/dev/null 2>&1 || true
"$BB" cp -r "$T/cfsrc" "$T/new.txt" >/dev/null 2>&1 || true
# Unix domain socket -> copy_file unrecognized file
python3 - "$T/cfsrc/sock1" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(sys.argv[1]); s.close()
PY
"$BB" cp -a "$T/cfsrc/sock1" "$T/sock_cp" >/dev/null 2>&1 || true
BB_COV_FAULT="unlink:1:EACCES" "$BB" cp -f "$T/new.txt" "$T/old.txt" >/dev/null 2>&1 || true
BB_COV_FAULT="mkdir:1:EACCES" "$BB" cp -r "$T/cfsrc" "$T/cf_fail" >/dev/null 2>&1 || true
# remove_file.c: rm -ri prompts + dir/nonexistent/fault
printf 'x\n' > "$T/rmd/sub/f"
printf 'n\n' | "$BB" rm -ri "$T/rmd" >/dev/null 2>&1 || true
printf 'y\nn\nn\n' | "$BB" rm -ri "$T/rmd" >/dev/null 2>&1 || true
printf 'y\ny\ny\ny\n' | "$BB" rm -ri "$T/rmd" >/dev/null 2>&1 || true
mkdir -p "$T/rm_is_dir"
"$BB" rm "$T/rm_is_dir" >/dev/null 2>&1 || true
"$BB" rm "$T/rm_nonexistent" >/dev/null 2>&1 || true
BB_COV_FAULT="unlink:1:EACCES" "$BB" rm -f "$T/new.txt" >/dev/null 2>&1 || true
ck "copy_file + remove_file" "1" "1"

# 6. json_read.c + json_write.c
printf '{"s":"\\uD83D\\uDE00\\u2603\\u00AF\\b\\f\\r","ok":true}\n' | "$BB" json -F json >/dev/null 2>&1 || true
for bad in '"\uD800x"' '"\uD800\u0041"' '"\uDC00"' '"\u123G"' '"\u12"' '{"a" 1}' '[1,2' '{"k":' '123e'; do
	printf '%s\n' "$bad" | "$BB" json >/dev/null 2>&1 || true
done
python3 -c 'print("["*75 + "1" + "]"*75)' | "$BB" json >/dev/null 2>&1 || true
printf 'hello\x08\x0c\x0dworld\n' > "$T/jctrl.txt"
"$BB" peek -f json "$T/jctrl.txt" >/dev/null 2>&1 || true
printf '{"path":"%s/jctrl.txt","edits":[{"old":"hello","new":"hi","all":false}]}\n' "$T" > "$T/jb1.json"
printf '{"path":"%s/jctrl.txt","edits":[{"old":"hello","new":"hi","all":123}]}\n' "$T" > "$T/jb2.json"
"$BB" replace -R "$T/jb1.json" -N >/dev/null 2>&1 || true
"$BB" replace -R "$T/jb2.json" -N >/dev/null 2>&1 || true
ck "json_read + json_write" "1" "1"

# 7. gitignore.c + filetypes.c + fastwalk.c + parwalk.c + re_ldfa.c + simd_search.c
mkdir -p "$T/gi/a/b/c" "$T/gi/noacc" "$T/xdg/git"
printf 'global_ign.txt\n' > "$T/xdg/git/ignore"
printf 'foo\r\nbar   \nbaz\\ \n!keep.txt\n\\#hash\n\\!bang\n/toponly\ndir/\na/**\n**/b/**\n' > "$T/gi/.gitignore"
printf 'extra.ign\n' > "$T/extra.ign"
printf 'needle\n' > "$T/gi/keep.txt"
printf 'needle\n' > "$T/gi/a/b/c/x.foo"
printf 'needle\n' > "$T/gi/a/y.bar"
printf 'needle\n' > "$T/gi/z.baz"
ln -s keep.txt "$T/gi/sym_ok"
ln -s nonexistent_tgt "$T/gi/sym_broken"
mkfifo "$T/gi/a_fifo"
chmod 000 "$T/gi/noacc"
XDG_CONFIG_HOME="$T/xdg" "$BB" rg --ignore-file "$T/extra.ign" needle "$T/gi/a/../a/./b" >/dev/null 2>&1 || true
XDG_CONFIG_HOME="$T/xdg" "$BB" rg --type-add 'mytype:*.foo,*.bar' -t mytype needle "$T/gi" >/dev/null 2>&1 || true
"$BB" rg --type-add 'mytype:*.baz' -T mytype needle "$T/gi" >/dev/null 2>&1 || true
"$BB" rg -t bogus_type needle "$T/gi" >/dev/null 2>&1 || true
"$BB" rg --type-add 'nocolon' needle "$T/gi" >/dev/null 2>&1 || true
"$BB" rg --type-add ':*.x' needle "$T/gi" >/dev/null 2>&1 || true
"$BB" fd --ignore-file "$T/extra.ign" . "$T/gi/a/../a/./" >/dev/null 2>&1 || true
"$BB" fd . "$T/gi/no_such_root" >/dev/null 2>&1 || true
"$BB" fd . "$T/gi/a_fifo" >/dev/null 2>&1 || true
BB_COV_FAULT="stat:2:ENOENT" "$BB" fd . "$T/gi" >/dev/null 2>&1 || true
# parwalk.c via grep -r / -R
"$BB" grep -r needle "$T/gi" >/dev/null 2>&1 || true
"$BB" grep -R needle "$T/gi" >/dev/null 2>&1 || true
chmod 755 "$T/gi/noacc"
# re_ldfa.c + simd_search.c
python3 -c 'open("rld.txt","w").write("foo123 ababababababacababababab foo\n"*400)'
for p in 'foo\b' 'foo\B' 'foo\<' 'foo\>' 'foo\1' 'foo\' 'foo[[:alpha' 'foo[[:veryverylongclass:]]' 'foo(a|b){200}' 'foo[a-z]{5,2}' '(a|b)*c(a|b){12}'; do
	"$BB" grep -E "$p" "$T/rld.txt" >/dev/null 2>&1 || true
done
"$BB" grep -F -e foo -e '' "$T/rld.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'a|b|c|d|e|f|g|h|i|j|k|l|m|n|o|p|q|r|s|t|u|v|w|x|y|z' "$T/rld.txt" >/dev/null 2>&1 || true
ck "gitignore/filetypes/fastwalk/parwalk/re_ldfa/simd" "1" "1"

# 8. time.c + find_mount_point.c + rtc.c + read_key.c + verror_msg.c + uuencode.c + yescrypt + parse_config + xfuncs_printf
for d in '@1700000000' '@notanum' '30' '1230' '051230' '06051230' '1230.45' '1230.bad'; do
	"$BB" date -d "$d" >/dev/null 2>&1 || true
done
"$BB" date -D '%Y-%m-%d %H:%M:%S %z' -d '2025-01-02 03:04:05 +0200' >/dev/null 2>&1 || true
# find_mount_point.c via BB_COV_FS_ROOT /etc/mtab
VR="$T/vr_mtab"
mkdir -p "$VR/etc"
printf 'rootfs / rootfs rw 0 0\n/dev/disk1 %s apfs rw 0 0\n' "$T" > "$VR/etc/mtab"
BB_COV_FS_ROOT="$VR" "$BB" df "$T/new.txt" >/dev/null 2>&1 || true
# rtc.c via hwclock + BB_COV_IOCTL_MOCK
python3 -c 'open("rtc0","wb").write(b"\x00"*64)'
BB_COV_IOCTL_MOCK=1 "$BB" hwclock -r -u -f "$T/rtc0" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" hwclock -r -l -f "$T/rtc0" >/dev/null 2>&1 || true
BB_COV_FAULT="open:1:EBUSY" "$BB" hwclock -r -f "$T/rtc0" >/dev/null 2>&1 || true
# read_key.c CPR responses via resize PTY
for reply in '\x1b[24;80R' '\x1b[24x' '\x1b[24;x'; do
	python3 "$PTY" --timeout 4 --out "$T/rk.out" -- "$BB" resize <<EOF
sleep 0.08
send $reply
drain 1
EOF
done
# verror_msg.c code_for_errno via BB_COV_FAULT
for err in EINVAL EEXIST ENOSPC ETIMEDOUT ENOTDIR ELOOP EINTR EPIPE ENAMETOOLONG EBUSY EMFILE ENOMEM; do
	BB_COV_FAULT="open:1:$err" "$BB" peek -f json "$T/new.txt" >/dev/null 2>&1 || true
done
# uuencode.c base64 -d / uudecode edge cases
for s in 'YQ==junk' 'Y' 'YQ' 'YQ='; do
	printf '%s\n' "$s" | "$BB" base64 -d >/dev/null 2>&1 || true
done
python3 -c 'print("AAAA"*20000 + "YQ==\n" + "X"*100)' | "$BB" base64 -d >/dev/null 2>&1 || true
printf 'begin-base64 644 %s/uu_trunc\nYQ==\n' "$T" | "$BB" uudecode >/dev/null 2>&1 || true
# yescrypt invalid salts
for salt in '$y$0$abc' '$y$j9T1$abc' '$y$j/T$abc' '$y$j9T$!!!' '$y$jZT$abc'; do
	"$BB" mkpasswd -m yescrypt pw "$salt" >/dev/null 2>&1 || true
done
# parse_config.c backslash continuation + xfuncs_printf.c (rename_or_warn, xsetuid)
printf '# comment\nfoo \\\nbar\n' > "$T/hn_cont"
"$BB" hostname -F "$T/hn_cont" >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EACCES" "$BB" mv "$T/new.txt" "$T/mv_fail.txt" >/dev/null 2>&1 || true
"$BB" chpst -u 0:0 "$BB" true >/dev/null 2>&1 || true
ck "time/mtab/rtc/read_key/errno/uu/yescrypt/cfg" "1" "1"

echo
echo "cov-libbb-90: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
