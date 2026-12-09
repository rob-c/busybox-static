#!/usr/bin/env python3
"""Which commands does the model actually run, and how much of that is busybox?

    ./scripts/applet-census.py [DAYS] [TARGET]      # default 14 days, target 0.90

Reads every session JSONL under ~/.pi/agent/sessions touched in the last DAYS
days, pulls the shell command out of each tool call, splits it the way a shell
would (";" "|" "&&" "$(...)" backticks, find -exec, xargs, sh -c), and counts the
command head — the program that runs. Heredoc bodies are dropped (they are file
content), "VAR=/path/tool" assignments are resolved, "busybox APPLET" counts as
APPLET, and a bare word that is not on PATH is treated as a parse artefact.

Output: coverage by invocation and by tool call, the uncovered heads ranked, and
the greedy set of extra tool names that would reach TARGET. Interpreter calls
(python, python3, node, ...) are reported separately: no applet replaces them, so
they are a different denominator, not a gap an applet can close.
"""
import json
import os
import shutil
import re
import subprocess
import sys
from collections import Counter, defaultdict

DAYS = int(sys.argv[1]) if len(sys.argv) > 1 else 14
TARGET = float(sys.argv[2]) if len(sys.argv) > 2 else 0.90
SESS = os.path.expanduser("~/.pi/agent/sessions")

SHELL_KEYWORDS = {
    "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done",
    "case", "esac", "function", "select", "time", "!", "{", "}", "[[", "]]",
    "in", "return", "break", "continue", "local", "export", "set", "shift",
    "unset", "read", "declare", "typeset", "trap", "wait", "eval", "exec",
    "source", ".", ":", "true", "false", "alias", "umask", "ulimit", "exit",
}
WRAPPERS = {"sudo", "nohup", "env", "command", "builtin", "nice", "stdbuf",
            "caffeinate", "xargs", "doas", "ionice", "chrt"}
BUILTINS = {
    "source", "busybox",
    "cd", "echo", "printf", "test", "pwd", "type", "hash", "jobs", "fg", "bg",
    "kill", "pushd", "popd", "dirs", "getopts", "let", "mapfile", "readarray",
    "shopt", "history", "disown", "help", "logout", "suspend", "times", "caller",
}


def busybox_applets():
    """Names the packaged build answers to."""
    out = set()
    for path in (
        os.path.expanduser("~/.pi/agent/bin/busybox"),
        "/Users/rcurrie/src/busybox-static/dist/darwin-arm64/bin/busybox",
    ):
        if os.path.exists(path):
            try:
                text = subprocess.run([path, "--list"], capture_output=True, text=True, timeout=20).stdout
                out.update(text.split())
            except Exception:
                pass
    return out


HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")


def strip_heredocs(command):
    """Drop heredoc bodies: they are file content, not commands."""
    out, skipping = [], None
    for line in command.split("\n"):
        if skipping is not None:
            if line.strip() == skipping:
                skipping = None
            continue
        out.append(line)
        m = HEREDOC.search(line)
        if m:
            skipping = m.group(2)
    return "\n".join(out)


REDIR = re.compile(r"(\d*|&)[<>]{1,2}&?(\d*|-)?")
ASSIGN = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=")
SKIP_HEADS = {"for", "case", "select", "while", "until", "if"}


def shell_segments(command):
    """Split a command line into (segment_text) pieces, respecting quotes."""
    segs, cur = [], []
    i, n = 0, len(command)
    quote = None
    while i < n:
        c = command[i]
        if quote:
            cur.append(c)
            if c == "\\" and quote == '"' and i + 1 < n:
                cur.append(command[i + 1]); i += 2; continue
            if c == quote:
                quote = None
            i += 1
            continue
        if c in "'\"":
            quote = c; cur.append(c); i += 1; continue
        if c == "\\" and i + 1 < n:
            cur.append(c); cur.append(command[i + 1]); i += 2; continue
        if c == "\n" or c == ";" or c == "|" or c == "&" or c == "(" or c == ")":
            segs.append("".join(cur)); cur = []
            i += 1
            continue
        if c == "`" or (c == "$" and i + 1 < n and command[i + 1] == "("):
            # command substitution: the inner text is a command too
            segs.append("".join(cur)); cur = []
            i += 2 if c == "$" else 1
            continue
        cur.append(c); i += 1
    segs.append("".join(cur))
    return [s for s in (x.strip() for x in segs) if s]


