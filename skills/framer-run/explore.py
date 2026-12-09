#!/usr/bin/env python3
"""Write the Explore tab's tree from one run's measured files.

usage: explore.py ROOT [OUT]

It writes the tree that tree/TREE.md describes: OUT (default
ROOT/.framer/viewer/explore/tree.json) holds the project and group levels,
tests, stakes and notes, and groups/<chunk>.json beside it holds each
group's files in full, which the page loads when it zooms in. Chunks go
first and the index last, each through a temp file, so the viewer never
reads half of one. Every value comes from a file a rig script wrote, or
from the SUT and harness source, so the page shows nothing an agent typed
as a number. What a run hasn't measured yet is null or false in
"measured", and the page says "not measured yet". It never runs a test or
a coverage tool, so it's cheap to run at recon final, after each merge and
at wrap.

Each function gets its outline of decisions from tree/outline.py
(tree-sitter, through uv), with each arm marked from the coverage. With no
tree-sitter, outlines are null and the page shows per-line branch markers.

Coverage reports go through the connectors in tree/: coverage.py JSON,
LCOV, Cobertura XML, JaCoCo XML and Go cover profiles, picked by content. A file named
*.tree.json is a coverage document a connector already wrote. A report no
built-in connector takes goes to the ones framer-research-tool wrote into
.framer/connectors/, and their output must pass tree/check.py.

Inputs, relative to ROOT. Each one is optional.
  .framer/logs/coverage/<report>        before: the SUT's own tests, at recon
  .framer/gain/before.tsv               before, per file only, if no report
  .framer/logs/gain/<report>            a report named *combined* is after,
                                        another is the harness alone. With no
                                        combined report, after is the union.
  .framer/logs/trace/covers/<n>.{id,json,info}, covers.tsv   per test
  .framer/logs/trace/reruns.tsv         reruns per case, at wrap
  .framer/gain/mutants-{before,harness,after}.tsv
  .framer/gain/survivors-{before,after}.tsv   triage class of each survivor
  .framer/logs/mutation/<side>/*.{json,html,js}  mutation testing elements
                                        reports: Stryker, PIT, mte.py from-mutmut
  harness/trace.tsv                     provenance, counts and kills, at wrap
  harness tests, read with provenance.py when trace.tsv isn't written yet
  .framer/expectations.md, .framer/stakes.md, .framer/recon/stakes.md
  .framer/RECON.md, BUILD.md, PRESENT.md  doc rows that name a file
  .framer/progress.json                 the run's stage
  .framer/gate-log.md, briefs/<id>.md, gain/survivor-kills.tsv
                                        a change note per merge
"""
import ast
import csv
import datetime
import glob
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "framer-gate"))
sys.path.insert(0, os.path.join(HERE, "tree"))
sys.path.insert(0, HERE)
try:
    import provenance  # noqa: E402
except ImportError:  # the gate skill isn't installed beside this one
    provenance = None
import branchtree  # noqa: E402
import canon  # noqa: E402
import check  # noqa: E402
import cobertura  # noqa: E402
import coveragepy  # noqa: E402
import goprofile  # noqa: E402
import groups as langs  # noqa: E402
import jacoco  # noqa: E402
import lcov  # noqa: E402
import mte  # noqa: E402
import outline  # noqa: E402
import treebuild  # noqa: E402

ENTRY = re.compile(r"\b((?:doc|inv|char|dict)-\d+)\b")
STAKE_ID = re.compile(r"\b(stake|area) ?(\d+)\b", re.I)
SIDES = ("before", "harness", "after")
REPORT_GLOBS = ("*.json", "*.info", "lcov*", "*.xml", "*.out")


class Run:
    def __init__(self, root):
        self.root = os.path.abspath(root)

    def path(self, *p):
        return os.path.join(self.root, *p)

    def read(self, *p):
        try:
            with open(self.path(*p), encoding="utf-8", errors="replace") as f:
                return f.read()
        except (FileNotFoundError, IsADirectoryError, NotADirectoryError):
            return None

    def tsv_rows(self, *p):
        """Rows of a headerless TSV, comment lines dropped."""
        text = self.read(*p)
        if text is None:
            return None
        return [l.split("\t") for l in text.splitlines() if l.strip() and not l.startswith("#")]

    def tsv_dicts(self, *p):
        text = self.read(*p)
        if text is None:
            return None
        return list(csv.DictReader(text.splitlines(), delimiter="\t", quoting=csv.QUOTE_NONE))

    def norm(self, p):
        """A path from the root. A relative one is tried under sut/, then as given."""
        if os.path.isabs(p):
            r = self.root.rstrip("/") + "/"
            return p[len(r):] if p.startswith(r) else p
        p = p[2:] if p.startswith("./") else p
        if os.path.exists(self.path("sut", p)) or not os.path.exists(self.path(p)):
            return "sut/" + p
        return p


# ---- coverage, through the connectors ----

def sniff(text, name):
    """The connector module for a report's text, or None."""
    head = text.lstrip()[:400]
    if head.startswith("{"):
        return coveragepy
    if head.startswith("<"):
        if re.search(r"<report[\s>]", text[:4000]):
            return jacoco
        if re.search(r"<coverage[\s>]", text[:4000]):
            return cobertura
        return None
    if re.search(r"^SF:", text, re.M):
        return lcov
    if head.startswith("mode:"):
        return goprofile
    return None


def researched(run, text):
    """A connector framer-research-tool wrote into .framer/connectors/ whose
    accepts(text) takes this report, or None. tree/TREE.md gives the contract."""
    import importlib.util
    for p in sorted(glob.glob(run.path(".framer", "connectors", "*.py"))):
        try:
            spec = importlib.util.spec_from_file_location("framer_connector_" + os.path.basename(p)[:-3], p)
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
            if callable(getattr(mod, "accepts", None)) and callable(getattr(mod, "parse", None)) and mod.accepts(text):
                return mod
        except Exception as e:  # a broken connector skips, it never stops the tree
            print("explore.py: skipped %s: %s" % (os.path.relpath(p, run.root), e), file=sys.stderr)
    return None


def valid(doc):
    """A researched connector's output passes check.py, or it's dropped."""
    s = check.Schema()
    return not s.errors(doc, s.root) and not check.rules(doc)


