#!/usr/bin/env python3
"""Every value RECON, BUILD and PRESENT show, as keyed facts with their sources.

usage: facts.py ROOT            write ROOT/.framer/docs/facts.json, print the count
       facts.py ROOT --print    print the facts as JSON, write nothing

testFramer-y7n [frank 2026-12-07]: no doc content is typed into markdown.
Scripts write the facts here, the docs agent writes prose that cites them
(prose.py), and docs-render.py builds the docs from both. The viewer cold
read found every stale or false part of the docs was agent-typed text no
script refreshed. Explore, built from raw data, had none.

The file is rebuilt whole from the run's files and beads each time, never
merged with the old one, so a fact whose source is gone is gone. A fact is

    {"value": ..., "source": "gain.md", "at": "gain.md:17",
     "unit": "%", "subject": "sut/pkg/mod.py", "label": "`mod.py`",
     "alias": ["CLI"], "why": "..."}

Only value and source are always there. A value is a number, string, bool,
list or dict, never prose. A missing input gives value null and a why,
never 0. Keys are dotted and stable across runs, with the subject in the
key, as gain.module.android_handler.gain. A measure an open watch fault
broke carries the fault's sentence as its why and the fault ids as fault.
"""
import ast
import json
import os
import re
import subprocess
import sys


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def num(s):
    s = str(s).strip().rstrip("%")
    try:
        return int(s)
    except ValueError:
        try:
            return float(s)
        except ValueError:
            return None


class Facts:
    def __init__(self, root):
        self.root = root
        self.fr = os.path.join(root, ".framer")
        self.out = {}

    def put(self, key, value, source, at=None, **extra):
        f = {"value": value, "source": source}
        if at:
            f["at"] = at
        f.update({k: v for k, v in extra.items() if v not in (None, "", [])})
        self.out[key] = f

    def missing(self, key, source, why, **extra):
        self.put(key, None, source, why=why, **extra)

    def line_of(self, rel, text, needle):
        i = text.find(needle)
        return f"{rel}:{text.count(chr(10), 0, i) + 1}" if i >= 0 else rel


def env_file(path):
    out = {}
    for line in read(path).splitlines():
        m = re.match(r"^([A-Z_][A-Z0-9_]*)=(.*)$", line.strip())
        if m:
            out[m.group(1)] = m.group(2).strip().strip('"')
    return out


# --- the run ---

def run_facts(F):
    sut = env_file(os.path.join(F.fr, "sut.env"))
    run = env_file(os.path.join(F.fr, "run.env"))
    name = sut.get("SUT_NAME") or re.sub(r"\.git$", "", (sut.get("SUT_URL") or "").rstrip("/").split("/")[-1]) or "SUT"
    F.put("run.sut_name", name, "sut.env")
    if sut.get("SUT_COMMIT"):
        F.put("run.sut_commit", sut["SUT_COMMIT"][:12], "sut.env")
    url = re.sub(r"\.git$", "", sut.get("SUT_URL") or "")
    if re.fullmatch(r"https://[A-Za-z0-9./_-]+", url):
        F.put("run.sut_url", url, "sut.env")
    if run.get("CHECK_STOP"):
        F.put("run.check_stop", num(run["CHECK_STOP"]), "run.env", unit="min")
    # A spend cap is money, not time. Run demo-qs-2 stopped at minute 195 of
    # 360 near its session's 120 USD cap, and no page said which budget it was.
    # Whoever launches the session with a cap appends SPEND_CAP_USD, and a
    # stop for spend appends SPEND_AT_STOP_USD beside its CHECK_STOP.
    for key, fact in (("SPEND_CAP_USD", "run.spend_cap_usd"), ("SPEND_AT_STOP_USD", "run.spend_at_stop_usd")):
        if re.fullmatch(r"\d+(?:\.\d+)?", run.get(key) or ""):
            F.put(fact, num(run[key]), "run.env", unit="USD")
    # A clocked run's length in minutes from the start of the build, wrap
    # included. Run demo-qs-3 had a 90-minute clock and no page could say so.
    if run.get("CLOCK") != "unclocked" and re.fullmatch(r"\d+", run.get("BUILD_MINUTES") or ""):
        F.put("run.clock_minutes", num(run["BUILD_MINUTES"]), "run.env", unit="min")
    stops = re.findall(r"^CHECK_STOP=(\d+)", read(os.path.join(F.fr, "run.env")), re.M)
    if len(stops) > 1 and run.get("CLOCK") == "unclocked" and stops[-1] != stops[-2]:
        F.put("run.planned_stop", num(stops[-2]), "run.env", unit="min")
    F.put("run.replay", os.path.exists(os.path.join(F.fr, "replay.env")), ".framer/replay.env")


# --- beads ---

