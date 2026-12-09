#!/usr/bin/env python3
"""Harness-alone coverage as the union of trace.sh's per-test cover reports.

usage: covunion.py ROOT [COVERS_DIR]

COVERS_DIR (default ROOT/.framer/logs/trace) holds covers-tests.tsv and
covers/<n>.id with <n>.json (coverage.py JSON) or <n>.info (lcov), as
`trace.sh covers` writes them. Coverage of a set of tests is the union of
each test's coverage, so this writes the harness-alone report from them:

  .framer/logs/gain/harness.json or harness.info   the union, one report
  .framer/gain/harness.tsv                         cov2tsv.sh rows of it
  .framer/gain/harness.missing                     tests with no report

One source of truth. In run 12 the gain run was an agent step that missed
the CLI child, so gain.md and Explore read __main__.py at 0 lines from the
harness, while the per-test covers, run with the subprocess hook, gave 239
(testFramer-7qn). Explore's line marks and its list of tests on each line
now come from the same reports.

A test with no report, one covers.tsv marks as an error, or one in another
format, goes in harness.missing. The format comes from the content, not the
extension. The union still gets written, and gain.sh then calls harness
alone and after lower bounds. With no report at all, harness.tsv is empty
and harness.missing names every test, so gain.sh says not measured. Exit 0
when every test has a report, 3 when some don't, 1 when none do, 2 on usage.
"""
import datetime
import glob
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def rel(path, root, real):
    """A report's file key as a path from the root, the form gain.sh and explore.py join on."""
    p = os.path.normpath(path)
    for r in (root, real):
        if p.startswith(r + os.sep):
            return p[len(r) + 1:]
    if os.path.isabs(p):
        return p
    if os.path.exists(os.path.join(root, p)) or not os.path.exists(os.path.join(root, "sut", p)):
        return p
    return os.path.join("sut", p)


def harness_file(p):
    """A harness file isn't SUT code, so it stays out of the SUT's coverage.
    Nor is a file in a copy under .framer that covnorm.py couldn't map."""
    return p.startswith("harness/") or p.startswith(".framer/")


def union_json(reports, root, real):
    """coverage.py JSON reports, (test id, report) pairs, as one report with per-test contexts."""
    files = {}
    branch = False
    for tid, rep in reports:
        branch = branch or bool((rep.get("meta") or {}).get("branch_coverage"))
        for key, e in (rep.get("files") or {}).items():
            if harness_file(rel(key, root, real)):
                continue
            f = files.setdefault(rel(key, root, real), {"ex": set(), "st": set(), "xl": set(), "eb": set(),
                                                        "ab": set(), "ctx": {}, "fns": {}, "cls": {}})
            ex = set(e.get("executed_lines") or [])
            f["ex"] |= ex
            f["st"] |= ex | set(e.get("missing_lines") or [])
            f["xl"] |= set(e.get("excluded_lines") or [])
            eb = {tuple(a) for a in e.get("executed_branches") or []}
            f["eb"] |= eb
            f["ab"] |= eb | {tuple(a) for a in e.get("missing_branches") or []}
            branch = branch or bool(f["ab"])
            for n in ex:
                f["ctx"].setdefault(n, set()).add(tid)
            for kind in ("functions", "classes"):
                for name, sub in (e.get(kind) or {}).items():
                    g = f["fns" if kind == "functions" else "cls"].setdefault(
                        name, {"ex": set(), "st": set(), "eb": set(), "ab": set(), "start": sub.get("start_line")})
                    sx = set(sub.get("executed_lines") or [])
                    g["ex"] |= sx
                    g["st"] |= sx | set(sub.get("missing_lines") or [])
                    seb = {tuple(a) for a in sub.get("executed_branches") or []}
                    g["eb"] |= seb
                    g["ab"] |= seb | {tuple(a) for a in sub.get("missing_branches") or []}

    def entry(g, with_ctx=None):
        missing = sorted(g["st"] - g["ex"])
        mb = sorted(g["ab"] - g["eb"])
        s = {"covered_lines": len(g["ex"]), "num_statements": len(g["st"]), "missing_lines": len(missing),
             "excluded_lines": len(g.get("xl", ())),
             "percent_covered": 100.0 * len(g["ex"]) / len(g["st"]) if g["st"] else 100.0}
        out = {"executed_lines": sorted(g["ex"]), "missing_lines": missing,
               "excluded_lines": sorted(g.get("xl", ())), "summary": s}
        if branch:
            partial = {a for a, _ in mb if a in g["ex"]}
            s.update(num_branches=len(g["ab"]), covered_branches=len(g["eb"]), missing_branches=len(mb),
                     num_partial_branches=len(partial))
            out["executed_branches"] = [list(a) for a in sorted(g["eb"])]
            out["missing_branches"] = [list(a) for a in mb]
        if g.get("start") is not None:
            out["start_line"] = g["start"]
        if with_ctx is not None:
            out["contexts"] = {str(n): sorted(t) for n, t in sorted(with_ctx.items())}
        return out

    out_files, tot = {}, {"covered_lines": 0, "num_statements": 0, "num_branches": 0, "covered_branches": 0}
    for key in sorted(files):
        f = files[key]
        e = entry(f, f["ctx"])
        for kind, src in (("functions", f["fns"]), ("classes", f["cls"])):
            if src:
                e[kind] = {name: entry(g) for name, g in src.items()}
        out_files[key] = e
        for k in tot:
            tot[k] += e["summary"].get(k, 0)
    tot["percent_covered"] = 100.0 * tot["covered_lines"] / tot["num_statements"] if tot["num_statements"] else 100.0
    meta = {"format": 3, "timestamp": datetime.datetime.now().isoformat(timespec="seconds"),
            "branch_coverage": branch, "show_contexts": True,
            "framer": "covunion.py: the union of %d per-test cover reports" % len(reports)}
    return {"meta": meta, "files": out_files, "totals": tot}