def words(segment):
    return [w for w in re.findall(r"""[^\s'"]+|'[^']*'|"[^"]*" """.strip(), segment + " ")]


VALUE_OPTS = {"-u", "-g", "-n", "-c", "-s", "-p", "-C", "-i", "-o", "-e",
              "-d", "-L", "-P", "-R", "-T", "-I", "-a", "-b", "-m", "-w", "-t"}


def heads_in(command, depth=0, stats=None):
    """Command heads this command line runs, including -exec, xargs and sh -c."""
    found = []
    if depth > 3:
        return found
    # `VAR=/path/tool` in the same command: the head may be `$VAR`
    env = {k: v for (k, _q, v) in
           re.findall(r"(?:^|[;\s&|(])([A-Za-z_][A-Za-z0-9_]*)=(['\"]?)([^\s;|&)'\"]+)\2", command)}
    # redirections are plumbing, not commands: 2>&1, >/dev/null, <file
    command = REDIR.sub(" ", command)
    for seg in shell_segments(command):
        ws = words(seg)
        if not ws:
            continue
        first = ws[0].strip("'\"")
        if first in (".", "source"):
            continue          # a sourced file is data for the shell, not a program
        if first in SKIP_HEADS:
            continue          # `for i in ...`: the loop variable is not a command
        if not re.match(r"^[A-Za-z0-9_./+~:-]+$", first) and not first.startswith("$"):
            continue          # a fragment (option, number, quote) is not a command
        # drop leading assignments and shell keywords
        k = 0
        while k < len(ws):
            w = ws[k].strip("'\"")
            if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", w) or w in SHELL_KEYWORDS:
                k += 1
                continue
            break
        if k >= len(ws):
            continue
        head = ws[k].strip("'\"")
        if head.startswith("$"):
            # `$BB run ...`: resolve against this command's own assignments
            name = re.match(r"^\$\{?([A-Za-z_][A-Za-z0-9_]*)", head)
            value = env.get(name.group(1)) if name else None
            if not value:
                if stats is not None:
                    stats["variable"] += 1
                continue
            head = os.path.basename(value)
        was_path = "/" in head
        if head.startswith("-") or "=" in head or head.endswith(":") or re.match(r"^\d", head):
            if stats is not None:
                stats["fragment"] += 1
            continue          # a fragment (option, number, quote) is not a command
        rest = ws[k + 1:]
        if head in WRAPPERS:
            # xargs CMD / sudo CMD / env FOO=1 CMD: the real head is after it
            j = 0
            while j < len(rest):
                w = rest[j].strip("'\"")
                if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", w):
                    j += 1
                    continue
                if w.startswith("-"):
                    j += 2 if (w in VALUE_OPTS and j + 1 < len(rest) and not rest[j + 1].startswith("-")) else 1
                    continue
                break
            if j < len(rest):
                found.extend(heads_in(" ".join(rest[j:]), depth + 1))
            continue
        if head == "timeout":
            j = 1
            while j < len(rest) and rest[j].startswith("-"):
                j += 1
            j += 1  # the duration
            if j < len(rest):
                found.extend(heads_in(" ".join(rest[j:]), depth + 1))
            continue
        if head in ("sh", "bash", "ash", "zsh", "dash", "busybox"):
            # busybox APPLET ..., or sh -c 'script'
            if head == "busybox" and rest:
                for j, w in enumerate(rest):
                    ww = w.strip("'\"")
                    if ww in ("sh", "ash", "hush"):
                        continue
                    if not ww.startswith("-"):
                        found.append(ww)
                        break
                continue
            for j, w in enumerate(rest):
                ww = w.strip("'\"")
                if ww == "-c" and j + 1 < len(rest):
                    script = " ".join(rest[j + 1:]).strip("'\"")
                    found.extend(heads_in(script, depth + 1))
                    break
            continue
        if head == "find":
            # find ... -exec CMD ... ;
            for j, w in enumerate(rest):
                if w.strip("'\"") in ("-exec", "-execdir", "-ok"):
                    found.extend(heads_in(" ".join(rest[j + 1:]), depth + 1))
                    break
            found.append("find")
            continue
        base = os.path.basename(head)
        if not was_path and not ARTIFACT_OK(base):
            if stats is not None:
                stats["artifact"] += 1
            continue
        found.append(base)
    return found


