#!/usr/bin/env python3
"""Which recon mutants a per-merge mutation job should run, from what each merge's tests ran.

usage: mutfuncs.py due ROOT merge|wrap
       mutfuncs.py overlay ROOT
       mutfuncs.py reach ROOT COVERS_DIR...
       mutfuncs.py blind ROOT

In run 10 the e2e tests reached all 11 SUT files at import, so each of 10
per-merge jobs queued all 5687 mutants and none finished
(testFramer-own.181). A mutmut mutant lives inside one function, and a
mutation on a line that never runs can't change a result. So a merge reaches
a mutant when its tests ran the mutant's line, or entered its function when
the line isn't a statement coverage.py tracks (a continuation line). The
merge's per-test coverage reports are mutinc.sh's inc/covers/<bead>/covers.
A merge with no report data, or a report with no functions table (an older
coverage.py, or lcov without FNDA lines), reaches every mutant in each file
it reached, and a merge reached as `*` reaches all of them.

due prints the ids a job runs, in recon's queue order (before/ran.txt). It
leaves out every mutant that is dead: killed before (the after score is the
union of before and the harness), killed in inc/state.tsv, or killed in a
gate kill check on a merged bead. merge prints each live mutant a merge
reached and that never ran, then each one a merge reached since its last
run, and each live one a job ran while a merged test was left out
(inc/partial.tsv, testFramer-own.206). It leaves out the ones every score leaves out: argparse help text and
dest, and survivors triage calls wording-only or likely equivalent. In run
10's replay a reached mutant took about 1 s, and setup_argument_parser
alone held about 700. wrap prints merge's list, then each live mutant no
merge reached and none ran, which can only read not-reached or no-tests,
then the left-out ones.

overlay prints id and status for each recon mutant inc/state.tsv has no row
for and that is known without a run: killed-before when the SUT's tests
killed it, killed when a merged bead's kill check did, and not-reached when
no merged test ran it. mutinc.sh's publish adds
these to gain/mutants-harness.tsv, so the after score counts every mutant,
not only those a job reached.

blind prints each live recon mutant reached by a merge whose tests include
one the mutation tool can't run (inc/blind.tsv, testFramer-own.227). No
mutation run had that test, so a survived status is only a floor, and
gain.md counts the mutant in the after score's range. A merge's tests are
mutinc.sh's inc/tests-<bead>.tsv.

reach prints file, kind and value for what the reports under COVERS_DIRs
ran: kind L for an executed line, S for a statement line, F for an entered
function, and * when the file's report has neither.
"""
import glob
import importlib.util
import json
import os
import re
import sys

DEAD = ("killed", "timeout", "segfault")
MUTMUT = re.compile(r"\.x(?:_(?P<f>[^.ǁ]+)|ǁ(?P<c>[^.ǁ]+)ǁ(?P<m>[^.ǁ]+))__mutmut_\d+$")


def qualname(mid):
    """Class.method or function for a mutmut id, else ""."""
    m = MUTMUT.search(mid)
    if not m:
        return ""
    return m.group("f") or f"{m.group('c')}.{m.group('m')}"


def norm_path(p, root):
    root = root.rstrip("/") + "/"
    if os.path.isabs(p):
        return p[len(root):] if p.startswith(root) else p
    return p if os.path.exists(os.path.join(root, p)) else "sut/" + p