def bead_list(root):
    try:
        r = subprocess.run(["bd", "list", "--all", "--limit", "0", "--json"], cwd=root, capture_output=True,
                           text=True, stdin=subprocess.DEVNULL, timeout=60)
        return json.loads(r.stdout or "[]") if r.returncode == 0 else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def git_merges(root):
    """Bead ids with a 'Merge <id>: ' commit on main."""
    try:
        r = subprocess.run(["git", "log", "main", "--merges", "--format=%s"], cwd=root, capture_output=True, text=True,
                           stdin=subprocess.DEVNULL, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return set()
    return {m.group(1) for m in re.finditer(r"^Merge ([^ :]+): ", r.stdout, re.M)} if r.returncode == 0 else set()


def brief(fr, bid):
    text = read(os.path.join(fr, "briefs", bid + ".md"))
    out = {}
    for line in text.splitlines():
        m = re.match(r"^(Proves|Oracle|Break):\s*(.*)$", line)
        if m:
            out[m.group(1).lower()] = m.group(2).strip()
    return out


def bead_facts(F):
    beads = bead_list(F.root)
    if beads is None:
        F.missing("beads.merged", "bd list", "bd list failed or found no beads database")
        return
    # Reserve beads carry a reserve label and no test label. Run 12's
    # roll-forward counted 7 merged where git shows 10, missing them.
    work = [b for b in beads if set(b.get("labels") or []) & {"capability", "test", "reserve"}]
    # A merge on main is the merge, whatever bd says. Run 12's roll-forward
    # merged 10 beads it never closed, and PRESENT said 0 merged.
    on_main = git_merges(F.root)
    merged = [b for b in work if b.get("status") == "closed" or b["id"] in on_main]
    caps = [b for b in merged if "capability" in (b.get("labels") or [])]
    # Every bead the plan holds: planned, reserve and left out. plan.planned
    # counts the planned ones (testFramer-1mq.14). BUILD said "18 beads
    # planned" beside "13 planned" from this key's old name.
    F.put("beads.total", len(work), "bd list", unit="beads")
    # Beads the run added after go, such as survivor beads, so the plan's
    # counts plus these add up to beads.total. Run demo-qs-2's BUILD said
    # 79 beads in all beside 82, missing 3 survivor beads.
    nodes = F.out.get("plan.nodes", {}).get("value")
    if nodes is None:
        F.missing("beads.added", "bd list", "plan.json isn't written yet")
    else:
        ids = {n["id"] for n in nodes}
        added = sum(1 for b in work if b["id"] not in ids)
        F.put("beads.added", added, "bd list and plan.json", unit="beads")
        # The beads the build set out to finish: every bead but those the plan left
        # out. Run demo-qs-2 read "14 of the 76 planned" beside "65 unfinished" and
        # "82 in all". Its ledger is 76 planned + 3 added = 79 = 14 merged + 65.
        skipped = {n["id"] for n in nodes if n.get("skipped")}
        F.put("beads.to_build", sum(1 for b in work if b["id"] not in skipped), "bd list and plan.json", unit="beads")
    F.put("beads.merged", len(merged), "bd list")
    F.put("beads.merged_capability", len(caps), "bd list")
    F.put("beads.merged_test", len(merged) - len(caps), "bd list")
    F.put("beads.unfinished", len([b for b in work if b.get("status") == "deferred"]), "bd list")
    F.put("beads.in_progress", len([b for b in work if b.get("status") == "in_progress" and b not in merged]), "bd list")
    # Every rework, live or after merge, puts a "[frank] rework" or
    # "[claude] rework" line in the bead's notes, which route.sh counts too.
    # gate-log.md logs only a rework after merge, so run demo-qs-1's live
    # rework read as 0 reworked (testFramer-own.250).
    rw = {b["id"]: len(re.findall(r"^\[(?:frank|claude)\] rework\b", b.get("notes") or "", re.M)) for b in work}
    F.put("gate.reworks", sum(rw.values()), "bd list", unit="reworks")
    F.put("gate.reworked", sorted(i for i, n in rw.items() if n), "bd list")
    for b in work:
        bid = b["id"]
        meta = b.get("metadata") or {}
        status = "closed" if b in merged else b.get("status")
        rec = {"title": re.sub(r"\s+", " ", b.get("title") or bid).strip(), "status": status,
               "kind": "capability" if "capability" in (b.get("labels") or []) else "test",
               "merged_minute": num(meta.get("merged_minute")) if meta.get("merged_minute") is not None else None}
        for k in ("read_depth", "read_seconds", "read_lines", "claimed_minute"):
            if meta.get(k) not in (None, ""):
                rec[k] = num(meta[k]) if k != "read_depth" else str(meta[k])
        rec.update(brief(F.fr, bid))
        label = f"{rec['title']} ({bid})"
        F.put(f"bead.{bid}", bid, "bd list", label=label)
        for k, v in rec.items():
            if v is not None:
                F.put(f"bead.{bid}.{k}", v, "bd list" if k not in ("proves", "oracle", "break") else f"briefs/{bid}.md",
                      label=label)


# --- coverage gain (gain.md, written by gain.sh) ---

def points(delta, total):
    """A change in percentage points from counts, to one place: 13 of 1400 is 0.9, never 56.6 - 55.6."""
    return round(100.0 * delta / total, 1) if total else None


# The facts each coverage kind's three rows give.
GAIN_KEYS = ("before", "before_pct", "alone", "alone_pct", "after", "after_pct", "total", "points")


def gain_facts(F):
    rel = "gain.md"
    gain = read(os.path.join(F.fr, rel))
    if not gain:
        F.missing("gain.lines.delta", rel, "gain.md isn't written yet")
        return
    top = gain.split("\n## ", 1)[0]
    rows = {}
    # A test with no cover report makes harness alone and after lower bounds,
    # written "at least N" (covunion.py, testFramer-7qn).
    for m in re.finditer(r"^\| (Before|Harness alone|After)[^|]* \| (?:at least )?(\d+) of (\d+)[^|]* \| "
                         r"(?:at least )?([\d.]+)% \|", top, re.M):
        rows[m.group(1)] = (int(m.group(2)), int(m.group(3)), float(m.group(4)), m.group(0))
    missing = [l.strip() for l in read(os.path.join(F.fr, "gain", "harness.missing")).splitlines() if l.strip()]
    F.put("gain.lines.lower_bound", bool(missing) or "at least" in top, "gain/harness.missing" if missing else rel)
    if missing:
        F.put("gain.lines.missing_covers", missing, "gain/harness.missing")
    names = {"Before": "before", "Harness alone": "alone", "After": "after"}
    for k, (c, n, p, line) in rows.items():
        at = F.line_of(rel, gain, line)
        F.put(f"gain.lines.{names[k]}", c, rel, at, unit="lines")
        F.put(f"gain.lines.{names[k]}_pct", p, rel, at, unit="%")
        F.put("gain.lines.total", n, rel, at, unit="lines")
    if "Before" in rows and "After" in rows:
        F.put("gain.lines.delta", rows["After"][0] - rows["Before"][0], rel, F.line_of(rel, gain, "| Gain"), unit="lines")
        # The Gain row's points come from counts. Subtracting two rounded
        # percents gave +14.0 where gain.md said +13.9.
        pm = re.search(r"^\| Gain \| [^|]* \| (?:at least )?([+-]?[\d.]+) points \|", top, re.M)
        F.put("gain.lines.points", float(pm.group(1)) if pm else points(rows["After"][0] - rows["Before"][0], rows["After"][1]),
              rel, unit="points")
    else:
        F.missing("gain.lines.delta", rel, "gain.md has no before and after line rows")
    # Numbers that can't all hold read not measured, with them and why
    # (gain.sh, testFramer-6w8.29). Smoke run cc-smoke-3 had branches 380
    # before, 688 harness alone and 1081 after, of 1084.
    nm = re.search(r"^The harness's gain isn't measured, since the line numbers can't all hold: (.*)$", top, re.M)
    if nm:
        for k in GAIN_KEYS + ("delta",):
            F.missing(f"gain.lines.{k}", rel, fault_why(nm.group(1)), at=F.line_of(rel, gain, nm.group(0)))
    br = re.search(r"^## Branches\n(.*?)(?=^## |\Z)", gain, re.M | re.S)
    nm = re.search(r"^Branches: not measured, since the numbers can't all hold: (.*)$", br.group(1), re.M) if br else None
    if nm:
        for k in GAIN_KEYS:
            F.missing(f"gain.branches.{k}", rel, fault_why(nm.group(1)), at=F.line_of(rel, gain, nm.group(0)))
    elif br:
        for m in re.finditer(r"^\| (Before|Harness alone|After)[^|]* \| (\d+) of (\d+) \| ([\d.]+)% \|", br.group(1), re.M):
            at = F.line_of(rel, gain, m.group(0))
            F.put(f"gain.branches.{names[m.group(1)]}", int(m.group(2)), rel, at, unit="branches")
            F.put(f"gain.branches.{names[m.group(1)]}_pct", float(m.group(4)), rel, at, unit="%")
            F.put("gain.branches.total", int(m.group(3)), rel, at, unit="branches")
    line = re.search(r"^Branches: ([\d.]+)% before, ([\d.]+)% after", gain, re.M)
    if line and "gain.branches.before_pct" not in F.out:
        at = F.line_of(rel, gain, line.group(0))
        F.put("gain.branches.before_pct", float(line.group(1)), rel, at, unit="%")
        F.put("gain.branches.after_pct", float(line.group(2)), rel, at, unit="%")
    # From counts when gain.md has them. Run demo-qs-2's 13 of 1400 branches is
    # 0.93 points, and subtracting 55.6 from 56.6 said 1.0 (testFramer-own).
    def has(*keys):
        return all((F.out.get(k) or {}).get("value") is not None for k in keys)
    if has("gain.branches.before", "gain.branches.after", "gain.branches.total"):
        F.put("gain.branches.points", points(F.out["gain.branches.after"]["value"] - F.out["gain.branches.before"]["value"],
                                             F.out["gain.branches.total"]["value"]), rel, unit="points")
    elif has("gain.branches.before_pct", "gain.branches.after_pct"):
        F.put("gain.branches.points", round(F.out["gain.branches.after_pct"]["value"] -
                                            F.out["gain.branches.before_pct"]["value"], 1), rel, unit="points")
    mods = re.search(r"^## Per risk module\n(.*?)(?=^## |\Z)", gain, re.M | re.S)
    if mods:
        seen = {}
        for m in re.finditer(r"^\| `([^`]+)` \| (\d+) of (\d+), [\d.]+% \| (\d+), [\d.]+% \| (\d+), [\d.]+% \| ([+-]?\d+) \|",
                             mods.group(1), re.M):
            path = m.group(1)
            base = os.path.basename(path)
            stem = os.path.splitext(base)[0]
            seen[stem] = seen.get(stem, 0) + 1
            key = stem if seen[stem] == 1 else path.replace("/", ":")
            at = F.line_of(rel, gain, m.group(0))
            meta = dict(subject=path, label=f"`{base}`", alias=aliases(F, path))
            F.put(f"gain.module.{key}", path, rel, at, **meta)
            F.put(f"gain.module.{key}.total", int(m.group(3)), rel, at, unit="lines", **meta)
            F.put(f"gain.module.{key}.before", int(m.group(2)), rel, at, unit="lines", **meta)
            F.put(f"gain.module.{key}.alone", int(m.group(4)), rel, at, unit="lines", **meta)
            F.put(f"gain.module.{key}.after", int(m.group(5)), rel, at, unit="lines", **meta)
            F.put(f"gain.module.{key}.gain", int(m.group(6)), rel, at, unit="lines", **meta)
            risk_gain = F.out.get("gain.risk_modules.gain", {}).get("value", 0) + int(m.group(6))
            F.put("gain.risk_modules.gain", risk_gain, rel, F.line_of(rel, gain, "## Per risk module"), unit="lines")
        if "gain.risk_modules.gain" in F.out and F.out.get("gain.lines.delta", {}).get("value") is not None:
            F.put("gain.other_files.gain", F.out["gain.lines.delta"]["value"] - F.out["gain.risk_modules.gain"]["value"],
                  rel, why=None, unit="lines")
    mutation_facts(F, rel, gain)


# Statuses that say no test ran a mutant's line: mutmut, mutinc.sh and Stryker or PIT.
NO_TEST = {"no-tests", "not-reached", "NoCoverage", "no-coverage", "NO_COVERAGE"}


def no_test_facts(F):
    """gain.mutants.no_test: scored mutants no test ran the line of, after the harness (testFramer-1mq.14).

    They count as not killed. Explore's map shows them as No tests, so the
    docs name them too. Left out ids, as gain.sh reads them, don't count."""
    g = os.path.join(F.fr, "gain")
    rel = "gain/mutants-after.tsv" if os.path.isfile(os.path.join(g, "mutants-after.tsv")) else "gain/mutants-before.tsv"
    text = read(os.path.join(F.fr, rel))
    if not text:
        return
    out = set()
    for name in ("survivors-before.tsv", "survivors-after.tsv"):
        for line in read(os.path.join(g, name)).splitlines():
            r = line.split("\t")
            if len(r) >= 6 and not line.startswith("#") and (r[5] == "likely" or r[4] == "wording-only"):
                out.add(r[0])
    n = 0
    for line in text.splitlines():
        r = line.split("\t")
        if len(r) >= 4 and not line.startswith("#") and r[3] in NO_TEST and r[0] not in out:
            n += 1
    F.put("gain.mutants.no_test", n, rel, unit="mutants")


def aliases(F, path):
    """What prose may call a module besides its name: the CLI for an entry point."""
    out = []
    if os.path.basename(path).startswith("__main__."):
        out += ["CLI", "command line"]
    return out


def mutation_facts(F, rel, gain):
    # gain.sh before testFramer-1mq.14 said "meaningful" for the scored base.
    mu = re.search(r"^Over all (\d+) (?:meaningful|scored) mutants: before (\d+) killed, ([\d.]+)%\. "
                   r"After (\d+)(?: to (\d+))? killed, ([\d.]+)%(?: to ([\d.]+)%)?\.", gain, re.M)
    if mu:
        d, kb, pb, lo, hi, plo, phi = mu.groups()
        at = F.line_of(rel, gain, mu.group(0))
        # The scored base, one key whatever line it's read from (testFramer-1mq.14).
        F.put("gain.mutants.scored", int(d), rel, at, unit="mutants")
        F.put("gain.mutants.before", int(kb), rel, at, unit="mutants")
        F.put("gain.mutants.before_pct", float(pb), rel, at, unit="%")
        F.put("gain.mutants.after.lo", int(lo), rel, at, unit="mutants")
        F.put("gain.mutants.after.hi", int(hi or lo), rel, at, unit="mutants")
        F.put("gain.mutants.after.lo_pct", float(plo), rel, at, unit="%")
        F.put("gain.mutants.after.hi_pct", float(phi or plo), rel, at, unit="%")
        F.put("gain.mutants.state", "measured", rel, at)
    else:
        line = next((l for l in gain.split("\n") if l.startswith(("After:", "Mutation before:", "Over all"))), "")
        state = "failed" if "FAILED" in line else ("pending" if "pending" in line else "not measured")
        F.put("gain.mutants.state", state, rel, F.line_of(rel, gain, line) if line else rel)
    # How many recon made, how many ran before its time ran out, how many
    # of those are left out as equivalent or wording-only, and the scored
    # rest (run demo-qs-1: 3074 made, 1620 run, 13 left out, 1607 scored).
    # The older line said "reached" for run (testFramer-1mq.14).
    gen = (re.search(r"^Recon made (\d+) mutants?\. (?:(\d+) ran before its time ran out|All of them ran|It ran)"
                     r".*?(?:so (\d+) (?:is|are) scored|All (\d+) run (?:is|are) scored)\.", gain, re.M)
           or re.search(r"^Recon generated (\d+) mutants?\. Its before run reached (?:(\d+) of them|all of them|it) "
                        r"and scored (\d+)\.()", gain, re.M))
    if gen:
        g, r = int(gen.group(1)), int(gen.group(2) or gen.group(1))
        sc = int(gen.group(3) or gen.group(4))
        at = F.line_of(rel, gain, gen.group(0))
        F.put("gain.mutants.generated", g, rel, at, unit="mutants")
        F.put("gain.mutants.ran", r, rel, at, unit="mutants")
        F.put("gain.mutants.scored", sc, rel, at, unit="mutants")
        F.put("gain.mutants.unrun", g - r, rel, at, unit="mutants")
        F.put("gain.mutants.excluded", r - sc, rel, at, unit="mutants")
    else:
        lo = re.search(r"^Over all \d+ (?:meaningful|scored) mutants:.*? (\d+) equivalent or wording-only left out\.", gain, re.M)
        if lo:
            F.put("gain.mutants.excluded", int(lo.group(1)), rel, F.line_of(rel, gain, lo.group(0)), unit="mutants")
    no_test_facts(F)
    me = re.search(r"^\| Meaningful only \| (\d+) \| (\d+), ([\d.]+)% \| (\d+), ([\d.]+)% \| ([+-]?\d+) \|", gain, re.M)
    if me:
        at = F.line_of(rel, gain, me.group(0))
        for k, v, u in (("total", me.group(1), "mutants"), ("before", me.group(2), "mutants"),
                        ("before_pct", me.group(3), "%"), ("after", me.group(4), "mutants"),
                        ("after_pct", me.group(5), "%"), ("new", me.group(6), "mutants")):
            F.put(f"gain.mutants.meaningful.{k}", num(v), rel, at, unit=u)
    reach = re.search(r"^Where the harness runs: (\d+) of (\d+) killed, ([\d.]+)%, against (\d+) before, ([\d.]+)%\.",
                      gain, re.M)
    if reach:
        a, n, pa, b, pbr = reach.groups()
        at = F.line_of(rel, gain, reach.group(0))
        F.put("gain.mutants.reach.total", int(n), rel, at, unit="mutants")
        F.put("gain.mutants.reach.after", int(a), rel, at, unit="mutants")
        F.put("gain.mutants.reach.after_pct", float(pa), rel, at, unit="%")
        F.put("gain.mutants.reach.before", int(b), rel, at, unit="mutants")
        F.put("gain.mutants.reach.before_pct", float(pbr), rel, at, unit="%")
    # The per-module table: mutants run in both phases, killed before and after.
    for m in re.finditer(r"^\| `([^`]+)`( \([^)]*\))? \| (\d+) \| (\d+), ([\d.]+)% \| (\d+), ([\d.]+)% \| ([+-]?\d+) \|",
                         gain, re.M):
        path = m.group(1)
        hot = "hotspot" in (m.group(2) or "")
        stem = os.path.splitext(os.path.basename(path))[0]
        at = F.line_of(rel, gain, m.group(0))
        meta = dict(subject=path, label=f"`{os.path.basename(path)}`", alias=aliases(F, path), hotspot=hot or None)
        for k, v, u in (("run", m.group(3), "mutants"), ("before", m.group(4), "mutants"),
                        ("after", m.group(6), "mutants"), ("new", m.group(8), "mutants")):
            F.put(f"gain.mutants.module.{stem}.{k}", int(v), rel, at, unit=u, **meta)
    al = re.search(r"^\| All \| (\d+) \| (\d+), ([\d.]+)% \| (\d+), ([\d.]+)% \| ([+-]?\d+) \|", gain, re.M)
    if al:
        at = F.line_of(rel, gain, al.group(0))
        for k, v, u in (("run", al.group(1), "mutants"), ("before", al.group(2), "mutants"),
                        ("before_pct", al.group(3), "%"), ("after", al.group(4), "mutants"),
                        ("after_pct", al.group(5), "%"), ("new", al.group(6), "mutants")):
            F.put(f"gain.mutants.all.{k}", num(v), rel, at, unit=u)
    # Survivors after: behavior mutants a test ran and none failed on. Every
    # page that says survivors means this count (demo-qs-2 panel 2 found 1417,
    # 1321 and 1421 for it, each with a different base).
    sv = re.search(r"^Survivors after the harness: (\d+) behavior\b", gain, re.M)
    if sv:
        F.put("gain.mutants.survived", int(sv.group(1)), rel, F.line_of(rel, gain, sv.group(0)), unit="mutants")
    rb = re.search(r"^Mutation before: (\d+) of (\d+) killed, ([\d.]+)%", gain, re.M)
    if rb:
        at = F.line_of(rel, gain, rb.group(0))
        F.put("gain.mutants.recon.before", int(rb.group(1)), rel, at, unit="mutants")
        F.put("gain.mutants.recon.total", int(rb.group(2)), rel, at, unit="mutants")
        F.put("gain.mutants.recon.before_pct", float(rb.group(3)), rel, at, unit="%")
    # The SUT's own test files the before score ran without. Run demo-qs-2's
    # before left out its report and plot tests while the after ran the
    # harness's report tests, and no page said so near the headline.
    sl = re.search(r"^The SUT's own run left out (.*?), so the before score ran without \d+ test files?: (.+?)\.?$", gain, re.M)
    if sl:
        F.put("gain.mutants.before_left_out", re.findall(r"`([^`]+)`", sl.group(2)), rel, F.line_of(rel, gain, sl.group(0)))
        F.put("gain.mutants.before_left_out.why", sl.group(1).strip(), rel, F.line_of(rel, gain, sl.group(0)))
    lo = re.search(r"^### Tests the mutation runs left out\n(.*?)(?=^#|\Z)", gain, re.M | re.S)
    if lo and not lo.group(1).strip().startswith("No harness test"):
        F.put("gain.mutants.left_out", [l for l in lo.group(1).strip().split("\n") if l.strip()], rel,
              F.line_of(rel, gain, "### Tests the mutation runs left out"))


# --- the gate ---

def gate_facts(F):
    rel = "gate-log.md"
    text = read(os.path.join(F.fr, rel))
    ev = re.findall(r"^## T\+(\d+) (auto|live|stop|read|rework) (\S+)$", text, re.M)
    done = {i for _, e, i in ev if e in ("read", "rework")}
    caps = set(re.findall(r"^## T\+\d+ auto (\S+)\n(?:(?!## ).*\n)*?Kind: capability$", text, re.M))
    queue = [{"id": i, "minute": int(t), "read": i in done, "capability": i in caps} for t, e, i in ev if e == "auto"]
    F.put("gate.auto", len(queue), rel)
    F.put("gate.live", sum(1 for _, e, _ in ev if e == "live"), rel)
    F.put("gate.read", sum(1 for q in queue if q["read"]), rel)
    if (F.out.get("gate.reworks") or {}).get("source") != "bd list":
        F.put("gate.reworks", sum(1 for _, e, _ in ev if e == "rework"), rel)
    F.put("gate.queue", queue, rel)


# --- reserve and survivors ---

RESERVE_FACT = {"reserve": "left in reserve", "pulled": "started, not finished", "merged": "merged",
                "started": "started, not finished"}


def reserve_facts(F):
    rel = "reserve.tsv"
    tsv = read(os.path.join(F.fr, rel))
    if not tsv:
        F.put("reserve.count", 0, rel)
        return
    rule, rows = "", []
    for line in tsv.splitlines():
        if line.startswith("# "):
            rule = line[2:].strip()
            continue
        f = line.split("\t")
        if len(f) < 5 or f[0] == "rank":
            continue
        rows.append({"rank": num(f[0]), "id": f[1], "state": f[2], "estimate": num(f[3]), "title": f[4].strip(),
                     "reason": f[5].strip() if len(f) > 5 else ""})
    F.put("reserve.rule", rule, rel)
    F.put("reserve.count", len(rows), rel)
    F.put("reserve.rows", rows, rel)
    for state in ("merged", "started", "pulled", "reserve"):
        F.put(f"reserve.{state}", sum(1 for r in rows if r["state"] == state), rel)


def survivor_facts(F):
    rel = "survivors.tsv"
    tsv = read(os.path.join(F.fr, rel))
    if not tsv:
        F.missing("survivors.count", rel, "survivors.tsv isn't written")
        return
    count, rows = "", []
    # row is the line in survivors.tsv, so a page links the row and not the top.
    for no, line in enumerate(tsv.splitlines(), 1):
        if line.startswith("# "):
            count = line[2:].strip()
            continue
        f = line.split("\t")
        if len(f) < 6 or f[0] == "id":
            continue
        rows.append({"id": f[0], "file": f[1], "line": num(f[2]), "change": f[3], "class": f[4], "state": f[5],
                     "bead": f[6] if len(f) > 6 else "", "reason": f[7] if len(f) > 7 else "", "row": no})
    F.put("survivors.count_line", count, rel)
    F.put("survivors.count", len(rows), rel)
    F.put("survivors.rows", rows, rel)
    for state in ("test-killed", "killed", "test-survived", "test-open", "accepted", "left"):
        F.put(f"survivors.{state.replace('-', '_')}", sum(1 for r in rows if r["state"] == state), rel)
    # Still survive: not killed and not accepted, the count gain.md calls survivors after.
    F.put("survivors.survive", sum(1 for r in rows if r["state"] in ("left", "test-open", "test-survived")), rel,
          unit="mutants")


# --- the harness: summary.json, trace.tsv, value-audit.tsv ---

def harness_facts(F):
    rel = "../harness/results/summary.json"
    try:
        s = json.loads(read(os.path.join(F.root, "harness", "results", "summary.json")) or "null")
    except ValueError:
        s = None
    if not s:
        F.missing("harness.result", rel, "harness/results/summary.json isn't written")
        return
    layers = s.get("layers") or []
    F.put("harness.result", s.get("result"), rel)
    F.put("harness.layers", [{k: l.get(k) for k in ("layer", "result", "tests", "failures", "errors", "skipped", "seconds")}
                             for l in layers], rel)
    # summary.json counts test runs: a test runs once per input set. Tests,
    # the functions, are trace.tests (testFramer-1mq.14). Run demo-qs-1's
    # PRESENT said 31 tests where the harness holds 22.
    F.put("harness.runs", sum(int(l.get("tests") or 0) for l in layers), rel, unit="test runs")
    F.put("harness.skipped", sum(int(l.get("skipped") or 0) for l in layers), rel)
    F.put("harness.layer_count", len(layers), rel)
    for l in layers:
        F.put(f"harness.layer.{l.get('layer')}.runs", int(l.get("tests") or 0), rel, unit="test runs")
    # Each skip with its kind, so a skip count can give its themes.
    skips = []
    for l in layers:
        xml = read(os.path.join(F.root, l.get("junit") or f"harness/results/{l.get('layer')}.xml"))
        for m in re.finditer(r'<testcase[^>]*name="([^"]*)"[^>]*>\s*<skipped([^>]*)>', xml):
            kind = "expected failure" if 'type="pytest.xfail"' in m.group(2) else "skipped"
            msg = re.search(r'message="([^"]*)"', m.group(2))
            skips.append({"layer": l.get("layer"), "test": m.group(1), "kind": kind,
                          "message": msg.group(1) if msg else ""})
    themes = {}
    for k in skips:
        themes[k["kind"]] = themes.get(k["kind"], 0) + 1
    F.put("harness.skips", skips, rel)
    F.put("harness.skip_themes", themes, rel)


TRACE_COLS = ("file", "test", "driver", "proves", "oracle", "kind", "lines", "branches", "only", "reruns_passed",
              "reruns_run", "kills", "kills_run", "unique_kills", "only_branches", "verdict", "flag")


def trace_facts(F):
    rel = "../harness/trace.tsv"
    lines = read(os.path.join(F.root, "harness", "trace.tsv")).splitlines()
    if not lines:
        F.missing("trace.tests", rel, "harness/trace.tsv isn't written")
        return
    head = lines[0].split("\t")
    rows = []
    for l in lines[1:]:
        if not l.strip():
            continue
        r = dict(zip(head, l.split("\t")))
        rows.append({k: r.get(k, "") for k in TRACE_COLS})
    F.put("trace.tests", len(rows), rel, unit="tests")
    F.put("trace.rows", rows, rel)
    # Tests per layer, by the harness/<layer>/ directory each file sits in.
    per = {}
    for r in rows:
        parts = r["file"].split("/")
        if len(parts) > 2 and parts[0] == "harness":
            per[parts[1]] = per.get(parts[1], 0) + 1
    for layer, n in per.items():
        F.put(f"harness.layer.{layer}.tests", n, rel, unit="tests")
    # One key per test, so prose can cite one test's kills or reruns.
    names = [r["test"] for r in rows]
    for r in rows:
        stem = os.path.splitext(os.path.basename(r["file"]))[0]
        key = r["test"] if names.count(r["test"]) == 1 else f"{stem}:{r['test']}"
        meta = dict(subject=r["file"] + "::" + r["test"], label=f"`{r['test']}`")
        F.put(f"test.{key}", r["file"] + "::" + r["test"], rel, **meta)
        for col in ("lines", "branches", "only", "only_branches", "reruns_passed", "reruns_run", "kills", "kills_run",
                    "unique_kills"):
            v = num(r[col]) if r[col] != "" else None
            F.put(f"test.{key}.{col}", v, rel, **meta)
        for col in ("kind", "verdict", "driver", "oracle"):
            F.put(f"test.{key}.{col}", r[col], rel, **meta)
    if "verdict" in head:
        un = [r for r in rows if r["verdict"] in ("", "not measured")]
        F.put("trace.measured", len(rows) - len(un), rel)
        F.put("trace.redundant", sum(1 for r in rows if r["verdict"] == "redundant"), rel)
        F.put("trace.indistinct", sum(1 for r in rows if r["flag"] and r["verdict"] == "keep"), rel)
        # Every verdict as a count, and the weak tests by name, so the report
        # page says what TRACE says (cold-read panel 2: 11 redundant, 3 weak, unsaid).
        for v in ("keep", "weak", "expected failure"):
            F.put("trace." + v.replace(" ", "_"), sum(1 for r in rows if r["verdict"] == v), rel, unit="tests")
        F.put("trace.unjudged", len(un), rel, unit="tests")
        F.put("trace.weak.rows", [{"file": r["file"], "test": r["test"], "kills_run": num(r["kills_run"])}
                                  for r in rows if r["verdict"] == "weak"], rel)
    else:
        F.missing("trace.redundant", rel, "trace.tsv has no redundancy verdicts")
    # Each test counts once, by its first driver, as TRACE.md's tally does.
    kinds = {}
    for r in rows:
        k = (re.split(r",\s*", r["driver"])[0].split(" ")[0] if r["driver"] else "none")
        k = "doc" if re.match(r"^(doc|inv|dict|char)-\d+$", k) else k
        kinds[k] = kinds.get(k, 0) + 1
    F.put("trace.drivers", kinds, rel)


def audit_facts(F):
    rel = "value-audit.tsv"
    tsv = read(os.path.join(F.fr, rel))
    if not tsv:
        F.missing("audit.pins_wording", rel, "value-audit.tsv isn't written")
        return
    rows = []
    for line in tsv.splitlines():
        f = line.split("\t")
        if line.startswith("#") or len(f) < 5 or f[0] == "file":
            continue
        rows.append({"file": f[0], "line": num(f[1]), "test": f[2], "verdict": f[3], "why": f[4]})
    F.put("audit.pins_wording", sum(1 for r in rows if r["verdict"] == "pins-wording"), rel)
    F.put("audit.rows", [r for r in rows if r["verdict"] == "pins-wording"], rel)


def slow_facts(F):
    rel = "recon/slow.md"
    text = read(os.path.join(F.fr, rel))
    tests = [l.strip() for l in read(os.path.join(F.fr, "slow.txt")).splitlines() if l.strip()]
    rows = []
    for t in tests:
        res = re.search(r"^RESULT: " + re.escape(t) + r" \| (\w+)", text, re.M)
        wrap = re.search(r"^WRAP: " + re.escape(t) + r" \| (\w+)", text, re.M)
        rows.append({"test": t, "result": res.group(1) if res else None, "wrap": wrap.group(1) if wrap else None})
    F.put("slow.tests", rows, rel if text else "slow.txt")


# --- BUILD: the plan, merges, briefs, explain summaries, shared setups, logs ---

def clean(s):
    return re.sub(r"\s+", " ", s or "").strip()


def first_sentence(text, cap=200):
    t = clean(text)
    m = re.match(r"(.+?[.!?])(\s|$)", t)
    return (m.group(1) if m else t)[:cap]


def plan_facts(F):
    """plan.json's beads and the waits between them, as framer-plan wrote them at go."""
    rel = "plan.json"
    try:
        plan = json.loads(read(os.path.join(F.fr, rel)) or "null")
    except ValueError:
        plan = None
    if not isinstance(plan, dict) or not plan.get("nodes"):
        F.missing("plan.nodes", rel, "plan.json isn't written yet")
        return
    keys = {n.get("key"): n.get("id") for n in plan["nodes"] if n.get("key")}
    nodes = []
    for n in plan["nodes"]:
        if n.get("type") == "epic" or not n.get("id"):
            continue
        labels = n.get("labels") or []
        desc = n.get("description") or ""
        field = dict(re.findall(r"^(Driver|Oracle|Kind|Files):[ \t]*(.*)$", desc, re.M))
        # framer-plan marks a skipped bead deferred, its description opening "Skipped."
        skipped = n.get("status") == "deferred"
        para = re.sub(r"^Skipped\.\s*", "", desc.split("\n\n", 1)[0].strip())
        nodes.append({"id": n["id"], "title": clean(n.get("title")) or n["id"],
                      "kind": "capability" if "capability" in labels else ("reserve" if "reserve" in labels else "test"),
                      "layer": next((l.split(":", 1)[1] for l in labels if l.startswith("layer:")), ""),
                      "skipped": skipped, "summary": first_sentence(para), "why": clean(para) if skipped else "",
                      "driver": field.get("Driver", "").strip(), "oracle": field.get("Oracle", "").strip(),
                      "files": [f.strip() for f in field.get("Files", "").split(",") if f.strip()]})
    edges = []
    for e in plan.get("edges") or []:
        if e.get("type") != "blocks":
            continue
        waits = e.get("from_id") or keys.get(e.get("from_key"))
        on = e.get("to_id") or keys.get(e.get("to_key"))
        if waits and on and waits != on:
            edges.append({"from": on, "to": waits})
    F.put("plan.nodes", nodes, rel)
    F.put("plan.edges", edges, rel)
    planned = [n for n in nodes if n["kind"] != "reserve" and not n["skipped"]]
    F.put("plan.planned", len(planned), rel)
    F.put("plan.capabilities", sum(1 for n in planned if n["kind"] == "capability"), rel)
    F.put("plan.tests", sum(1 for n in planned if n["kind"] == "test"), rel)
    F.put("plan.skipped", sum(1 for n in nodes if n["skipped"]), rel)
    F.put("plan.reserve", sum(1 for n in nodes if n["kind"] == "reserve" and not n["skipped"]), rel)


def git_merge_log(root):
    """(True, {id: {sha, at, tip_at}}) for each 'Merge <id>: ' commit on main, or (False, why)."""
    try:
        r = subprocess.run(["git", "log", "main", "--merges", "--format=%h\t%ct\t%P\t%s"], cwd=root,
                           capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        return False, f"git log failed: {e}"
    if r.returncode != 0:
        return False, "git has no main branch here"
    out, tips = {}, {}
    for line in r.stdout.splitlines():
        f = line.split("\t", 3)
        if len(f) < 4:
            continue
        m = re.match(r"^Merge ([^ :]+): ", f[3])
        if not m or m.group(1) in out:
            continue
        parents = f[2].split()
        out[m.group(1)] = {"sha": f[0], "at": int(f[1]), "tip": parents[1] if len(parents) > 1 else ""}
        if len(parents) > 1:
            tips[parents[1]] = m.group(1)
    if tips:
        r = subprocess.run(["git", "show", "-s", "--format=%H\t%ct"] + list(tips), cwd=root, capture_output=True,
                           text=True, stdin=subprocess.DEVNULL, timeout=60)
        for line in r.stdout.splitlines():
            h, _, t = line.partition("\t")
            if h in tips and t.isdigit():
                out[tips[h]]["tip_at"] = int(t)
    return True, out


def tests_added(root, sha):
    """Test functions a merge added under harness/, from its diff against main's side."""
    try:
        r = subprocess.run(["git", "diff", sha + "^1", sha, "--", "harness"], cwd=root, capture_output=True,
                           text=True, stdin=subprocess.DEVNULL, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    return len(re.findall(r"^\+\s*(?:async\s+)?def test_|^\+\s*(?:it|test)\(|^\+\s*@test ", r.stdout, re.M))


def gate_entries(fr):
    """Each auto or live merge in gate-log.md: minute, sha, title, read depth, kind, lines read."""
    text = read(os.path.join(fr, "gate-log.md"))
    out = {}
    for m in re.finditer(r"^## T\+(\d+) (auto|live) (\S+)\n(.*?)(?=^## |\Z)", text, re.M | re.S):
        body = m.group(4)
        sha = re.search(r"^Merge: `([^`]+)`(?:, (.*))?$", body, re.M)
        depth = re.search(r"^read_depth: (\S+)", body, re.M)
        lines = re.search(r"\blines: (\d+)", body)
        out.setdefault(m.group(3), {
            "minute": int(m.group(1)), "event": m.group(2), "sha": sha.group(1) if sha else None,
            "title": clean(sha.group(2)) if sha and sha.group(2) else "",
            "depth": depth.group(1) if depth else m.group(2),
            "kind": "capability" if re.search(r"^Kind: capability$", body, re.M) else "",
            "lines": int(lines.group(1)) if lines else None,
            "at": f"gate-log.md:{text.count(chr(10), 0, m.start()) + 1}"})
    return out


def merge_facts(F):
    """Each bead's merge on main. git is the source when it has a main branch. A copy of a
    run with no git history falls back to gate-log.md, which logs every merge with its sha.
    Run 12's BUILD said 0 merged with 10 merges on main, since a typed glance row never moved."""
    # A checkpoint restore appends a shifted BUILD_START, but git keeps the
    # commit times it had. Each merge counts from the last start before it,
    # and a time before every start is not measured, never 0. Run 12's
    # roll-forward stamped all 10 merges T+0.
    starts = sorted(int(x) for x in re.findall(r"^BUILD_START=(\d+)", read(os.path.join(F.fr, "run.env")), re.M))
    start = starts[-1] if starts else None
    gate = gate_entries(F.fr)
    ok, git = git_merge_log(F.root)

    def t(epoch):
        before = [s0 for s0 in starts if s0 <= epoch]
        return (epoch - before[-1]) // 60 if before else None

    def bead(bid, k):
        return F.out.get(f"bead.{bid}.{k}", {}).get("value")
    rows = []
    if ok:
        source = "git log main --merges"
        for bid, m in git.items():
            g = gate.get(bid, {})
            mm = bead(bid, "merged_minute")
            minute = int(mm) if isinstance(mm, (int, float)) else (g.get("minute") if g.get("minute") is not None
                                                                     else t(m["at"]))
            done = t(m.get("tip_at", m["at"]))
            if done is not None and minute is not None:
                done = min(done, minute)
            rows.append({"id": bid, "sha": m["sha"], "minute": minute, "done_minute": done, "source": source,
                         "tests_added": tests_added(F.root, m["sha"]), "depth": bead(bid, "read_depth") or g.get("depth"),
                         "read_seconds": bead(bid, "read_seconds"), "read_lines": bead(bid, "read_lines") or g.get("lines"),
                         "kind": bead(bid, "kind") or g.get("kind") or "", "title": bead(bid, "title") or g.get("title") or ""})
    elif gate:
        source = "gate-log.md"
        for bid, g in gate.items():
            rows.append({"id": bid, "sha": g["sha"], "minute": g["minute"], "done_minute": None, "source": source,
                         "tests_added": None, "depth": g["depth"], "read_seconds": None, "read_lines": g["lines"],
                         "kind": g["kind"], "title": g["title"]})
    else:
        F.missing("merges.rows", "git log main --merges", f"{git}, and gate-log.md logs no merge")
        return
    rows.sort(key=lambda r: (r["minute"] if r["minute"] is not None else 10 ** 6, r["id"]))
    F.put("merges.rows", rows, source)
    F.put("merges.count", len(rows), source)
    F.put("merges.capability", sum(1 for r in rows if r["kind"] == "capability"), source)
    F.put("merges.test", sum(1 for r in rows if r["kind"] != "capability"), source)
    mins = [r["minute"] for r in rows if r["minute"] is not None]
    if mins:
        F.put("merges.first_minute", min(mins), source, unit="min")
        F.put("merges.last_minute", max(mins), source, unit="min")
    for r in rows:
        label = f"{r['title'] or r['id']} ({r['id']})"
        at = gate.get(r["id"], {}).get("at") if source == "gate-log.md" else None
        F.put(f"merge.{r['id']}.sha", r["sha"], source, at, label=label)
        for k, why in (("minute", "BUILD_START isn't in run.env"), ("done_minute", "no branch tip time in git"),
                       ("tests_added", "no merge commit in git to diff")):
            if r[k] is None:
                F.missing(f"merge.{r['id']}.{k}", source, why, label=label)
            else:
                F.put(f"merge.{r['id']}.{k}", r[k], source, at, label=label, unit="min" if "minute" in k else "tests")


BRIEF_FIELDS = ("Proves", "Oracle", "Break", "Fails", "Message")


def brief_facts(F):
    d = os.path.join(F.fr, "briefs")
    if not os.path.isdir(d):
        return
    for name in sorted(os.listdir(d)):
        if not name.endswith(".md"):
            continue
        bid, rel = name[:-3], f"briefs/{name}"
        text = read(os.path.join(d, name))
        F.put(f"brief.{bid}", rel, rel)
        for field in BRIEF_FIELDS:
            m = re.search(rf"^{field}:[ \t]*(.*)$", text, re.M)
            if m and m.group(1).strip():
                F.put(f"brief.{bid}.{field.lower()}", m.group(1).strip(), rel, F.line_of(rel, text, m.group(0)))
        g = re.search(r"^Guesses:[ \t]*\n((?:- .*\n?)+)", text, re.M)
        if g:
            F.put(f"brief.{bid}.guesses", [x[2:].strip() for x in g.group(1).splitlines() if x.startswith("- ")], rel,
                  F.line_of(rel, text, "Guesses:"))


def explain_facts(F):
    d = os.path.join(F.fr, "explain")
    if not os.path.isdir(d):
        return
    for name in sorted(os.listdir(d)):
        if not name.endswith(".md"):
            continue
        bid, rel = name[:-3], f"explain/{name}"
        whole = clean(read(os.path.join(d, name)))
        if whole:
            F.put(f"explain.{bid}.summary", whole, rel)
            F.put(f"explain.{bid}.first", first_sentence(whole), rel, f"{rel}:1")


def log_facts(F):
    """The newest red and gate log of each bead, for the doc's links."""
    d = os.path.join(F.fr, "logs")
    if not os.path.isdir(d):
        return
    newest = {}
    for name in os.listdir(d):
        m = re.match(r"^(.+)-(red|gate)(?:\.\d+)?\.log$", name)
        if m:
            key = (m.group(1), m.group(2))
            t = os.path.getmtime(os.path.join(d, name))
            if key not in newest or t > newest[key][0]:
                newest[key] = (t, name)
    for (bid, kind), (_, name) in sorted(newest.items()):
        F.put(f"log.{bid}.{kind}", f"logs/{name}", f"logs/{name}")


def support_facts(F):
    """Each shared setup under harness/support/: what it provides, its first doc line, its bead."""
    rel = "../harness/support/"
    base = os.path.join(F.root, "harness", "support")
    if not os.path.isdir(base):
        F.missing("support.rows", rel, "harness/support/ isn't there yet")
        return
    owners = {}
    for n in F.out.get("plan.nodes", {}).get("value") or []:
        for f in n["files"]:
            m = re.match(r"^harness/support/([^/]+)", f)
            if m:
                owners.setdefault(m.group(1), n["id"])
    rows = []
    for name in sorted(os.listdir(base)):
        d = os.path.join(base, name)
        if not os.path.isdir(d) or name.startswith((".", "_")):
            continue
        files = sorted(f for f in os.listdir(d) if os.path.isfile(os.path.join(d, f)) and not f.startswith("."))
        provides, doc, at = [], "", ""
        for f in sorted(files, key=lambda f: (not f.endswith(".py"), f != "__init__.py", f)):
            text = read(os.path.join(d, f))
            path = f"harness/support/{name}/{f}"
            if f.endswith(".py"):
                m = re.match(r'\s*(?:#.*\n\s*)*[rRbBuU]?("""|\'\'\')\s*(.*)', text)
                defs = re.finditer(r"^(?:async\s+)?(?:def|class) ([A-Za-z]\w*)", text, re.M)
            elif f.endswith((".sh", ".bash")) or text.startswith("#!"):
                m = re.search(r"^#(?!!)[ \t]*(\S.*)$", text, re.M)
                defs = re.finditer(r"^(?:function\s+)?([A-Za-z]\w*)\s*\(\)\s*\{", text, re.M)
            else:
                continue
            if m and not doc:
                doc = re.sub(r'("""|\'\'\').*$', "", m.group(m.lastindex)).strip()
            for d_ in defs:
                if d_.group(1) not in provides:
                    provides.append(d_.group(1))
                    at = at or f"{path}#L{text.count(chr(10), 0, d_.start()) + 1}"
        rows.append({"name": name, "dir": f"harness/support/{name}", "files": files, "provides": provides,
                     "doc": doc, "at": at or (f"harness/support/{name}/{files[0]}" if files else ""),
                     "bead": owners.get(name, "")})
    F.put("support.rows", rows, rel)
    F.put("support.count", len(rows), rel)


def reserve_log_facts(F):
    rel = "reserve.log"
    text = read(os.path.join(F.fr, rel))
    if not text.strip():
        F.missing("reserve.log", rel, "reserve.log isn't written, so nothing was pulled yet")
        return
    F.put("reserve.log", [l.strip() for l in text.splitlines() if l.strip()], rel)


TOOLS = ("pytest", "bats", "jest", "vitest", "playwright", "mocha", "go test", "sbt", "mvn", "gradle", "cargo test",
         "rspec", "unittest", "scalatest", "junit")


def layer_facts(F):
    """Each harness layer's run script and the tool it names: its '# Tool:' line, else a known tool it calls."""
    base = os.path.join(F.root, "harness")
    if not os.path.isdir(base):
        return
    rows = []
    for name in sorted(os.listdir(base)):
        run = os.path.join(base, name, "run")
        if name in ("support", "results") or name.startswith(".") or not os.path.isfile(run):
            continue
        text = read(run)
        m = re.search(r"^#\s*Tool:\s*([^,\n(]+)", text, re.M)
        tool = m.group(1).strip() if m else next((t for t in TOOLS if re.search(r"\b" + re.escape(t) + r"\b", text)), None)
        rows.append({"layer": name, "tool": tool, "run": f"harness/{name}/run"})
        if tool:
            F.put(f"harness.layer.{name}.tool", tool, f"../harness/{name}/run")
        else:
            F.missing(f"harness.layer.{name}.tool", f"../harness/{name}/run", "its run script names no tool")
    F.put("harness.layer_dirs", rows, "../harness/")


def stake_facts(F):
    rel = "stakes.md"
    text = read(os.path.join(F.fr, rel))
    if not text:
        F.missing("stakes.count", rel, "stakes.md isn't written")
        return
    F.put("stakes.count", len([l for l in text.split("\n") if l.strip() and not l.lstrip().startswith("#")]), rel)


# --- RECON (testFramer-y7n.5): the recon lanes, report.md, expectations.md and picks.md ---

LANES = ("shape", "map", "surface", "tools", "standup", "tests", "coverage", "mutation", "slow", "stakes", "docs",
         "history")


def lane(F, name):
    """(rel, head, body) of recon/<name>.md. The head is the KEY: lines above the first ---."""
    rel = f"recon/{name}.md"
    text = read(os.path.join(F.fr, rel))
    head, _, body = text.partition("\n---")
    return rel, text, head, body


def field(text, key):
    m = re.search(rf"^{key}:[ \t]*(.*)$", text, re.M)
    return m.group(1).strip() if m else None


def fields(text, key):
    return [m.group(1).strip() for m in re.finditer(rf"^{key}:[ \t]*(.*)$", text, re.M)]


def lane_facts(F):
    """Each lane's STATUS, UPDATED and LINE. A lane file not written is null with a why."""
    for name in LANES:
        rel, text, head, _ = lane(F, name)
        if not text:
            F.missing(f"recon.{name}.status", rel, f"{rel} isn't written")
            continue
        status = field(head, "STATUS") or "not given"
        F.put(f"recon.{name}.status", status.split()[0], rel, f"{rel}:1", detail=status)
        if field(head, "UPDATED"):
            F.put(f"recon.{name}.updated", field(head, "UPDATED"), rel, F.line_of(rel, text, "UPDATED:"))
        line = field(head, "LINE")
        if line is None:
            F.missing(f"recon.{name}.line", rel, f"{rel} has no LINE")
            continue
        m = re.match(r"^([A-Z][A-Z ]+):\s*(.*)$", line)
        F.put(f"recon.{name}.line", m.group(2) if m else line, rel, F.line_of(rel, text, "LINE:"),
              label=m.group(1).title() if m else name)


def shape_facts(F):
    rel, text, head, body = lane(F, "shape")
    line = F.out.get("recon.shape.line", {}).get("value")
    if line:
        F.put("recon.shape.kind", line.split(":", 1)[0].strip(), rel, F.line_of(rel, text, "LINE:"))
    top = field(body, "Top of the pyramid")
    if top:
        F.put("recon.shape.top", top, rel, F.line_of(rel, text, "Top of the pyramid:"))
    rows = []
    for l in read(os.path.join(F.fr, "recon", "hotspots.tsv")).splitlines():
        f = l.split("\t")
        if l.startswith("#") or len(f) < 5 or not f[0].strip().isdigit():
            continue
        rows.append({"rank": int(f[0]), "path": f[1], "fixes": num(f[2]), "churn": num(f[4])})
    if rows:
        F.put("recon.hotspots", rows, "recon/hotspots.tsv")
        seen = set()
        for r in rows:
            stem = os.path.splitext(os.path.basename(r["path"]))[0]
            key = stem if stem not in seen else r["path"].replace("/", ":")
            seen.add(stem)
            meta = dict(subject=r["path"], label=f"`{os.path.basename(r['path'])}`", alias=aliases(F, r["path"]))
            F.put(f"recon.hotspot.{key}.fixes", r["fixes"], "recon/hotspots.tsv", f"recon/hotspots.tsv:{r['rank'] + 1}",
                  unit="fixes", **meta)
    else:
        F.missing("recon.hotspots", "recon/hotspots.tsv", "recon/hotspots.tsv isn't written")


def standup_facts(F):
    rel, text, head, _ = lane(F, "standup")
    line = F.out.get("recon.standup.line", {}).get("value")
    if not line:
        return
    at = F.line_of(rel, text, "LINE:")
    F.put("recon.standup.up", line.lower().startswith("yes"), rel, at)
    m = re.search(r"\bvia `?(.+?)`?(?: \((?:about )?(\d+)\s*s\))", line)
    if m:
        F.put("recon.standup.command", m.group(1).strip(), rel, at)
        F.put("recon.standup.seconds", int(m.group(2)), rel, at, unit="s")
    for key in ("ENV", "READY", "URL", "STOP"):
        v = field(head, key)
        if v:
            F.put(f"recon.standup.{key.lower()}", v, rel, F.line_of(rel, text, key + ":"))


def tests_facts(F):
    rel, text, head, body = lane(F, "tests")
    if not text:
        return
    ran = re.search(r"^Ran:\s*(\d+)\s*\(([^)]*)\)", text, re.M)
    if ran:
        at = F.line_of(rel, text, ran.group(0))
        F.put("recon.tests.ran", int(ran.group(1)), rel, at, unit="tests")
        for word in ("passed", "failed", "errors", "skipped"):
            m = re.search(r"(\d+) " + word, ran.group(2))
            if m:
                F.put(f"recon.tests.{word}", int(m.group(1)), rel, at, unit="tests")
            else:
                F.missing(f"recon.tests.{word}", rel, f"the Ran line gives no {word} count")
    else:
        F.missing("recon.tests.ran", rel, "recon/tests.md has no Ran line")
    failed = []
    for l in fields(head, "FAILED"):
        f = [x.strip() for x in l.split("|")]
        if len(f) >= 3:
            failed.append({"test": f[0], "class": f[1].lower(), "cause": f[2], "options": f[3] if len(f) > 3 else "",
                           "at": F.line_of(rel, text, "FAILED: " + f[0])})
    F.put("recon.tests.failed_rows", failed, rel)
    slow = []
    for l in fields(head, "SLOW"):
        f = [x.strip() for x in l.split("|")]
        if f and f[0]:
            secs = num((f[1] if len(f) > 1 else "").rstrip("s"))
            slow.append({"test": f[0], "seconds": secs, "note": f[2] if len(f) > 2 else "",
                         "failed": bool(re.search(r"\bfailed\b", f[2] if len(f) > 2 else ""))})
    F.put("recon.tests.slow_rows", slow, rel)
    layers = field(body, "Layers")
    if layers:
        F.put("recon.tests.layers", layers, rel, F.line_of(rel, text, "Layers:"))
    # doctests.sh's line: the suite is the package's doctests, and who runs them (testFramer-qkr).
    doc = field(body, "DOCTESTS")
    if doc and not doc.startswith("none"):
        F.put("recon.tests.doctests", doc, rel, F.line_of(rel, text, "DOCTESTS:"))


def coverage_facts(F):
    rel, text, head, body = lane(F, "coverage")
    m = re.search(r"^MATURITY:\s*(\w+)(.*)$", head, re.M)
    if not m:
        F.missing("recon.maturity.class", rel, "recon/coverage.md has no MATURITY line" if text else f"{rel} isn't written")
        return
    at = F.line_of(rel, text, m.group(0))
    F.put("recon.maturity.class", m.group(1), rel, at)
    rest = m.group(2)
    for key, pat, unit in (("tests", r"(\d+) tests ran", "tests"),
                           ("line_pct", r"([\d.]+)% line", "%"),
                           ("risk_pct", r"risk modules ([\d.]+)%", "%")):
        g = re.search(pat, rest)
        if g:
            F.put(f"recon.maturity.{key}", num(g.group(1)), rel, at, unit=unit)
    g = re.search(r"([\d.]+)% line \((\d+)/(\d+)\)", rest)
    if g:
        F.put("recon.maturity.line_covered", int(g.group(2)), rel, at, unit="lines")
        F.put("recon.maturity.line_total", int(g.group(3)), rel, at, unit="lines")
    g = re.search(r"risk modules [\d.]+% \((\d+)/(\d+)\)", rest)
    if g:
        F.put("recon.maturity.risk_covered", int(g.group(1)), rel, at, unit="lines")
        F.put("recon.maturity.risk_total", int(g.group(2)), rel, at, unit="lines")
    g = re.search(r"mature at (\d+)/(\d+)", rest)
    if g:
        F.put("recon.maturity.mature_line", int(g.group(1)), rel, at, unit="%")
        F.put("recon.maturity.mature_risk", int(g.group(2)), rel, at, unit="%")
    note = field(head, "NOTE")
    if note:
        F.put("recon.maturity.note", note, rel, F.line_of(rel, text, "NOTE:"))
    F.put("recon.coverage.holes", fields(body, "Holes"), rel)


def risk_module_facts(F):
    """The stakes lane's RISK files, with recon's before coverage from gain/before.tsv."""
    rel, text, head, body = lane(F, "stakes")
    risk = [p.strip() for p in (field(head, "RISK") or "").split(",") if p.strip()]
    if not risk:
        F.missing("recon.risk_modules", rel, "recon/stakes.md has no RISK line" if text else f"{rel} isn't written")
        return
    F.put("recon.risk_modules", risk, rel, F.line_of(rel, text, "RISK:"))
    before = {}
    for l in read(os.path.join(F.fr, "gain", "before.tsv")).splitlines():
        f = l.split("\t")
        if len(f) >= 3 and num(f[1]) is not None:
            before[f[0]] = (num(f[1]), num(f[2]))
    for p in risk:
        files = [k for k in before if k == p or (p.endswith("/") and k.startswith(p))]
        stem = os.path.splitext(os.path.basename(p.rstrip("/")))[0]
        meta = dict(subject=p, label=f"`{os.path.basename(p.rstrip('/'))}`", alias=aliases(F, p))
        if not files:
            F.missing(f"recon.risk_module.{stem}.covered", "gain/before.tsv", f"gain/before.tsv has no row for {p}", **meta)
            continue
        F.put(f"recon.risk_module.{stem}.covered", sum(before[k][0] for k in files), "gain/before.tsv", unit="lines", **meta)
        F.put(f"recon.risk_module.{stem}.total", sum(before[k][1] for k in files), "gain/before.tsv", unit="lines", **meta)


def area_facts(F):
    """The stakes lane's ranked areas: rank, name, what breaks, and the files its paragraph names."""
    rel, text, head, body = lane(F, "stakes")
    if not text:
        return
    F.put("recon.stakes.claude", "[claude]" in (field(head, "LINE") or ""), rel)
    block = re.search(r"^Ranked areas.*?\n((?:\d+\..*\n?)+)", body, re.M)
    rows = []
    for m in re.finditer(r"^(\d+)\.\s*(.*)$", block.group(1) if block else "", re.M):
        t = m.group(2).strip()
        name = re.split(r"[,.]\s", t, maxsplit=1)[0].strip()
        breaks = re.search(r"\bBreaks:\s*([^.]*\.?)", t)
        files = list(dict.fromkeys(re.findall(r"[\w/-]+\.(?:py|js|ts|go|rb|rs|java|scala|kt|sh|php|cs)\b", t)))
        notices = re.search(r"\bWho notices:\s*([^.]*\.?)", t)
        rows.append({"rank": int(m.group(1)), "name": name, "breaks": breaks.group(1).strip().rstrip(".") if breaks else "",
                     "notices": notices.group(1).strip().rstrip(".") if notices else "",
                     "text": t, "files": files, "at": F.line_of(rel, text, m.group(0))})
    if rows:
        F.put("recon.areas", rows, rel, F.line_of(rel, text, "Ranked areas"))
    else:
        F.missing("recon.areas", rel, "recon/stakes.md ranks no area")
    fr = os.path.join(F.fr, "stakes.md")
    F.put("stakes.lines", [l.strip() for l in read(fr).split("\n") if l.strip() and not l.lstrip().startswith("#")],
          "stakes.md")


def mutation_recon_facts(F):
    rel, text, head, body = lane(F, "mutation")
    if not text:
        F.missing("recon.mutation.status", rel, f"{rel} isn't written")
        return
    line = field(head, "LINE") or ""
    at = F.line_of(rel, text, "LINE:")
    m = re.search(r"(\d+)/(\d+) killed(?: \(([\d.]+)%\))?", line)
    if m:
        F.put("recon.mutation.killed", int(m.group(1)), rel, at, unit="mutants")
        F.put("recon.mutation.total", int(m.group(2)), rel, at, unit="mutants")
        if m.group(3):
            F.put("recon.mutation.pct", float(m.group(3)), rel, at, unit="%")
    m = re.search(r"meaningful (\d+)/(\d+)", line)
    if m:
        F.put("recon.mutation.meaningful_killed", int(m.group(1)), rel, at, unit="mutants")
        F.put("recon.mutation.meaningful_total", int(m.group(2)), rel, at, unit="mutants")
    m = re.search(r"(\d+) survive", line)
    if m:
        F.put("recon.mutation.survive", int(m.group(1)), rel, at, unit="mutants")
    m = re.search(r"in (\d+) files", line)
    if m:
        F.put("recon.mutation.files", int(m.group(1)), rel, at, unit="files")
    tool = field(body, "Tool")
    if tool:
        F.put("recon.mutation.tool", tool.split(" in ")[0].strip(), rel, F.line_of(rel, text, "Tool:"))
    cls = field(body, "Classes of survivors file")
    if cls:
        th = {k.strip(): int(v) for v, k in re.findall(r"(\d+) ([a-z][\w -]*?)(?=,|\.?$)", cls.strip())}
        F.put("recon.mutation.classes", th, rel, F.line_of(rel, text, "Classes of survivors file:"))
    nt = field(body, "No-tests")
    if nt and re.match(r"\d+", nt):
        F.put("recon.mutation.no_tests", int(re.match(r"\d+", nt).group(0)), rel, F.line_of(rel, text, "No-tests:"),
              unit="mutants")


def slow_recon_facts(F):
    rel, text, head, _ = lane(F, "slow")
    if not text:
        return
    rows = []
    for l in fields(head, "RESULT"):
        f = [x.strip() for x in l.split("|")]
        if len(f) >= 2:
            rows.append({"test": f[0], "word": f[1].lower(), "seconds": num((f[2] if len(f) > 2 else "").rstrip("s")),
                         "fix": f[3] if len(f) > 3 and f[3] != "none" else ""})
    F.put("recon.slow.results", rows, rel)


def report_facts(F):
    rel = "report.md"
    text = read(os.path.join(F.fr, rel))
    if not text:
        F.missing("report.status", rel, "report.md isn't written")
        return
    F.put("report.status", (field(text, "STATUS") or "").split(" ")[0] or None, rel, f"{rel}:1")
    for key, name in (("HOLES", "holes"), ("CUT LINE", "cut"), ("STAKES", "stakes")):
        v = field(text, key)
        if v:
            F.put(f"report.{name}", v, rel, F.line_of(rel, text, key + ":"))


ENTRY_FIELDS = ("Claim", "Source", "Message", "Layer", "Area", "Stake", "Confidence", "Conflict", "Open", "Ran",
                "Supersedes", "Issue", "Regression", "Known-bug")


def entry_facts(F):
    """Each expectations.md entry: id, kind, claim, source, area, confidence and conflict."""
    rel = "expectations.md"
    text = read(os.path.join(F.fr, rel))
    if not text:
        F.missing("entries.count", rel, "expectations.md isn't written")
        return
    rows = []
    for m in re.finditer(r"^### ((doc|inv|dict|char)-\d+)\b.*\n((?:(?!#{1,3} ).*\n?)*)", text, re.M):
        eid, kind, body = m.group(1), m.group(2), m.group(3)
        e = {"id": eid, "kind": kind, "line": text.count("\n", 0, m.start()) + 1}
        for f in ENTRY_FIELDS:
            v = field(body, f)
            if v:
                e[f.lower()] = v
        conf = (e.get("confidence") or "").split(",", 1)
        e["confidence_word"] = conf[0].strip().lower() if conf[0].strip().lower() in ("high", "medium", "low", "none") else None
        e["confidence_why"] = conf[1].strip() if len(conf) > 1 else ""
        rows.append(e)
    # A later entry with Supersedes: drops the one it corrects. So does one whose
    # claim says "supersedes doc-7": run demo-qs-2's doc-8 withdrew doc-7's
    # conflict that way, and RECON still counted doc-7 as a conflict.
    gone = {re.split(r"[\s,]", r["supersedes"])[0] for r in rows if r.get("supersedes")}
    gone |= {m.group(1) for r in rows
             for m in re.finditer(r"(?i)\bsupersedes\s+((?:doc|inv|dict|char)-\d+)\b", r.get("claim") or "")
             if m.group(1) != r["id"]}
    rows = [r for r in rows if r["id"] not in gone]
    F.put("entries.rows", rows, rel)
    F.put("entries.count", len(rows), rel, unit="entries")
    F.put("entries.conflicts", sum(1 for r in rows if r.get("conflict")), rel, unit="conflicts")
    kinds = {}
    for r in rows:
        kinds[r["kind"]] = kinds.get(r["kind"], 0) + 1
    F.put("entries.kinds", kinds, rel)
    for r in rows:
        at = f"{rel}:{r['line']}"
        F.put(f"entry.{r['id']}", r["id"], rel, at)
        for k in ("kind", "confidence_word"):
            if r.get(k):
                F.put(f"entry.{r['id']}.{k.replace('_word', '')}", r[k], rel, at)
        F.put(f"entry.{r['id']}.conflict", bool(r.get("conflict")), rel, at)
        area = (r.get("area") or "").split(",")[0].strip()
        if area:
            F.put(f"entry.{r['id']}.area", area, rel, at, subject=area, label=f"`{os.path.basename(area)}`",
                  alias=aliases(F, area))


def is_history_entry(e):
    """An entry the history lane wrote: a fix commit's, or an open bug report's (testFramer-6w8.11)."""
    return bool(e.get("regression") or e.get("known-bug") or (e.get("source") or "").startswith("commit "))


def history_facts(F):
    """The history lane's counts: fix commits from recon/history.tsv, the host's fetch from
    history/github.json, and the entries it wrote (testFramer-6w8.12)."""
    rel = "recon/history.tsv"
    text = read(os.path.join(F.fr, rel))
    if not text.strip():
        F.missing("history.fixes", rel, "recon/history.tsv isn't written")
    else:
        rows = [r for r in (ln.split("\t") for ln in text.splitlines() if ln and not ln.startswith("#")) if len(r) >= 11]
        F.put("history.fixes", len(rows), rel, unit="fix commits")
        F.put("history.untested", sum(1 for r in rows if r[4] == "1"), rel, unit="fix commits")
        F.put("history.linked", sum(1 for r in rows if r[6] != "-"), rel, unit="fix commits")
    gh = "history/github.json"
    try:
        data = json.loads(read(os.path.join(F.fr, gh)) or "null")
    except ValueError:
        data = None
    counts = data.get("counts") if isinstance(data, dict) else None
    if isinstance(counts, dict):
        F.put("history.items", counts.get("items"), gh, unit="issues and pull requests")
        F.put("history.open_bugs", counts.get("open_bugs"), gh, unit="open bug reports")
    else:
        F.missing("history.items", gh, "history/github.json isn't written, so the host fetched no issues")
    hist = [e for e in F.out.get("entries.rows", {}).get("value") or [] if is_history_entry(e)]
    rel = "expectations.md"
    F.put("history.entries", [e["id"] for e in hist], rel)
    F.put("history.regressions", sum(1 for e in hist if e.get("regression")), rel, unit="entries")
    F.put("history.regressions_untested",
          sum(1 for e in hist if (e.get("regression") or "").lower().startswith("no test")), rel, unit="entries")
    F.put("history.known_bugs", sum(1 for e in hist if e.get("known-bug")), rel, unit="entries")


PICK_FIELDS = ("Kind", "Q", "Terms", "Doc", "Code", "Intent", "Options", "Evidence", "Rec", "Why", "Unanswered", "Pick",
               "Test", "Asked-by", "Need", "Level", "Since")


def code_matches(F, code):
    """True when each `quoted` span on a Code line still sits at its path:line, False when it's gone,
    None with a why when the file isn't here. A rendered brief that quotes code goes stale with it."""
    ref = re.search(r"\(?((?:sut/)?[\w./-]+\.\w+):(\d+)(?:-(\d+))?\)?", code or "")
    quote = re.search(r"`([^`]+)`", code or "")
    if not ref or not quote:
        return None, "the Code line quotes no code with a path:line"
    path = ref.group(1)
    full = os.path.join(F.root, path)
    if not os.path.isfile(full):
        return None, f"{path} isn't in this copy"
    lines = read(full).split("\n")
    a, b = int(ref.group(2)), int(ref.group(3) or ref.group(2))
    span = " ".join(l.strip() for l in lines[a - 1:b + 1])
    return quote.group(1).strip().rstrip(":") in span, f"{path}:{a}"


def pick_word(answer):
    """The option an answer picks: its first word, without the period of "nan. Sharpe 1994 ...".

    Run demo-qs-1's answers each ran on after the option, so "nan." matched
    no If line and no rec (testFramer-own.249)."""
    m = re.match(r"[^\s.,;:!?]+", answer or "")
    return m.group(0) if m else ""


def pick_facts(F):
    """picks.md's blocks: key, state (open, answered or default), answer, rec, options and the brief's lines."""
    rel = "picks.md"
    text = read(os.path.join(F.fr, rel))
    if not text:
        F.missing("picks.count", rel, "picks.md isn't written")
        return
    rows = []
    for m in re.finditer(r"^## (\S+)\s*\n((?:(?!## ).*\n?)*)", text, re.M):
        key, body = m.group(1), m.group(2)
        p = {"key": key, "line": text.count("\n", 0, m.start()) + 1}
        for f in PICK_FIELDS:
            v = field(body, re.escape(f))
            if v is not None:
                p[f.lower().replace("-", "_")] = v
        p["ifs"] = [{"option": o, "text": t.strip()} for o, t in re.findall(r"^If ([^\s:]+):\s*(.*)$", body, re.M)]
        p["options"] = [o.strip() for o in (p.get("options") or "").split(",") if o.strip()]
        rec = (p.get("rec") or "").split()
        p["rec"] = rec[0] if rec else ""
        pick = p.get("pick", "")
        if not pick:
            p["state"], p["answer"] = "open", ""
        else:
            tag = re.search(r"\[(frank|default|claude|agreed)\]\s*$", pick)
            p["answer"] = re.sub(r"\s*\[\w+\]\s*$", "", pick).strip()
            p["state"] = "default" if tag and tag.group(1) == "default" else "answered"
        p["word"] = pick_word(p["answer"])
        p["took_rec"] = p["state"] == "answered" and p["word"] == p["rec"]
        if p.get("code"):
            ok, why = code_matches(F, p["code"])
            p["code_matches"], p["code_where"] = ok, why
        rows.append(p)
    F.put("picks.rows", rows, rel)
    F.put("picks.count", len(rows), rel, unit="picks")
    for state in ("open", "answered", "default"):
        F.put(f"picks.{state}", sum(1 for p in rows if p["state"] == state), rel, unit="picks")
    F.put("picks.took_rec", sum(1 for p in rows if p["took_rec"]), rel, unit="picks")
    for p in rows:
        at = f"{rel}:{p['line']}"
        F.put(f"pick.{p['key']}.state", p["state"], rel, at)
        F.put(f"pick.{p['key']}.rec", p["rec"], rel, at)
        if p["answer"]:
            F.put(f"pick.{p['key']}.answer", p["answer"], rel, at)
        if "code_matches" in p:
            if p["code_matches"] is None:
                F.missing(f"pick.{p['key']}.code_matches", rel, p["code_where"])
            else:
                F.put(f"pick.{p['key']}.code_matches", p["code_matches"], rel, at)


# --- the report page (testFramer-1mq.4) ---

SUT_REF = re.compile(r"(sut/[\w./-]+\.\w+):(\d+)")
# A path:line with or without sut/, as a worker writes it: utils.py:821-826.
ANY_REF = re.compile(r"(?<![\w/.-])((?:[\w.-]+/)*[\w-]+\.\w+):(\d+)")
# A module.symbol, as in utils._looks_like_returns.
SYMBOL = re.compile(r"(?<![\w.])([A-Za-z_]\w*)\.([A-Za-z_]\w*)\b")
# Files that state a rule rather than run it, so no bug's code line is one.
DOC_EXT = {".md", ".rst", ".txt", ".adoc", ".html", ".htm", ".json", ".yaml", ".yml", ".toml", ".cfg", ".ini", ".lock"}
SKIP_DIRS = {"node_modules", "__pycache__", "venv", "site-packages", "target", "build", "dist"}


def sut_files(F):
    """Every file under sut/, as a root-relative path, skipping dot and build directories. Cached."""
    if getattr(F, "_sut_files", None) is None:
        F._sut_files = []
        base = os.path.join(F.root, "sut")
        for d, dirs, names in os.walk(base):
            dirs[:] = sorted(x for x in dirs if not x.startswith(".") and x not in SKIP_DIRS)
            F._sut_files += [os.path.relpath(os.path.join(d, n), F.root) for n in sorted(names)]
    return F._sut_files


def is_code(path):
    return os.path.splitext(path)[1].lower() not in DOC_EXT and "." in os.path.basename(path)


def doc_evidence(F, source, proves, rule):
    """(path#Ln, the line) of the docstring line that names a quoted value the test expects and the rule's quote
    lacks, or None.

    Run demo-qs-2's aggregate cards quoted each docstring's summary, while the
    evidence was its Args line, "aggregate (str): ... ('D', 'W', 'M', 'Q', 'Y')"."""
    m = re.match(r"^docstring (sut/[\w./-]+):(\d+)$", (source or "").strip())
    if not m or not os.path.isfile(os.path.join(F.root, m.group(1))):
        return None
    toks = [t for t in re.findall(r"""(['"])([^'"\s]{1,12})\1""", proves or "") if t[0] + t[1] + t[0] not in (rule or "")]
    if not toks:
        return None
    lines = read(os.path.join(F.root, m.group(1))).split("\n")
    start = int(m.group(2))
    # From the cited line to the docstring's end.
    for i in range(max(start - 1, 0), min(start + 80, len(lines))):
        for q, t in toks:
            if re.search(r"""['"]""" + re.escape(t) + r"""['"]""", lines[i]):
                return f"{m.group(1)}#L{i + 1}", lines[i].strip()
        if i > start - 1 and ('"""' in lines[i] or "'''" in lines[i]):
            break
    return None


def code_line(F, path, line):
    """line, or the next line of code within 5 when line is blank or a comment.

    Run demo-qs-2 cited one bug at utils.py:547, a comment, and :548, the
    code under it, so the page showed one bug at two lines."""
    n = int(line)
    lines = read(os.path.join(F.root, path)).split("\n")
    for k in range(n, min(n + 5, len(lines)) + 1):
        text = lines[k - 1].strip()
        if text and not text.startswith(("#", "//", "--", "/*", "*")):
            return k
    return n


def sut_code_ref(F, text):
    """The first SUT code line text names, as sut/<path>#L<n>, or None.

    A path:line counts with or without sut/ when it names one code file
    under sut/. A doc file never counts, since a doc states the rule and
    the bug is where the code disagrees. Run demo-qs-1's drawdown card
    linked CHANGELOG.md, the entry's source (testFramer-own.249). Failing
    a path, a module.symbol such as utils._looks_like_returns counts as
    the line that defines the symbol in the one code file of that name."""
    files = None
    for m in ANY_REF.finditer(text or ""):
        path, line = m.group(1), m.group(2)
        if not is_code(path):
            continue
        if path.startswith("sut/") and os.path.isfile(os.path.join(F.root, path)):
            return f"{path}#L{code_line(F, path, line)}"
        files = files if files is not None else sut_files(F)
        hits = [f for f in files if f == "sut/" + path or f.endswith("/" + path)]
        if len(hits) == 1:
            return f"{hits[0]}#L{code_line(F, hits[0], line)}"
    for m in SYMBOL.finditer(text or ""):
        mod, name = m.group(1), m.group(2)
        files = files if files is not None else sut_files(F)
        hits = [f for f in files if is_code(f) and os.path.splitext(os.path.basename(f))[0] == mod]
        if len(hits) != 1:
            continue
        defn = re.compile(r"^\s*(?:export\s+)?(?:async\s+)?(?:def|function|func|fun|fn|class|sub)\s+"
                          + re.escape(name) + r"\b")
        for i, line in enumerate(read(os.path.join(F.root, hits[0])).split("\n")):
            if defn.match(line):
                return f"{hits[0]}#L{i + 1}"
    return None


def bug_bead(F, path, name):
    """The bead whose gate check named this test a strict xfail, or None (testFramer-1mq.14).

    That bead found the bug. In run demo-qs-1 the max_drawdown bug came from
    framer-e2e-metric-props, a bead no title marked as a real bug, so the
    report page showed a fifth bug with no story behind it."""
    logs = os.path.join(F.fr, "logs")
    try:
        names = sorted(os.listdir(logs))
    except OSError:
        return None
    want = re.compile(r"^xfail: " + re.escape(path) + r":\d+ " + re.escape(name) + r":", re.M)
    for n in names:
        if n.startswith("gate-") and n.endswith(".tests") and want.search(read(os.path.join(logs, n))):
            return n[len("gate-"):-len(".tests")]
    return None


def bead_findings(F, path, name):
    """(text, notes path) of each Findings line of the bead whose gate check named this test a strict xfail, last first.

    provenance.py writes "xfail: <file>:<line> <test>: ..." to
    logs/gate-<bead>.tests, and the gate saves the bead's notes beside it."""
    logs = os.path.join(F.fr, "logs")
    try:
        names = sorted(os.listdir(logs))
    except OSError:
        return []
    want = re.compile(r"^xfail: " + re.escape(path) + r":\d+ " + re.escape(name) + r":", re.M)
    out = []
    for n in names:
        if n.startswith("gate-") and n.endswith(".tests") and want.search(read(os.path.join(logs, n))):
            rel = "logs/" + n[:-len(".tests")] + ".notes"
            notes = read(os.path.join(F.fr, rel))
            out += [(m.group(1), rel) for m in re.finditer(r"^Findings:\s*(.+)$", notes, re.M)][::-1]
    return out


def test_line(F, path, name):
    """(line, lines): the 1-based first line naming a test as a word outside a comment, or None."""
    lines = read(os.path.join(F.root, path)).split("\n")
    for i, line in enumerate(lines):
        if re.search(r"(?<![\w.])" + re.escape(name) + r"(?!\w)", line) and \
                not line.lstrip().startswith(("#", "//")):
            return i + 1, lines
    return None, lines


def stake_line(F, n):
    """(line number, text) of stake n in stakes.md, the nth line that isn't blank or a comment, or None."""
    k = 0
    for i, line in enumerate(read(os.path.join(F.fr, "stakes.md")).split("\n")):
        if line.strip() and not line.lstrip().startswith("#"):
            k += 1
            if k == n:
                return i + 1, line.strip()
    return None


def bug_facts(F):
    """Each harness test that records a SUT bug: a strict expected failure in TRACE.

    trace.py gives such a test the verdict "expected failure". It fails on
    today's code and turns red once the bug is fixed. Each bug gets the
    test's line, what it expects, the entry or pick it holds the code to,
    and the SUT line where the code disagrees, so the report page links the
    evidence rather than describing it."""
    rel = "../harness/trace.tsv"
    rows = F.out.get("trace.rows", {}).get("value")
    if rows is None:
        F.missing("bugs.count", rel, "harness/trace.tsv isn't written")
        return
    entries = {e["id"]: e for e in (F.out.get("entries.rows", {}).get("value") or [])}
    picks = {p["key"]: p for p in (F.out.get("picks.rows", {}).get("value") or [])}
    names = [r["test"] for r in rows]
    bugs = []
    for r in rows:
        if r.get("verdict") != "expected failure":
            continue
        stem = os.path.splitext(os.path.basename(r["file"]))[0]
        key = r["test"] if names.count(r["test"]) == 1 else f"{stem}:{r['test']}"
        meta = dict(subject=r["file"] + "::" + r["test"], label=f"`{r['test']}`")
        bugs.append(key)
        F.put(f"bug.{key}", r["file"] + "::" + r["test"], rel, **meta)
        if r.get("proves"):
            F.put(f"bug.{key}.expects", r["proves"], rel, **meta)
        else:
            F.missing(f"bug.{key}.expects", rel, "the test's Proves line is empty", **meta)
        line, lines = test_line(F, r["file"], r["test"])
        src = "../" + r["file"]
        if line:
            F.put(f"bug.{key}.line", line, src, f"{src}:{line}", **meta)
            reason = None
            for back in lines[max(0, line - 6):line][::-1]:
                m = re.search(r"""reason\s*=\s*(["'])(.+?)\1""", back)
                if m:
                    reason = m.group(2)
                    break
            if reason:
                F.put(f"bug.{key}.reason", reason, src, **meta)
            else:
                F.missing(f"bug.{key}.reason", src, "no reason= in the lines above the test", **meta)
        else:
            F.missing(f"bug.{key}.line", src, f"{r['test']} isn't named in {r['file']}", **meta)
        ids = list(dict.fromkeys(re.findall(r"\b(?:doc|inv|dict|char)-\d+\b", r.get("oracle") or "")))
        e = entries.get(ids[0]) if ids else None
        pk = re.search(r"\bpick ([\w.-]+)", r.get("driver") or "")
        p = picks.get(pk.group(1)) if pk else None
        if e:
            at = f"expectations.md:{e['line']}"
            F.put(f"bug.{key}.entry", e["id"], "expectations.md", at, **meta)
            F.put(f"bug.{key}.entry_line", e["line"], "expectations.md", at, **meta)
            if e.get("source"):
                F.put(f"bug.{key}.entry_source", e["source"], "expectations.md", at, **meta)
        else:
            F.missing(f"bug.{key}.entry", "expectations.md", "the test's oracle names no entry", **meta)
        # The rule: the doc entry's claim, else the option a person picked.
        # A char entry's claim says what the code does today, so it states
        # no rule. The option's Risk: tail is about the pick, not the rule.
        rule, rule_at = None, None
        if e and e.get("kind") != "char" and e.get("claim"):
            rule, rule_at = e["claim"], f"expectations.md:{e['line']}"
            ev = doc_evidence(F, e.get("source"), r.get("proves"), rule)
            if ev:
                F.put(f"bug.{key}.rule_evidence", ev[1], ev[0].split("#")[0], ev[0].replace("#L", ":"), **meta)
                F.put(f"bug.{key}.rule_evidence_at", ev[0], ev[0].split("#")[0], **meta)
        if p and p.get("answer") and p.get("state") == "answered":
            at = f"picks.md:{p['line']}"
            F.put(f"bug.{key}.pick", p["key"], "picks.md", at, **meta)
            F.put(f"bug.{key}.pick_answer", p["answer"], "picks.md", at, **meta)
            F.put(f"bug.{key}.pick_line", p["line"], "picks.md", at, **meta)
            opt = [i["text"] for i in p.get("ifs") or [] if i["option"] == pick_word(p["answer"])]
            if opt and rule is None:
                rule, rule_at = re.split(r"\s+Risk:", opt[0])[0].strip(), at
        # Else the stake the test names: a line Frank typed in stakes.md.
        # greeks-constant in run demo-qs-1 cited only a char entry and two
        # stakes (testFramer-own.249).
        sn = re.search(r"\bstake (\d+)\b", r.get("driver") or "")
        st = stake_line(F, int(sn.group(1))) if sn else None
        if st:
            at = f"stakes.md:{st[0]}"
            F.put(f"bug.{key}.stake", f"stake {sn.group(1)}", "stakes.md", at, **meta)
            F.put(f"bug.{key}.stake_line", st[0], "stakes.md", at, **meta)
            if rule is None:
                rule, rule_at = st[1], at
        if rule:
            F.put(f"bug.{key}.rule", rule, rule_at.split(":")[0], rule_at, **meta)
        else:
            F.missing(f"bug.{key}.rule", "expectations.md", "no doc entry, answered pick or stake states the rule",
                      **meta)
        # Where the code disagrees, first found: the test's xfail reason,
        # its bead's Findings, the entry's conflict line, the pick's code
        # line, else the entry's source. Only a SUT code file counts.
        code, code_src = None, None
        tries = [(reason if line else None, src)] + bead_findings(F, r["file"], r["test"])
        tries += [((e or {}).get("conflict"), "expectations.md"), ((p or {}).get("code"), "picks.md"),
                  ((e or {}).get("source"), "expectations.md")]
        for text, where in tries:
            code = sut_code_ref(F, text)
            if code:
                code_src = where
                break
        # Who found it: the bead whose gate check saw the strict xfail, and
        # what its notes said (testFramer-1mq.14).
        bid = bug_bead(F, r["file"], r["test"])
        if bid:
            F.put(f"bug.{key}.bead", bid, f"logs/gate-{bid}.tests", **meta)
            found = bead_findings(F, r["file"], r["test"])
            if found:
                F.put(f"bug.{key}.found", found[0][0], found[0][1], **meta)
        else:
            F.missing(f"bug.{key}.bead", "logs/", "no gate check named this test a strict expected failure", **meta)
        if code:
            F.put(f"bug.{key}.code", code, code_src, **meta)
        else:
            F.missing(f"bug.{key}.code", "expectations.md",
                      "no SUT code line in the xfail reason, the bead's Findings, the entry or the pick", **meta)
    # One bug, many pins: count each cause once (testFramer-own.265). Run
    # demo-qs-2 pinned utils.py's fall-through on 'M' with 3 strict xfails,
    # citing lines 547 and 548, and the page said 4 bugs for 2.
    causes = {}
    for key in bugs:
        cause = bug_cause(F, (F.out.get(f"bug.{key}.code") or {}).get("value")) or {"id": key}
        c = causes.setdefault(cause["id"], dict(cause, tests=[]))
        c["tests"].append(key)
        meta = {k: v for k, v in F.out[f"bug.{key}"].items() if k in ("subject", "label")}
        F.put(f"bug.{key}.cause", cause["id"], rel, **meta)
    F.put("bugs.count", len(causes), rel, unit="bugs")
    F.put("bugs.pins", len(bugs), rel, unit="tests")
    F.put("bugs.causes", list(causes.values()), rel)
    F.put("bugs.tests", bugs, rel)
    pin_facts(F, rel)


def tour_facts(F):
    """The values the export's guided tour cites (testFramer-9hl, layouts/TOUR.json).

    The featured bug is the first bug a person's answer drove, else the first
    bug. Fact refs don't nest, so the tour can't say {bug.{tour.bug}.expects}.
    These facts copy that bug's values, and tour.bug.code_at is its code line
    as the code view's address. tour.checked.* copy the checked decisions the
    page's headline counts. trace.oracle.<kind> counts the new tests whose
    oracle cites an entry of that kind, and trace.oracle.pick those a pick drove."""
    rel = "../harness/trace.tsv"
    rows = F.out.get("trace.rows", {}).get("value")
    if rows is not None:
        for kind in ("doc", "inv", "dict", "char"):
            n = sum(1 for r in rows if re.search(r"\b%s-\d+\b" % kind, r.get("oracle") or ""))
            F.put(f"trace.oracle.{kind}", n, rel, unit="tests")
        F.put("trace.oracle.pick", sum(1 for r in rows if re.search(r"\bpick\b", " ".join(
            (r.get("driver") or "", r.get("oracle") or "")))), rel, unit="tests")
    # The checked decisions the report page's headline counts: the core math
    # when a rendering area is split out, else every decision (report.ck_head).
    areas = (F.out.get("checked.areas") or {}).get("value") or []
    base = "checked.area.core" if "core" in areas and set(areas) - {"core"} else "checked"
    for k in ("before_deliberate_pct", "after_deliberate_pct", "before.deliberate", "before.incidental",
              "before.reached", "after.deliberate", "after.incidental", "after.reached"):
        f = F.out.get(f"{base}.{k}")
        if f and f.get("value") is not None:
            F.put(f"tour.checked.{k}", f["value"], f["source"], f.get("at"), unit=f.get("unit"))
        else:
            F.missing(f"tour.checked.{k}", (f or {}).get("source", "checked.tsv"), f"{base}.{k} isn't measured")
    bugs = F.out.get("bugs.tests", {}).get("value")
    keys = ("tour.bug", "tour.bug.expects", "tour.bug.code", "tour.bug.code_at")
    if not bugs:
        for k in keys:
            F.missing(k, rel, "no test pins a bug" if bugs == [] else "harness/trace.tsv isn't written")
        return
    picked = [k for k in bugs if (F.out.get(f"bug.{k}.pick") or {}).get("value")]
    key = (picked or bugs)[0]
    b = F.out[f"bug.{key}"]
    meta = {k: v for k, v in b.items() if k in ("subject", "label")}
    F.put("tour.bug", b["value"], rel, **meta)
    for k in ("expects", "code"):
        f = F.out.get(f"bug.{key}.{k}") or {}
        if f.get("value") is None:
            F.missing(f"tour.bug.{k}", f.get("source", rel), f.get("why") or f"bug.{key}.{k} isn't written", **meta)
        else:
            F.put(f"tour.bug.{k}", f["value"], f["source"], f.get("at"), **meta)
    code = (F.out.get("tour.bug.code") or {}).get("value")
    if code:
        path, _, line = code.partition("#")
        F.put("tour.bug.code_at", path + ("/" + line if line else ""), F.out["tour.bug.code"]["source"], **meta)
    else:
        F.missing("tour.bug.code_at", rel, "the featured bug has no code line", **meta)


def pin_facts(F, rel="../harness/trace.tsv"):
    """Counts and notes over the pinned bugs (cold-read panel 2): pins per cause, the rules the pins found
    past recon's conflicts, and a note's comment line moved to its code."""
    bugs = F.out.get("bugs.tests", {}).get("value") or []
    causes = {c["id"]: c for c in F.out.get("bugs.causes", {}).get("value") or []}
    # Each cause's pins as a count, so prose can say how many tests hold one bug.
    for c in causes.values():
        if c.get("function"):
            F.put(f"bugs.cause.{c['function']}.tests", len(c["tests"]), rel, unit="tests",
                  subject=c["file"], label=f"`{c['function']}`")
    # The rules the pins hold the code to, an entry or else the user's answer.
    # Recon's conflict count was its count before any test (panel 2), so the
    # page names how many more the build's tests found.
    held = []
    for key in bugs:
        entry = (F.out.get(f"bug.{key}.entry") or {}).get("value")
        pick = (F.out.get(f"bug.{key}.pick") or {}).get("value")
        # A char- entry records what the code does, so the rule it breaks is the user's answer.
        rule = pick if pick and (not entry or entry.startswith("char-")) else entry
        if rule and rule not in held:
            held.append(rule)
    rows = {e["id"]: e for e in F.out.get("entries.rows", {}).get("value") or []}
    new = [r for r in held if not (rows.get(r) or {}).get("conflict")]
    F.put("bugs.rules", held, rel)
    F.put("bugs.rules.new", len(new), rel, unit="rules")
    # A worker's note that cites a comment line, as utils.py:547 above the
    # return on 548. The page quotes the note as written and says which line
    # the code is on (cold-read panel 2).
    for key in bugs:
        moved = []
        for k in ("found", "reason"):
            for m in ANY_REF.finditer((F.out.get(f"bug.{key}.{k}") or {}).get("value") or ""):
                r = sut_code_ref(F, m.group(0))
                if r and not r.endswith(f"#L{m.group(2)}") and [m.group(0), r] not in moved:
                    moved.append([m.group(0), r])
        if moved:
            F.put(f"bug.{key}.moved", moved, rel)


ENTRY_ID = re.compile(r"\b((?:doc|inv|dict|char)-\d+)\b")
# An option whose If line says the code fails it today, or an answer that
# calls today's value a bug.
FAILS_TODAY = re.compile(r"(?i)\bfails?\b[^.]*\btoday\b|exposes a real bug|\breal bugs?\b")


def known_facts(F):
    """Bugs known before the build and pinned by no test on main, and bugs workers reported in beads that didn't merge.

    Run demo-qs-2's recon ran calmar, sharpe on constant returns and the
    one-day and empty cases, the user called each a bug, and their beads
    didn't merge. The report page named only the 2 bugs pinned on main, so a
    reader took the others for fine.

    bugs.known: an answered pick whose answer the code fails today, shown by
    a run, or an entry whose conflict line says a run disagreed. bugs.reported:
    a Findings line that says real bug, in the notes of a bead that didn't merge."""
    picks = F.out.get("picks.rows", {}).get("value") or []
    entries = {e["id"]: e for e in F.out.get("entries.rows", {}).get("value") or []}
    nodes = F.out.get("plan.nodes", {}).get("value") or []
    pinned = set()
    for key in F.out.get("bugs.tests", {}).get("value") or []:
        for k in ("pick", "entry"):
            v = (F.out.get(f"bug.{key}.{k}") or {}).get("value")
            if v:
                pinned.add(v)

    def beads_for(ids):
        out = []
        for n in nodes:
            text = " ".join(str(n.get(k) or "") for k in ("driver", "oracle"))
            words = set(ENTRY_ID.findall(text)) | set(re.findall(r"\bpick ([\w-]+)", text))
            if words & set(ids):
                st = (F.out.get(f"bead.{n['id']}.status") or {}).get("value")
                out.append({"id": n["id"], "title": n.get("title") or n["id"], "status": st or "not measured"})
        return out
    known, used = [], set()
    for p in picks:
        if p.get("state") != "answered" or not p.get("answer") or not re.match(r"(?i)ran\b", p.get("evidence") or ""):
            continue
        opt = " ".join(i["text"] for i in p.get("ifs") or [] if i["option"] == p.get("word"))
        if not (FAILS_TODAY.search(opt) or FAILS_TODAY.search(p["answer"])):
            continue
        ids = list(dict.fromkeys([p["key"]] + ENTRY_ID.findall(p.get("evidence") or "")))
        if set(ids) & pinned:
            continue
        bs = beads_for(ids)
        if any(b["status"] == "closed" for b in bs):
            continue
        used.update(ids)
        known.append({"id": p["key"], "entries": ids[1:], "line": p["line"], "source": "picks.md",
                      "question": p.get("q") or "", "code": p.get("code") or "", "answer": p["answer"], "beads": bs})
    for eid, e in entries.items():
        if eid in used or eid in pinned or not e.get("conflict"):
            continue
        if not re.search(r"(?i)\brun\b|\bran\b|\bprinted\b", e["conflict"]):
            continue
        bs = beads_for([eid])
        if any(b["status"] == "closed" for b in bs):
            continue
        known.append({"id": eid, "entries": [eid], "line": e["line"], "source": "expectations.md",
                      "question": e.get("claim") or "", "code": e["conflict"], "answer": "", "beads": bs})
    F.put("bugs.known", known, "picks.md and expectations.md")
    F.put("bugs.known.count", len(known), "picks.md and expectations.md", unit="bugs")
    # A bead a known bug already names isn't listed again as a report.
    listed = {b["id"] for k in known for b in k["beads"]}
    reported = []
    for b in bead_list(F.root) or []:
        st = (F.out.get(f"bead.{b['id']}.status") or {}).get("value")
        if st in ("closed", "skipped", None) or b["id"] in listed:
            continue
        for m in re.finditer(r"^Findings:\s*(.*\breal bug\b.*)$", b.get("notes") or "", re.M | re.I):
            reported.append({"bead": b["id"], "title": re.sub(r"\s+", " ", b.get("title") or b["id"]).strip(),
                             "status": st, "text": m.group(1).strip()})
            break
    reported, same = merge_reports(F, reported)
    F.put("bugs.reported", reported, "bd list")
    F.put("bugs.reported.count", len(reported), "bd list", unit="bugs")
    F.put("bugs.reported.beads", sum(1 + len(r["also"]) for r in reported), "bd list", unit="beads")
    F.put("bugs.reported.pinned", same, "bd list")


def report_refs(F, text):
    """Every SUT code line a report's text names, as sut/<path>#L<n>, comment lines moved to the code under them."""
    out = []
    for m in ANY_REF.finditer(text or ""):
        r = sut_code_ref(F, m.group(0))
        if r and r not in out:
            out.append(r)
    return out


def merge_reports(F, reported):
    """(reports, same as pinned): one row per bug, not per bead.

    A report naming a line a pinned bug's test cites is that bug, so it
    leaves the unconfirmed list and is named beside it. Reports that share
    a SUT line are one bug with each bead named. Run demo-qs-2 listed the
    pinned aggregate bug again as compare's report, and ulcer_index's n - 1
    twice. Each row also gets the CHANGELOG lines that name its function,
    since greeks' report credited the user for what 0.0.71 promised."""
    pinned = {}
    for key in F.out.get("bugs.tests", {}).get("value") or []:
        code = (F.out.get(f"bug.{key}.code") or {}).get("value")
        cause = (F.out.get(f"bug.{key}.cause") or {}).get("value")
        if code:
            pinned[code] = cause or code
    fn_of = {r["bead"]: r["function"] for r in F.out.get("value_tests.rows", {}).get("value") or []}
    out, same = [], []
    for r in reported:
        refs = report_refs(F, r["text"])
        hit = next((pinned[x] for x in refs if x in pinned), None)
        if hit:
            same.append({"bead": r["bead"], "title": r["title"], "cause": hit})
            continue
        r = dict(r, refs=refs, also=[])
        fn = fn_of.get(r["bead"])
        if fn:
            rel, lines = changelog_lines(F, fn)
            if lines:
                r["changelog"] = {"file": rel, "function": fn, "lines": [{"line": i, "text": t} for i, t in lines[:3]]}
        twin = next((o for o in out if set(o["refs"]) & set(refs)), None)
        if twin:
            twin["also"].append({"bead": r["bead"], "title": r["title"], "text": r["text"]})
        else:
            out.append(r)
    return out, same


def bug_cause(F, code):
    """The cause a bug's SUT line names: the function that holds it, else the line, or None.

    Two strict xfails whose lines sit in one function count as one bug. Two
    bugs in one function would count as one too, which reads low, never high."""
    m = re.match(r"^(sut/.+?)#L(\d+)", code or "")
    if not m:
        return None
    path, line = m.group(1), int(m.group(2))
    best = None
    if path.endswith(".py"):
        try:
            tree = ast.parse(read(os.path.join(F.root, path)) or "")
        except (SyntaxError, ValueError):
            tree = None
        for node in (ast.walk(tree) if tree is not None else []):
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and \
                    node.lineno <= line <= (node.end_lineno or node.lineno):
                if best is None or node.lineno >= best.lineno:
                    best = node
    if best is not None:
        return {"id": f"{path}::{best.name}", "file": path, "function": best.name, "line": line}
    return {"id": code, "file": path, "function": None, "line": line}


def gate_rest_facts(F):
    """Merges on main with no auto or live line in the gate log, so how they were read is not measured."""
    rows = F.out.get("merges.rows", {}).get("value")
    if rows is None or "gate.auto" not in F.out:
        return
    text = read(os.path.join(F.fr, "gate-log.md"))
    logged = set(re.findall(r"^## T\+\d+ (?:auto|live) (\S+)$", text, re.M))
    F.put("gate.unlogged", sum(1 for r in rows if r["id"] not in logged), "gate-log.md and git log main --merges",
          unit="merges")


def reconcile(F):
    """Where two sources disagree, the one closer to what happened wins.

    A reserve bead merged on main is merged, whatever reserve.tsv's last
    write said, and one reserve.log pulled is pulled. A bead the plan
    skipped is skipped, not deferred at the stop. Run 12's roll-forward
    showed 3 merged reserve beads as not reached, and 4 skipped beads as
    deferred.
    """
    merged = {r["id"] for r in (F.out.get("merges.rows", {}).get("value") or [])}
    pulls = " ".join(F.out.get("reserve.log", {}).get("value") or [])
    rows = F.out.get("reserve.rows", {}).get("value")
    if rows:
        for r in rows:
            if r["id"] in merged:
                r["state"], r["reason"] = "merged", ""
            elif r["state"] == "reserve" and r["title"] and f"pulled in {r['title']}" in pulls:
                r["state"], r["reason"] = "pulled", ""
        for state in ("merged", "started", "pulled", "reserve"):
            F.put(f"reserve.{state}", sum(1 for r in rows if r["state"] == state), "reserve.tsv, git and reserve.log")
    skipped = {n["id"] for n in (F.out.get("plan.nodes", {}).get("value") or []) if n.get("skipped")}
    if skipped and "beads.unfinished" in F.out:
        n = 0
        for k in [k for k in F.out if re.match(r"^bead\.[^.]+\.status$", k)]:
            bid = k[5:-7]
            if bid in skipped and F.out[k]["value"] == "deferred":
                F.out[k]["value"] = "skipped"
            elif F.out[k]["value"] == "deferred":
                n += 1
        F.out["beads.unfinished"]["value"] = n
    if merged and "beads.merged" in F.out:
        F.out["beads.merged"]["value"] = max(F.out["beads.merged"]["value"] or 0, len(merged))
    # Beads to build that no one has started, so merged, unfinished, in
    # progress and not started add up to beads.to_build mid-run too.
    if "beads.to_build" in F.out:
        st = [F.out[k]["value"] for k in F.out if re.match(r"^bead\.[^.]+\.status$", k)]
        F.put("beads.not_started", sum(1 for s in st if s not in ("closed", "deferred", "skipped", "in_progress")),
              "bd list", unit="beads")


def checked_facts(F):
    """Checked decisions, from checked.py's checked.json (testFramer-6ew.1)."""
    # The run's own measure at wrap, kept as checked/wrap.json by whoever
    # replaces checked.json with a full measure after the run. Run demo-qs-3's
    # wrap measure got 38.9 s and left 803 of 1352 probes (testFramer-4e9).
    wrel = "checked/wrap.json"
    try:
        wrap = json.loads(read(os.path.join(F.fr, wrel)) or "null")
    except ValueError:
        wrap = None
    if isinstance(wrap, dict):
        F.put("checked.wrap.secs", wrap.get("secs"), wrel, unit="s")
        F.put("checked.wrap.budget", wrap.get("budget"), wrel, unit="s")
        F.put("checked.wrap.probes", wrap.get("probes"), wrel, unit="probes")
        F.put("checked.wrap.unfinished", wrap.get("unfinished"), wrel, unit="probes")
    rel = "checked/checked.json"
    try:
        doc = json.loads(read(os.path.join(F.fr, rel)) or "null")
    except ValueError:
        doc = None
    if not doc or doc.get("not_measured"):
        why = (doc or {}).get("not_measured") or "checked.py run hasn't written checked/checked.json"
        F.put("checked.state", "not measured", rel, why=why)
        for side in ("before", "after"):
            F.missing(f"checked.{side}_pct", rel, why)
        return
    F.put("checked.state", "measured", rel)
    F.put("checked.probes", doc.get("probes"), rel, unit="probes")
    F.put("checked.secs", doc.get("secs"), rel, unit="s")
    F.put("checked.budget", doc.get("budget"), rel, unit="s")
    F.put("checked.unfinished", doc.get("unfinished"), rel, unit="probes")
    F.put("checked.tests.sut", (doc.get("tests") or {}).get("sut"), rel, unit="tests")
    F.put("checked.tests.harness", (doc.get("tests") or {}).get("harness"), rel, unit="tests")
    # How each probe was caught (testFramer-6ew.3). A checked.json from before the split has no
    # deliberate or incidental counts, and those facts are then not measured, never 0.
    split = bool(doc.get("catches"))
    nosplit = "this checked.py run didn't record how each probe was caught"
    F.put("checked.catches", "measured" if split else "not measured", rel, why=None if split else nosplit)

    def counts(prefix, t, unit, **meta):
        for k in ("checked", "unchecked", "reached", "not_reached", "not_measured", "total"):
            F.put(f"{prefix}.{k}", t.get(k), rel, rel, unit=unit, **meta)
        for k in ("deliberate", "incidental"):
            if split and t.get(k) is not None:
                F.put(f"{prefix}.{k}", t[k], rel, rel, unit=unit, **meta)
            else:
                F.missing(f"{prefix}.{k}", rel, nosplit, at=rel, **meta)

    def pcts(prefix, t, **meta):
        none = "no probe was reached and measured"
        F.put(f"{prefix}_pct", t.get("pct"), rel, rel, unit="%", why=None if t.get("pct") is not None else none,
              **meta)
        if split and t.get("deliberate_pct") is not None:
            F.put(f"{prefix}_deliberate_pct", t["deliberate_pct"], rel, rel, unit="%", **meta)
        else:
            F.missing(f"{prefix}_deliberate_pct", rel, nosplit if not split else none, at=rel, **meta)

    tot = doc.get("totals") or {}
    for side in ("before", "after"):
        t = (tot.get(side) or {}).get("all") or {}
        pcts(f"checked.{side}", t)
        counts(f"checked.{side}", t, "outcomes")
        for kind in ("arm", "cond"):
            t = (tot.get(side) or {}).get(kind) or {}
            counts(f"checked.{kind}.{side}", t, "outcomes")
            pcts(f"checked.{kind}.{side}", t)
        # A function's forced results, counted as outcomes like the arm and
        # condition rows, so the three rows add up to the all row. Run
        # demo-qs-2's table showed functions (30 of 106) beside outcomes, and
        # its rows summed to 125 where the all row said 187.
        if (tot.get(side) or {}).get("fn"):
            counts(f"checked.fnprobe.{side}", tot[side]["fn"], "outcomes")
            pcts(f"checked.fnprobe.{side}", tot[side]["fn"])
        ft = (doc.get("functions_total") or {}).get(side) or {}
        counts(f"checked.fn.{side}", ft, "functions")
        pcts(f"checked.fn.{side}", ft)
    seen = {}
    for path, m in (doc.get("modules") or {}).items():
        stem = os.path.splitext(os.path.basename(path))[0]
        seen[stem] = seen.get(stem, 0) + 1
        key = stem if seen[stem] == 1 else path.replace("/", ":")
        meta = dict(subject=path, label=f"`{os.path.basename(path)}`", alias=aliases(F, path))
        F.put(f"checked.module.{key}", path, rel, rel, **meta)
        for side in ("before", "after"):
            t = (m.get(side) or {}).get("all") or {}
            pcts(f"checked.module.{key}.{side}", t, **meta)
            counts(f"checked.module.{key}.{side}", t, "outcomes", **meta)
    # The core math apart from a rendering module's data, html and plot functions. A module that
    # renders is measured function by function, never dropped, and named with the rule's reason.
    for path, why in (doc.get("render") or {}).items():
        stem = os.path.splitext(os.path.basename(path))[0]
        meta = dict(subject=path, label=f"`{os.path.basename(path)}`", alias=aliases(F, path))
        F.put(f"checked.render.{stem}", path, rel, rel, why=why, **meta)
    areas = doc.get("areas")
    F.put("checked.areas", sorted(areas) if areas is not None else None, rel, rel,
          why=None if areas is not None else "this checked.py run didn't record areas")
    for a, t in (areas or {}).items():
        F.put(f"checked.area.{a}.files", t.get("files"), rel, rel)
        for side in ("before", "after"):
            pcts(f"checked.area.{a}.{side}", t.get(side) or {})
            counts(f"checked.area.{a}.{side}", t.get(side) or {}, "outcomes")
    # Each function's probes, before and after, for the report page's grid (testFramer-6ew.3). A
    # function no test reaches, before or after, is left out, since its grid would be all not reached.
    grid = []
    for f in doc.get("functions") or []:
        cells = f.get("cells")
        if not cells or all(c["before"] == "not reached" and c["after"] == "not reached" for c in cells):
            continue
        grid.append({"file": f["file"], "function": f["qual"], "line": f["line"], "area": f.get("area"),
                     "cells": [[c["line"], c["kind"], c["node"], c["side"], c["before"], c["after"], c["text"]]
                               for c in cells]})
    if split:
        F.put("checked.functions", grid, rel, rel, unit="functions")
    else:
        F.missing("checked.functions", rel, nosplit)
    top = []
    for t in doc.get("telling") or []:
        top.append({"file": t["file"], "function": t["qual"], "line": t["line"], "probe": t["probe"],
                    "tests": t["tests"], "after": t["after"]})
    F.put("checked.telling", top, rel, rel)
    if top:
        t = top[0]
        meta = dict(subject=f"{t['file']}#L{t['line']}", label=f"`{t['function']}`")
        F.put("checked.top.function", t["function"], rel, rel, **meta)
        F.put("checked.top.tests", t["tests"], rel, rel, unit="tests", **meta)
        F.put("checked.top.after", t["after"], rel, rel, **meta)


def tsv_rows(F, rel, cols):
    """[(line number, {col: value})] from a .framer TSV with a # header, or None when the file isn't there."""
    path = os.path.join(F.fr, rel)
    if not os.path.isfile(path):
        return None
    out = []
    for n, line in enumerate(read(path).split("\n"), 1):
        if not line.strip() or line.startswith("#"):
            continue
        w = line.split("\t")
        out.append((n, {c: (w[i] if i < len(w) else "") for i, c in enumerate(cols)}))
    return out


def writer_facts(F):
    """The checked-decision writer's outputs (testFramer-6ew.2, .5), read for BUILD and the report (6ew.3).

    superseded.tsv: beads dispatch closed because other merges closed their
    targets. writer-gaps.tsv: targets no test can be built on, a no-oracle
    function or an unkillable probe, each with why. gain/probe-kills.tsv: which
    merged test caught which probe after its merge. A file that isn't there
    is not measured, never an empty list.
    """
    specs = (("superseded", "superseded.tsv", ("bead", "closed_by", "minute"), "beads",
              "dispatch hasn't superseded a bead, or the writer didn't run"),
             ("gaps", "writer-gaps.tsv", ("target", "kind", "why"), "targets", "writer.py pick hasn't run"),
             ("kills", "gain/probe-kills.tsv", ("probe", "file", "bead", "test", "minute", "result"), "probes",
              "writer.py remeasure hasn't run after a merge"))
    for key, rel, cols, unit, why in specs:
        rows = tsv_rows(F, rel, cols)
        if rows is None:
            F.missing(f"writer.{key}", rel, f"no {rel} in the run: {why}")
            F.missing(f"writer.{key}.count", rel, f"no {rel} in the run: {why}")
            continue
        F.put(f"writer.{key}", [dict(r, line=n) for n, r in rows], rel, rel)
        F.put(f"writer.{key}.count", len(rows), rel, rel, unit=unit)
    kill_probes(F)
    gaps = F.out.get("writer.gaps", {}).get("value")
    for kind in ("no oracle", "unkillable"):
        k = "writer.gaps." + kind.replace(" ", "_")
        if gaps is None:
            F.missing(k, "writer-gaps.tsv", "no .framer/writer-gaps.tsv: writer.py pick hasn't run")
        else:
            F.put(k, sum(1 for g in gaps if g["kind"] == kind), "writer-gaps.tsv", "writer-gaps.tsv", unit="targets")


def kill_probes(F):
    """probe-kills.tsv's rows by distinct probe, each with its after state in checked/results.tsv.

    A row is one test catching one probe, so one probe can fill four rows.
    Run demo-qs-2's page said 67 caught where 45 probes were, and 3 of those
    were caught only by a fail, not a check. The count a page shows is the
    distinct probes checked on purpose."""
    kills = F.out.get("writer.kills", {}).get("value")
    if kills is None:
        return
    rel = "checked/results.tsv"
    state = {}
    text = read(os.path.join(F.fr, rel))
    lines = text.splitlines()
    head = lines[0].split("\t") if lines else []
    for line in lines[1:]:
        r = dict(zip(head, line.split("\t")))
        if r.get("id"):
            # As checked.py's state5: a checked probe is deliberate or incidental by its catch.
            state[r["id"]] = (r.get("catch_after") or "checked") if r.get("after") == "checked" else r.get("after", "")
    probes = {}
    for k in kills:
        p = probes.setdefault(k["probe"], {"probe": k["probe"], "bead": k["bead"], "tests": [], "line": k["line"],
                                           "state": state.get(k["probe"]) if state else None})
        if k["test"] not in p["tests"]:
            p["tests"].append(k["test"])
    rows = list(probes.values())
    F.put("writer.kills.probes", rows, "gain/probe-kills.tsv and " + rel)
    F.put("writer.kills.distinct", len(rows), "gain/probe-kills.tsv", unit="probes")
    if not state:
        F.missing("writer.kills.deliberate", rel, "no checked/results.tsv to say how each probe is caught")
        return
    F.put("writer.kills.deliberate", sum(1 for r in rows if r["state"] == "deliberate"), rel, unit="probes")
    F.put("writer.kills.other", sum(1 for r in rows if r["state"] != "deliberate"), rel, unit="probes")


def value_test_facts(F):
    """Which functions a merged test holds to a value, and which planned value tests didn't merge.

    A checked-decisions bead's brief names its function, as "found these in
    `sharpe` (sut/pkg/stats.py:938)". Run demo-qs-2 merged 8 of them for
    stats.py and the page never said Sharpe, CAGR or drawdown had none."""
    try:
        plan = json.loads(read(os.path.join(F.fr, "plan.json")) or "null")
    except ValueError:
        plan = None
    if not isinstance(plan, dict):
        return
    rows = []
    for n in plan.get("nodes") or []:
        m = re.search(r"found these in `([^`]+)` \((sut/[^:)]+):(\d+)\): \d+ decisions? up to (\d+) tests? run",
                      n.get("description") or "")
        if not m or not n.get("id"):
            continue
        st = (F.out.get(f"bead.{n['id']}.status") or {}).get("value")
        rows.append({"function": m.group(1), "file": m.group(2), "line": int(m.group(3)), "tests": int(m.group(4)),
                     "bead": n["id"], "merged": st == "closed", "status": st or "not measured"})
    if not rows:
        return
    rows.sort(key=lambda r: (r["file"], not r["merged"], -r["tests"], r["function"]))
    F.put("value_tests.rows", rows, "plan.json and bd list")
    F.put("value_tests.merged", sum(1 for r in rows if r["merged"]), "plan.json and bd list", unit="functions")
    F.put("value_tests.unmerged", sum(1 for r in rows if not r["merged"]), "plan.json and bd list", unit="functions")
    for path in sorted({r["file"] for r in rows}):
        stem = os.path.splitext(os.path.basename(path))[0]
        meta = dict(subject=path, label=f"`{os.path.basename(path)}`")
        mine = [r for r in rows if r["file"] == path]
        F.put(f"value_tests.file.{stem}", path, "plan.json", **meta)
        F.put(f"value_tests.file.{stem}.merged", sum(1 for r in mine if r["merged"]), "plan.json and bd list",
              unit="functions", **meta)
        F.put(f"value_tests.file.{stem}.planned", len(mine), "plan.json and bd list", unit="functions", **meta)
        try:
            tree = ast.parse(read(os.path.join(F.root, path)) or "")
            defs = sum(1 for x in tree.body if isinstance(x, (ast.FunctionDef, ast.AsyncFunctionDef)))
            F.put(f"value_tests.file.{stem}.functions", defs, path, unit="functions", **meta)
        except (SyntaxError, ValueError):
            F.missing(f"value_tests.file.{stem}.functions", path, "the file doesn't parse as Python", **meta)


def changelog_lines(F, name):
    """[(line, text)] of the SUT's CHANGELOG lines that name function name, as `name()` or a "- name:" item."""
    for rel in ("sut/CHANGELOG.md", "sut/CHANGELOG.rst", "sut/CHANGELOG", "sut/CHANGES.md"):
        text = read(os.path.join(F.root, rel))
        if text:
            # A list item about the function: "- name: ..." or "- Fixed `name()` ...", not a passing mention.
            rx = re.compile(r"^\s*[-*]\s+(?:[A-Z]\w+\s+)?`?" + re.escape(name) + r"(?:\(\))?`?(?::|,|\s)")
            return rel, [(i, l.strip()) for i, l in enumerate(text.splitlines(), 1) if rx.search(l)]
    return None, []


# --- the measure watch (watch.py, testFramer-6w8.24) ---

# Each measure, the open faults that break it by id, as gain.sh names them,
# and its facts. A harness: fault is a test merged outside harness/, so no
# measure ran it. trace-wrap runs checked decisions last, so its death
# breaks them too.
FAULT_MEASURES = (
    (r"^(coverage(?!:bounds:branches$)|harness):", ("gain.lines.alone", "gain.lines.alone_pct", "gain.lines.after",
                                                     "gain.lines.after_pct", "gain.lines.delta")),
    (r"^coverage:bounds:branches$", ("gain.branches.alone", "gain.branches.alone_pct", "gain.branches.after",
                                     "gain.branches.after_pct", "gain.branches.points")),
    (r"^(mutation|harness):", ("gain.mutants.state", "gain.mutants.after.lo", "gain.mutants.after.hi",
                               "gain.mutants.after.lo_pct", "gain.mutants.after.hi_pct")),
    (r"^(coverage:job:trace-wrap$|harness:)", ("checked.state", "checked.before_pct", "checked.after_pct")),
)


def fault_why(sentence):
    """A fault's sentence as a why: its first word lower case unless it's an acronym, no closing period."""
    s = sentence.strip().rstrip(".")
    return re.sub(r"^[A-Z](?=[a-z']*\b)", lambda m: m.group(0).lower(), s)


def watch_facts(F):
    """The why of each measure fact an open or blocked fault in logs/watch/faults.tsv left with no value.

    In smoke run cc-smoke-1 the per-merge mutation preflight failed at T+41,
    and wrap and every page said a bare "not measured". A state fact counts
    as missing until it says measured. A repaired or cleared fault adds nothing."""
    rel = "logs/watch/faults.tsv"
    live = []
    for line in read(os.path.join(F.fr, rel)).splitlines():
        c = line.split("\t")
        if not line.startswith("#") and len(c) == 5 and c[4] in ("open", "blocked") and c[3].strip():
            live.append((c[1], c[3].strip().rstrip(".")))
    for pat, keys in FAULT_MEASURES:
        hit = [(fid, text) for fid, text in live if re.match(pat, fid)]
        if not hit:
            continue
        why, ids = fault_why(". ".join(t for _, t in hit)), [fid for fid, _ in hit]
        for k in keys:
            f = F.out.get(k)
            if f is None:
                F.missing(k, rel, why, fault=ids)
            elif f.get("value") is None or (k.endswith(".state") and f["value"] != "measured"):
                f.update(why=why, fault=ids)


def collect(root):
    F = Facts(root)
    # The plan comes before support (its Files lines name each setup's bead), beads before merges.
    for fn in (run_facts, plan_facts, bead_facts, merge_facts, brief_facts, explain_facts, log_facts, support_facts,
               gain_facts, gate_facts, reserve_facts, reserve_log_facts, survivor_facts, harness_facts, layer_facts,
               trace_facts, checked_facts, writer_facts, audit_facts, slow_facts, stake_facts, lane_facts, shape_facts, standup_facts, tests_facts,
               coverage_facts, risk_module_facts, area_facts, mutation_recon_facts, slow_recon_facts, report_facts,
               entry_facts, history_facts, pick_facts, bug_facts, tour_facts, value_test_facts, known_facts, gate_rest_facts, reconcile,
               watch_facts):
        fn(F)
    return dict(sorted(F.out.items()))


def path_of(root):
    return os.path.join(root, ".framer", "docs", "facts.json")


def load(root):
    try:
        return json.loads(read(path_of(root)) or "{}")
    except ValueError:
        return {}


def write(root, facts):
    path = path_of(root)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(facts, f, indent=1, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, path)


def main():
    args = sys.argv[1:]
    if not args or not os.path.isabs(args[0]):
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        sys.exit(2)
    facts = collect(args[0])
    if "--print" in args:
        json.dump(facts, sys.stdout, indent=1, ensure_ascii=False)
        print()
        return
    write(args[0], facts)
    print(f"facts.py: {len(facts)} facts in .framer/docs/facts.json")


if __name__ == "__main__":
    main()