def load_report(run, path):
    """One report as a side: {files: {path: coverage file + group}, when, format, lines}."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return None
    base = run.path("sut")
    try:
        if path.endswith(".tree.json"):
            doc = json.loads(text)
            if not isinstance(doc, dict) or doc.get("kind") != "coverage":
                return None
        else:
            mod = sniff(text, path) or researched(run, text)
            if mod is None:
                return None
            records, when = mod.parse(text, base)
            # A report run from the root names sut/src/x.ts, one run in sut/
            # names src/x.ts. Both group from the SUT root.
            for rec in records:
                n = run.norm(treebuild.rel_path(rec["path"], base))
                rec["path"] = n[4:] if n.startswith("sut/") else n
            # coverage_tree raises on a file named twice (testFramer-own.182).
            fmt = {coveragepy: "coverage.py json", lcov: "lcov", cobertura: "cobertura", jacoco: "jacoco",
                   goprofile: "go coverprofile"}.get(mod) or getattr(mod, "FORMAT", mod.__name__)
            doc = treebuild.coverage_tree(records, fmt, base, when)
            if mod not in (coveragepy, lcov, cobertura, jacoco, goprofile) and not valid(doc):
                return None
    except (ValueError, KeyError, TypeError, AttributeError, SyntaxError) as e:
        if "twice" in str(e):
            print("explore.py: skipped %s: %s" % (os.path.relpath(path, run.root), e), file=sys.stderr)
        return None
    files = {}
    for g in doc["project"]["groups"]:
        for f in g["files"]:
            rel = run.norm(f["path"])
            if rel.startswith("/"):
                continue
            if rel in files:
                print("explore.py: skipped %s: it lists %s twice" % (os.path.relpath(path, run.root), rel), file=sys.stderr)
                return None
            f = dict(f, group=(g["lang"], g["name"], g["kind"]))
            files[rel] = f
    if not files:
        return None
    when = doc.get("when") or datetime.datetime.fromtimestamp(os.path.getmtime(path)).isoformat(timespec="seconds")
    return {"files": files, "when": when, "format": doc.get("format", ""), "lines": True, "derived": None}


def reports_in(run, d):
    """Coverage reports in a dir, newest first, as (path, side)."""
    paths = set()
    for g in REPORT_GLOBS:
        paths |= set(glob.glob(run.path(d, g)))
    out = []
    for p in sorted(paths, key=os.path.getmtime, reverse=True):
        if os.path.isfile(p):
            rep = load_report(run, p)
            if rep:
                out.append((p, rep))
    return out


def ranges(text):
    out = []
    for part in (text or "").split(","):
        a, _, b = part.partition("-")
        if a.strip().isdigit():
            out.extend(range(int(a), int(b or a) + 1))
    return out


def from_tsv(run, *p):
    """Per-file numbers from cov2tsv.sh output. Missed lines only, no hit list,
    and a branch entry lists only the missed targets cov2tsv kept."""
    rows = run.tsv_rows(*p)
    if not rows:
        return None
    files = {}
    for r in rows:
        if len(r) < 3 or not r[1].isdigit():
            continue
        br = {}
        for part in (r[6] if len(r) > 6 else "").split(","):
            a, _, b = part.partition(">")
            if a.strip().lstrip("-").isdigit() and b.strip().lstrip("-").isdigit():
                e = br.setdefault(a.strip(), {"covered": 0, "total": 0, "missed": []})
                e["total"] += 1
                e["missed"].append(int(b))
        bt = int(r[5]) if len(r) > 5 and r[5].isdigit() else 0
        bc = int(r[4]) if len(r) > 4 and r[4].isdigit() else 0
        # Every reader keys a file the same way, as sut/... from the root.
        # Run 10's harness.tsv said /home/.../sut/... and before.tsv sut/...
        # (testFramer-own.182). A file listed twice can't be one row.
        rel = run.norm(os.path.normpath(r[0]))
        if rel in files:
            print("explore.py: %s lists %s twice, so it's skipped" % (os.path.join(*p), rel), file=sys.stderr)
            return None
        files[rel] = {"path": rel, "lang": langs.lang_of(rel), "group": None,
                      "lines": {"hit": None, "miss": ranges(r[3] if len(r) > 3 else "")},
                      "branches": br, "functions": [],
                      "totals": {"lines": [int(r[1]), int(r[2])], "branches": [bc, bt] if bt else None}}
    when = datetime.datetime.fromtimestamp(os.path.getmtime(run.path(*p))).isoformat(timespec="seconds")
    return {"files": files, "when": when, "format": "cov2tsv", "lines": False, "derived": None} if files else None


def union(before, harness):
    """After as gain.sh counts it with no combined report: covered unless both runs missed it."""
    files = {}
    for p in set(before["files"]) | set(harness["files"]):
        b, h = before["files"].get(p), harness["files"].get(p)
        if not b or not h or b["lines"]["hit"] is None or h["lines"]["hit"] is None:
            files[p] = h or b
            continue
        hit = set(b["lines"]["hit"]) | set(h["lines"]["hit"])
        miss = (set(b["lines"]["miss"]) | set(h["lines"]["miss"])) - hit
        br = {}
        for k in set(b["branches"]) | set(h["branches"]):
            x, y = b["branches"].get(k), h["branches"].get(k)
            if not x or not y:
                br[k] = dict(x or y)
                continue
            total = max(x["total"], y["total"])
            if "missed" in x and "missed" in y:
                missed = sorted(set(x["missed"]) & set(y["missed"]))
                br[k] = {"covered": total - len(missed), "total": total}
                if missed:
                    br[k]["missed"] = missed
            else:
                br[k] = {"covered": max(x["covered"], y["covered"]), "total": total}
        bt = sum(e["total"] for e in br.values())
        files[p] = dict(h, lines={"hit": sorted(hit), "miss": sorted(miss)}, branches=br,
                        totals={"lines": [len(hit), len(hit | miss)],
                                "branches": [sum(e["covered"] for e in br.values()), bt] if bt else None})
    return {"files": files, "when": harness["when"], "format": harness["format"], "lines": True,
            "derived": "union of before and harness alone"}


# ---- mutants ----

def mutants(run):
    out, seen = {}, {}
    for which in SIDES:
        rows = run.tsv_rows(".framer", "gain", "mutants-%s.tsv" % which)
        seen[which] = rows is not None
        for r in rows or []:
            if len(r) < 4:
                continue
            m = out.setdefault(r[0], {"id": r[0], "file": r[1], "line": int(r[2]) if r[2].isdigit() else 0,
                                      "operator": r[5] if len(r) > 5 else "", "text": r[4] if len(r) > 4 else "",
                                      "outcome": {s: None for s in SIDES}, "class": {"before": None, "after": None},
                                      "triage": {"before": None, "after": None}, "killers": []})
            m["outcome"][which] = r[3]
    # Reports in the mutation testing elements schema: Stryker, PIT, or mte.py from-mutmut.
    for which in SIDES:
        d = run.path(".framer", "logs", "mutation", which)
        for p in sorted(glob.glob(os.path.join(d, "*"))):
            if not p.endswith((".json", ".html", ".js")):
                continue
            try:
                ms = mte.mutants(mte.load(run.read(p) or ""), lambda key: mte_path(run, key))
            except (ValueError, TypeError, AttributeError) as e:
                print("explore.py: skipped %s: %s" % (os.path.relpath(p, run.root), e), file=sys.stderr)
                continue
            seen[which] = True
            for x in ms:
                m = out.setdefault(x["id"], {"id": x["id"], "file": x["file"], "line": x["line"],
                                             "operator": x["operator"], "text": x["text"],
                                             "outcome": {s: None for s in SIDES}, "class": {"before": None, "after": None},
                                             "triage": {"before": None, "after": None}, "killers": []})
                m["outcome"][which] = x["outcome"]
                if which != "harness":
                    m["class"][which] = m["class"][which] or x["class"]
                    m["triage"][which] = m["triage"][which] or x["triage"]
                    if x["class"] or x["triage"]:
                        seen["survivors_" + which] = True
                m["mte_killers"] = sorted(set(m.get("mte_killers", [])) | set(x["killers"]))
    # A live mutant whose last result came before a later merge reached it
    # is unknown, as gain.md's range counts it. Run 12's Explore showed
    # no-tests on lines three harness tests run (testFramer-7qn).
    for mid in due_ids(run):
        m = out.get(mid)
        if not m:
            continue
        for which in ("harness", "after"):
            if m["outcome"][which] and m["outcome"][which] not in ("killed", "timeout", "killed-before", "not-reached"):
                m["outcome"][which] = "stale"
    for which in ("before", "after"):
        rows = run.tsv_rows(".framer", "gain", "survivors-%s.tsv" % which)
        seen["survivors_" + which] = seen.get("survivors_" + which) or rows is not None
        for r in rows or []:
            if len(r) >= 7 and r[0] in out:
                m = out[r[0]]
                m["triage"][which] = {"class": r[4], "equivalent": r[5], "why": r[6]}
                m["class"][which] = "equivalent" if r[5] in ("likely", "yes") else r[4]
    return out, seen


def due_ids(run):
    """The ids mutfuncs.py says a merge job still owes a run, or none with no per-merge copy."""
    mf = os.path.join(os.path.dirname(HERE), "framer-recon", "mutfuncs.py")
    if not os.path.isfile(run.path(".framer", "logs", "mutation", "inc", "tool.env")) or not os.path.isfile(mf):
        return []
    import importlib.util
    try:
        spec = importlib.util.spec_from_file_location("framer_mutfuncs", mf)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return list(mod.State(run.root).due("merge"))
    except Exception as e:  # a broken state file costs the stale marks, never the tree
        print("explore.py: no stale marks, mutfuncs.py failed: %s" % e, file=sys.stderr)
        return []


def mte_path(run, key):
    """The run's path for a mutation report's file key: under sut/ when the file is there."""
    key = key.replace("\\", "/")
    if key.startswith(run.root + "/"):
        key = key[len(run.root) + 1:]
    for cand in (os.path.join("sut", key), key):
        if os.path.isfile(run.path(cand)):
            return cand
    found = jacoco.locate(key, run.path("sut"))  # PIT names a file by its package dir
    return os.path.join("sut", found) if os.path.isfile(run.path("sut", found)) else os.path.join("sut", key)


# Survivor classes no score counts, as mutants.py left_out() reads them.
LEFT_OUT = {"equivalent", "wording-only"}


def mutant_counts(ms, side):
    """Counts on one side, with survivors split by class so the page can filter them. None when none ran.

    left_out counts the mutants gain.md leaves out of every score, equivalent
    or wording-only on either side, so total less left_out is the scored base
    the docs use (testFramer-1mq.14).

    A left-out mutant counts with the survivors of its class, whatever its
    outcome, since the page takes left_out from the survivors. Run bp-pc2's
    tree counted one wording-only mutant a new test killed, so it said 1645
    killed after where gain.md said 1644. Its 7 left out before had no test,
    so the page also said 196 on lines no test runs for 189 (testFramer-1mq.5)."""
    c = {"total": 0, "killed": 0, "survived": 0, "no_tests": 0, "other": 0, "left_out": 0, "survived_by_class": {}}
    for m in ms:
        o = m["outcome"][side]
        if not o:
            continue
        c["total"] += 1
        left = {m["class"]["before"], m["class"]["after"]} & LEFT_OUT
        if left:
            c["left_out"] += 1
            c["survived"] += 1
            k = m["class"][side] if m["class"][side] in LEFT_OUT else sorted(left)[0]
            c["survived_by_class"][k] = c["survived_by_class"].get(k, 0) + 1
        elif o in ("killed", "timeout"):
            c["killed"] += 1
        elif o == "survived":
            c["survived"] += 1
            k = m["class"][side] or "unclassified"
            c["survived_by_class"][k] = c["survived_by_class"].get(k, 0) + 1
        elif o == "no-tests":
            c["no_tests"] += 1
        else:
            c["other"] += 1
    return c if c["total"] else None


def add_mcounts(parts):
    parts = [p for p in parts if p]
    if not parts:
        return None
    c = {"total": 0, "killed": 0, "survived": 0, "no_tests": 0, "other": 0, "left_out": 0, "survived_by_class": {}}
    for p in parts:
        for k in ("total", "killed", "survived", "no_tests", "other", "left_out"):
            c[k] += p.get(k, 0)
        for k, v in p["survived_by_class"].items():
            c["survived_by_class"][k] = c["survived_by_class"].get(k, 0) + v
    return c


def add_counts(parts):
    """Sum [covered, total] pairs. null when no part was measured."""
    parts = [p for p in parts if p is not None]
    return [sum(p[0] for p in parts), sum(p[1] for p in parts)] if parts else None


def sum_totals(ts):
    return {"lines": {s: add_counts([t["lines"][s] for t in ts]) for s in SIDES},
            "branches": {s: add_counts([t["branches"][s] for t in ts]) for s in SIDES},
            "mutants": {s: add_mcounts([t["mutants"][s] for t in ts]) for s in ("before", "after")}}


def function_nodes(sides, ofns=None):
    """Functions from the newest side that has them, with line counts on every side.
    A file no report gives functions for takes them from its outline."""
    defs = []
    for s in ("after", "harness", "before"):
        if sides[s] and sides[s]["functions"]:
            defs = sides[s]["functions"]
            break
    if not defs and ofns:
        defs = [{"name": o["name"], "line": o["line"], "end": o["end"]} for o in ofns]
    out = []
    for fn in defs:
        lines = {}
        for s in SIDES:
            c = sides[s]
            if not c:
                lines[s] = None
                continue
            own = next((g for g in c["functions"] if g["name"] == fn["name"] and g["line"] == fn["line"]), None)
            if own:
                lines[s] = own["lines"]
            elif c["lines"]["hit"] is not None:
                hit = [n for n in c["lines"]["hit"] if fn["line"] <= n <= fn["end"]]
                miss = [n for n in c["lines"]["miss"] if fn["line"] <= n <= fn["end"]]
                lines[s] = [len(hit), len(hit) + len(miss)]
            else:
                lines[s] = None
        out.append({"name": fn["name"], "line": fn["line"], "end": fn["end"], "lines": lines})
    return out


def py_ends(fns, rel, text):
    """Each Python function's end from ast's end_lineno, in place.

    A coverage report gives a function's statement lines, so its last line
    is where the last statement starts. Run demo-qs-2's greeks ended at 2979,
    the start of a 7-line return, and stats.py:2985 read as outside any
    function (cold-read panel 2: 21 of 232 functions ended early)."""
    if not text or not rel.endswith(".py"):
        return
    try:
        tree = ast.parse(text)
    except (SyntaxError, ValueError):
        return
    ends = {}
    for node in ast.walk(tree):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.end_lineno:
            for start in [node.lineno] + [d.lineno for d in node.decorator_list]:
                ends[start] = max(ends.get(start, 0), node.end_lineno)
    for fn in fns:
        end = ends.get(fn["line"])
        if end and end > fn["end"]:
            fn["end"] = end


# ---- harness tests ----

def py_def(text, line):
    """The first and last line of the def that starts at line, decorators included."""
    lines = text.splitlines()
    i = line - 1
    if not 0 <= i < len(lines):
        return None
    while i < len(lines) and lines[i].lstrip().startswith("@"):
        i += 1
    start = line
    indent = len(lines[i]) - len(lines[i].lstrip()) if i < len(lines) else 0
    end = i + 1
    while end < len(lines) and (not lines[end].strip() or len(lines[end]) - len(lines[end].lstrip()) > indent
                                or lines[end].lstrip()[:1] in ")]"):
        end += 1
    while end > i + 1 and not lines[end - 1].strip():
        end -= 1
    return [start, end]


def def_line(text, test):
    func = test.split("::")[-1]
    lines = text.splitlines()
    for i, l in enumerate(lines):
        if re.match(r"\s*(async\s+)?def %s\b" % re.escape(func), l):
            while i > 0 and lines[i - 1].lstrip().startswith("@"):
                i -= 1
            return i + 1
    return None


def harness_tests(run):
    """Each harness test's provenance: trace.tsv once wrap wrote it, else the test files."""
    rows = run.tsv_dicts("harness", "trace.tsv")
    if rows is not None:
        return [{"file": r.get("file", ""), "test": r.get("test", ""), "driver": r.get("driver", ""),
                 "proves": r.get("proves", ""), "oracle": r.get("oracle", ""), "kind": r.get("kind", ""),
                 "expected_from": r.get("expected_from", ""), "kind_declared": r.get("kind_declared", ""),
                 "row": r} for r in rows], True
    out = []
    if provenance is None:
        return out, False
    answers = provenance.picks(run.path(".framer"))
    for dirpath, dirs, files in os.walk(run.path("harness")):
        dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d not in ("__pycache__", "node_modules"))
        for name in sorted(files):
            p = os.path.relpath(os.path.join(dirpath, name), run.root)
            if not provenance.TEST_FILE.search(p) or provenance.lang(p) is None:
                continue
            src = run.read(p) or ""
            try:
                found = provenance.tests_in(p, src) or []
            except (SyntaxError, ValueError):
                found = []
            for t in found:
                f = t.get("fields", {})
                kind, src = provenance.kind_from(f, t.get("pins"), answers)
                out.append({"file": p, "test": t["test"], "driver": f.get("Driver", ""), "proves": f.get("Proves", ""),
                            "oracle": f.get("Oracle", ""), "kind": kind, "line": t.get("line"),
                            "expected_from": src, "kind_declared": f.get("Kind", ""), "row": None})
    return out, False


