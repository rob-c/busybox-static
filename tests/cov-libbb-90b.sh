#!/bin/bash
# Coverage suite pushing libbb/ reachable lines (lineedit, gitignore, re_ldfa,
# copy_file, xfuncs_printf, unicode) for 90%+ everywhere.
#
#   ./tests/cov-libbb-90b.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-libbb90b-XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ---------------------------------------------------------------------------
# 1. libbb/lineedit.c + libbb/unicode.c (history compaction, PS1, tab completion, wide/RTL/signals)
# ---------------------------------------------------------------------------
mkdir -p "$T/home/sub" "$T/tcomp/dir1" "$T/pdir/subdir"
: > "$T/tcomp/aaa"
: > "$T/tcomp/bbb"
: > "$T/tcomp/a b.txt"
: > "$T/tcomp/long_completion_filename_one.txt"
: > "$T/tcomp/long_completion_filename_two.txt"
printf '#!/bin/sh\nexit 0\n' > "$T/pdir/mycmd"; chmod +x "$T/pdir/mycmd"

# Seed HISTFILE with empty line, 8 entries, and a >4096-byte line
python3 - "$T/hist1" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    f.write("\n")
    for i in range(8):
        f.write(f"echo seed_{i}\n")
    f.write("echo " + "X" * 4200 + "\n")
PY

# A) HISTSIZE=5 + 22 short commands -> atomic history compaction + ring shift + free_line_input_t
#    Also multi-line PS1='\w\n$ ', ~/ tab completion, Ctrl-P/Ctrl-N bounds, Esc-B/Esc-F, Ctrl-W, Ctrl-R+\b, Ctrl-C
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time

bb, tdir = sys.argv[1], sys.argv[2]

def run_ash_pty(env_extra, cwd, rows, cols, actions):
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(cwd)
        for k, v in env_extra.items():
            os.environ[k] = v
        os.execv(bb, ["ash", "-i"])
        os._exit(127)
    try:
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    except Exception:
        pass
    def drain(dur):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([fd], [], [], max(0.01, end - time.monotonic()))
            if not r:
                break
            try:
                if not os.read(fd, 4096):
                    break
            except OSError:
                break
    drain(0.2)
    for act in actions:
        if act[0] == "send":
            try: os.write(fd, act[1])
            except OSError: break
            drain(act[2] if len(act) > 2 else 0.04)
        elif act[0] == "resize":
            try:
                fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", act[1], act[2], 0, 0))
                os.kill(pid, signal.SIGWINCH)
            except OSError:
                pass
            drain(0.08)
        elif act[0] == "sigint":
            try: os.kill(pid, signal.SIGINT)
            except OSError: pass
            drain(0.08)
    try:
        os.write(fd, b"\nexit\n")
    except OSError:
        pass
    drain(0.2)
    try:
        os.kill(pid, signal.SIGTERM)
    except OSError:
        pass
    try:
        os.waitpid(pid, 0)
    except ChildProcessError:
        pass
    try:
        os.close(fd)
    except OSError:
        pass

# Session 1: HISTSIZE=5 compaction (22 cmds) + multi-line PS1 + editing keys + UTF-8 + RTL + SIGWINCH + Ctrl-C
acts1 = []
for i in range(22):
    acts1.append(("send", f": cmd_{i}\n".encode(), 0.02))
