"""The reviewer pass: a model reads each prose record's numbers back to fact keys, a script checks them.

testFramer-y7n.8 [frank 2026-12-08]. Claims only check what the writer
chose to claim. Run 12's final docs passed every rule yet said "The plan
deferred 4 beads" with 0 deferred, and "224 of its lines, the largest gain"
where 224 was a harness-alone count and the gain was 177.

So a second model reads each record's rendered text with a list of
candidate fact keys: names, labels, units and sources, never values. It
writes down the value each key must hold for the text to be true, and the
relations the text implies in prose.py's claim grammar. This script then
compares those with the real facts. The model only reads. The check is
arithmetic.

A record whose text says a value its facts don't hold is disputed until its
text changes. The review is keyed by a hash of the rendered text, so a
rewrite, or a fact change that alters the text, needs a fresh review.

The model runs as `claude -p --model haiku` with no tools, the prompt on
stdin. FRAMER_REVIEW_CMD replaces that command (tests use a stub that
prints the JSON).
"""
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys

import facts as factlib
import prose

SCHEMA = {
    "type": "object",
    "properties": {"records": {"type": "array", "items": {
        "type": "object",
        "properties": {
            "id": {"type": "string"},
            "values": {"type": "array", "items": {
                "type": "object",
                "properties": {"key": {"type": "string"}, "value": {"type": ["number", "string", "boolean", "null"]},
                               "quote": {"type": "string"}},
                "required": ["key", "value", "quote"]}},
            "relations": {"type": "array", "items": {"type": "string"}}},
        "required": ["id", "values", "relations"]}}},
    "required": ["records"],
}

PROMPT = """You check prose in a test report against its data. You never see the data's values.

For each record below you get its text and a list of candidate keys. Each key names one measured value, with a label, a unit and the file it came from.

For each record, return:
- values: every candidate key whose value the text states or fixes, with the value the text says it has, and the words that say it (quote). A number in the text belongs to the key whose meaning matches the words around it, not just any key with a near name. "4 beads were deferred" fixes a key about deferred beads at 4. "the harness alone runs 224 lines" fixes a harness-alone key at 224, and "a gain of 177" fixes a gain key at 177. A count written as a word ("two bugs") counts. If the text says none or no, the value is 0.
- relations: each comparison the text makes between candidate keys, in this grammar only:
  most A of T | largest A among B,C | zero A | nonzero A | gt A than B | eq A to B
  Write "largest A among B,C" for "the largest gain of any module", listing the other modules' keys of the same measure.

When words fit two keys, use the key whose "means" matches them exactly. Deferred and skipped are different things, and so are a harness-alone count and a gain.

Only include keys the text speaks about. Don't guess a value the text doesn't state. If the words around a number match no candidate key, leave it out.

Records:
"""

FIELDS = ("question", "short", "name", "gap", "note", "term")


def text_of(root, facts, rec):
    parts = [prose.render_text(root, facts, rec.get("text") or "")]
    parts += [f"{f}: {prose.render_text(root, facts, rec[f])}" for f in FIELDS if rec.get(f)]
    return " ".join(p for p in parts if p)


def digest(text):
    return hashlib.sha1(text.encode()).hexdigest()[:12]


def scalar(f):
    v = f.get("value")
    return isinstance(v, (int, float, str, bool)) and not (isinstance(v, str) and len(v) > 80)


ALWAYS = ("beads.merged", "beads.unfinished", "beads.total", "beads.added", "plan.planned", "plan.skipped", "plan.reserve",
          "merges.count", "reserve.merged", "reserve.reserve", "gate.auto", "gate.live", "gate.read",
          "harness.runs", "harness.skipped", "trace.tests", "trace.redundant", "gain.lines.delta",
          "gain.lines.before_pct", "gain.lines.after_pct", "gain.lines.points", "bugs.count", "bugs.pins")


def candidates(facts, rec, cap=90):
    """The keys a record could be speaking about: what it cites, their siblings, and the counts every doc uses."""
    cited = [k for k in (rec.get("rests_on") or {}) if not k.startswith("code:")]
    heads = set()
    for k in cited:
        parts = k.split(".")
        heads.add(".".join(parts[:3]) if parts[0] in ("gain", "test", "bead") and len(parts) > 3 else parts[0])
    out = []
    for k in cited + list(ALWAYS):
        if k in facts and scalar(facts[k]) and k not in out:
            out.append(k)
    # Siblings of a per-module or per-test fact, so "the largest gain of any
    # module" can name the others.
    for k, f in facts.items():
        if len(out) >= cap:
            break
        if k in out or not scalar(f):
            continue
        last = k.rsplit(".", 1)[-1]
        if any(k.startswith(h + ".") or k == h for h in heads) or \
                any(c.rsplit(".", 1)[-1] == last and c.split(".")[:2] == k.split(".")[:2] for c in cited):
            out.append(k)
    return out


