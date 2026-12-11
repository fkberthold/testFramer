#!/usr/bin/env python3
"""Checked decisions: which decisions the tests run but never check (testFramer-6ew.1).

usage: checked.py probes ROOT [FILE...]
       checked.py run ROOT [--budget S] [--jobs N] [--kinds K,...] [--files F,...] [--sut-only] [--spawn]
       checked.py run ROOT --probes ID,... --tests NODE,... --sut DIR --out FILE [--cwd DIR] [--timeout S] [--all]
       checked.py gain ROOT
       checked.py summary ROOT

Line coverage says a test ran a line. It can't say a test would notice if
that line did something else. quantstats' own suite ran sortino, and
sortino returning a constant 0.0 still passed every test that ran it
(rehearsals/research/ast-branch-tests.md). This measure asks the second
question of each decision in the risk modules, for Python SUTs.

probes parses each FILE (default the RISK line of .framer/recon/stakes.md,
or CHECKED_FILES) with Python's ast and prints one row per probe.

Each probe has an area. A file that renders output, by the mutation
lane's rule (mutants.py render), is measured too, but its probes count by
their function's kind (data, html or plot, see fn_kind). Every other
file is the core math, its own headline. CHECKED_RENDER=keep (or
MUTATION_RENDER=keep) counts every file as core.

The probe kinds:

  fn    a function that returns a value. Side none skips its body and
        returns None. Side zero runs it and returns a zero of the value's
        own type (0.0, 0, False, "", an empty container, an array, series
        or frame of zeros). Side const (CHECKED_CONST, opt in) skips the
        body and returns that literal.
  arm   an if, elif or ternary, side T (its true way) or F (its false
        way), and a while's body (T only, since forcing a loop on never
        ends). The probe forces the test the other way.
  cond  each operand of an and or an or, side T or F, forced the other
        way while the rest stand.

A probe's id is file:function:line:column:kind:side, column from 1. Only
code inside a function body is probed, since module code runs at import.

run copies sut/ to .framer/checked/copy/sut, rewrites each file there so
every probe calls into plugins/framer_probe.py, and records once which way
each decision went in each test. That record is the per-test footprint at
decision level: coverage.py has no conditions, and a ternary's two arms
share a line. Then, for each probe, it runs only the tests that took the
probed way, with the probe on, in a fork of a worker that has the SUT
imported (checked_worker.py). The probe is

  checked      a test that reached it failed, errored or timed out
  unchecked    every test that reached it passed as before
  not reached  no test took that way
  not measured the budget ran out first, or its run broke

A checked probe also records how it was caught (testFramer-6ew.3):

  deliberate   a test's own check failed: an assert (pytest's, numpy's or
               pandas' testing asserts, pytest.fail), or a raises check that
               saw no exception or the wrong one (pytest.raises,
               assertRaises), or a strict xfail that passed
  incidental   only crashes, unexpected exceptions or timeouts caught it

A probe is deliberate when any reaching test caught it deliberately. So a
run doesn't stop at the first failure. It stops at the first deliberate
one, and an incidental catch in the SUT suite still sends the probe on to
the harness tests, which may check it deliberately.

Before is the SUT's own suite. After adds the harness tests (trace.py
tests), run only for probes the suite left unchecked, unreached or caught
only incidentally. A test that failed or was skipped with no probe on is
left out of every set. The `how` columns name each catch: assert,
raises:<type>, doctest (an example's output differed), xpass, timeout,
crash:<type> (in a doctest, an exception it didn't expect), process or
collect error.

Inputs: ROOT/sut, the RISK line, ROOT/.venv/bin/python (else
CHECKED_PYTHON, else python3) with pytest, .framer/test.env and
harness/support/*/env.sh. The SUT suite runs from the copy with pytest's
own discovery, or CHECKED_SUT_TESTS (paths from sut/). With no
CHECKED_SUT_TESTS and a recon/coverage.md RUN line that ran doctests, it
takes that line's doctest flags and sut/ paths. A SUT with no tests
(pytest collects none, exit 5) is a measure, not a failure: every probe
reads not reached before, so 0 checked (testFramer-qkr). When the python
can't import pytest, as with a SUT that ships no tests, pytest goes in
.framer/logs/checked/deps with --target, never in the SUT's venv.
CHECKED_DEPS, when set, is that install command, called with the folder.
Harness tests run
from ROOT, one pytest run a layer. Keys from run.env: CHECKED_SECONDS
(budget, default 300), CHECKED_JOBS (workers, default the cores),
CHECKED_MEM_MB (each run's memory over the worker's, default 1024, which
also caps workers by free memory), CHECKED_RECORD_SECONDS (the record
run's cap, default 600), CHECKED_TIMEOUT_MULT and CHECKED_TIMEOUT_PLUS
(a run's cap from its tests' recorded times, default 3 and 10 s).

Outputs: .framer/checked/probes.tsv, results.tsv (one row a probe) and
checked.json (totals before and after, per module and per function, the
most telling unchecked functions, and what wasn't run). Logs in
.framer/logs/checked/. Exit 0 when every reached probe was measured, 1
when some ran out of budget, 2 when nothing could run or no probe was
measured (a FAILED line, and checked.json says not measured), 3 when the RISK
line names no Python file, so the measure does not apply.

run with --probes is the incremental entry point (testFramer-6ew.3), for
writer.py's kill check and its per-merge re-probe. It copies DIR (a sut/
tree) next to FILE, puts the probes of each named file in the copy, and
runs the named pytest nodes from --cwd (default DIR's parent): once with no
probe on, then once a probe, in forked workers, stopping each run at its
first deliberate catch (with --all, running every node, so each catch is seen). FILE gets JSON: tests (each node's outcome and how
with no probe on) and probes (each probe's state, deliberate, incidental,
unchecked or missing, with how, the catching node and every catch seen).
A probe id that moved keeps its qual, kind and side and says moved_to.
It starts CHECKED_INC_JOBS workers (default 1, since importing the SUT is
most of its time). --timeout caps each run (default WRITER_RUN_SECONDS,
300). Exit 0 when it ran, 2 when it couldn't.

gain prints gain.md's Checked decisions section from checked.json, or a
not measured line. summary prints one line.

The measure reports. It writes no test (that's testFramer-6ew.2).
"""
import ast
import collections
import glob
import json
import os
import re
import selectors
import shlex
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGINS = os.path.join(HERE, "plugins")
sys.path.insert(0, PLUGINS)
from framer_probe import deliberate  # noqa: E402 - one rule for the plugin and the tallies

PM ="__framer_probe__"
KINDS = ("fn", "arm", "cond")
FN_SIDES = ("zero", "none")
STATES = ("checked", "unchecked", "not reached", "not measured")
SKIP_DIRS = {".git", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".tox", ".nox", ".venv",
             "venv", "node_modules", ".hypothesis", "build", "dist"}


def say(msg):
    print("checked: " + msg, file=sys.stderr, flush=True)


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def env_val(root, key, default=None):
    """A run.env key, the last line winning, else the process env, else default."""
    v = None
    for line in read(os.path.join(root, ".framer", "run.env")).splitlines():
        m = re.match(r"^\s*%s=(.*)$" % re.escape(key), line)
        if m:
            v = m.group(1).strip().strip('"')
    if v in (None, ""):
        v = os.environ.get(key)
    return default if v in (None, "") else v


def num_env(root, key, default):
    try:
        return float(env_val(root, key, default))
    except (TypeError, ValueError):
        return float(default)


# ---------------------------------------------------------------- the probes

def is_const(node):
    return isinstance(node, ast.Constant)


def probe_call(attr, *args):
    return ast.Call(func=ast.Attribute(value=ast.Name(id=PM, ctx=ast.Load()), attr=attr, ctx=ast.Load()),
                    args=list(args), keywords=[])


def own_scope(node):
    """The nodes in a function's own scope, not in a nested def, lambda or class."""
    stack = list(node.body)
    while stack:
        n = stack.pop()
        yield n
        for ch in ast.iter_child_nodes(n):
            if not isinstance(ch, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda, ast.ClassDef)):
                stack.append(ch)