def tsv(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [line.rstrip("\n").split("\t") for line in f if line.strip() and not line.startswith("#")]
    except OSError:
        return []


class Reach:
    """What one merge's tests ran: executed lines, statement lines, entered
    functions, and whole files."""

    def __init__(self):
        self.lines, self.stmts, self.funcs, self.whole = set(), set(), set(), set()

    def add_report(self, path, root):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        if text.lstrip().startswith("{"):
            for p, v in json.loads(text).get("files", {}).items():
                ex = v.get("executed_lines") or []
                if not ex:
                    continue
                p = norm_path(p, root)
                fs = v.get("functions")
                if fs is None:
                    self.whole.add(p)
                    continue
                self.lines.update((p, n) for n in ex)
                self.stmts.update((p, n) for n in ex + (v.get("missing_lines") or []))
                self.funcs.update((p, k) for k, fv in fs.items() if k and fv.get("executed_lines"))
            return
        cur, fnda, da = None, False, False
        for line in text.split("\n"):
            if line.startswith("SF:"):
                cur, fnda, da = norm_path(line[3:].strip(), root), False, False
            elif cur and line.startswith("FNDA:"):
                fnda = True
                hits, _, name = line[5:].partition(",")
                if int(hits or 0) > 0:
                    self.funcs.add((cur, name.strip()))
            elif cur and line.startswith("DA:"):
                n, hits = line[3:].split(",")[:2]
                self.stmts.add((cur, int(n)))
                if int(hits or 0) > 0:
                    da = True
                    self.lines.add((cur, int(n)))
            elif cur and line.startswith("end_of_record"):
                if da and not fnda:
                    self.whole.add(cur)
                cur = None

    def empty(self):
        return not (self.lines or self.whole)

    def hits(self, f, line, q):
        if f in self.whole:
            return True
        if line is None:
            return any(p == f for p, _ in self.lines)
        if (f, line) in self.lines:
            return True
        if (f, line) in self.stmts:
            return False
        if q:
            return (f, q) in self.funcs
        return any(p == f for p, _ in self.lines)


def load_reach(root, dirs):
    r = Reach()
    for d in dirs:
        for rep in sorted(glob.glob(os.path.join(d, "*.json")) + glob.glob(os.path.join(d, "*.info"))):
            try:
                r.add_report(rep, root)
            except (OSError, ValueError):
                continue
    return r


class State:
    def __init__(self, root):
        fr = os.path.join(root, ".framer")
        mut = os.path.join(fr, "logs", "mutation")
        inc = os.path.join(mut, "inc")
        self.order = [r[0] for r in tsv(os.path.join(mut, "before", "ran.txt"))]
        self.before = {}
        for r in tsv(os.path.join(fr, "gain", "mutants-before.tsv")):
            if len(r) >= 4:
                self.before[r[0]] = (r[1], int(r[2]) if r[2].isdigit() else None, r[3], r)
        self.state = {r[0]: (r[3], int(r[6]) if r[6].isdigit() else 0) for r in tsv(os.path.join(inc, "state.tsv")) if len(r) >= 7}
        # Ran while a merged test was left out (mutprep.py partial-fold).
        self.partial = {r[0] for r in tsv(os.path.join(inc, "partial.tsv")) if r and r[0]}
        merges = [r for r in tsv(os.path.join(inc, "merges.tsv")) if len(r) >= 5 and r[0].isdigit()]
        merged = {r[2] for r in merges}
        self.gate = {r[0] for r in tsv(os.path.join(fr, "gain", "survivor-kills.tsv"))
                     if len(r) >= 6 and r[3] != "-" and r[5] == "killed" and r[2] in merged}
        # (seq, kind, data): kind all, files (a set) or reach (a Reach).
        self.merges = []
        # Merges whose tests include one the mutation tool can't run.
        blind = {tuple(r[:2]) for r in tsv(os.path.join(inc, "blind.tsv")) if len(r) >= 2}
        self.blind = set()
        for r in merges:
            k, bead, files = int(r[0]), r[2], r[4]
            if blind and any(tuple(t[:2]) in blind for t in tsv(os.path.join(inc, f"tests-{bead}.tsv"))):
                self.blind.add(k)
            if files == "-":
                continue
            if files == "*":
                self.merges.append((k, "all", None))
                continue
            rc = load_reach(root, [os.path.join(inc, "covers", bead, "covers")])
            if rc.empty():
                self.merges.append((k, "files", set(files.split(","))))
            else:
                self.merges.append((k, "reach", rc))

        self.low = set()
        try:
            spec = importlib.util.spec_from_file_location("framer_mutants", os.path.join(os.path.dirname(os.path.abspath(__file__)), "mutants.py"))
            mu = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mu)
            self.low = mu.parser_out(root, [b[3] for b in self.before.values()])
            for name in ("survivors-before.tsv", "survivors-after.tsv"):
                self.low |= mu.left_out(tsv(os.path.join(fr, "gain", name)))
        except (OSError, ImportError, AttributeError, SyntaxError):
            pass

    def dead(self, mid):
        b = self.before.get(mid)
        return (b and b[2] in DEAD) or self.state.get(mid, ("", 0))[0] in DEAD or mid in self.gate

    def reached_by(self, mid):
        """Each merge seq that reached mid, latest first."""
        f, line, _, _ = self.before[mid]
        q = qualname(mid)
        for k, kind, data in reversed(self.merges):
            if kind == "all" or (kind == "files" and f in data) or (kind == "reach" and data.hits(f, line, q)):
                yield k

    def last(self, mid):
        """The latest merge seq that reached mid, or 0."""
        return next(self.reached_by(mid), 0)

    def blind_ids(self):
        if not self.blind:
            return
        for mid in self.order:
            if mid in self.before and not self.dead(mid) and any(k in self.blind for k in self.reached_by(mid)):
                yield mid

    def due(self, mode):
        new, again, later, low = [], [], [], []
        for mid in self.order:
            if mid not in self.before or self.dead(mid):
                continue
            t = self.last(mid)
            if mid in self.partial and mid in self.state:
                due = True
            elif mid in self.state:
                due = t > self.state[mid][1]
            else:
                due = t > 0 or mode == "wrap"
            if not due:
                continue
            if mid in self.low:
                low.append(mid)
            elif mid in self.state:
                again.append(mid)
            elif t > 0:
                new.append(mid)
            else:
                later.append(mid)
        return new + again + (later + low if mode == "wrap" else [])

    def overlay(self):
        for mid in self.order:
            if mid not in self.before or mid in self.state:
                continue
            if self.before[mid][2] in DEAD:
                yield mid, "killed-before"
            elif mid in self.gate:
                yield mid, "killed"
            elif self.last(mid) == 0:
                yield mid, "not-reached"


def main(argv):
    if len(argv) == 4 and argv[1] == "due" and argv[3] in ("merge", "wrap"):
        for mid in State(argv[2]).due(argv[3]):
            print(mid)
        return 0
    if len(argv) == 3 and argv[1] == "overlay":
        for mid, st in State(argv[2]).overlay():
            print(f"{mid}\t{st}")
        return 0
    if len(argv) == 3 and argv[1] == "blind":
        for mid in State(argv[2]).blind_ids():
            print(mid)
        return 0
    if len(argv) >= 4 and argv[1] == "reach":
        r = load_reach(argv[2], argv[3:])
        for p in sorted(r.whole):
            print(f"{p}\t*\t")
        for kind, s in (("L", r.lines), ("S", r.stmts), ("F", r.funcs)):
            for p, v in sorted(s, key=lambda x: (x[0], str(x[1]))):
                print(f"{p}\t{kind}\t{v}")
        return 0
    print("\n".join(__doc__.split("\n")[2:6]), file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        rc = main(sys.argv)
        sys.stdout.flush()
        sys.exit(rc)
    except BrokenPipeError:
        # A reader such as head took what it needed.
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(0)