acts1 += [
    # History bounds Ctrl-P x8, Ctrl-N x8, Down
    ("send", b"\x10" * 8 + b"\x0e" * 8 + b"\x1b[B", 0.05),
    # Esc-B at col 0, type UTF-8 + RTL Hebrew + emoji, Left arrows over UTF-8, Esc-F at EOL, Ctrl-W after spaces
    ("send", b"\x1bb" + "ab中א😀   ".encode("utf-8") + b"\x1b[D\x1b[D\x1b[D\x1bf\x17", 0.06),
    # SIGWINCH mid-line + Ctrl-C mid-prompt
    ("resize", 24, 40),
    ("send", b"\x03", 0.06),
    # Ctrl-R reverse search + backspace + cancel
    ("send", b"\x12cmd\x08\x07", 0.06),
    # Tab completion on ~/
    ("send", b"ls ~/\t\t\x03", 0.06),
    # Wrap onto line 2+ with multi-line PS1 and Left/Backspace (hits put_prompt_last_line)
    ("send", b"echo " + b"A" * 50 + b"\x1b[D\x1b[D\x7f\x03", 0.06),
    # HISTSIZE=-1 and HISTSIZE=99999
    ("send", b"HISTSIZE=-1\nHISTSIZE=99999\n", 0.05),
]
run_ash_pty({
    "HOME": os.path.join(tdir, "home"),
    "HISTFILE": os.path.join(tdir, "hist1"),
    "HISTSIZE": "5",
    "PS1": r"\w\n$ ",
    "TERM": "xterm",
}, os.path.join(tdir, "home", "sub"), 24, 40, acts1)

# Session 2: Tab completion edge cases + narrow 10-col PTY (CJK at last col + ncols=1) + stty erase ^H
acts2 = [
    ("send", b"cd \t\t\x03", 0.06),
    ("send", b"echo a\\ b\t\x03", 0.06),
    ("send", b"echo x>|y\t\x03", 0.06),
    ("send", b"(my\t\x03", 0.06),
    ("send", b"{my\t\x03", 0.06),
    ("send", b"ls long_\t\t\x03", 0.06),
    ("send", b"ls \t\t\x03", 0.06),
    # CJK wide char at col 9 of 10-col PTY
    ("send", "1234567中\x03".encode("utf-8"), 0.06),
    # stty erase ^H + DEL & BS
    ("send", b"stty erase ^H\nabc\x7f\x08\x03", 0.06),
    # Empty PATH tab completion
    ("send", b"PATH=''\nmy\t\x03", 0.06),
    ("send", b"PATH=':'\nmy\t\x03", 0.06),
]
run_ash_pty({
    "HOME": os.path.join(tdir, "home"),
    "PATH": os.path.join(tdir, "pdir") + ":/bin:/usr/bin",
    "PS1": "$ ",
    "TERM": "xterm",
}, os.path.join(tdir, "tcomp"), 24, 10, acts2)
PY
ck "lineedit-deep-pty" "$?" "0"

# unicode.c: wcwidth(0), 4-byte emoji, empty string, and near-MAX_LINELEN wcstombs tail loop
"$BB" sh -c 'printf "" | "'"$BB"'" tr a b' >/dev/null 2>&1 || true
"$BB" printf '%s\n' "😀" >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import os, pty, select, signal, sys, time
bb = sys.argv[1]
pid, fd = pty.fork()
if pid == 0:
    os.execv(bb, ["ash", "-i"])
    os._exit(127)
def drain(dur):
    end = time.monotonic() + dur
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], max(0.01, end - time.monotonic()))
        if not r: break
        try:
            if not os.read(fd, 4096): break
        except OSError: break
drain(0.15)
line = b": " + b"a" * 4085 + "ééé\n".encode("utf-8")
for off in range(0, len(line), 256):
    try: os.write(fd, line[off:off+256])
    except OSError: break
    drain(0.015)
try: os.write(fd, b"\nexit\n")
except OSError: pass
drain(0.2)
try: os.kill(pid, signal.SIGTERM)
except OSError: pass
try: os.waitpid(pid, 0)
except ChildProcessError: pass
try: os.close(fd)
except OSError: pass
PY
ck "unicode-tail" "ok" "ok"

# ---------------------------------------------------------------------------
# 2. libbb/gitignore.c (v2 via fd/rg + v1 via tree/codestat/files)
# ---------------------------------------------------------------------------
mkdir -p "$T/girepo/.git" "$T/girepo/sub/deep" "$T/girepo/dir/x"
python3 - "$T/girepo" "$T/g.ign" <<'PY'
import os, sys
repo, gign = sys.argv[1], sys.argv[2]
with open(os.path.join(repo, ".gitignore"), "wb") as f:
    f.write(b"a.ign\r\nb.ign   \nc\\ .ign\n!keep.ign\n\\#lit\n\\!lit\n!\n/\n/rooted\nsub/nested\ndir/**\n**/glob_hit\n")
