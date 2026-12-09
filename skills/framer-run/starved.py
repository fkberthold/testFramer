#!/usr/bin/env python3
"""Find code a fixture gap starves: a block whose guard ran but whose body never did (testFramer-28x).

usage: starved.py scan ROOT [--from all|recon|harness] [--min N]
       starved.py shapes ROOT [FILE...]

In run 12 the harness's android_db builder wrote plain text messages only.
Every media, vCard, call and reaction query returned no rows, so each loop
over those rows ran its header and never its body. One builder extension
and one test took android_handler.py from 43.0% to 71.2% of statements
(rehearsals/leverage-1). Survivor refills rank by mutant and the planner
sized the builder for its first test, so neither saw it.

scan reads the run's coverage reports and the SUT's Python source and
prints one row per starved block, biggest first:

  loop  a for or while whose header line ran and no body statement did.
        Its data source gave nothing.
  rows  an if whose test ran and whose body never did, where the test reads
        a row field (name["key"]). The data held no row of that kind, such
        as a group sender or a system message.
  empty an if that tests for nothing (== 0, is None, not x, len(x) == 0)
        and returns, where it fired and no statement after it in the
        function ran. A count or a table check found nothing, as for calls
        and reactions in run 12. A test on the function's own arguments
        alone is an option no test passed, so it's left out.

A block's weight is its own statements plus those of every function only
it calls, by name, whose body never ran, followed through their calls.
Blocks under --min statements (default STARVED_MIN, 3) are left out.

--from picks the reports: recon is the SUT suite's at recon
(.framer/logs/coverage/), harness each merged test's and wrap's, all both
(default). A line counts as run when any report ran it.

Columns: rank, file, first and last body line, kind, function, weight,
own statements, the functions it reaches, the data source, the harness
fixtures behind the tests that reach the guard, and those tests' count.
The source names the SQL tables the block's rows come from when the code
shows them, else the loop's iterable or the if's test. A first "# " line
carries the counts. Only Python for now. Other languages need the tree
connectors.

shapes is the planner's view, from the code alone, since recon's coverage
may never reach a module (run 12's SUT suite ran none of
android_handler.py). It lists each kind of data the FILEs read, default
the RISK line of .framer/recon/stakes.md: a loop or nothing-guard whose
rows come from named SQL tables, and an if on a row field. Columns: file,
first and last body line, kind, function, statements behind it (its own
plus functions called only from it), the source, and whether recon's
coverage ran it (yes, no, or - with no report). A block inside another
one listed, or under STARVED_MIN (3) statements, is left out. A fixture
builder sized for these reaches them. A first "# " line carries the counts.
"""
import ast
import collections
import glob
import json
import os
import re
import sys

USAGE = "usage: starved.py scan ROOT [--from all|recon|harness] [--min N]\n       starved.py shapes ROOT [FILE...]"
TABLE = re.compile(r"\b(?:FROM|JOIN)\s+([A-Za-z_][A-Za-z0-9_.]*)", re.I)


def norm(p, root):
    """A report path from the repo root, as sut/... when it's relative to sut/."""
    if os.path.isabs(p):
        r = root.rstrip("/") + "/"
        return p[len(r):] if p.startswith(r) else p
    return p if os.path.exists(os.path.join(root, p)) else "sut/" + p


def reports(root, which):
    fr = os.path.join(root, ".framer", "logs")

    def reps(pattern):
        return sorted(p for p in glob.glob(os.path.join(fr, pattern)) if p.endswith((".json", ".info", ".lcov")))
    recon = reps("coverage/*")
    harness = reps("trace/covers/*") + reps("mutation/inc/covers/*/covers/*") + reps("gain/*")
    return {"recon": recon, "harness": harness, "all": recon + harness}[which]


def read_report(path, root):
    """{file: (lines run, statements or None)} from a coverage.py JSON or lcov report."""
    out = {}
    try:
        with open(path, encoding="utf-8") as f:
            body = f.read()
    except OSError:
        return out
    if body.lstrip().startswith("{"):
        try:
            doc = json.loads(body)
        except ValueError:
            return out
        for p, v in (doc.get("files") or {}).items():
            run = set(v.get("executed_lines", []))
            out[norm(p, root)] = (run, run | set(v.get("missing_lines", [])))
        return out
    cur = None
    for line in body.split("\n"):
        if line.startswith("SF:"):
            cur = norm(line[3:].strip(), root)
            out[cur] = (set(), set())
        elif cur and line.startswith("DA:"):
            n, hits = (line[3:].split(",") + ["0"])[:2]
            if n.isdigit():
                out[cur][1].add(int(n))
                if hits.strip().isdigit() and int(hits) > 0:
                    out[cur][0].add(int(n))
    return out