def covers_reports(run):
    """{test id: {file: [lines]}} from trace.sh covers, one report per test."""
    out = {}
    for idf in glob.glob(run.path(".framer", "logs", "trace", "covers", "*.id")):
        stem = idf[:-3]
        rep = None
        for ext in (".json", ".info", ".xml"):
            if os.path.isfile(stem + ext):
                rep = load_report(run, stem + ext)
                break
        tid = (run.read(os.path.relpath(idf, run.root)) or "").strip()
        if rep and tid:
            out[tid] = {p: s["lines"]["hit"] for p, s in rep["files"].items() if s["lines"]["hit"]}
    return out


def covers_contexts(run):
    """{test id: {file: [lines]}} from a gain report with per-test contexts (coverage json --show-contexts)."""
    out = {}
    for p in glob.glob(run.path(".framer", "logs", "gain", "*.json")):
        try:
            with open(p, encoding="utf-8") as f:
                rep = json.load(f)
        except (OSError, ValueError):
            continue
        for key, entry in (rep.get("files") or {}).items() if isinstance(rep, dict) else []:
            ctx = entry.get("contexts") if isinstance(entry, dict) else None
            if not ctx:
                continue
            rel = run.norm(key)
            for line, names in ctx.items():
                for name in names:
                    t = re.sub(r"\[.*\]$", "", name.split("|")[0])
                    if t:
                        out.setdefault(t, {}).setdefault(rel, set()).add(int(line))
        if out:
            break
    return {t: {p: sorted(v) for p, v in fs.items()} for t, fs in out.items()}


