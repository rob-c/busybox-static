#!/usr/bin/env python3
"""Account for every uncovered line, so a 100% claim is a measurement and not a hope.

`scripts/coverage.sh` answers "how much line coverage do we have?".  This answers the
only question that can turn that into a 100% claim: *for each of the remaining
uncovered lines, is it (a) reachable and therefore a bug in our test suite, or
(b) unreachable in this build for a reason written down next to it?*

The ledger is the answer, and it is enforced in both directions:

  * an uncovered line that no ledger entry covers          -> FAIL (unaccounted)
  * a ledger entry whose lines are now all covered         -> FAIL (stale)

The second direction is the one that keeps this honest over time.  Without it the
ledger silently rots into a list of excuses that stopped being true months ago,
and the "100%" it certifies is fiction.  Delete the entry when you cover the line;
the tool tells you which ones.

Categories, and how each one counts toward the 100% gate:

  testable       reachable, test just not written yet      COUNTS AGAINST the gate
  fault-inject   reachable only with an injected syscall   COUNTS AGAINST the gate
                 failure (scripts/coverage-fault-hook.*)
  platform       compiled into this target but only        excluded here, and must be
                 reachable on another OS (or CPU width)     COVERED in that target's
                                                            own run -- see --cross-check
  compile-dead   constant-false at compile time under this excluded, audited
                 config (if (ENABLE_FOO == 0) and friends)
  proven-dead    unreachable for a reason that is neither  excluded, audited
                 of the above; needs a real argument, not
                 "we could not think of a test"

So the gate arithmetic is:

    reachable = total_lines - uncovered_in(platform, compile-dead, proven-dead)
    reachable_pct = covered / reachable

and `--check` fails on any unaccounted line, any stale entry, and (with
--fail-under, default 100) any shortfall against reachable_pct.

Usage
    scripts/cov-ledger.py --check                    # the gate
    scripts/cov-ledger.py --check --target linux-arm64
    scripts/cov-ledger.py --report                   # summary + what is unaccounted
    scripts/cov-ledger.py --emit-missing             # candidate entries for the gaps
    scripts/cov-ledger.py --check --cross-check build/linux-arm64-cov
    scripts/cov-ledger.py --help-categories

Ledger files live in tests/coverage-ledger/.  `common.ledger` applies to every
target; `<target>.ledger` applies only when --target matches.  Format, one per line,
'#' starts a comment, reason runs to end of line:

    # path                        lines          category   reason
    src/shell/cttyhack.c          119-150        platform   "#ifdef __linux__: sysfs + VT_GETSTATE, linux-arm64 only"
    src/libbb/messages.c          412,418-420    proven-dead  only reached from applets this config does not build

`lines` accepts `N`, `N-M`, comma-separated groups, and `*` for the whole file.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LEDGER_DIR = os.path.join(ROOT, "tests", "coverage-ledger")

# Categories that are excluded from the reachable denominator, in report order.
EXCLUDED = ("platform", "compile-dead", "proven-dead")
# Categories that are still our problem: they hold the gate at < 100%.
OPEN = ("testable", "fault-inject")
CATEGORIES = OPEN + EXCLUDED

CATEGORY_HELP = """\
testable       Reachable in this build. A test is missing; write it. Counts against the gate.
fault-inject   Reachable only when a syscall fails. Needs an injected failure
               (scripts/coverage-fault-hook.*); the branch is real, so it counts against
               the gate until the injection exists.
platform       Compiled into this target but only reachable on another OS / CPU width.
               Excluded here ONLY because the other target's coverage run covers it:
               verify with --check --cross-check build/<other>-cov.