def test_reach(path):
    """The test a per-test report belongs to, from its sibling .id file, or None."""
    idf = os.path.splitext(path)[0] + ".id"
    try:
        with open(idf, encoding="utf-8") as f:
            return f.read().strip() or None
    except OSError:
        return None


def sut_file(p):
    return p.endswith(".py") and not p.startswith(("/", "harness/")) and not re.search(r"(^|/)(tests?|testing)/|(^|/)test_[^/]*$|_test\.py$|conftest\.py$", p)


def stmt_lines(nodes):
    """First lines of every statement in nodes, nested ones too."""
    out = set()
    for n in nodes:
        for x in ast.walk(n):
            if isinstance(x, ast.stmt):
                out.add(x.lineno)
    return out


def call_names(nodes):
    out = set()
    for n in nodes:
        for x in ast.walk(n):
            if isinstance(x, ast.Call):
                f = x.func
                if isinstance(f, ast.Name):
                    out.add(f.id)
                elif isinstance(f, ast.Attribute):
                    out.add(f.attr)
    return out


def reads_row(test):
    """True when an if test reads a row field, as content["status"]."""
    return any(isinstance(x, ast.Subscript) and isinstance(x.slice, ast.Constant) and isinstance(x.slice.value, str)
               for x in ast.walk(test))


def nothing_test(test):
    """True when an if test asks whether something is empty or missing."""
    if isinstance(test, ast.UnaryOp) and isinstance(test.op, ast.Not):
        return True
    if isinstance(test, ast.BoolOp):
        return any(nothing_test(v) for v in test.values)
    if isinstance(test, ast.Compare) and len(test.ops) == 1:
        right = test.comparators[0]
        if isinstance(right, ast.Constant) and right.value in (0, None, "", b""):
            return isinstance(test.ops[0], (ast.Eq, ast.Is, ast.LtE, ast.Lt))
    return False


def returns(body):
    return bool(body) and isinstance(body[-1], ast.Return)


def empty_guards(fn):
    """(if node, the statements after it to the function's end) for each
    nothing-test guard that returns."""
    out = []

    def visit(stmts, tail):
        for i, st in enumerate(stmts):
            after = list(stmts[i + 1:]) + tail
            if isinstance(st, ast.If) and returns(st.body) and nothing_test(st.test):
                out.append((st, after))
            if isinstance(st, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda)):
                continue
            for field in ("body", "orelse", "finalbody"):
                sub = getattr(st, field, None)
                if isinstance(sub, list) and sub and isinstance(sub[0], ast.stmt):
                    visit(sub, after)
    visit(fn.body, [])
    return out


def short(node, n=70):
    try:
        s = " ".join(ast.unparse(node).split())
    except (AttributeError, ValueError):
        return ""
    return s if len(s) <= n else s[:n - 3] + "..."


class Module:
    def __init__(self, rel, tree, ran, stmts):
        self.rel, self.tree, self.ran, self.stmts = rel, tree, ran, stmts
        self.funcs = [n for n in ast.walk(tree) if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))]

    def count(self, lines):
        return len(lines & self.stmts) if self.stmts else len(lines)

    def body_lines(self, fn):
        return stmt_lines(fn.body) - {fn.lineno}

    def fn_ran(self, fn):
        return bool(self.body_lines(fn) & self.ran)


def owner(funcs, line):
    """The innermost function holding line, or None."""
    best = None
    for f in funcs:
        if f.lineno <= line <= (f.end_lineno or f.lineno) and (best is None or f.lineno > best.lineno):
            best = f
    return best


def strings_in(nodes):
    return [x.value for n in nodes for x in ast.walk(n) if isinstance(x, ast.Constant) and isinstance(x.value, str)]