class Instrument(ast.NodeTransformer):
    def __init__(self, rel, src, kinds, const=None):
        self.rel, self.src, self.kinds, self.const = rel, src, kinds, const
        self.lines = src.splitlines()
        self.probes, self.funcs = [], []
        self.n = 0
        self.qual = []
        self.fkinds = []
        self.depth = 0

    def target(self):
        self.n += 1
        return self.n - 1

    def text(self, node):
        s = " ".join((ast.get_source_segment(self.src, node) or "").split())
        return s if len(s) <= 100 else s[:97] + "..."

    def add(self, t, kind, what, node, sides, text):
        q = ".".join(self.qual) or "<module>"
        for side in sides:
            self.probes.append({
                "id": "%s:%s:%d:%d:%s:%s" % (self.rel, q, node.lineno, node.col_offset + 1, kind, side),
                "target": t, "file": self.rel, "qual": q, "line": node.lineno, "col": node.col_offset + 1,
                "end": getattr(node, "end_lineno", node.lineno), "kind": kind, "node": what, "side": side,
                "text": text, "fkind": self.fkinds[-1] if self.fkinds else "data"})

    def wrap(self, attr, t, expr):
        return ast.copy_location(probe_call(attr, ast.copy_location(ast.Constant(t), expr), expr), expr)

    # functions

    def visit_FunctionDef(self, node):
        own_kind = fn_kind(node)
        self.fkinds.append(own_kind if own_kind != "data" or not self.fkinds else self.fkinds[-1])
        self.qual.append(node.name)
        self.depth += 1
        node.body = self._body(node.body)
        self.depth -= 1
        q = ".".join(self.qual)
        own = list(own_scope(node))
        gen = any(isinstance(n, (ast.Yield, ast.YieldFrom)) for n in own)
        rets = [n for n in own if isinstance(n, ast.Return) and n.value is not None
                and not (is_const(n.value) and n.value.value is None)]
        rec = {"file": self.rel, "qual": q, "line": node.lineno, "end": node.end_lineno, "fn": None,
               "fkind": self.fkinds[-1]}
        if "fn" in self.kinds and rets and not gen:
            t = self.target()
            for r in rets:
                r.value = self.wrap("z", t, r.value)
            guard = ast.If(test=probe_call("f", ast.Constant(t)),
                           body=[ast.Return(value=ast.Attribute(value=ast.Name(id=PM, ctx=ast.Load()), attr="V",
                                                                ctx=ast.Load()))], orelse=[])
            first = node.body[0] if node.body else None
            at = 1 if (first is not None and isinstance(first, ast.Expr) and is_const(first.value)
                       and isinstance(first.value.value, str)) else 0
            ast.copy_location(guard, node)
            node.body.insert(at, guard)
            sides = FN_SIDES + (("const",) if self.const is not None else ())
            self.add(t, "fn", "def", node, sides, "def %s" % node.name)
            rec["fn"] = t
        self.funcs.append(rec)
        self.qual.pop()
        self.fkinds.pop()
        return node

    visit_AsyncFunctionDef = visit_FunctionDef

    def _body(self, stmts):
        out = []
        for s in stmts:
            r = self.visit(s)
            if r is None:
                continue
            out.extend(r if isinstance(r, list) else [r])
        return out

    def visit_ClassDef(self, node):
        self.qual.append(node.name)
        node.body = self._body(node.body)
        self.qual.pop()
        return node

    def visit_Assert(self, node):
        return node

    # decisions

    def is_elif(self, node):
        line = self.lines[node.lineno - 1] if node.lineno - 1 < len(self.lines) else ""
        return line[node.col_offset:].lstrip().startswith("elif")

    def visit_If(self, node):
        if self.depth == 0 or "arm" not in self.kinds or is_const(node.test):
            return self.generic_visit(node)
        text = self.text(node.test)
        what = "elif" if self.is_elif(node) else "if"
        self.generic_visit(node)
        t = self.target()
        self.add(t, "arm", what, node, ("T", "F"), text)
        node.test = self.wrap("b", t, node.test)
        return node

    def visit_While(self, node):
        if self.depth == 0 or "arm" not in self.kinds or is_const(node.test):
            return self.generic_visit(node)
        text = self.text(node.test)
        self.generic_visit(node)
        t = self.target()
        self.add(t, "arm", "while", node, ("T",), text)
        node.test = self.wrap("b", t, node.test)
        return node

    def visit_IfExp(self, node):
        if self.depth == 0 or "arm" not in self.kinds or is_const(node.test):
            return self.generic_visit(node)
        text = self.text(node.test)
        self.generic_visit(node)
        t = self.target()
        self.add(t, "arm", "ifexp", node, ("T", "F"), text)
        node.test = self.wrap("b", t, node.test)
        return node

    def visit_BoolOp(self, node):
        if self.depth == 0 or "cond" not in self.kinds:
            return self.generic_visit(node)
        texts = [self.text(v) for v in node.values]
        self.generic_visit(node)
        what = "and" if isinstance(node.op, ast.And) else "or"
        vals = []
        for v, text in zip(node.values, texts):
            if is_const(v):
                vals.append(v)
                continue
            t = self.target()
            self.add(t, "cond", what, v, ("T", "F"), text)
            vals.append(self.wrap("c", t, v))
        node.values = vals
        return node


def instrument(rel, src, kinds=KINDS, const=None, start=0):
    """(new source, probes, functions) for one module's source."""
    tree = ast.parse(src)
    ins = Instrument(rel, src, kinds, const)
    ins.n = start
    tree = ins.visit(tree)
    body = tree.body
    at = 0
    if body and isinstance(body[0], ast.Expr) and is_const(body[0].value) and isinstance(body[0].value.value, str):
        at = 1
    while at < len(body) and isinstance(body[at], ast.ImportFrom) and body[at].module == "__future__":
        at += 1
    body.insert(at, ast.Import(names=[ast.alias(name="framer_probe", asname=PM)]))
    ast.fix_missing_locations(tree)
    out = ast.unparse(tree) + "\n"
    compile(out, rel, "exec")
    probes = sorted(ins.probes, key=lambda p: (p["line"], p["col"], KINDS.index(p["kind"]), p["side"]))
    return out, probes, ins.funcs


def risk_files(root):
    """The .py files the RISK line names (CHECKED_FILES wins), from the root, as sut/..."""
    raw = env_val(root, "CHECKED_FILES")
    if raw:
        items = re.split(r"[\s,]+", raw.strip())
    else:
        text = read(os.path.join(root, ".framer", "recon", "stakes.md"))
        m = re.search(r"^RISK:\s*(.*)$", text.split("\n---", 1)[0], re.M)
        items = [x.strip() for x in (m.group(1) if m else "").split(",")]
    out = []
    for it in items:
        if not it:
            continue
        it = it if it.startswith(("sut/", "/")) else "sut/" + it
        p = os.path.join(root, it)
        if os.path.isdir(p):
            for d, dirs, files in os.walk(p):
                dirs[:] = sorted(x for x in dirs if x not in SKIP_DIRS)
                out += [os.path.relpath(os.path.join(d, f), root) for f in sorted(files) if f.endswith(".py")]
        elif it.endswith(".py") and os.path.isfile(p):
            out.append(it)
    return list(dict.fromkeys(out))


AREAS = ("core", "data", "html", "plot")
HTML_TAG = re.compile(r"<\s*/?\s*(html|head|body|table|thead|tbody|tr|td|th|div|span|p|h[1-6]|img|a|style|script|br|"
                      r"hr|ul|ol|li|svg)\b", re.I)
HTML_CALL = re.compile(r"(^|[^a-z])(i?html|to_html|markup|render_template)([^a-z]|$)")
PLOT_CALL = re.compile(r"(^|[^a-z])(plots?|plt|pyplot|figure|savefig|subplots?|sns|seaborn|plotly|bokeh|altair)"
                       r"([^a-z]|$)")


def fn_kind(node):
    """A function's kind in a module that renders: html, plot or data (testFramer-6ew.3).

    html when its name says html, or it holds a string with an HTML tag, or
    it calls something named html or to_html. Else plot when it calls a
    plotting module or figure (plt, plots, figure, savefig and the like).
    Else data: it computes and returns values, as quantstats' metrics() does.
    """
    html = "html" in node.name.lower()
    plot = False
    for n in own_scope(node):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and HTML_TAG.search(n.value):
            html = True
        elif isinstance(n, ast.Call):
            name = ast.unparse(n.func).lower()
            html = html or bool(HTML_CALL.search(name))
            plot = plot or bool(PLOT_CALL.search(name))
    return "html" if html else "plot" if plot else "data"


def render_files(root, files):
    """{file: why} for each file that renders output, by the mutation lane's rule (mutants.py render).

    The core math is every other file. A file that renders is measured too,
    split by its functions' kinds (data, html, plot), so a page or a chart
    never dilutes the math's headline. When every file renders, the SUT is a
    rendering library and all count as core. CHECKED_RENDER=keep (or
    MUTATION_RENDER=keep) counts every file as core too.
    """
    if (env_val(root, "CHECKED_RENDER") or env_val(root, "MUTATION_RENDER")) == "keep":
        return {}
    sys.path.insert(0, os.path.join(os.path.dirname(HERE), "framer-recon"))
    try:
        import mutants
        why = mutants.render_modules(root, [f for f in files if f.endswith(".py")])
    except Exception as e:  # noqa: BLE001 - no rule here means every file counts as core, said aloud
        say("can't tell which files render (%s: %s), so every file counts as core" % (type(e).__name__, e))
        return {}
    if not why or len(why) >= len(files):
        return {}
    return {f: "renders output, " + why[f] for f in files if f in why}


def area_of(p, render):
    """core for a file that doesn't render, else the kind of the function the probe sits in."""
    return p.get("fkind", "data") if p["file"] in render else "core"


TSV_COLS = ("id", "target", "file", "qual", "line", "col", "kind", "node", "side", "text")


def cmd_probes(root, files, kinds=KINDS, const=None):
    files = files or risk_files(root)
    print("\t".join(TSV_COLS))
    n = 0
    for rel in files:
        src = read(os.path.join(root, rel))
        try:
            _, probes, _ = instrument(rel, src, kinds, const)
        except SyntaxError as e:
            say("%s doesn't parse, so it has no probes: %s" % (rel, e))
            continue
        for p in probes:
            print("\t".join(str(p[c]).replace("\t", " ") for c in TSV_COLS))
            n += 1
    say("%d probes in %d files" % (n, len(files)))
    return 0