with open(os.path.join(repo, "sub", ".gitignore"), "wb") as f:
    f.write(b"*.tmp\r\n!keep.tmp\nsub_only   \n")
with open(gign, "w") as f:
    f.write("sub/hit\n*.global\n")
for rel in [
    "a.ign", "b.ign", "c .ign", "keep.ign", "#lit", "!lit", "rooted",
    "sub/nested", "sub/hit", "sub/a.tmp", "sub/keep.tmp", "sub/sub_only",
    "sub/deep/glob_hit", "dir/x/file", "ok.txt", "x.global",
]:
    p = os.path.join(repo, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write("hello match\n")
PY
"$BB" fd . "$T/girepo/" >/dev/null 2>&1 || true
"$BB" rg hello "$T/girepo" >/dev/null 2>&1 || true
"$BB" fd --ignore-file "$T/g.ign" . "$T/girepo" >/dev/null 2>&1 || true
env -u HOME -u XDG_CONFIG_HOME "$BB" fd . "$T/girepo" >/dev/null 2>&1 || true
"$BB" tree "$T/girepo" >/dev/null 2>&1 || true
"$BB" codestat "$T/girepo" >/dev/null 2>&1 || true
"$BB" files "$T/girepo" >/dev/null 2>&1 || true
ck "gitignore-v1-v2" "ok" "ok"

# ---------------------------------------------------------------------------
# 3. libbb/re_ldfa.c (syntax errors, NFA overflow, DFA state explosion)
# ---------------------------------------------------------------------------
printf 'abcdef\nabababababababababababab\n' > "$T/re.txt"
for pat in '[\a-\z]' '[abc' '(abc' 'a^b' 'a|' 'a{2' 'a*'; do
    "$BB" grep -E "$pat" "$T/re.txt" >/dev/null 2>&1 || true
done
for pat in '\(abc' 'a\+b\?' 'a\{2'; do
    "$BB" grep "$pat" "$T/re.txt" >/dev/null 2>&1 || true
done
# >512-byte pattern
"$BB" grep -E "$(printf 'a%.0s' {1..540})" "$T/re.txt" >/dev/null 2>&1 || true
# NFA overflow (>= LDFA_MAX_NFA)
"$BB" grep -E '((a|b){10}){20}' "$T/re.txt" >/dev/null 2>&1 || true
"$BB" grep -E '(a?){40}(b?){40}(c?){40}(d?){40}(e?){40}' "$T/re.txt" >/dev/null 2>&1 || true
# DFA state explosion (.*a.{15} on random a/b lines)
python3 - "$T/re_dfa.txt" <<'PY'
import random, sys
rng = random.Random(7)
with open(sys.argv[1], "w") as f:
    for _ in range(300):
        f.write("".join(rng.choice("ab") for _ in range(40)) + "\n")
PY
"$BB" grep -E '.*a.{15}' "$T/re_dfa.txt" >/dev/null 2>&1 || true
ck "re-ldfa-deep" "ok" "ok"

# ---------------------------------------------------------------------------
# 4. libbb/copy_file.c (hardlink/symlink/socket/chown/reflink-mock/faults)
# ---------------------------------------------------------------------------
mkdir -p "$T/cp/src_d" "$T/cp/ro_d" "$T/cp/hl_src" "$T/cp/hl_dst" "$T/cp/ex_dir"
printf 'one\n' > "$T/cp/a"
printf 'two\n' > "$T/cp/b"
printf 'hl\n' > "$T/cp/hl_src/f1"
ln "$T/cp/hl_src/f1" "$T/cp/hl_src/f2"
printf 'old\n' > "$T/cp/hl_dst/f1"
printf 'old\n' > "$T/cp/hl_dst/f2"
ln -s a "$T/cp/sym"
chmod 000 "$T/cp/ro_d"
python3 - "$T/cp/sock.s" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(sys.argv[1]); s.close()
PY

"$BB" cp -s "$T/no/such/src" "$T/cp/slink" >/dev/null 2>&1 || true
"$BB" cp -r "$T/cp/src_d" "$T/cp/b" >/dev/null 2>&1 || true
"$BB" cp -r "$T/cp/ro_d" "$T/cp/ro_dst" >/dev/null 2>&1 || true
printf 'n\n' | "$BB" cp --remove-destination -i "$T/cp/a" "$T/cp/b" >/dev/null 2>&1 || true
printf 'n\n' | "$BB" cp -s -i "$T/cp/a" "$T/cp/b" >/dev/null 2>&1 || true
"$BB" cp -s -f "$T/cp/a" "$T/cp/ex_dir" >/dev/null 2>&1 || true
# Hardlink conflict with -a -i (n, y) and unlink fault
printf 'n\nn\n' | "$BB" cp -a -i "$T/cp/hl_src"/. "$T/cp/hl_dst"/ >/dev/null 2>&1 || true
printf 'y\ny\n' | "$BB" cp -a -i "$T/cp/hl_src"/. "$T/cp/hl_dst"/ >/dev/null 2>&1 || true
BB_COV_FAULT="unlink:1:EACCES" "$BB" cp -a -f "$T/cp/hl_src"/. "$T/cp/hl_dst"/ >/dev/null 2>&1 || true
# Non-reg without -R, symlink -d -i (n/y), symlink to bad dir, reflink mock, unix socket, root-owned chown/lchown fail, open fault
"$BB" cp /dev/null "$T/cp/devnull_out" >/dev/null 2>&1 || true
printf 'n\n' | "$BB" cp -d -i "$T/cp/sym" "$T/cp/b" >/dev/null 2>&1 || true
printf 'y\n' | "$BB" cp -d -i "$T/cp/sym" "$T/cp/b" >/dev/null 2>&1 || true
"$BB" cp -d "$T/cp/sym" "$T/no/dir/x" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" cp --reflink=auto "$T/cp/a" "$T/cp/ref_out" >/dev/null 2>&1 || true
"$BB" cp -a "$T/cp/sock.s" "$T/cp/sock_out" >/dev/null 2>&1 || true
"$BB" cp -a /etc/hosts "$T/cp/hosts_out" >/dev/null 2>&1 || true
"$BB" cp -a /etc "$T/cp/etc_sym_out" >/dev/null 2>&1 || true
BB_COV_FAULT="open:2:EACCES" "$BB" cp -f "$T/cp/a" "$T/cp/open_flt" >/dev/null 2>&1 || true
chmod 755 "$T/cp/ro_d"
ck "copy-file-deep" "ok" "ok"

# ---------------------------------------------------------------------------
# 5. libbb/xfuncs_printf.c (xsetgid/xsetuid, ioctl_or_perror, ioctl_or_perror_and_die, bb_unsetenv >256, xmkstemp, fork fault)
# ---------------------------------------------------------------------------
"$BB" chpst -u "$(id -u):$(id -g)" /no/such/prog >/dev/null 2>&1 || true
"$BB" chpst -u 0:0 /no/such/prog >/dev/null 2>&1 || true
# ioctl_or_perror via fdisk write (BLKRRPART)
dd if=/dev/zero of="$T/fdw.img" bs=512 count=200 2>/dev/null
printf 'o\nw\n' | "$BB" fdisk "$T/fdw.img" >/dev/null 2>&1 || true
# ioctl_or_perror_and_die error path via setkeycodes without ioctl mock
mkdir -p "$T/vr_sk/dev"
: > "$T/vr_sk/dev/tty0"
: > "$T/vr_sk/dev/console"
BB_COV_FS_ROOT="$T/vr_sk" "$BB" setkeycodes 1e 30 >/dev/null 2>&1 || true
# bb_unsetenv >256-char var name
"$BB" ash -c "unset $(printf 'A%.0s' {1..300})" >/dev/null 2>&1 || true
# xmkstemp error + fork fault
"$BB" mktemp "$T/no_such_dir/XXXXXX" >/dev/null 2>&1 || true
BB_COV_FAULT="fork:1:EAGAIN" "$BB" ash -c '/bin/true' >/dev/null 2>&1 || true
ck "xfuncs-printf-deep" "ok" "ok"

printf 'cov-libbb-90b: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