def match_cover(covers, file, test):
    if file + "::" + test in covers:
        return covers[file + "::" + test]
    for tid, v in covers.items():
        f, _, t = tid.partition("::")
        if t == test and (file.endswith("/" + f) or f.endswith("/" + file) or f == file):
            return v
    return None


# ---- expectations and stakes ----

def expectations(run):
    out, cur = [], None
    for line in (run.read(".framer", "expectations.md") or "").splitlines():
        m = re.match(r"^### ((?:doc|inv|char|dict)-\d+) \(rank (\d+)\)\s*(\[\w+\])?", line)
        if m:
            cur = {"id": m.group(1), "rank": int(m.group(2)), "tag": m.group(3) or ""}
            out.append(cur)
            continue
        m = re.match(r"^(Claim|Source|Message|Ran|Layer|Area|Stake|Confidence|Conflict|Open|Supersedes): (.*)", line)
        if cur and m:
            cur[m.group(1).lower()] = m.group(2).strip()
    # A correction is a new entry, so a repeated id keeps its first.
    seen, kept = set(), []
    for e in out:
        if e["id"] not in seen:
            seen.add(e["id"])
            kept.append(e)
    for e in kept:
        e["stakes"] = ["%s %s" % (k.lower(), n) for k, n in STAKE_ID.findall(e.get("stake", ""))]
    return kept