# ---------------------------------------------------------------- the run

def import_root(path):
    """(the folder to put on sys.path, the dotted module name) for a .py file in a package tree."""
    d, parts = os.path.dirname(path), [os.path.splitext(os.path.basename(path))[0]]
    while os.path.isfile(os.path.join(d, "__init__.py")):
        parts.insert(0, os.path.basename(d))
        d = os.path.dirname(d)
    return d, ".".join(parts)


def copy_sut(root, dest):
    if os.path.isdir(dest):
        shutil.rmtree(dest)
    shutil.copytree(os.path.join(root, "sut"), dest, symlinks=True,
                    ignore=lambda d, names: [n for n in names if n in SKIP_DIRS or n.endswith(".pyc")])


def shell_env(root, base, tree=None):
    """The env after sourcing .framer/test.env and harness/support/*/env.sh (of tree, else root), as the cover-run does."""
    srcs = [os.path.join(root, ".framer", "test.env")] + sorted(glob.glob(os.path.join(tree or root, "harness",
                                                                                         "support", "*", "env.sh")))
    srcs = [s for s in srcs if os.path.isfile(s)]
    if not srcs:
        return dict(base)
    script = "".join('. "%s" >/dev/null 2>&1 || true; ' % s for s in srcs) + "env -0"
    try:
        out = subprocess.run(["bash", "-c", script], env=base, capture_output=True, timeout=60, check=False).stdout
    except (OSError, subprocess.TimeoutExpired):
        return dict(base)
    env = {}
    for item in out.split(b"\0"):
        if b"=" in item:
            k, v = item.split(b"=", 1)
            env[k.decode(errors="replace")] = v.decode(errors="replace")
    return env or dict(base)


def harness_tests(root):
    """file TAB name rows from trace.py tests, the traced harness tests."""
    try:
        out = subprocess.run([sys.executable, os.path.join(HERE, "trace.py"), "tests", root], capture_output=True,
                             text=True, timeout=120, check=False).stdout
    except (OSError, subprocess.TimeoutExpired):
        return []
    rows = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) >= 2 and parts[0].startswith("harness/"):
            rows.append((parts[0], parts[1]))
    return rows


class Pool:
    """Worker processes, one job each at a time.

    Replies are read as raw bytes and split into lines here, and each must
    name the job its worker holds. A reply buffered behind another, or a
    stray line, can then never settle the wrong probe.
    """

    def __init__(self, n, cmd, env, cwd, logdir):
        self.sel = selectors.DefaultSelector()
        self.workers = []
        for i in range(n):
            err = open(os.path.join(logdir, "worker-%d.err" % i), "w")
            p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err, env=env, cwd=cwd)
            self.workers.append({"i": i, "p": p, "job": None, "err": err, "buf": b"", "live": True})
        self.hello = []
        for w in self.workers:
            line = self._line(w)
            try:
                h = json.loads(line) if line else {"ready": False}
            except ValueError:
                h = {"ready": False}
            self.hello.append(h)
            if h.get("ready"):
                self.sel.register(w["p"].stdout, selectors.EVENT_READ, w)
            else:
                w["live"] = False

    def _line(self, w):
        """The next whole line from a worker, blocking. None when it closed."""
        fd = w["p"].stdout.fileno()
        while b"\n" not in w["buf"]:
            data = os.read(fd, 65536)
            if not data:
                return None
            w["buf"] += data
        line, w["buf"] = w["buf"].split(b"\n", 1)
        return line.decode(errors="replace")

    def idle(self):
        return [w for w in self.workers if w["live"] and w["job"] is None and w["p"].poll() is None]

    def busy(self):
        return [w for w in self.workers if w["job"] is not None]

    def send(self, w, job):
        w["job"] = job
        w["t"] = time.time()
        w["p"].stdin.write((json.dumps(job) + "\n").encode())
        w["p"].stdin.flush()

    def overdue(self):
        """Jobs a worker held 60 s past their timeout, as dead. The worker is stopped."""
        done = []
        for w in self.busy():
            if time.time() - w["t"] > w["job"]["timeout"] + 60:
                try:
                    self.sel.unregister(w["p"].stdout)
                except (KeyError, ValueError):
                    pass
                w["p"].kill()
                w["live"] = False
                done.append((w["job"], {"exit": -1, "timeout": False, "secs": 0, "dead": True}))
                w["job"] = None
        return done

    def wait(self, timeout):
        done = list(self.overdue())
        for key, _ in self.sel.select(timeout):
            w = key.data
            data = os.read(w["p"].stdout.fileno(), 65536)
            if not data:
                self.sel.unregister(w["p"].stdout)
                w["live"] = False
                if w["job"] is not None:
                    done.append((w["job"], {"exit": -1, "timeout": False, "secs": 0, "dead": True}))
                    w["job"] = None
                continue
            w["buf"] += data
            while b"\n" in w["buf"]:
                line, w["buf"] = w["buf"].split(b"\n", 1)
                try:
                    res = json.loads(line.decode(errors="replace"))
                except ValueError:
                    continue
                job = w["job"]
                if job is None or not isinstance(res, dict) or res.get("id") != job["id"]:
                    continue
                w["job"] = None
                done.append((job, res))
        return done

    def close(self):
        for w in self.workers:
            try:
                w["p"].stdin.close()
            except OSError:
                pass
        for w in self.workers:
            try:
                w["p"].wait(timeout=30)
            except subprocess.TimeoutExpired:
                w["p"].kill()
            w["err"].close()


def avail_mb():
    try:
        for line in open("/proc/meminfo", encoding="utf-8"):
            if line.startswith("MemAvailable:"):
                return int(line.split()[1]) // 1024
    except OSError:
        pass
    return None


def base_args():
    # The worker imports framer_probe before pytest loads it, so pytest warns
    # it can't rewrite the plugin's asserts. A project whose filterwarnings
    # is "error" turned that warning into an exception, and the record run
    # wrote nothing: smoke run py-smoke-1 (humanize) stopped at the plan on
    # missing measures. A -W on the command line wins over the ini's filters
    # and ignores only that warning.
    args = ["-q", "--no-header", "--tb=line", "-p", "no:cacheprovider", "-p", "no:randomly",
            "-W", "ignore::pytest.PytestAssertRewriteWarning", "-p", "framer_probe"]
    if os.path.isfile(os.path.join(PLUGINS, "framer_seed.py")):
        args += ["-p", "framer_seed"]
    return args


def load_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


VALUE_OPTS = ("-k", "-m", "-p", "-o", "-c", "--rootdir", "--confcutdir", "--import-mode", "--deselect", "--ignore")


def pass_opts(args):
    """A group's pytest options without its paths, for a run of named nodes. A doctest node needs --doctest-modules."""
    out = []
    for i, a in enumerate(args):
        if a.startswith("-"):
            out.append(a)
        elif i and args[i - 1] in VALUE_OPTS:
            out.append(a)
    return out


def doctest_args(root, copy_root):
    """The doctest flags and the paths in sut/ from recon/coverage.md's RUN line, when that run ran doctests."""
    for line in read(os.path.join(root, ".framer", "recon", "coverage.md")).splitlines():
        if not line.startswith("RUN:") or "--doctest" not in line:
            continue
        try:
            toks = shlex.split(line[4:])
        except ValueError:
            return []
        at = next((i for i, t in enumerate(toks) if os.path.basename(t) in ("pytest", "py.test")), None)
        if at is None:
            return []
        out = []
        for t in toks[at + 1:]:
            if t.startswith("--doctest"):
                out.append(t)
            elif not t.startswith("-") and os.path.exists(os.path.join(copy_root, t)):
                out.append(t)
        return out
    return []


def pytest_deps(root, py, env, logdir):
    """Put pytest where py can import it, when it can't already. Returns the folder it added, or None.

    A SUT that ships no tests leaves pytest out of its venv. In run demo-bp-pc
    every worker died on `No module named 'pytest'` (testFramer-qkr). It
    installs into logdir/deps with --target, so the SUT's venv stays as the
    stand-up left it. CHECKED_DEPS, when set, is the install command, called
    with the folder."""
    def has():
        return subprocess.run([py, "-c", "import pytest"], env=env, stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL).returncode == 0
    d = os.path.join(logdir, "deps")
    if has():
        return None
    os.makedirs(d, exist_ok=True)
    cmd = env_val(root, "CHECKED_DEPS")
    if cmd:
        argv = ["bash", "-c", cmd + ' "$@"', "deps", d]
    elif shutil.which("uv"):
        argv = ["uv", "pip", "install", "-q", "--python", py, "--target", d, "pytest"]
    else:
        argv = [py, "-m", "pip", "install", "-q", "--disable-pip-version-check", "--target", d, "pytest"]
    with open(os.path.join(logdir, "deps.log"), "a", encoding="utf-8") as f:
        subprocess.run(argv, stdout=f, stderr=subprocess.STDOUT)
    env["PYTHONPATH"] = ":".join([x for x in env.get("PYTHONPATH", "").split(":") if x] + [d])
    if has():
        say("%s has no pytest, so pytest went in %s" % (py, os.path.relpath(d, root)))
        return d
    say("%s has no pytest, and installing it in %s failed, see %s" % (
        py, os.path.relpath(d, root), os.path.relpath(os.path.join(logdir, "deps.log"), root)))
    return None


