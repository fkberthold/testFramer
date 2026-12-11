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

Node's test runner numbers each lcov branch by its place in that run's
list of V8 ranges: BRDA:<line>,<place>,0,<n>. V8 lists a range only when
its count differs from the range around it. A run that reaches more code
lists more ranges, so one branch gets a new place in each run. Joined on those ids, smoke run cc-smoke-3's union
counted 1084 branches where node's own before run counted 433. Its gain.md
read after 1081, above before 380 plus harness alone 688 (testFramer-6w8.29).

For such reports a branch is a slot on its line, one set for every run.
Each line gets the most ranges any run listed there, the SUT's own run and
each test's alike. A run took each slot it listed with a count above 0. It
took each slot it didn't list too, when the line ran, since V8 leaves out a
range that ran as often as the one around it. A line ran when its count, or
the next counted line's, is above 0, unless a function the run never called
starts there. Harness alone takes the most slots any one test took on each
line, a lower bound. The union's BRDA lines are those slots.
.framer/gain/before-branches.tsv holds before's, from the lcov under
.framer/logs/coverage whose covered lines match gain/before.tsv. gain.sh
then counts all three runs over one set of branches.
"""
import bisect
import datetime
import glob
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import covnorm  # noqa: E402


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


def branch_ids(text):
    """How an lcov report numbers its branches: "v8" when each BRDA's block is
    its place in the file's list and its branch is 0, "keyed" for any other
    BRDA, None with none."""
    kind, at = None, 0
    for line in text.splitlines():
        if line.startswith("SF:"):
            at = 0
        elif line.startswith("BRDA:"):
            d = line[5:].split(",")
            if len(d) < 4 or d[1].strip() != str(at) or d[2].strip() != "0":
                return "keyed"
            at += 1
            kind = "v8"
    return kind


def count(s):
    s = s.strip()
    return int(s) if s.isdigit() else 0


def lcov_lines(text, key):
    """Each SUT file's branch counts by line, line counts, and the first lines
    of the functions the run never called, from one lcov report."""
    out, cur, fns = {}, None, {}

    def close():
        if cur is not None:
            cur["dead"] |= {n for n, c in fns.values() if not c} - {n for n, c in fns.values() if c}
            cur["order"] = sorted(cur["da"])

    for raw in text.splitlines():
        tag, _, val = raw.strip().partition(":")
        if tag == "SF":
            close()
            fns = {}
            k = key(val.strip())
            cur = None if k is None or harness_file(k) else out.setdefault(
                k, {"br": {}, "da": {}, "dead": set(), "order": []})
        elif cur is None:
            continue
        elif tag == "BRDA":
            d = val.split(",")
            if len(d) >= 4 and d[0].strip().isdigit():
                cur["br"].setdefault(int(d[0]), []).append(count(d[3]))
        elif tag == "DA":
            d = val.split(",")
            if d[0].strip().isdigit():
                n = int(d[0])
                cur["da"][n] = cur["da"].get(n, 0) + count(d[1] if len(d) > 1 else "0")
        elif tag == "FN":
            d = val.split(",")
            if d[0].strip().isdigit():
                fns.setdefault(d[-1], [int(d[0]), 0])
        elif tag == "FNDA":
            c, _, name = val.partition(",")
            if name in fns:
                fns[name][1] += count(c)
        elif tag == "end_of_record":
            close()
            cur = None
    close()
    return out


def ran(r, n):
    """Whether a run reached line n: its count or the next counted line's is
    above 0, and no function it never called starts there."""
    if n in r["dead"]:
        return False
    if r["da"].get(n, 0) > 0:
        return True
    i = bisect.bisect_right(r["order"], n)
    return i < len(r["order"]) and r["da"][r["order"][i]] > 0


def took(r, n, total):
    """The slots on line n a run took, of total."""
    cs = r["br"].get(n, [])
    k = sum(1 for c in cs if c > 0)
    if len(cs) < total and ran(r, n):
        k += total - len(cs)
    return min(k, total)


def v8_slots(runs):
    """Each file's branch lines, with the most ranges any run listed on each."""
    slots = {}
    for rec in runs:
        for f, r in rec.items():
            s = slots.setdefault(f, {})
            for n, cs in r["br"].items():
                s[n] = max(s.get(n, 0), len(cs))
    return slots


