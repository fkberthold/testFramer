"""Marks each arm of a function's outline taken, not taken or never reached, and pins mutants to arms.

explore.py calls attach() with outline.py's decisions, the file's coverage
on each side and its mutants. The result goes into the function's
"outline" in a group chunk (TREE.md, "Branch outline").

An arm's state on one side comes from its own statement lines first: any
line run means taken, every line missed means not taken. An arm with no
lines of its own (an implicit else, a loop's exit, a body on the test's
own line) reads the branch counts on its test line, which every connector
fills: coverage.py arcs, LCOV BRDA, JaCoCo and Cobertura counters. A
decision whose header never ran leaves every arm never reached. What
neither source settles is unknown, never a guess.
"""
import copy

SIDES = ("before", "harness", "after")


class Side:
    def __init__(self, cov):
        self.cov = cov
        if cov:
            hit = cov["lines"]["hit"]
            self.hit = set(hit) if hit is not None else None
            self.miss = set(cov["lines"]["miss"])
            self.br = cov.get("branches") or {}

    def line(self, n):
        """'hit', 'miss' or None when n isn't a statement the report names."""
        if n in self.miss:
            return "miss"
        if self.hit is None:
            return None
        return "hit" if n in self.hit else None


def first_known(side, lines):
    for n in lines:
        s = side.line(n)
        if s:
            return s
    return None


def decision_state(side, d):
    s = first_known(side, range(d["line"], d["head"] + 1))
    if s is None:
        lines = [n for a in d["arms"] for n in a["stmts"]]
        if any(side.line(n) == "hit" for n in lines):
            s = "hit"
        elif lines and all(side.line(n) == "miss" for n in lines):
            s = "miss"
    return {"hit": "ran", "miss": "never-ran"}.get(s, "unknown")


def own_lines(d, a):
    head = set(range(d["line"], d["head"] + 1)) | {a["test"], a["at"]}
    return [n for n in a["stmts"] if n not in head]


def by_lines(side, d, a):
    known = [side.line(n) for n in own_lines(d, a)]
    known = [k for k in known if k]
    if "hit" in known:
        return "taken"
    if known:
        return "not-taken"
    return None


def by_branches(side, d, a, decided):
    if a["test"] is None:
        return "unknown"
    b = side.br.get(str(a["test"]))
    if not b:
        return "unknown"
    if b["covered"] >= b["total"]:
        return "taken"
    if b["covered"] == 0:
        return "not-taken"
    same = [x for x in d["arms"] if x["test"] == a["test"]]
    k_not = sum(1 for x in same if x is not a and decided.get(id(x)) == "not-taken")
    undecided = sum(1 for x in same if decided.get(id(x)) is None)
    # The test's false way out may be the next clause's own test line (an elif).
    later = [x for x in d["arms"][d["arms"].index(a) + 1:] if x["test"] not in (None, a["test"])]
    if later and side.line(later[0]["test"]) == "miss":
        k_not += 1
    rem = (b["total"] - b["covered"]) - k_not
    if rem <= 0:
        return "taken"
    if rem >= undecided:
        return "not-taken"
    return "unknown"


def mark(d, sides):
    """Fill state on a decision and its arms, on every side, then recurse."""
    d["state"] = {}
    for a in d["arms"]:
        a["state"] = {}
        a["via"] = "lines" if own_lines(d, a) else ("branches" if a["test"] is not None else None)
    for s in SIDES:
        side = sides[s]
        if not side.cov:
            d["state"][s] = None
            for a in d["arms"]:
                a["state"][s] = None
            continue
        ds = decision_state(side, d)
        d["state"][s] = ds
        decided = {}
        for a in d["arms"]:
            decided[id(a)] = by_lines(side, d, a)
        for a in d["arms"]:
            if ds == "never-ran":
                a["state"][s] = "unreached"
            elif decided[id(a)]:
                a["state"][s] = decided[id(a)]
            elif ds == "ran":
                a["state"][s] = by_branches(side, d, a, decided)
            else:
                a["state"][s] = "unknown"
    for a in d["arms"]:
        for c in a["decisions"]:
            mark(c, sides)


def pin(ln, mid, decisions):
    """Put mutant mid on the innermost decision or arm that holds line ln. False when none does."""
    for d in decisions:
        if not d["line"] <= ln <= d["end"]:
            continue
        if ln <= d["head"]:
            d["mutants"].append(mid)
            return True
        for a in d["arms"]:
            if not a["implicit"] and a["line"] <= ln <= a["end"]:
                if not pin(ln, mid, a["decisions"]):
                    a["mutants"].append(mid)
                return True
        d["mutants"].append(mid)
        return True
    return False


def clean(d):
    """The tree's form of a decision: no working fields."""
    return {"kind": d["kind"], "line": d["line"], "end": d["end"], "head": d["head"], "text": d["text"],
            "weak": d["weak"], "state": d["state"], "mutants": d["mutants"],
            "arms": [{"label": a["label"], "at": a["at"], "line": a["line"], "end": a["end"],
                      "implicit": a["implicit"], "via": a["via"], "state": a["state"], "mutants": a["mutants"],
                      "decisions": [clean(c) for c in a["decisions"]]} for a in d["arms"]]}


def prep(d):
    d["mutants"] = []
    for a in d["arms"]:
        a["mutants"] = []
        for c in a["decisions"]:
            prep(c)


def match(fn, ofns):
    """The outline function for a report function: same first line, else the tightest one around it."""
    for o in ofns:
        if fn["line"] in (o["line"], o["from"]):
            return o
    around = [o for o in ofns if o["from"] <= fn["line"] <= o["end"]]
    return min(around, key=lambda o: o["end"] - o["from"]) if around else None


def attach(functions, ofns, coverage, mutants):
    """Set "outline" on each function node. ofns is outline.py's list for the file, or None."""
    sides = {s: Side(coverage.get(s)) for s in SIDES}
    for fn in functions:
        o = match(fn, ofns) if ofns is not None else None
        if o is None:
            fn["outline"] = None
            continue
        ds = copy.deepcopy(o["decisions"])
        for d in ds:
            prep(d)
            mark(d, sides)
        loose = []
        lo, hi = min(fn["line"], o["from"]), max(fn["end"], o["end"])
        inner = [g for g in functions if g is not fn and lo <= g["line"] and g["end"] <= hi
                 and (g["line"], g["end"]) != (fn["line"], fn["end"])]
        for m in mutants:
            if not lo <= m["line"] <= hi or any(g["line"] <= m["line"] <= g["end"] for g in inner):
                continue
            if not pin(m["line"], m["id"], ds):
                loose.append(m["id"])
        fn["outline"] = {"decisions": [clean(d) for d in ds], "mutants": loose}
    return functions
