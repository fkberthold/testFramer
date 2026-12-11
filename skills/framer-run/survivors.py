#!/usr/bin/env python3
"""Turn surviving mutants into reserve beads when the reserve runs dry (testFramer-own.122).

usage: survivors.py pick ROOT BEADS_JSON N ESTIMATE T OUTDIR [MUTANT]
       survivors.py next ROOT BEADS_JSON N
       survivors.py report ROOT BEADS_JSON
       survivors.py audit ROOT [REF]
       survivors.py resolve ROOT REF

The survivors come from .framer/gain/survivors-before.tsv, plus any
survivors-after.tsv adds once wrap's mutation run writes it, as mutants.sh
triage wrote them: id, file, line, change, class, equivalent, why. BEADS_JSON is
`bd list --all --limit 0 --json`.

A wording-only survivor, or one flagged likely equivalent, is accepted with
its reason in .framer/gain/survivors-accepted.tsv and never becomes a bead.
A behavior or documented-message survivor is a candidate unless a bead
already names it on a Driver line or a kill already took it: a row of
gain/survivor-kills.tsv from a merged bead, wrap's logs/trace/kills.tsv, or
a killed row of gain/mutants-harness.tsv. Candidates rank by the stake of
their function before their place in the file (testFramer-own.139). Setup
code (a parser, logger or config builder) goes last. Then a file on
stakes.md's RISK line comes first. Then a function that guards input or
moves data (validate, handle, merge, write and the like) or that stakes.md
or expectations.md names. Then each function's first pick before any
second, then hotspot rank, behavior ahead of documented-message, a
meaningful kind ahead of the rest, then file and line. On run 8's survivors
the top 5 are a logic flip in validate_args and 4 negate or boundary flips
in the incremental merge, where line order gave 5 argparse lines.

A kill counts from every source that says main kills the mutant: a killed
row of gain/mutants-harness.tsv (mutinc.sh writes it as each batch ends), a
kill trace in logs/mutation/inc/kills/kills.tsv, an `old` row of a gate kill
check's logs/kill/<bead>.kills (a test already on main killed it), and a
`new` row there once its bead has merged. In run 10 the per-merge run kept
no rows, and two refills named validate_args mutants main already killed
(testFramer-own.185).

Untested code in a risk module is a candidate too: a no-tests mutant that no
merged harness test reaches (mutants-harness.tsv says not-reached or
no-tests, or with no row, no per-test coverage reaches its file), in a file
on the RISK line or in the hotspots, outside setup code. A file with a larger
share of its mutants unreached comes first. Its bead tests what
the function decides, as a characterization unless an entry backs it, and
the kill check runs its mutants as it does a survivor's. Each untested
function comes right after a survivor function's first candidate, so a
refill of 2 makes one of each. With the steer below, untested functions all
come first. In run 10 android_handler's 2134 no-tests mutants were never a
candidate, and workers sat idle from T+29.

An untested function needs no mutant (testFramer-own.194). Run 10's
sample held no ios_handler mutant, so iOS never came up, though no test ran
it. A function in a RISK module or one stakes.md or the cut names, with no
body line run under the SUT suite's coverage at recon or any merged
harness test's, is a candidate with id hole:FILE:LO-HI. Its bead's Driver
is "hole FILE:LO-HI", and with no entry backing it a char entry and an
intent question with a Level go to OUTDIR/picks.md, as framer-plan asks
(.171). Untested files take turns, so one file can't hold every refill.

A fixture gap comes first (testFramer-28x). starved.py lists blocks whose
guard ran and whose body never did. Those of STARVED_REFILL_MIN (10)
statements or more, behind a harness/support fixture the reaching tests
import, group by fixture, up to SURVIVOR_GROUP each. A group makes one
"Fixture gap" bead labeled starved, in the layer most reaching tests use.
Its Driver names each block as "hole FILE:LO-HI", and its Files hold the
new test and the fixture's folder, so no second bead edits that fixture
while one is open. next lists each group's first block before any other
candidate.

pick drafts up to N reserve beads, ranks 1 to N, in OUTDIR/graph.json for
bd create --graph, with OUTDIR/entries.md holding any expectation entries
they need and OUTDIR/log.txt one "from survivor <id>: <behavior>" line each.
Each bead's Oracle is the best entry that backs its line: one whose
Message: names the line or its message, one whose Source: is the doc the
triage matched, or one whose Source: is the line itself. With none, a
documented message gets a new doc entry citing the doc and the message, and
anything else a new char entry, so the test is Kind characterization. Each
draft must pass provenance.py's own rules. It prints the count drafted.

next prints the next N candidates, id TAB file, best first.

With MUTANT, pick drafts a bead for that mutant alone, a survivor or an
untested one in any file, for an Ask panel proposal.

report prints one row per survivor: id, file, line, change, class, state,
bead, reason. State is test-killed, test-survived, test-open, accepted,
killed or left. A first line "# " carries the counts. Still survive is
every row not killed or accepted: left, test-open and test-survived. It
is gain.md's "Survivors after the harness" count.

resolve prints the mutant ids a Driver's "survivor REF" names, one a line.
REF is a mutant id a survivors or mutants file holds, or a planner's
FILE:LINE or FILE:LINE-LINE, which gives each survivor on those lines.
FILE may drop leading folders. It exits 1 when REF names none
(testFramer-own.156).

audit holds every harness test on REF (default main) to the value bar, the
gate's pins-wording rule, and prints file, line, test, verdict and why,
after a "# " count line. Verdict is pins-wording or ok. It writes the same
to .framer/value-audit.tsv. PRESENT.md flags each pins-wording test.
"""
import collections
import glob
import importlib.util
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RANK = {"dict": 1, "doc": 2, "inv": 3, "char": 4}
MEANINGFUL = {"boundary", "logic", "negate", "return", "arith"}


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def mutants_mod():
    return load("framer_mutants", os.path.join(HERE, "..", "framer-recon", "mutants.py"))


def provenance_mod():
    return load("framer_provenance", os.path.join(HERE, "..", "framer-gate", "provenance.py"))