def source_of(mod, fn, block, expr, names_map):
    """The SQL tables a block's rows come from, when the code shows them, else ""."""
    if fn is None:
        return ""
    used = {x.id for x in ast.walk(expr) if isinstance(x, ast.Name)}
    pool, called = [], set()
    for st in ast.walk(fn):
        if isinstance(st, ast.stmt) and st.lineno >= block.lineno:
            continue
        if isinstance(st, (ast.Assign, ast.AnnAssign, ast.AugAssign)):
            targets = st.targets if isinstance(st, ast.Assign) else [st.target]
            if any(isinstance(x, ast.Name) and x.id in used for t in targets for x in ast.walk(t)):
                pool.append(st)
                called |= call_names([st.value])
        elif isinstance(st, ast.Expr) and isinstance(st.value, ast.Call):
            # cursor.execute("SELECT ...") on a name the loop reads
            f = st.value.func
            if isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name) and f.value.id in used:
                pool.append(st)
                called |= call_names([st.value])
    texts = strings_in(pool + [expr])
    for name in sorted(called):
        for m, f in names_map.get(name, []):
            if m is mod:
                texts += strings_in(f.body)
    tables = []
    for t in texts:
        # A schema check, as sqlite_master ... name='message_add_on', names
        # the table it looks for.
        for x in re.findall(r"\bname\s*=\s*'([A-Za-z_]\w*)'", t) if "sqlite_master" in t else []:
            if x not in tables:
                tables.append(x)
        if "sqlite_master" in t:
            continue
        if re.search(r"\bSELECT\b", t, re.I):
            for x in TABLE.findall(t):
                if x.lower() not in {"select", "where"} and x not in tables:
                    tables.append(x)
    return ("rows of " + ", ".join(tables[:6])) if tables else ""


def scan(root, which="all", minimum=3):
    root = os.path.abspath(root)
    reps = reports(root, which)
    ran, stmts = collections.defaultdict(set), collections.defaultdict(set)
    per_test = []
    for rep in reps:
        got = read_report(rep, root)
        t = test_reach(rep)
        for p, (r, s) in got.items():
            ran[p] |= r
            stmts[p] |= s
        if t:
            per_test.append((t, got))
    mods = {}
    for rel in sorted(ran):
        if not sut_file(rel):
            continue
        try:
            with open(os.path.join(root, rel), encoding="utf-8") as f:
                tree = ast.parse(f.read())
        except (OSError, SyntaxError, ValueError):
            continue
        mods[rel] = Module(rel, tree, ran[rel], stmts[rel])
    names_map = collections.defaultdict(list)
    for m in mods.values():
        for f in m.funcs:
            names_map[f.name].append((m, f))

    def resolve(mod, name):
        here = [(m, f) for m, f in names_map.get(name, []) if m is mod]
        if here:
            return here
        there = names_map.get(name, [])
        return there if len(there) == 1 else []

    def reach(mod, nodes):
        """Never-run functions the nodes call, followed through their calls."""
        seen, todo = {}, [(mod, n) for n in call_names(nodes)]
        while todo:
            m, name = todo.pop()
            for m2, f in resolve(m, name):
                key = (m2.rel, f.lineno)
                if key in seen or m2.fn_ran(f):
                    continue
                seen[key] = (m2, f)
                todo += [(m2, n) for n in call_names(f.body)]
        return seen

    rows = []

    def add(m, rel, node, kind, body_nodes):
        body = stmt_lines(body_nodes)
        if not body or body & m.ran:
            return
        own = m.count(body)
        fns = reach(m, body_nodes)
        weight = own + sum(m2.count(m2.body_lines(f)) for m2, f in fns.values())
        if weight < minimum:
            return
        fn = owner(m.funcs, node.lineno)
        expr = node.iter if isinstance(node, (ast.For, ast.AsyncFor)) else node.test
        src = ("" if kind == "rows" else source_of(m, fn, node, expr, names_map)) or short(expr)
        tests = sorted({t for t, got in per_test if node.lineno in got.get(rel, (set(), set()))[0]})
        rows.append({
            "file": rel, "lo": min(body), "hi": max((x.end_lineno or x.lineno) for x in body_nodes),
            "kind": kind, "function": fn.name if fn else "<module>", "weight": weight, "own": own,
            "reaches": sorted(f.name for _, f in fns.values()),
            "source": src, "tests": tests, "keys": set(fns),
        })

    for rel, m in mods.items():
        for fn in m.funcs:
            # A guard on the caller's own argument, as `if not filter:`,
            # is an option the tests didn't pass, not a data gap.
            params = {a.arg for a in fn.args.args + fn.args.kwonlyargs + fn.args.posonlyargs}
            for node, after in empty_guards(fn):
                names = {x.id for x in ast.walk(node.test) if isinstance(x, ast.Name)}
                if names and names <= params:
                    continue
                if node.lineno in m.ran and stmt_lines(node.body) & m.ran:
                    add(m, rel, node, "empty", after)
        for node in ast.walk(m.tree):
            if isinstance(node, (ast.For, ast.AsyncFor, ast.While)):
                kind = "loop"
            elif isinstance(node, ast.If) and reads_row(node.test):
                kind = "rows"
            else:
                continue
            if node.lineno in m.ran:
                add(m, rel, node, kind, node.body)
    rows.sort(key=lambda r: (-r["weight"], r["file"], r["lo"]))
    return rows, len(reps), mods