def stakes(run, files):
    user_lines = [l.strip() for l in (run.read(".framer", "stakes.md") or "").splitlines()
                  if l.strip() and not l.lstrip().startswith("#")]
    user = [{"id": "stake %d" % (i + 1), "n": i + 1, "text": l} for i, l in enumerate(user_lines)]
    text = run.read(".framer", "recon", "stakes.md") or ""
    head = text.split("\n---", 1)[0]
    risk = re.search(r"^RISK:\s*(.*)$", head, re.M)
    top = re.search(r"^LINE:\s*(.*)$", head, re.M)
    names = {}
    for rel in files:
        names.setdefault(os.path.basename(rel), []).append(rel)
    areas = []
    for line in text.splitlines():
        # "1. Metric math, sut/quantstats/stats.py (3616 lines). Rank 1 ..." The title
        # runs to the first comma or sentence end. Run demo-qs-2's export kept only area
        # 4, since a title of [^.]+ stopped inside "stats.py" and the line was skipped.
        m = re.match(r"^(\d+)\. (.+?)\.(?:\s+(.*)|$)", line)
        if not m:
            continue
        if "," in m.group(2):
            title, rest = m.group(2).split(",", 1)[0].strip(), line[m.start(2):].split(",", 1)[1].strip()
        else:
            title, rest = m.group(2).strip(), m.group(3) or ""
        found = []
        for tok in re.findall(r"[\w./-]+\.\w+", line):
            hits = [tok] if tok in files else names.get(os.path.basename(tok), [])
            for rel in hits[:1]:
                if rel not in found:
                    found.append(rel)
        areas.append({"id": "area %s" % m.group(1), "rank": int(m.group(1)), "title": title,
                      "text": rest, "files": found})
    risk_paths = [r.strip() for r in risk.group(1).split(",") if r.strip()] if risk else []
    return {"user": user, "line": top.group(1) if top else "", "risk": risk_paths, "areas": areas,
            "recon": bool(text)}


def mentions(run, files):
    """Doc rows that name a file, so the file view can link back to them."""
    by_name = {}
    for rel in files:
        base = os.path.basename(rel)
        if base.startswith("__init__"):
            continue
        by_name.setdefault(base, []).append(rel)
    out = {}
    for doc in ("RECON", "BUILD", "PRESENT"):
        for n, line in enumerate((run.read(".framer", doc + ".md") or "").splitlines(), 1):
            for base, rels in by_name.items():
                # The file's name with its extension, so "stats" in a sentence doesn't count
                # (cold-read panel 2: 71 of 242 rows didn't name the file).
                if re.search(r"(?<![\w])%s\b" % re.escape(base), line):
                    for rel in rels:
                        lst = out.setdefault(rel, [])
                        if len(lst) < 40:
                            lst.append({"doc": doc, "line": n, "text": line.strip()[:240]})
    return out


def unique_keys(paths, short):
    """The shortest name that picks each path out: its basename, else its path less the prefix."""
    counts = {}
    for p in paths:
        counts[short(p)] = counts.get(short(p), 0) + 1
    return {p: short(p) if counts[short(p)] == 1 else p for p in paths}


# ---- the code view's map (testFramer-1mq.13) ----

def code_entry(text, fns, kind):
    """A file's line count and functions, for coderefs.py and explore.js's code view."""
    return {"kind": kind, "lines": len(text.splitlines()),
            "functions": [[n, a, b] for n, a, b in sorted(fns, key=lambda f: (f[1], -f[2]))]}


def harness_code(src, tests):
    """Each harness test file's map: its tests' defs are its functions."""
    out = {}
    for path, text in src.items():
        if not text:
            continue
        fns = [(t["name"].split("::")[-1], t["def"][0], t["def"][1]) for t in tests
               if t["file"] == path and t.get("def")]
        out[path] = code_entry(text, fns, "harness")
    return out


# ---- the whole ----

MERGE = re.compile(r"^## T\+(\d+) (auto|live) (\S+)$")


