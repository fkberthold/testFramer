#!/usr/bin/env python3
"""Aim test beads at the decisions the tests run but never check (testFramer-6ew.2).

usage: writer.py targets ROOT BEADS_JSON
       writer.py pick ROOT BEADS_JSON N T OUTDIR
       writer.py check ROOT ID [--driver TEXT]
       writer.py status ROOT BEADS_JSON
       writer.py met ROOT BEADS_JSON TARGET
       writer.py next ROOT BEADS_JSON
       writer.py vet ROOT BEADS_JSON ID OUT
       writer.py remeasure ROOT ID

checked.py (testFramer-6ew.1) lists each probe of a Python risk module
and says whether the tests check it. This script turns what's left into
test beads the normal workers write, and holds their tests to one rule at
the gate: a test is kept only if it fails with its probe on, by an assert,
and passes or strict-xfails on main. It's Meta's ACH loop with
SymPrompt's path prompt and agentic PBT's doc reading, from
rehearsals/research/ast-branch-tests.md.

targets prints one row a target from .framer/checked/results.json, the
group it falls in and why it was taken or left. A target is a probe that
reads unchecked after the harness, or one no test reaches. A probe an open
bead's Driver names, or one a merged bead's gate check caught, is left.

Each function is data, html or plot code, and its kind sets the oracle
[frank 2026-12-08]. A plot function has a name word like plot, chart or
figure, or calls plt, matplotlib, seaborn or plotly. Only its None probe is
a target, since a plot test checks at most that it returns a figure
without raising on tricky inputs. An html function has a name word like
html, table or embed, or holds an HTML tag in a string. Its tests are
properties: the output parses under a strict HTML5 parser, holds no
traceback and no nan, None or inf where a number belongs, escapes tricky
characters in titles and names, and its metrics table equals the data
function's. Every other function is data, and its tests take values from
the docs. WRITER_PLOT and WRITER_HTML, Python regexes, replace the name
words.

pick drafts up to N beads in OUTDIR/graph.json for bd create --graph,
with OUTDIR/entries.md for new expectation entries, OUTDIR/log.txt one
line a bead and OUTDIR/skipped.tsv each group it left and why. A bead
holds one function's targets, nested functions folded into the one a test
can call, up to WRITER_GROUP (6) probes, function probes first, then
unchecked arms and conditions, then unreached ones. Up to WRITER_SURVIVORS
(2) surviving mutants on the function's lines join it, when no bead names
them and no kill took them. Groups with an unchecked function probe come
first, most reaching tests first. Each bead carries every probe with its
id and the guards a test must pass to reach it, read from the ast, and the
doc passages that cover the function: its docstring, an expectations.md
entry and README or docs/ prose that names it. A data group with no doc
passage is skipped, since a test would have to take its expected value
from the code. The Oracle is the entry that covers the function, else a
new doc entry quoting the docstring or the passage. An html or plot group
needs no doc: its Oracle is a new inv entry stating the properties. Data
groups come first, then html, then plot. A function with an open writer
bead waits for it. It prints the count drafted.

check runs the kept-only-if rule for bead ID, whose Driver names its
probes as "probe <id>" (read with bd, or from --driver). The new tests
are the Python tests in files bead/ID changed that main lacks. It calls
checked.py's incremental entry point (`checked.py run ROOT --probes ...
--tests ... --sut WORKTREE/sut --out .framer/logs/probe/ID/probe-check.json
--cwd WORKTREE --all`), which copies that sut/, puts the probes in it and
runs the new tests from the worktree, once with no probe on and once per
probe. The env is the one harness/run gives: .framer/test.env and
harness/support/*/env.sh. A probe is caught when a new test that passed
with no probe on fails with it on through an assert, pytest.fail, a
pytest.raises that saw nothing or the wrong exception, or when a test that
strict-xfailed passes. A crash or a timeout is incidental and doesn't count. Each new
test must pass or strict-xfail on main and catch at least one probe,
unless the bead also names survivors, whose kills the kill check judges.
It prints a caught, survived or not kept line each, writes
.framer/logs/kill/ID.probes (result, probe, test, how) and exits 0 when
every probe is caught and every test kept, 1 when not, 2 when it couldn't
run. framer.sh kill-check calls it, so the gate needs no new step.
WRITER_RUN_SECONDS (300) caps each pytest run.

status prints the targets left, the probes open beads hold and the probes
merged beads caught.

Drafting is target-driven, with natural stops [frank 2026-12-08]. Every
bead names its targets. A target with no oracle, or one shown unkillable,
goes to .framer/writer-gaps.tsv with why, never into a bead. A probe is
unkillable when both ways run the same code (an if whose body and else
match), when the function already returns a zero where the zero probe
would, or when a bead's notes say "unkillable: <probe id>: <why>". pick
drafts one bead per related group of open targets and stops when none are
left. N, from PLAN_MAX_BEADS, only stops a runaway.

next prints the count of groups pick could draft now and exits 0, or
prints why none and exits 1: no open target with an oracle is left, or
the last WRITER_YIELD_BEADS (3) merged checked-decision beads caught fewer
than WRITER_MIN_CATCHES (1) probes each at the gate, as survivors.py's
yield steer reads survivor beads.

One bead can close another's targets [frank 2026-12-08]. A target is
closed when a check sees it deliberately, by an assert or an expected
exception: a probe checked.json calls checked by an assert, one a merged
bead's gate check caught, one a per-merge re-probe caught
(.framer/gain/probe-kills.tsv), and a survivor survivors.py counts killed.
A probe checked only by a crash or timeout stays open, so a bead that adds
the deliberate check is an upgrade, and targets lists it.

vet prints what dispatch does with bead ID before a worker gets it: "go",
"supersede: <target> by <closer>; ..." when every target on its Driver is
closed, or "narrow: ..." when some are, with the narrowed description in
OUT. check skips a probe already closed, so a new test that catches only
closed probes catches none and isn't kept.

remeasure re-probes, after bead ID merged, the open probes its new tests
reach, read from their coverage reports (the gate's dup-check covers and
the per-merge ones). It runs the merged tests on main with each probe on,
as check does, and appends each deliberate catch to
.framer/gain/probe-kills.tsv. WRITER_REMEASURE_SECONDS (600) caps it.
framer.sh post-merge starts it in the background.

met prints the share of reached probes checked: checked.json's after
count, plus probes a merged bead caught at the gate, over the probes
reached after. It exits 0 when that share is at TARGET percent or more, 1
when it's below, 2 with no measure. framer.sh dispatch keeps drafting
checked-decision beads while it's below CHECKED_TARGET.
"""
import ast
import collections
import glob
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FN_RANK = {"zero": 0, "const": 1, "none": 2}
PLOT_WORDS = r"(^|_)(plot|plots|plotting|draw|chart|charts|figure|fig|savefig|snapshot|heatmap|histogram|bar|bars)(_|$)"
HTML_WORDS = r"(^|_)(html|htm|table|embed|render|repr|style|styled|template|page)(_|$)"
PLOT_CALLS = re.compile(r"^(plt|pyplot|matplotlib|_plt|sns|seaborn|plotly|px)\b|\.savefig$")
TAG = re.compile(r"<(/?)(html|head|body|table|tr|td|th|div|span|p|h[1-6]|img|style|script|a|ul|li|br)\b", re.I)
DOC_EXT = (".md", ".rst", ".txt")


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