# What a count means, in words the prose would use. Without these the
# reviewer read "the plan deferred 4 beads" as plan.skipped (4), while 0
# beads were deferred.
MEANS = {
    "beads.unfinished": "beads deferred or left unfinished at the stop, after the build started",
    "plan.skipped": "beads left out of the plan at go, never started (skipped, not deferred)",
    "plan.planned": "beads in the plan at go, reserve and skipped beads not counted",
    "plan.reserve": "beads held in reserve at go",
    "beads.merged": "beads merged on main, reserve beads included",
    "merges.count": "merges on main",
    "reserve.merged": "reserve beads that merged",
    "reserve.reserve": "reserve beads never pulled",
    "gate.auto": "merges that landed on their checks alone",
    "gate.live": "merges a person read live before they landed",
    "gate.read": "auto merges a person has read since",
    "gain.lines.delta": "lines the harness added to coverage (after minus before)",
    "harness.skipped": "test runs skipped or expected to fail",
    # One name per quantity (canon.py, testFramer-1mq.14).
    "beads.total": "every bead the run holds: planned, reserve, left out, and added during the build",
    "beads.added": "beads the run added during the build, such as survivor beads, not in the plan at go",
    "trace.tests": "tests in the harness, each a test function",
    "harness.runs": "test runs in the last harness run: a test runs once per input set",
    "bugs.count": "distinct bugs: causes in the code, one or more strict expected failure tests each",
    "bugs.pins": "strict expected failure tests that pin a bug, one test each",
    "gain.mutants.generated": "mutants recon made",
    "gain.mutants.ran": "mutants recon's first run ran before its time ran out",
    "gain.mutants.unrun": "mutants made but never run, in no score",
    "gain.mutants.excluded": "mutants run but left out as equivalent or wording-only",
    "gain.mutants.scored": "scored mutants: run, less those left out. Every kill rate's base",
    "gain.mutants.no_test": "scored mutants on lines no test runs",
    "gain.mutants.before_pct": "kill rate before, of the scored mutants",
    "gain.mutants.after.lo_pct": "kill rate after, of the scored mutants",
    "gain.mutants.meaningful.total": "meaningful mutants among the scored: a comparison, logic, sign, return or "
                                     "arithmetic change",
    "gain.mutants.meaningful.before_pct": "kill rate before, of the meaningful mutants only",
    "gain.mutants.meaningful.after_pct": "kill rate after, of the meaningful mutants only",
    "checked.probes": "forced changes (probes), one per decision outcome",
}
SUFFIX = {"gain": "lines gained (after minus before)", "alone": "lines the harness alone runs",
          "before": "covered before", "after": "covered after", "total": "statements in the file",
          "kills": "mutants this test killed", "kills_run": "mutants run against this test",
          "unique_kills": "kills no other test has", "new": "mutants newly killed"}


def describe(facts, k):
    f = facts[k]
    bits = [k]
    means = MEANS.get(k) or (SUFFIX.get(k.rsplit(".", 1)[-1]) if k.count(".") >= 3 else None)
    if means:
        bits.append(f"means {means}")
    if f.get("label"):
        bits.append(f"label {f['label']}")
    if f.get("unit"):
        bits.append(f"unit {f['unit']}")
    bits.append(f"from {f.get('source')}")
    return "  - " + ", ".join(bits)


def prompt_for(root, facts, records):
    out = [PROMPT]
    for rec in records:
        out.append(f"\n### {rec['id']}\nText: {text_of(root, facts, rec)}\nCandidate keys:")
        out += [describe(facts, k) for k in candidates(facts, rec)]
    return "\n".join(out)


def run_model(text):
    cmd = os.environ.get("FRAMER_REVIEW_CMD")
    args = shlex.split(cmd) if cmd else ["claude", "-p", "--model", "haiku", "--output-format", "json", "--tools", "",
                                          "--no-session-persistence", "--max-budget-usd", "1",
                                          "--json-schema", json.dumps(SCHEMA)]
    r = subprocess.run(args, input=text, capture_output=True, text=True, timeout=600)
    if r.returncode != 0:
        raise RuntimeError(f"reviewer exited {r.returncode}: {r.stderr.strip()[:300]}")
    try:
        cost = json.loads(r.stdout).get("total_cost_usd")
        if cost is not None:
            print(f"review.py: reviewer cost {cost:.3f} USD", file=sys.stderr)
    except (ValueError, AttributeError):
        pass
    return parse_reply(r.stdout)