compile-dead   Constant-false under this config (if (ENABLE_FOO == 0), sizeof() arms,
               #if 0 blocks). Excluded; the audit is that the guard names the constant.
proven-dead    Unreachable for a reason that is not a guard and not a platform. The
               reason must be an argument (invariant from an earlier check, a table that
               cannot miss), not a shrug. Excluded, and re-audited when the file changes.
"""


# --------------------------------------------------------------------------- llvm-cov

def _tool(name: str) -> str:
    """Apple's llvm-cov/llvm-profdata, via xcrun -- the profile format must match the
    clang that produced the binary, and Homebrew's llvm emits a different version."""
    p = subprocess.run(["xcrun", "-f", name], capture_output=True, text=True)
    if p.returncode != 0:
        sys.exit(f"cov-ledger: xcrun could not find {name}: {p.stderr.strip()}")
    return p.stdout.strip()


LINE_RE = re.compile(r"^\s*(\d+)\|\s*(\d*)\|")


def uncovered_lines(build_dir: str, use_cache: bool = True) -> dict[str, set[int]]:
    """{src-relative path: {uncovered line numbers}} from `llvm-cov show`.

    llvm-cov prints one line per source line: `   12|      45|code`.  A blank count
    field means the line carries no instrumented region (comment, declaration), which
    is neither covered nor uncovered and must not appear in either total.  A count of
    `0` is an uncovered line.  The `report` totals are computed by the same tool from
    the same profile, so this extraction and the gate's percentage agree by
    construction rather than by luck.
    """
    binary = os.path.join(build_dir, "busybox_unstripped")
    merged = os.path.join(build_dir, "merged.profdata")
    for p in (binary, merged):
        if not os.path.exists(p):
            sys.exit(f"cov-ledger: missing {p}\n"
                     f"  run ./scripts/coverage.sh --all (or --rebuild) first")

    cache = os.path.join(build_dir, "uncovered-lines.tsv")
    stamp = f"{int(os.path.getmtime(merged))}"
    if use_cache and os.path.exists(cache):
        with open(cache) as fh:
            head = fh.readline()
            if head.rstrip("\n") == f"#stamp {stamp}":
                out: dict[str, set[int]] = defaultdict(set)
                for ln in fh:
                    p, _, n = ln.rstrip("\n").partition("\t")
                    if n:
                        out[p].add(int(n))
                return out

    llvm_cov = _tool("llvm-cov")
    ignore = r"(/vendor/|/usr/include|/Library/Developer/)"
    cmd = [llvm_cov, "show", binary, f"-instr-profile={merged}",
           f"-ignore-filename-regex={ignore}", "--format=text"]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        sys.exit(f"cov-ledger: llvm-cov show failed:\n{proc.stderr.strip()[:2000]}")

    src_prefix = os.path.join(ROOT, "src") + os.sep
    out = defaultdict(set)
    current = None
    for raw in proc.stdout.splitlines():
        m = LINE_RE.match(raw)
        if not m:
            # A filename header is the only non-annotated line ending in ':'.  Section
            # headers ('Files which contain no functions:') end in ':' too, so the
            # path prefix is what actually discriminates them -- headers would
            # otherwise be read as a file whose name is prose.
            name = raw.strip()
            if name.endswith(":"):
                name = name[:-1]
                current = name[len(src_prefix):] if name.startswith(src_prefix) else None
            continue
        if current is None:
            continue
        lineno, count = int(m.group(1)), m.group(2)
        if count and int(count) == 0:
            out[current].add(lineno)

    with open(cache, "w") as fh:
        fh.write(f"#stamp {stamp}\n")
        for p in sorted(out):
            for n in sorted(out[p]):
                fh.write(f"{p}\t{n}\n")
    return out


# --------------------------------------------------------------------------- ledger

RANGE_RE = re.compile(r"^(\d+)(?:-(\d+))?$")


class Entry:
    __slots__ = ("path", "start", "end", "category", "reason", "source", "lineno")

    def __init__(self, path, start, end, category, reason, source, lineno):
        self.path, self.start, self.end = path, start, end
        self.category, self.reason = category, reason
        self.source, self.lineno = source, lineno

    def covers(self, path: str, line: int) -> bool:
        return self.path == path and self.start <= line <= self.end

    def __str__(self):
        rng = f"{self.start}" if self.start == self.end else f"{self.start}-{self.end}"
        return f"{self.path}:{rng} [{self.category}] {self.reason}"


def parse_lines(spec: str) -> list[tuple[int, int]]:
    out = []
    for part in spec.split(","):
        part = part.strip()
        if part in ("*", "all"):
            out.append((1, 10 ** 9))
            continue
        m = RANGE_RE.match(part)
        if not m:
            raise ValueError(f"bad line range {part!r}")
        a = int(m.group(1))
        b = int(m.group(2)) if m.group(2) else a
        if b < a:
            raise ValueError(f"range {part!r} ends before it starts")
        out.append((a, b))
    return out


def load_ledger(target: str) -> list[Entry]:
    entries: list[Entry] = []
    names = ["common.ledger"]
    if target:
        names.append(f"{target}.ledger")
    for name in names:
        path = os.path.join(LEDGER_DIR, name)
        if not os.path.exists(path):
            continue
        with open(path) as fh:
            for lineno, raw in enumerate(fh, 1):
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                fields = line.split(None, 3)
                if len(fields) < 3:
                    sys.exit(f"cov-ledger: {name}:{lineno}: want "
                             f"'path lines category [reason]', got {line!r}")
                fpath, spec, category = fields[0], fields[1], fields[2]
                reason = fields[3].strip() if len(fields) > 3 else ""
                if len(reason) >= 2 and reason[0] == reason[-1] == '"':
                    reason = reason[1:-1]
                if category not in CATEGORIES:
                    sys.exit(f"cov-ledger: {name}:{lineno}: unknown category "
                             f"{category!r} (one of {', '.join(CATEGORIES)})")
                if not reason:
                    sys.exit(f"cov-ledger: {name}:{lineno}: {category} entry for "
                             f"{fpath} has no reason; an unreasoned exclusion is "
                             f"just a gap with better manners")
                try:
                    ranges = parse_lines(spec)
                except ValueError as exc:
                    sys.exit(f"cov-ledger: {name}:{lineno}: {exc}")
                for a, b in ranges:
                    entries.append(Entry(fpath, a, b, category, reason, name, lineno))
    return entries


# --------------------------------------------------------------------------- analysis

class Analysis:
    def __init__(self, uncovered, entries):
        self.uncovered = uncovered
        self.entries = entries
        self.total_uncovered = sum(len(v) for v in uncovered.values())
        self.by_cat: dict[str, int] = defaultdict(int)
        self.unaccounted: dict[str, list[int]] = defaultdict(list)
        self.stale: list[Entry] = []

        # index entries by path so accounting is O(lines)
        index = defaultdict(list)
        for e in entries:
            index[e.path].append(e)

        for path, lines in uncovered.items():
            for ln in sorted(lines):
                hits = [e for e in index.get(path, ()) if e.start <= ln <= e.end]
                if not hits:
                    self.unaccounted[path].append(ln)
                    continue
                # If entries disagree, the most favourable *open* category wins the
                # count only when nothing claims it as reachable: an entry marked
                # testable next to one marked platform is a real disagreement and is
                # reported rather than silently resolved.
                cats = {e.category for e in hits}
                if len(cats) > 1:
                    self.by_cat["ambiguous"] += 1
                    continue
                self.by_cat[cats.pop()] += 1

        # Anti-rot: every entry must still cover at least one uncovered line.
        for e in entries:
            if not any(e.start <= ln <= e.end for ln in uncovered.get(e.path, ())):
                self.stale.append(e)

    @property
    def accounted(self) -> int:
        """Lines with exactly one category, excluding the ambiguous ones.

        An ambiguous line is a modelling error (two entries disagree about whether
        the line is reachable), so counting it as accounted would let a disagreement
        pass the gate.
        """
        return sum(n for cat, n in self.by_cat.items() if cat != "ambiguous")

    @property
    def excluded(self) -> int:
        return sum(self.by_cat.get(c, 0) for c in EXCLUDED)

    @property
    def open(self) -> int:
        return sum(self.by_cat.get(c, 0) for c in OPEN)

    @property
    def ambiguous(self) -> int:
        return self.by_cat.get("ambiguous", 0)

    @property
    def unaccounted_total(self) -> int:
        return sum(len(v) for v in self.unaccounted.values())


def compress(lines: list[int]) -> str:
    """[1,2,3,7,9,10] -> '1-3,7,9-10'"""
    if not lines:
        return ""
    out = []
    start = prev = lines[0]
    for ln in lines[1:]:
        if ln == prev + 1:
            prev = ln
            continue
        out.append(f"{start}" if start == prev else f"{start}-{prev}")
        start = prev = ln
    out.append(f"{start}" if start == prev else f"{start}-{prev}")
    return ",".join(out)


def load_enabled_config(build_dir: str) -> dict[str, bool]:
    """{ENABLE_FOO: True/False} from the build's generated autoconf.h.

    A line inside `if (ENABLE_FOO)` with FOO off is compiled but can never be taken,
    so it is not a missing test -- it is a guard whose answer was already decided at
    build time.  Reading the values from the build's own header means the ledger's
    judgement follows the config instead of a hand-kept list that drifts.
    """
    out: dict[str, bool] = {}
    for rel in ("include/autoconf.h", "include2/autoconf.h", "autoconf.h"):
        p = os.path.join(build_dir, rel)
        if not os.path.exists(p):
            continue
        with open(p, errors="replace") as fh:
            for line in fh:
                m = re.match(r"#\s*define\s+(ENABLE_[A-Z0-9_]+)\s+(\d)", line)
                if m:
                    out[m.group(1)] = m.group(2) != "0"
    return out


ENABLE_REF = re.compile(r"\b(ENABLE_[A-Z0-9_]+)\b")
PLATFORM_REF = re.compile(
    r"__APPLE__|__linux__|__FreeBSD__|_WIN32|__MACH__|BSD_VISIBLE"
    r"|HAVE_(?:SYS_|STATFS|MEMFD|SENDFILE|PRCTL|MNTENT)|SYS_")


def _nearest_guard(src_lines: list[str], lineno: int, back: int = 25) -> str:
    """The conditional expression most likely guarding `lineno`.

    Only the NEAREST one is returned, and the scan stops at a `}` in column 0 (the
    end of an enclosing function).  Collecting every guard seen while walking back
    was the first version and it was useless: one `if (ENABLE_X)` early in a file
    then marked every later line as compile-dead too, which proposed a ledger that
    excused real gaps.  A shallow nearest-guard guess is occasionally wrong, which is
    why the result is printed as a suggestion and never applied automatically.
    """
    for i in range(lineno - 2, max(-1, lineno - 2 - back), -1):
        if i < 0 or i >= len(src_lines):
            return ""
        raw = src_lines[i]
        text = raw.strip()
        if text.startswith("}") and not raw.startswith((" ", "\t")):
            return ""          # end of the enclosing function: no guard inside it
        if text.startswith(("if (", "if(", "else if (", "else if(",
                            "#if ", "#ifdef ", "#ifndef ")):
            return text
    return ""


def classify(path: str, lines: list[int], src_dir: str,
             enabled: dict[str, bool]) -> dict[str, list[int]]:
    """Split one file's uncovered lines into {category: [lines]} by inspecting context.

    The result is a *proposal*: `compile-dead` when the enclosing guard names an
    ENABLE_ macro that this build sets to 0, `platform` when it names an OS/HAVE_
    condition, `testable` otherwise.  Every proposal carries the guard text as its
    reason so the ledger entry is auditable without re-deriving it.
    """
    full = os.path.join(src_dir, path)
    try:
        with open(full, errors="replace") as fh:
            src_lines = fh.readlines()
    except OSError:
        return {"testable": lines}

    buckets: dict[str, list[int]] = {}
    reasons: dict[int, str] = {}
    for ln in lines:
        guard = _nearest_guard(src_lines, ln)
        also = src_lines[ln - 1] if 0 < ln <= len(src_lines) else ""
        text = guard + " " + also
        cat = "testable"
        dead = [m for m in ENABLE_REF.findall(text) if enabled.get(m) is False]
        if dead:
            cat = "compile-dead"
            reasons[ln] = f"guarded by {dead[0]}=0 in this config"
        elif PLATFORM_REF.search(text):
            cat = "platform"
            m = PLATFORM_REF.search(text)
            reasons[ln] = f"branch on {m.group(0)}; covered by the other target's run"
        buckets.setdefault(cat, []).append(ln)
    return buckets


CATEGORY_ORDER = ("compile-dead", "platform", "testable")


def emit_missing(analysis: Analysis, src_dir: str | None = None,
                 enabled: dict[str, bool] | None = None) -> None:
    """A candidate ledger for the gaps, grouped per file and split by inferred category.

    With a config in hand the lines are proposed as `compile-dead` / `platform` /
    `testable`; without one everything is `testable`.  Nothing here is applied
    automatically: the point is to turn thousands of uncovered lines into a ledger a
    human can read and correct, and the gate keeps failing until it is corrected.
    """
    if not analysis.unaccounted:
        print("# nothing unaccounted")
        return
    print("# Candidate entries for unaccounted gaps.  `testable` means "
          "a test is missing;")
    print("# the other two are proposals from the source context -- confirm each before "
          "committing it.")
    counts: dict[str, int] = {}
    for path in sorted(analysis.unaccounted):
        lines = analysis.unaccounted[path]
        if src_dir and enabled is not None:
            buckets = classify(path, lines, src_dir, enabled)
        else:
            buckets = {"testable": lines}
        for cat in CATEGORY_ORDER:
            if cat not in buckets:
                continue
            counts[cat] = counts.get(cat, 0) + len(buckets[cat])
            print(f"{path}\t{compress(buckets[cat])}\t{cat}\t\"TODO: cover or justify\"")
    print()
    print(f"# {analysis.unaccounted_total} unaccounted line(s) in "
          f"{len(analysis.unaccounted)} file(s): "
          + ", ".join(f"{k} {v}" for k, v in sorted(counts.items())))


def cross_check(analysis: Analysis, other_dir: str) -> list[str]:
    """Every `platform` exclusion here must be COVERED in the other target's run.

    This is what makes 'excluded because another OS covers it' a fact instead of a
    promise: the Darwin ledger excludes a Linux-only branch, and the Linux run has to
    show a non-zero count for that line or the exclusion is refused.
    """
    other = uncovered_lines(other_dir)
    problems = []
    for e in analysis.entries:
        if e.category != "platform":
            continue
        other_unc = other.get(e.path)
        if other_unc is None:
            problems.append(f"{e} -- file absent from {other_dir}")
            continue
        span = range(e.start, e.end + 1)
        still_dead = [ln for ln in span if ln in other_unc]
        if len(still_dead) == len(span):
            problems.append(
                f"{e.path}:{compress(list(span))} is `platform` here but uncovered "
                f"in {os.path.basename(other_dir)} too -- nobody covers it")
        elif still_dead:
            problems.append(
                f"{e.path}:{compress(still_dead)} claimed `platform` but still "
                f"uncovered in {os.path.basename(other_dir)}")
    return problems


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True, description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", default=None, help="build dir (default: build/<target>-cov)")
    ap.add_argument("--target", default=os.environ.get("PI_COV_TARGET", "darwin-arm64"))
    ap.add_argument("--check", action="store_true", help="gate: fail on any gap")
    ap.add_argument("--fail-under", type=float, default=100.0,
                    help="reachable-line floor for --check (default 100)")
    ap.add_argument("--report", action="store_true", help="summary only")
    ap.add_argument("--emit-missing", action="store_true",
                    help="print candidate ledger entries for unaccounted lines")
    ap.add_argument("--cross-check", metavar="BUILD_DIR", default=None,
                    help="verify `platform` exclusions are covered in this build dir")
    ap.add_argument("--no-cache", action="store_true")
    ap.add_argument("--no-classify", action="store_true",
                    help="with --emit-missing, propose every gap as `testable` instead "
                         "of inferring compile-dead/platform from the source")
    ap.add_argument("--help-categories", action="store_true")
    ap.add_argument("--list-unaccounted", action="store_true",
                    help="print path:lines for every unaccounted line")
    args = ap.parse_args()

    if args.help_categories:
        print(CATEGORY_HELP, end="")
        return 0

    build = args.build or os.path.join(ROOT, "build", f"{args.target}-cov")
    if not os.path.isdir(build):
        sys.exit(f"cov-ledger: no build dir {build}")

    uncovered = uncovered_lines(build, use_cache=not args.no_cache)
    entries = load_ledger(args.target)
    a = Analysis(uncovered, entries)

    # Covered/total come from the same export the gate uses, so the arithmetic below
    # cannot drift from coverage.sh's percentage.
    json_path = os.path.join(build, "coverage.json")
    total = covered = 0
    if os.path.exists(json_path):
        import json
        with open(json_path) as fh:
            totals = json.load(fh)["data"][0]["totals"]["lines"]
        total, covered = totals["count"], totals["covered"]

    reachable = total - a.excluded
    pct = (covered * 100.0 / reachable) if reachable else 0.0

    print(f"target            {args.target}   ({os.path.relpath(build, ROOT)})")
    print(f"ledger            {len(entries)} entr{'y' if len(entries) == 1 else 'ies'} "
          f"from {LEDGER_DIR}")
    print(f"instrumented      {total:7d} lines, {covered} covered, {total - covered} uncovered")
    print("uncovered by category:")
    for cat in CATEGORIES + ("ambiguous",):
        n = a.by_cat.get(cat, 0)
        if n or cat in CATEGORIES:
            note = "  (counts against the gate)" if cat in OPEN else ""
            print(f"  {cat:<14} {n:6d}{note}")
    print(f"  {'unaccounted':<14} {a.unaccounted_total:6d}"
          + ("  <-- FAIL" if a.unaccounted_total else ""))
    print(f"reachable         {reachable:7d} lines  "
          f"(excluded {a.excluded} as platform/compile-dead/proven-dead)")
    print(f"reachable cover   {pct:.2f}%   (gate: {args.fail_under:g}%)")

    if args.list_unaccounted and a.unaccounted:
        print("\nunaccounted lines:")
        for path in sorted(a.unaccounted):
            print(f"  {path}:{compress(a.unaccounted[path])}")

    if args.emit_missing:
        print()
        enabled = load_enabled_config(build) if not args.no_classify else None
        emit_missing(a, os.path.join(ROOT, "src"), enabled)

    ok = True
    if a.unaccounted_total:
        ok = False
        if not args.emit_missing and not args.list_unaccounted:
            print("\nunaccounted files (top 20 by count; --list-unaccounted for all):")
            for path, lines in sorted(a.unaccounted.items(),
                                      key=lambda kv: -len(kv[1]))[:20]:
                print(f"  {len(lines):5d}  {path}:{compress(lines)}")
    if a.ambiguous:
        ok = False
        print(f"\n!! {a.ambiguous} line(s) claimed by two categories at once "
              f"(a line is either reachable or not; pick one)")
    if a.stale:
        ok = False
        print(f"\n!! {len(a.stale)} stale ledger entr{'y' if len(a.stale) == 1 else 'ies'} "
              f"(these lines are covered or gone -- delete the entry):")
        for e in a.stale[:20]:
            print(f"  {e.source}:{e.lineno}  {e}")
        if len(a.stale) > 20:
            print(f"  ... and {len(a.stale) - 20} more")
    if args.cross_check:
        problems = cross_check(a, args.cross_check)
        if problems:
            ok = False
            print(f"\n!! platform exclusions not covered in {args.cross_check}:")
            for p in problems[:20]:
                print(f"  {p}")
        else:
            print(f"cross-check       all platform exclusions covered in "
                  f"{os.path.basename(args.cross_check)}")

    if args.check:
        if pct + 1e-9 < args.fail_under:
            ok = False
        print()
        print("PASS: every uncovered line is accounted for and reachable coverage "
              f"is {pct:.2f}%" if ok else
              "FAIL: the 100% claim does not hold yet (see above)")
    return 0 if ok or not args.check else 1


if __name__ == "__main__":
    sys.exit(main())