def fixtures(root, tests):
    """harness/support packages the given tests import, by folder name."""
    sup = os.path.join(root, "harness", "support")
    try:
        pkgs = sorted(d for d in os.listdir(sup) if os.path.isdir(os.path.join(sup, d)) and not d.startswith((".", "_")))
    except OSError:
        return []
    out = []
    for f in sorted({t.split("::")[0] for t in tests}):
        try:
            with open(os.path.join(root, f), encoding="utf-8") as h:
                src = h.read()
        except OSError:
            continue
        for p in pkgs:
            if f"harness/support/{p}" not in out and re.search(rf"^\s*(from|import)\s+{re.escape(p)}\b", src, re.M):
                out.append(f"harness/support/{p}")
    return out


def cmd_scan(root, which, minimum):
    rows, nrep, mods = scan(root, which, minimum)
    if not nrep:
        print(f"# no coverage reports ({which})")
        return 0
    distinct, seen_fn = 0, set()
    for r in rows:
        distinct += r["own"]
        for k in r["keys"] - seen_fn:
            m = mods[k[0]]
            f = next(f for f in m.funcs if f.lineno == k[1])
            distinct += m.count(m.body_lines(f))
        seen_fn |= r["keys"]
    files = len({r["file"] for r in rows})
    print(f"# {len(rows)} starved block{'' if len(rows) == 1 else 's'} behind {distinct} statements "
          f"in {files} file{'' if files == 1 else 's'}, from {nrep} report{'' if nrep == 1 else 's'} ({which})")
    print("# rank\tfile\tlo\thi\tkind\tfunction\tweight\town\treaches\tsource\tfixtures\ttests")
    for i, r in enumerate(rows, 1):
        print("\t".join(str(x) for x in (
            i, r["file"], r["lo"], r["hi"], r["kind"], r["function"], r["weight"], r["own"],
            ",".join(r["reaches"]) or "-", r["source"].replace("\t", " ") or "-",
            ",".join(fixtures(root, r["tests"])) or "-", len(r["tests"]))))
    return 0


def risk_files(root):
    """sut files on stakes.md's RISK line, with folders expanded to their .py files."""
    try:
        with open(os.path.join(root, ".framer", "recon", "stakes.md"), encoding="utf-8") as f:
            line = next((l for l in f if l.startswith("RISK:")), "")
    except OSError:
        line = ""
    out = []
    for p in (x.strip() for x in line[5:].split(",")):
        if not p:
            continue
        full = os.path.join(root, p)
        if os.path.isdir(full):
            out += sorted(os.path.relpath(x, root) for x in glob.glob(os.path.join(full, "**", "*.py"), recursive=True))
        elif p.endswith(".py"):
            out.append(p)
    return [p for p in out if sut_file(p)]