def tool_commands(path):
    """(command, tool name) for every shell-shaped tool call in one session."""
    try:
        lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        return
    for line in lines:
        try:
            d = json.loads(line)
        except Exception:
            continue
        if d.get("type") != "message":
            continue
        msg = d.get("message") or {}
        content = msg.get("content")
        if not isinstance(content, list):
            continue
        if msg.get("role") == "assistant":
            for part in content:
                if not isinstance(part, dict) or part.get("type") != "toolCall":
                    continue
                args = part.get("arguments") or {}
                cmd = args.get("command") or args.get("cmd")
                if isinstance(cmd, str) and cmd.strip():
                    yield (cmd, part.get("name") or "?")
                elif isinstance(args.get("argv"), list):
                    yield (" ".join(str(x) for x in args["argv"]), part.get("name") or "?")


STATS = {"variable": 0, "fragment": 0, "artifact": 0}
_WHICH: dict = {}
APPLETS = set()


def ARTIFACT_OK(name):
    """A bare word that no shell could run is a parse artefact, not a command."""
    if name in APPLETS or name in BUILTINS:
        return True
    if name not in _WHICH:
        _WHICH[name] = shutil.which(name) is not None
    return _WHICH[name]


def main():
    global APPLETS
    applets = busybox_applets()          # what the installed build answers to
    repo_extra = set()
    for line in open("/tmp/applets-repo.txt"):
        if line.strip():
            repo_extra.add(line.strip())
    repo_now = set(applets) | repo_extra | {"rg", "fd"}
    APPLETS = set(applets) | repo_extra
    cutoff = int((__import__("time").time() - DAYS * 86400) * 1000)
    sessions = []
    for root, _dirs, files in os.walk(SESS):
        for name in files:
            if not name.endswith(".jsonl"):
                continue
            p = os.path.join(root, name)
            if os.path.getmtime(p) * 1000 < cutoff:
                continue
            sessions.append(p)

    calls = 0
    invocations = 0
    heads = Counter()
    calls_with = Counter()
    covered_calls = 0
    per_tool = Counter()
    git_sub = Counter()
    examples = defaultdict(list)

    call_heads = []   # the distinct heads of each tool call
    for p in sorted(sessions):
        for cmd, tool in tool_commands(p):
            cmd = strip_heredocs(cmd)
            calls += 1
            per_tool[tool] += 1
            got = heads_in(cmd, stats=STATS)
            if not got:
                covered_calls += 1   # pure shell builtins
                continue
            invocations += len(got)
            for m in re.finditer(r"\bgit\s+([a-z-]+)", cmd):
                git_sub[m.group(1)] += 1
            for m in re.finditer(r"\b(VAR|[A-Z][A-Z0-9_]*)=(\S+)", cmd):
                pass
            for h in got:
                heads[h] += 1
                if len(examples[h]) < 3:
                    examples[h].append(cmd.strip().splitlines()[0][:120])
            for h in set(got):
                calls_with[h] += 1
            call_heads.append(frozenset(got))
            if all((h in applets) or (h in BUILTINS) for h in got):
                covered_calls += 1

    total_calls = calls
    print(f"sessions: {len(sessions)} (last {DAYS} days)")
    print(f"shell tool calls: {total_calls}   simple-command invocations: {invocations}")
    print(f"tool mix: {dict(per_tool.most_common(8))}")
    cov_inv = sum(c for h, c in heads.items() if h in applets)
    cov_calls_inst = sum(1 for hs in call_heads if all((h in applets) or (h in BUILTINS) for h in hs))
    cov_inv_repo = sum(c for h, c in heads.items() if h in repo_now)
    cov_calls_repo = sum(1 for hs in call_heads if all((h in repo_now) or (h in BUILTINS) for h in hs))
    print(f"\ncovered by busybox today: {cov_inv}/{invocations} invocations ({100.0*cov_inv/max(invocations,1):.1f}%)")
    print(f"calls using only covered commands: {covered_calls}/{total_calls} ({100.0*covered_calls/max(total_calls,1):.1f}%)")
    print(f"\nif the current tree were deployed ({len(repo_now)} applet names):"
          f" {cov_inv_repo}/{invocations} invocations ({100.0*cov_inv_repo/max(invocations,1):.1f}%),"
          f" {cov_calls_repo}/{total_calls} calls ({100.0*cov_calls_repo/max(total_calls,1):.1f}%)")

    gap = [(h, c) for h, c in heads.items() if h not in repo_now and h not in BUILTINS]
    gap.sort(key=lambda x: -x[1])
    print(f"\nuncovered heads: {len(gap)} distinct, {sum(c for _, c in gap)} invocations")
    print(f"{'cmd':28s} {'inv':>5s} {'calls':>6s}  example")
    for h, c in gap[:45]:
        print(f"{h:28s} {c:5d} {calls_with[h]:6d}  {examples[h][0] if examples[h] else ''}")

    print(f"\nunresolved: {STATS['variable']} variable heads, {STATS['fragment']} fragments,"
          f" {STATS['artifact']} parse artefacts (all excluded)")
    print(f"\ngit subcommands: {dict(git_sub.most_common(15))}")

    GROUP = {
        "interpreter": {"python", "python3", "node", "deno", "bun", "perl", "ruby", "php", "java", "javac",
                        "pip", "pip3", "uv", "poetry", "source", "eval", "root", "clang++", "clang", "cc",
                        "g++", "gcc", "mvn", "mvnw", "gradle", "xrdfs", "xrdcp", "eos", "eos-mgm"},
        "pkg": {"npm", "npx", "yarn", "pnpm", "brew", "apt", "apt-get", "cargo", "go", "pipx"},
        "tooling": {"ruff", "mypy", "pytest", "mkdocs", "coverage", "black", "flake8", "eslint", "prettier", "tsc"},
        "scm": {"git", "gh", "git-lfs", "hub"},
        "net": {"curl", "wget", "ssh", "scp", "rsync", "nc", "dig", "nslookup", "ping", "openssl"},
        "build": {"make", "cmake", "ninja", "meson", "bazel", "just", "xcodebuild", "ld", "ar"},
        "binutils": {"objdump", "nm", "otool", "readelf", "strings", "strip", "dwarfdump", "size", "addr2line"},
        "container": {"docker", "docker-compose", "kubectl", "podman", "colima"},
        "harness": {"pi", "agent-browser", "busybox", "claude", "agy"},
    }
    def group_of(name):
        for g, names in GROUP.items():
            if name in names:
                return g
        if name.endswith((".sh", ".py", ".mjs", ".js", ".cjs", ".ts", ".pl", ".rb")):
            return "local-script"
        return "other"

    by_group = Counter()
    for h, c in gap:
        by_group[group_of(h)] += c
    print("\nuncovered invocations by kind:")
    for g, c in by_group.most_common():
        print(f"  {g:12s} {c:6d}  ({100.0*c/invocations:.1f}% of all invocations)")

    print("\ntop uncovered outside interpreter/tooling/pkg/container/harness/local-script:")
    EXCL = {"interpreter", "tooling", "pkg", "container", "harness", "local-script"}
    addressable = invocations - sum(c for h, c in gap if group_of(h) in EXCL)
    addressable_total = invocations - sum(by_group[g] for g in EXCL)
    cand = [(h, c) for h, c in gap if group_of(h) not in EXCL]
    print(f"  applet-addressable invocations: {addressable_total}"
          f"   covered today: {cov_inv} ({100.0*cov_inv/addressable_total:.1f}%)")
    run = cov_inv
    for h, c in cand[:22]:
        run += c
        print(f"  {h:22s} {c:6d}  ({group_of(h)})  -> {100.0*run/addressable_total:5.1f}% addressable")

    # what would a git applet alone give?
    git_inv = heads.get("git", 0) + heads.get("gh", 0)
    print(f"\nif a git applet existed: {cov_inv + heads.get('git', 0)}/{invocations}"
          f" = {100.0*(cov_inv + heads.get('git', 0))/invocations:.1f}% of invocations")
    # ---- greedy: which applets buy the most *calls* ----
    base = set(repo_now) | BUILTINS
    need = [set(c) - base for c in call_heads]
    need = [n for n in need if n]
    covered_now = total_calls - len(need)
    print(f"\ncall coverage: {covered_now}/{total_calls}"
          f" ({100.0*covered_now/total_calls:.1f}%); {len(need)} calls still need a non-busybox command")
    chosen = []
    while covered_now / total_calls < TARGET and need:
        cnt = Counter()
        for n in need:
            for h in n:
                cnt[h] += 1
        best, gain = cnt.most_common(1)[0]
        chosen.append((best, gain, group_of(best)))
        need = [n for n in need if best not in n]
        covered_now = total_calls - len(need)
        print(f"  +{best:22s} unblocks {gain:6d} calls -> {100.0*covered_now/total_calls:5.1f}% of tool calls")
    print(f"  applets needed for {TARGET*100:.0f}% of calls: {[c[0] for c in chosen]}")

    # minimal additional applet set to reach TARGET by invocation
    have = cov_inv
    picked, running = [], have
    for h, c in gap:
        if running / max(invocations, 1) >= TARGET:
            break
        picked.append((h, c))
        running += c
    print(f"\ncumulative reach of the ranked gap list (invocations):")
    run = cov_inv
    shown = 0
    for h, c in gap:
        run += c
        shown += 1
        if shown <= 25 or 100.0 * run / invocations >= 85:
            print(f"  +{h:24s} {c:6d} -> {100.0*run/invocations:5.1f}%")
        if 100.0 * run / invocations >= 92:
            break

    print(f"\nto reach {TARGET*100:.0f}% of invocations inside the applet-addressable set:")
    picked, running = [], cov_inv
    for h, c in picked:
        print(f"  {h:26s} +{c}")
    print(f"  => {running}/{invocations} = {100.0*running/max(invocations,1):.1f}%")

    # same, but by calls: add the command that unblocks the most calls
    have_calls = covered_calls
    picked2, running2 = [], have_calls
    remaining = dict(gap)
    blocked = Counter()
    for h, _c in gap:
        blocked[h] = calls_with[h]
    while running2 / max(total_calls, 1) < TARGET and blocked:
        h, c = blocked.most_common(1)[0]
        del blocked[h]
        picked2.append((h, c))
        running2 += c
    print(f"\nto reach {TARGET*100:.0f}% of tool calls, add these {len(picked2)} commands:")
    for h, c in picked2:
        print(f"  {h:26s} unblocks ~{c} calls")
    print(f"  => {running2}/{total_calls} = {100.0*running2/max(total_calls,1):.1f}% (upper bound: a call may need several)")


if __name__ == "__main__":
    main()
