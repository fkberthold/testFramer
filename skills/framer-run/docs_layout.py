"""Render a doc whole from its layout, facts.json and the prose records.

testFramer-y7n [frank 2026-12-07]. layouts/<DOC>.json lists the doc's
sections in order. Each section is a list of blocks:

    {"table": NAME}     a builder here makes a table, its notes or a line from facts
    {"slot": ID}        one prose record, slot "<section>/<ID>"
    {"list": ID}        every prose record in slot "<section>/<ID>", by order
    {"text": TEXT}      rig wording, the same in every run, {key} refs allowed

A table's row note comes from a prose record in slot
"<section>/note/<row key>" when one exists, else from the builder. A slot
the layout marks "about": "data" needs a record with a claim, so a check
can hold it to the facts it describes.

Nothing here reads the markdown it writes. Every run writes the whole doc
from the current facts, so a table can't drift from its source.
"""
import json
import os
import re

import canon
import coderefs
import facts as factlib
import prose

HERE = os.path.dirname(os.path.abspath(__file__))
PENDING = "_Not written yet. The docs agent writes this at the end of the run._"
CUT = "Not written: the docs agent ran out of its time budget [claude]."
REPLAY_CUT = ("Not written in this replay. A replay reruns the run's scripted steps, not the docs agent. "
              "The live run's PRESENT has this section.")


def replay_cut(doc):
    return REPLAY_CUT.replace("PRESENT", doc)
EXPLORE = "viewer/index.html#explore"
PROSE_FIELDS = ("name", "question", "short", "gap", "note", "term")
LANG = {".py": "python", ".js": "javascript", ".ts": "typescript", ".scala": "scala", ".java": "java",
        ".sh": "sh", ".go": "go", ".rb": "ruby", ".rs": "rust"}


def layout(doc):
    with open(os.path.join(HERE, "layouts", doc + ".json"), encoding="utf-8") as f:
        return json.load(f)


def cell(s):
    return str(s).replace("|", "\\|").replace("\n", " ").strip()


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


class Ctx:
    def __init__(self, root, doc):
        self.root = root
        self.fr = os.path.join(root, ".framer")
        self.doc = doc
        self.facts = factlib.load(root)
        self.records = prose.load(root, doc)
        self.by_slot = {}
        # A slot id holds its section's name. "Frank's answers" became
        # "User's answers" (testFramer-1mq.14), so older records still land.
        for r in self.records:
            self.by_slot.setdefault(canon.user_words(r.get("slot", "")), []).append(r)
        for v in self.by_slot.values():
            v.sort(key=lambda r: (r.get("order", 0), r["id"]))
        closed = read(os.path.join(self.fr, "docs", "closed")).strip()
        try:
            pending = layout(doc).get("pending", PENDING)
        except (OSError, ValueError):
            pending = PENDING
        self.empty = (replay_cut(doc) if closed == "replay" else CUT) if closed else pending
        self.stale = []  # (id, slot, marker)
        import review
        self.disputes = review.problems(root, doc, self.facts)

    def v(self, key, default=None):
        f = self.facts.get(key)
        return default if f is None or f.get("value") is None else f["value"]

    def has(self, key):
        return self.v(key) is not None

    def in_explore(self, path):
        """False when Explore's tree.json is written and holds no such file, else True.

        Run bp-pc2's RECON linked the hotspot setup.py, which has no mutants
        and no coverage, so Explore has no page for it and the export check
        failed the link (testFramer-1mq.5, testFramer-own.272). Before explore.py writes the tree,
        every file links, as before."""
        if getattr(self, "_xfiles", False) is False:
            self._xfiles = explore_files(self.root)
        return self._xfiles is None or path in self._xfiles or self.file_id(path) in self._xfiles

    def file_id(self, path):
        """The Explore file id for a SUT path: its basename, or the path when two files share it.

        Run demo-qs-2 linked explore/file/__init__.py, which names two files."""
        base = os.path.basename(path)
        if getattr(self, "_bases", None) is None:
            self._bases = {}
            for d, dirs, files in os.walk(os.path.join(self.root, "sut")):
                dirs[:] = [x for x in dirs if not x.startswith(".") and x not in ("node_modules", "__pycache__")]
                for f in files:
                    self._bases[f] = self._bases.get(f, 0) + 1
        if self._bases.get(base, 0) > 1 and path.startswith("sut/"):
            return path
        return base

    def text(self, rec, field="text"):
        """A record's field rendered with current values, autolinked, and its stale marker."""
        return autolink(self, prose.render_text(self.root, self.facts, rec.get(field) or ""))

    def mark(self, rec):
        stale, false, _ = prose.state(self.root, self.facts, rec)
        disputes = [p for i, p in self.disputes if i == rec["id"] and p.startswith("Disputed:")]
        if stale or false or disputes:
            m = " ".join(filter(None, [prose.marker(stale, false) if (stale or false) else "", " ".join(disputes)]))
            self.stale.append((rec["id"], rec.get("slot", ""), m))
            return f" _({m})_"
        return ""

    def note(self, section, key, default):
        """The row note: a prose record for the row, else the builder's line."""
        rec = (self.by_slot.get(f"{section}/note/{key}") or [None])[0]
        if rec is None:
            return default
        if rec.get("cut"):
            return default
        return self.text(rec) + self.mark(rec)


def fault_why(c, *keys):
    """The open watch fault's sentence a measure fact of keys carries (facts.py watch_facts), or "".

    In smoke run cc-smoke-1 the per-merge mutation preflight failed at T+41,
    and PRESENT said a bare "not measured" (testFramer-6w8.24)."""
    for k in keys:
        f = c.facts.get(k) or {}
        if f.get("fault") and f.get("why"):
            return with_names(c, clean_text(f["why"]))
    return ""


def not_measured(c, *keys):
    """not measured, with the reason when an open watch fault broke the measure."""
    w = fault_why(c, *keys)
    return f"not measured: {w}" if w else "not measured"


def autolink(ctx, text):
    """A backticked SUT file or harness test in prose links into Explore."""
    subjects = {}
    for f in ctx.facts.values():
        s = f.get("subject")
        if not s:
            continue
        if "::" in s:
            subjects[s.rsplit("::", 1)[1]] = f"{EXPLORE}/test/{s}"
        elif ctx.in_explore(s):
            subjects[os.path.basename(s)] = f"{EXPLORE}/file/{ctx.file_id(s)}"

    def sub(m):
        tok = m.group(1)
        return f"[`{tok}`]({subjects[tok]})" if tok in subjects else m.group(0)
    return re.sub(r"(?<!\[)`([^`]+)`(?!\])", sub, text)


def explore_files(root):
    """Every key and path of a file in Explore's tree.json, or None when the run has no tree yet."""
    try:
        with open(os.path.join(root, ".framer", "viewer", "explore", "tree.json"), encoding="utf-8") as f:
            tree = json.load(f)
    except (OSError, ValueError):
        return None
    return {str(x) for g in (tree.get("project") or {}).get("groups") or [] for fl in g.get("files") or []
            for x in (fl.get("key"), fl.get("path")) if x}


def skipped(c, n=None, layer=None):
    """'2 skipped: expected failure 2', themes from the junit files, or the bare count without them."""
    skips = [k for k in c.v("harness.skips", []) if layer is None or k["layer"] == layer]
    n = len(skips) if n is None else n
    th = {}
    for k in skips:
        th[k["kind"]] = th.get(k["kind"], 0) + 1
    if not n:
        return "0 skipped"
    if list(th) == ["expected failure"] and th["expected failure"] == n:
        return f"{n} expected to fail, each recording a bug that fails until it's fixed"
    if sum(th.values()) == n:
        return f"{n} skipped: " + ", ".join(f"{k} {v}" for k, v in th.items())
    return f"{n} skipped, themes not measured"


def notes(rows):
    return [""] + [f"- **{k}:** {n}" for k, n in rows] if rows else []


def table(header, rows):
    return [header, "|" + "|".join("---" for _ in header.strip("|").split("|")) + "|"] + rows


def reach_words(c):
    """What every mutant count counts: made, run, left out and scored, or "" with no count (testFramer-1mq.14)."""
    return canon.mutant_scope(c.v)


def harness_count(c):
    """'22 tests, 31 test runs in all, in 3 layers': tests are functions, a run is one per input set."""
    t, r = c.v("trace.tests"), c.v("harness.runs")
    lay = f"in {c.v('harness.layer_count')} layer{'s' if c.v('harness.layer_count') != 1 else ''}"
    if t is None:
        return f"{r} test runs in all, {lay}"
    return f"{t} tests, {r} test runs in all, {lay}" if r != t else f"{t} tests {lay}"


def layer_count(c, layer, runs, by):
    """'17 tests, 24 test runs' for one layer, or the runs alone when no trace counts its tests."""
    t = c.v(f"harness.layer.{layer}.tests")
    t = t if t is not None else (sum(by.values()) if by else None)
    if t is None:
        return f"{runs} test runs"
    return f"{t} test{'s' if t != 1 else ''}" + (f", {runs} test runs" if runs != t else "")


# --- builders: each returns markdown lines from facts ---

# What before and after mean on every page. Gain.sh joins recon's measure of
# the project's own tests with a run of the new tests alone at the end. Run
# demo-qs-2 said both were measured at the end (cold-read panel 2).
BEFORE_AFTER = ("Before is the project's own tests, as recon measured them at the start. After counts a line, "
                "branch or mutant when either that measure or a run of the new tests alone at the end covers or "
                "kills it.")


def runs_words(c):
    """How test runs relate to tests, from the counts. Run demo-qs-2 said more runs than tests at 32 and 32."""
    runs, tests = c.v("harness.runs"), c.v("trace.tests")
    if runs is None or tests is None:
        return "A test runs once per input set, so a count of test runs can differ from a count of tests."
    if runs == tests:
        return "A test runs once per input set. Here each test ran once."
    return f"A test runs once per input set, so the {tests} tests made {runs} test runs."


def b_present_glance(c):
    rows = []
    if c.has("beads.merged"):
        rows.append(("Done", "Beads merged",
                     f"{c.v('beads.merged')} merged: capability {c.v('beads.merged_capability')}, test {c.v('beads.merged_test')}",
                     "[BUILD.md](BUILD.md#merge-timeline)", "A bead is one planned task, usually one test. Each one's row and merge time are in BUILD.md."))
    if c.has("gain.lines.before_pct"):
        rows.append(("Found", "Line coverage", f"{c.v('gain.lines.before_pct')}% before, {c.v('gain.lines.after_pct')}% after",
                     "[gain.md](gain.md)", "The share of the project's code lines some test runs. " + BEFORE_AFTER))
    if c.v("gain.mutants.state") == "measured":
        lo, hi = c.v("gain.mutants.after.lo_pct"), c.v("gain.mutants.after.hi_pct")
        after = f"{lo}%" if lo == hi else f"{lo}% to {hi}%"
        rows.append(("Found", "Mutants killed", f"{c.v('gain.mutants.before_pct')}% before, {after} after",
                     "[gain.md](gain.md)", "A mutant is a copy of the code with one small planted change. It's killed when a "
                     "test fails on it. Each rate counts out of the scored mutants. " + (reach_words(c) or
                     f"{c.v('gain.mutants.scored')} scored mutants.")))
    elif c.has("gain.mutants.state"):
        word = "Failed" if c.v("gain.mutants.state") == "failed" else "Pending"
        w = fault_why(c, "gain.mutants.state")
        rows.append((word, "Mutants killed", f"final run {c.v('gain.mutants.state')}" + (f": {w}" if w else ""), "[gain.md](gain.md)",
                     "The final mutant run gave no score, so this doc gives none."))
    if c.v("beads.unfinished"):
        rows.append(("Unfinished", "Beads not merged", f"{c.v('beads.unfinished')} left unfinished at " + stop_words(c),
                     "[BUILD.md](BUILD.md#beads)", "Each one is in BUILD.md's Beads section with what it would have tested."))
    if c.has("harness.result"):
        word = "Passed" if c.v("harness.result") == "pass" else "Failed"
        rows.append((word, "Harness run", harness_count(c) + ", " + skipped(c, c.v("harness.skipped")),
                     "[summary.json](../harness/results/summary.json)",
                     "The last full run of the new tests (harness/run) on the main branch. " + runs_words(c)))
    out = table("| Status | Item | Fact | Confirm |",
                [f"| **{a}** | {b} | {cell(f)} | {d} |" for a, b, f, d, _ in rows])
    return out + notes([(b, c.note("", b, n)) for _, b, _, _, n in rows])


def b_slow_line(c):
    out = []
    for t in c.v("slow.tests", []):
        name = t["test"].rsplit("::", 1)[-1]
        res = {"passed": "passed at wrap", "failed": "failed at wrap"}.get(t.get("wrap"), "not run at wrap")
        out.append(f"Slow test {name}: {res}.")
    return out


def b_start_expected(c):
    if not c.has("harness.result"):
        return ["**Expected:** not measured. harness/results/summary.json isn't written."]
    parts = []
    for l in c.v("harness.layers", []):
        n = l.get("tests") or 0
        s = f"{l['layer']} {n} test{'s' if n != 1 else ''}"
        if l.get("skipped"):
            s += f" with {skipped(c, l['skipped'], l['layer'])}"
        parts.append(s)
    return ["**Expected,** from the last run's summary.json:", "", "```text",
            f"harness: {c.v('harness.result')} ({', '.join(parts)})", "```"]


def b_start_table(c):
    word = "Passed" if c.v("harness.result") == "pass" else ("Failed" if c.has("harness.result") else "Pending")
    confirm = ("[summary.json](../harness/results/summary.json)" if c.has("harness.result")
               else "[run](../harness/run)")
    rows = [f"| **{word}** | `harness/run` | runs every layer present, cheapest first, and exits 0 only when all pass | "
            f"{confirm} |"]
    return table("| Status | Line | Why | Confirm |", rows) + notes(
        [("`harness/run`", c.note("Start it", "harness/run", "It runs every group of tests, so no group can fail unseen."))])


def layer_tests(c, layer):
    rows = [r for r in c.v("trace.rows", []) if r["file"].startswith(f"harness/{layer}/")]
    by = {}
    for r in rows:
        stem = os.path.splitext(os.path.basename(r["file"]))[0].removeprefix("test_")
        by[stem] = by.get(stem, 0) + 1
    ids = []
    for r in rows:
        ids += re.findall(r"\b(?:doc|inv|dict|char)-\d+\b", r.get("oracle") or "")
    return by, list(dict.fromkeys(ids))


def b_layers_mermaid(c):
    layers = [l["layer"] for l in c.v("harness.layers", [])]
    if not layers:
        return []
    return ["```mermaid", "flowchart TD"] + [f'  run["harness/run"] --> {l}' for l in layers] + ["```"]


def b_layers(c):
    layers = c.v("harness.layers", [])
    if not layers:
        return ["Not measured. harness/results/summary.json isn't written."]
    rows, ns = [], []
    for l in layers:
        by, ids = layer_tests(c, l["layer"])
        theme = ", ".join(f"{k.replace('_', ' ')} {v}" for k, v in by.items())
        word = "Done" if l.get("result") == "pass" else "Failed"
        n = l.get("tests") or 0
        rows.append(f"| **{word}** | {l['layer']} | {layer_count(c, l['layer'], n, by)}" + (f": {theme}" if theme else "") +
                    f" | {', '.join(ids) or 'none'} | [summary.json](../harness/results/summary.json) |")
        default = (f"{layer_count(c, l['layer'], n, by)}, {skipped(c, l.get('skipped') or 0, l['layer'])}, "
                   f"{l.get('seconds') or 0} s in the last run.")
        if by and sum(by.values()) != n:
            default += " A test runs once per input set, so there are more runs than tests."
        ns.append((l["layer"], c.note("Harness layers", l["layer"], default)))
    return table("| Status | Layer | Tests | Checks | Confirm |", rows) + notes(ns)


def b_added_lead(c):
    if not c.has("gain.lines.delta"):
        w = fault_why(c, "gain.lines.delta")
        return [f"Not measured: {w}." if w else "Not measured. gain.md isn't written."]
    lo = "at least " if c.v("gain.lines.lower_bound") else ""
    out = [f"The harness adds {lo}{c.v('gain.lines.delta')} lines, {c.v('gain.lines.points'):+} points: "
           f"{c.v('gain.lines.before_pct')}% before, {lo}{c.v('gain.lines.after_pct')}% after."]
    miss = c.v("gain.lines.missing_covers")
    if miss:
        out += ["", f"Harness alone and after are lower bounds: {len(miss)} harness test"
                f"{'s have' if len(miss) != 1 else ' has'} no coverage report: " + ", ".join(f"`{m}`" for m in miss) + "."]
    return out