def notes(run, files):
    """A change note per merge, oldest first, from what the merge left: the
    gate log's merge line, the bead's brief, the kill check's rows and the
    coverage already measured for the module the brief broke. A merge runs
    no coverage, so after is null until a later report measures it."""
    log = run.read(".framer", "gate-log.md")
    if log is None:
        return []
    kills = {}
    for r in run.tsv_rows(".framer", "gain", "survivor-kills.tsv") or []:
        if len(r) >= 6:
            kills.setdefault(r[2], []).append(r)
    out = []
    cur = None
    for line in log.splitlines():
        m = MERGE.match(line)
        if m:
            cur = {"id": m.group(3), "t": int(m.group(1)), "event": m.group(2), "sha": None, "title": None}
            out.append(cur)
            continue
        if line.startswith("## "):
            cur = None
        elif cur is not None and cur["sha"] is None and line.startswith("Merge: "):
            mm = re.match(r"Merge: `([^`]*)`, (.*)$", line)
            if mm:
                cur["sha"], cur["title"] = mm.group(1), mm.group(2)
    for n in out:
        brief = run.read(".framer", "briefs", n["id"] + ".md") or ""
        field = lambda k: next((l.split(":", 1)[1].strip() for l in brief.splitlines() if l.startswith(k + ":")), None)
        n["test"], n["proves"] = field("Fails"), field("Proves")
        rows = kills.get(n["id"], [])
        n["kills_run"] = bool(rows)
        n["killed"] = [r[0] for r in rows if r[5] == "killed"]
        # A row with no test (-) died to a test already on main, not this bead's.
        # Run demo-qs-2 credited kurtosis's merge with 17 where its tests killed 3.
        n["killed_own"] = [r[0] for r in rows if r[5] == "killed" and r[3] not in ("", "-")]
        n["survived"] = [r[0] for r in rows if r[5] == "survived"]
        brk = re.match(r"(\S+?):\d+", field("Break") or "")
        rel = brk.group(1) if brk else None
        if rel and rel not in files:
            rel = next((p for p in files if p.endswith("/" + rel)), None)
        n["module"] = rel
        n["coverage"] = None
        if rel:
            f = files[rel]
            b, a = f.get("before"), f.get("after")
            n["coverage"] = {"before": b["covered"] if b else None, "after": a["covered"] if a else None,
                             "stmts": (a or b or {}).get("stmts")}
    return out


# ---- checked decisions (checked.py, testFramer-6ew.1) ----

CHECK_KEEP = ("line", "col", "kind", "node", "side", "text", "before", "after", "reach_sut", "reach_harness",
              "by_before", "by_after", "how", "how_before")


def ck5(r, side):
    """A probe's state with its catch split out (testFramer-6ew.3): deliberate or incidental for checked.

    A results.json from before the split has no catch, and keeps checked.
    """
    if r[side] == "checked":
        return r.get("catch_" + side) or "checked"
    return r[side]


def checked_rows(run):
    """{file: [probe rows]} from .framer/checked/results.json, or None when checked.py hasn't run."""
    text = run.read(".framer", "checked", "results.json")
    if not text:
        return None
    try:
        rows = json.loads(text)
    except ValueError:
        return None
    out = {}
    for r in rows:
        out.setdefault(r["file"], []).append(r)
    return out


def check_state(r):
    if r is None:
        return None
    return {"before": ck5(r, "before"), "after": ck5(r, "after"), "reach": r["reach_sut"] + r["reach_harness"],
            "reach_sut": r["reach_sut"], "reach_harness": r["reach_harness"],
            "by": r["by_after"] or r["by_before"], "how": r["how"], "by_before": r["by_before"],
            "how_before": r.get("how_before", ""), "tests": r.get("tests", [])[:12]}


def attach_checked(fns, rows, measured):
    """Put each probe on the tightest function around it, and a checked state on each if, elif, else and while arm.

    An arm's state is a third one beside taken or not: checked when forcing
    its decision the other way failed a test that took it, unchecked when
    every such test passed, not reached when none took it. Checked splits
    into deliberate (a test's assert or raises check failed) and incidental
    (only a crash or timeout). A run checked.py hasn't measured gets no
    checked key at all.
    """
    for fn in fns:
        if measured:
            fn["checked"] = {"fn": {}, "probes": []}
        else:
            fn.pop("checked", None)
    if not measured or not rows:
        return
    for r in rows:
        around = [fn for fn in fns if fn["line"] <= r["line"] <= fn["end"]]
        if not around:
            continue
        fn = min(around, key=lambda g: g["end"] - g["line"])
        if r["kind"] == "fn":
            fn["checked"]["fn"][r["side"]] = check_state(r)
        else:
            kept = {k: r.get(k, "") for k in CHECK_KEEP}
            kept["before"], kept["after"] = ck5(r, "before"), ck5(r, "after")
            fn["checked"]["probes"].append(kept)
    arms = {(r["line"], r["side"]): r for r in rows if r["kind"] == "arm" and r["node"] in ("if", "elif", "while")}

    def walk(ds):
        for d in ds:
            prev = None
            for a in d["arms"]:
                key = None
                if a["label"] in ("then", "elif", "else if", "body"):
                    key = (a["at"], "T")
                elif a["label"] in ("else", "no else") and prev is not None:
                    key = (prev["at"], "F")
                a["checked"] = check_state(arms.get(key)) if key else None
                prev = a
                walk(a["decisions"])
    for fn in fns:
        if fn.get("outline"):
            walk(fn["outline"]["decisions"])