def changed(base, got):
    """Did a test end differently than it did with no probe on?"""
    if got is None:
        return False
    if base == "xfail":
        return got["outcome"] != "xfail"
    return got["outcome"] != "pass"


def cmd_run(root, argv):
    if "--probes" in argv:
        return cmd_some(root, argv)
    t_start = time.time()
    budget = num_env(root, "CHECKED_SECONDS", 300)
    jobs = None
    kinds = list(KINDS)
    files = None
    sut_only = spawn = False
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("--budget", "--jobs", "--kinds", "--files") and i + 1 < len(argv):
            v = argv[i + 1]
            if a == "--budget":
                budget = float(v)
            elif a == "--jobs":
                jobs = int(v)
            elif a == "--kinds":
                kinds = [k for k in v.split(",") if k in KINDS]
            else:
                files = [x for x in v.split(",") if x]
            i += 2
            continue
        if a == "--sut-only":
            sut_only = True
        elif a == "--spawn":
            spawn = True
        else:
            print(__doc__.split("\n\n")[0], file=sys.stderr)
            return 2
        i += 1
    deadline = t_start + budget
    fr = os.path.join(root, ".framer")
    out_dir = os.path.join(fr, "checked")
    logdir = os.path.join(fr, "logs", "checked")
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(logdir, exist_ok=True)
    const = env_val(root, "CHECKED_CONST")
    if const is not None:
        try:
            ast.literal_eval(const)
        except (ValueError, SyntaxError):
            say("CHECKED_CONST=%s isn't a Python literal, so no const probes" % const)
            const = None

    files = files or risk_files(root)
    render = render_files(root, files)
    for f, why in render.items():
        say("%s %s, so its functions count by kind (data, html, plot), apart from the core math" % (f, why))
    if not files:
        # A SUT with no Python source can't have this measure, so the run goes
        # on without it (smoke run cc-smoke-1, a JavaScript SUT).
        if not any(f.endswith(".py") for f in git_files(root, "sut")):
            return write_none(root, "checked decisions measure Python only, and sut/ has no Python file", 0,
                              not_available="language")
        return write_none(root, "no Python file on the RISK line of .framer/recon/stakes.md", 3)
    copy_root = os.path.join(out_dir, "copy", "sut")
    # A run set up before checked.py existed has no /checked/copy/ line in .framer/.gitignore.
    if not os.path.exists(os.path.join(out_dir, ".gitignore")):
        with open(os.path.join(out_dir, ".gitignore"), "w", encoding="utf-8") as f:
            f.write("copy/\n")
    say("copying sut/ to %s" % os.path.relpath(copy_root, root))
    copy_sut(root, copy_root)
    probes, funcs, mods, roots, bad = [], [], [], [], []
    for rel in files:
        src = read(os.path.join(root, rel))
        # Targets number across every file, in the copy's source too, so two modules never share one.
        start = max([p["target"] for p in probes] or [-1]) + 1
        try:
            new, ps, fs = instrument(rel, src, kinds, const, start)
        except SyntaxError as e:
            bad.append("%s: %s" % (rel, e))
            continue
        dest = os.path.join(copy_root, os.path.relpath(rel, "sut"))
        with open(dest, "w", encoding="utf-8") as f:
            f.write(new)
        probes += ps
        funcs += fs
        r, m = import_root(dest)
        roots.append(r)
        mods.append(m)
    with open(os.path.join(out_dir, "probes.tsv"), "w", encoding="utf-8") as f:
        f.write("\t".join(TSV_COLS) + "\n")
        for p in probes:
            f.write("\t".join(str(p[c]).replace("\t", " ") for c in TSV_COLS) + "\n")
    say("%d probes in %d files" % (len(probes), len(files)))

    py = env_val(root, "CHECKED_PYTHON") or os.path.join(root, ".venv", "bin", "python")
    if not os.path.exists(py):
        py = shutil.which("python3") or sys.executable
    base = dict(os.environ)
    base["FRAMER_ROOT"] = root
    base.setdefault("HARNESS_DIR", os.path.join(root, "harness"))
    base.setdefault("HARNESS_TREE", root)
    env = shell_env(root, base)
    for k in ("FRAMER_PROBE", "FRAMER_PROBE_REC", "FRAMER_PROBE_OUT", "FRAMER_PROBE_TEST", "FRAMER_PROBE_STOP",
              "PYTEST_ADDOPTS", "COVERAGE_PROCESS_START", "PYTEST_PLUGINS"):
        env.pop(k, None)
    # An AssertionError the SUT's own code raises is a crash, not a test's check.
    env["FRAMER_PROBE_SUT"] = copy_root
    extra = list(dict.fromkeys(roots)) + [PLUGINS]
    deps = os.path.join(fr, "logs", "trace", "deps")
    pp = [x for x in env.get("PYTHONPATH", "").split(":") if x]
    if os.path.isdir(deps):
        pp.append(deps)
    env["PYTHONPATH"] = ":".join(extra + pp)
    env.update({"PYTHONDONTWRITEBYTECODE": "1", "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1",
                "MKL_NUM_THREADS": "1", "NUMEXPR_NUM_THREADS": "1"})
    own = pytest_deps(root, py, env, logdir)
    if own:
        env["PYTHONPATH"] = ":".join(extra + pp + [own])

    mem = int(num_env(root, "CHECKED_MEM_MB", 1024))
    want = jobs or int(num_env(root, "CHECKED_JOBS", os.cpu_count() or 2))
    am = avail_mb()
    if am is not None and mem:
        want = min(want, max(1, am // (mem + 400)))
    want = max(1, want)
    cmd = [py, os.path.join(HERE, "checked_worker.py")] + (["--spawn"] if spawn else []) + mods
    pool = Pool(want, cmd, env, root, logdir)
    hello = [h for h in pool.hello if h.get("ready")]
    if not hello:
        pool.close()
        return write_none(root, "no worker started, see .framer/logs/checked/worker-0.err")
    fork = all(h.get("fork") for h in hello)
    say("%d workers, %s, memory cap %d MB a run" % (len(hello), "fork" if fork else "spawn", mem))

    # Groups: the SUT suite from the copy, then each harness layer from the root.
    sut_args = [x for x in re.split(r"\s+", env_val(root, "CHECKED_SUT_TESTS", "")) if x]
    if not sut_args:
        sut_args = doctest_args(root, copy_root)
        if sut_args:
            say("recon's coverage run ran doctests, so the SUT suite runs with %s" % " ".join(sut_args))
    groups = [{"name": "sut", "side": "sut", "cwd": copy_root, "args": sut_args}]
    left_out = []
    if not sut_only:
        layers = collections.OrderedDict()
        for fpath, name in harness_tests(root):
            if not fpath.endswith(".py"):
                left_out.append("%s::%s" % (fpath, name))
                continue
            layer = "/".join(fpath.split("/")[:2])
            layers.setdefault(layer, [])
            ap = os.path.join(root, fpath)
            if ap not in layers[layer]:
                layers[layer].append(ap)
        for layer, paths in layers.items():
            groups.append({"name": layer, "side": "harness", "cwd": root, "args": paths})

    # The record run, one job a group.
    rec_cap = num_env(root, "CHECKED_RECORD_SECONDS", 600)
    queue = []
    for gi, g in enumerate(groups):
        rec = os.path.join(logdir, "record-%d.json" % gi)
        for old in [rec] + glob.glob(rec + ".d/*.json"):
            if os.path.exists(old):
                os.remove(old)
        queue.append({"id": "rec-%d" % gi, "probe": "", "rec": rec, "out": rec, "cwd": g["cwd"],
                      "args": base_args() + g["args"], "timeout": max(30, min(rec_cap, deadline - time.time())),
                      "log": os.path.join(logdir, "record-%d.log" % gi), "mem_mb": 0})
    results = {}
    while queue or pool.busy():
        for w in pool.idle():
            if queue:
                pool.send(w, queue.pop(0))
        for job, res in pool.wait(1.0):
            results[job["id"]] = res
    tests = {}       # key -> {"group", "side", "outcome", "secs"}
    hits = collections.defaultdict(set)   # hit -> test keys
    rec_note = []
    for gi, g in enumerate(groups):
        rec = os.path.join(logdir, "record-%d.json" % gi)
        doc = load_json(rec)
        res = results.get("rec-%d" % gi, {})
        if doc is None:
            rec_note.append("%s: the record run wrote nothing (exit %s%s), see %s" % (
                g["name"], res.get("exit"), ", timed out" if res.get("timeout") else "",
                os.path.relpath(os.path.join(logdir, "record-%d.log" % gi), root)))
            g["tests"] = 0
            continue
        recs = [doc.get("hits", {})] + [(load_json(p) or {}) for p in glob.glob(rec + ".d/*.json")]
        for k, o in doc.get("outcomes", {}).items():
            if "::" not in k:
                continue
            tests[k] = {"group": gi, "side": g["side"], "outcome": o.get("outcome"), "secs": o.get("secs") or 0.0}
        for hmap in recs:
            for k, hs in hmap.items():
                for h in hs:
                    hits[h].add(k)
        g["tests"] = sum(1 for t in tests.values() if t["group"] == gi)
    ok = {k for k, t in tests.items() if t["outcome"] in ("pass", "xfail")}
    # pytest exits 5 when it collects no test. With no SUT test, before is
    # 0 checked, a measure. In run demo-bp-pc it read not measured, and the
    # full-stop rule had no value (testFramer-qkr).
    no_sut = not any(t["side"] == "sut" for t in tests.values()) and results.get("rec-0", {}).get("exit") == 5
    if no_sut:
        say("the SUT has no tests (pytest collected none), so every probe is not reached before, 0 checked")
        rec_note = [n for n in rec_note if not n.startswith("sut:")]
    elif not any(t["side"] == "sut" for t in tests.values()):
        pool.close()
        return write_none(root, "the SUT suite's record run found no test. " + "; ".join(rec_note))
    if not hits and not (no_sut and not tests):
        pool.close()
        return write_none(root, "no test reached any probed decision, so the copy may not be what the tests import. "
                          "See .framer/logs/checked/record-0.log")
    say("recorded %d tests (%d pass or xfail) in %.0fs" % (len(tests), len(ok), time.time() - t_start))

    # Probe jobs.
    mult = num_env(root, "CHECKED_TIMEOUT_MULT", 3)
    plus = num_env(root, "CHECKED_TIMEOUT_PLUS", 10)

    def reach(p):
        t = p["target"]
        if p["kind"] == "fn":
            ks = hits.get(t * 2 + 1, set())
        else:
            ks = hits.get(t * 2 + (1 if p["side"] == "T" else 0), set())
        return ks & ok

    def spec(p):
        if p["kind"] == "fn":
            return "%d:%s" % (p["target"], p["side"])
        return "%d:%s" % (p["target"], "0" if p["side"] == "T" else "1")

    state = {}
    for p in probes:
        r = reach(p)
        sut = sorted(k for k in r if tests[k]["side"] == "sut")
        har = sorted(k for k in r if tests[k]["side"] == "harness")
        state[p["id"]] = {"p": p, "sut": sut, "harness": har, "before": "not reached" if not sut else "not measured",
                          "after": "not reached" if not (sut or har) else "not measured", "by_before": "",
                          "by_after": "", "how": "", "how_before": "", "catch_before": "", "catch_after": "",
                          "best": {}, "secs": 0.0}

    def make_job(pid, gi, keys):
        keys = sorted(keys, key=lambda k: tests[k]["secs"])
        g = groups[gi]
        secs = sum(tests[k]["secs"] for k in keys)
        return {"id": "%s|%d" % (pid, gi), "probe": spec(state[pid]["p"]), "out": os.path.join(
            logdir, "out-%s.json" % re.sub(r"[^A-Za-z0-9]", "_", pid)[-150:]), "cwd": g["cwd"],
            "args": base_args() + pass_opts(g["args"]) + keys, "timeout": secs * mult + plus, "stop": "deliberate",
            "log": os.path.join(logdir, "run.log"), "mem_mb": mem, "_keys": keys, "_gi": gi, "_pid": pid}

    def by_group(keys):
        out = collections.OrderedDict()
        for k in keys:
            out.setdefault(tests[k]["group"], []).append(k)
        return out

    order = sorted(probes, key=lambda p: (KINDS.index(p["kind"]), p["file"], p["line"], p["col"], p["side"]))
    queue = collections.deque()
    pending = {}   # pid -> remaining (gi, keys) for its current phase
    for p in order:
        s = state[p["id"]]
        if s["sut"]:
            pending[p["id"]] = ("sut", list(by_group(s["sut"]).items()))
            gi, ks = pending[p["id"]][1].pop(0)
            queue.append(make_job(p["id"], gi, ks))
        elif s["harness"]:
            pending[p["id"]] = ("harness", list(by_group(s["harness"]).items()))
            gi, ks = pending[p["id"]][1].pop(0)
            queue.append(make_job(p["id"], gi, ks))

    def catch_of(c):
        return "deliberate" if deliberate(c[1]) else "incidental"

    def settle(job, res):
        """Fold one run into its probe. best[phase] is the phase's best catch so far, deliberate over incidental."""
        pid = job["_pid"]
        s = state[pid]
        if pid not in pending:
            return
        s["secs"] += res.get("secs") or 0.0
        phase, rest = pending[pid]
        doc = load_json(job["out"])
        if os.path.exists(job["out"]):
            os.remove(job["out"])
        found = []
        if res.get("timeout"):
            found.append((job["_keys"][0], "timeout"))
        elif doc is None:
            if res.get("dead"):
                s["how"] = "worker died"
                return
            found.append((job["_keys"][0], "process (exit %s)" % res.get("exit")))
        else:
            outs = doc.get("outcomes", {})
            for k in job["_keys"]:
                o = outs.get(k)
                if changed(tests[k]["outcome"], o):
                    found.append((k, o.get("how") or o["outcome"]))
            if not found and any(v.get("how") == "collect" for v in outs.values()):
                found.append((job["_keys"][0], "collect error"))
        got = next((c for c in found if deliberate(c[1])), found[0] if found else None)
        old = s["best"].get(phase)
        if got and (old is None or (catch_of(old) == "incidental" and catch_of(got) == "deliberate")):
            s["best"][phase] = got
        best = s["best"].get(phase)
        done = best is not None and catch_of(best) == "deliberate"
        if not done and rest:
            ngi, ks = rest.pop(0)
            queue.appendleft(make_job(pid, ngi, ks))
            return
        sut_c, har_c = s["best"].get("sut"), s["best"].get("harness")
        if phase == "sut":
            s["before"] = "checked" if sut_c else "unchecked"
            if sut_c:
                s["by_before"], s["how_before"], s["catch_before"] = sut_c[0], sut_c[1], catch_of(sut_c)
            # Unchecked or only incidental: the harness may still check it deliberately.
            if not done and s["harness"]:
                pending[pid] = ("harness", list(by_group(s["harness"]).items()))
                ngi, ks = pending[pid][1].pop(0)
                queue.appendleft(make_job(pid, ngi, ks))
                return
        after_c = har_c if har_c and catch_of(har_c) == "deliberate" else (sut_c or har_c)
        s["after"] = "checked" if after_c else "unchecked"
        if after_c:
            s["by_after"], s["how"], s["catch_after"] = after_c[0], after_c[1], catch_of(after_c)
        pending.pop(pid, None)

    ran = 0
    total = len(pending)
    shown = time.time()
    while queue or pool.busy():
        if time.time() - shown >= 60:
            shown = time.time()
            say("%d of %d probes settled, %d runs, %.0fs" % (total - len(pending), total, ran, shown - t_start))
        if time.time() < deadline:
            for w in pool.idle():
                if not queue:
                    break
                job = queue.popleft()
                job["log"] = os.path.join(logdir, "w%d.log" % w["i"])
                pool.send(w, job)
        if not pool.busy() and (time.time() >= deadline or not pool.idle()):
            break
        for job, res in pool.wait(0.5):
            ran += 1
            settle(job, res)
    pool.close()
    unfinished = len(pending)
    secs = time.time() - t_start
    say("%d probe runs in %.0fs, %d probes not finished" % (ran, secs, unfinished))
    return write_results(root, probes, funcs, state, tests, groups, {
        "secs": round(secs, 1), "budget": budget, "jobs": len(hello), "fork": fork, "mem_mb": mem,
        "files": files, "bad_files": bad, "left_out": left_out, "render": render,
        "record_notes": rec_note, "no_sut_tests": no_sut,
        "runs": ran, "unfinished": unfinished, "const": const, "kinds": kinds,
        "worker_loaded": hello[0].get("loaded"), "worker_failed": hello[0].get("failed")})


def node_verdict(runs):
    """One node's outcome over its parameters: pass, xfail, skip, missing, or fail with how."""
    if not runs:
        return ("missing", "")
    bad = [r for r in runs if r[0] not in ("pass", "xfail", "skip")]
    if bad:
        return ("fail", bad[0][1] or bad[0][0])
    if all(r[0] == "xfail" for r in runs):
        return ("xfail", "")
    if all(r[0] == "skip" for r in runs):
        return ("skip", "")
    return ("pass", "")


def node_outcomes(doc, cwd, nodes):
    """{node: [(outcome, how)]} from the plugin's outcomes, keys made relative to cwd, parameters folded."""
    out = collections.defaultdict(list)
    for k, o in (doc or {}).get("outcomes", {}).items():
        p, _, rest = k.partition("::")
        if not rest:
            continue
        rel = os.path.relpath(p, cwd) if os.path.isabs(p) else p
        bare = re.sub(r"\[.*\]$", "", rest)
        for key in ("%s::%s" % (rel, rest), "%s::%s" % (rel, bare)):
            if key in nodes:
                out[key].append((o.get("outcome"), o.get("how") or ""))
                break
    return out


def cmd_some(root, argv):
    """checked.py run ROOT --probes ... : probe only those ids with only those tests (testFramer-6ew.3)."""
    t0 = time.time()
    opt = {"--probes": "", "--tests": "", "--sut": "", "--out": "", "--cwd": "", "--timeout": ""}
    every = "--all" in argv
    argv = [a for a in argv if a != "--all"]
    i = 0
    while i < len(argv):
        if argv[i] in opt and i + 1 < len(argv):
            opt[argv[i]] = argv[i + 1]
            i += 2
            continue
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        return 2
    pids = [x for x in opt["--probes"].split(",") if x]
    nodes = [x for x in opt["--tests"].split(",") if x]
    sut, out = os.path.abspath(opt["--sut"] or os.path.join(root, "sut")), opt["--out"]
    if not (pids and nodes and out and os.path.isdir(sut)):
        print("checked: run --probes needs --probes, --tests, --out and a --sut folder", file=sys.stderr)
        return 2
    out = os.path.abspath(out)
    cwd = os.path.abspath(opt["--cwd"] or os.path.dirname(sut))
    cap = float(opt["--timeout"] or num_env(root, "WRITER_RUN_SECONDS", 300))
    work = os.path.join(os.path.dirname(out), "sut")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if os.path.isdir(work):
        shutil.rmtree(work)
    shutil.copytree(sut, work, symlinks=True,
                    ignore=lambda d, names: [n for n in names if n in SKIP_DIRS or n.endswith(".pyc")])
    const = env_val(root, "CHECKED_CONST")
    by_file = collections.OrderedDict()
    for pid in pids:
        by_file.setdefault(pid.split(":", 1)[0], []).append(pid)
    spec, probes_out, roots, mods, start = {}, {}, [], [], 0
    for rel, ids in by_file.items():
        sub = os.path.relpath(rel, "sut")
        try:
            new, ps, _ = instrument(rel, read(os.path.join(sut, sub)), KINDS, const, start)
        except SyntaxError as e:
            for pid in ids:
                probes_out[pid] = {"state": "missing", "how": "%s doesn't parse: %s" % (rel, e)}
            continue
        start = max([p["target"] for p in ps] or [start - 1]) + 1
        dest = os.path.join(work, sub)
        with open(dest, "w", encoding="utf-8") as f:
            f.write(new)
        r, m = import_root(dest)
        roots.append(r)
        mods.append(m)
        idx = {p["id"]: p for p in ps}
        for pid in ids:
            p, moved = idx.get(pid), None
            parts = pid.split(":")
            if p is None and len(parts) >= 6:
                same = [q for q in ps if q["qual"] == parts[1] and q["kind"] == parts[4] and q["side"] == parts[5]]
                if len(same) == 1 or (same and parts[4] == "fn"):
                    p, moved = same[0], same[0]["id"]
            if p is None:
                probes_out[pid] = {"state": "missing", "how": "not in its file any more"}
                continue
            mode = p["side"] if p["kind"] == "fn" else ("0" if p["side"] == "T" else "1")
            spec[pid] = "%d:%s" % (p["target"], mode)
            if moved:
                probes_out[pid] = {"moved_to": moved}
    py = env_val(root, "CHECKED_PYTHON") or os.path.join(root, ".venv", "bin", "python")
    if not os.path.exists(py):
        py = shutil.which("python3") or sys.executable
    base = dict(os.environ)
    base.update({"FRAMER_ROOT": root, "FRAMER_SUT": sut, "FRAMER_TREE": cwd, "HARNESS_DIR": os.path.join(cwd, "harness"),
                 "HARNESS_TREE": cwd, "HARNESS_RESULTS": os.path.join(cwd, "harness", "results")})
    env = shell_env(root, base, cwd)
    for k in ("FRAMER_PROBE", "FRAMER_PROBE_REC", "FRAMER_PROBE_OUT", "FRAMER_PROBE_TEST", "FRAMER_PROBE_STOP",
              "PYTEST_ADDOPTS", "COVERAGE_PROCESS_START", "PYTEST_PLUGINS"):
        env.pop(k, None)
    deps = os.path.join(root, ".framer", "logs", "trace", "deps")
    pp = [x for x in env.get("PYTHONPATH", "").split(":") if x] + ([deps] if os.path.isdir(deps) else [])
    env["PYTHONPATH"] = ":".join(list(dict.fromkeys(roots)) + [PLUGINS] + pp)
    env.update({"PYTHONDONTWRITEBYTECODE": "1", "FRAMER_PROBE_SUT": work})
    pytest_deps(root, py, env, os.path.join(root, ".framer", "logs", "checked"))
    if const is not None:
        env["FRAMER_PROBE_CONST"] = const
    logdir = os.path.dirname(out)
    # One worker by default: it imports the SUT once (15 s for quantstats) and forks a run per probe in well
    # under a second, where more workers import side by side and start slower. CHECKED_INC_JOBS raises it.
    n = max(1, min(len(spec), int(num_env(root, "CHECKED_INC_JOBS", 1))))
    pool = Pool(n, [py, os.path.join(HERE, "checked_worker.py")] + mods, env, cwd, logdir)
    if not any(h.get("ready") for h in pool.hello):
        pool.close()
        print("checked: no worker started, see %s" % os.path.join(logdir, "worker-0.err"), file=sys.stderr)
        return 2

    def job(name, probe, keys, timeout):
        return {"id": name, "probe": probe, "out": os.path.join(logdir, name + ".json"), "cwd": cwd,
                "args": base_args() + keys, "timeout": timeout, "log": os.path.join(logdir, name + ".log"),
                "mem_mb": int(num_env(root, "CHECKED_MEM_MB", 1024)),
                "stop": "deliberate" if probe and not every else ""}

    def run_all(jobs):
        queue, done = list(jobs), {}
        while queue or pool.busy():
            for w in pool.idle():
                if queue:
                    pool.send(w, queue.pop(0))
            if not pool.busy() and not pool.idle():
                break
            for j, res in pool.wait(0.5):
                done[j["id"]] = (j, res, load_json(j["out"]))
        return done

    got = run_all([job("main", "", nodes, cap)])
    _, res, doc = got.get("main", (None, {}, None))
    base_v = {nd: node_verdict(v) for nd, v in node_outcomes(doc, cwd, set(nodes)).items()}
    tests = {nd: {"outcome": base_v.get(nd, ("missing", ""))[0], "how": base_v.get(nd, ("", ""))[1]} for nd in nodes}
    if doc is None:
        pool.close()
        _write_some(out, tests, probes_out, t0, "the run with no probe on wrote no outcomes%s, see %s" % (
            " (timed out)" if res.get("timeout") else "", os.path.join(logdir, "main.log")))
        return 2
    live = [nd for nd in nodes if tests[nd]["outcome"] in ("pass", "xfail")]
    secs = sum(o.get("secs") or 0 for o in doc.get("outcomes", {}).values())
    tmo = min(cap, secs * num_env(root, "CHECKED_TIMEOUT_MULT", 3) + num_env(root, "CHECKED_TIMEOUT_PLUS", 10))
    names = {"p%d" % i: pid for i, pid in enumerate(spec)}
    got = run_all([job(k, spec[pid], live, tmo) for k, pid in names.items()]) if live else {}
    pool.close()
    for k, pid in names.items():
        rec = probes_out.setdefault(pid, {})
        j, res, pdoc = got.get(k, (None, {}, None))
        if not live:
            rec.update({"state": "unchecked", "how": "no node passed with no probe on"})
            continue
        if j is None or res.get("dead"):
            rec.update({"state": "not measured", "how": "worker died"})
            continue
        catches = []
        if res.get("timeout"):
            catches.append((live[0], "timeout"))
        elif pdoc is None:
            catches.append((live[0], "process (exit %s)" % res.get("exit")))
        else:
            vs = node_outcomes(pdoc, cwd, set(live))
            for nd in live:
                v = node_verdict(vs.get(nd))
                if tests[nd]["outcome"] == "pass" and v[0] == "fail":
                    catches.append((nd, v[1]))
                elif tests[nd]["outcome"] == "xfail" and v[0] not in ("xfail", "missing"):
                    # pytest fails a strict xpass with no exception, so its how is blank or xpass-strict.
                    catches.append((nd, "xpass-strict" if v[0] == "fail" and v[1] in ("", "fail", "xpass-strict")
                                    else v[1] or v[0]))
        best = next((c for c in catches if deliberate(c[1])), catches[0] if catches else None)
        rec.update({"state": ("deliberate" if deliberate(best[1]) else "incidental") if best else "unchecked",
                    "how": best[1] if best else "", "by": best[0] if best else "",
                    "catches": [list(c) for c in catches]})
    _write_some(out, tests, probes_out, t0)
    return 0


def _write_some(out, tests, probes, t0, error=None):
    doc = {"tests": tests, "probes": probes, "secs": round(time.time() - t0, 2)}
    if error:
        doc["error"] = error
        say(error)
    with open(out + ".tmp", "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=1)
    os.replace(out + ".tmp", out)
    n = collections.Counter(p.get("state") for p in probes.values())
    say("%d probes on %d nodes in %.1fs: %s" % (len(probes), len(tests), doc["secs"],
                                               ", ".join("%s %d" % kv for kv in sorted(n.items()))))


def display(root, k, copy_root):
    """A test key (absolute path::name) as a path from the root, a copy's test under sut/."""
    path, _, rest = k.partition("::")
    if path.startswith(copy_root + "/"):
        path = "sut/" + path[len(copy_root) + 1:]
    elif path.startswith(root + "/"):
        path = path[len(root) + 1:]
    return path + ("::" + rest if rest else "")


def state5(r, side):
    """A probe's state with the catch split out: deliberate, incidental, unchecked, not reached or not measured."""
    if r[side] == "checked":
        return r.get("catch_" + side) or "checked"
    return r[side]


def tally(rows, side):
    c = collections.Counter(r[side] for r in rows)
    k = collections.Counter(state5(r, side) for r in rows)
    reached = c["checked"] + c["unchecked"]
    return {"checked": c["checked"], "deliberate": k["deliberate"], "incidental": k["incidental"],
            "unchecked": c["unchecked"], "not_reached": c["not reached"],
            "not_measured": c["not measured"], "reached": reached, "total": len(rows),
            "pct": round(100.0 * c["checked"] / reached, 1) if reached else None,
            "deliberate_pct": round(100.0 * k["deliberate"] / reached, 1) if reached else None}


def fn_catch(rows, side):
    """A checked function's catch: deliberate when each reached function probe was caught deliberately."""
    ss = [state5(r, side) for r in rows if r[side] == "checked"]
    return "deliberate" if ss and all(s == "deliberate" for s in ss) else "incidental"


def fn_state(rows, side):
    """A function's state: unchecked when some reached function probe passed every test, checked when each reached one failed one."""
    ss = [r[side] for r in rows]
    if any(s == "unchecked" for s in ss):
        return "unchecked"
    if any(s == "not measured" for s in ss):
        return "not measured"
    if any(s == "checked" for s in ss):
        return "checked"
    return "not reached"


def write_results(root, probes, funcs, state, tests, groups, meta):
    fr = os.path.join(root, ".framer")
    out_dir = os.path.join(fr, "checked")
    copy_root = os.path.join(out_dir, "copy", "sut")
    rows = []
    for p in probes:
        s = state[p["id"]]
        rows.append({
            "id": p["id"], "file": p["file"], "qual": p["qual"], "line": p["line"], "col": p["col"],
            "end": p["end"], "kind": p["kind"], "node": p["node"], "side": p["side"], "text": p["text"],
            "area": area_of(p, meta.get("render") or {}), "before": s["before"], "after": s["after"], "reach_sut": len(s["sut"]), "reach_harness": len(s["harness"]),
            "by_before": display(root, s["by_before"], copy_root) if s["by_before"] else "",
            "by_after": display(root, s["by_after"], copy_root) if s["by_after"] else "",
            "how": s["how"], "how_before": s["how_before"], "catch_before": s["catch_before"],
            "catch_after": s["catch_after"], "secs": round(s["secs"], 2),
            "tests": [display(root, k, copy_root) for k in (s["sut"] + s["harness"])][:40]})
    cols = ("id", "file", "qual", "line", "col", "kind", "node", "side", "before", "after", "reach_sut",
            "reach_harness", "by_before", "by_after", "how", "secs", "text", "catch_before", "catch_after",
            "how_before", "area")
    with open(os.path.join(out_dir, "results.tsv.tmp"), "w", encoding="utf-8") as f:
        f.write("\t".join(cols) + "\n")
        for r in rows:
            f.write("\t".join(str(r[c]).replace("\t", " ").replace("\n", " ") for c in cols) + "\n")
    os.replace(os.path.join(out_dir, "results.tsv.tmp"), os.path.join(out_dir, "results.tsv"))
    # The same rows with the tests that reach each probe, for Explore's branch tree.
    with open(os.path.join(out_dir, "results.json.tmp"), "w", encoding="utf-8") as f:
        json.dump(rows, f, separators=(",", ":"))
    os.replace(os.path.join(out_dir, "results.json.tmp"), os.path.join(out_dir, "results.json"))

    totals = {side: {k: tally([r for r in rows if r["kind"] == k], side) for k in KINDS} for side in ("before", "after")}
    for side in ("before", "after"):
        totals[side]["all"] = tally(rows, side)
    modules = {}
    for f in meta["files"]:
        fr_ = [r for r in rows if r["file"] == f]
        modules[f] = {side: {k: tally([r for r in fr_ if r["kind"] == k], side) for k in KINDS}
                      for side in ("before", "after")}
        for side in ("before", "after"):
            modules[f][side]["all"] = tally(fr_, side)
    # The core math apart from a rendering module's data, html and plot functions (testFramer-6ew.3).
    areas = {}
    for a in AREAS:
        ar = [r for r in rows if r["area"] == a]
        if ar:
            areas[a] = {"files": sorted({r["file"] for r in ar}), "before": tally(ar, "before"),
                        "after": tally(ar, "after")}
    fns = []
    for fn in funcs:
        mine = [r for r in rows if r["file"] == fn["file"] and r["qual"] == fn["qual"]]
        fprobes = [r for r in mine if r["kind"] == "fn"]
        if not mine:
            continue
        rec = {"file": fn["file"], "qual": fn["qual"], "line": fn["line"], "end": fn["end"],
               "area": mine[0]["area"]}
        for side in ("before", "after"):
            st = fn_state(fprobes, side) if fprobes else None
            rec[side] = {"fn": st, "fn_catch": fn_catch(fprobes, side) if st == "checked" else None,
                         "arm": tally([r for r in mine if r["kind"] == "arm"], side),
                         "cond": tally([r for r in mine if r["kind"] == "cond"], side),
                         "all": tally(mine, side)}
        rec["fn_probes"] = {r["side"]: {"before": r["before"], "after": r["after"], "reach_sut": r["reach_sut"],
                                        "reach_harness": r["reach_harness"], "by_before": r["by_before"],
                                        "by_after": r["by_after"], "catch_before": r["catch_before"],
                                        "catch_after": r["catch_after"]} for r in fprobes}
        # One cell a probe, in source order, for the report page's start-to-finish grid.
        rec["cells"] = [{"line": r["line"], "kind": r["kind"], "node": r["node"], "side": r["side"],
                         "text": r["text"], "before": state5(r, "before"), "after": state5(r, "after")}
                        for r in mine]
        fns.append(rec)
    fn_tot = {}
    for side in ("before", "after"):
        c = collections.Counter(f[side]["fn"] for f in fns if f[side]["fn"])
        k = collections.Counter(f[side]["fn_catch"] for f in fns if f[side]["fn"] == "checked")
        reached = c["checked"] + c["unchecked"]
        fn_tot[side] = {"checked": c["checked"], "deliberate": k["deliberate"], "incidental": k["incidental"],
                        "unchecked": c["unchecked"], "not_reached": c["not reached"],
                        "not_measured": c["not measured"], "reached": reached,
                        "total": sum(c.values()), "pct": round(100.0 * c["checked"] / reached, 1) if reached else None,
                        "deliberate_pct": round(100.0 * k["deliberate"] / reached, 1) if reached else None}
    # The most telling: a function whose result became a constant and every reaching test still passed.
    telling = []
    for f in fns:
        for side_name in ("zero", "const", "none"):
            fp = f["fn_probes"].get(side_name)
            if fp and fp["before"] == "unchecked":
                telling.append({"file": f["file"], "qual": f["qual"], "line": f["line"], "probe": side_name,
                                "tests": fp["reach_sut"],
                                "after": (fp["catch_after"] or "checked") if fp["after"] == "checked" else fp["after"],
                                "harness_tests": fp["reach_harness"]})
                break
    telling.sort(key=lambda t: (-t["tests"], t["file"], t["line"]))
    sut_tests = sum(1 for t in tests.values() if t["side"] == "sut")
    har_tests = sum(1 for t in tests.values() if t["side"] == "harness")
    doc = dict(meta)
    doc.update({
        "generated": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "tests": {"sut": sut_tests, "harness": har_tests,
                  "baseline_bad": sorted(display(root, k, copy_root) for k, t in tests.items()
                                         if t["outcome"] not in ("pass", "xfail"))[:50]},
        "groups": [{"name": g["name"], "side": g["side"], "tests": g.get("tests", 0)} for g in groups],
        "probes": len(rows), "totals": totals, "functions_total": fn_tot, "modules": modules, "areas": areas,
        "functions": fns, "telling": telling[:20], "catches": True,
        "how": dict(collections.Counter(r["how"].split(":")[0] for r in rows if r["after"] == "checked"))})
    if not totals["after"]["all"]["reached"] and not (meta.get("no_sut_tests") and not tests):
        # No probe measured is a failure, never an empty result a page could show as 0.
        # With no test at all, 0 reached is the measure (testFramer-qkr).
        doc["not_measured"] = ("FAILED: no probe was measured (%d probes, %d runs, %d not finished). "
                               "See .framer/logs/checked/" % (len(rows), meta["runs"], meta["unfinished"]))
    with open(os.path.join(out_dir, "checked.json.tmp"), "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=1)
        f.write("\n")
    os.replace(os.path.join(out_dir, "checked.json.tmp"), os.path.join(out_dir, "checked.json"))
    print(summary_line(doc))
    if doc.get("not_measured"):
        say(doc["not_measured"])
        return 2
    return 1 if meta["unfinished"] else 0


def git_files(root, path):
    """Tracked files under path, or every file there when git can't say."""
    try:
        out = subprocess.run(["git", "-C", root, "ls-files", "--", path], capture_output=True, text=True,
                             timeout=60).stdout.split()
    except (OSError, subprocess.SubprocessError):
        out = []
    out = [f for f in out if os.path.exists(os.path.join(root, f))]
    if out:
        return out
    found = []
    for d, _, names in os.walk(os.path.join(root, path)):
        found += [os.path.join(d, n) for n in names]
    return found


def write_none(root, why, code=2, not_available=None):
    out_dir = os.path.join(root, ".framer", "checked")
    os.makedirs(out_dir, exist_ok=True)
    doc = {"generated": time.strftime("%Y-%m-%dT%H:%M:%S"), "not_measured": why}
    if not_available:
        doc["not_available"] = not_available
    with open(os.path.join(out_dir, "checked.json"), "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=1)
        f.write("\n")
    say("NOT MEASURED: " + why)
    return code


# ---------------------------------------------------------------- reading it back

def load(root):
    return load_json(os.path.join(root, ".framer", "checked", "checked.json"))


def pct(t, key="pct"):
    return "not measured" if t is None or t.get(key) is None else "%.1f%%" % t[key]


def split(doc, t):
    """A tally as deliberate and incidental of reached, or checked of reached when the catch wasn't recorded."""
    if not doc.get("catches"):
        return "%d of %d checked, %s, catch kind not measured" % (t["checked"], t["reached"], pct(t))
    if not t["reached"]:
        return "none reached"
    return "%d of %d, %s (+%d incidental)" % (t["deliberate"], t["reached"], pct(t, "deliberate_pct"),
                                             t["incidental"])


def summary_line(doc):
    if not doc:
        return "checked decisions: not measured, no .framer/checked/checked.json"
    if doc.get("not_measured"):
        return "checked decisions: not measured, " + doc["not_measured"]
    b, a = doc["totals"]["before"]["all"], doc["totals"]["after"]["all"]
    return ("checked decisions: %d probes. Checked deliberately, of reached: before %s, after %s. "
            "%d not reached after, %d not measured, %.0fs." % (
                doc["probes"], split(doc, b), split(doc, a), a["not_reached"], a["not_measured"], doc["secs"]))


WHAT = {"fn": "Functions (constant return)", "arm": "Branch arms", "cond": "Conditions in and or or"}
PROBE_WORD = {"zero": "returning a zero of its type", "none": "returning None", "const": "returning a constant"}
AREA_WORD = {"core": "Core math", "data": "Rendering module, data functions",
             "html": "Rendering module, HTML functions", "plot": "Rendering module, plot functions"}
AFTER_WORD = {"deliberate": "checked by an assert", "incidental": "caught only by a crash", "checked": "checked",
              "unchecked": "unchecked", "not reached": "not reached", "not measured": "not measured"}


def cmd_gain(root):
    doc = load(root)
    print("## Checked decisions")
    print("")
    if not doc or doc.get("not_measured"):
        why = (doc or {}).get("not_measured") or "checked.py run hasn't written .framer/checked/checked.json"
        print("Not measured: %s." % why.rstrip("."))
        return 0
    b, a = doc["totals"]["before"]["all"], doc["totals"]["after"]["all"]
    if doc.get("no_sut_tests"):
        print("Before, the SUT has no tests, so none of its %d decision outcomes is checked. With the harness, "
              "%d of the %d it reaches are checked on purpose, %s, and %d more only by a crash or a timeout. "
              "(checked.py)" % (b["total"], a["deliberate"], a["reached"], pct(a, "deliberate_pct"), a["incidental"]))
    elif doc.get("catches"):
        print("Before, the SUT's own tests check on purpose %d of the %d decision outcomes they reach, %s. "
              "With the harness, %d of %d, %s. A decision outcome is checked when forcing it the other way fails "
              "a test that reached it, and checked on purpose (deliberate) when that failure is an assert or a "
              "raises check. %d more before and %d more after were caught only by a crash or a timeout "
              "(incidental). (checked.py)" % (
                  b["deliberate"], b["reached"], pct(b, "deliberate_pct"), a["deliberate"], a["reached"],
                  pct(a, "deliberate_pct"), b["incidental"], a["incidental"]))
    else:
        print("Before, the SUT's own tests check %d of the %d decision outcomes they reach, %s. With the harness, "
              "%d of %d, %s. This run didn't record how each was caught, so deliberate checks are not measured. "
              "(checked.py)" % (b["checked"], b["reached"], pct(b), a["checked"], a["reached"], pct(a)))
    core = (doc.get("areas") or {}).get("core")
    if core and set(doc.get("areas") or {}) - {"core"}:
        print("")
        print("The core math alone (%s), checked on purpose of reached: before %s, after %s." % (
            ", ".join("`%s`" % os.path.basename(f) for f in core["files"]), split(doc, core["before"]),
            split(doc, core["after"])))
    print("")
    print("| Kind | Before: deliberate of reached | After: deliberate of reached | Incidental before "
          "| Incidental after | Unchecked before | Unchecked after | Not reached after | Not measured |")
    print("|---|---|---|---|---|---|---|---|---|")
    # Each function's forced results as outcomes, as the arm and condition rows
    # count, so the kind rows sum to the all row. Run demo-qs-2's gain.md counted
    # functions here (30 of 106) where the report page counted outcomes (92 of 212).
    fnt = (doc["totals"]["before"].get("fn"), doc["totals"]["after"].get("fn"))
    rows = [(WHAT["fn"], fnt[0], fnt[1]) if fnt[0] and fnt[1] else
            ("Functions, counted as functions", doc["functions_total"]["before"], doc["functions_total"]["after"])]
    rows += [(WHAT[k], doc["totals"]["before"][k], doc["totals"]["after"][k]) for k in ("arm", "cond")]
    rows.append(("All probes", b, a))

    def inc(t):
        return str(t.get("incidental")) if doc.get("catches") else "not measured"
    for label, tb, ta in rows:
        print("| %s | %s | %s | %s | %s | %d | %d | %d | %d |" % (
            label, split(doc, tb), split(doc, ta), inc(tb), inc(ta), tb["unchecked"], ta["unchecked"],
            ta["not_reached"], ta["not_measured"]))
    print("")
    print("### Checked decisions per risk module")
    print("")
    print("| Module | Before: deliberate of reached | After: deliberate of reached | Incidental after "
          "| Unchecked after | Not reached after |")
    print("|---|---|---|---|---|---|")
    for f, m in doc["modules"].items():
        mb, ma = m["before"]["all"], m["after"]["all"]
        print("| `%s` | %s | %s | %s | %d | %d |" % (f, split(doc, mb), split(doc, ma), inc(ma), ma["unchecked"],
                                                    ma["not_reached"]))
    areas = doc.get("areas") or {}
    if set(areas) - {"core"}:
        print("")
        print("### Checked decisions by area")
        print("")
        rend = doc.get("render") or {}
        names = ", ".join("`%s` (%s)" % (f, w.replace("renders output, ", "")) for f, w in rend.items())
        one = len(rend) == 1
        print("The core math is every RISK module that doesn't render output. %s render%s output, so %s "
              "functions count by kind. A plot function counts, but a test can hold it only to returning a "
              "figure without raising." % (names, "s" if one else "", "its" if one else "their"))
        print("")
        print("| Area | Before: deliberate of reached | After: deliberate of reached | Incidental after "
              "| Unchecked after | Not reached after |")
        print("|---|---|---|---|---|---|")
        for k in AREAS:
            if k in areas:
                ab, aa = areas[k]["before"], areas[k]["after"]
                print("| %s | %s | %s | %s | %d | %d |" % (AREA_WORD[k], split(doc, ab), split(doc, aa), inc(aa),
                                                         aa["unchecked"], aa["not_reached"]))
    tel = doc.get("telling") or []
    if tel:
        print("")
        print("### Functions whose result no test checks")
        print("")
        print("| Function | Probe | SUT tests that passed | After the harness |")
        print("|---|---|---|---|")
        for t in tel[:10]:
            print("| `%s` in `%s` | %s | %d | %s |" % (t["qual"], os.path.basename(t["file"]), PROBE_WORD[t["probe"]],
                                                    t["tests"], AFTER_WORD.get(t["after"], t["after"])))
    how = doc.get("how") or {}
    print("")
    print("Catches after, by how the first deciding test failed: %s. %d probes ran out of the %.0fs budget and "
          "aren't measured. Probes in `.framer/checked/results.tsv`." % (
              ", ".join("%s %d" % (k, v) for k, v in sorted(how.items(), key=lambda kv: -kv[1])) or "none",
              doc["unfinished"], doc["budget"]))
    return 0


def main(argv):
    if len(argv) < 2 or argv[0] not in ("probes", "run", "gain", "summary") or not os.path.isabs(argv[1]):
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        return 2
    root = argv[1].rstrip("/")
    if argv[0] == "probes":
        return cmd_probes(root, argv[2:])
    if argv[0] == "run":
        return cmd_run(root, argv[2:])
    if argv[0] == "gain":
        return cmd_gain(root)
    print(summary_line(load(root)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