def union_lcov(texts, root, real):
    """lcov tracefiles as one: hits summed per line, branch and function."""
    files = {}
    for text in texts:
        cur = None
        for line in text.splitlines():
            tag, _, val = line.partition(":")
            if tag == "SF":
                k = rel(val.strip(), root, real)
                cur = None if harness_file(k) else files.setdefault(k, {"da": {}, "br": {}, "fn": {}, "fnda": {}})
            elif cur is None:
                continue
            elif tag == "DA":
                n, c = (val.split(",") + ["0"])[:2]
                cur["da"][int(n)] = cur["da"].get(int(n), 0) + int(c or 0)
            elif tag == "BRDA":
                n, b, k, t = (val.split(",") + ["-"] * 4)[:4]
                key = (int(n), b, k)
                old = cur["br"].get(key, "-")
                cur["br"][key] = old if t == "-" else (int(t) + (0 if old == "-" else old))
            elif tag == "FN":
                n, name = val.split(",", 1)
                cur["fn"][name] = int(n)
            elif tag == "FNDA":
                c, name = val.split(",", 1)
                cur["fnda"][name] = cur["fnda"].get(name, 0) + int(c)
            elif line.strip() == "end_of_record":
                cur = None
    out = []
    for key in sorted(files):
        f = files[key]
        out.append("SF:" + key)
        for name, n in sorted(f["fn"].items(), key=lambda x: x[1]):
            out.append("FN:%d,%s" % (n, name))
        for name in sorted(f["fn"], key=lambda x: f["fn"][x]):
            out.append("FNDA:%d,%s" % (f["fnda"].get(name, 0), name))
        if f["fn"]:
            out += ["FNF:%d" % len(f["fn"]), "FNH:%d" % sum(1 for n in f["fn"] if f["fnda"].get(n))]
        for (n, b, k), t in sorted(f["br"].items()):
            out.append("BRDA:%d,%s,%s,%s" % (n, b, k, t))
        if f["br"]:
            out += ["BRF:%d" % len(f["br"]), "BRH:%d" % sum(1 for t in f["br"].values() if t != "-" and t > 0)]
        for n, c in sorted(f["da"].items()):
            out.append("DA:%d,%d" % (n, c))
        out += ["LF:%d" % len(f["da"]), "LH:%d" % sum(1 for c in f["da"].values() if c), "end_of_record"]
    return "\n".join(out) + "\n"


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(path + ".tmp", path)