def build(root):
    """The index and the group chunks, as (index, [(group id, chunk)])."""
    run = Run(root)
    measured = {}

    reps = reports_in(run, os.path.join(".framer", "logs", "coverage"))
    before = reps[0][1] if reps else from_tsv(run, ".framer", "gain", "before.tsv")
    gain = reports_in(run, os.path.join(".framer", "logs", "gain"))
    combined = next((r for p, r in gain if "combined" in os.path.basename(p).lower()), None)
    harness = next((r for p, r in gain if "combined" not in os.path.basename(p).lower()), None)
    if harness is None and combined is None:
        harness = from_tsv(run, ".framer", "gain", "harness.tsv")
        combined = from_tsv(run, ".framer", "gain", "combined.tsv")
    after = combined
    if after is None and harness is not None and before is not None:
        after = union(before, harness)
    elif after is None:
        after = harness
    reports = {"before": before, "harness": harness, "after": after}
    measured.update({k: bool(v) for k, v in reports.items()})

    muts, seen = mutants(run)
    sut_files = set()
    for rep in reports.values():
        if rep:
            sut_files |= set(rep["files"])
    sut_files |= {m["file"] for m in muts.values() if m["file"]}
    keys = unique_keys(sorted(sut_files), os.path.basename)

    measured["mutants_before"] = seen["before"]
    measured["mutants_after"] = seen["after"] or seen["harness"]
    measured["survivors_before"] = seen["survivors_before"]
    measured["survivors_after"] = seen["survivors_after"]

    prov, traced = harness_tests(run)
    covers = covers_reports(run)
    if not covers:
        covers = covers_contexts(run)
    measured["covers"] = bool(covers)
    reruns = run.tsv_dicts(".framer", "logs", "trace", "reruns.tsv")
    measured["reruns"] = reruns is not None
    measured["trace"] = traced
    tests, harness_src, kill_measured = [], {}, False
    for p in prov:
        src = run.read(p["file"]) or ""
        harness_src.setdefault(p["file"], src)
        row = p["row"] or {}
        line = p.get("line") or def_line(src, p["test"])
        func = p["test"].split("::")[-1]
        cases = [r for r in reruns or [] if r.get("name") == func or (r.get("name") or "").startswith(func + "[")]
        km = bool(row.get("kills_run"))
        kill_measured = kill_measured or km
        killed = [k for k in (row.get("killed") or "").split(",") if k]
        t = {
            "id": p["file"] + "::" + p["test"], "key": "", "file": p["file"], "name": p["test"],
            "driver": p["driver"], "proves": p["proves"], "oracle": p["oracle"], "kind": p["kind"],
            "expected_from": p.get("expected_from", ""), "kind_declared": p.get("kind_declared", ""),
            "entries": sorted(set(ENTRY.findall(p["driver"] + " " + p["oracle"])),
                              key=lambda e: (e.split("-")[0], int(e.split("-")[1]))),
            "stakes": ["%s %s" % (k.lower(), n) for k, n in STAKE_ID.findall(p["driver"])],
            "counts": {"lines": row.get("lines", ""), "branches": row.get("branches", ""), "only": row.get("only", "")}
            if traced else None,
            "reruns": {"passed": row.get("reruns_passed", ""), "run": row.get("reruns_run", ""),
                       "cases": [{"name": r.get("name", ""), "runs": r.get("runs", ""), "passed": r.get("passed", ""),
                                  "xfail": r.get("xfail", "0")} for r in cases]}
            if traced and row.get("reruns_run") else None,
            "kills": {"kills": row.get("kills", ""), "run": row.get("kills_run", ""), "killed": killed} if km else None,
            "def": py_def(src, line) if line else None,
            "footprint": None,
        }
        t["_covers"] = match_cover(covers, p["file"], p["test"]) if covers else None
        tests.append(t)
        for k in killed:
            if k in muts:
                muts[k]["killers"].append(t["id"])
    # A mutation report's killedBy fills in where trace.tsv names no killer.
    for m in muts.values():
        if not m["killers"] and m.get("mte_killers"):
            m["killers"] = list(m["mte_killers"])
    measured["kills"] = kill_measured
    tkeys = unique_keys([t["id"] for t in tests], lambda i: i.split("::", 1)[1] if "::" in i else i)
    for t in tests:
        t["key"] = tkeys[t["id"]]

    # Lines per test per file, then load lines and each test's footprint.
    line_tests, load = {}, {}
    for rel in sut_files:
        sets = [set(t["_covers"][rel]) for t in tests if t["_covers"] and rel in t["_covers"]]
        load[rel] = sorted(set.intersection(*sets)) if len(sets) > 1 else []
        lt = {}
        for t in tests:
            for n in (t["_covers"] or {}).get(rel, []):
                lt[n] = lt.get(n, 0) + 1
        line_tests[rel] = lt
    for t in tests:
        if t["_covers"] is None:
            continue
        fp = {}
        for rel, lines in t["_covers"].items():
            if rel not in sut_files:
                continue
            ld = set(load[rel])
            beyond = len([n for n in lines if n not in ld])
            fp[rel] = {"lines": len(lines), "load": len(lines) - beyond, "beyond": beyond,
                       "only": len([n for n in lines if line_tests[rel].get(n) == 1])}
        t["footprint"] = fp

    ment = mentions(run, {rel: None for rel in sut_files})
    by_file = {}
    for m in muts.values():
        by_file.setdefault(m["file"], []).append(m)

    # Each file's group: from the newest report that has the file, else the language rule.
    reader = langs.Reader(run.path("sut"))
    files = {}
    for rel in sorted(sut_files):
        sides = {s: (reports[s]["files"].get(rel) if reports[s] else None) for s in SIDES}
        grp = next((sides[s]["group"] for s in ("after", "harness", "before") if sides[s] and sides[s].get("group")), None)
        if grp is None:
            inner = rel[4:] if rel.startswith("sut/") else rel
            grp = langs.group_of(inner, reader)
        fm = sorted(by_file.get(rel, []), key=lambda m: (m["line"], m["id"]))
        totals = {
            "lines": {s: (sides[s]["totals"]["lines"] if sides[s] else None) for s in SIDES},
            "branches": {s: (sides[s]["totals"]["branches"] if sides[s] else None) for s in SIDES},
            "mutants": {s: mutant_counts(fm, s) for s in ("before", "after")},
        }
        files[rel] = {
            "group": grp,
            "summary": {"path": rel, "key": keys[rel], "name": os.path.basename(rel),
                        "lang": (sides["after"] or sides["before"] or sides["harness"] or {}).get("lang") or grp[0],
                        "totals": totals},
            "sides": sides, "mutants": fm,
        }

    # Each function's decisions, from tree-sitter, in one batch.
    sources = {rel: run.read(rel) for rel in files}
    outs, outline_by, outline_why = outline.outlines({rel: sources[rel] for rel in files})
    measured["outline"] = bool(outs)
    checks = checked_rows(run)
    measured["checked"] = checks is not None

    names = {}
    for f in files.values():
        names.setdefault(f["group"][1], set()).add(f["group"])
    byg = {}
    for rel, f in files.items():
        byg.setdefault(f["group"], []).append(rel)
    group_list, chunks, code = [], [], {}
    for gi, (g, rels) in enumerate(sorted(byg.items(), key=lambda kv: (kv[0][1], kv[0][0]))):
        lang, gname, gkind = g
        gid = gname if len(names[gname]) == 1 else "%s (%s)" % (gname, lang)
        full = []
        for rel in rels:
            f = files[rel]
            sm = dict(f["summary"])
            cov = {s: ({"lines": f["sides"][s]["lines"], "branches": f["sides"][s]["branches"]}
                       if f["sides"][s] else None) for s in SIDES}
            ol = outs.get(rel)
            fns = function_nodes(f["sides"], ol["functions"] if ol else None)
            py_ends(fns, rel, sources[rel])
            branchtree.attach(fns, ol["functions"] if ol else None, cov, f["mutants"])
            attach_checked(fns, (checks or {}).get(rel), checks is not None)
            if sources[rel] is not None:
                code[rel] = code_entry(sources[rel], [(fn["name"], fn["line"], fn["end"]) for fn in fns], "sut")
            if ol:
                structure = {"by": outline_by, "note": None}
            elif sources[rel] is None:
                structure = {"by": None, "note": "the source isn't in the working repo"}
            elif not outline.lang_for(rel):
                structure = {"by": None, "note": "no tree-sitter grammar here for %s" % sm["lang"]}
            else:
                structure = {"by": None, "note": outline_why or "tree-sitter found no functions"}
            full.append(dict(sm, source=sources[rel], functions=fns, structure=structure,
                             coverage=cov,
                             mutants=[{k: m[k] for k in ("id", "line", "operator", "text", "outcome", "class",
                                                         "triage", "killers")} for m in f["mutants"]],
                             covers={t["key"]: t["_covers"][rel] for t in tests
                                     if t["_covers"] and rel in t["_covers"]},
                             load=load[rel], mentions=ment.get(rel, [])))
        chunk = {"schema": treebuild.SCHEMA, "kind": "group", "group": gid, "files": full}
        text = json.dumps(chunk, separators=(",", ":"))
        name = "groups/g%d-%s.json" % (gi, hashlib.sha1(text.encode()).hexdigest()[:10])
        chunks.append((name, text))
        summaries = [files[rel]["summary"] for rel in rels]
        group_list.append({"id": gid, "name": gname, "kind": gkind, "lang": lang, "chunk": name,
                           "totals": sum_totals([s["totals"] for s in summaries]), "files": summaries})

    for t in tests:
        del t["_covers"]
        if t["kills"]:
            # Where each killed mutant sits, so the test view needn't load every chunk.
            t["kills"]["where"] = {k: [muts[k]["file"], muts[k]["line"], muts[k]["text"][:200]]
                                   for k in t["kills"]["killed"] if k in muts}
    note_files = {rel: {s: ({"covered": f["summary"]["totals"]["lines"][s][0],
                             "stmts": f["summary"]["totals"]["lines"][s][1]}
                            if f["summary"]["totals"]["lines"][s] else None) for s in ("before", "after")}
                  for rel, f in files.items()}
    change = notes(run, note_files)
    measured["notes"] = bool(change)

    stage = None
    try:
        stage = json.loads(run.read(".framer", "progress.json") or "{}").get("stage")
    except ValueError:
        pass
    index = {
        "schema": treebuild.SCHEMA, "kind": "index",
        "run": os.path.basename(run.root),
        "generated": datetime.datetime.now().isoformat(timespec="seconds"),
        "stage": stage if isinstance(stage, str) else None,
        "measured": measured,
        "reports": {k: ({"format": v["format"], "when": v["when"], "lines": v["lines"], "derived": v["derived"]}
                        if v else None) for k, v in reports.items()},
        "project": {"name": os.path.basename(run.root),
                    "totals": sum_totals([g["totals"] for g in group_list]), "groups": group_list},
        "tests": tests,
        "harness_src": harness_src,
        "code": dict(code, **harness_code(harness_src, tests)),
        "expectations": expectations(run),
        "stakes": stakes(run, files),
        "notes": change,
        "terms": glossary(),
    }
    # The pages say "the user" for the person and [user] for the tag
    # (testFramer-1mq.14). Source code keeps its own text.
    for k in ("tests", "expectations", "stakes", "notes", "terms"):
        index[k] = user_strings(index[k])
    return index, chunks


