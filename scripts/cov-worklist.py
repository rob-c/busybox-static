#!/usr/bin/env python3
"""
Coverage gap analyzer for busybox-static.
Reads build/<target>-cov/coverage.json (and optionally invokes xcrun llvm-cov show)
to produce a prioritized worklist toward 90%+ overall coverage.

Usage:
  scripts/cov-worklist.py [--target darwin-arm64] [--top 40] [--dir DIR]
  scripts/cov-worklist.py --file src/shell/ash.c [--functions] [--clusters]
"""
import argparse
import json
import os
import subprocess
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", default="darwin-arm64")
    ap.add_argument("--top", type=int, default=40)
    ap.add_argument("--dir", default="")
    ap.add_argument("--file", action="append", default=[])
    ap.add_argument("--functions", action="store_true")
    ap.add_argument("--clusters", action="store_true")
    ap.add_argument("--goal", type=float, default=90.0)
    args = ap.parse_args()

    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    src = os.path.join(root, "src") + "/"
    build = os.path.join(root, "build", f"{args.target}-cov")
    jpath = os.path.join(build, "coverage.json")
    unstripped = os.path.join(build, "busybox_unstripped")
    profdata = os.path.join(build, "merged.profdata")

    if not os.path.exists(jpath):
        sys.stderr.write(f"missing {jpath}\n")
        return 1

    with open(jpath) as f:
        data = json.load(f)["data"][0]

    totals = data["totals"]["lines"]
    tot_c, tot_v = totals["count"], totals["covered"]
    tot_pct = 100.0 * tot_v / tot_c if tot_c else 0.0
    need = max(0, int((args.goal / 100.0) * tot_c + 0.9999) - tot_v)
    print(f"Overall: {tot_v}/{tot_c} ({tot_pct:.2f}%) | Target {args.goal:.1f}% needs +{need} lines")

    if args.file:
        llvm_cov = ["xcrun", "llvm-cov"] if sys.platform == "darwin" else ["llvm-cov"]
        for fp in args.file:
            full = fp if os.path.isabs(fp) else os.path.join(root, fp)
            if args.functions:
                out = subprocess.check_output(
                    llvm_cov + ["report", "--show-functions", unstripped,
                                f"-instr-profile={profdata}", full],
                    text=True,
                )
                rows = []
                for ln in out.splitlines():
                    parts = ln.split()
                    if len(parts) >= 10 and parts[4].isdigit() and parts[5].isdigit():
                        miss = int(parts[5])
                        if miss > 0:
                            rows.append((miss, ln))
                rows.sort(reverse=True)
                print(f"\n=== Top missed functions in {fp} ===")
                for _, ln in rows[:35]:
                    print(ln)
            if args.clusters:
                out = subprocess.check_output(
                    llvm_cov + ["show", unstripped, f"-instr-profile={profdata}",
                                "--show-line-counts-or-regions", full],
                    text=True,
                )
                clusters = []
                cur = None
                for ln in out.splitlines():
                    # Format: "  123|      0|  code..."
                    if "|" not in ln:
                        continue
                    p1 = ln.split("|", 2)
                    if len(p1) < 3:
                        continue
                    lno_s, cnt_s, code = p1[0].strip(), p1[1].strip(), p1[2]
                    if not lno_s.isdigit():
                        continue
                    lno = int(lno_s)
                    if cnt_s == "0":
                        if cur and lno <= cur[1] + 2:
                            cur[1] = lno
                            cur[2] += 1
                            if len(cur[3]) < 3 and code.strip():
                                cur[3].append(code.strip()[:72])
                        else:
                            if cur:
                                clusters.append(cur)
                            cur = [lno, lno, 1, [code.strip()[:72]] if code.strip() else []]
                    else:
                        if cur:
                            clusters.append(cur)
                            cur = None
                if cur:
                    clusters.append(cur)
                clusters.sort(key=lambda c: c[2], reverse=True)
                print(f"\n=== Top uncovered clusters in {fp} (total {sum(c[2] for c in clusters)} missed lines) ===")
                for start, end, cnt, preview in clusters[:30]:
                    pv = " ; ".join(preview)
                    print(f"  L{start:5d}-L{end:<5d} ({cnt:3d} lines)  {pv}")
        return 0

    files = []
    by_dir = {}
    for entry in data["files"]:
        fn = entry["filename"]
        if not fn.startswith(src):
            continue
        rel = fn[len(src):]
        if args.dir and not rel.startswith(args.dir):
            continue
        l = entry["summary"]["lines"]
        miss = l["count"] - l["covered"]
        d = rel.split("/")[0]
        by_dir.setdefault(d, [0, 0])
        by_dir[d][0] += l["covered"]
        by_dir[d][1] += l["count"]
        if miss > 0:
            files.append((miss, l["covered"], l["count"], l["percent"], rel))

    print("\nBy directory (sorted by missed lines):")
    dir_rows = sorted(by_dir.items(), key=lambda kv: kv[1][1] - kv[1][0], reverse=True)
    for d, (cov, cnt) in dir_rows:
        miss = cnt - cov
        pct = 100.0 * cov / cnt if cnt else 100.0
        print(f"  {d:<16s} {cov:6d}/{cnt:<6d} {pct:6.2f}%  ({miss:5d} missed)")

    files.sort(reverse=True)
    print(f"\nTop {args.top} files by missed lines:")
    cum = 0
    for miss, cov, cnt, pct, rel in files[:args.top]:
        cum += miss
        print(f"  {miss:5d} miss  {pct:6.2f}%  ({cov:5d}/{cnt:<5d})  cum={cum:6d}  {rel}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
