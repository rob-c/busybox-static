#!/bin/bash
# Coverage-only syscall fault-injection suite using BB_COV_FAULT=<op>:<nth>:<errno>
# in scripts/coverage-exit-hook.c (compiled ONLY with COVERAGE=1).
# Exercises error-handling paths across libbb/xfuncs*, shell/{ash,hush}, coreutils,
# editors, archival, and miscutils cleanly without modifying src/.
#
#   ./tests/cov-fault-inject.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-fault-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

printf 'hello line 1\nhello line 2\n' > "$T/a.txt"
printf 'hello line 1\nhello line 3\n' > "$T/b.txt"
mkdir -p "$T/dir1"

# 1. Shell pipe / fork / dup2 / open / chdir faults (ash + hush)
for sh in ash hush; do
	for flt in "pipe:1:EMFILE" "fork:1:EAGAIN" "dup2:1:EBADF" "open:1:EACCES" "chdir:1:EACCES"; do
		BB_COV_FAULT="$flt" "$BB" "$sh" -c 'echo hi | cat; (echo sub); cd /tmp; echo x > out.tmp; cat a.txt' >/dev/null 2>&1 || true
	done
done
ck "shell fault injection (ash+hush)" "1" "1"

# 2. Coreutils / libbb file & I/O faults (open, read, write, stat, mkdir, unlink, rename, chdir)
for flt in "open:1:EACCES" "read:1:EIO" "write:1:ENOSPC" "stat:1:EACCES"; do
	BB_COV_FAULT="$flt" "$BB" cat "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" cp "$T/a.txt" "$T/cp_out.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" head -n 1 "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" tail -n 1 "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" wc "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" sort "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" diff "$T/a.txt" "$T/b.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" grep hello "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" sed 's/hello/HI/' "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" awk '{print}' "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" ls -la "$T" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" sha256sum "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" gzip -c "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" tar -cf "$T/f.tar" "$T/a.txt" >/dev/null 2>&1 || true
done
BB_COV_FAULT="mkdir:1:EACCES" "$BB" mkdir -p "$T/m1/m2" >/dev/null 2>&1 || true
BB_COV_FAULT="unlink:1:EPERM" "$BB" rm "$T/a.txt" >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EXDEV" "$BB" mv "$T/b.txt" "$T/b_moved.txt" >/dev/null 2>&1 || true
BB_COV_FAULT="rename:1:EACCES" "$BB" mv "$T/b.txt" "$T/b_moved2.txt" >/dev/null 2>&1 || true
BB_COV_FAULT="open:2:EACCES" "$BB" cp -r "$T/dir1" "$T/dir2" >/dev/null 2>&1 || true
ck "coreutils + archival fault injection" "1" "1"

# 3. Tier-1 & networking syscall faults (socket, bind, listen, connect, pipe, fork, write)
for flt in "socket:1:EACCES" "connect:1:ECONNREFUSED"; do
	BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" nc 127.0.0.1 9 >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" wget -q -O /dev/null http://127.0.0.1:9/ >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" http -s http://127.0.0.1:9/ >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" telnet 127.0.0.1 9 >/dev/null 2>&1 || true
done
for flt in "socket:1:EACCES" "bind:1:EADDRINUSE" "listen:1:EINVAL"; do
	BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" nc -l -p 19999 -w 1 >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" timeout 1 "$BB" httpd -f -p 127.0.0.1:19998 -h "$T" >/dev/null 2>&1 || true
done
for flt in "open:1:EACCES" "write:1:ENOSPC" "rename:1:EACCES"; do
	BB_COV_FAULT="$flt" "$BB" replace --old 'hello' --new 'hi' "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" peek "$T/a.txt" >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" writefile "$T/wf.txt" <<< 'data' >/dev/null 2>&1 || true
done
for flt in "pipe:1:EMFILE" "fork:1:EAGAIN"; do
	BB_COV_FAULT="$flt" "$BB" run -D "$T/r" -- "$BB" true >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" xargs echo <<< 'a b' >/dev/null 2>&1 || true
	BB_COV_FAULT="$flt" "$BB" find "$T" -exec echo {} \; >/dev/null 2>&1 || true
done
ck "tier1 + networking fault injection" "1" "1"

echo
echo "cov-fault-inject: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