def parse_reply(out):
    """The reviewer's records, from claude's JSON envelope or bare JSON."""
    try:
        d = json.loads(out)
    except ValueError:
        m = re.search(r"\{.*\}", out, re.S)
        d = json.loads(m.group(0)) if m else {}
    if isinstance(d, dict) and "records" not in d:
        for k in ("structured_output", "result"):
            v = d.get(k)
            if isinstance(v, dict) and "records" in v:
                return v["records"]
            if isinstance(v, str):
                m = re.search(r"\{.*\}", v, re.S)
                if m:
                    try:
                        return json.loads(m.group(0)).get("records") or []
                    except ValueError:
                        pass
    return d.get("records") or [] if isinstance(d, dict) else []


def same(said, real, unit):
    if isinstance(real, bool) or isinstance(said, bool):
        return bool(said) == bool(real)
    if isinstance(real, (int, float)):
        try:
            s = float(str(said).replace(",", "").rstrip("%").lstrip("+"))
        except ValueError:
            return False
        return abs(s - real) <= (0.05 if unit in ("%", "points") or isinstance(real, float) else 0)
    # Words: one reading may say more than the fact ("strict expected
    # failure" for "expected failure"), which isn't a contradiction.
    # Code spans and quotes are markup, not value: `aggregate_returns` names
    # sut/quantstats/utils.py::aggregate_returns (run demo-qs-2).
    a, b = (str(x).strip().strip(".").lower().replace("`", "").replace('"', "") for x in (said, real))
    return a == b or a in b or b in a


def check(root, facts, rec, reply):
    """Problems with one record, as lines: a value the text fixes that the fact doesn't hold, or a false relation."""
    out = []
    for v in reply.get("values") or []:
        k = v.get("key")
        if k not in facts:
            continue
        real = facts[k].get("value")
        if real is None or v.get("value") is None:
            continue
        if not same(v["value"], real, facts[k].get("unit")):
            out.append(f"the text reads {k} as {v['value']} ('{v.get('quote', '')}'), but the fact is {real}")
    for r in reply.get("relations") or []:
        try:
            c = prose.parse_claim(r)
        except ValueError:
            continue
        if any(k not in facts for k in prose.claim_keys(c) if not k.startswith("code:")):
            continue
        h = prose.holds(root, facts, c)
        if h is not True:
            out.append(f"the text implies {r}, which is false: {h}")
    return out


def path_of(root, doc):
    return os.path.join(root, ".framer", "docs", "review", doc + ".json")


def load(root, doc):
    try:
        with open(path_of(root, doc), encoding="utf-8") as f:
            return json.load(f).get("records") or {}
    except (OSError, ValueError):
        return None


def review(root, doc):
    """Review every live record of a doc whose text changed since its last review. Returns (reviewed, disputed)."""
    facts = factlib.load(root)
    old = load(root, doc) or {}
    todo, keep = [], {}
    for rec in prose.load(root, doc):
        if rec.get("cut"):
            continue
        h = digest(text_of(root, facts, rec))
        if rec["id"] in old and old[rec["id"]].get("hash") == h:
            keep[rec["id"]] = old[rec["id"]]
        else:
            todo.append((rec, h))
    if todo:
        replies = {r.get("id"): r for r in run_model(prompt_for(root, facts, [rec for rec, _ in todo]))}
        for rec, h in todo:
            reply = replies.get(rec["id"])
            if reply is None:
                keep[rec["id"]] = {"hash": h, "problems": ["the reviewer returned nothing for it. Run the review again"]}
                continue
            keep[rec["id"]] = {"hash": h, "problems": check(root, facts, rec, reply),
                               "read": {"values": reply.get("values") or [], "relations": reply.get("relations") or []}}
    path = path_of(root, doc)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        json.dump({"doc": doc, "records": keep}, f, indent=1, ensure_ascii=False)
        f.write("\n")
    os.replace(path + ".tmp", path)
    return len(todo), sum(1 for v in keep.values() if v.get("problems"))


def problems(root, doc, facts=None):
    """Each record's review problems as (id, line). None reviewed yet means no review lines. Once a doc has
    been reviewed, a record whose text changed since needs its review again."""
    rv = load(root, doc)
    if rv is None:
        return []
    facts = facts if facts is not None else factlib.load(root)
    out = []
    for rec in prose.load(root, doc):
        if rec.get("cut"):
            continue
        got = rv.get(rec["id"])
        if not got or got.get("hash") != digest(text_of(root, facts, rec)):
            out.append((rec["id"], f"not reviewed since its text changed. Run framer.sh prose review {doc}"))
            continue
        out += [(rec["id"], "Disputed: " + p) for p in got.get("problems") or []]
    return out