def b_added(c):
    if not c.has("gain.lines.delta"):
        return []
    n = c.v("gain.lines.total")

    def lc(k):
        lo = "at least " if c.v("gain.lines.lower_bound") and k != "before" else ""
        return (f"{lo}{c.v(f'gain.lines.{k}')} of {n}, {c.v(f'gain.lines.{k}_pct')}%" if c.has(f"gain.lines.{k}")
                else cell(not_measured(c, f"gain.lines.{k}")))
    rows = [f"| **Found** | Lines | {lc('before')} | {lc('alone')} | {lc('after')} | {c.v('gain.lines.delta'):+d} |"]
    ns = [("Lines", c.note("What the harness added", "Lines", "Before is the project's own tests. Harness alone is only "
                           "the new tests. After is both together."))]
    if c.has("gain.branches.before"):
        bn = c.v("gain.branches.total")

        def bc(k):
            return f"{c.v(f'gain.branches.{k}')} of {bn}, {c.v(f'gain.branches.{k}_pct')}%" if c.has(f"gain.branches.{k}") else "not measured"
        d = c.v("gain.branches.after", 0) - c.v("gain.branches.before", 0)
        rows.append(f"| **Found** | Branches | {bc('before')} | {bc('alone')} | {bc('after')} | {d:+d} |")
        ns.append(("Branches", c.note("What the harness added", "Branches", "Branches some test takes, out of all of them. A branch is one way through an if or a loop.")))
    elif c.has("gain.branches.before_pct"):
        rows.append(f"| **Found** | Branches | {c.v('gain.branches.before_pct')}% | see gain.md | "
                    f"{c.v('gain.branches.after_pct')}% | see gain.md |")
        ns.append(("Branches", c.note("What the harness added", "Branches", "From gain.md's Branches line, with no counts.")))
    state = c.v("gain.mutants.state")
    if state == "measured":
        t = c.v("gain.mutants.scored")
        lo, hi = c.v("gain.mutants.after.lo"), c.v("gain.mutants.after.hi")
        plo, phi = c.v("gain.mutants.after.lo_pct"), c.v("gain.mutants.after.hi_pct")
        after = f"{lo} of {t}, {plo}%" if lo == hi else f"{lo} to {hi} of {t}, {plo}% to {phi}%"
        rows.append(f"| **Found** | Mutants killed | {c.v('gain.mutants.before')} of {t}, {c.v('gain.mutants.before_pct')}% | "
                    f"see gain.md | {after} | {lo - c.v('gain.mutants.before'):+d}"
                    + (f" to {hi - c.v('gain.mutants.before'):+d}" if hi != lo else "") + " |")
        ns.append(("Mutants killed", c.note("What the harness added", "Mutants killed",
                   "Out of the scored mutants. " + reach_words(c)
                   + (" The after count is a range: its high end adds each mutant not rerun after the last merge, "
                      "since a newer test could still kill it." if hi != lo else ""))))
        # Shown only when it differs from the whole score, else it repeats
        # the row above (testFramer-1mq.14).
        if c.has("gain.mutants.reach.total") and c.v("gain.mutants.reach.total") != t:
            rn = c.v("gain.mutants.reach.total")
            rows.append(f"| **Found** | Mutants killed where the harness runs | {c.v('gain.mutants.reach.before')} of {rn}, "
                        f"{c.v('gain.mutants.reach.before_pct')}% | see gain.md | {c.v('gain.mutants.reach.after')} of {rn}, "
                        f"{c.v('gain.mutants.reach.after_pct')}% | "
                        f"{c.v('gain.mutants.reach.after') - c.v('gain.mutants.reach.before'):+d} |")
            ns.append(("Mutants killed where the harness runs", c.note(
                "What the harness added", "Mutants killed where the harness runs",
                "Only the scored mutants on code a merged test runs. It shows the harness's strength there, not the "
                "whole score.")))
    elif state:
        word = "Failed" if state == "failed" else "Pending"
        w = fault_why(c, "gain.mutants.state")
        rows.append(f"| **{word}** | Mutants killed | see gain.md | see gain.md | {cell(state + (': ' + w if w else ''))} | none |")
        ns.append(("Mutants killed", f"The final mutant run is {state}, so no after score is given."))
    (fb, fa, ff, fn), (kp, kn) = history_counts(c)
    if fn:
        rows.append(f"| **Found** | Past bug fixes with a test | {fb} of {fn} | {fa} of {fn} | {ff} of {fn} | {ff - fb:+d} |")
        ns.append(("Past bug fixes with a test", c.note(
            "What the harness added", "Past bug fixes with a test",
            f"Regression tests for {ff - fb} past bugs, from the project's history. {fn - fb} of its {fn} fixes "
            "came with no test, so nothing stopped those bugs from coming back.")))
    if kn:
        rows.append(f"| **Found** | Open bug reports pinned | 0 of {kn} | {kp} of {kn} | {kp} of {kn} | {kp:+d} |")
        ns.append(("Open bug reports pinned", c.note(
            "What the harness added", "Open bug reports pinned",
            "A pinned report is a test expected to fail until the project fixes the bug. It turns red once the fix lands.")))
    out = table("| Status | Measure | Before | Harness alone | After | Gain |", rows) + notes(ns)
    left = c.v("gain.mutants.left_out")
    if left:
        out += [""] + left_out_words(c, left)
    return out


def left_out_words(c, lines):
    """gain.md's tests the mutation runs left out, with each table row as a linked sentence.

    A PRESENT table must have the template's columns, and a row names a test
    only with its Explore link. Run bp-pc2's PRESENT pasted gain.md's Test,
    Left out by and Reason table as is, and docs-check failed it (testFramer-1mq.5).
    The reason is the failure's own words, so it goes in a code span."""
    out, rows = [], []
    for line in lines:
        if not line.startswith("|"):
            out.append(line)
            continue
        cells = [x.strip() for x in line.strip().strip("|").split("|")]
        m = re.fullmatch(r"`([^`]+)`", cells[0]) if cells else None
        if m:
            rows.append((m.group(1), cells[1] if len(cells) > 1 else "", "|".join(cells[2:]).replace("`", "'")))
    for t, by, why in rows:
        link = f"[`{t.rsplit('::', 1)[-1]}`]({EXPLORE}/test/{t})"
        out.append(f"Left out: {link}" + (f", by {by}" if by else "") + (f", failing with `{why}`" if why else "") + ".")
    return [" ".join(out)] if out else []


def b_added_modules(c):
    mods = sorted({k.split(".")[2] for k in c.facts if k.startswith("gain.module.") and k.count(".") == 2})
    if not mods:
        return []
    surv = {}
    for r in c.v("survivors.rows", []):
        if r.get("state") == "left":
            surv[r["file"]] = surv.get(r["file"], 0) + 1
    rows, ns = [], []
    for m in mods:
        p = f"gain.module.{m}"
        path = c.v(p)
        base = os.path.basename(path)
        n = c.v(f"{p}.total") or 0
        pct = (lambda k: f"{round(100 * c.v(f'{p}.{k}') / n, 1)}%" if n else "not measured")
        g = c.v(f"{p}.gain")
        word = "Found"
        left = surv.get(path, 0 if c.has("survivors.rows") else None)
        stem = os.path.splitext(base)[0]
        mk = f"gain.mutants.module.{stem}"
        kills = (f"{c.v(mk + '.before')} of {c.v(mk + '.run')}, {c.v(mk + '.after')}" if c.has(mk + ".run")
                 else "not mutated" if c.has("gain.mutants.scored") else "not measured")
        # A file recon didn't mutate has no survivors to count, not 0 (run demo-qs-2's reports.py).
        if kills == "not mutated":
            left = "none, not mutated"
        rows.append(f"| **{word}** | [`{base}`]({EXPLORE}/file/{c.file_id(path)}) | {pct('before')}, {pct('after')} | {kills} | "
                    f"{left if left is not None else 'not measured'} |")
        ns.append((f"`{base}`", c.note("What the harness added", m,
                   f"{c.v(f'{p}.before')} of {n} lines before, {c.v(f'{p}.after')} after, {g:+d}. "
                   f"The harness alone runs {c.v(f'{p}.alone')}.")))
    other = c.v("gain.other_files.gain")
    if other:
        risk = {os.path.splitext(os.path.basename(c.v(f"gain.module.{m}") or ""))[0] for m in mods}
        stems = sorted({k.split(".")[3] for k in c.facts if re.match(r"^gain\.mutants\.module\.[^.]+\.run$", k)} - risk)
        okills = "not measured"
        if stems:
            ob = sum(c.v(f"gain.mutants.module.{st}.before") or 0 for st in stems)
            oa = sum(c.v(f"gain.mutants.module.{st}.after") or 0 for st in stems)
            orun = sum(c.v(f"gain.mutants.module.{st}.run") or 0 for st in stems)
            okills = f"{ob} of {orun}, {oa}"
        oleft = sum(1 for r in c.v("survivors.rows", []) if r.get("state") == "left" and
                    os.path.splitext(os.path.basename(r.get("file") or ""))[0] in stems) if c.has("survivors.rows") else None
        rows.append(f"| **Found** | other files | not in gain.md's module table | {okills} | "
                    f"{oleft if oleft is not None else 'not measured'} |")
        ns.append(("other files", c.note("What the harness added", "other files",
                   f"{other:+d} of the {c.v('gain.lines.delta'):+d} lines gained sit outside the risk modules above.")))
    return table("| Status | Module | Lines before, after | Mutants killed before of those scored, after | Survivors left, no test written |", rows) + notes(ns)


def b_why_lead(c):
    if not c.has("trace.tests"):
        return ["Not measured. harness/trace.tsv isn't written. [TRACE.md](../harness/TRACE.md)"]
    d = c.v("trace.drivers", {})
    tally = ", ".join(f"{v} {k}" for k, v in sorted(d.items(), key=lambda kv: -kv[1]))
    return [f"Each test names its driver, the reason it was written. Counted once each, by the first reason listed, "
            f"the {c.v('trace.tests')} tests are: {tally}. [TRACE.md](../harness/TRACE.md)"]


def b_why_stakes(c):
    rows_in = c.v("trace.rows", [])
    if not rows_in:
        return []
    groups = {}
    for r in rows_in:
        first = re.split(r",\s*", r["driver"])[0] if r["driver"] else "none"
        m = re.match(r"^stake (\d+)", first)
        kind = first.split(" ")[0]
        kind = "doc" if re.match(r"^(doc|inv|dict|char)-\d+$", kind) else kind
        key = f"stake {m.group(1)}" if m else f"no stake: {kind}"
        groups.setdefault(key, []).append(r)
    rows, ns = [], []
    for key, rs in groups.items():
        k = sum(int(r["kills"] or 0) for r in rs)
        kr = sum(int(r["kills_run"] or 0) for r in rs)
        rp = sum(int(r["reruns_passed"] or 0) for r in rs)
        rr = sum(int(r["reruns_run"] or 0) for r in rs)
        rows.append(f"| **Found** | {stake_link(c, key)} | {len(rs)} | {k} of {kr} run against them | {rp}/{rr} | "
                    f"{trace_link(c, '#by-stake')} |")
        ns.append((key, c.note("Why each test exists", key, "Tests: " + ", ".join(f"`{r['test']}`" for r in rs) + ".")))
    out = table("| Status | Stake | Tests | Mutants killed | Reruns | Confirm |", rows)
    return out + [autolink(c, l) for l in notes(ns)]


def trace_link(c, frag=""):
    """TRACE.md once trace.sh wrote it, else the trace.tsv the rows come from."""
    if os.path.isfile(os.path.join(c.root, "harness", "TRACE.md")):
        return f"[TRACE.md](../harness/TRACE.md{frag})"
    return "[trace.tsv](../harness/trace.tsv)"


def stake_link(c, key):
    """'stake 2' links into Explore when stakes.md has that stake, as docs.md asks of a row."""
    m = re.match(r"^stake (\d+)$", key)
    if m and int(m.group(1)) <= (c.v("stakes.count") or 0):
        return f"[{key}]({EXPLORE}/stake/stake-{m.group(1)})"
    return key


# A link, a code span or a stake name, so link_stakes leaves the first two be.
STAKE_TOKEN = re.compile(r"\[[^\]]*\]\([^)\s]*\)|`[^`]*`|(?<![\w-])stake \d+\b")


def link_stakes(c, row):
    """row with each bare "stake N" linked, as docs-check asks of a table row.

    Rows quote worker briefs and pick answers, which name stakes in plain
    words. Run demo-qs-1 failed docs-check on 6 such rows, and no prose
    record could fix them (testFramer-own.252)."""
    return STAKE_TOKEN.sub(lambda m: stake_link(c, m.group(0)) if m.group(0).startswith("stake") else m.group(0), row)


def b_redundant(c):
    rows_in = c.v("trace.rows")
    if c.v("trace.redundant") is None:
        return ["Not measured. harness/trace.tsv has no redundancy verdicts, since TRACE's covers, reruns and kills "
                "didn't run."]
    n = len(rows_in)
    m = c.v("trace.measured")
    red = [r for r in rows_in if r["verdict"] == "redundant"]
    flag = [r for r in rows_in if r["flag"] and r["verdict"] == "keep"]
    if n and not m:
        return [f"Not measured. None of the {n} harness tests has a redundancy verdict, since a TRACE measure (covers, "
                "reruns or kills) is missing. [TRACE.md](../harness/TRACE.md#redundancy)"]
    if m < n:
        lead = (f"{len(red)} of the {m} measured harness tests {'is' if len(red) == 1 and m == 1 else 'are'} redundant, "
                f"with no unique kill and no unique line or branch. Not measured for {n - m} of {n}, since a TRACE measure "
                "is missing.")
    else:
        lead = (f"{len(red)} of {n} harness tests {'is' if len(red) == 1 else 'are'} redundant, with no unique kill and no "
                "unique line or branch.")
    if flag:
        lead += f" Mutants can't distinguish {len(flag)} from another test."
    out = [lead + " [TRACE.md](../harness/TRACE.md#redundancy)"]
    full = {r["file"].removeprefix("harness/") + "::" + r["test"]: r["file"] + "::" + r["test"] for r in rows_in}

    def link(tid):
        return f"[`{tid}`]({EXPLORE}/test/{tid})"
    rows, ns = [], []
    for r in red + flag:
        tid = r["file"] + "::" + r["test"]
        lb = f"{r.get('only') or 0}, {r.get('only_branches') or 0}"
        if r["flag"] and r["verdict"] == "keep":
            other = full.get(r["flag"].rsplit(" from ", 1)[-1], r["flag"].rsplit(" from ", 1)[-1])
            word, verdict = "Open", f"mutants can't distinguish it from {link(other)}"
            note = ("It runs code the other test doesn't, but each mutant it kills also dies to that test. "
                    "That points at a gap in the mutants more than a wasted test.")
        else:
            word, verdict = "Found", "redundant"
            note = "Other tests kill every mutant it kills and run every line and branch it runs."
            if r["flag"]:
                twin = r["flag"].split("same kills as ", 1)[-1].split(", drop", 1)[0]
                verdict = f"redundant, same kills as {link(full.get(twin, twin))}"
                note += " Its twin is redundant the same way, so drop one of the two, not both."
        rows.append(f"| **{word}** | {link(tid)} | {r.get('kills') or 0} | {r.get('unique_kills') or 0} | {lb} | {verdict} | "
                    "[TRACE.md](../harness/TRACE.md#redundancy) |")
        ns.append((f"`{tid}`", c.note("Redundant tests", tid, note)))
    if rows:
        out += [""] + table("| Status | Test | Kills | Unique kills | Unique lines, branches | Verdict | Confirm |", rows) + notes(ns)
    return out


def b_gaps_lead(c):
    pins = c.v("audit.pins_wording")
    def n(key, what):
        return f"{c.v(key)} {what}" if c.has(key) else f"{what}: not measured"
    sk = c.v("plan.skipped")
    layers = {}
    for nd in c.v("plan.nodes", []):
        if nd.get("skipped"):
            ly = nd.get("layer") or nd.get("kind") or "other"
            layers[ly] = layers.get(ly, 0) + 1
    th = ": " + ", ".join(f"{k} {v}" for k, v in layers.items()) if sum(layers.values()) == sk else ""
    parts = ([f"{sk} beads left out of the plan{th}"] if sk else []) + [n("beads.unfinished", "beads left unfinished at the build's stop"), ("test runs " + skipped(c, c.v("harness.skipped"))) if c.has("harness.skipped") else "skips: not measured"]
    parts.append(f"{pins} tests check exact message wording" if pins is not None
                 else "the check for tests that pin exact message wording: not measured")
    return [", ".join(parts) + ". [BUILD.md](BUILD.md#gaps-and-skips)"]


def b_gaps(c):
    rows, ns = [], []
    for k in sorted(k for k in c.facts if re.match(r"^bead\.[^.]+$", k)):
        bid = c.v(k)
        if c.v(f"{k}.status") == "skipped":
            node = next((n for n in c.v("plan.nodes", []) if n.get("id") == bid), {})
            name = f"{c.v(f'{k}.title')} ({bid})"
            rows.append(f"| **Skipped** | {cell(name)} | left out of the plan | [plan.json](plan.json) |")
            ns.append((name, c.note("Gaps and skips", bid, clean_text(node.get("why")) or "The planner left it out and gave no reason.")))
            continue
        if c.v(f"{k}.status") != "deferred":
            continue
        name = f"{c.v(f'{k}.title')} ({bid})"
        rows.append(f"| **Unfinished** | {cell(name)} | not finished by the build's stop | [BUILD.md](BUILD.md#beads) |")
        proves = c.v(f"{k}.proves")
        ns.append((name, c.note("Gaps and skips", bid, plan_proves(proves) if proves else
                                "No brief, since no worker finished it. Its bead holds the plan.")))
    for r in c.v("audit.rows", []):
        name = f"`{r['test']}`"
        rows.append(f"| **Risk** | {name} | checks exact message wording | [value audit](value-audit.tsv) |")
        ns.append((name, c.note("Gaps and skips", r["test"], clean_text(r["why"]))))
    for rec in c.by_slot.get("Gaps and skips/gaps", []):
        if rec.get("cut"):
            continue
        word = rec.get("status") or "Risk"
        fact = prose.render_text(c.root, c.facts, rec.get("fact") or "") or "see the note"
        rows.append(f"| **{word}** | {cell(c.text(rec, 'gap'))} | {cell(fact)} | {rec.get('confirm') or '[guide.md](guide.md)'} |")
        ns.append((prose.render_text(c.root, c.facts, rec.get("gap") or ""), c.text(rec) + c.mark(rec)))
    if not rows:
        return ["No gaps recorded."]
    out = table("| Status | Gap | Fact | Confirm |", [autolink(c, r) for r in rows])
    return out + [autolink(c, l) for l in notes(ns)]


# The fact words stay as docs-check's RESERVE_WORDS has them.
RESERVE_STATE = {"reserve": ("Reserve", "left in reserve"), "pulled": ("Unfinished", "started, not finished"),
                 "merged": ("Done", "merged"), "started": ("Unfinished", "started, not finished")}


