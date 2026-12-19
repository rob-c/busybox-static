#!/usr/bin/env python3
"""Self-tests for scripts/cov-ledger.py.

The ledger is the thing that certifies "100% coverage", so its arithmetic is worth
testing independently of any build: a bug in the accounting would either pass a
program with unaccounted lines or fail one that is clean, and either way the number
it prints would be a lie.  This runs in milliseconds and needs no profdata, no
binary, and no coverage build.

    ./tests/cov-ledger-selftest.sh          # or: python3 tests/cov-ledger-selftest.py

Covers: line-range parsing, range compression, the account/stale/ambiguous rules,
ledger-file validation (unknown category, missing reason, bad range), and the
source-context classifier that proposes compile-dead / platform.
"""

import importlib.util
import os
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location(
    "cov_ledger", os.path.join(ROOT, "scripts", "cov-ledger.py"))
cl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cl)

fails = 0
checks = 0


def ck(name, want, got):
    global fails, checks
    checks += 1
    if want != got:
        fails += 1
        print(f"FAIL {name}: want {want!r} got {got!r}")


def ck_raises(name, fn, exc=SystemExit):
    global fails, checks
    checks += 1
    try:
        fn()
    except exc:
        return
    except Exception as exc:            # noqa: BLE001 - any exception is a pass here
        print(f"FAIL {name}: wrong exception {exc!r}")
        fails += 1
        return
    fails += 1
    print(f"FAIL {name}: expected a refusal, nothing raised")


# ---------------------------------------------------------------- ranges
ck("compress run", "1-3,7,9-10", cl.compress([1, 2, 3, 7, 9, 10]))
ck("compress single", "5", cl.compress([5]))
ck("compress empty", "", cl.compress([]))
ck("compress trailing run", "1,4-6", cl.compress([1, 4, 5, 6]))
ck("parse single", [(7, 7)], cl.parse_lines("7"))
ck("parse range", [(3, 9)], cl.parse_lines("3-9"))
ck("parse groups", [(1, 2), (40, 40)], cl.parse_lines("1-2,40"))
ck("parse star", [(1, 10 ** 9)], cl.parse_lines("*"))
ck_raises("parse reversed", lambda: cl.parse_lines("9-2"), ValueError)
ck_raises("parse junk", lambda: cl.parse_lines("nonsense"), ValueError)

# ---------------------------------------------------------------- accounting
uncovered = {
    "src/a.c": {5, 6, 7, 20},
    "src/b.c": {3},
}
entries = [
    cl.Entry("src/a.c", 5, 6, "platform", "linux only", "t.ledger", 1),
    cl.Entry("src/a.c", 20, 20, "compile-dead", "ENABLE_X=0", "t.ledger", 2),
]
a = cl.Analysis(uncovered, entries)
ck("uncovered total", 5, a.total_uncovered)
ck("unaccounted lines", {"src/a.c": [7], "src/b.c": [3]}, a.unaccounted)
ck("unaccounted count", 2, a.unaccounted_total)
ck("excluded count", 3, a.excluded)
ck("open count", 0, a.open)
ck("no stale", [], a.stale)

# An entry for a line that is covered now is stale: the ledger must not keep
# excusing something that has since been tested.
stale_entries = entries + [cl.Entry("src/a.c", 100, 100, "proven-dead", "gone", "t.ledger", 3)]
a2 = cl.Analysis(uncovered, stale_entries)
ck("stale detected", 1, len(a2.stale))
ck("stale is the new one", 100, a2.stale[0].start)

# Two categories claiming one line is a modelling error, not a tie to break.
ambiguous = [cl.Entry("src/a.c", 7, 7, "testable", "x", "t.ledger", 1),
             cl.Entry("src/a.c", 7, 7, "platform", "y", "t.ledger", 2)]
a3 = cl.Analysis(uncovered, ambiguous)
ck("ambiguous counted", 1, a3.ambiguous)
# Nothing else is accounted for in that fixture, and the disputed line must
# not be: a disagreement has to fail the gate rather than resolve itself.
ck("ambiguous not accounted", 0, a3.accounted)

# Fully accounted input leaves nothing unaccounted and nothing stale.
clean = {
    "src/a.c": {5},
}
a4 = cl.Analysis(clean, [cl.Entry("src/a.c", 5, 5, "compile-dead", "ENABLE_X=0", "t", 1)])
ck("clean unaccounted", 0, a4.unaccounted_total)
ck("clean stale", 0, len(a4.stale))
ck("clean excluded", 1, a4.excluded)

# ---------------------------------------------------------------- ledger parsing
def write_ledger(text):
    d = tempfile.mkdtemp(prefix="ledger-")
    with open(os.path.join(d, "common.ledger"), "w") as fh:
        fh.write(text)
    old = cl.LEDGER_DIR
    cl.LEDGER_DIR = d
    try:
        return cl.load_ledger("darwin-arm64")
    finally:
        cl.LEDGER_DIR = old


e = write_ledger(
    "# comment line\n"
    "\n"
    "src/a.c  10-12  platform  \"linux only, covered on linux-arm64\"\n"
    "src/b.c  4,9    proven-dead  \"only reached from a table that cannot miss\"\n")
ck("ledger entries", 3, len(e))
ck("ledger reason unquoted", "linux only, covered on linux-arm64", e[0].reason)
ck("ledger second range", (9, 9), (e[2].start, e[2].end))

ck_raises("unknown category refused", lambda: write_ledger("src/a.c  1  awesome  \"x\"\n"))
ck_raises("missing reason refused", lambda: write_ledger("src/a.c  1  platform\n"))
ck_raises("bad range refused", lambda: write_ledger("src/a.c  9-2  platform  \"x\"\n"))
ck_raises("too few fields refused", lambda: write_ledger("src/a.c  1\n"))

# ---------------------------------------------------------------- classifier
# A line inside `if (ENABLE_FOO)` where this build has FOO=0 is compile-dead; a
# line inside an __APPLE__ branch is platform; anything else is our own gap.
src_dir = tempfile.mkdtemp(prefix="ledgersrc-")
with open(os.path.join(src_dir, "x.c"), "w") as fh:
    fh.write(
        "int f(void)\n"
        "{\n"                                        # 2
        "\tif (ENABLE_FEATURE_NOPE)\n"               # 3
        "\t\treturn 1;\n"                            # 4  compile-dead
        "#ifdef __linux__\n"                         # 5
        "\treturn 2;\n"                              # 6
        "#endif\n"                                   # 7
        "\tif (getenv(\"KEEP\"))\n"                  # 8
        "\t\treturn 3;\n"                            # 9  testable
        "\treturn 0;\n"                              # 10
        "}\n")
enabled = {"ENABLE_FEATURE_NOPE": False}
buckets = cl.classify("x.c", [4, 6, 9], src_dir, enabled)
ck("classify compile-dead", [4], buckets.get("compile-dead"))
ck("classify platform", [6], buckets.get("platform"))
ck("classify testable", [9], buckets.get("testable"))

# A guard naming an ENABLE_ macro that IS enabled must not be excluded.
enabled_on = {"ENABLE_FEATURE_NOPE": True}
buckets_on = cl.classify("x.c", [4], src_dir, enabled_on)
ck("enabled guard stays testable", [4], buckets_on.get("testable"))

# An unreadable file must not crash the classifier; it degrades to `testable`.
ck("missing source degrades", {"testable": [1]},
   cl.classify("does-not-exist.c", [1], src_dir, enabled))

print(f"cov-ledger selftest: {checks - fails} pass, {fails} fail (of {checks} checks)")
sys.exit(0 if fails == 0 else 1)