def shapes(root, files=None):
    root = os.path.abspath(root)
    files = files or risk_files(root)
    if not files:
        files = sorted(os.path.relpath(x, root) for x in glob.glob(os.path.join(root, "sut", "**", "*.py"), recursive=True))
        files = [p for p in files if sut_file(p)]
    ran, have = collections.defaultdict(set), False
    for rep in reports(root, "recon"):
        for p, (r, _) in read_report(rep, root).items():
            ran[p] |= r
            have = True
    mods = {}
    for rel in sorted(set(files)):
        try:
            with open(os.path.join(root, rel), encoding="utf-8") as f:
                mods[rel] = Module(rel, ast.parse(f.read()), ran.get(rel, set()), set())
        except (OSError, SyntaxError, ValueError):
            continue
    names_map = collections.defaultdict(list)
    sites = collections.defaultdict(list)
    for m in mods.values():
        for f in m.funcs:
            names_map[f.name].append((m, f))
        for x in ast.walk(m.tree):
            if isinstance(x, ast.Call):
                n = x.func.id if isinstance(x.func, ast.Name) else x.func.attr if isinstance(x.func, ast.Attribute) else None
                if n:
                    sites[n].append((m.rel, x.lineno))

    def only_from(m, lo, hi):
        """Statements of functions every call to which sits in lo..hi or in one already counted."""
        spans, total, grew = [(m.rel, lo, hi)], 0, True
        counted = set()
        while grew:
            grew = False
            for name, (m2, f) in ((n, mf) for n, lst in names_map.items() for mf in lst):
                key = (m2.rel, f.lineno)
                if key in counted or not sites.get(name):
                    continue
                if all(any(r == sr and a <= ln <= b for sr, a, b in spans) for r, ln in sites[name]):
                    counted.add(key)
                    spans.append((m2.rel, f.lineno, f.end_lineno or f.lineno))
                    total += len(m2.body_lines(f))
                    grew = True
        return total

    rows = []
    for rel, m in mods.items():
        for fn in m.funcs:
            params = {a.arg for a in fn.args.args + fn.args.kwonlyargs + fn.args.posonlyargs}
            for node, after in empty_guards(fn):
                names = {x.id for x in ast.walk(node.test) if isinstance(x, ast.Name)}
                if names and names <= params or owner(m.funcs, node.lineno) is not fn:
                    continue
                src = source_of(m, fn, node, node.test, names_map)
                if src and after:
                    rows.append((rel, node, "empty", fn, after, src))
        for node in ast.walk(m.tree):
            fn = owner(m.funcs, node.lineno) if isinstance(node, ast.stmt) else None
            if isinstance(node, (ast.For, ast.AsyncFor, ast.While)):
                expr = node.iter if isinstance(node, (ast.For, ast.AsyncFor)) else node.test
                src = source_of(m, fn, node, expr, names_map)
                if src:
                    rows.append((rel, node, "loop", fn, node.body, src))
            elif isinstance(node, ast.If) and reads_row(node.test):
                rows.append((rel, node, "rows", fn, node.body, short(node.test)))
    out = []
    for rel, node, kind, fn, body, src in rows:
        m = mods[rel]
        lines = stmt_lines(body)
        lo, hi = min(lines), max((x.end_lineno or x.lineno) for x in body)
        n = len(lines) + only_from(m, lo, hi)
        run = "-" if not have else ("yes" if lines & m.ran else "no")
        out.append((rel, lo, hi, kind, fn.name if fn else "<module>", n, src, run))
    out.sort(key=lambda r: (r[0], r[1], -r[2]))
    # A block inside another one listed adds no new kind of data for a
    # builder, and one under STARVED_MIN statements adds little.
    keep, floor = [], int(os.environ.get("STARVED_MIN") or 3)
    for r in out:
        if r[5] < floor or any(k[0] == r[0] and k[1] <= r[1] and r[2] <= k[2] and k[3] != "empty" for k in keep):
            continue
        keep.append(r)
    return keep, have


def cmd_shapes(root, files):
    rows, have = shapes(root, files)
    nfiles = len({r[0] for r in rows})
    unrun = sum(1 for r in rows if r[7] == "no")
    print(f"# {len(rows)} data shape{'' if len(rows) == 1 else 's'} in {nfiles} file{'' if nfiles == 1 else 's'}"
          + (f", {unrun} not run by the SUT's own suite" if have else ", no recon coverage report"))
    print("# file\tlo\thi\tkind\tfunction\tstatements\tsource\trun")
    for r in rows:
        print("\t".join(str(x).replace("\t", " ") for x in r))
    return 0


def main(argv):
    if len(argv) >= 2 and argv[0] == "shapes":
        return cmd_shapes(argv[1], argv[2:])
    if len(argv) < 2 or argv[0] != "scan":
        print(USAGE, file=sys.stderr)
        return 2
    root, which, minimum = argv[1], "all", int(os.environ.get("STARVED_MIN") or 3)
    rest = argv[2:]
    while rest:
        if rest[0] == "--from" and len(rest) > 1 and rest[1] in ("all", "recon", "harness"):
            which, rest = rest[1], rest[2:]
        elif rest[0] == "--min" and len(rest) > 1 and rest[1].isdigit():
            minimum, rest = int(rest[1]), rest[2:]
        else:
            print(USAGE, file=sys.stderr)
            return 2
    return cmd_scan(root, which, minimum)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