def tsv(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [l.rstrip("\n").split("\t") for l in f if l.strip() and not l.startswith("#")]
    except OSError:
        return []


def text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def survivors(fr):
    """Every survivor from before, then any the after run adds. A survivor the
    harness killed drops out of survivors-after.tsv, and kills() says so.

    Each row gets mutants.py's triage again against the source, so a file an
    older mutants.py wrote takes the current rules: argparse dest=None and
    --help text (testFramer-own.139), an exit code change as behavior (.169)
    and an argument the callee only logs as wording-only (.162). A why the
    mutation agent tagged [claude] is its own call and stays, and so does a
    row whose source isn't there to read."""
    out, seen = [], set()
    mu, root, srcs, cache, mk = None, os.path.dirname(os.path.abspath(fr)), {}, {}, None
    for name in ("survivors-before.tsv", "survivors-after.tsv"):
        for r in tsv(os.path.join(fr, "gain", name)):
            if len(r) < 7 or r[0] in seen:
                continue
            seen.add(r[0])
            if "[claude]" not in r[6]:
                mu = mu or mutants_mod()
                if mk is None:
                    mk = kinds(fr)
                if r[1] not in srcs:
                    try:
                        srcs[r[1]] = mu.read_lines(os.path.join(root, r[1]))
                    except OSError:
                        srcs[r[1]] = []
                if srcs[r[1]]:
                    klass, eq, why = mu.triage_row(root, r[1], r[2], r[3], mk.get(r[0], ""), srcs, cache)
                    r = r[:4] + [klass, "likely" if eq else "no", eq or why] + r[7:]
            out.append(r)
    return out


def field(desc, name):
    for line in (desc or "").split("\n"):
        if line.startswith(name + ":"):
            return line[len(name) + 1:].strip()
    return ""


def driver_mutants(desc):
    """Every mutant a Driver line names, as "survivor <id>" items. A grouped
    survivor bead names several (testFramer-own.162)."""
    return re.findall(r"(?:^|,)\s*survivor ([^\s,]+)(?=\s*(?:,|$))", field(desc, "Driver"))


def resolve(fr, ref):
    """Mutant ids for a Driver's survivor ref: the id itself, or each
    survivor at a file:line or file:line-line."""
    g = os.path.join(fr, "gain")
    rows = tsv(os.path.join(g, "survivors-before.tsv")) + tsv(os.path.join(g, "survivors-after.tsv"))
    known = {r[0] for r in rows}
    for name in ("mutants-before.tsv", "mutants-harness.tsv"):
        known.update(r[0] for r in tsv(os.path.join(g, name)))
    if ref in known:
        return [ref]
    m = re.fullmatch(r"(?:\./)?(.+?):(\d+)(?:-(\d+))?", ref)
    if not m:
        return []
    path, lo = m.group(1), int(m.group(2))
    hi = int(m.group(3) or lo)
    out = []
    for r in rows:
        if len(r) < 3 or not r[2].isdigit() or r[0] in out:
            continue
        if (r[1] == path or r[1].endswith("/" + path)) and lo <= int(r[2]) <= hi:
            out.append(r[0])
    return out


def cmd_resolve(root, ref):
    ids = resolve(os.path.join(root, ".framer"), ref)
    for i in ids:
        print(i)
    return 0 if ids else 1


def bead_of(beads):
    """{mutant id: the newest bead whose Driver names it}."""
    out = {}
    for b in sorted(beads, key=lambda b: b.get("created_at", "")):
        for mid in driver_mutants(b.get("description", "")):
            out[mid] = b
    return out


def kills(fr, beads):
    """{mutant id: (bead or "harness", test)} for each kill that counts.

    A kill-check row counts once its bead has merged. Wrap's measures count
    as the harness's.
    """
    status = {b["id"]: b.get("status") for b in beads}
    out = {}
    for r in tsv(os.path.join(fr, "gain", "survivor-kills.tsv")):
        if len(r) >= 6 and r[5] == "killed" and status.get(r[2]) == "closed":
            out.setdefault(r[0], (r[2], r[3]))
    for r in tsv(os.path.join(fr, "logs", "trace", "kills.tsv")):
        if len(r) >= 4 and r[0] != "mutant":
            out.setdefault(r[0], ("harness", f"{r[2]}::{r[3]}"))
    for r in tsv(os.path.join(fr, "gain", "mutants-harness.tsv")):
        if len(r) >= 4 and r[3] in ("killed", "timeout"):
            out.setdefault(r[0], ("harness", "the mutation run"))
    for r in tsv(os.path.join(fr, "logs", "mutation", "inc", "kills", "kills.tsv")):
        if len(r) >= 4 and r[0] != "mutant":
            out.setdefault(r[0], ("harness", f"{r[2]}::{r[3]}"))
    # The gate's kill check: "old" is a test already on main, "new" the
    # bead's own test, which counts once the bead merged. A JS test's name
    # holds spaces, so a row with tabs splits on them (testFramer-6w8.26).
    for path in sorted(glob.glob(os.path.join(fr, "logs", "kill", "*.kills"))):
        bead = os.path.basename(path)[:-len(".kills")]
        for line in text(path).split("\n"):
            w = line.split("\t") if "\t" in line else line.split()
            if len(w) >= 2 and (w[0] == "old" or (w[0] == "new" and status.get(bead) == "closed")):
                out.setdefault(w[1], ("harness" if w[0] == "old" else bead, w[3] if len(w) > 3 else "the kill check"))
    return out


def accepted_reason(r):
    if r[5] == "likely":
        return f"likely equivalent: {r[6]}"
    if r[4] == "wording-only":
        return f"wording-only: {r[6]}"
    return None


def risk_files(fr):
    for line in text(os.path.join(fr, "recon", "stakes.md")).split("\n"):
        if line.startswith("---"):
            break
        if line.startswith("RISK:"):
            return [p.strip() for p in line[5:].split(",") if p.strip()]
    return []


def hotspot_rank(fr):
    out = {}
    for r in tsv(os.path.join(fr, "recon", "hotspots.tsv")):
        if len(r) >= 2 and r[0].isdigit():
            out.setdefault(r[1], int(r[0]))
    return out


def under(f, p):
    return f == p or (p.endswith("/") and f.startswith(p))


# Setup code builds the parser, the logger or the config. A survivor there
# rarely changes what a user gets, and in run 8 the argparse block at the
# top of the top hotspot took all 12 survivor beads by line order.
SETUP = re.compile(r"(^|_)(setup|configure|banner|usage|repr|str|parser|logging|logger)(_|$)|arg(ument)?_?parser", re.I)
# Words in a function's name that say it guards input or moves a user's data.
STAKE = {"valid", "validate", "validation", "check", "verify", "handle", "handler", "process", "merge",
         "write", "save", "move", "copy", "export", "import", "encrypt", "decrypt", "load", "read",
         "parse", "extract", "convert", "delete", "remove", "store", "fetch", "query", "filter",
         "apply", "update", "insert", "commit", "transfer", "charge", "auth", "authorize",
         "authenticate", "permission", "limit", "sanitize"}


def name_words(name):
    return [w.lower() for w in re.findall(r"[A-Z]?[a-z]+|[A-Z]+(?![a-z])|\d+", name)]


def stake_word(w):
    """w is a STAKE word, or one with a common ending: checks, merging, copied."""
    if w in STAKE:
        return True
    for end in ("s", "es", "er", "ers", "ing", "ed", "d", "ion", "or"):
        if w.endswith(end) and len(w) > len(end) + 2:
            base = w[:-len(end)]
            if base in STAKE or base + "e" in STAKE or (base[-1:] == base[-2:-1] and base[:-1] in STAKE):
                return True
    return False
DEF_LINE = re.compile(r"^(\s*)(?:async\s+)?(?:def|func|function|fn|sub)\s+(?:\([^)]*\)\s*)?([A-Za-z_]\w*)")


def function_of(r, srcs, root):
    """(class or "", function) a survivor sits in: from a mutmut id, else the
    nearest def above its line. A hole row carries its own."""
    if r[0].startswith("hole:") and len(r) > 8:
        return r[7], r[8]
    m = re.search(r"(?:^|\.)(?:x_|xǁ)([^.]*?)__mutmut_\d+$", r[0])
    if m:
        parts = m.group(1).split("ǁ")
        return ("", parts[0]) if len(parts) == 1 else (parts[0], parts[-1])
    if r[1] not in srcs:
        srcs[r[1]] = text(os.path.join(root, r[1])).split("\n")
    src, i = srcs[r[1]], int(r[2]) - 1 if r[2].isdigit() else -1
    for j in range(min(i, len(src) - 1), -1, -1):
        d = DEF_LINE.match(src[j])
        if d:
            return "", d.group(2)
    return "", ""


def stake_tier(cls, fn, mentioned):
    """0 for a function that guards input or moves data, or that stakes.md or
    expectations.md names, 1 for the rest, 2 for setup code."""
    if SETUP.search(fn):
        return 2
    # A class the stakes name lends its weight to its methods, not to its
    # constructor or other dunders.
    names = (fn,) if fn.startswith("__") else (fn, cls)
    if any(stake_word(w) for w in name_words(fn)) or any(
            n and len(n) >= 4 and re.search(rf"(?<![\w]){re.escape(n)}(?![\w])", mentioned) for n in names):
        return 0
    return 1


def reached_files(fr):
    """SUT files some harness test runs, from the per-test coverage, or None with none measured."""
    out, seen = set(), False
    for path in [os.path.join(fr, "logs", "trace", "covers.tsv")] + sorted(
            glob.glob(os.path.join(fr, "logs", "mutation", "inc", "covers", "*", "covers.tsv"))):
        for r in tsv(path):
            if len(r) >= 2 and r[0] != "test":
                seen = True
                if r[1] and not (len(r) > 6 and r[6].startswith("error")):
                    out.add(r[1])
    return out if seen else None


def survivor_yield(fr, beads):
    """(merged survivor beads counted, kills between them), over the last SURVIVOR_YIELD_BEADS (3)."""
    n = int(os.environ.get("SURVIVOR_YIELD_BEADS") or 3)
    merged = sorted((b for b in beads if b.get("status") == "closed" and (
        "survivor" in (b.get("labels") or []) or driver_mutants(b.get("description", "")))),
        key=lambda b: b.get("closed_at") or b.get("updated_at") or "")[-n:]
    ids = {b["id"] for b in merged}
    k = sum(1 for r in tsv(os.path.join(fr, "gain", "survivor-kills.tsv")) if len(r) >= 6 and r[5] == "killed" and r[2] in ids)
    return len(merged), k


def steer(fr, beads):
    """Why refills now go to code no harness test runs, or "" (testFramer-own.174).

    When the last survivor beads killed fewer than SURVIVOR_MIN_KILLS (2) a
    bead on average, more of the same buys little. Run 9's survivor beads
    killed few each, while all 1094 mutants in ios_handler.py sat in code no
    harness test ran. Needs 2 merged survivor beads and some per-test coverage.
    """
    n, k = survivor_yield(fr, beads)
    if n < 2 or reached_files(fr) is None:
        return ""
    if k / n >= float(os.environ.get("SURVIVOR_MIN_KILLS") or 2):
        return ""
    return (f"steered to code no harness test runs: the last {n} survivor beads killed {k} "
            f"mutant{'' if k == 1 else 's'}, {k / n:.1f} each")


def uncovered(fr, only=None):
    """No-tests mutants no merged harness test reaches, as survivor rows
    (id, file, line, change, class, equivalent, why), triaged like
    survivors. Only the one id with only."""
    harness = {r[0]: r[3] for r in tsv(os.path.join(fr, "gain", "mutants-harness.tsv")) if len(r) >= 4}
    reached = reached_files(fr)
    root = os.path.dirname(os.path.abspath(fr))
    mu, mk, srcs, cache, out = None, None, {}, {}, []
    for r in tsv(os.path.join(fr, "gain", "mutants-before.tsv")):
        if len(r) < 5 or r[3] != "no-tests" or (only and r[0] != only):
            continue
        h = harness.get(r[0])
        if h is None and reached is not None and r[1] in reached:
            continue
        if h is not None and h not in ("not-reached", "no-tests"):
            continue
        row = [r[0], r[1], r[2], r[4], "behavior", "no", "no test runs it"]
        mu = mu or mutants_mod()
        mk = kinds(fr) if mk is None else mk
        if r[1] not in srcs:
            try:
                srcs[r[1]] = mu.read_lines(os.path.join(root, r[1]))
            except OSError:
                srcs[r[1]] = []
        if srcs[r[1]]:
            klass, eq, why = mu.triage_row(root, r[1], r[2], r[4], mk.get(r[0], ""), srcs, cache)
            row = row[:4] + [klass, "likely" if eq else "no", eq or why]
        out.append(row)
    return out


def trace_mod():
    return load("framer_trace", os.path.join(HERE, "trace.py"))


def stakes_modules(fr):
    """The RISK files plus the modules stakes.md or the cut names (mutants.py named)."""
    risk = risk_files(fr)
    exts = {os.path.splitext(p)[1][1:] for p in risk if os.path.splitext(p)[1]}
    named = []
    for e in sorted(exts) or [None]:
        named += mutants_mod().named_files(fr, e)
    return risk + [f for f in named if f not in risk]


def coverage_reports(fr):
    """(before reports, harness reports): the SUT suite's at recon, then each merged test's and wrap's."""
    def reps(pattern):
        return sorted(p for p in glob.glob(os.path.join(fr, pattern)) if p.endswith((".json", ".info", ".lcov")))
    before = reps("logs/coverage/*")
    harness = reps("logs/trace/covers/*") + reps("logs/mutation/inc/covers/*/covers/*") + reps("logs/gain/*")
    return before, harness


def hole_refs(beads):
    """Every "hole FILE:LO-HI" a bead's Driver names."""
    return {m for b in beads for m in re.findall(r"(?:^|,)\s*hole (\S+:\d+-\d+)", field(b.get("description", ""), "Driver"))}


def function_spans(src):
    """(class, name, def line, last line) for each def, 1-based, with the class a method sits in."""
    out, classes = [], []
    cls_re = re.compile(r"^(\s*)class\s+([A-Za-z_]\w*)")
    for i, line in enumerate(src):
        if not line.strip():
            continue
        ind = len(line) - len(line.lstrip())
        classes = [c for c in classes if c[0] < ind]
        c = cls_re.match(line)
        if c:
            classes.append((ind, c.group(2)))
            continue
        d = DEF_LINE.match(line)
        if not d:
            continue
        end = i
        for j in range(i + 1, len(src)):
            t = src[j]
            if t.strip() and not t.lstrip().startswith(("#", ")", "]", "}")) and len(t) - len(t.lstrip()) <= ind:
                break
            if t.strip():
                end = j
        out.append((classes[-1][1] if classes else "", d.group(2), i + 1, end + 1))
    return out


def untested_functions(fr, beads):
    """Functions in a stakes or risk module that no test runs a line of, as
    candidate rows with id hole:FILE:LO-HI (testFramer-own.194).

    Run 10's mutation sample held no ios_handler mutant, so steering from
    mutants could never reach iOS, though no test ran any of it. A function
    is untested when no body line ran under the SUT suite's coverage at
    recon or any merged harness test's. With no recon report there's no
    evidence, so there's no row. Setup code, a function inside another
    untested one, and one with fewer than 2 statements are left out."""
    before, harness = coverage_reports(fr)
    if not before:
        return []
    tr = trace_mod()
    root = os.path.dirname(os.path.abspath(fr))
    ran, stmts = collections.defaultdict(set), collections.defaultdict(set)
    for rep in before + harness:
        try:
            for p, (ls, _) in tr.report_hits(rep, root).items():
                ran[p] |= ls
        except (OSError, ValueError, KeyError):
            continue
    for rep in before:
        try:
            body = text(rep)
            doc = json.loads(body) if body.lstrip().startswith("{") else {}
            for p, v in doc.get("files", {}).items():
                stmts[tr.norm_path(p, root)] |= set(v.get("executed_lines", [])) | set(v.get("missing_lines", []))
        except (OSError, ValueError):
            continue
    held = hole_refs(beads)
    mentioned = text(os.path.join(fr, "recon", "stakes.md")) + "\n" + text(os.path.join(fr, "expectations.md"))
    out = []
    for rel in stakes_modules(fr):
        src = text(os.path.join(root, rel)).split("\n")
        if len(src) < 2:
            continue
        spans, inside = function_spans(src), []
        for cls, fn, lo, hi in spans:
            lines = set(range(lo + 1, hi + 1))
            if lines & ran.get(rel, set()) or any(a < lo and hi <= b for a, b in inside):
                continue
            code = {n for n in lines if src[n - 1].strip() and not src[n - 1].lstrip().startswith("#")}
            if len(code & stmts[rel] if stmts.get(rel) else code) < 2 or stake_tier(cls, fn, mentioned) == 2:
                continue
            inside.append((lo, hi))
            ref = f"{rel}:{lo}-{hi}"
            if ref in held:
                continue
            out.append([f"hole:{ref}", rel, str(lo), "", "behavior", "no", "no test runs it", cls, fn])
    return out


def candidates(root, beads, why=None, only=None, untested=None):
    """Candidate rows, best first. untested, a set, gets the ids of the
    untested ones."""
    fr = os.path.join(root, ".framer")
    taken, killed = bead_of(beads), kills(fr, beads)
    risk, hot, mk = risk_files(fr), hotspot_rank(fr), kinds(fr)
    mentioned = text(os.path.join(fr, "recon", "stakes.md")) + "\n" + text(os.path.join(fr, "expectations.md"))
    rows = [r for r in survivors(fr)
            if not accepted_reason(r) and r[4] in ("behavior", "documented-message")
            and r[0] not in taken and r[0] not in killed]
    seen = {r[0] for r in rows}
    cold_all = uncovered(fr, only)
    # The share of a file's mutants no test reaches. A file the harness
    # never runs goes before one it partly runs: at run 10's T+29,
    # android_handler had 2131 of 2134 unreached and __main__ 513 of 856.
    total, unrun = collections.Counter(), collections.Counter(r[1] for r in cold_all)
    for r in tsv(os.path.join(fr, "gain", "mutants-before.tsv")):
        if len(r) >= 2:
            total[r[1]] += 1
    share = {f: unrun[f] / total[f] if total[f] else 1.0 for f in unrun}
    cold_rows = [r for r in cold_all
                 if r[0] not in seen and not accepted_reason(r) and r[4] in ("behavior", "documented-message")
                 and r[0] not in taken and r[0] not in killed]
    srcs, fn, tier = {}, {}, {}
    for r in rows + cold_rows:
        fn[r[0]] = function_of(r, srcs, root)
        tier[r[0]] = stake_tier(*fn[r[0]], mentioned)
    if not only:
        cold_rows = [r for r in cold_rows if tier[r[0]] != 2 and (any(under(r[1], p) for p in risk) or r[1] in hot)]
    # Untested functions with no candidate mutant, from coverage alone
    # (testFramer-own.194). A file with no mutant at all counts as unreached.
    holes = []
    if not only or only.startswith("hole:"):
        have = {(r[1],) + fn[r[0]] for r in rows + cold_rows}
        for r in untested_functions(fr, beads):
            if (only and r[0] != only) or (r[1],) + function_of(r, srcs, root) in have:
                continue
            fn[r[0]] = function_of(r, srcs, root)
            tier[r[0]] = stake_tier(*fn[r[0]], mentioned)
            share.setdefault(r[1], 0.0 if total[r[1]] else 1.0)
            holes.append(r)
    if untested is not None:
        untested.update(r[0] for r in cold_rows + holes)

    def inner(r):
        return (0 if r[4] == "behavior" else 1, 0 if mk.get(r[0], "") in MEANINGFUL else 1,
                int(r[2]) if r[2].isdigit() else 0)
    # Each function's first pick comes before any second pick of its tier,
    # so the beads spread over the functions that matter.
    turn, groups = {}, collections.defaultdict(list)
    for r in rows + cold_rows + holes:
        groups[(r[1],) + fn[r[0]]].append(r)
    for g in groups.values():
        for n, r in enumerate(sorted(g, key=inner)):
            turn[r[0]] = n

    # With a low kill yield, a high-risk file no harness test runs comes
    # first: a risk file, a hotspot or a function with stakes.
    note = steer(fr, beads)
    reached = reached_files(fr) if note else None
    if note and why is not None:
        why.append(note)

    def cold(r):
        hi = any(under(r[1], p) for p in risk) or r[1] in hot or tier[r[0]] == 0
        return 0 if reached is not None and r[1] not in reached and hi else 1

    def key(r):
        return (tier[r[0]] == 2, cold(r), 0 if any(under(r[1], p) for p in risk) else 1, tier[r[0]], turn[r[0]],
                hot.get(r[1], 9999)) + inner(r)[:2] + (r[1], inner(r)[2])
    rows = sorted(rows, key=key)
    cold_rows = sorted(cold_rows, key=lambda r: (-round(share.get(r[1], 0), 1),) + key(r))
    holes = sorted(holes, key=lambda r: (-round(share.get(r[1], 0), 1),) + key(r))
    if not cold_rows and not holes:
        return rows
    # Untested functions, each with all its rows, in rank order. A file's
    # mutant-backed functions come before its coverage-only ones.
    ranked, by_fn = [], collections.defaultdict(list)
    for r in cold_rows + holes:
        k = (r[1],) + fn[r[0]]
        if k not in by_fn:
            ranked.append(k)
        by_fn[k].append(r)
    # Files take turns, so one big untested file can't hold every refill.
    # At run 10's T+29 every android_handler function came before iOS.
    rank_key = lambda r: (-round(share.get(r[1], 0), 1),) + key(r)  # noqa: E731
    files = list(dict.fromkeys(r[1] for r in sorted(cold_rows + holes, key=rank_key)))
    queues = {f: [k for k in ranked if k[0] == f] for f in files}
    order = []
    while any(queues.values()):
        for f in files:
            if queues[f]:
                order.append(queues[f].pop(0))
    if note:
        return [r for k in order for r in by_fn[k]] + rows
    # Otherwise one untested function after each survivor function's first row.
    out, met = [], set()
    for r in rows:
        k = (r[1],) + fn[r[0]]
        if k not in met:
            if met and order:
                out += by_fn[order.pop(0)]
            met.add(k)
        out.append(r)
    return out + [r for k in order for r in by_fn[k]]


def write_accepted(root):
    fr = os.path.join(root, ".framer")
    rows = [r[:5] + [accepted_reason(r)] for r in survivors(fr) if accepted_reason(r)]
    with open(os.path.join(fr, "gain", "survivors-accepted.tsv"), "w", encoding="utf-8") as f:
        f.write("# id\tfile\tline\tchange\tclass\treason\n")
        for r in rows:
            f.write("\t".join(r) + "\n")
    return rows


# ---- expectation entries ----

def entries(exp):
    out, cur = [], None
    for line in exp.split("\n"):
        m = re.match(r"^### ((dict|doc|inv|char)-[a-z0-9-]*[0-9]) ", line)
        if m:
            cur = {"id": m.group(1), "kind": m.group(2)}
            out.append(cur)
        elif cur is not None and re.match(r"^[A-Z][a-z]+:", line):
            k, v = line.split(":", 1)
            cur.setdefault(k, v.strip())
        elif not line.strip():
            cur = None
    gone = {s.strip() for e in out for s in e.get("Supersedes", "").split(",")}
    return [e for e in out if "Open" not in e and e["id"] not in gone]


def loc(s):
    """(path, first line, last line) from "path:12" or "path:12-15", or None."""
    m = re.match(r"^(\S+?):(\d+)(?:-(\d+))?\b", s or "")
    if not m:
        return None
    a = int(m.group(2))
    return m.group(1), a, int(m.group(3) or a)


def next_number(exp, kind, extra):
    nums = [int(n) for n in re.findall(rf"^### {kind}-(\d+) ", exp + "\n" + extra, re.M)]
    return max(nums, default=0) + 1


def oracle_for(r, ents, msg_lines, docref):
    """The best entry backing a survivor: (entry, why) or None."""
    best = None
    for e in ents:
        score = None
        m = loc(e.get("Message", ""))
        if m and m[0] == r[1] and (m[1] == int(r[2]) or m[1] in msg_lines):
            score = 0
        s = loc(e.get("Source", ""))
        if score is None and docref and s and s[0] == docref[0] and s[1] <= docref[1] <= s[2]:
            score = 1
        if score is None and s and s[0] == r[1] and s[1] <= int(r[2]) <= s[2]:
            score = 2
        if score is not None and (best is None or (score, RANK[e["kind"]]) < best[0]):
            best = ((score, RANK[e["kind"]]), e)
    return best[1] if best else None


def channel(line):
    if re.search(r"\b(warning|warn)\(", line):
        return "logging warning"
    if re.search(r"\b(error|exception|critical)\(", line):
        return "logging error"
    if re.search(r"\b(info|debug)\(", line):
        return "logging info"
    if "stderr" in line:
        return "stderr"
    return "stdout"


# ---- names ----

def slug(mid, rel, line):
    last = mid.rsplit(".", 1)[-1]
    m = re.match(r"^(?:x_|xǁ)(.*)__mutmut_(\d+)$", last)
    if m:
        mod = mid.rsplit(".", 2)[-2] if mid.count(".") >= 1 else os.path.splitext(os.path.basename(rel))[0]
        s, n = f"{mod}-{m.group(1)}", m.group(2)
    else:
        # Lowercase, since a bead id takes no capital (a StrykerJS id ends in StringLiteral:1).
        s, n = f"{os.path.splitext(os.path.basename(rel))[0]}-{line}", re.sub(r"[^a-z0-9]", "", last.lower())[-8:] or "x"
    s = re.sub(r"[^a-z0-9]+", "-", s.lower().replace("ǁ", "-")).strip("-")
    return f"{s[:36].strip('-')}-{n}"


def main_files(root):
    try:
        out = subprocess.run(["git", "-C", root, "ls-tree", "-r", "--name-only", "main", "harness"],
                             capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return []
    return out.split("\n")


NAMERS = [
    (re.compile(r"^test_.*\.py$"), lambda s: f"test_survivor_{s.replace('-', '_')}.py"),
    (re.compile(r"^.*_test\.py$"), lambda s: f"survivor_{s.replace('-', '_')}_test.py"),
    (re.compile(r"^.*_test\.go$"), lambda s: f"survivor_{s.replace('-', '_')}_test.go"),
    (re.compile(r"^.*\.(test|spec)\.[a-z]+$"), None),
    # node:test and mocha files named po-parser-test.js (testFramer-6w8.30).
    (re.compile(r"^.*-(test|spec)\.[a-z]+$"), None),
    (re.compile(r"^.*\.(bats|hurl)$"), None),
]

# A JS or TS test file's suffix, as -test.js or .spec.ts.
JS_TEST = re.compile(r"^.*?([-.](test|spec)\.[cm]?[jt]sx?)$")


def kebab(stem):
    """A file stem as their test files name it: poCompiler and po_compiler give po-compiler."""
    return re.sub(r"[^a-z0-9]+", "-", re.sub(r"([a-z0-9])([A-Z])", r"\1-\2", stem).lower()).strip("-")


def test_path(root, layer, s, files, stem=None, k=1):
    """A new test file in harness/<layer>/ named the way the layer's files are.

    A JS or TS layer's new file is named for the SUT module, as
    <module>-survivor-test.js beside po-parser-test.js, with -<k> for the
    k-th of a module's beads. The hand-back moves it into the project as is,
    so it carries no rig slug. In smoke run cc-smoke-3 the names fell to a
    folder per bead, and `framer pr` would have put
    test/survivor-pocompiler-195-rator159/ in a stranger's repo
    (testFramer-6w8.30).
    """
    pool = [f for f in files if f.startswith(f"harness/{layer}/")] or [f for f in files if f.startswith("harness/")]
    for f in pool:
        base = os.path.basename(f)
        js = JS_TEST.match(base)
        if stem and js:
            return f"harness/{layer}/{kebab(stem)}-survivor{'-' + str(k) if k > 1 else ''}{js.group(1)}"
        for rx, namer in NAMERS:
            if rx.match(base):
                if namer:
                    return f"harness/{layer}/{namer(s)}"
                m = re.match(r"^.*?((\.(test|spec))?\.[a-z]+)$", base)
                return f"harness/{layer}/survivor-{s}{m.group(1)}"
    return f"harness/{layer}/survivor-{s}/"


def owned(beads):
    out = []
    for b in beads:
        if b.get("status") == "closed":
            continue
        out += [p.strip() for p in field(b.get("description", ""), "Files").split(",") if p.strip()]
    return out


def clash(p, taken):
    return any(p == q or (q.endswith("/") and p.startswith(q)) or (p.endswith("/") and q.startswith(p)) for q in taken)


def default_layer(beads):
    c = collections.Counter(l[6:] for b in beads for l in (b.get("labels") or [])
                            if l.startswith("layer:") and set(b.get("labels") or []) & {"test", "reserve"})
    return c.most_common(1)[0][0] if c else "unit"


# ---- pick ----

def kinds(fr):
    out = {}
    for name in ("mutants-before.tsv", "mutants-harness.tsv"):
        for r in tsv(os.path.join(fr, "gain", name)):
            if len(r) >= 6:
                out.setdefault(r[0], r[5])
    return out


def describe(root, r, mu, kind, cache):
    """(code line, message spans as line sets, the documented message (line, text) or None)."""
    try:
        src = mu.read_lines(os.path.join(root, r[1]))
    except OSError:
        src = []
    i = int(r[2]) - 1 if r[2].isdigit() else -1
    code = src[i].strip() if 0 <= i < len(src) else ""
    spans = (mu.message_lines(src, i, kind) or []) if 0 <= i < len(src) else []
    lines, msg = set(), None
    for s, e in spans:
        lines |= set(range(s + 1, e + 2))
        lits = [m.group(1)[1:-1] for m in mu.LITERAL.finditer(" ".join(src[s:e + 1]))]
        if msg is None and lits and mu.documented(root, lits, cache):
            msg = (s + 1, lits[0], src[s])
    if msg is None and spans and r[4] == "documented-message":
        s = spans[0][0]
        lits = [m.group(1)[1:-1] for m in mu.LITERAL.finditer(" ".join(src[s:spans[0][1] + 1]))]
        if lits:
            msg = (s + 1, lits[0], src[s])
    return code, lines, msg


_STARVED = []


def starved_mod():
    if not _STARVED:
        _STARVED.append(load("framer_starved", os.path.join(HERE, "starved.py")))
    return _STARVED[0]


def starved_groups(root, beads):
    """Fixture-gap candidates (testFramer-28x), best first: lists of
    starved.py blocks that share a fixture, up to SURVIVOR_GROUP (4) each.

    A block counts from STARVED_REFILL_MIN (10) statements, when a harness
    fixture feeds the tests that reach its guard, and when no bead's Driver
    names its lines yet. In run 12 one android_db extension reached 148
    statements of android_handler.py that survivor beads never touched."""
    try:
        rows, _, _ = starved_mod().scan(root, "all", int(os.environ.get("STARVED_MIN") or 3))
    except (OSError, SyntaxError, ValueError):
        return []
    floor = int(os.environ.get("STARVED_REFILL_MIN") or 10)
    held = hole_refs(beads)
    group = max(1, int(os.environ.get("SURVIVOR_GROUP", "4") or 4))
    out, by_fx = [], {}
    st = starved_mod()
    for r in rows:
        if r["weight"] < floor or f"{r['file']}:{r['lo']}-{r['hi']}" in held:
            continue
        fx = st.fixtures(root, r["tests"])
        if not fx:
            continue
        r["fixture"] = fx[0]
        g = by_fx.get(fx[0])
        if g is None or len(g) >= group:
            g = by_fx[fx[0]] = []
            out.append(g)
        g.append(r)
    return out


def starved_where(r):
    """One block as a reader sees it: `media` at f.py:612-613 loops over rows of x."""
    at = f"{r['file']}:{r['lo']}" + (f"-{r['hi']}" if r["hi"] > r["lo"] else "")
    how = {"loop": "loops over", "empty": "returns early with no", "rows": "never sees a row where"}[r["kind"]]
    what = r["source"]
    if r["kind"] == "empty" and what.startswith("rows of "):
        what = what[len("rows of "):]
    return f"`{r['function']}` at {at} {how} {what} ({r['weight']} statements)"


def cmd_pick(root, beads_path, n, estimate, t, outdir, only=None):
    """Draft up to n survivor beads, one a function (testFramer-own.162).

    Run 9 made one bead a mutant, 14 of them in one class, and 18 waited
    for a read at once. A bead now holds the function's best candidate and
    up to SURVIVOR_GROUP (default 4) more of its candidates that the same
    entry backs, since one test of what the function decides often kills
    them together. The kill check runs every one. A function with a
    survivor bead not closed waits for it."""
    fr = os.path.join(root, ".framer")
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    write_accepted(root)
    mu, prov = mutants_mod(), provenance_mod()
    exp = text(os.path.join(fr, "expectations.md"))
    ents = entries(exp)
    known = {e["id"] for e in ents} | set(re.findall(r"^### (\S+) ", exp, re.M))
    ids = {b["id"] for b in beads}
    taken = owned(beads)
    files = main_files(root)
    layer0 = default_layer(beads)
    mk = kinds(fr)
    group = max(1, int(os.environ.get("SURVIVOR_GROUP", "4") or 4))
    cache, nodes, edges, extra, log, asks = {}, [], [], "", [], []
    held = {m.groups() for b in beads if b.get("status") != "closed"
            for m in [re.search(r"\((\S+):(\d+), ", field(b.get("description", ""), "Proof"))] if m}
    steered, untested = [], set()
    cands = candidates(root, beads, steered, only, untested)
    srcs, rows = {}, {r[0]: r for r in survivors(fr)}
    for r in tsv(os.path.join(fr, "gain", "mutants-before.tsv")):
        if len(r) >= 3:
            rows.setdefault(r[0], r)
    fkey = {}

    def fn_of(r):
        if r[0] not in fkey:
            fkey[r[0]] = (r[1],) + function_of(r, srcs, root)
        return fkey[r[0]]
    held_fns = {fn_of(rows[mid]) for b in beads if b.get("status") not in ("closed", "deferred")
                for mid in driver_mutants(b.get("description", "")) if mid in rows}
    used = set()

    def backing(r):
        """(entry or None, code, msg lines, msg, docref, hit) for one survivor."""
        code, msg_lines, msg = describe(root, r, mu, mk.get(r[0], ""), cache)
        hit = re.search(r"docs give at (\S+:\d+)", r[6])
        docref = loc(hit.group(1)) if hit else None
        return oracle_for(r, ents, msg_lines, docref), code, msg_lines, msg, docref, hit
    # Fixture gaps come before survivors (testFramer-28x). One bead extends
    # the fixture the tests share, so two beads never edit it at once.
    for g in ([] if only else starved_groups(root, beads)):
        if len(nodes) >= n:
            break
        fx = g[0]["fixture"]
        if clash(fx + "/", taken):
            continue
        r0 = g[0]
        # The layer most of the reaching tests sit in, the higher on a tie,
        # since the test asserts what a reader of the output sees.
        order = ("e2e", "api", "component", "unit")
        votes = collections.Counter(m.group(1) for r in g for t_ in r["tests"]
                                    for m in [re.match(r"^harness/([^/]+)/", t_)] if m and m.group(1) in order)
        layer = min(votes, key=lambda x: (-votes[x], order.index(x))) if votes else layer0
        refs = [f"{r['file']}:{r['lo']}-{r['hi']}" for r in g]
        fns = list(dict.fromkeys(r["function"] for r in g))
        e = oracle_for([f"hole:{refs[0]}", r0["file"], str(r0["lo"])], ents, set(), None)
        new = ""
        if e is None:
            num = next_number(exp, "char", extra)
            e = {"id": f"char-{num}", "kind": "char", "Layer": layer}
            new = (f"### char-{num} (rank 4) [claude]\n"
                   f"Claim: " + ", ".join(f"`{r['function']}` at {r['file']}:{r['lo']}-{r['hi']}" for r in g) +
                   f" keep their current outcomes for data that reaches them. No test's data does yet. [claude] unverified\n"
                   f"Source: {r0['file']}:{r0['lo']}-{r0['hi']}\n"
                   f"Layer: {layer}\nArea: {r0['file']}\n"
                   f"Confidence: none, no doc or entry states it. starved.py found the blocks from coverage, and survivors.py searched expectations.md\n")
        kind = "spec" if e["kind"] in ("dict", "doc", "inv") else "characterization"
        name = os.path.basename(fx.rstrip("/"))
        s_ = re.sub(r"[^a-z0-9]+", "-", f"{name}-{fns[0]}".lower()).strip("-")[:40].strip("-")
        bid, k = f"framer-{layer}-fixture-{s_}", 2
        while bid in ids:
            bid, k = f"framer-{layer}-fixture-{s_}-{k}", k + 1
        def fpath(x):
            return re.sub(r"survivor[_-](fixture)", r"\1", test_path(root, layer, x, files))
        path, k = fpath(f"fixture-{s_}"), 2
        while clash(path, taken):
            path, k = fpath(f"fixture-{s_}-{k}"), k + 1
        behavior = "what a reader sees from data that reaches " + ", ".join(f"`{f}`" for f in fns)
        fields = {"Driver": ", ".join(f"hole {x}" for x in refs), "Proves": behavior, "Oracle": e["id"], "Kind": kind}
        bad = prov.problems({"fields": fields, "test": bid, "asserts": 1, "xfail": []}, known | {e["id"]}, None, None)
        if bad:
            print(f"survivors.py: fixture gap {refs[0]} skipped, provenance: {'; '.join(p for _, p in bad)}", file=sys.stderr)
            continue
        extra += new + ("\n" if new else "")
        known.add(e["id"])
        ids.add(bid)
        taken += [path, fx + "/"]
        rank = len(nodes) + 1
        total = sum(r["weight"] for r in g)
        prose = (f"The tests that use {fx} reach these blocks and run their guard, never their body, "
                 f"since the fixture's data holds no such rows: " + "; ".join(starved_where(r) for r in g) + ". "
                 f"Extend {fx} so a test can ask for each kind of row, keeping its defaults so no test on main changes. "
                 f"Then add a test that builds data with each kind and asserts {behavior}. ")
        why = (f"The reserve ran dry at T+{t}, and starved.py found {total} statements behind these blocks, "
               f"so this bead comes before survivor beads.")
        bar = ("Assert what a caller sees: a return value, an exit code, an exception, a file or the output. "
               "Don't assert log or message text unless the Oracle entry gives it. "
               "A wrong outcome the code gives today is a strict expected failure with the reason, not a pass.")
        proof = ("Proof: run `python3 .claude/skills/framer-run/starved.py scan .` after the new test's cover run "
                 "and see these blocks gone, then break a line in each body, such as skipping its first statement, "
                 f"and watch the new test fail, then revert. framer.sh kill-check {bid} runs the live mutants on the lines it reaches.")
        accept = ("Each block's body runs under the new test, so starved.py no longer lists it. "
                  "The test fails when a body line breaks. Every test on main passes unchanged. "
                  "The gate's kill check runs the mutants on those lines.")
        title = f"Fixture gap{' (characterization)' if kind == 'characterization' else ''}: {name} rows for " + ", ".join(fns)
        desc = "\n".join([
            prose + why, "", bar, "",
            f"Driver: {fields['Driver']}",
            f"Oracle: {e['id']}",
            f"Kind: {kind}",
            f"Files: {path}, {fx}/",
            proof,
            f"Reserve: rank {rank}, estimate {estimate} min"])
        nodes.append({"key": f"s{rank}", "id": bid, "title": title[:100], "priority": 2,
                      "labels": ["reserve", "survivor", "starved"] + [f"layer:{layer}"],
                      "description": desc, "acceptance_criteria": accept})
        edges += [{"from_key": f"s{rank}", "to_id": "framer-run", "type": "parent-child"},
                  {"from_key": f"s{rank}", "to_id": "framer-cap-entry", "type": "blocks"}]
        log.append(f"from fixture gap {', '.join(refs)}: {behavior}, {total} statements behind {fx}")
    for r in cands:
        if len(nodes) >= n:
            break
        mid, rel, line, change, klass = r[:5]
        # MUTANT drafts that one survivor alone, for the Ask panel's
        # "write a test that kills X" (testFramer-own.136).
        if only and mid != only:
            continue
        fk = fn_of(r)
        if mid in used or (rel, line) in held or (not only and fk in held_fns):
            continue
        e, code, msg_lines, msg, docref, hit = backing(r)
        new = ""
        mates = []
        hole = mid.startswith("hole:")
        if not hole and not only and not (e is None and klass == "documented-message" and docref and msg):
            for x in cands:
                if len(mates) >= group - 1:
                    break
                if x[0] == mid or x[0] in used or fn_of(x) != fk or (x[1], x[2]) in held or x[0].startswith("hole:"):
                    continue
                xe, _, _, xmsg, xdoc, _ = backing(x)
                # A documented message with no entry gets its own doc entry,
                # so it gets its own bead.
                if xe is None and x[4] == "documented-message" and xdoc and xmsg:
                    continue
                if (xe is None and e is None) or (xe is not None and e is not None and xe["id"] == e["id"]):
                    mates.append(x)
        members = [r] + mates
        cold = all(m[0] in untested for m in members)
        fn = fk[2] or os.path.basename(rel)
        lines_at = ", ".join(sorted({m[2] for m in members}, key=lambda v: int(v) if v.isdigit() else 0))
        if hole:
            lines_at = mid.rsplit(":", 1)[1]
        asked = None
        if e is None and klass == "documented-message" and docref and msg:
            num = next_number(exp, "doc", extra)
            e = {"id": f"doc-{num}", "kind": "doc", "Layer": layer0}
            new = (f"### doc-{num} (rank 2) [claude]\n"
                   f"Claim: {rel}:{msg[0]} shows \"{msg[1]}\", the message {hit.group(1)} gives.\n"
                   f"Source: {hit.group(1)}\n"
                   f"Message: {rel}:{msg[0]} {channel(msg[2])} \"{msg[1]}\"\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: low, mutants.sh triage matched 4 words in a row of the message in the doc [claude]\n")
        elif e is None and hole:
            # No mutant was sampled here, so the entry names the code alone
            # (testFramer-own.194).
            num = next_number(exp, "char", extra)
            e = {"id": f"char-{num}", "kind": "char", "Layer": layer0}
            asked = num
            new = (f"### char-{num} (rank 4) [claude]\n"
                   f"Claim: `{fn}` at {rel}:{lines_at} keeps its current outcomes. No test runs a line of it, "
                   f"and the mutation sample held no mutant there. [claude] unverified\n"
                   f"Source: {rel}:{lines_at}\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: none, no doc or entry states it. survivors.py searched expectations.md, and coverage shows no test runs it\n")
        elif e is None and cold:
            num = next_number(exp, "char", extra)
            e = {"id": f"char-{num}", "kind": "char", "Layer": layer0}
            asked = num
            lo = min((int(m[2]) for m in members if m[2].isdigit()), default=0)
            hi = max((int(m[2]) for m in members if m[2].isdigit()), default=0)
            new = (f"### char-{num} (rank 4) [claude]\n"
                   f"Claim: `{fn}` at {rel}:{lines_at} keeps its current outcomes. No test runs it, so "
                   + ", ".join(f"{m[0]} (`{m[3]}`)" for m in members) +
                   f" would change it unnoticed. [claude] unverified\n"
                   f"Source: {rel}:{lo}{'-' + str(hi) if hi > lo else ''}\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md\n")
        elif e is None and len(members) == 1:
            num = next_number(exp, "char", extra)
            e = {"id": f"char-{num}", "kind": "char", "Layer": layer0}
            new = (f"### char-{num} (rank 4) [claude]\n"
                   f"Claim: {rel}:{line} `{code}` keeps its current outcome. Survivor {mid} changes `{change}` there and no test fails. [claude] unverified\n"
                   f"Source: {rel}:{line}\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md\n")
        elif e is None:
            num = next_number(exp, "char", extra)
            e = {"id": f"char-{num}", "kind": "char", "Layer": layer0}
            lo = min(int(m[2]) for m in members if m[2].isdigit())
            hi = max(int(m[2]) for m in members if m[2].isdigit())
            new = (f"### char-{num} (rank 4) [claude]\n"
                   f"Claim: `{fn}` at {rel}:{lines_at} keeps its current outcomes. Survivors "
                   + ", ".join(f"{m[0]} (`{m[3]}`)" for m in members) +
                   f" change it there and no test fails. [claude] unverified\n"
                   f"Source: {rel}:{lo}{'-' + str(hi) if hi > lo else ''}\n"
                   f"Layer: {layer0}\nArea: {rel}\n"
                   f"Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md\n")
        layer = e.get("Layer") if e.get("Layer") in ("e2e", "api", "component", "unit") else layer0
        kind = "spec" if e["kind"] in ("dict", "doc", "inv") else "characterization"
        if msg and len(members) == 1:
            behavior = f"the message \"{msg[1]}\" at {rel}:{msg[0]}, which {rel}:{line} `{code}` decides"
            if docref:
                behavior += f" and {hit.group(1)} gives"
        elif hole:
            behavior = f"what `{fn}` returns, raises or writes for the inputs it handles, at {rel}:{lines_at}"
        elif len(members) == 1:
            behavior = f"what {rel}:{line} `{code}` decides"
        else:
            behavior = f"what `{fn}` decides at {rel}:{lines_at}"
        s = slug(f"{os.path.splitext(os.path.basename(rel))[0]}.x_{fn}__mutmut_{line}" if hole else mid, rel, line)
        bid, k = f"framer-{layer}-surv-{s}", 2
        while bid in ids:
            bid, k = f"framer-{layer}-surv-{s}-{k}", k + 1
        stem = os.path.splitext(os.path.basename(rel))[0]
        path, k = test_path(root, layer, s, files, stem), 2
        while clash(path, taken):
            path, k = test_path(root, layer, f"{s}-{k}", files, stem, k), k + 1
        driver = f"hole {mid[5:]}" if hole else ", ".join(f"survivor {m[0]}" for m in members)
        fields = {"Driver": driver, "Proves": behavior, "Oracle": e["id"], "Kind": kind}
        bad = prov.problems({"fields": fields, "test": bid, "asserts": 1, "xfail": []}, known | {e["id"]}, None, None)
        if bad:
            print(f"survivors.py: {mid} skipped, provenance: {'; '.join(p for _, p in bad)}", file=sys.stderr)
            continue
        extra += new + ("\n" if new else "")
        for m in members:
            used.add(m[0])
            held.add((m[1], m[2]))
        held_fns.add(fk)
        known.add(e["id"])
        ids.add(bid)
        taken.append(path)
        rank = len(nodes) + 1
        why = (f"Frank asked for it from the viewer at T+{t}." if only else
               f"The reserve ran dry at T+{t}, and `{fn}` sits in a stakes or risk module no test runs, so the run made this bead from coverage." if hole else
               f"The reserve ran dry at T+{t}, and `{fn}` sits in a risk module no harness test runs, so the run made this bead from its untested mutants." if cold else
               f"The reserve ran dry at T+{t}, so the run made this bead from the survivor{'s' if mates else ''}.")
        # Run 9's workers added a log text assert 3 times after Frank sent the
        # first back. A test is documentation, so it pins what a caller sees.
        bar = ("Assert what a caller sees: a return value, an exit code, an exception, a file or the output. "
               "Don't assert log or message text unless the Oracle entry gives it.")
        char_tag = " (characterization)" if kind == "characterization" else ""
        if hole:
            title = f"Untested{char_tag}: {os.path.basename(rel)} {fn}, lines {lines_at}"
            prose = (f"No test runs a line of `{fn}` at {rel}:{lines_at}, not the SUT's suite and not the harness. "
                     f"The mutation sample held no mutant there, so coverage found it. A test should assert {behavior}. ")
            proof = (f"Proof: break `{fn}` at {rel}:{lines_at}, such as returning early or flipping its first condition, "
                     f"and watch the new tests fail, then revert. framer.sh kill-check {bid} runs the live mutants on the lines they reach.")
            accept = ("The new tests run `" + fn + "` and fail when it breaks. "
                      "The gate's kill check runs the mutants on its lines.")
        elif cold:
            title = f"Untested{char_tag}: {os.path.basename(rel)} {fn}, {len(members)} mutant{'s' if len(members) > 1 else ''}"
            prose = (f"No harness test runs `{fn}` at {rel}:{lines_at}, so no test notices "
                     + ", ".join(f"{m[0]} changing `{m[3]}` at {rel}:{m[2]}" for m in members) +
                     f". A test should assert {behavior}, so each of them fails it. ")
            proof = ("Proof: apply each mutant and watch the new tests fail, then revert: "
                     + ", ".join(f"{m[0]} ({rel}:{m[2]}, {m[3]})" for m in members) +
                     f". framer.sh kill-check {bid} runs them all against it at the gate and names any that survive.")
            accept = (f"The new tests fail with each of the {len(members)} mutants applied and pass without them. "
                      f"The gate's kill check reworks the bead and names any that survive.")
        elif len(members) == 1:
            title = f"Survivor{' (characterization)' if kind == 'characterization' else ''}: {os.path.basename(rel)}:{line} {change}"
            prose = f"Survivor {mid} changes `{change}` at {rel}:{line}, and no test fails. A test should assert {behavior}. "
            proof = (f"Proof: apply mutant {mid} ({rel}:{line}, {change}) and watch the new test fail, then revert. "
                     f"framer.sh kill-check {bid} runs the same mutant against it at the gate.")
            accept = (f"The new test fails with mutant {mid} applied and passes without it. "
                      f"The gate's kill check reworks the bead otherwise.")
        else:
            title = (f"Survivors{' (characterization)' if kind == 'characterization' else ''}: "
                     f"{os.path.basename(rel)} {fn}, {len(members)} mutants")
            prose = (f"No test kills {len(members)} survivors in `{fn}`: "
                     + ", ".join(f"{m[0]} changes `{m[3]}` at {rel}:{m[2]}" for m in members) +
                     f". A test should assert {behavior}, so each of them fails it. ")
            proof = ("Proof: apply each mutant and watch the new tests fail, then revert: "
                     + ", ".join(f"{m[0]} ({rel}:{m[2]}, {m[3]})" for m in members) +
                     f". framer.sh kill-check {bid} runs them all against it at the gate and names any that survive.")
            accept = (f"The new tests fail with each of the {len(members)} mutants applied and pass without them. "
                      f"The gate's kill check reworks the bead and names any that survive.")
        desc = "\n".join([
            prose + why, "", bar, "",
            f"Driver: {driver}",
            f"Oracle: {e['id']}",
            f"Kind: {kind}",
            f"Files: {path}",
            proof] +
            # An asked-for bead goes straight to dispatch, so it isn't reserve.
            ([] if only else [f"Reserve: rank {rank}, estimate {estimate} min"]))
        nodes.append({"key": f"s{rank}", "id": bid, "title": title[:100], "priority": 2,
                      "labels": (["test", "survivor", "ask"] if only else ["reserve", "survivor"]) + (["uncovered"] if cold else [])
                      + [f"layer:{layer}"],
                      "description": desc, "acceptance_criteria": accept})
        edges += [{"from_key": f"s{rank}", "to_id": "framer-run", "type": "parent-child"},
                  {"from_key": f"s{rank}", "to_id": "framer-cap-entry", "type": "blocks"}]
        if asked is not None and not only:
            asks.append(f"## intent-char-{asked}\n"
                        f"Kind: intent\n"
                        f"Q: What should `{fn}` in {rel} do? No test runs it, and no doc says.\n"
                        f"Terms: char-{asked} is the outcome the worker records from a real run of `{fn}`.\n"
                        f"Doc: none found. survivors.py searched expectations.md.\n"
                        f"Code: {rel}:{lines_at}\n"
                        f"Intent: none.\n"
                        f"Asked-by: framer-run refill [claude]\n"
                        f"Need: what `{fn}` should give for its usual inputs, and what it should refuse.\n"
                        f"Level: {layer} with a characterization oracle now (char-{asked}), spec once you answer\n"
                        f"Options: current, char\n"
                        f"If current: {bid} becomes Kind spec on char-{asked}. Risk: it locks in today's behavior.\n"
                        f"If char: it stays characterization. Risk: it proves only that the behavior did not change.\n"
                        f"Rec: char [claude]\n"
                        f"Why: nothing written states what `{fn}` should do.\n"
                        f"Pick: char [default]\n")
        log.append(f"from {'untested' if cold else 'survivor'} {mid}: {behavior}" + (f", with {', '.join(m[0] for m in mates)}" if mates else ""))
    os.makedirs(outdir, exist_ok=True)
    with open(os.path.join(outdir, "graph.json"), "w", encoding="utf-8") as f:
        json.dump({"nodes": nodes, "edges": edges}, f, indent=1, ensure_ascii=False)
    with open(os.path.join(outdir, "entries.md"), "w", encoding="utf-8") as f:
        f.write(("\n" + extra) if extra else "")
    # .171's ask and level: an untested function with no oracle is built on
    # a char entry now, and Frank's answer can make it spec later.
    with open(os.path.join(outdir, "picks.md"), "w", encoding="utf-8") as f:
        f.write("".join("\n" + a for a in asks))
    if steered and log:
        log.insert(0, steered[0])
    with open(os.path.join(outdir, "log.txt"), "w", encoding="utf-8") as f:
        f.write("".join(l + "\n" for l in log))
    print(len(nodes))
    return 0


def cmd_next(root, beads_path, n):
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    out = [(f"hole:{g[0]['file']}:{g[0]['lo']}-{g[0]['hi']}", g[0]["file"]) for g in starved_groups(root, beads)]
    out += [(r[0], r[1]) for r in candidates(root, beads)]
    for mid, rel in out[:n]:
        print(f"{mid}\t{rel}")
    return 0


def cmd_report(root, beads_path):
    fr = os.path.join(root, ".framer")
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    taken, killed = bead_of(beads), kills(fr, beads)
    checks = {}
    for r in tsv(os.path.join(fr, "gain", "survivor-kills.tsv")):
        if len(r) >= 6:
            checks[(r[0], r[2])] = r
    rows, count = [], collections.Counter()
    for r in survivors(fr):
        mid, b, why = r[0], taken.get(r[0]), accepted_reason(r)
        if why:
            state, bead, reason = "accepted", "", why
        elif b and b.get("status") != "closed" and mid in killed:
            # A merged test kills it, though its own bead didn't merge. Run
            # demo-qs-2 kept 4 as test-open, so this file said 130 killed
            # where the mutation run said 134 (cold-read panel 2).
            by = killed[mid]
            state, bead, reason = "killed", b["id"], f"killed by {by[1]}, its own bead not merged"
        elif b:
            bead, ck, st = b["id"], checks.get((mid, b["id"])), b.get("status")
            if ck and ck[5] == "killed" and st == "closed":
                state, reason = "test-killed", f"merged, the mutant dies under {ck[3]}"
            elif ck and ck[5] == "killed":
                state, reason = "test-open", f"the mutant dies under {ck[3]}, not merged yet"
            elif ck:
                state, reason = "test-survived", "the kill check ran the mutant and no test failed, so the bead went back for rework"
            elif st == "closed":
                state, reason = "test-open", "merged before any kill check ran"
            elif st == "deferred":
                state, reason = "test-open", "started, not finished by the build's stop"
            elif "reserve" in (b.get("labels") or []):
                state, reason = "test-open", "in reserve, not pulled"
            else:
                state, reason = "test-open", "pulled, the test is being written"
        elif mid in killed:
            by = killed[mid]
            state, bead, reason = "killed", "" if by[0] == "harness" else by[0], f"killed by {by[1]}"
        else:
            state, bead, reason = "left", "", "not reached: the reserve never ran dry with time for it"
        count[state] += 1
        rows.append(r[:5] + [state, bead, reason])
    tests = count["test-killed"] + count["test-survived"] + count["test-open"]
    print(f"# {len(rows)} in all, {tests} turned into tests ({count['test-killed']} killed, "
          f"{count['test-survived']} survived the kill check), {count['accepted']} accepted, "
          f"{count['killed']} killed by other tests, {count['left']} left, "
          f"{len(rows) - count['accepted'] - count['test-killed'] - count['killed']} still survive")
    print("id\tfile\tline\tchange\tclass\tstate\tbead\treason")
    for r in rows:
        print("\t".join(r))
    return 0


# ---- audit ----

def cmd_audit(root, ref="main"):
    """Hold every harness test on ref to the value bar (testFramer-own.139).

    The rule is the gate's: provenance.py wording() names a test whose only
    assertions are strings copied from the SUT's code that no doc, entry or
    pick names. This builds its inputs the way provenance.py check does, for
    every test on ref rather than a branch's new ones, so wrap flags a test
    that merged before the rule or slipped past it.
    """
    prov = provenance_mod()
    if not hasattr(prov, "wording"):
        print("survivors.py audit: provenance.py has no wording() rule", file=sys.stderr)
        return 2
    fdir = os.path.join(root, ".framer")
    texts, sects, ptexts = prov.claims(fdir), prov.sections(fdir), prov.pick_texts(fdir)
    implies = prov.implied(sects, root, ref)
    backers = [texts[e][0] for e in texts if not texts[e][1] and
               (not e.startswith("char-") or re.search(r"\[(frank|agreed)\]", sects.get(e, "")))]
    implied_strs = {x for v in implies.values() for _, strs, _ in v for x in strs}
    copied = prov.copier(root, ref)
    rows = []
    for path in sorted(prov.git(root, "ls-tree", "-r", "--name-only", ref, "--", "harness").stdout.split()):
        src = prov.git(root, "show", f"{ref}:{path}").stdout
        if prov.lang(path) is None or (not prov.TEST_FILE.search(path) and not prov.run_names(root, ref, path)
                                       and not prov.by_content(path, src)):
            continue
        try:
            found = prov.tests_in(path, src) or []
        except prov.Skip:
            continue
        for t in found:
            t["docstrings"] = prov.docstrings(t["fields"].get("Oracle", ""), root, ref)
            t["picks"] = {k: ptexts[k] for k in prov.PICK_RE.findall(t["fields"].get("Driver", "")) if k in ptexts}
            t["fixture"] = prov.fixture_of(t, root, ref)
            own = [v for v in t["docstrings"].values() if v] + [v[1] for v in t["picks"].values()]
            why = prov.wording(t, backers + own, implied_strs, copied)
            rows.append([path, str(t["line"]), t["test"], "pins-wording" if why else "ok",
                         why or "asserts a value the code doesn't spell out, or one a doc, entry or pick names"])
    flagged = sum(r[3] == "pins-wording" for r in rows)
    out = [f"# {len(rows)} tests: {flagged} pin wording, {len(rows) - flagged} meet the value bar",
           "file\tline\ttest\tverdict\twhy"] + ["\t".join(r) for r in rows]
    try:
        with open(os.path.join(fdir, "value-audit.tsv"), "w", encoding="utf-8") as f:
            f.write("\n".join(out) + "\n")
    except OSError:
        pass
    print("\n".join(out))
    return 0


def main(argv):
    if len(argv) in (2, 3) and argv[0] == "audit":
        return cmd_audit(*argv[1:])
    if len(argv) in (7, 8) and argv[0] == "pick":
        return cmd_pick(argv[1], argv[2], int(argv[3]), int(argv[4]), int(argv[5]), argv[6], *argv[7:])
    if len(argv) == 4 and argv[0] == "next":
        return cmd_next(argv[1], argv[2], int(argv[3]))
    if len(argv) == 3 and argv[0] == "resolve":
        return cmd_resolve(argv[1], argv[2])
    if len(argv) == 3 and argv[0] == "report":
        return cmd_report(argv[1], argv[2])
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