def b_reserve(c):
    rs = c.v("reserve.rows", [])
    if not rs:
        return ["No reserve beads."]
    tally, rows, ns = {}, [], []
    for r in rs:
        word, fact = RESERVE_STATE.get(r["state"], ("Open", r["state"]))
        tally[fact] = tally.get(fact, 0) + 1
        if r["state"] == "reserve" and r["reason"]:
            fact += ": " + clean_text(r["reason"])
        name = f"{re.sub(r'  +', ' ', r['title'])} ({r['id']})"
        rows.append(f"| **{word}** | {cell(name)} | {r['rank']} | {r['estimate']} min | {cell(fact)} | [queue](reserve.tsv) |")
        ns.append((name, c.note("Reserve", r["id"], ("Reason: " + clean_text(r["reason"])) if r["reason"] else
                                f"Its state in the reserve list: {r['state']}.")))
    lead = (f"Reserve beads are extra tasks held back, started only if time allows. {len(rs)} reserve "
            f"bead{'s' if len(rs) != 1 else ''}: " + ", ".join(f"{k} {v}" for k, v in tally.items()) + ".")
    return [lead, ""] + table("| Status | Item | Rank | Estimate | Fact | Confirm |", rows) + notes(ns)


SURV_STATUS = {"test-killed": "Done", "killed": "Done", "test-survived": "Reworked", "test-open": "Pending",
               "accepted": "Accepted", "left": "Open"}
SURV_FACT = {"test-killed": "turned into a test and killed", "killed": "killed by another test",
             "test-survived": "survived the kill check", "test-open": "turned into a test, not merged",
             "accepted": "accepted", "left": "left"}


def b_survivors(c):
    rs = c.v("survivors.rows")
    if rs is None:
        return []
    rows, ns = [], []
    for r in rs:
        fact = SURV_FACT.get(r["state"], r["state"]) + (f" ({r['bead']})" if r["bead"] else "") + \
            (": " + clean_text(r["reason"]) if r["reason"] else "")
        key = f"`{r['id']}` at {r['file']}:{r['line']}"
        at = f"#L{r['row']}" if r.get("row") else ""
        rows.append(f"| **{SURV_STATUS.get(r['state'], 'Open')}** | {key} | `{cell(r['change'])}` | {cell(fact)} | "
                    f"[survivors](survivors.tsv{at}) |")
        ns.append((key, f"Kind of change: {r['class'] or 'unknown'}. State in survivors.tsv: {r['state']}."))
    return [c.v("survivors.count_line") or "", ""] + table("| Status | Survivor | Change | Fact | Confirm |", rows) + notes(ns)


def b_gate_reads(c):
    if not c.has("gate.auto"):
        return ["Not measured. gate-log.md isn't written."]
    return ["Every task passes scripted checks, called the gate, before it merges. Some also wait for the user to read them. " +
            gate_counts(c.v('gate.auto'), c.v('gate.live'), c.v('gate.read')) + ". [gate log](gate-log.md)"]


def gate_counts(auto, live, read):
    """The gate counts line, as docs-check's check_queue asks for it."""
    return (f"{auto} merged on their checks alone, {live} read by the user before merging, "
            f"{read} of {auto} read since")


def filled(c, name):
    """Whether the named file in the run's .framer exists and holds no <angle> placeholder line left from its template.

    Run demo-qs-2 linked guide.md and questions.md as content while both
    were unfilled templates."""
    try:
        with open(os.path.join(c.root, ".framer", name), encoding="utf-8") as f:
            text = re.sub(r"<!--.*?-->", "", f.read(), flags=re.S)
    except OSError:
        return False
    return not re.search(r"^\s*\|?\s*<[A-Za-z][^>]*>", text, re.M) and not re.search(r"^##[^\n]*\n\s*(?=##|\Z)", text, re.M)


def b_sources(c):
    rows = ["| [BUILD.md](BUILD.md) | the build record |", "| [RECON.md](RECON.md) | recon, the first look at the project, with the user's answers and the doc and code conflicts |"]
    if filled(c, "guide.md"):
        rows.append("| [guide.md](guide.md) | architecture, layer map, full gap list |")
    if filled(c, "questions.md"):
        rows.append("| [questions.md](questions.md) | likely questions about the harness, each with a short answer |")
    rows.append("| [facts.json](docs/facts.json) | every value in this doc, with its source |")
    if os.path.isfile(os.path.join(c.root, "harness", "TRACE.md")):
        rows.append("| [TRACE.md](../harness/TRACE.md) | why each test exists, with its measures |")
    return table("| File | Holds |", rows)