_MODS = {}


def mod(name):
    if name not in _MODS:
        path = {"checked": os.path.join(HERE, "checked.py"), "survivors": os.path.join(HERE, "survivors.py"),
                "provenance": os.path.join(HERE, "..", "framer-gate", "provenance.py")}[name]
        _MODS[name] = load("framer_writer_" + name, path)
    return _MODS[name]


def say(msg):
    print("writer: " + msg, file=sys.stderr, flush=True)


def text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        return ""


def flat(s, n=None):
    s = " ".join((s or "").split())
    return s if n is None or len(s) <= n else s[:n - 3].rstrip() + "..."


def field(desc, name):
    for line in (desc or "").split("\n"):
        if line.startswith(name + ":"):
            return line[len(name) + 1:].strip()
    return ""


def driver_probes(text_):
    """Each "probe <id>" item of a Driver, from a bead description or the Driver line's own text."""
    d = field(text_, "Driver") if re.search(r"^Driver:", text_ or "", re.M) else (text_ or "")
    return re.findall(r"(?:^|,)\s*probe ([^\s,]+)(?=\s*(?:,|$))", d)


# ---------------------------------------------------------------- the code

def functions(src):
    """{qual: info} for each def, with qual as checked.py writes it (classes and defs joined by dots)."""
    try:
        tree = ast.parse(src)
    except SyntaxError:
        return {}
    out = {}

    def walk(body, quals, group):
        for n in body:
            if isinstance(n, ast.ClassDef):
                walk(n.body, quals + [n.name], None)
            elif isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)):
                q = ".".join(quals + [n.name])
                g = group or q
                ds = n.body[0] if n.body and isinstance(n.body[0], ast.Expr) and isinstance(
                    getattr(n.body[0], "value", None), ast.Constant) and isinstance(n.body[0].value.value, str) else None
                out[q] = {"node": n, "qual": q, "group": g, "name": n.name, "lo": n.lineno, "hi": n.end_lineno,
                          "doc": ast.get_docstring(n) or "", "docline": ds.lineno if ds else None}
                walk(n.body, quals + [n.name], g)
            else:
                for ch in ast.iter_child_nodes(n):
                    if isinstance(ch, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                        walk([ch], quals, group)
    walk(tree.body, [], None)
    return out


def kind_of(fn):
    """data, html or plot: what a test of the function can hold it to."""
    name = fn["name"].lower()
    if re.search(os.environ.get("WRITER_HTML") or HTML_WORDS, name):
        return "html"
    if re.search(os.environ.get("WRITER_PLOT") or PLOT_WORDS, name):
        return "plot"
    for n in ast.walk(fn["node"]):
        if isinstance(n, ast.Call):
            try:
                callee = ast.unparse(n.func)
            except Exception:  # noqa: BLE001
                continue
            if PLOT_CALLS.search(callee):
                return "plot"
    for n in ast.walk(fn["node"]):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and TAG.search(n.value):
            return "html"
    return "data"


def exits(body):
    return bool(body) and isinstance(body[-1], (ast.Return, ast.Raise, ast.Continue, ast.Break))


def path_to(src, fn_node, line, col):
    """The guards from the function's top to the node at line:col, as phrases, or None when it isn't there."""
    def seg(n):
        return flat(ast.get_source_segment(src, n) or ast.unparse(n), 90)

    def hit(n):
        return getattr(n, "lineno", None) == line and getattr(n, "col_offset", None) == col - 1

    def expr(e, path):
        if e is None:
            return None
        if hit(e):
            return path
        if isinstance(e, ast.Lambda):
            return None
        if isinstance(e, ast.IfExp):
            return (expr(e.test, path) or expr(e.body, path + [f"`{seg(e.test)}` is true (line {e.lineno})"]) or
                    expr(e.orelse, path + [f"`{seg(e.test)}` is false (line {e.lineno})"]))
        if isinstance(e, ast.BoolOp):
            pre = []
            want = "true" if isinstance(e.op, ast.And) else "false"
            for v in e.values:
                r = expr(v, path + pre)
                if r is not None:
                    return r
                pre.append(f"`{seg(v)}` is {want} (line {v.lineno})")
            return None
        for ch in ast.iter_child_nodes(e):
            if isinstance(ch, ast.expr):
                r = expr(ch, path)
                if r is not None:
                    return r
        return None

    def stmts(body, path):
        pre = []
        for s in body:
            r = stmt(s, path + pre)
            if r is not None:
                return r
            if isinstance(s, ast.If) and exits(s.body) and not s.orelse:
                what = type(s.body[-1]).__name__.lower()
                pre.append(f"`{seg(s.test)}` is false (line {s.lineno}, else it {what}s)")
        return None

    def stmt(s, path):
        if hit(s):
            return path
        if isinstance(s, ast.If):
            t = seg(s.test)
            return (expr(s.test, path) or stmts(s.body, path + [f"`{t}` is true (line {s.lineno})"]) or
                    stmts(s.orelse, path + [f"`{t}` is false (line {s.lineno})"]))
        if isinstance(s, ast.While):
            return expr(s.test, path) or stmts(s.body, path + [f"`{seg(s.test)}` is true (line {s.lineno})"])
        if isinstance(s, (ast.For, ast.AsyncFor)):
            loop = f"`for {seg(s.target)} in {seg(s.iter)}` has an item (line {s.lineno})"
            return expr(s.iter, path) or stmts(s.body, path + [loop]) or stmts(s.orelse, path)
        if isinstance(s, (ast.With, ast.AsyncWith)):
            for it in s.items:
                r = expr(it.context_expr, path)
                if r is not None:
                    return r
            return stmts(s.body, path)
        if isinstance(s, ast.Try) or type(s).__name__ == "TryStar":
            r = stmts(s.body, path)
            if r is not None:
                return r
            for h in s.handlers:
                kind = seg(h.type) if h.type is not None else "an exception"
                r = stmts(h.body, path + [f"the try at line {s.lineno} raises {kind}"])
                if r is not None:
                    return r
            return stmts(s.orelse, path + [f"the try at line {s.lineno} raises nothing"]) or stmts(s.finalbody, path)
        if type(s).__name__ == "Match":
            r = expr(s.subject, path)
            if r is not None:
                return r
            for c in s.cases:
                r = stmts(c.body, path + [f"`{seg(s.subject)}` matches `{ast.unparse(c.pattern)}` (line {c.pattern.lineno})"])
                if r is not None:
                    return r
            return None
        if isinstance(s, (ast.FunctionDef, ast.AsyncFunctionDef)):
            return stmts(s.body, path + [f"the nested `{s.name}` (line {s.lineno}) runs"])
        if isinstance(s, ast.ClassDef):
            return None
        for ch in ast.iter_child_nodes(s):
            if isinstance(ch, ast.expr):
                r = expr(ch, path)
                if r is not None:
                    return r
        return None

    if line == fn_node.lineno and col == fn_node.col_offset + 1:
        return []
    return stmts(fn_node.body, [])


# ---------------------------------------------------------------- the docs

def doc_files(root):
    sut = os.path.join(root, "sut")
    out = []
    for p in sorted(glob.glob(os.path.join(sut, "README*")) + glob.glob(os.path.join(sut, "docs", "**", "*"), recursive=True)):
        if os.path.isfile(p) and (p.endswith(DOC_EXT) or os.path.basename(p).startswith("README")) \
                and "changelog" not in p.lower():
            out.append(p)
    return out


def doc_passages(root, name, files, limit=2):
    """[(path:line, text)] of prose paragraphs in the SUT's docs that name the function as code."""
    pat = re.compile(r"(`[\w.]*\b%s\b[^`]*`|\.%s\(|\b%s\()" % ((re.escape(name),) * 3))
    out = []
    for p in files:
        lines = text(p).split("\n")
        fence = False
        for i, l in enumerate(lines):
            if l.strip().startswith(("```", "~~~")):
                fence = not fence
                continue
            if fence or not pat.search(l):
                continue
            # A prose line: some words outside code, not a table row or a bare listing.
            words = re.sub(r"`[^`]*`", " ", l)
            if len(re.findall(r"[A-Za-z]{2,}", words)) < 6 or l.lstrip().startswith(("|", ">>>", "$")):
                continue
            a = i
            while a > 0 and i - a < 3 and lines[a - 1].strip() and not lines[a - 1].lstrip().startswith(("#", "```")):
                a -= 1
            b = i
            while b + 1 < len(lines) and b - i < 4 and lines[b + 1].strip() and not lines[b + 1].lstrip().startswith(("#", "```")):
                b += 1
            out.append((f"{os.path.relpath(p, root)}:{i + 1}", flat(" ".join(lines[a:b + 1]), 400)))
            if len(out) >= limit:
                return out
    return out


def docstring_text(doc):
    """The docstring's first paragraph and its Args, Returns, Example and Note paragraphs, at most 16 lines."""
    paras = [p for p in re.split(r"\n\s*\n", doc.strip()) if p.strip()]
    if not paras:
        return ""
    keep = [paras[0]]
    for p in paras[1:]:
        if re.match(r"^\s*(Args|Arguments|Parameters|Returns?|Raises|Examples?|Formula|Note)\b|^\s*:(param|return)", p) \
                or re.search(r"https?://|=", p):
            keep.append(p)
    lines = [l.strip() for l in "\n".join(keep).split("\n") if l.strip()]
    return "\n".join(lines[:16]) + ("\n..." if len(lines) > 16 else "")


def claim_text(doc):
    """A docstring's first paragraph and its Returns paragraph, for an entry's Claim."""
    paras = [p for p in re.split(r"\n\s*\n", doc.strip()) if p.strip()]
    keep = paras[:1] + [p for p in paras[1:] if re.match(r"^\s*(Returns?\b|:returns?:)", p)][:1]
    return flat(" ".join(keep), 300)


def cited(src_lines, fn):
    """URLs in comments inside the function, a cited formula."""
    out = []
    for i in range(fn["lo"] - 1, min(fn["hi"], len(src_lines))):
        m = re.search(r"#.*?(https?://\S+)", src_lines[i])
        if m and m.group(1) not in out:
            out.append(m.group(1))
    return out[:3]


def entry_for(ents, rel, fn):
    """The best spec entry covering the function: one whose Source falls in it, or whose Claim names it as code."""
    surv = mod("survivors")
    best = None
    name = fn["name"]
    for e in ents:
        if e["kind"] not in ("dict", "doc", "inv"):
            continue
        src = e.get("Source", "")
        s = surv.loc(src.replace("docstring ", "", 1))
        score = None
        if s and s[0] == rel and s[1] <= fn["hi"] and s[2] >= fn["lo"]:
            score = 0
        elif re.search(r"`[\w.]*\b%s\b|\b%s\(" % (re.escape(name), re.escape(name)), e.get("Claim", "")):
            score = 1
        if score is not None:
            k = (score, surv.RANK[e["kind"]])
            if best is None or k < best[0]:
                best = (k, e)
    return best[1] if best else None


# ---------------------------------------------------------------- targets

def results(fr):
    try:
        with open(os.path.join(fr, "checked", "results.json"), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


DELIBERATE = ("assert", "doctest", "xpass-strict", "xpass", "raises")


def deliberate(how):
    return (how or "").split(":")[0] in DELIBERATE


def closed_targets(root, beads):
    """{"probe <id>" or "survivor <id>": (closer, test)} for each target a deliberate check closed."""
    fr = os.path.join(root, ".framer")
    out = {}
    for r in results(fr) or []:
        if r.get("after") == "checked" and deliberate(r.get("how")):
            out[f"probe {r['id']}"] = ("checked.py", r.get("by_after") or r.get("by_before") or "")
    for k, v in caught_by_merged(fr, beads).items():
        out.setdefault(f"probe {k}", v)
    status = {b["id"]: b.get("status") for b in beads}
    for line in text(os.path.join(fr, "gain", "probe-kills.tsv")).split("\n"):
        w = line.split("\t")
        if len(w) >= 6 and w[5] == "caught" and status.get(w[2]) == "closed":
            out.setdefault(f"probe {w[0]}", (w[2], w[3]))
    for mid, v in mod("survivors").kills(fr, beads).items():
        out.setdefault(f"survivor {mid}", v)
    return out


def caught_by_merged(fr, beads):
    status = {b["id"]: b.get("status") for b in beads}
    out = {}
    for path in sorted(glob.glob(os.path.join(fr, "logs", "kill", "*.probes"))):
        bead = os.path.basename(path)[:-len(".probes")]
        if status.get(bead) != "closed":
            continue
        for line in text(path).split("\n"):
            w = line.split("\t")
            if len(w) >= 3 and w[0] == "caught":
                out.setdefault(w[1], (bead, w[2]))
    return out


def live(b):
    return b.get("status") not in ("closed", "deferred")


ZEROS = (0, 0.0, "", False, None)


def unkillable(fn, p, src):
    """Why a probe can't change any outcome, or None."""
    node = fn["node"]
    if p["kind"] == "fn" and p["side"] == "zero":
        rets = [n for n in mod("checked").own_scope(node) if isinstance(n, ast.Return) and n.value is not None]
        if rets and all(isinstance(r.value, ast.Constant) and r.value.value in ZEROS and r.value.value is not True
                        for r in rets):
            return "unkillable: the function already returns a zero there"
        return None
    if p["kind"] != "arm":
        return None
    for n in ast.walk(node):
        if getattr(n, "lineno", None) == p["line"] and getattr(n, "col_offset", None) == p["col"] - 1:
            if isinstance(n, ast.If) and n.orelse and ast.dump(ast.Module(n.body, [])) == ast.dump(ast.Module(n.orelse, [])):
                return "unkillable: both ways run the same code"
            if isinstance(n, ast.IfExp) and ast.dump(n.body) == ast.dump(n.orelse):
                return "unkillable: both ways give the same value"
    return None


def noted_unkillable(beads):
    out = {}
    for b in beads:
        for m in re.finditer(r"unkillable: (\S+?): (.+)", b.get("notes") or ""):
            out[m.group(1)] = f"unkillable: {m.group(2).strip()} ({b['id']})"
    return out


def targets(root, beads):
    """(groups, left): groups keyed (file, group qual) with their probes, and why other probes were left."""
    fr = os.path.join(root, ".framer")
    rows = results(fr)
    if rows is None:
        return None, []
    held = {p: b["id"] for b in beads if live(b) for p in driver_probes(b.get("description", ""))}
    noted = noted_unkillable(beads)
    closed = closed_targets(root, beads)
    caught = caught_by_merged(fr, beads)
    srcs, fns, render = {}, {}, {}
    groups, left = collections.OrderedDict(), []
    for r in rows:
        state = r.get("after")
        # Checked only by a crash or timeout stays open: an upgrade target.
        if state == "checked" and not deliberate(r.get("how")):
            r = dict(r, after="unchecked", upgrade=True)
            state = "unchecked"
        if state not in ("unchecked", "not reached"):
            continue
        rel = r["file"]
        if rel not in srcs:
            srcs[rel] = text(os.path.join(root, rel))
            fns[rel] = functions(srcs[rel])
        fn = fns[rel].get(r["qual"])
        if fn is None:
            left.append((r["id"], "its function isn't in the source any more"))
            continue
        top = fns[rel].get(fn["group"], fn)
        key = (rel, top["qual"])
        if key not in render:
            render[key] = kind_of(top)
        if r["id"] in held:
            left.append((r["id"], f"{held[r['id']]} holds it"))
            continue
        if r["id"] in caught:
            left.append((r["id"], f"{caught[r['id']][0]} caught it at the gate and merged"))
            continue
        if f"probe {r['id']}" in closed:
            left.append((r["id"], f"closed by {closed['probe ' + r['id']][0]}"))
            continue
        why = noted.get(r["id"]) or unkillable(fn, r, srcs[rel])
        if why:
            left.append((r["id"], why))
            continue
        if render[key] == "plot" and not (r["kind"] == "fn" and r["side"] == "none"):
            left.append((r["id"], "plot code: only its returns-a-figure probe is a target"))
            continue
        g = groups.setdefault(key, {"file": rel, "qual": top["qual"], "fn": top, "kind": render[key], "probes": []})
        r = dict(r)
        r["inner"] = fn
        g["probes"].append(r)
    return groups, left


def probe_rank(p):
    """Unchecked first, then checked only by a crash (an upgrade), then unreached."""
    state = 1 if p.get("upgrade") else (0 if p["after"] == "unchecked" else 2)
    kind = {"fn": 0, "arm": 1, "cond": 2}[p["kind"]]
    return (state, kind, FN_RANK.get(p["side"], 0), p["line"], p["col"], 0 if p["side"] == "T" else 1)


def group_rank(g):
    un = [p for p in g["probes"] if p["after"] == "unchecked" and not p.get("upgrade")]
    up = [p for p in g["probes"] if p.get("upgrade")]
    tier = 0 if any(p["kind"] == "fn" for p in un) else (1 if un else (2 if up else 3))
    reach = max([p.get("reach_sut", 0) + p.get("reach_harness", 0) for p in un or up] or [0])
    return (("data", "html", "plot").index(g["kind"]), tier, -reach, g["file"], g["fn"]["lo"])


PROPS = {
    "html": ("`{name}`'s output parses under a strict HTML5 parser, holds no traceback and no nan, None or inf "
             "text where a number belongs, escapes <, > and & in titles and names, and any metrics table in it "
             "equals what the data function it shows returns."),
    "plot": ("`{name}` returns a figure without raising for tricky returns: empty, one value, constant, "
             "holding NaN, all negative."),
}
ORACLE = {
    "data": ("The expected value comes from the doc passage below or an independent calculation in the test "
             "(a hand-worked example, or the doc's formula computed separately), never from running the SUT. "
             "When the doc names the metric with no value, cite its standard definition, as Oracle: <entry>, "
             "definition <name>, independent calc, with a Reference: line, and compute it in the test by the "
             "textbook formula or a reference library the SUT doesn't call for it. "
             "A probe no doc or definition can settle stops the bead with needs-frank."),
    "html": ("This is html code, so the oracle is properties, never exact strings: the output parses under a "
             "strict HTML5 parser (html5lib with strict=True), holds no traceback and no nan, None or inf text "
             "where a number belongs, escapes tricky characters in titles and names (<, >, &, quotes), and its "
             "metrics table equals reports.metrics() or the data function it shows. Use Hypothesis or a few "
             "tricky inputs."),
    "plot": ("This is plot code, so the oracle is at most that it returns a figure without raising on tricky "
             "inputs (empty, one value, constant, NaN, all negative). Never compare pixels or exact strings."),
}


def cmd_met(root, beads_path, target):
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    fr = os.path.join(root, ".framer")
    rows = results(fr)
    if not rows:
        print("writer: no .framer/checked/results.json, so no checked share")
        return 2
    # Checked means closed: by an assert, here or at a later gate or re-probe.
    closed = closed_targets(root, beads)
    reached = [r for r in rows if r.get("after") in ("checked", "unchecked")]
    ok = sum(1 for r in reached if f"probe {r['id']}" in closed)
    late = sum(1 for r in rows if r.get("after") == "not reached" and f"probe {r['id']}" in closed)
    ok += late
    n = len(reached) + late
    if not n:
        print("writer: checked decisions reached no probe, so no checked share")
        return 2
    pct = 100.0 * ok / n
    print(f"writer: {ok} of {n} reached probes checked ({pct:.1f}%), target {float(target):.0f}%")
    return 0 if pct >= float(target) else 1


def cmd_targets(root, beads_path):
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    groups, left = targets(root, beads)
    if groups is None:
        print("writer: no .framer/checked/results.json, so no targets. Run checked.py run first.")
        return 2
    print("# probe\tgroup\tstate\tnote")
    for g in sorted(groups.values(), key=group_rank):
        for p in sorted(g["probes"], key=probe_rank):
            print(f"{p['id']}\t{g['file']}:{g['qual']}\t{p['after']}\t{g['kind']}")
    for pid, why in left:
        print(f"{pid}\t-\tleft\t{why}")
    return 0


# ---------------------------------------------------------------- drafting

def what(p, fn_name):
    """One probe as the worker reads it: what it does, and what a test must check."""
    line, text_ = p["line"], p.get("text", "")
    reached = p["after"] == "unchecked"
    n = p.get("reach_sut", 0) + p.get("reach_harness", 0)
    if p.get("upgrade"):
        lead = f"`{fn_name}`" if p["kind"] == "fn" else f"Line {line} `{text_}`"
        return (f"{lead}: a test catches this probe ({p['kind']} {p['side']}) only by a crash or timeout "
                f"({p.get('how') or 'crash'}), so no assert checks it yet. Check the value with an assert.")
    if p["kind"] == "fn":
        how = {"zero": "returns a zero of the value's own type (0.0, 0, an empty string, a series of zeros)",
               "none": "skips the body and returns None",
               "const": "skips the body and returns a fixed constant"}.get(p["side"], "returns something else")
        if reached:
            return f"With this probe on, `{fn_name}` {how}, and all {n} tests that run it still pass. Check the value it returns."
        return f"No test calls `{fn_name}`. With this probe on it {how}. Call it and check the value it returns."
    way = "true" if p["side"] == "T" else "false"
    other = "false" if p["side"] == "T" else "true"
    if p["kind"] == "arm" and p.get("node") == "while":
        if reached:
            return f"Line {line} `while {text_}`: skipping the loop fails none of the {n} tests that enter it. Check what the loop changes."
        return f"Line {line} `while {text_}`: no test enters the loop. Enter it and check what it changes."
    if p["kind"] == "arm":
        node = {"elif": "elif", "ifexp": "the ternary on", "if": "if"}.get(p.get("node"), "if")
        lead = f"Line {line} `{node} {text_}`" if node != "the ternary on" else f"Line {line}, the ternary on `{text_}`"
    else:
        lead = f"Line {line} `{text_}`, an operand of `{p.get('node')}`"
    if reached:
        return (f"{lead}: forcing it {other} where the tests take it {way} fails none of the {n} tests that take it. "
                f"Take the {way} way and check an outcome that differs between the two ways.")
    return f"{lead}: no test takes it {way}. Take the {way} way and check what it gives."


def cmd_pick(root, beads_path, n, t, outdir, dry=False):
    fr = os.path.join(root, ".framer")
    surv = mod("survivors")
    prov = mod("provenance")
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    groups, left = targets(root, beads)
    os.makedirs(outdir, exist_ok=True)
    if groups is None:
        say("no .framer/checked/results.json, so nothing to draft. Run checked.py run first.")
        groups = {}
    cap = max(1, int(os.environ.get("WRITER_GROUP") or 6))
    scap = max(0, int(os.environ.get("WRITER_SURVIVORS") or 2))
    exp = text(os.path.join(fr, "expectations.md"))
    ents = surv.entries(exp)
    known = {e["id"] for e in ents} | set(re.findall(r"^### (\S+) ", exp, re.M))
    ids = {b["id"] for b in beads}
    taken = surv.owned(beads)
    files = surv.main_files(root)
    layer0 = surv.default_layer(beads)
    docs = doc_files(root)
    # A function with an open writer bead waits for it.
    busy = set()
    for b in beads:
        if live(b) and "writer" in (b.get("labels") or []):
            for p in driver_probes(b.get("description", "")):
                busy.add(p.split(":", 1)[0] + ":" + p.split(":")[1].split(".")[0])
    # Survivors no bead names and no kill took, by file.
    named = set(surv.bead_of(beads))
    killed = surv.kills(fr, beads)
    svs = [r for r in surv.survivors(fr) if not surv.accepted_reason(r) and r[0] not in named and r[0] not in killed
           and len(r) > 2 and r[2].isdigit()]
    nodes, edges, extra, log, skipped = [], [], "", [], []
    srcs = {}
    for g in sorted(groups.values(), key=group_rank):
        if len(nodes) >= n:
            break
        rel, fn = g["file"], g["fn"]
        gkey = f"{rel}:{g['qual'].split('.')[0]}"
        if gkey in busy:
            skipped.append((f"{rel}:{g['qual']}", "an open writer bead holds this function"))
            continue
        if rel not in srcs:
            srcs[rel] = text(os.path.join(root, rel))
        src = srcs[rel]
        probes = sorted(g["probes"], key=probe_rank)[:cap]
        e = entry_for(ents, rel, fn)
        passages = []
        if fn["doc"] and len(fn["doc"].split()) >= 4:
            passages.append((f"docstring {rel}:{fn['docline']}", docstring_text(fn["doc"])))
        if e is not None:
            passages.append((f"{e['id']} ({e.get('Source', '')})", flat(e.get("Claim", ""), 400)))
        passages += doc_passages(root, fn["name"], docs)
        urls = cited(src.split("\n"), fn)
        if not passages and g["kind"] == "data":
            skipped.append((f"{rel}:{g['qual']}", "no doc passage: no docstring, entry or doc prose names it, "
                            "so a test would take its expected value from the code"))
            continue
        new = ""
        if g["kind"] != "data":
            num = surv.next_number(exp, "inv", extra)
            e = {"id": f"inv-{num}", "kind": "inv", "Layer": layer0}
            new = (f"### inv-{num} (rank 3) [frank]\n"
                   f"Claim: {PROPS[g['kind']].format(name=fn['name'])}\n"
                   f"Source: {rel}:{fn['lo']}-{fn['hi']}\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: medium, Frank's rule for {g['kind']} code [frank 2026-12-08]. writer.py wrote it for "
                   f"`{fn['name']}` [claude]\n")
        elif e is None:
            num = surv.next_number(exp, "doc", extra)
            src_ref, quote = passages[0]
            claim = (claim_text(fn["doc"]) if src_ref.startswith("docstring ") else flat(quote, 300)).replace('"', "'")
            e = {"id": f"doc-{num}", "kind": "doc", "Layer": layer0}
            new = (f"### doc-{num} (rank 2) [claude]\n"
                   f"Claim: `{fn['name']}` in {rel}: \"{claim}\"\n"
                   f"Source: {src_ref}\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand "
                   f"or from a formula it names, never from the code [claude]\n")
        layer = e.get("Layer") if e.get("Layer") in ("e2e", "api", "component", "unit") else layer0
        mates = [r for r in svs if r[1] == rel and fn["lo"] <= int(r[2]) <= fn["hi"]][:scap]
        driver = ", ".join([f"probe {p['id']}" for p in probes] + [f"survivor {r[0]}" for r in mates])
        fields = {"Driver": driver, "Proves": f"what `{fn['name']}` decides", "Oracle": e["id"], "Kind": "spec"}
        # provenance.py's own rules, with probe items allowed.
        bad = [p for _, p in prov.problems({"fields": fields, "test": "x", "asserts": 1, "xfail": []},
                                            known | {e["id"]}, None, None)]
        if bad:
            skipped.append((f"{rel}:{g['qual']}", "provenance: " + "; ".join(bad)))
            continue
        base = os.path.splitext(os.path.basename(rel))[0]
        s = re.sub(r"[^a-z0-9]+", "-", f"{base}-{fn['name']}".lower()).strip("-")[:40].strip("-")
        bid, k = f"framer-{layer}-chk-{s}", 2
        while bid in ids:
            bid, k = f"framer-{layer}-chk-{s}-{k}", k + 1

        def fpath(x):
            return re.sub(r"survivor[_-]", "checked_", surv.test_path(root, layer, x, files))
        path, k = fpath(s), 2
        while surv.clash(path, taken):
            path, k = fpath(f"{s}-{k}"), k + 1
        extra += new + ("\n" if new else "")
        known.add(e["id"])
        ids.add(bid)
        taken.append(path)
        for r in mates:
            named.add(r[0])
        busy.add(gkey)
        up = [p for p in probes if p.get("upgrade")]
        un = [p for p in probes if p["after"] == "unchecked" and not p.get("upgrade")]
        nr = [p for p in probes if p["after"] != "unchecked"]
        reach = max([p.get("reach_sut", 0) + p.get("reach_harness", 0) for p in un or up] or [0])
        bits = ([f"{len(un)} decision{'s' if len(un) != 1 else ''} up to {reach} tests run and none check"] if un else []) + \
            ([f"{len(up)} only a crash checks"] if up else []) + ([f"{len(nr)} no test reaches"] if nr else [])
        head = f"checked.py found these in `{fn['name']}` ({rel}:{fn['lo']}): " + ", ".join(bits) + ". "
        head += (f"Write tests that hold `{fn['name']}` to its doc, so each probe below fails one of them by an assert"
                 + (f", and kill {len(mates)} surviving mutant{'s' if len(mates) > 1 else ''} on its lines" if mates else "")
                 + f". The run made this bead from checked decisions at T+{t}.")
        rule = ("Kept only if: each new test fails with its probe on, by an assert or an expected exception "
                "(pytest.raises), never a crash, and passes on main or strict-xfails with the Oracle entry, "
                "\"real bug\" and the SUT line. " + ORACLE[g["kind"]])
        plines = ["Probes:"]
        fsrc_lines = src
        for p in probes:
            inner = p["inner"]
            guards = path_to(fsrc_lines, inner["node"], p["line"], p["col"])
            if inner["qual"] != fn["qual"]:
                guards = [f"`{fn['name']}` calls the nested `{inner['name']}` (line {inner['lo']})"] + (guards or [])
            gtext = "; ".join(guards) if guards else f"any call of `{fn['name']}`"
            tests = p.get("tests") or []
            nt = p.get("reach_sut", 0) + p.get("reach_harness", 0) or len(tests)
            # A test named for the function shows the worker its setup best.
            near = sorted(tests, key=lambda x: (inner["name"] not in x.rsplit("::", 1)[-1], not x.startswith("harness/")))
            seen = (f" Reached by {nt} test{'s' if nt != 1 else ''}, as {near[0]}." if tests else "")
            plines.append(f"- probe {p['id']}: {what(p, inner['name'])} Path: {gtext}.{seen}")
        for r in mates:
            plines.append(f"- survivor {r[0]}: changes `{r[3]}` at {rel}:{r[2]}, and no test fails.")
        dlines = []
        for ref, body in passages:
            dlines.append(f"Doc: {ref}")
            dlines += ["> " + l for l in body.split("\n")]
        for u in urls:
            dlines.append(f"Doc: cited in the code, {u}")
        proof = (f"Proof: framer.sh kill-check {bid} turns each probe on in a copy of sut/ (writer.py check) and "
                 f"runs the new tests. Each probe must fail one of them by an assert, and each must pass or "
                 f"strict-xfail on main" + (", and the kill check runs the survivors too." if mates else "."))
        desc = "\n".join([head, "", rule, ""] + plines + [""] + dlines + ["",
                          f"Driver: {driver}", f"Oracle: {e['id']}", "Kind: spec", f"Files: {path}", proof])
        accept = (f"Each of the {len(probes)} probes fails a new test by an assert with it on, and every new test "
                  f"passes or strict-xfails on main. writer.py check says so at the gate.")
        title = (f"Checked decisions{'' if g['kind'] == 'data' else ' (' + g['kind'] + ')'}: {os.path.basename(rel)} "
                 f"{fn['name']}, {len(probes)} probe{'s' if len(probes) != 1 else ''}")
        rank = len(nodes) + 1
        nodes.append({"key": f"w{rank}", "id": bid, "title": title[:100], "priority": 2,
                      "labels": ["test", "writer"] + [f"layer:{layer}"], "description": desc, "acceptance_criteria": accept})
        edges += [{"from_key": f"w{rank}", "to_id": "framer-run", "type": "parent-child"},
                  {"from_key": f"w{rank}", "to_id": "framer-cap-entry", "type": "blocks"}]
        log.append(f"writer: {bid} from {len(un)} unchecked, {len(up)} crash-only and {len(nr)} unreached probes in {rel}:{g['qual']}"
                   + (f", with {len(mates)} survivors" if mates else ""))
    with open(os.path.join(outdir, "graph.json"), "w", encoding="utf-8") as f:
        json.dump({"nodes": nodes, "edges": edges}, f, indent=1, ensure_ascii=False)
    with open(os.path.join(outdir, "entries.md"), "w", encoding="utf-8") as f:
        f.write(("\n" + extra) if extra else "")
    with open(os.path.join(outdir, "log.txt"), "w", encoding="utf-8") as f:
        f.write("".join(l + "\n" for l in log))
    with open(os.path.join(outdir, "skipped.tsv"), "w", encoding="utf-8") as f:
        f.write("# group\twhy\n")
        f.write("".join(f"{a}\t{b}\n" for a, b in skipped))
        f.write("".join(f"{a}\t{b}\n" for a, b in left))
    # The targets no test can be built on: no oracle (a question for Frank or
    # a doc gap) or unkillable. Never a bead.
    gaps = [(a, "no oracle", b) for a, b in skipped if b.startswith("no doc passage")]
    gaps += [(a, "unkillable", b) for a, b in left if b.startswith("unkillable:")]
    if not dry:
        with open(os.path.join(fr, "writer-gaps.tsv"), "w", encoding="utf-8") as f:
            f.write("# target\tkind\twhy\n")
            f.write("".join(f"{a}\t{k}\t{b}\n" for a, k, b in gaps))
    print(len(nodes))
    return 0


def yield_low(fr, beads):
    """Why drafting stops on yield, or "": the last merged checked-decision beads caught few probes each."""
    n = int(os.environ.get("WRITER_YIELD_BEADS") or 3)
    merged = sorted((b for b in beads if b.get("status") == "closed" and "writer" in (b.get("labels") or [])),
                    key=lambda b: b.get("closed_at") or b.get("updated_at") or "")[-n:]
    if len(merged) < n:
        return ""
    k = 0
    for b in merged:
        k += len({l.split("\t")[1] for l in text(os.path.join(fr, "logs", "kill", b["id"] + ".probes")).split("\n")
                  if l.startswith("caught\t")})
    if k / n >= float(os.environ.get("WRITER_MIN_CATCHES") or 1):
        return ""
    return f"the last {n} merged checked-decision beads caught {k} probes, {k / n:.1f} each"


def cmd_next(root, beads_path):
    import tempfile
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    why = yield_low(os.path.join(root, ".framer"), beads)
    if why:
        print(f"writer: drafting stops on yield: {why}")
        return 1
    d = tempfile.mkdtemp(prefix="writer-next-")
    import contextlib
    import io
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(io.StringIO()):
        cmd_pick(root, beads_path, 1, "0", d, dry=True)
    shutil.rmtree(d, ignore_errors=True)
    n = int((buf.getvalue().strip() or "0").split()[-1])
    if not n:
        print("writer: no open target with an oracle is left that an open bead doesn't hold")
        return 1
    print("writer: open targets left to draft")
    return 0


# ---------------------------------------------------------------- the gate check

def git(root, *args):
    return subprocess.run(["git", "-C", root] + list(args), capture_output=True, text=True, check=False)


def new_tests(root, br, base="main"):
    """[(path, test)] for Python tests in files br changed that base lacks, and paths it can't read."""
    prov = mod("provenance")
    out, other = [], []
    for path in git(root, "diff", "--name-only", "--diff-filter=AMR", f"{base}...{br}").stdout.split():
        if not prov.TEST_FILE.search(path):
            continue
        if not path.endswith(".py"):
            other.append(path)
            continue
        now = prov.tests_in(path, git(root, "show", f"{br}:{path}").stdout) or []
        old = git(root, "show", f"{base}:{path}")
        before = {x["test"] for x in (prov.tests_in(path, old.stdout) or [])} if old.returncode == 0 else set()
        out += [(path, x["test"]) for x in now if x["test"] not in before]
    return out, other


def cmd_check(root, bid, driver=None, beads_path=None):
    # Absolute, since the tests run from the bead's tree and find the venv
    # under root. "writer.py check . ID" failed on ./.venv/bin/python.
    root = os.path.abspath(root)
    fr = os.path.join(root, ".framer")
    chk = mod("checked")
    if driver is None:
        r = subprocess.run(["bd", "show", bid, "--json"], capture_output=True, text=True, stdin=subprocess.DEVNULL, check=False)
        try:
            driver = field(json.loads(r.stdout)[0].get("description", ""), "Driver")
        except (ValueError, IndexError, KeyError):
            print(f"writer: couldn't read {bid} with bd")
            return 2
    probes = driver_probes(driver)
    if not probes:
        print(f"writer: {bid} names no probe, nothing to check")
        return 0
    has_mutants = bool(re.search(r"(?:^|,)\s*survivor \S", driver))
    br = f"bead/{bid}"
    if git(root, "rev-parse", "-q", "--verify", br).returncode:
        print(f"writer: no branch {br}")
        return 2
    L = os.path.join(fr, "logs", "probe", bid)
    os.makedirs(L, exist_ok=True)
    tree, added = os.path.join(fr, "wt", bid), False
    if not os.path.isdir(tree):
        tree, added = os.path.join(fr, "wt", f"probe-{bid}"), True
        git(root, "worktree", "remove", "--force", tree)
        if git(root, "worktree", "add", "-q", "--detach", tree, br).returncode:
            print(f"writer: couldn't add a worktree of {br}")
            return 2
    closed = {}
    if beads_path:
        with open(beads_path, encoding="utf-8") as f:
            closed = closed_targets(root, [b for b in json.load(f) if b.get("id") != bid])
    shut = [p for p in probes if f"probe {p}" in closed]
    for p in shut:
        c = closed[f"probe {p}"]
        print(f"closed probe {p} already, by {c[0]}{' (' + c[1] + ')' if c[1] else ''}, so no new test needs to catch it")
    probes = [p for p in probes if p not in shut]
    if not probes and not has_mutants:
        print(f"not kept: every probe bead/{bid} names is closed, so its new tests close no open target and are redundant")
        write_probes(fr, bid, [("closed", p, "-", closed[f"probe {p}"][0]) for p in shut])
        if added:
            git(root, "worktree", "remove", "--force", tree)
        return 1
    try:
        return check_in(root, fr, bid, tree, L, probes, has_mutants, chk)
    finally:
        if added:
            git(root, "worktree", "remove", "--force", tree)


def check_in(root, fr, bid, tree, L, probes, has_mutants, chk, tests=None, quiet=False):
    other = []
    if tests is None:
        tests, other = new_tests(root, f"bead/{bid}")
    for p in other:
        print(f"writer: {p} isn't a Python test, so the probe check can't run it")
    if not tests:
        if other:
            return 2
        for p in probes:
            print(f"survived probe {p}: bead/{bid} adds no new test")
        write_probes(fr, bid, [("survived", p, "-", "no new test") for p in probes])
        return 1
    # checked.py's incremental entry point probes a copy and runs the new tests (testFramer-6ew.3).
    nodes = {f"{f}::{t}": (f, t) for f, t in tests}
    out = os.path.join(L, "probe-check.json")
    if os.path.exists(out):
        os.remove(out)
    secs = os.environ.get("WRITER_RUN_SECONDS") or "300"
    log = os.path.join(L, "probe-check.log")
    with open(log, "w", encoding="utf-8") as lf:
        subprocess.run([sys.executable, os.path.join(HERE, "checked.py"), "run", root, "--probes", ",".join(probes),
                        "--tests", ",".join(nodes), "--sut", os.path.join(tree, "sut"), "--out", out, "--cwd", tree,
                        "--timeout", secs, "--all"], stdout=lf, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                       check=False)
    try:
        with open(out, encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError):
        doc = None
    if doc is None or doc.get("error"):
        why = (doc or {}).get("error") or "checked.py wrote no result"
        print(f"writer: the probe check on bead/{bid} couldn't run: {why}. See {os.path.relpath(log, root)}")
        return 2
    missing = []
    for pid in probes:
        p = doc["probes"].get(pid) or {"state": "missing"}
        if p.get("moved_to"):
            print(f"writer: probe {pid} moved to {p['moved_to']} on bead/{bid}")
        if p.get("state") == "missing":
            missing.append(pid)
    if missing:
        for pid in missing:
            print(f"writer: probe {pid} isn't in its file on bead/{bid} any more, so it can't be checked")
        return 2
    rows, rc = [], 0
    kept = {}
    for node, key in nodes.items():
        t = doc["tests"].get(node) or {"outcome": "missing", "how": ""}
        if t["outcome"] == "missing":
            print(f"writer: {key[0]}::{key[1]} didn't run on main, see {os.path.relpath(log, root)}")
            return 2
        kept[key] = t["outcome"]
        if t["outcome"] == "fail":
            print(f"not kept {key[0]}::{key[1]}: fails on main ({t['how'] or 'fail'}), with no strict xfail marker")
            rc = 1
        elif t["outcome"] == "skip":
            print(f"not kept {key[0]}::{key[1]}: skipped on main, so it checks nothing")
            rc = 1
    catches = collections.defaultdict(list)
    for pid in probes:
        p = doc["probes"][pid]
        mine = [(nodes[n], h) for n, h in p.get("catches") or [] if n in nodes]
        good = [(k, h) for k, h in mine if deliberate(h)]
        if good:
            key, how = good[0]
            print(f"caught probe {pid} by {key[0]}::{key[1]} ({how})")
            for k, h in good:
                rows.append(("caught", pid, f"{k[0]}::{k[1]}", h))
                catches[k].append(pid)
        elif p.get("state") == "incidental":
            key, how = mine[0] if mine else (("-", "-"), p.get("how") or "")
            if how == "timeout":
                print(f"survived probe {pid}: the run timed out, an incidental catch")
            else:
                print(f"survived probe {pid}: {key[0]}::{key[1]} only crashed ({how}), an incidental catch. "
                      f"Assert the value the doc gives")
            rows.append(("incidental", pid, f"{key[0]}::{key[1]}" if mine else "-", how))
            rc = 1
        else:
            print(f"survived probe {pid}: no new test fails with it on")
            rows.append(("survived", pid, "-", ""))
            rc = 1
    for key in tests:
        if kept[key] in ("pass", "xfail") and not catches.get(key):
            if has_mutants:
                print(f"writer: {key[0]}::{key[1]} catches no probe, so it stands on the kill check's mutants")
            else:
                print(f"not kept {key[0]}::{key[1]}: catches none of the bead's probes by an assert")
                rc = 1
    write_probes(fr, bid, rows)
    n_caught = len({r[1] for r in rows if r[0] == "caught"})
    print(f"writer: {n_caught} of {len(probes)} probes caught by {len(tests)} new tests on bead/{bid}. "
          f"Logs {os.path.relpath(L, root)}")
    return rc


def coverage_lines(fr, bid):
    """{file under sut/: executed lines} from the coverage reports of bead bid's tests."""
    out = collections.defaultdict(set)
    pats = [os.path.join(fr, "logs", "dup", bid, "covers", "*.json"),
            os.path.join(fr, "logs", "mutation", "inc", "covers", bid + "*", "covers", "*.json")]
    for pat in pats:
        for rep_ in glob.glob(pat):
            try:
                with open(rep_, encoding="utf-8") as f:
                    files = json.load(f).get("files", {})
            except (OSError, ValueError, AttributeError):
                continue
            for path, v in files.items():
                m = re.search(r"(?:^|/)(sut/.*)$", path)
                if m:
                    out[m.group(1)] |= set(v.get("executed_lines", []))
    return out


def cmd_remeasure(root, bid):
    root = root.rstrip("/")
    fr = os.path.join(root, ".framer")
    sha = git(root, "log", "main", "--merges", "-F", f"--grep=Merge {bid}: ", "--format=%H", "-1").stdout.strip()
    if not sha:
        print(f"writer: no merge of {bid} on main")
        return 2
    tests, _ = new_tests(root, sha, base=f"{sha}^1")
    if not tests:
        print(f"writer: {bid}'s merge adds no Python test, nothing to re-probe")
        return 0
    r = subprocess.run(["bd", "list", "--all", "--limit", "0", "--json"], capture_output=True, text=True,
                       stdin=subprocess.DEVNULL, check=False, cwd=root)
    try:
        beads = json.loads(r.stdout)
    except ValueError:
        beads = []
    closed = closed_targets(root, beads)
    cov = coverage_lines(fr, bid)
    if not cov:
        print(f"writer: no coverage report for {bid}'s tests, so nothing re-probed")
        return 0
    probes = []
    for p in results(fr) or []:
        st = p.get("after")
        open_ = st in ("unchecked", "not reached") or (st == "checked" and not deliberate(p.get("how")))
        if open_ and f"probe {p['id']}" not in closed and p["line"] in cov.get(p["file"], set()):
            probes.append(p["id"])
    if not probes:
        print(f"writer: {bid}'s new tests reach no open probe")
        return 0
    L = os.path.join(fr, "logs", "probe", "merge-" + bid)
    os.makedirs(L, exist_ok=True)
    os.environ.setdefault("WRITER_RUN_SECONDS", str(max(30, int(os.environ.get("WRITER_REMEASURE_SECONDS") or 600) // (len(probes) + 1))))
    # Its own log id, so the merged bead's gate rows in logs/kill/<id>.probes stay.
    check_in(root, fr, "merge-" + bid, root, L, probes, True, mod("checked"), tests=tests)
    t = "-"
    rows = [l.split("\t") for l in text(os.path.join(fr, "logs", "kill", "merge-" + bid + ".probes")).split("\n") if l]
    os.makedirs(os.path.join(fr, "gain"), exist_ok=True)
    kills = os.path.join(fr, "gain", "probe-kills.tsv")
    if not os.path.exists(kills):
        with open(kills, "w", encoding="utf-8") as f:
            f.write("# probe\tfile\tbead\ttest\tminute\tresult\n")
    n = 0
    with open(kills, "a", encoding="utf-8") as f:
        for w in rows:
            if len(w) >= 3 and w[0] == "caught" and w[1] in probes:
                f.write(f"{w[1]}\t{w[1].split(':', 1)[0]}\t{bid}\t{w[2]}\t{t}\tcaught\n")
                n += 1
    print(f"writer: re-probed {len(probes)} open probes {bid}'s new tests reach, {n} caught by an assert")
    return 0


def cmd_vet(root, beads_path, bid, out):
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    b = next((x for x in beads if x.get("id") == bid), None)
    if b is None:
        print("go")
        return 0
    desc = b.get("description", "")
    drv = field(desc, "Driver")
    items = [i.strip() for i in drv.split(",") if i.strip()]
    tgts = [i for i in items if re.match(r"^(probe|survivor) \S+$", i)]
    if not tgts:
        print("go")
        return 0
    closed = closed_targets(root, [x for x in beads if x.get("id") != bid])
    shut = [i for i in tgts if i in closed]
    if not shut:
        print("go")
        return 0
    why = "; ".join(f"{i} by {closed[i][0]}" for i in shut)
    if len(shut) == len(items):
        print(f"supersede: {why}")
        return 0
    keep = [i for i in items if i not in shut]
    lines = []
    for l in desc.split("\n"):
        if l.startswith("Driver:"):
            l = "Driver: " + ", ".join(keep)
        elif any(l.startswith(f"- {i}:") for i in shut):
            continue
        lines.append(l)
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"narrow: {why}")
    return 0


def write_probes(fr, bid, rows):
    d = os.path.join(fr, "logs", "kill")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, bid + ".probes"), "w", encoding="utf-8") as f:
        f.write("".join("\t".join(r) + "\n" for r in rows))


def cmd_status(root, beads_path):
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    groups, left = targets(root, beads)
    if groups is None:
        print("writer: no .framer/checked/results.json")
        return 2
    n = sum(len(g["probes"]) for g in groups.values())
    held = sum(1 for _, why in left if why.endswith("holds it"))
    caught = len(caught_by_merged(os.path.join(root, ".framer"), beads))
    print(f"writer: {n} targets left in {len(groups)} functions, {held} probes held by open beads, "
          f"{caught} caught at the gate by merged beads")
    return 0


def main(argv):
    if len(argv) >= 4 and argv[1] == "targets":
        return cmd_targets(argv[2], argv[3])
    if len(argv) == 7 and argv[1] == "pick":
        return cmd_pick(argv[2], argv[3], int(argv[4]), argv[5], argv[6])
    if len(argv) >= 4 and argv[1] == "check":
        opts = dict(zip(argv[4::2], argv[5::2]))
        return cmd_check(argv[2], argv[3], opts.get("--driver"), opts.get("--beads"))
    if len(argv) == 6 and argv[1] == "vet":
        return cmd_vet(argv[2], argv[3], argv[4], argv[5])
    if len(argv) == 4 and argv[1] == "remeasure":
        return cmd_remeasure(argv[2], argv[3])
    if len(argv) == 4 and argv[1] == "status":
        return cmd_status(argv[2], argv[3])
    if len(argv) == 4 and argv[1] == "next":
        return cmd_next(argv[2], argv[3])
    if len(argv) == 5 and argv[1] == "met":
        return cmd_met(argv[2], argv[3], argv[4])
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