def main(argv):
    if len(argv) not in (2, 3):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    root = os.path.abspath(argv[1]).rstrip("/")
    real = os.path.realpath(root)
    cdir = os.path.abspath(argv[2]) if len(argv) == 3 else os.path.join(root, ".framer", "logs", "trace")
    tests = []
    try:
        with open(os.path.join(cdir, "covers-tests.tsv"), encoding="utf-8") as f:
            for line in f:
                file_, _, name = line.rstrip("\n").partition("\t")
                if file_ and name:
                    tests.append(file_ + "::" + name)
    except OSError:
        print("covunion: no %s/covers-tests.tsv. Run trace.sh covers first." % cdir, file=sys.stderr)
        return 1
    errors = set()
    try:
        with open(os.path.join(cdir, "covers.tsv"), encoding="utf-8") as f:
            for line in f:
                r = line.rstrip("\n").split("\t")
                if len(r) > 6 and r[6].startswith("error"):
                    errors.add(r[0])
    except OSError:
        pass
    # The content says the format, as trace.py reads it, never the name.
    # auto-scala-1 wrote lcov to N.json, which trace.py counted and this
    # skipped (testFramer-own.228).
    reps = {}
    for idf in sorted(glob.glob(os.path.join(cdir, "covers", "*.id"))):
        with open(idf, encoding="utf-8") as f:
            tid = f.read().strip()
        stem = idf[:-3]
        for ext in (".json", ".info"):
            if os.path.isfile(stem + ext) and tid and tid not in errors:
                try:
                    with open(stem + ext, encoding="utf-8", errors="replace") as f:
                        text = f.read()
                except OSError:
                    break
                if text.lstrip().startswith("{"):
                    try:
                        reps[tid] = ("json", json.loads(text))
                    except ValueError:
                        pass
                elif "SF:" in text:
                    reps[tid] = ("info", text)
                break
    kinds = [k for k, _ in reps.values()]
    fmt = max(set(kinds), key=kinds.count) if kinds else None
    have = [t for t in tests if t in reps and reps[t][0] == fmt]
    missing = [t for t in tests if t not in have]
    gdir = os.path.join(root, ".framer", "logs", "gain")
    miss_path = os.path.join(root, ".framer", "gain", "harness.missing")
    if not have:
        # Not measured, never a zero: an empty harness.tsv with every test
        # named makes gain.sh say so. A union left from an earlier call
        # would be stale.
        write(os.path.join(root, ".framer", "gain", "harness.tsv"), "")
        write(miss_path, "".join(t + "\n" for t in tests))
        for old in ("harness.json", "harness.info"):
            if os.path.exists(os.path.join(gdir, old)):
                os.remove(os.path.join(gdir, old))
        print("covunion: none of %d harness tests has a cover report, so harness-alone coverage isn't measured." % len(tests),
              file=sys.stderr)
        return 1
    if fmt == "json":
        loaded = [(t, reps[t][1]) for t in have]
        out = os.path.join(gdir, "harness.json")
        doc = union_json(loaded, root, real)
        write(out, json.dumps(doc, indent=1) + "\n")
        n = len(loaded)
    else:
        texts = [reps[t][1] for t in have]
        out = os.path.join(gdir, "harness.info")
        write(out, union_lcov(texts, root, real))
        n = len(texts)
    other = os.path.join(gdir, "harness.info" if fmt == "json" else "harness.json")
    if os.path.exists(other):
        os.remove(other)
    tsv = subprocess.run(["bash", os.path.join(HERE, "..", "framer-recon", "cov2tsv.sh"), out, root, "."],
                         capture_output=True, text=True)
    if tsv.returncode:
        print("covunion: cov2tsv.sh failed on %s: %s" % (out, tsv.stderr.strip()), file=sys.stderr)
        return 1
    write(os.path.join(root, ".framer", "gain", "harness.tsv"), tsv.stdout)
    if missing:
        write(miss_path, "".join(t + "\n" for t in missing))
    elif os.path.exists(miss_path):
        os.remove(miss_path)
    cov = st = 0
    for r in tsv.stdout.splitlines():
        c = r.split("\t")
        if len(c) > 2 and c[1].isdigit() and c[2].isdigit():
            cov, st = cov + int(c[1]), st + int(c[2])
    print("covunion: harness alone is the union of %d of %d per-test reports, %d of %d lines. Wrote %s and .framer/gain/harness.tsv"
          % (n, len(tests), cov, st, os.path.relpath(out, root)) +
          (". %d tests have no report, so it's a lower bound: .framer/gain/harness.missing" % len(missing) if missing else ""))
    return 3 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