def glossary():
    try:
        with open(os.path.join(HERE, "layouts", "terms.json"), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def used_terms(body, gloss=None):
    """The glossary terms a page's text uses, in glossary order (testFramer-1mq.12).

    body is markdown or plain text. A status word counts only as a bold
    status cell, as **Done**, since "read" or "open" in a sentence isn't the
    status. A term ending in - or + is a prefix, as char- in char-3 or T+ in
    T+12. A jargon.json pattern also brings in the term it maps to, so a
    page that says "hotspots" defines hotspot."""
    gloss = glossary() if gloss is None else gloss
    text = page_text(body)
    plain = text.lower()
    found = set(jargon_found(text)[0])
    out = []
    for term, meaning in gloss.items():
        if meaning.startswith("status word:"):
            hit = re.search(r"\*\*" + re.escape(term) + r"\*\*", body)
        elif term.endswith(("-", "+")):
            hit = re.search(r"(?<![\w-])" + re.escape(term.lower()) + r"(?:\d|(?:doc|char|inv|dict)-\d)", plain)
        elif term[0].islower() or not term[0].isalpha():
            hit = re.search(r"(?<![\w-])" + re.escape(term.lower()) + r"s?(?![\w])", plain)
        else:
            hit = re.search(r"(?<![\w-])" + re.escape(term) + r"s?(?![\w])", text)
        if hit or term in found:
            out.append(term)
    return out


def b_terms(c, body):
    gloss = glossary()
    out = [f"- **{t}:** {gloss[t]}" for t in used_terms(body, gloss)]
    if "bead" in gloss and "- **bead:** " + gloss["bead"] not in out:
        out.insert(0, f"- **bead:** {gloss['bead']}")
    for rec in c.by_slot.get("Terms/terms", []):
        if rec.get("term") and not rec.get("cut"):
            out.append(f"- **{prose.render_text(c.root, c.facts, rec['term'])}:** {c.text(rec)}{c.mark(rec)}")
    return out


# --- jargon (testFramer-1mq.12): rig words a first-time reader can't follow ---

def jargon():
    try:
        with open(os.path.join(HERE, "layouts", "jargon.json"), encoding="utf-8") as f:
            j = json.load(f)
    except (OSError, ValueError):
        j = {}
    return j.get("define") or {}, j.get("reword") or []


def jargon_replace():
    """{rig token: plain words} that agent text quoted on a page gets swapped for."""
    try:
        with open(os.path.join(HERE, "layouts", "jargon.json"), encoding="utf-8") as f:
            return json.load(f).get("replace") or {}
    except (OSError, ValueError):
        return {}


def jargon_re(pattern):
    """A pattern with no capital letter matches any case, so "Hotspots" counts. One with a capital, as SUT, doesn't."""
    return re.compile(pattern, 0 if re.search(r"[A-Z]", re.sub(r"\\[A-Za-z]", "", pattern)) else re.I)


def page_text(text):
    """A page's words as a reader sees them: no code fences, code spans or link targets, and no Terms list."""
    out, fence = [], False
    for line in text.split("\n"):
        if line.startswith("```"):
            fence = not fence
            continue
        if fence:
            continue
        if line.strip() == "## Terms":
            break
        out.append(line)
    t = "\n".join(out)
    t = re.sub(r"`[^`\n]*`", " ", t)
    return re.sub(r"\]\([^)\s]*\)", "]", t)


def jargon_found(text):
    """({term: first words that need it}, [rig tokens to reword]) in already plain text."""
    define, reword = jargon()
    need = {}
    for pat, term in define.items():
        m = jargon_re(pat).search(text)
        if m and term not in need:
            need[term] = m.group(0)
    bad = [m.group(0) for p in reword for m in jargon_re(p).finditer(text)]
    return need, bad


def jargon_problems(text, defined):
    """[(line, problem)] for a page's markdown or plain text: jargon used with no definition among defined
    (the page's Terms labels), and rig tokens that need plain words. Line is 1-based, 0 when unknown."""
    lines = page_text(text).split("\n")
    define, reword = jargon()
    have = {d.lower() for d in defined}
    out, seen = [], set()
    # Line numbers count from the top of the source, fences included.
    src = text.split("\n")
    idx, fence = [], False
    for n, line in enumerate(src, 1):
        if line.startswith("```"):
            fence = not fence
            continue
        if not fence:
            idx.append(n)
    for i, line in enumerate(lines):
        n = idx[i] if i < len(idx) else 0
        for pat, term in define.items():
            if term in seen:
                continue
            m = jargon_re(pat).search(line)
            if m and term.lower() not in have:
                seen.add(term)
                out.append((n, f"'{m.group(0)}' is rig jargon with no definition on the page. Define '{term}' in "
                            "layouts/terms.json or say it in plain words"))
        for p in reword:
            for m in jargon_re(p).finditer(line):
                out.append((n, f"'{m.group(0)}' is rig jargon. Say it in plain words"))
    return out


def terms_defined(text):
    """The labels of a markdown page's Terms list."""
    m = re.search(r"^## Terms\s*$", text, re.M)
    if not m:
        return []
    return re.findall(r"^- \*\*(.+?):\*\* ", text[m.end():], re.M)


# --- BUILD (testFramer-y7n.4): every table from facts, rendered whole at each merge ---

ENTRY = re.compile(r"\b(?:doc|inv|dict|char)-\d+\b")


def entries(text):
    return ", ".join(dict.fromkeys(ENTRY.findall(text or ""))) or "none"


def here(c, rel):
    """A file under .framer/ exists, so a link to it holds."""
    return os.path.isfile(os.path.join(c.fr, rel))


def merges(c):
    return {r["id"]: r for r in c.v("merges.rows") or []}


def beads(c):
    """Every bead BUILD shows, plan order first: {id: title, kind, layer, skipped, status, merged, ...}.

    plan.json gives the planned beads and the waits, bd their state, git (or
    gate-log.md) the merges and reserve.tsv the reserve. A bead's state with no
    bd answer is None, never guessed."""
    out = {}
    nodes = {n["id"]: n for n in c.v("plan.nodes") or []}
    mg = merges(c)
    rs = {r["id"]: r for r in c.v("reserve.rows") or []}
    bd = sorted({k.split(".")[1] for k in c.facts if re.match(r"^bead\.[^.]+\.status$", k)})
    for bid in list(nodes) + bd + sorted(mg, key=lambda i: (mg[i]["minute"] or 0, i)) + list(rs):
        if bid in out:
            continue
        n = nodes.get(bid, {})
        status = c.v(f"bead.{bid}.status")
        kind = c.v(f"bead.{bid}.kind") or mg.get(bid, {}).get("kind") or n.get("kind") or ("reserve" if bid in rs else "test")
        title = (c.v(f"bead.{bid}.title") or n.get("title") or mg.get(bid, {}).get("title") or rs.get(bid, {}).get("title")
                 or bid)
        out[bid] = {"id": bid, "title": re.sub(r"\s+", " ", title).strip(), "kind": kind, "layer": n.get("layer", ""),
                    "skipped": bool(n.get("skipped")), "plan": bid in nodes, "status": status, "merged": bid in mg,
                    "reserve": rs.get(bid, {}).get("state"), "summary": n.get("summary", ""), "why": n.get("why", ""),
                    "oracle": n.get("oracle", ""), "bd": status is not None}
    return out


def shown(b):
    """A bead with a Beads row: planned, worked or merged, and not skipped at plan."""
    if b["skipped"]:
        return False
    if b["merged"]:
        return True
    if b["kind"] == "reserve":
        return b["reserve"] in ("started", "pulled")
    return b["plan"] or b["bd"] or b["reserve"] in ("started", "pulled")


def state_word(b):
    if b["merged"] or b["status"] == "closed":
        return "Done"
    if b["status"] == "deferred" or b["reserve"] == "started":
        return "Unfinished"
    if b["status"] == "in_progress" or b["reserve"] == "pulled":
        return "Pending"
    if b["kind"] == "reserve" or b.get("reserve") == "reserve":
        return "Reserve"
    if b["status"] in ("open", "blocked"):
        return "Planned"
    return "Unknown"


def name(b):
    return f"{b['title']} ({b['id']})"


def kinds(items):
    caps = sum(1 for k in items if k == "capability")
    return f"capability {caps}, test {len(items) - caps}"


def themes(counts):
    return ", ".join(f"{k} {v}" for k, v in counts.items())


def plan_rest(c):
    """', plus 3 in reserve, 16 beads to build. 2 more were left out of the plan, 18 beads in all', or "" with none.

    One ledger on every page: planned + reserve + added = to build, and
    left out on top makes beads in all (testFramer-1mq.14). Run demo-qs-2
    said 14 of 76 planned, 65 unfinished and 82 in all, which met only as
    76 + 3 added = 79 = 14 + 65."""
    r, s, a = c.v("plan.reserve") or 0, c.v("plan.skipped") or 0, c.v("beads.added") or 0
    if not r and not s and not a:
        return ""
    planned = c.v("plan.planned", 0)
    total = planned + r + s + a
    plus = ([f"{r} in reserve"] if r else []) + ([f"{a} added during the build from the reserve queue"] if a else [])
    out = (", plus " + " and ".join(plus) + f", {planned + r + a} beads to build") if plus else ""
    if s:
        out += f". {s} more were left out of the plan, {total} beads in all"
    return out


def unconfirmed(proves):
    """" It didn't merge, ..." when an unmerged bead's plan names a bug, else "".

    Run demo-qs-2's unfinished beads planned strict xfails for 8 bugs no test
    on main confirms. The pages say so rather than count them."""
    if proves and re.search(r"\bbugs?\b|xfail", proves, re.I):
        return " It didn't merge, so no test on main confirms the bug its plan names."
    return ""


def plan_proves(proves):
    """An unmerged bead's note: what its brief says it proves, and that nothing confirms a bug it names."""
    return f"Its brief, the worker's plan for it, says it proves: {proves.rstrip('.')}." + unconfirmed(proves)


def stop_words(c):
    """"the build's stop at minute 195", or "the build's stop" with no stop on record.

    Unfinished beads stop at CHECK_STOP, whatever set it: the clock, or the
    user ending the build early. Run demo-qs-2 stopped on budget, and the
    docs said time ran out."""
    m = c.v("run.check_stop")
    return f"the build's stop at minute {m}" if m is not None else "the build's stop"


def skipped_themes(c):
    th = {}
    for n in c.v("plan.nodes") or []:
        if n["skipped"]:
            th[n["layer"] or "no layer"] = th.get(n["layer"] or "no layer", 0) + 1
    return th


def b_build_glance(c):
    B = beads(c)
    rows = []
    nodes = c.v("plan.nodes")
    if nodes is not None:
        pids = {n["id"] for n in nodes if n.get("kind") != "reserve" and not n.get("skipped")}
        mids = {m["id"] for m in (c.v("merges.rows") or [])}
        word = "Done" if pids and pids <= mids else "Planned"
        rows.append((word, "Beads planned", f"{c.v('plan.planned')} planned: capability {c.v('plan.capabilities')}, "
                     f"test {c.v('plan.tests')}" + plan_rest(c), "[plan.json](plan.json)",
                     "Counted from the plan as the user approved it. A capability builds shared test machinery, not a "
                     "test. Reserve beads wait for spare time, and left out beads were never started."))
    ms = c.v("merges.rows")
    timeline = "[timeline](#merge-timeline)"
    if ms is None:
        rows.append(("Unknown", "Merges", "not measured", timeline, c.facts.get("merges.rows", {}).get("why", "")))
    else:
        src = c.facts["merges.rows"]["source"]
        fact = f"{len(ms)} merged: {kinds([r['kind'] for r in ms])}" if ms else "0 merged so far"
        rows.append(("Done" if ms else "Pending", "Merges", fact, timeline,
                     f"A merge adds one finished task to the main branch. Counted from {src} when this page was made. "
                     "Each merge's minute is in the Merge timeline."))
    if c.has("gate.auto") and c.v("gate.auto"):
        unread = c.v("gate.auto") - c.v("gate.read")
        rows.append(("Pending" if unread else "Done", "Read queue",
                     gate_counts(c.v('gate.auto'), c.v('gate.live'), c.v('gate.read')), "[gate log](gate-log.md)",
                     "A merge on its checks alone lands at once and waits for the user to read it later. During the run "
                     "they say `read <id>` or `rework <id> <why>`."))
    unfinished = [b for b in B.values() if shown(b) and state_word(b) == "Unfinished"]
    if unfinished:
        rows.append(("Unfinished", "Beads not merged", f"{len(unfinished)} not finished by " + stop_words(c), "[beads](#beads)",
                     "Each one is in the Beads table with its note."))
    sk = skipped_themes(c)
    if sk:
        rows.append(("Skipped", "Skipped beads", f"{sum(sk.values())} skipped: {themes(sk)}", "[plan.json](plan.json)",
                     "The planner left them out of the plan. Each one's reason is in Gaps and skips."))
    rs = c.v("reserve.rows") or []
    if rs:
        left = [r for r in rs if r["state"] == "reserve"]
        moved = len(rs) - len(left)
        rows.append(("Reserve", "Reserve", f"{len(left)} left in reserve, {sum(r['estimate'] or 0 for r in left)} min of estimates"
                     + (f". {moved} pulled into the build, the beads added during the build" if moved else ""),
                     "[queue](reserve.tsv)",
                     "Extra tasks held back. The build starts them, top first, when a worker (one agent on one task) is "
                     "free and no planned task is ready."))
    if c.has("gain.lines.before_pct"):
        rows.append(("Found", "Line coverage", f"{c.v('gain.lines.before_pct')}% before, {c.v('gain.lines.after_pct')}% after",
                     "[gain.md](gain.md)", "The share of the project's code lines some test runs. " + BEFORE_AFTER))
    else:
        rows.append(("Pending", "Line coverage", "measured at the end", "[coverage](#coverage-gain)",
                     "Coverage is measured once, at the end of the run, after the last merge."))
    out = table("| Status | Item | Fact | Confirm |", [f"| **{a}** | {b} | {cell(f)} | {d} |" for a, b, f, d, _ in rows])
    return out + notes([(b, c.note("", b, n)) for _, b, _, _, n in rows])


def b_bead_graph(c):
    nodes = c.v("plan.nodes")
    if nodes is None:
        return [f"Not drawn yet. {c.facts.get('plan.nodes', {}).get('why', 'plan.json is missing')}."]
    B = beads(c)
    planned = [n["id"] for n in nodes if n["kind"] != "reserve" and not n["skipped"]]
    merged = [i for i in planned if B[i]["merged"]]
    lead = f"{len(planned)} planned beads, {len(merged)} merged"
    if any(B[i]["bd"] for i in planned):
        lead += f", {sum(1 for i in planned if state_word(B[i]) == 'Pending')} in progress"
    else:
        lead += ", in progress not measured, since the task tracker gave no states"
    lead += "."
    pulled = [b for b in B.values() if b["reserve"] in ("started", "pulled", "merged")]
    if pulled:
        # A reserve bead the plan doesn't hold is one of beads.added (run demo-qs-2's survivor beads).
        what = ("added during the build from the reserve queue" if not any(b["plan"] for b in pulled)
                else "reserve beads, extra tasks held back for spare time,")
        lead += f" {len(pulled)} {what} were started, {sum(1 for b in pulled if b['merged'])} of them merged."
    # Each count with themes ends its line, so the themes check reads them as one list.
    sk = skipped_themes(c)
    if sk:
        lead += f"\n{sum(sk.values())} more are skipped: {themes(sk)}."

    def nid(i):
        return "n_" + re.sub(r"\W", "_", i)
    cls = {"Done": "done", "Tested": "done", "Pending": "pending", "Planned": "planned", "Unfinished": "unfinished", "Unknown": "unknown",
           "Reserve": "reserve"}
    used = {}
    lines = ["```mermaid", "flowchart LR", "  %% Arrows point from a bead to the beads that wait on it. Fill shows status."]
    ids = [n["id"] for n in nodes] + [i for i, b in B.items() if b["merged"] and not b["plan"]]
    for i in ids:
        b = B[i]
        idle = b["kind"] == "reserve" and not b["merged"] and b["reserve"] in (None, "reserve")
        k = "skipped" if b["skipped"] else ("reserve" if idle else cls[state_word(b)])
        used[k] = 1
        lines.append(f'  {nid(i)}["{i}"]:::{k}')
    for e in c.v("plan.edges") or []:
        if e["from"] in B and e["to"] in B:
            lines.append(f"  {nid(e['from'])} --> {nid(e['to'])}")
    fill = {"done": "#d4edda,stroke:#2e7d32", "pending": "#fff3cd,stroke:#b8860b", "planned": "#e8eaf6,stroke:#3949ab",
            "unfinished": "#f8d7da,stroke:#c62828", "unknown": "#eeeeee,stroke:#757575",
            "skipped": "#ffffff,stroke:#9e9e9e,stroke-dasharray:4", "reserve": "#f3e5f5,stroke:#8e24aa"}
    lines += [f"  classDef {k} fill:{fill[k]}" for k in fill if k in used] + ["```"]
    return lead.split("\n") + [""] + lines


def layer_names(c):
    names = [l["layer"] for l in c.v("harness.layers") or []]
    return names + [d["layer"] for d in c.v("harness.layer_dirs") or [] if d["layer"] not in names]


def b_build_layers_mermaid(c):
    names = layer_names(c)
    if not names:
        return []
    return ["```mermaid", "flowchart TD"] + [f'  run["harness/run"] --> {l}' for l in names] + ["```"]


def b_build_layers(c):
    names = layer_names(c)
    if not names:
        return ["No layer yet. A layer appears once a bead merges its harness/<layer>/run."]
    summ = {l["layer"]: l for l in c.v("harness.layers") or []}
    rows, ns = [], []
    for name_ in names:
        tool = c.v(f"harness.layer.{name_}.tool") or "not named in its run script"
        by, ids = layer_tests(c, name_)
        l = summ.get(name_)
        if l:
            theme = ", ".join(f"{k.replace('_', ' ')} {v}" for k, v in by.items())
            n = l.get("tests") or 0
            word = "Done" if l.get("result") == "pass" else "Failed"
            tests = layer_count(c, name_, n, by) + (f": {theme}" if theme else "")
            confirm = "[summary.json](../harness/results/summary.json)"
            default = (f"{layer_count(c, name_, n, by)}, {skipped(c, l.get('skipped') or 0, name_)}, "
                       f"{l.get('seconds') or 0} s in the last run.")
            if by and sum(by.values()) != n:
                default += " A test runs once per input set, so there are more runs than tests."
        else:
            word, tests, confirm = "Pending", "not measured", f"[run](../harness/{name_}/run)"
            default = "Its run script is on main, and no harness run on main has counted its tests yet."
        rows.append(f"| **{word}** | {name_} | {cell(tool)} | {tests} | {ids and ', '.join(ids) or 'none'} | {confirm} |")
        ns.append((name_, c.note("Harness layers", name_, default)))
    return table("| Status | Layer | Tool | Tests | Checks | Confirm |", rows) + notes(ns)


def b_beads_lead(c):
    B = [b for b in beads(c).values() if shown(b)]
    if not B and not c.v("plan.nodes"):
        return ["No bead yet. plan.json isn't written."]
    words = [state_word(b) for b in B]
    sk = skipped_themes(c)
    lead = (f"{words.count('Done')} merged, {c.v('gate.reworks', 0)} sent back for rework, {words.count('Unfinished')} "
            f"unfinished and {sum(sk.values())} skipped")
    lead += (f": {themes(sk)}." if sk else ".")
    rest = [f"{words.count(w)} {w.lower()}" for w in ("Pending", "Planned", "Unknown") if words.count(w)]
    # The themes end their line, so the themes check reads them as one list.
    return [lead] + (["Of the rest, " + ", ".join(rest) + "."] if rest else [])


def b_beads(c):
    B = beads(c)
    mg = merges(c)
    edges = c.v("plan.edges") or []
    rows, ns = [], []
    for b in B.values():
        if not shown(b):
            continue
        bid = b["id"]
        word = state_word(b)
        proves = c.v(f"brief.{bid}.proves") or clean_text(b["summary"]) or "not in a brief or plan.json yet"
        checks = entries(c.v(f"brief.{bid}.oracle") or b["oracle"])
        m = mg.get(bid)
        if m:
            tests = "not measured" if m["tests_added"] is None else m["tests_added"]
        else:
            tests = 0
        links = []
        if c.has(f"brief.{bid}"):
            links.append(f"[brief](briefs/{bid}.md)")
        if c.has(f"log.{bid}.gate"):
            links.append(f"[gate log]({c.v(f'log.{bid}.gate')})")
        elif m and here(c, "gate-log.md"):
            links.append("[gate log](gate-log.md)")
        if not links:
            links.append("[plan.json](plan.json)" if here(c, "plan.json") else "[beads](#beads)")
        rows.append(f"| **{word}** | {cell(name(b))} | {cell(proves)} | {checks} | {tests} | {', '.join(links)} |")
        if m:
            at = f"minute {m['minute']} of the build" if m["minute"] is not None else "a minute not measured"
            default = f"Merged at {at}" + (f" as `{m['sha']}`." if m["sha"] else ".")
            if c.v(f"brief.{bid}.break"):
                default += (" Its test was seen failing on a change planted on purpose: "
                            f"{c.v(f'brief.{bid}.break').rstrip('.')}.")
        elif word == "Unfinished":
            default = "Not finished by the build's stop. Its work in progress is kept on its own branch." + \
                unconfirmed(proves)
        elif word == "Pending":
            default = "A worker, one agent on one task, has it now."
        else:
            waits = [B[e["from"]] for e in edges if e["to"] == bid and e["from"] in B]
            default = ("Waits on " + ", ".join(name(w) for w in waits) + "." if waits
                       else "Waits on no other bead, so a worker can start it first.")
            if word == "Unknown":
                default = "The task tracker gave no state for it. " + default
        found = [k for k, v in bug_beads(c).items() if v == bid]
        note = c.note("Beads", bid, default)
        if found:
            note += " " + bug_found_words(c, found)
        ns.append((name(b), note))
    if not rows:
        return []
    return [autolink(c, r) for r in table("| Status | Item | Proves | Checks | Tests | Confirm |", rows)] + notes(ns)


def b_read_queue(c):
    q = c.v("gate.queue") or []
    if not q:
        return ["No bead has merged on its checks alone yet."]
    n, k = len(q), sum(1 for x in q if x["read"])
    # "6 beads merged on ..." read as the canonical beads.merged count (canon.py),
    # so the lead names the queue as a share of the merges.
    read_words = f"the user has read {k} of them since" if n != 1 else \
        ("the user has read it since" if k else "the user hasn't read it yet")
    lead = (f"Of the merged beads, {n} went in on {'their' if n != 1 else 'its'} checks alone, without waiting for "
            f"the user, and {read_words}. During the run the user says `read <id>` or `rework <id> <why>`.")
    B = beads(c)
    rows, ns = [], []
    for x in [x for x in q if x["capability"]] + [x for x in q if not x["capability"]]:
        bid = x["id"]
        title = B[bid]["title"] if bid in B else bid
        word = "Read" if x["read"] else "Unread"
        link = (f"[brief](briefs/{bid}.md), " if c.has(f"brief.{bid}") else "") + "[gate log](gate-log.md)"
        if x["capability"]:
            nm = "Capability: " + re.sub(r"^Capability:\s*", "", title) + f" ({bid})"
            full = c.v(f"explain.{bid}.summary")
            proves = c.v(f"explain.{bid}.first") or "Summary pending [claude]"
            default = f"Summary: {full}" if full else "Summary pending [claude]. Ask explains it once it's written."
        else:
            nm = f"{title} ({bid})"
            proves = c.v(f"brief.{bid}.proves") or "see its brief [claude]"
            guesses = ", ".join(g.replace(";", ",") for g in c.v(f"brief.{bid}.guesses") or []) or "none"
            default = (f"Change planted to see it fail: {(c.v(f'brief.{bid}.break') or 'not in the brief').rstrip('.')}. "
                       f"Guesses the worker made: {guesses}.")
        rows.append(f"| **{word}** | {cell(nm)} | {x['minute']} | {cell(proves)} | {link} |")
        ns.append((nm, c.note("Read queue", bid, default)))
    out = table("| Status | Item | Merged at minute | Proves | Confirm |", [autolink(c, r) for r in rows])
    return [lead, ""] + out + notes(ns)


def b_seen_failing(c):
    B = beads(c)
    ids = [i for i in B if c.v(f"brief.{i}.break")]
    ids += sorted(k.split(".")[1] for k in c.facts if re.match(r"^brief\.[^.]+\.break$", k) and k.split(".")[1] not in B)
    if not ids:
        return ["No brief records a planted break yet."]
    kind = [B[i]["kind"] if i in B else "test" for i in ids]
    lead = ("Each worker broke the code on purpose and watched its test fail, to show the test can catch a bug. "
            f"{len(ids)} worker briefs record a planted break, one per brief: {kinds(kind)}. A brief is written "
            "before the bead reaches the gate, so it counts beads that didn't merge too. The gate checked the break "
            "for each merged bead.")
    rows, ns = [], []
    for i in ids:
        nm = name(B[i]) if i in B else i
        msg = c.v(f"brief.{i}.message") or "not in the brief"
        msg = f"`{msg}`" if "`" not in msg and c.has(f"brief.{i}.message") else msg
        confirm = f"[red log]({c.v(f'log.{i}.red')})" if c.has(f"log.{i}.red") else f"[brief](briefs/{i}.md)"
        rows.append(f"| **Red** | {cell(nm)} | {cell(c.v(f'brief.{i}.break'))} | {cell(msg)} | {confirm} |")
        fails = c.v(f"brief.{i}.fails")
        ns.append((nm, c.note("Seen failing", i, f"It failed `{fails}` with the break in place." if fails
                              else "The brief names no failing test.")))
    return [lead, ""] + [autolink(c, r) for r in table("| Status | Item | Break | Red message | Confirm |", rows)] + \
        [autolink(c, n) for n in notes(ns)]


def b_setups(c):
    rows_in = c.v("support.rows")
    if rows_in is None:
        return ["No shared setup yet. harness/support/ isn't there."]
    if not rows_in:
        return ["No shared setup yet. harness/support/ is empty."]
    B = beads(c)
    rows, ns = [], []
    for r in rows_in:
        nm = name(B[r["bead"]]) if r["bead"] in B else r["dir"]
        prov = ", ".join(f"`{p}`" for p in r["provides"]) or "files: " + ", ".join(r["files"])
        at = r["at"]
        label = os.path.basename(at.split("#")[0]) + (":" + at.split("#L")[1] if "#L" in at else "")
        rows.append(f"| **Done** | {cell(nm)} | {cell(prov)} | [{label}](../{at}) |")
        ns.append((nm, c.note("Shared setups", r["name"], r["doc"] or f"No docstring or header comment in {r['dir']}.")))
    n = len(rows_in)
    lead = f"Tests take their setup from {n} shared setup{'s' if n != 1 else ''} under harness/support/."
    return [lead, ""] + table("| Status | Setup | Provides | Confirm |", rows) + notes(ns)


def b_gain_lead(c):
    if not c.has("gain.lines.delta"):
        return ["Measured at the end of the run."]
    return b_added_lead(c)


def lines_cell(c, k, unit="lines"):
    return f"{c.v(f'gain.{unit}.{k}')} of {c.v(f'gain.{unit}.total')}"


def b_gain(c):
    if not c.has("gain.lines.delta"):
        return []
    names = (("before", "Before: the project's own tests"), ("alone", "Harness alone"), ("after", "After: both"))
    rows, ns = [], []
    for k, label in names:
        if c.has(f"gain.lines.{k}"):
            rows.append(f"| **Done** | {label} | {lines_cell(c, k)} | {c.v(f'gain.lines.{k}_pct')}% | [gain.md](gain.md) |")
            ns.append((label, c.note("Coverage gain", label, "Lines some test runs, out of all the project's code lines.")))
    rows.append(f"| **Found** | Gain | {c.v('gain.lines.delta'):+d} lines | {c.v('gain.lines.points'):+} points | "
                "[gain.md](gain.md) |")
    mods = []
    for k in sorted(k for k in c.facts if k.startswith("gain.module.") and k.count(".") == 2):
        g = c.v(k + ".gain")
        if g:
            mods.append(f"`{os.path.basename(c.v(k))}` {g:+d}")
    if c.v("gain.other_files.gain"):
        mods.append(f"other files {c.v('gain.other_files.gain'):+d}")
    ns.append(("Gain", c.note("Coverage gain", "Gain", "By module: " + ", ".join(mods) + "." if mods
                              else "gain.md gives no per-module gain.")))
    return [autolink(c, l) for l in table("| Status | Run | Lines | Percent | Confirm |", rows) + notes(ns)]


def pct(a, n):
    return f"{round(100 * a / n, 1)}%" if n else "not measured"


def measured(v):
    return "not measured" if v is None else v


def b_gain_modules(c):
    if not c.has("gain.lines.delta"):
        return ["Measured at the end of the run."]
    mods = sorted({k.split(".")[2] for k in c.facts if k.startswith("gain.module.") and k.count(".") == 2})
    if not mods:
        return ["gain.md has no per-module table."]
    rows, ns = [], []
    for m in mods:
        p = f"gain.module.{m}"
        base = os.path.basename(c.v(p))
        n = c.v(f"{p}.total") or 0
        g = c.v(f"{p}.gain")
        b, a, al = c.v(f"{p}.before"), c.v(f"{p}.after"), c.v(f"{p}.alone")
        rows.append(f"| **{'Found' if g else 'Open'}** | [`{base}`]({EXPLORE}/file/{c.file_id(c.v(p))}) | {b} of {n}, {pct(b, n)} | "
                    f"{al}, {pct(al, n)} | {a}, {pct(a, n)} | {g:+d} |")
        ns.append((f"`{base}`", c.note("Coverage gain", m, f"The harness alone runs {al} of its {n} lines.")))
    return table("| Status | Module | Before | Harness alone | After | Gain |", rows) + notes(ns)


def b_gain_branches(c):
    if not c.has("gain.branches.before_pct"):
        return ["Measured at the end of the run."]
    lead = f"Branches: {c.v('gain.branches.before_pct')}% before, {c.v('gain.branches.after_pct')}% after"
    lead += f", {c.v('gain.branches.points'):+} points." if c.has("gain.branches.points") else "."
    if not c.has("gain.branches.before"):
        return [lead]
    names = (("before", "Before: the project's own tests"), ("alone", "Harness alone"), ("after", "After: both"))
    rows, ns = [], []
    for k, label in names:
        if c.has(f"gain.branches.{k}"):
            rows.append(f"| **Done** | {label} | {lines_cell(c, k, 'branches')} | {c.v(f'gain.branches.{k}_pct')}% | "
                        "[gain.md](gain.md) |")
            ns.append((label, c.note("Coverage gain", "branches/" + label, "Branches some test takes, out of all of them. A branch is one way through an if or a loop.")))
    return [lead, ""] + table("| Status | Run | Branches | Percent | Confirm |", rows) + notes(ns)


def b_gain_mutation(c):
    if not c.has("gain.lines.delta"):
        return ["Measured at the end of the run."]
    state = c.v("gain.mutants.state")
    if state == "measured":
        t = c.v("gain.mutants.scored")
        lo, hi = c.v("gain.mutants.after.lo"), c.v("gain.mutants.after.hi")
        plo, phi = c.v("gain.mutants.after.lo_pct"), c.v("gain.mutants.after.hi_pct")
        after = f"{lo} killed, {plo}%" if lo == hi else f"{lo} to {hi} killed, {plo}% to {phi}%"
        lead = f"Over all {t} scored mutants: before {c.v('gain.mutants.before')} killed, {c.v('gain.mutants.before_pct')}%. After {after}."
        if c.has("gain.mutants.meaningful.total"):
            lead += (f" Of them, {c.v('gain.mutants.meaningful.total')} are meaningful mutants: before "
                     f"{c.v('gain.mutants.meaningful.before')} killed, after {c.v('gain.mutants.meaningful.after')}.")
        if c.has("gain.mutants.reach.total") and c.v("gain.mutants.reach.total") != t:
            lead += (f" Where the harness runs: {c.v('gain.mutants.reach.after')} of {c.v('gain.mutants.reach.total')} "
                     f"killed, {c.v('gain.mutants.reach.after_pct')}%.")
    else:
        lead = f"After score not measured: the final mutant run is {state or 'not measured'}."
        w = fault_why(c, "gain.mutants.state", "gain.mutants.after.lo")
        if w:
            lead += f" {w[0].upper() + w[1:]}."
        if c.has("gain.mutants.recon.before"):
            lead += (f" Before, recon's run killed {c.v('gain.mutants.recon.before')} of "
                     f"{c.v('gain.mutants.recon.total')}, {c.v('gain.mutants.recon.before_pct')}%.")
    if reach_words(c):
        lead = reach_words(c) + " " + lead
    stems = sorted({k.split(".")[3] for k in c.facts if re.match(r"^gain\.mutants\.module\.[^.]+\.run$", k)})
    if not stems:
        return [lead]
    surv = {}
    for r in c.v("survivors.rows") or []:
        if r.get("state") == "left":
            surv.setdefault(r["file"], {}).setdefault(r["class"] or "unknown", 0)
            surv[r["file"]][r["class"] or "unknown"] += 1
    rows, ns = [], []
    for s in stems:
        p = f"gain.mutants.module.{s}"
        subj = c.facts[p + ".run"].get("subject", s)
        base = os.path.basename(subj)
        run, kb, ka, new = c.v(p + ".run"), c.v(p + ".before"), c.v(p + ".after"), c.v(p + ".new")
        tag = " (often fixed)" if c.facts[p + ".run"].get("hotspot") else ""
        rows.append(f"| **Found** | [`{base}`]({EXPLORE}/file/{c.file_id(subj)}){tag} | {run} | {kb}, {pct(kb, run)} | "
                    f"{ka}, {pct(ka, run)} | {new:+d} |")
        th = surv.get(subj)
        default = (f"Survivors, mutants no test caught, left: {sum(th.values())}: {themes(th)}." if th else
                   ("No mutant is left that every test missed." if c.has("survivors.rows") else "survivors.tsv isn't written."))
        ns.append((f"`{base}`{tag}", c.note("Coverage gain", "mutants/" + s, default)))
    if c.has("gain.mutants.all.run"):
        run, kb, ka = c.v("gain.mutants.all.run"), c.v("gain.mutants.all.before"), c.v("gain.mutants.all.after")
        rows.append(f"| **Found** | All | {run} | {kb}, {c.v('gain.mutants.all.before_pct')}% | "
                    f"{ka}, {c.v('gain.mutants.all.after_pct')}% | {ka - kb:+d} |")
        ns.append(("All", c.note("Coverage gain", "mutants/All", "Every scored mutant, run both before and after.")))
    return [lead, ""] + table("| Status | Module | Mutants scored | Killed before | Killed after | Newly killed |", rows) + notes(ns)


def b_build_why_lead(c):
    if c.has("trace.tests"):
        lead = b_why_lead(c)[0]
        return [lead.replace(" [TRACE.md](../harness/TRACE.md)", " " + trace_link(c))]
    return ["Measured at the end of the run." + (" [TRACE.md](../harness/TRACE.md)" if os.path.isfile(
        os.path.join(c.root, "harness", "TRACE.md")) else "")]


def b_build_gaps(c):
    B = beads(c)
    sk = skipped_themes(c)
    parts = [f"{sum(sk.values())} beads left out of the plan" + (f": {themes(sk)}." if sk else ".")]
    deferred = [b for b in B.values() if shown(b) and state_word(b) == "Unfinished"]
    parts.append(f"{len(deferred)} not finished by the build's stop.")
    parts.append(("Test runs " + skipped(c, c.v("harness.skipped")) + ".") if c.has("harness.skipped")
                 else "Test skips not measured yet.")
    rows, ns = [], []
    for n in c.v("plan.nodes") or []:
        if not n["skipped"]:
            continue
        nm = f"{n['title']} ({n['id']})"
        rows.append(f"| **Skipped** | {cell(nm)} | left out of the plan | [plan.json](plan.json) |")
        ns.append((nm, c.note("Gaps and skips", n["id"], clean_text(n["why"]) or "The plan gives no reason.")))
    for b in deferred:
        rows.append(f"| **Unfinished** | {cell(name(b))} | not finished by the build's stop | [beads](#beads) |")
        proves = c.v(f"brief.{b['id']}.proves")
        ns.append((name(b), c.note("Gaps and skips", b["id"], plan_proves(proves) if proves
                                   else "No brief, since no worker finished it. Its bead holds the plan.")))
    for rec in c.by_slot.get("Gaps and skips/gaps", []):
        if rec.get("cut"):
            continue
        fact = prose.render_text(c.root, c.facts, rec.get("fact") or "") or "see the note"
        rows.append(f"| **{rec.get('status') or 'Risk'}** | {cell(c.text(rec, 'gap'))} | {cell(fact)} | "
                    f"{rec.get('confirm') or '[guide.md](guide.md)'} |")
        ns.append((prose.render_text(c.root, c.facts, rec.get("gap") or ""), c.text(rec) + c.mark(rec)))
    # One count a line, so each count's themes end its line for the themes check.
    if not rows:
        return parts + ["", "No gaps recorded."]
    return parts + [""] + [autolink(c, r) for r in table("| Status | Gap | Fact | Confirm |", rows)] + \
        [autolink(c, l) for l in notes(ns)]


def b_build_writer(c):
    """Checked-decision beads closed by another merge, and targets set aside (testFramer-6ew.2, .5, read by 6ew.3)."""
    out = []
    sup, gaps, kills = c.v("writer.superseded"), c.v("writer.gaps"), c.v("writer.kills")
    if sup is None and gaps is None and kills is None:
        return ["Not measured: the step that plans tests for unchecked code decisions hasn't run, so there's no "
                "superseded.tsv, writer-gaps.tsv or gain/probe-kills.tsv."]
    rows, ns = [], []
    for r in sup or []:
        rows.append(f"| **Skipped** | `{cell(r['bead'])}` | closed early, covered by {cell(r['closed_by'])} | "
                    f"[superseded.tsv](superseded.tsv#L{r['line']}) |")
        ns.append((f"`{r['bead']}`", "Other merged beads already checked all the code this bead named, so no "
                   "worker started it."))
    kind_words = {"no oracle": "no doc says what the value should be", "unkillable": "no test can catch a change here"}
    for g in gaps or []:
        rows.append(f"| **Skipped** | `{cell(g['target'])}` | set aside, {cell(kind_words.get(g['kind'], g['kind']))} | "
                    f"[writer-gaps.tsv](writer-gaps.tsv#L{g['line']}) |")
        ns.append((f"`{g['target']}`", f"Not measured, with no test written for it: {g['why'].rstrip('.')}."))
    words = []
    # Distinct probes, not test and probe pairs (demo-qs-2 panel 2 said 67 for 41).
    kk = "writer.kills.deliberate" if c.v("writer.kills.deliberate") is not None else "writer.kills.count"
    for key, what in (("writer.superseded.count", "beads closed early, since other merges covered their code"),
                      ("writer.gaps.count", "code decisions set aside with no test"),
                      (kk, "distinct forced code changes a merged test's assert caught after its merge"
                       if kk.endswith("deliberate") else "test and probe pairs a merged test caught after its merge")):
        n = c.v(key)
        words.append(f"{what.capitalize()}: {n if n is not None else 'not measured'}.")
    out.append(" ".join(words))
    if rows:
        out += [""] + table("| Status | Gap | Fact | Confirm |", rows) + notes(ns)
    return out


BUILD_RESERVE = {"reserve": ("Reserve", "in reserve"), "pulled": ("Pending", "pulled"), "merged": ("Done", "merged"),
                 "started": ("Unfinished", "started, not finished")}


def b_build_reserve(c):
    rs = c.v("reserve.rows") or []
    if not rs:
        out = ["No reserve beads."]
    else:
        tally, rows, ns = {}, [], []
        for r in rs:
            word, fact = BUILD_RESERVE.get(r["state"], ("Open", r["state"]))
            tally[fact] = tally.get(fact, 0) + 1
            if r["state"] == "reserve" and r["reason"]:
                fact += ": " + clean_text(r["reason"])
            nm = f"{re.sub(r'  +', ' ', r['title'])} ({r['id']})"
            rows.append(f"| **{word}** | {cell(nm)} | {r['rank']} | {r['estimate']} min | {cell(fact)} | [queue](reserve.tsv) |")
            ns.append((nm, c.note("Reserve", r["id"], ("Reason: " + clean_text(r["reason"]).rstrip(".") + ".") if r["reason"] else
                                  f"Its state in the reserve list: {r['state']}.")))
        n = f"{len(rs)} reserve bead{'s' if len(rs) != 1 else ''}"
        lead = " ".join(x for x in ("Reserve beads are extra tasks held back, started only when time allows.",
                                    c.v("reserve.rule") or "", f"{n}: {themes(tally)}.") if x)
        out = [lead, ""] + table("| Status | Item | Rank | Estimate | Fact | Confirm |", rows) + notes(ns)
    pulls = c.v("reserve.log")
    if pulls:
        out += ["", "Each time the build started a reserve bead, as `reserve.log` holds it:", "", "```text"] + pulls + ["```"]
    else:
        out += ["", "No reserve bead started yet."]
    return out


def b_timeline(c):
    ms = c.v("merges.rows")
    if ms is None:
        return [f"Not measured. {c.facts.get('merges.rows', {}).get('why', '')}."]
    if not ms:
        return ["No merges yet."]
    B = beads(c)
    q = {x["id"] for x in c.v("gate.queue") or []}
    mins = [m["minute"] for m in ms if m["minute"] is not None]
    if mins:
        lead = f"Minutes count from the start of the build. The first merge landed at minute {min(mins)} and the last at minute {max(mins)}"
        lead += f". New work stopped at minute {c.v('run.check_stop')}." if c.has("run.check_stop") else "."
    else:
        lead = "Merge minutes not measured, since the run didn't record when the build started."
    lead += f" {len(ms)} merged."
    if c.facts["merges.rows"]["source"] != "git log main --merges":
        lead += f" From {c.facts['merges.rows']['source']}, since git has no main branch here."
    bars = [f"  {m['id']} :{m['done_minute']}, {m['minute']}" for m in ms
            if m["done_minute"] is not None and m["minute"] is not None]
    out = [lead, ""]
    if bars:
        out += ["```mermaid", "gantt", "  %% Minutes after the build started. Each bar runs from the worker's commit to the merge.",
                "  dateFormat m", "  axisFormat min %M", "  section Beads"] + bars + ["```", ""]
    rows, ns = [], []
    for m in ms:
        bid = m["id"]
        nm = name(B[bid]) if bid in B else f"{m['title'] or bid} ({bid})"
        # No gate event means no record of the read, never an assumed live read.
        depth = m["depth"] or ("auto" if bid in q else "not in gate log")
        how = {"auto": "checks alone", "live": "read by the user",
               "brief-lines": "The user read its key lines"}.get(depth, depth)
        review = ", ".join(str(x) for x in [how, f"{m['read_seconds']} s" if m["read_seconds"] else "",
                                            f"{m['read_lines']} lines" if m["read_lines"] else ""] if x)
        rows.append(f"| **Done** | {measured(m['done_minute'])} | {measured(m['minute'])} | {cell(nm)} | {review} | "
                    f"{'`' + m['sha'] + '`' if m['sha'] else 'not measured'} |")
        ns.append((nm, c.note("Merge timeline", bid, "Merged on its scripted checks, with no wait for the user." if depth == "auto" else
                                ("gate-log.md has no event for this merge, so how it was read isn't known."
                                 if depth == "not in gate log" else "Merged after the user read it."))))
    return out + table("| Status | Done at minute | Merged at minute | Item | Review | Merge |", rows) + notes(ns)


def b_build_sources(c):
    rows = [("guide.md", "[guide.md](guide.md)", "the guide to the new tests, rewritten after each merge"),
            ("plan.json", "[plan.json](plan.json)", "the plan: its tasks and which waits on which, as approved"),
            ("gate-log.md", "[gate-log.md](gate-log.md)", "every gate event: each merge's checks, and any read by the user"),
            ("reserve.tsv", "[reserve.tsv](reserve.tsv)", "the reserve list, extra tasks done only if time allows"),
            ("gain.md", "[gain.md](gain.md)", "coverage and mutant scores before and after, written at the end"),
            ("docs/facts.json", "[facts.json](docs/facts.json)", "every value in this doc, with its source")]
    out = [f"| {link} | {holds} |" for rel, link, holds in rows if here(c, rel) and (rel != "guide.md" or filled(c, rel))]
    if os.path.isfile(os.path.join(c.root, "harness", "TRACE.md")):
        out.append("| [TRACE.md](../harness/TRACE.md) | why each test exists, with its measures |")
    return table("| File | Holds |", out)


# --- RECON (testFramer-y7n.5): every table from the lanes, picks.md and expectations.md ---
#
# Run 12's RECON.md was typed at 03:16 and edited by hand after. The viewer
# cold read found its entry and pick counts, its plan rows and two stakes
# notes out of date by T+82. Each render now reads the current files.

LANE_STATUS = {"done": "Done", "running": "Pending", "pending": "Pending", "failed": "Failed"}


def lane_link(name, label=None):
    return f"[{label or name}](recon/{name}.md)"


def lane_word(c, name):
    return LANE_STATUS.get(c.v(f"recon.{name}.status"), "Unknown")


def clip(text, words=12):
    """The first words of a text, never cut inside a code span."""
    w = clean_text(text).split(" ")
    out = " ".join(w[:words])
    if out.count("`") % 2:
        out = out[:out.rfind("`")].rstrip()
    return out.rstrip(",.;:") + ("..." if len(w) > words else "")


def clean_text(text):
    """Agent text on one line, with the rig tokens jargon.json maps to plain words swapped (testFramer-1mq.12).

    Recon's agents write picks.md and the lanes, and once wrote "75 min to
    CHECK_STOP" and "the plan uses the rec". A reader new to the rig can't
    follow either, so the page says "the stop time" and "the recommended answer"."""
    out = re.sub(r"\s+", " ", text or "").strip()
    for token, words in jargon_replace().items():
        out = re.sub(r"(?<![\w-])" + re.escape(token) + r"(?![\w-])", words, out)
    return out


def short_test(t):
    return re.split(r"::|/", t)[-1]


def why_of(c, key):
    return (c.facts.get(key) or {}).get("why") or f"{key} isn't measured"


def picks_by(c):
    return {p["key"]: p for p in c.v("picks.rows", [])}


def suite_state(c):
    """(status word, fact) for the SUT's own suite, by docs.md's rule.

    Failed while a real failure is left, Risk when every one left is
    sut-config, Passed with none left. Left means a FAILED line no deselect
    pick covers. A test over the slow cap counts as deselected, never passed."""
    ran = c.v("recon.tests.ran")
    if ran is None:
        word = "Pending" if c.v("recon.tests.status") == "running" else "Unknown"
        return word, "not measured: " + why_of(c, "recon.tests.ran")
    fails = {p.get("test"): p for p in c.v("picks.rows", []) if p["key"].startswith("fail-") and p.get("test")}
    left, desel, still = [], [], []
    for f in c.v("recon.tests.failed_rows", []):
        p = fails.get(f["test"])
        if p and p["answer"].lower().startswith("deselect"):
            desel.append(f)
            continue
        left.append(f)
        if p is None or p["state"] == "open":
            still.append(p["key"] if p else f["test"])
    slow = c.v("recon.tests.slow_rows", [])
    parts = [f"{ran} tests: {c.v('recon.tests.passed', 'not measured')} passed"]
    if left:
        th = {}
        for f in left:
            th[f["cause"]] = th.get(f["cause"], 0) + 1
        parts.append(f"{len(left)} failed: " + themes(th))
    if slow or desel:
        th = {}
        if slow:
            th["over the slow-test time limit"] = len(slow)
        if desel:
            th["left out by the user's answer"] = len(desel)
        parts.append(f"{len(slow) + len(desel)} left out of the runs: " + themes(th))
    for s in slow:
        parts.append(f"`{short_test(s['test'])}` {s['seconds']} s, " + slow_result(c, s["test"]))
    parts += [f"question {k} waiting for the user" for k in still]
    classes = {f["class"] for f in left}
    word = "Failed" if "real" in classes else ("Risk" if classes else "Passed")
    return word, ", ".join(parts)


def slow_result(c, test):
    st = c.v("recon.slow.status")
    if st is None:
        return "slow run not started"
    if st != "done":
        return "slow run pending" if st != "failed" else "slow run failed"
    for r in c.v("recon.slow.results", []):
        if r["test"] == test:
            if r["word"] == "fixed":
                return f"slow run fixed it by {r['fix']}, then it passed in {r['seconds']} s" if r["fix"] else \
                    f"slow run fixed, then passed in {r['seconds']} s"
            return f"slow run {r['word']}" + (f" in {r['seconds']} s" if r["seconds"] else "") + \
                (f": {r['fix']}" if r["fix"] and r["word"] == "failed" else "")
    return "slow run gives no result for it"


def b_recon_glance(c):
    rows = []
    if c.has("recon.shape.line"):
        rows.append((lane_word(c, "shape"), "Shape", c.v("recon.shape.line"), lane_link("shape"),
                     "What kind of program it is, which decides the top kind of test. For it, that's "
                     f"{c.v('recon.shape.top').rstrip('.')}." if c.has("recon.shape.top")
                     else "What kind of program it is. Recon named no top kind of test for it."))
    if c.has("recon.standup.line"):
        word = ("Done" if c.v("recon.standup.up") else "Failed") if c.v("recon.standup.status") == "done" else lane_word(c, "standup")
        rows.append((word, "Stand-up", c.v("recon.standup.line"), lane_link("standup"),
                     "Stand-up means installing the project and starting it. Check that it's running: "
                     + (c.v("recon.standup.ready") or "not given") + ". "
                     + ("It serves " + c.v("recon.standup.url") + "." if c.has("recon.standup.url") else "It runs no server.")))
    word, fact = suite_state(c)
    rows.append((word, "Its own test suite", fact, lane_link("tests"),
                 "The tests the project already had, by kind (layer): " + c.v("recon.tests.layers")
                 if c.has("recon.tests.layers") else "The tests the project already had. Recon named no kinds."))
    cls = c.v("recon.maturity.class")
    if cls:
        rows.append(({"mature": "Found", "unknown": "Unknown"}.get(cls, "Risk"), "Coverage", maturity_fact(c),
                     lane_link("coverage"), "How much of the code its own tests run. " + holes_note(c)))
    else:
        rows.append(("Pending", "Coverage", "not measured: " + why_of(c, "recon.maturity.class"), lane_link("coverage"),
                     "How much of the code its own tests run. Recon's coverage step measures it."))
    rows.append(mutation_row(c, "Mutation"))
    if c.has("entries.count"):
        m = c.v("entries.count")
        rows.append(("Found", "Doc and code conflicts", conflicts_fact(c), "[expectations](expectations.md)",
                     "An entry is one rule the docs or the code imply, and a conflict is where recon saw them disagree "
                     "before any test was written. "
                     + (f"The build's strict expected failures later found the code breaking {c.v('bugs.rules.new')} "
                        "more rules. " if c.v("bugs.rules.new") else "")
                     + f"Entries by source: {themes(c.v('entries.kinds', {}))}." if m else "expectations.md holds no entry yet."))
    if c.has("picks.count"):
        o, a, d = c.v("picks.open"), c.v("picks.answered"), c.v("picks.default")
        word = "Decide" if o else ("Picked" if a else "Default")
        against = [p["key"] for p in c.v("picks.rows") if p["state"] == "answered" and not p["took_rec"]]
        note = ("A pick is a question recon put to the user, with a recommended answer. "
                + (f"They took the recommended answer on {c.v('picks.took_rec')} of the {a} they answered."
                   if a else "They haven't answered one yet."))
        if against:
            note += " They chose otherwise on " + ", ".join(against) + "."
        rows.append((word, "User's picks", f"{c.v('picks.count')} picks: {a} answered, {o} waiting, {d} decided by default",
                     "[picks](picks.md)", note))
    stake = top_risk_row(c)
    if stake:
        rows.append(stake)
    area = top_area_row(c)
    if area:
        rows.append(area)
    rows.append(plan_row(c))
    out = table("| Status | Item | Fact | Confirm |",
                [autolink(c, f"| **{a}** | {b} | {cell(f)} | {d} |") for a, b, f, d, _ in rows])
    return out + [autolink(c, l) for l in notes([(b, c.note("", b, n)) for _, b, _, _, n in rows])]


def maturity_fact(c):
    def g(k, d="not measured"):
        return c.v(f"recon.maturity.{k}", d)
    out = f"{g('class')}: {g('line_pct')}% of lines ({g('line_covered')} of {g('line_total')})"
    if c.has("recon.maturity.risk_pct"):
        out += f", {g('risk_pct')}% in the riskiest files ({g('risk_covered')} of {g('risk_total')})"
    if c.has("recon.maturity.mature_line"):
        out += f". Mature means at least {g('mature_line')}% of lines and {g('mature_risk')}% in the riskiest files"
    return out


def holes_note(c):
    holes = c.v("recon.coverage.holes", [])
    if not holes:
        return "Recon's coverage step named no file it ran too little."
    items = []
    for h in holes:
        m = re.match(r"^(\S+)\s+([\d.]+%)", h)
        items.append(f"`{os.path.basename(m.group(1))}` {m.group(2)}" if m else h)
    return "Least covered of the files it named: " + ", ".join(items) + "."


def mutation_row(c, item):
    st = c.v("recon.mutation.status")
    link = lane_link("mutation")
    if st is None:
        return ("Unknown", item, "not measured: " + why_of(c, "recon.mutation.status"), link,
                MUTATION_WHAT + " No mutant run wrote recon/mutation.md.")
    line = c.v("recon.mutation.line") or ""
    if st != "done" or not c.has("recon.mutation.killed"):
        word = "Failed" if st == "failed" else ("Skipped" if line.startswith("skipped") else "Pending")
        return (word, item, line or st, link, MUTATION_WHAT + " That run can end after recon, and this page shows its "
                "latest state.")
    k, n, pct, mk, mt = own_kills(c)
    fact = f"{k} of {n} scored mutants killed"
    if pct is not None:
        fact += f", {pct}%"
    if mk is not None and mt is not None:
        fact += f", {mk} of {mt} meaningful mutants"
    parts = [MUTATION_WHAT]
    if c.has("recon.mutation.tool"):
        parts.append(f"{c.v('recon.mutation.tool')} ran it over {c.v('recon.mutation.files', 'a number not given of')} files.")
    if c.v("recon.mutation.classes"):
        parts.append("Mutants no test caught, by kind: "
                     + themes({k: v for k, v in c.v("recon.mutation.classes").items() if v}) + ".")
    if reach_words(c):
        parts.append(reach_words(c))
    elif c.has("recon.mutation.no_tests"):
        parts.append(f"{c.v('recon.mutation.no_tests')} mutants sit where no test runs, and stay in the score as not killed.")
    parts.append(first_count_words(c))
    return ("Found", item, fact, link, " ".join(p for p in parts if p))


def own_kills(c):
    """(killed, scored, percent, meaningful killed, meaningful total) for the project's own tests.

    Once gain.md scores the mutants, RECON gives its base, the one every page
    gives. Run bp-pc2's recon scored 1937. The run later left 7 more out as
    wording-only, so gain.md scored 1930 with the same 1380 killed, and RECON
    said "1380 of 1937" beside its own note that 1930 are scored
    (testFramer-1mq.5). Before gain.md has a score, recon's own count shows."""
    if c.has("gain.mutants.scored") and c.has("gain.mutants.before"):
        return (c.v("gain.mutants.before"), c.v("gain.mutants.scored"), c.v("gain.mutants.before_pct"),
                c.v("gain.mutants.meaningful.before"), c.v("gain.mutants.meaningful.total"))
    return (c.v("recon.mutation.killed"), c.v("recon.mutation.total"), c.v("recon.mutation.pct"),
            c.v("recon.mutation.meaningful_killed"), c.v("recon.mutation.meaningful_total"))


def first_count_words(c):
    """Why recon/mutation.md's own count differs from the one the page gives, or "" when it doesn't."""
    first, scored = c.v("recon.mutation.total"), c.v("gain.mutants.scored")
    if first is None or scored is None or not c.has("gain.mutants.before") or first == scored:
        return ""
    when = f" at {c.v('recon.mutation.updated')}" if c.has("recon.mutation.updated") else ""
    out = f"Recon's first count, in recon/mutation.md{when}, was {c.v('recon.mutation.killed')}/{first} killed."
    d = first - scored
    if d > 0 and c.v("recon.mutation.killed") == c.v("gain.mutants.before"):
        return out + (f" The {d} mutant{'s' if d != 1 else ''} it held beyond the final count had no test kill "
                      f"{'it' if d == 1 else 'them'}, and every page leaves {'it' if d == 1 else 'them'} out.")
    return out + " Every page uses the final count."


MUTATION_WHAT =("A mutant is a copy of the code with one small planted change. A test kills it by failing, which shows "
                 "the tests would catch that kind of bug.")


def conflicts_fact(c):
    rows = [e for e in c.v("entries.rows", []) if e.get("conflict")]
    th = {}
    for e in rows:
        k = f"`{os.path.basename(e.get('area') or 'no area')}`"
        th[k] = th.get(k, 0) + 1
    return f"{len(rows)} conflict{'s' if len(rows) != 1 else ''} in {c.v('entries.count')} entries" + (": " + themes(th) if th else "")


def top_risk_row(c):
    lines = c.v("stakes.lines", [])
    if lines:
        return ("Stake", "Top stake", f"{stake_link(c, 'stake 1')}: {lines[0]} [user]", "[stakes](stakes.md)",
                f"A stake is a behavior the user said matters most. They wrote {len(lines)} in stakes.md, and this is the first.")
    if c.v("recon.areas"):
        return None
    return ("Unknown", "Top risk area", "not measured: " + why_of(c, "recon.areas"), lane_link("stakes"),
            "A risk area is a part of the code where a bug would cost most. Recon's risk review ranks them.")


def top_area_row(c):
    """The glance row for the top ranked risk area, in the words area_words gives it (testFramer-1mq.11)."""
    areas = c.v("recon.areas", [])
    if not areas:
        return None
    a = areas[0]
    said, plan, gap = area_words(c, a)
    # The row's Item already says top risk area, so the fact starts at the area's name.
    said = said.split(": ", 1)[-1]
    said = said[:1].upper() + said[1:]
    tag = "" if c.v("stakes.lines") else " [claude]"
    if gap:
        said += " **Planning gap:** no planned bead touches it."
    return ("Risk", "Top risk area", said + tag, lane_link("stakes"),
            "A risk area is a part of the code where a bug would cost most, as recon's risk review ranks them. " + plan)


ORDINAL = ("Top", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth")


def area_words(c, a):
    """(what the area is, the plan line, planning gap) for a ranked risk area, in plain words.

    "Top risk area: metric math, in `stats.py`, the most bug-fixed file (43 bug fixes in 117 changes). What goes
    wrong: wrong Sharpe or drawdown. Who would notice: ...". The plan line says the plan isn't drafted yet
    before plan.json exists. After, an area no planned bead touches is a planning gap, said loudly."""
    rank = a["rank"]
    head = (ORDINAL[rank - 1] if 0 < rank <= len(ORDINAL) else f"Number {rank}") + " risk area: " + a["name"][:1].lower() + a["name"][1:]
    hot = {os.path.basename(h["path"]): h for h in c.v("recon.hotspots") or []}
    f = next((os.path.basename(x) for x in a["files"] if os.path.basename(x) in hot), None)
    if f:
        h = hot[f]
        which = "the most bug-fixed file" if h["rank"] == 1 else (
            f"the {ORDINAL[h['rank'] - 1].lower()} most bug-fixed file" if h["rank"] <= len(ORDINAL)
            else f"number {h['rank']} by bug fixes")
        count = f"{h['fixes']} bug fixes in {h['churn']} changes" if h.get("churn") else f"{h['fixes']} bug fixes"
        head += f", in `{f}`, {which} ({count})."
    elif a["files"]:
        head += f", in `{os.path.basename(a['files'][0])}`."
    else:
        head += "."
    parts = [head]
    if a.get("breaks"):
        parts.append(f"What goes wrong: {a['breaks'].rstrip('.')}.")
    if a.get("notices"):
        parts.append(f"Who would notice: {a['notices'].rstrip('.')}.")
    said = " ".join(parts)
    if c.v("plan.nodes") is None:
        return said, "The plan isn't drafted yet, so no test is planned for it yet.", False
    st = area_beads(c, a)
    if not st:
        return said, ("**Planning gap:** no planned bead touches this area's files or the rules recon found in "
                      "them."), True
    th = {}
    for w in st:
        th[w.lower()] = th.get(w.lower(), 0) + 1
    return said, f"Planned beads on it: {len(st)}, " + themes(th) + ".", False


def plan_row(c):
    nodes = c.v("plan.nodes")
    if nodes is None:
        return ("Pending", "Plan", "not drafted yet", "[draft plan](#draft-plan)",
                "The plan is drafted after the user answers recon's questions. Then this row counts its beads, the "
                "planned tasks.")
    B = beads(c)
    planned = [n["id"] for n in nodes if n["kind"] != "reserve" and not n["skipped"]]
    merged = [i for i in planned if B[i]["merged"]]
    word = "Done" if planned and len(merged) == len(planned) else ("Pending" if merged else "Planned")
    gaps = [a for a in c.v("recon.areas", []) if a["rank"] <= 3 and area_words(c, a)[2]]
    note = "A bead is one planned task, usually one test. Counted from the plan and the merges when this page was made."
    if c.v("reserve.rows"):
        note += " Reserve beads, extra tasks for spare time, are counted apart."
    if gaps:
        note += (" **Planning gap:** no planned bead touches risk area " + ", ".join(str(a["rank"]) for a in gaps)
                 + ". See Stakes and risk areas.")
    rm = sum(1 for r in c.v("reserve.rows") or [] if r["state"] == "merged")
    return (word, "Plan", f"{len(planned)} planned: {kinds([B[i]['kind'] for i in planned])}, {len(merged)} merged"
            + (f", plus {rm} reserve merged" if rm else ""),
            "[plan.json](plan.json)", note)


def b_answers_lead(c):
    if not c.has("picks.count"):
        return [f"Not written yet: {why_of(c, 'picks.count')}."]
    return [f"A pick is a question recon put to the user, each with a recommended answer. There are {c.v('picks.count')} "
            f"picks. The user answered {c.v('picks.answered')} and took the recommended answer on "
            f"{c.v('picks.took_rec')} of them. {c.v('picks.open')} are waiting for them. {c.v('picks.default')} were "
            "decided by default, recon's choice, which they can change by saying so."]


def pick_question(p):
    q = clean_text(p.get("q") or p["key"])
    m = re.match(r"(.+?[?.])(\s|$)", q)
    return (m.group(1) if m else q)


def rests_on(c, p):
    if p.get("kind") == "intent" or p["key"].startswith("intent-"):
        out = "how clear the intent is: " + ((p.get("intent") or "not rated").split(".")[0].split(",")[0].strip())
        e = p["key"].removeprefix("intent-")
        if c.v(f"entry.{e}.conflict"):
            out += ", a doc and code conflict"
        return out
    return clip(p.get("evidence") or p.get("why") or "not given", 10)


def brief(c, p):
    """The pick's decision brief from picks.md, as short paragraphs (docs.md, Picks in RECON.md)."""
    key, ans, rec = p["key"], p["answer"], p["rec"]
    if p["state"] == "default" and p.get("kind") != "intent":
        why = clean_text(p.get("why") or "picks.md gives no Why line").rstrip(".")
        tail = ("The user can switch it by saying `strategy gaps`, to plan from the code the tests miss."
                if key == "strategy" else "The user can change it by saying so.")
        return f"Pick {key}, decided by default. {why[:1].upper() + why[1:]}. {tail}"
    # The row's Question cell holds the first sentence, so the note starts with the rest.
    head = (f"Pick {key}. " + clean_text(p.get("q"))[len(pick_question(p)):].strip()).rstrip()
    if p["state"] == "open":
        head += " The user hasn't answered it."
    elif p["state"] == "default":
        head += f" It's {ans} by default until the user answers."
    else:
        head += f" The user picked {ans.rstrip('. ')}" + (", the recommended answer." if p["took_rec"]
                                                     else f", where recon recommended {rec}.")
    paras = [head]
    if p.get("terms"):
        paras.append(clean_text(p["terms"]))
    dc = []
    if p.get("doc"):
        dc.append(f"Doc: {clean_text(p['doc'])}")
    if p.get("code"):
        dc.append(f"Code: {clean_text(p['code'])}")
        if p.get("code_matches") is False:
            dc.append(f"_(Stale: the code at {p['code_where']} has changed since recon quoted it. The case for this "
                      "answer needs a fresh look.)_")
    if dc:
        paras.append(" ".join(dc))
    if p.get("intent"):
        paras.append(f"How clear the intent is: {clean_text(p['intent'])}")
    if p.get("ifs"):
        paras.append(" ".join(f"If {i['option']}: {clean_text(i['text'])}" for i in p["ifs"]))
    if p.get("evidence"):
        paras.append(f"Evidence: {clean_text(p['evidence'])}")
    why = clean_text(p["why"]) if p.get("why") else ""
    answered = p.get("state") == "answered"
    if answered:
        # What held until the answer no longer does. Run demo-qs-2's RECON said "the build
        # goes on with char-3 until you answer" under the user's answer.
        why = " ".join(t for t in re.split(r"(?<=\.)\s+", why) if not re.search(r"(?i)\buntil (?:you|the user) answers?\b", t))
    tail = f"Recommended: {rec}." + (f" {why}" if why else "")
    if p.get("unanswered") and not answered:
        tail += f" If unanswered: {clean_text(p['unanswered'])}"
    if p.get("level") and not (answered and re.search(r"(?i)\bonce you answer\b", p["level"])):
        tail += f" Level: {clean_text(p['level'])}"
    paras.append(tail)
    return with_names(c, "\n\n  ".join(paras))


def with_names(c, text):
    """Agent text with each bare bead id as its plain name, the id in parentheses (docs.md, Content 5).

    Run demo-qs-2's plan asked a pick whose options named
    framer-unit-surv-reports-full-828 alone, and RECON's check failed on it."""
    B = beads(c)
    ids = [i for i in B if i and i in (text or "")]
    if not ids:
        return text
    pat = re.compile(r"(?<![\w./(-])(" + "|".join(sorted(map(re.escape, ids), key=len, reverse=True)) +
                     r")(?![\w-])(?!\.\w)(?!\))")
    return pat.sub(lambda m: name(B[m.group(1)]), text)


def b_answers(c):
    ps = c.v("picks.rows")
    if not ps:
        return []
    order = {"open": 0, "answered": 1, "default": 2}
    rows, ns = [], []
    qs = [pick_question(p) for p in ps]
    for p in sorted(ps, key=lambda p: (order[p["state"]], p["line"])):
        word = {"open": "Decide", "answered": "Picked", "default": "Default"}[p["state"]]
        q = pick_question(p)
        if qs.count(q) > 1:
            q += f" ({p['key']})"
        if p["state"] == "open":
            got = f"recommended {p['rec']}, waiting for the user"
        elif p["state"] == "default":
            got = f"{p['answer']} [default]"
        else:
            got = f"recommended {p['rec']}, picked {p['answer']}, the user's answer"
        rows.append(f"| **{word}** | {cell(q)} | {cell(', '.join(p['options']))} | {cell(got)} | {cell(rests_on(c, p))} | "
                    f"[picks.md:{p['line']}](picks.md#L{p['line']}) |")
        ns.append((q, c.note("User's answers", p["key"], brief(c, p))))
    return [autolink(c, r) for r in table(
        "| Status | Question | Options | Recommended and picked | Based on | Confirm |", rows)] + notes(ns)


SHAPE_LANES = (("shape", "Shape"), ("map", "Code map"), ("surface", "Layers live"), ("tools", "Tools"))


def b_shape_lead(c):
    if not c.has("recon.shape.kind"):
        return [f"Shape not measured: {why_of(c, 'recon.shape.line')}."]
    top = c.v("recon.shape.top")
    return [f"Shape is what kind of program the project is: {c.v('recon.shape.kind')}"
            + (f". So the top kind of test, the one closest to how people use it, is {top.rstrip('.')}." if top else ".")]


def b_shape(c):
    rows, ns = [], []
    for name, item in SHAPE_LANES:
        if not c.has(f"recon.{name}.line"):
            continue
        rows.append(f"| **{lane_word(c, name)}** | {item} | {cell(c.v(f'recon.{name}.line'))} | {lane_link(name)} |")
        ns.append((item, c.note("Shape", item, f"Recon's summary of {LANE_WHAT.get(name, name)}"
                                + (f", written at {c.v(f'recon.{name}.updated')}." if c.has(f"recon.{name}.updated") else "."))))
    hs = c.v("recon.hotspots")
    if hs:
        top = ", ".join(f"`{os.path.basename(h['path'])}` {h['fixes']} fixes" for h in hs[:3])
        rows.append(f"| **Found** | Hotspots | {top} | [hotspots](recon/hotspots.tsv) |")
        ns.append(("Hotspots", c.note("Shape", "Hotspots",
                                      "A hotspot is a file that past commits fixed bugs in often, so new bugs are likely "
                                      f"there too. Ranked by bug fixes, then by how often the file changed, {len(hs)} files in all.")))
    if not rows:
        return ["Recon hasn't written its notes on the project's shape yet."]
    return [autolink(c, r) for r in table("| Status | Item | Fact | Confirm |", rows)] + [autolink(c, l) for l in notes(ns)]


def b_standup_lead(c):
    if not c.has("recon.standup.line"):
        return [f"Stand-up not measured: {why_of(c, 'recon.standup.line')}."]
    if not c.v("recon.standup.up"):
        return [f"It didn't stand up: {c.v('recon.standup.line')}"]
    secs = c.v("recon.standup.seconds")
    return ["Stand-up means installing the project and starting it. It stood up"
            + (f" in about {secs} s" if secs is not None else "") + " with the command below."]


def b_standup_commands(c):
    cmds = [x for x in (c.v("recon.standup.command"),) if x]
    ready = c.v("recon.standup.ready") or ""
    m = re.match(r"^\d\d:\d\d\s+(.+)$", ready)
    if m:
        cmds.append(m.group(1))
    if not cmds:
        return []
    return ["```sh"] + cmds + ["```"]


def b_standup(c):
    if not c.has("recon.standup.line"):
        return []
    rows, ns = [], []
    word = lane_word(c, "standup")
    stop = c.v("recon.standup.stop")
    for k, item, note in (("line", "Install", "How recon installed it."),
                          ("env", "Environment", "Where the project's tools are installed."),
                          ("ready", "Ready check", "The command that shows it's running, or none for a tool with nothing to serve."),
                          ("url", "URL", "The address the new tests drive."),
                          ("stop", "Stop", "The command that stops what recon started."
                           + (" `true` is a command that does nothing, since nothing kept running." if stop == "true" else ""))):
        if c.has(f"recon.standup.{k}"):
            rows.append(f"| **{word}** | {item} | {cell(c.v(f'recon.standup.{k}'))} | {lane_link('standup')} |")
            ns.append((item, c.note("Stand-up", item, note)))
    return table("| Status | Item | Fact | Confirm |", rows) + notes(ns)


def b_suite_lead(c):
    word, fact = suite_state(c)
    if not c.has("recon.tests.ran"):
        return [f"The suite's run is {fact}."]
    errs = c.v("recon.tests.errors")
    return [f"The suite ran {fact}" + (f", {errs} errors." if errs is not None else ".")]


def b_suite(c):
    if not c.has("recon.tests.ran"):
        return []
    word, fact = suite_state(c)
    rows = [f"| **{word}** | whole suite | {cell(fact)} | {lane_link('tests')} |"]
    ns = [("whole suite", c.note("Existing tests and coverage", "whole suite",
                                 "Its tests by kind (layer): " + c.v("recon.tests.layers") if c.has("recon.tests.layers")
                                 else "Recon named no kinds of test in it."))]
    for s in c.v("recon.tests.slow_rows", []):
        res = slow_result(c, s["test"])
        w = ("Fixed" if " fixed" in res else "Passed" if " passed" in res else "Failed" if " failed" in res else "Pending")
        name_ = f"`{short_test(s['test'])}`"
        rows.append(f"| **{w}** | {name_} | left out of the quick runs, {s['seconds']} s, {cell(res)} | {lane_link('tests')} |")
        ns.append((name_, c.note("Existing tests and coverage", s["test"], "Recon's test run notes: " + s["note"] + ".")))
    picks = {p.get("test"): p for p in c.v("picks.rows", []) if p["key"].startswith("fail-")}
    for f in c.v("recon.tests.failed_rows", []):
        p = picks.get(f["test"])
        desel = p and p["answer"].lower().startswith("deselect")
        w = "Dropped" if desel else ("Failed" if f["class"] == "real" else "Risk")
        state = (f"pick {p['key']} " + (p["answer"] or "waiting for the user")) if p else "no question asked about it"
        name_ = f"`{short_test(f['test'])}`"
        rows.append(f"| **{w}** | {name_} | {f['class']}: {cell(f['cause'])}, {state} | {lane_link('tests')} |")
        ns.append((name_, c.note("Existing tests and coverage", f["test"], f"Options: {f['options'] or 'none given'}.")))
    return [autolink(c, r) for r in table("| Status | Layer | Fact | Confirm |", rows)] + notes(ns)


def b_holes(c):
    h = c.v("report.holes")
    if h:
        return [f"**Holes,** where recon found the project's own tests weakest: {h}. From recon's summary, report.md."]
    holes = c.v("recon.coverage.holes", [])
    return ["**Holes,** where recon found the project's own tests weakest: "
            + ("; ".join(holes).replace(";", ",") + "." if holes else "none named yet.")]


def b_maturity_lead(c):
    cls = c.v("recon.maturity.class") or "not measured"
    st = c.v("recon.mutation.status")
    if c.has("recon.mutation.killed") and st == "done":
        k, n, _, _, _ = own_kills(c)
        mut = f"its tests killed {k} of {n} mutants, copies of the code with one small planted change"
    elif st is None:
        mut = "no mutant run wrote recon/mutation.md"
    else:
        mut = f"the mutant run is {st}"
    return [f"The project's own test suite is {cls}, and {mut}."]


def b_maturity(c):
    rows, ns = [], []
    cls = c.v("recon.maturity.class")
    if cls:
        word = {"mature": "Found", "unknown": "Unknown"}.get(cls, "Risk")
        rows.append(f"| **{word}** | Maturity class | {cell(maturity_fact(c))} | [coverage](recon/coverage.md) |")
        if cls == "mature":
            n = ("Maturity rates how far the project's own tests go. A mature suite makes the plan's starting point "
                 "a question for the user, with its case in the user's answers.")
        else:
            n = (f"Maturity rates how far the project's own tests go. With a {cls} suite the plan starts from the "
                 "riskiest code by default. The user can say `strategy gaps` to start from the code the tests miss.")
        if c.has("recon.maturity.note"):
            n += " Note: " + c.v("recon.maturity.note")
        ns.append(("Maturity class", c.note("Maturity and mutation", "Maturity class", n)))
    else:
        rows.append(f"| **Pending** | Maturity class | not measured | [coverage](recon/coverage.md) |")
        ns.append(("Maturity class", why_of(c, "recon.maturity.class") + "."))
    risk = c.v("recon.risk_modules")
    if risk:
        parts = []
        for p in risk:
            stem = os.path.splitext(os.path.basename(p.rstrip("/")))[0]
            k = f"recon.risk_module.{stem}"
            parts.append(f"`{os.path.basename(p.rstrip('/'))}` " + (f"{c.v(k + '.covered')} of {c.v(k + '.total')} lines"
                                                                   if c.has(k + ".covered") else "not measured"))
        rows.append(f"| **Risk** | Risk modules | {', '.join(parts)} | [stakes](recon/stakes.md) |")
        ns.append(("Risk modules", c.note("Maturity and mutation", "Risk modules",
                                          "The risk modules are the files where recon's risk review says a bug would "
                                          "cost most. Lines covered are from the first coverage run.")))
    w, _, fact, link, n = mutation_row(c, "Mutation")
    rows.append(f"| **{w}** | Mutation | {cell(fact)} | {link} |")
    ns.append(("Mutation", c.note("Maturity and mutation", "Mutation", n)))
    return [autolink(c, r) for r in table("| Status | Measure | Fact | Confirm |", rows)] + notes(ns)


def b_conflicts_lead(c):
    if not c.has("entries.count"):
        return [f"Not measured: {why_of(c, 'entries.count')}."]
    if not c.v("entries.conflicts"):
        return [f"An entry is one rule the project's docs or code imply. None of the {c.v('entries.count')} entries "
                "shows the docs and code disagreeing."]
    return ["An entry is one rule the project's docs or code imply. A conflict is an entry where the docs say one "
            f"thing and the code does another. There are {conflicts_fact(c).replace(' in ', ' among ', 1)}."]


def pick_status(c, eid):
    p = picks_by(c).get(f"intent-{eid}")
    if not p:
        return None, None
    return p, {"open": "Decide", "answered": "Picked", "default": "Default"}[p["state"]]


def b_conflicts(c):
    rows, ns = [], []
    for e in c.v("entries.rows", []):
        if not e.get("conflict"):
            continue
        p, word = pick_status(c, e["id"])
        nm = f"{clip(e.get('claim'), 8)} ({e['id']})"
        doc = (p or {}).get("doc") or e.get("message") or e.get("claim") or "not given"
        code = re.sub(r"\s*\[claude\]\s*$", "", e["conflict"])
        rows.append(f"| **{word or 'Found'}** | {cell(nm)} | {cell(clip(doc, 16))} | {cell(clip(code, 18))} | "
                    f"[expectations.md:{e['line']}](expectations.md#L{e['line']}) |")
        if p:
            pk = f"Pick {p['key']}, the question to the user about it: " + (
                "waiting for their answer." if p["state"] == "open" else
                f"{p['answer'].rstrip('.')}, {'decided by default' if p['state'] == 'default' else 'their answer'}.")
        else:
            pk = "No question to the user asks about it."
        ns.append((nm, c.note("Doc and code conflicts", e["id"], f"{pk} The conflict in full: {code}")))
    if not rows:
        return []
    return [autolink(c, r) for r in table("| Status | Entry | The doc says | The code does | Confirm |", rows)] + notes(ns)


def area_of(c, path):
    """The ranked area whose paragraph names the file, else the file's name."""
    base = os.path.basename(path or "")
    for a in c.v("recon.areas", []):
        # The lane names a file by path or by bare name, so compare basenames.
        if base and base in {os.path.basename(f) for f in a["files"]}:
            return a["name"]
    return base or "no area"


def area_beads(c, a):
    """Plan beads whose Driver names one of the area's files or whose Oracle cites an entry in it."""
    # The lane names files by path and entries by basename, so both compare by basename.
    names = {os.path.basename(f) for f in a["files"]}
    ids = {e["id"] for e in c.v("entries.rows", []) if os.path.basename(e.get("area") or "") in names}
    B = beads(c)
    out = []
    for n in c.v("plan.nodes") or []:
        said = (n.get("driver") or "") + " " + (n.get("oracle") or "")
        if any(re.search(r"(?<![\w.])" + re.escape(f) + r"\b", said) for f in names) or set(ENTRY.findall(said)) & ids:
            b = B[n["id"]]
            out.append("Skipped" if b["skipped"] else ("Reserve" if b["kind"] == "reserve" and not b["merged"]
                                                       and b["reserve"] in (None, "reserve") else state_word(b)))
    return out


def b_stakes_lead(c):
    lines = c.v("stakes.lines", [])
    areas = c.v("recon.areas", [])
    lead = (f"A stake is a behavior the user said matters most. They wrote {len(lines)} [user]." if lines else
            "The user has written no stakes, the behaviors that matter most to them, so the ranks come from recon [claude].")
    if areas:
        lead += (f" A risk area is a part of the code where a bug would cost most. Recon's risk review ranks "
                 f"{len(areas)}, worst first, by how much a bug there would hurt and how often the code needed fixing.")
    return [lead]


def b_stakes(c):
    rows, ns = [], []
    for i, l in enumerate(c.v("stakes.lines", []), 1):
        key = f"stake {i}"
        rows.append(f"| **Stake** | {stake_link(c, key)} | {cell(l)} | not stated | [stakes](stakes.md) |")
        ns.append((key, c.note("Stakes and risk areas", key, f"Line {i} of stakes.md, in the user's words [user].")))
    for a in c.v("recon.areas", []):
        said, plan, gap = area_words(c, a)
        rows.append(f"| **Risk** | risk area {a['rank']} | {cell(a['name'])} | {cell(a['breaks'] or 'not stated by recon')} | "
                    f"[stakes](recon/stakes.md" + (f"#L{a['at'].rsplit(':', 1)[1]}" if ":" in a["at"] else "") + ") |")
        ns.append((f"risk area {a['rank']}", c.note("Stakes and risk areas", f"area {a['rank']}", f"{said} {plan}")))
    if not rows:
        return [f"Not measured: {why_of(c, 'recon.areas')}."]
    return [autolink(c, r) for r in table("| Status | Rank | Area | What goes wrong | Confirm |", rows)] + \
        [autolink(c, l) for l in notes(ns)]


def bug_beads(c):
    """{bug test key: the bead that found it} from facts (testFramer-1mq.14)."""
    return {k: c.v(f"bug.{k}.bead") for k in c.v("bugs.tests") or [] if c.has(f"bug.{k}.bead")}


def bug_found_words(c, keys):
    """'It found a real bug, pinned by `test_x` as an expected failure.' for the bugs a bead found.

    A bug is a cause, so tests that pin one function's bug are one bug. Run
    bp-pc2's BUILD said a bead "found 2 real bugs", which counted its tests
    and read as the run's total of 8 (testFramer-1mq.5). With more than one
    test it names the functions instead of counting."""
    tests = ", ".join(f"`{k.split(':')[-1]}`" for k in keys)
    if len(keys) == 1:
        return f"It found a real bug, pinned by {tests} as an expected failure."
    causes = list(dict.fromkeys(c.v(f"bug.{k}.cause") for k in keys))
    if None in causes:
        return f"It found real bugs, pinned by {tests} as expected failures."
    fns = [f"`{x.rsplit('::', 1)[-1]}`" for x in causes]
    where = fns[0] if len(fns) == 1 else ", ".join(fns[:-1]) + " and " + fns[-1]
    return f"It found {'a real bug' if len(fns) == 1 else 'real bugs'} in {where}, pinned by {tests} as expected failures."


def entry_tests(c, eid):
    """Merged harness tests whose Oracle or Driver cites the entry, by name."""
    pat = re.compile(r"(?<![\w-])" + re.escape(eid) + r"(?![\w-])")
    return [r["test"] for r in c.v("trace.rows") or [] if pat.search((r.get("oracle") or "") + " " + (r.get("driver") or ""))]


def entry_kind(c, e):
    p, word = pick_status(c, e["id"])
    if p:
        return "intent pick", word, p
    if e.get("confidence_word") in ("high", "medium"):
        return "spec", "Found", None
    # A char entry no doc states is unknown until a merged test pins it.
    # Run demo-qs-1 showed char-2 and char-4 as Unknown beside their tests.
    return "characterization", ("Tested" if entry_tests(c, e["id"]) else "Unknown"), None


def sut_link(text):
    m = re.search(r"(sut/[^\s:,()]+):(\d+)(?:-(\d+))?", text or "")
    if not m:
        return None
    path, a, b = m.group(1), m.group(2), m.group(3)
    label = f"{os.path.basename(path)}:{a}" + (f"-{b}" if b else "")
    return f"[{label}](../{path}#L{a}" + (f"-L{b}" if b else "") + ")"


def source_link(e):
    """The entry's Source as a link, a docstring's file and line included, plus its Message's
    code line, so a message row links the doc and the code. A source outside sut/ links the entry."""
    out = [x for x in (sut_link(e.get("source")), sut_link(e.get("message"))) if x]
    out = list(dict.fromkeys(out))
    return ", ".join(out) if out else f"[expectations.md:{e['line']}](expectations.md#L{e['line']})"


def b_intent_lead(c):
    es = c.v("entries.rows")
    if not es:
        return [f"Not measured: {why_of(c, 'entries.count')}."]
    counts = {"spec": 0, "characterization": 0, "intent pick": 0}
    areas = set()
    for e in es:
        counts[entry_kind(c, e)[0]] += 1
        areas.add(area_of(c, e.get("area")))
    return ["Each row is a behavior the project's docs or code imply. Its kind says where a test's expected result "
            "comes from. Spec means a doc states it. Characterization means only today's code shows it, so a test pins "
            "what the code does now. An intent pick is a question to the user about which one is meant.", "",
            f"There are {len(es)} behaviors across {len(areas)} risk areas: {counts['spec']} spec, "
            f"{counts['characterization']} characterization and {counts['intent pick']} intent picks."]


def b_intent(c):
    rows, ns = [], []
    for e in c.v("entries.rows", []):
        kind, word, p = entry_kind(c, e)
        key = f"{area_of(c, e.get('area'))}: {e['id']}"
        conf = e.get("confidence_word") or "none"
        rows.append(f"| **{word}** | {cell(key)} | {cell(clip(e.get('claim'), 16))} ({e['id']}) | {conf} | {kind} | "
                    f"{source_link(e)} |")
        parts = []
        if e.get("message"):
            parts.append(f"Message: {e['message']}.")
        parts.append("Confidence: " + (e.get("confidence") or "expectations.md gives no Confidence line, so none") + ".")
        if e.get("open"):
            parts.append(f"Still unclear: {e['open']}.")
        if e.get("ran"):
            parts.append(f"Recon ran: {e['ran']}.")
        elif kind == "characterization":
            parts.append("No run recorded [claude] unverified.")
        if p:
            parts.append(f"Pick {p['key']}: " + ("waiting for the user." if p["state"] == "open" else
                                                 f"{p['answer'].rstrip('.')}, "
                                                 f"{'decided by default' if p['state'] == 'default' else 'their answer'}."))
        note = c.note(INTENT, e["id"], re.sub(r"\.\.+$", ".", " ".join(parts)))
        # Where a merged test holds the code to it, and any bug it found
        # there, so a bug on the report page has its story here too
        # (testFramer-1mq.14).
        bugs = [k for k in c.v("bugs.tests") or [] if c.v(f"bug.{k}.entry") == e["id"]]
        tested = [t for t in entry_tests(c, e["id"]) if t not in {k.split(":")[-1] for k in bugs}]
        if tested:
            note += " Merged tests that hold the code to it: " + ", ".join(f"`{t}`" for t in tested) + "."
        for k in bugs:
            bid = c.v(f"bug.{k}.bead")
            title = c.v(f"bead.{bid}.title") if bid else None
            note += (f" A harness test shows the code breaks it: `{k.split(':')[-1]}`, an expected failure"
                     + (f" written by {title} ({bid})." if title else "."))
        ns.append((key, note))
    if not rows:
        return []
    return [autolink(c, r) for r in table("| Status | Area | Intended behavior | Confidence | Kind | Confirm |", rows)] + notes(ns)


INTENT = "What does the stakeholder mean?"
HISTORY = "From history"


def history_rows(c):
    """The history lane's entries, a fix commit's or an open bug report's (testFramer-6w8.12)."""
    ids = set(c.v("history.entries") or [])
    return [e for e in c.v("entries.rows", []) if e["id"] in ids]


def issue_of(text):
    """(number, url) of the first GitHub issue or pull request URL in text."""
    m = re.search(r"(https://github\.com/[\w.-]+/[\w.-]+/(?:issues|pull)/(\d+))", text or "")
    return (m.group(2), m.group(1)) if m else (None, None)


def b_history_lead(c):
    if not c.has("history.fixes"):
        return [f"Not measured: {why_of(c, 'history.fixes')}."]
    out = ["Each row is a bug the project fixed before, or a bug report still open. A fix names a behavior that "
           "once broke, so a test of it keeps that bug from coming back unseen. An open report becomes a test "
           "expected to fail until the project fixes it.", "",
           f"Of {c.v('history.fixes')} fix commits in the history, {c.v('history.untested')} came with no test and "
           f"{c.v('history.linked')} name an issue or pull request. Recon turned {c.v('history.regressions')} into "
           f"behaviors to test, {c.v('history.regressions_untested')} of them from fixes with no test, and found "
           f"{c.v('history.known_bugs')} open bug reports to pin."]
    if not c.has("history.items"):
        out.append(f"No issue text was read: {why_of(c, 'history.items')}.")
    return out


def b_history(c):
    rows, ns = [], []
    for e in history_rows(c):
        num, url = issue_of(e.get("issue") or e.get("source"))
        tested = entry_tests(c, e["id"])
        if e.get("known-bug"):
            word, fix, test = "Open", f"issue #{num}" if num else e["id"], "none yet: a test expected to fail pins it"
        else:
            m = re.match(r'commit ([0-9a-f]+) "(.*)"', e.get("source") or "")
            fix = f"`{m.group(1)}` {clip(m.group(2), 8)}" if m else e.get("source") or e["id"]
            reg = e.get("regression") or ""
            test = "none" if reg.lower().startswith("no test") else reg.removeprefix("the fix changed ").strip() or "none"
            word = "Risk" if test == "none" else "Tested"
        if tested:
            word = "Tested"
        if url:
            confirm = f"[{'PR' if '/pull/' in url else 'issue'} #{num}]({url})"
        else:
            # history.sh writes a diff for its top rows only.
            m = re.match(r"commit ([0-9a-f]+)", e.get("source") or "")
            confirm = (f"[{m.group(1)}.diff](logs/history/{m.group(1)}.diff)"
                       if m and here(c, f"logs/history/{m.group(1)}.diff")
                       else f"[expectations.md:{e['line']}](expectations.md#L{e['line']})")
        rows.append(f"| **{word}** | {cell(fix)} | {cell(clip(e.get('claim'), 16))} ({e['id']}) | {cell(test)} | {confirm} |")
        parts = ["Confidence: " + (e.get("confidence") or "none given") + "."]
        if e.get("issue"):
            parts.append(f"Issue: {e['issue']}.")
        if e.get("known-bug"):
            parts.append(f"Still open: {e['known-bug']}.")
        if e.get("conflict"):
            parts.append(f"The code today: {e['conflict']}.")
        note = c.note(HISTORY, e["id"], re.sub(r"\.\.+", ".", " ".join(parts)))
        if tested:
            note += " Merged tests that hold the code to it: " + ", ".join(f"`{t}`" for t in tested) + "."
        ns.append((fix, note))
    if not rows:
        return []
    return [autolink(c, r) for r in table("| Status | Fix | Behavior | Test with the fix | Confirm |", rows)] + notes(ns)


def history_counts(c):
    """(past fixes guarded before, by the harness, after, of all), (open bugs pinned, of all), for PRESENT."""
    rows = history_rows(c)
    fixes = [e for e in rows if not e.get("known-bug")]
    before = {e["id"] for e in fixes if not (e.get("regression") or "").lower().startswith("no test")}
    alone = {e["id"] for e in fixes if entry_tests(c, e["id"])}
    known = [e for e in rows if e.get("known-bug")]
    pinned = {e["id"] for e in known if entry_tests(c, e["id"])}
    return (len(before), len(alone), len(before | alone), len(fixes)), (len(pinned), len(known))


def b_plan_lead(c):
    if c.v("plan.nodes") is None:
        return ["The plan isn't drafted yet. Recon drafts it after the user answers its questions, and this section shows "
                "it then."]
    return b_bead_graph(c)


def b_plan(c):
    nodes = c.v("plan.nodes")
    if not nodes:
        return []
    B = beads(c)
    mg = merges(c)
    edges = c.v("plan.edges") or []
    rows, ns = [], []
    for n in nodes:
        b = B[n["id"]]
        if b["skipped"]:
            word = "Skipped"
        elif b["kind"] == "reserve" and not b["merged"] and b["reserve"] in (None, "reserve"):
            word = "Reserve"
        else:
            word = state_word(b)
        proves = c.v(f"brief.{b['id']}.proves") or clean_text(b["summary"]) or "not in plan.json"
        rows.append(f"| **{word}** | {cell(name(b))} | {cell(proves)} | [plan.json](plan.json) |")
        m = mg.get(b["id"])
        if word == "Skipped":
            default = "Left out of the plan: " + (clean_text(b["why"]) or "the plan gives no reason.")
        elif m:
            default = (f"Merged at minute {m['minute']} of the build." if m["minute"] is not None
                       else "Merged, at a minute not measured.")
        elif word == "Reserve":
            r = next((r for r in c.v("reserve.rows") or [] if r["id"] == b["id"]), None)
            default = (f"Held in reserve, estimate {r['estimate']} min." + (f" {clean_text(r['reason'])}" if r["reason"] else "")) if r else \
                "Held in reserve until a worker is free and the time left fits."
        else:
            waits = [B[e["from"]] for e in edges if e["to"] == b["id"] and e["from"] in B]
            default = ("Waits on " + ", ".join(name(w) for w in waits) + "." if waits
                       else "Waits on no other bead.")
            if b["oracle"]:
                default += f" Its expected result comes from: {b['oracle']}."
        ns.append((name(b), c.note("Draft plan", b["id"], default)))
    return [autolink(c, r) for r in table("| Status | Item | Provides or proves | Confirm |", rows)] + notes(ns)


def b_recon_sources(c):
    rows = [("report.md", "recon's one-screen summary"),
            ("picks.md", "every question put to the user, with the case for each answer"),
            ("expectations.md", "every rule the project's docs or code imply, with its source and confidence"),
            ("stakes.md", "the behaviors the user said matter most, in their words"),
            ("plan.json", "the plan: its tasks and which waits on which, as approved"), ("docs/facts.json", "every value in this doc, with its source")]
    out = [f"| [{os.path.basename(r)}]({r}) | {h} |" for r, h in rows if here(c, r)]
    out += [f"| [recon/{n}.md](recon/{n}.md) | recon's notes on {LANE_WHAT.get(n, n)} |" for n in LANES_SHOWN
            if here(c, f"recon/{n}.md")]
    return table("| File | Holds |", out)


LANES_SHOWN = factlib.LANES
# Each recon step (an agent the rig calls a lane) in plain words.
LANE_WHAT = {"shape": "what kind of program it is", "map": "how its code is laid out",
             "surface": "which kinds of test can reach it", "tools": "which test tools fit it",
             "standup": "installing and starting it", "tests": "running its own tests",
             "coverage": "how much code its own tests run", "mutation": "the first mutant run",
             "slow": "rerunning its slowest tests", "stakes": "where a bug would cost most",
             "docs": "the rules its docs and messages state",
             "history": "the bugs its history shows it fixed, and the reports still open"}


BUILDERS = {k[2:]: v for k, v in globals().items() if k.startswith("b_") and k != "b_terms"}


# --- prose blocks ---

def code_lines(c, ref):
    m = re.match(r"^(.+?)#L(\d+)(?:-L?(\d+))?$", ref or "")
    if not m:
        return None, None, None
    path, a, b = m.group(1), int(m.group(2)), int(m.group(3) or m.group(2))
    lines = read(os.path.join(c.root, path)).split("\n")
    return path, (a, b), lines[a - 1:b] if b <= len(lines) else None


def link_to(ref):
    m = re.match(r"^(.+?)#L(\d+)(?:-L?(\d+))?$", ref or "")
    if not m:
        return f"[{os.path.basename(ref)}](../{ref})" if ref else ""
    path, a, b = m.group(1), m.group(2), m.group(3)
    label = f"{os.path.basename(path)}:{a}" + (f"-{b}" if b else "")
    anchor = f"#L{a}" + (f"-L{b}" if b else "")
    return f"[{label}](../{path}{anchor})"


def slot_block(c, section, blk):
    sid = f"{section}/{blk['slot']}"
    rec = (c.by_slot.get(sid) or [None])[0]
    if rec is None or rec.get("cut"):
        return [blk.get("prefix", "") + (c.empty if rec is None else CUT)]
    return [blk.get("prefix", "") + c.text(rec) + c.mark(rec)]


def list_block(c, section, blk):
    recs = [r for r in c.by_slot.get(f"{section}/{blk['list']}", []) if not r.get("cut")]
    if not recs:
        return [c.empty]
    form = blk.get("form")
    if form == "talk":
        rows, ns = [], []
        for i, r in enumerate(recs, 1):
            rows.append(f"| **Say** | {i} | {cell(c.text(r))} | {link_to(r.get('show'))} |")
            ns.append((str(i), (c.text(r, "note") or "Evidence in the linked line.") + c.mark(r)))
        return table("| Status | # | Point | Show |", rows) + notes(ns)
    if form == "qa":
        rows, ns = [], []
        for r in recs:
            q = c.text(r, "question")
            rows.append(f"| **Answer** | {cell(q)} | {cell(c.text(r, 'short'))} | {link_to(r.get('code'))} |")
            ns.append((q, c.text(r) + c.mark(r)))
        return table("| Status | Question | Short answer | Code |", rows) + notes(ns)
    if form == "keyline":
        out = []
        for r in recs:
            key = r.get("test", "")
            path, span, lines = code_lines(c, r.get("code"))
            if key:
                driver = c.v(f"test.{key}.driver", "not in TRACE")
                ids = ", ".join(dict.fromkeys(ENTRY.findall(c.v(f"test.{key}.oracle", "")))) or "no entry"
                head = f"**{c.text(r, 'name')}, {ids}.** Why it exists: {driver}."
            else:
                # During the build trace.tsv isn't written, so a record cites its bead's brief instead.
                ids = entries(c.v(f"brief.{r.get('bead', '')}.oracle"))
                head = f"**{c.text(r, 'name')}" + (f", {ids}" if ids != "none" else "") + ".**"
            out += [f"{head} {c.text(r)}{c.mark(r)} {link_to(r.get('code'))}", ""]
            if lines is not None:
                lang = LANG.get(os.path.splitext(path)[1], "text")
                out += [f"```{lang}"] + dedent(lines) + ["```", ""]
        return out
    if form == "step":
        out = []
        for i, r in enumerate(recs, 1):
            out += [f"**Step {i}.** {c.text(r)}{c.mark(r)}", ""]
            if r.get("command"):
                out += ["```sh", r["command"], "```", ""]
        return out
    return [f"{c.text(r)}{c.mark(r)}" for r in recs]


def dedent(lines):
    pad = min((len(l) - len(l.lstrip()) for l in lines if l.strip()), default=0)
    return [l[pad:] for l in lines]


# --- the doc ---

def render(root, doc):
    """(markdown, stale list) for the doc from its layout, facts and prose."""
    c = Ctx(root, doc)
    lay = layout(doc)
    out = [f"# {prose.render_text(root, c.facts, lay['title'])}", ""]
    terms_at = None
    for sec in lay["sections"]:
        if sec["name"]:
            out += [f"## {sec['name']}", ""]
        for blk in sec["blocks"]:
            if blk.get("table") == "terms":
                terms_at = len(out)
                continue
            if "table" in blk:
                lines = [link_stakes(c, l) if l.startswith("|") else l for l in BUILDERS[blk["table"]](c)]
            elif "heading" in blk:
                lines = [f"### {blk['heading']}"]
            elif "slot" in blk:
                lines = slot_block(c, sec["name"], blk)
            elif "list" in blk:
                lines = list_block(c, sec["name"], blk)
            else:
                lines = prose.render_text(root, c.facts, blk["text"]).split("\n")
            if lines:
                out += lines + [""]
    # The person shows as the user, and the [frank] tag as [user], in agent
    # text quoted here too (testFramer-1mq.14). Terms then define what shows.
    out = [canon.user_words(l) for l in out]
    if terms_at is not None:
        out[terms_at:terms_at] = b_terms(c, "\n".join(out)) + [""]
    text = "\n".join(out)
    text = re.sub(r"\n{3,}", "\n\n", text).rstrip() + "\n"
    # Every function name and file:line opens Explore's code view (testFramer-1mq.13).
    text = coderefs.Index.for_run(root).linkify(text, viewer=EXPLORE.split("#")[0], up="../", root=root)
    return text, c.stale


def layout_problems(root, doc):
    """Slots the layout needs that have no record, and data slots whose record has no claim."""
    c = Ctx(root, doc)
    out = []
    for sec in layout(doc)["sections"]:
        for blk in sec["blocks"]:
            if "slot" in blk:
                sid = f"{sec['name']}/{blk['slot']}"
                rec = (c.by_slot.get(sid) or [None])[0]
                if rec is None:
                    out.append((sid, f"no record. Write one: {blk.get('ask', '')}"))
                elif blk.get("about") == "data" and not rec.get("cut") and not rec.get("claims"):
                    out.append((sid, "this slot is about data, so its record needs a --claim the facts can hold it to"))
            elif "list" in blk:
                sid = f"{sec['name']}/{blk['list']}"
                recs = c.by_slot.get(sid, [])
                if len(recs) < blk.get("min", 0):
                    out.append((sid, f"{len(recs)} records, {blk['min']} at least: {blk.get('ask', '')}"))
    return out


def write(root, doc):
    text, stale = render(root, doc)
    path = os.path.join(root, ".framer", doc + ".md")
    if read(path) != text:
        tmp = path + ".render.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    sp = os.path.join(root, ".framer", "docs", "stale.tsv")
    os.makedirs(os.path.dirname(sp), exist_ok=True)
    others = [l for l in read(sp).splitlines() if l and not l.startswith(("doc\t", doc + "\t"))]
    rows = others + [f"{doc}\t{i}\t{s}\t{m}" for i, s, m in stale]
    with open(sp, "w", encoding="utf-8") as f:
        f.write("doc\tid\tslot\twhy\n" + "".join(r + "\n" for r in rows))
    return stale