def spans(ns):
    """Line numbers as cov2tsv.sh's ranges, such as 3-5,9."""
    out = []
    for n in sorted(ns):
        if out and n == out[-1][1] + 1:
            out[-1][1] = n
        else:
            out.append([n, n])
    return ",".join(str(a) if a == b else "%d-%d" % (a, b) for a, b in out)


def before_lcov(root, real):
    """Recon's lcov report of the SUT's own tests: the newest one under
    .framer/logs/coverage whose covered lines per file match gain/before.tsv."""
    want = {}
    try:
        with open(os.path.join(root, ".framer", "gain", "before.tsv"), encoding="utf-8") as f:
            for line in f:
                c = line.rstrip("\n").split("\t")
                if not line.startswith("#") and len(c) >= 3 and c[1].isdigit():
                    want[rel(c[0], root, real)] = int(c[1])
    except OSError:
        return None
    if not want:
        return None
    d = os.path.join(root, ".framer", "logs", "coverage")
    cands = [p for p in glob.glob(os.path.join(d, "*")) + glob.glob(os.path.join(d, "*", "*")) if os.path.isfile(p)]
    key = covnorm.mapper(root)
    for p in sorted(cands, key=os.path.getmtime, reverse=True):
        try:
            if os.path.getsize(p) > 200 * 1024 * 1024:
                continue
            with open(p, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            continue
        if not re.search(r"^SF:", text, re.M):
            continue
        got = {k: sum(1 for c in r["da"].values() if c > 0) for k, r in lcov_lines(text, key).items()}
        if all(got.get(k) == c for k, c in want.items()):
            return text
    return None


def before_rows(rec, slots):
    """before-branches.tsv: before's line columns, then its branches on the shared slots."""
    out = []
    for f in sorted(rec):
        r, s = rec[f], slots.get(f) or {}
        total = sum(s.values())
        if not total:
            continue
        miss, got = [], 0
        for n in sorted(s):
            k = took(r, n, s[n])
            got += k
            miss += ["%d.0.%d" % (n, j) for j in range(k, s[n])]
        cov = sum(1 for c in r["da"].values() if c > 0)
        out.append("\t".join([f, str(cov), str(len(r["da"])), spans(n for n, c in r["da"].items() if not c),
                              str(got), str(total), ",".join(miss)]))
    return "".join(x + "\n" for x in out)


def union_lcov(texts, root, real, slots=None):
    """lcov tracefiles as one: hits summed per line, branch and function.

    With slots, each file's branches are those slots on each line, taken as
    many times as the most any one report took (v8_slots)."""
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
        if slots is not None:
            br = [(n, j, int(j < k)) for n, (t, k) in sorted((slots.get(key) or {}).items()) for j in range(t)]
            out += ["BRDA:%d,0,%d,%d" % b for b in br]
            if br:
                out += ["BRF:%d" % len(br), "BRH:%d" % sum(b[2] for b in br)]
        else:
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
    bb_path = os.path.join(root, ".framer", "gain", "before-branches.tsv")
    bb = None
    if os.path.exists(bb_path):
        os.remove(bb_path)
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
        slots = None
        btext = before_lcov(root, real)
        if {branch_ids(t) for t in texts + [btext or ""]} - {None} == {"v8"}:
            recs = [lcov_lines(t, lambda p: rel(p, root, real)) for t in texts]
            brec = lcov_lines(btext, covnorm.mapper(root)) if btext else {}
            lines = v8_slots(recs + [brec])
            slots = {f: {k: (t, max(took(r[f], k, t) for r in recs if f in r)) for k, t in s.items()}
                     for f, s in lines.items() if any(f in r for r in recs)}
            if btext:
                bb = before_rows(brec, lines)
                write(bb_path, "# path\tcovered\tstatements\tmissing\tbranches covered\tbranches\tmissing branches,"
                      " on harness.tsv's slots (covunion.py)\n" + bb)
        write(out, union_lcov(texts, root, real, slots))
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
    if fmt != "json" and slots is not None:
        print("covunion: node's lcov numbers each branch by its place in its run's list, "
              "so branches count as slots per line" +
              (", one set for harness alone and before (.framer/gain/before-branches.tsv)" if bb is not None else
               ". No lcov under .framer/logs/coverage matches gain/before.tsv, so before's branches can't join"))
    return 3 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