def user_strings(x):
    """x with canon.user_words on every string in it, keys included."""
    if isinstance(x, str):
        return canon.user_words(x)
    if isinstance(x, list):
        return [user_strings(v) for v in x]
    if isinstance(x, dict):
        return {canon.user_words(k): user_strings(v) for k, v in x.items()}
    return x


def glossary():
    """The rig's glossary, layouts/terms.json, so Explore hovers the same definitions the docs do (testFramer-1mq.12)."""
    try:
        with open(os.path.join(HERE, "layouts", "terms.json"), encoding="utf-8") as f:
            return {str(k): str(v) for k, v in json.load(f).items()}
    except (OSError, ValueError, AttributeError):
        return {}


CHUNK = re.compile(r"^g\d+-[0-9a-f]{10}\.json$")


def write(index, chunks, out):
    """Chunks first, then the index, each whole. Chunks neither this index nor
    the one before it names go, so a page one poll behind still finds its own."""
    d = os.path.dirname(os.path.abspath(out))
    gdir = os.path.join(d, "groups")
    os.makedirs(gdir, exist_ok=True)
    keep = {os.path.basename(n) for n, _ in chunks}
    try:
        with open(out, encoding="utf-8") as f:
            old = json.load(f)
        keep |= {os.path.basename(g.get("chunk", "")) for g in old.get("project", {}).get("groups", [])}
    except (OSError, ValueError, AttributeError):
        pass
    for name, text in chunks:
        p = os.path.join(d, name)
        if not os.path.exists(p):
            with open(p + ".tmp", "w", encoding="utf-8") as f:
                f.write(text)
            os.replace(p + ".tmp", p)
    tmp = out + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(index, f, separators=(",", ":"))
    os.replace(tmp, out)
    for name in os.listdir(gdir):
        if CHUNK.match(name) and name not in keep:
            os.remove(os.path.join(gdir, name))


def main(argv):
    if len(argv) not in (2, 3):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    root = argv[1]
    if not os.path.isabs(root):
        print("explore.py: the root must be an absolute path, got %r" % root, file=sys.stderr)
        return 2
    if not os.path.isdir(os.path.join(root, ".framer")):
        print("explore.py: %s has no .framer" % root, file=sys.stderr)
        return 2
    out = argv[2] if len(argv) == 3 else os.path.join(root, ".framer", "viewer", "explore", "tree.json")
    index, chunks = build(root)
    write(index, chunks, out)
    m = index["measured"]
    nfiles = sum(len(g["files"]) for g in index["project"]["groups"])
    nmut = sum((f["totals"]["mutants"]["before"] or f["totals"]["mutants"]["after"] or {}).get("total", 0)
               for g in index["project"]["groups"] for f in g["files"])
    print("explore.py: %d groups, %d files, %d tests, %d mutants, %d expectations. measured: %s. not yet: %s -> %s" % (
        len(index["project"]["groups"]), nfiles, len(index["tests"]), nmut, len(index["expectations"]),
        ", ".join(k for k, v in m.items() if v) or "nothing",
        ", ".join(k for k, v in m.items() if not v) or "nothing", out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
