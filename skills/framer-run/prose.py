#!/usr/bin/env python3
"""Prose records for RECON, BUILD and PRESENT: written against facts, stale when they change.

usage: prose.py write ROOT DOC --id ID --slot SLOT --text TEXT [--claim CLAIM]... [--rests KEY]...
                [--order N] [--field NAME=VALUE]...     a field show= or code=PATH#La-Lb rests on those lines
       prose.py cut ROOT DOC --id ID --slot SLOT       a record the docs budget cut, said so on the page
       prose.py drop ROOT DOC --id ID
       prose.py check ROOT DOC                         print each stale, false or broken record
       prose.py todo ROOT DOC                          what's left: empty slots, with what to write, then check's lines
       prose.py review ROOT DOC                        a model reads each record's numbers back to fact keys, a script checks them
       prose.py show ROOT DOC                          each record rendered, with its state

testFramer-y7n [frank 2026-12-07]. The docs agent writes every sentence a
script can't, and writes it here, never into the markdown. A record is

    {"id": "present.added.why", "slot": "What the harness added/why",
     "text": "The harness adds {gain.lines.delta} lines. Most of it is {gain.module.android_handler.label}.",
     "rests_on": {"gain.lines.delta": 115, "gain.module.android_handler.gain": 87, ...},
     "claims": [{"kind": "most", "a": "gain.module.android_handler.gain", "of": "gain.lines.delta"}],
     "at": "2026-12-07T04:41:00Z"}

{key} in text renders the fact's current value, {key.label} its label.
write fills rests_on itself from facts.json, from every {key} in the text,
every key a claim names and each --rests key, so no record holds a value
nobody read. A record is stale once a rests_on value differs from the
current fact, and false once a claim fails on current facts.

Text rules, checked on write and on check:
  1. No number typed in the text, as digits or as a word from two up.
     Numbers come only through {key}. Inside `code`, a link target, or an
     entry id like doc-4 they're fine.
  2. A fact's subject, label or alias (a file name, or "CLI" for an entry
     point) in plain text needs that fact in rests_on.
  3. A slot the layout marks about data needs a claim (docs_layout.py).
  4. A comparison or a whole-set word (most, only, every, none, more
     than) needs a claim. Run 12's agent wrote "the most of any test" with
     nothing behind it.

Claims: most A of T, largest A among B,C, zero A, nonzero A, gt A than B,
eq A to B, sum A,B,C to T, range A (A.lo differs from A.hi), and code PATH#La-Lb, which
cites lines of a file so the record goes stale when they change.
"""
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import facts as factlib  # noqa: E402

# REPORT is the export's front page, rendered to HTML by report.py (testFramer-1mq.4).
DOCS = ("RECON", "BUILD", "PRESENT", "REPORT")
PROSE_FIELDS = ("name", "question", "short", "gap", "note", "term", "fact")
CODE_FIELDS = ("show", "code")
REF = re.compile(r"\{([^{}\s]+)\}")


def path_of(root, doc):
    return os.path.join(root, ".framer", "docs", "prose", doc + ".json")


def load(root, doc):
    try:
        with open(path_of(root, doc), encoding="utf-8") as f:
            data = json.load(f)
        return data.get("records") or []
    except (OSError, ValueError):
        return []


def save(root, doc, records):
    path = path_of(root, doc)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump({"doc": doc, "records": records}, f, indent=1, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, path)


# --- facts, including code lines read on demand ---

def code_value(root, key):
    """code:PATH#La-Lb, a hash of those lines, or None when the file or lines are gone."""
    m = re.match(r"^code:(.+?)#L(\d+)(?:-L?(\d+))?$", key)
    if not m:
        return None
    path = os.path.normpath(os.path.join(root, m.group(1)))
    if not path.startswith(os.path.abspath(root)):
        return None
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        return None
    a, b = int(m.group(2)), int(m.group(3) or m.group(2))
    if a < 1 or b > len(lines) or b < a:
        return None
    return hashlib.sha1("\n".join(lines[a - 1:b]).encode()).hexdigest()[:12]


def value(root, facts, key):
    """(found, value) for a key: a fact, a fact's label, or a code range."""
    if key.startswith("code:"):
        v = code_value(root, key)
        return v is not None, v
    if key in facts:
        return True, facts[key].get("value")
    if key.endswith(".label") and key[:-6] in facts:
        f = facts[key[:-6]]
        return True, f.get("label") or f.get("subject") or key[:-6]
    return False, None


def fmt(f, v):
    if v is None:
        return "not measured"
    unit = (f or {}).get("unit")
    if isinstance(v, float) and v.is_integer() and unit != "%":
        v = int(v)
    if unit == "%":
        return f"{v}%"
    if isinstance(v, bool):
        return "yes" if v else "no"
    if isinstance(v, (list, dict)):
        return str(len(v))
    return str(v)


def render_text(root, facts, text):
    def sub(m):
        key = m.group(1)
        found, v = value(root, facts, key)
        if not found:
            return f"{{{key}: no such fact}}"
        if key.endswith(".label") or key.startswith("code:"):
            return str(v)
        return fmt(facts.get(key), v)
    return REF.sub(sub, text)


# --- claims ---

def parse_claim(s):
    w = s.split()
    try:
        if w[0] == "most" and w[2] == "of" and len(w) == 4:
            return {"kind": "most", "a": w[1], "of": w[3]}
        if w[0] == "largest" and w[2] == "among" and len(w) == 4:
            return {"kind": "largest", "a": w[1], "among": w[3].split(",")}
        if w[0] in ("zero", "nonzero", "range") and len(w) == 2:
            return {"kind": w[0], "a": w[1]}
        if w[0] == "gt" and w[2] == "than" and len(w) == 4:
            return {"kind": "gt", "a": w[1], "b": w[3]}
        if w[0] == "eq" and w[2] == "to" and len(w) == 4:
            return {"kind": "eq", "a": w[1], "b": w[3]}
        if w[0] == "sum" and w[2] == "to" and len(w) == 4:
            return {"kind": "sum", "a": w[1].split(",")[0], "parts": w[1].split(","), "to": w[3]}
        if w[0] == "code" and len(w) == 2:
            return {"kind": "code", "a": "code:" + w[1].removeprefix("code:")}
    except IndexError:
        pass
    raise ValueError(f"can't read claim {s!r}. Kinds: most A of T, largest A among B,C, zero A, nonzero A, "
                     "gt A than B, eq A to B, sum A,B,C to T, range A, code PATH#La-Lb")


def claim_keys(c):
    k = c["kind"]
    if k == "most":
        return [c["a"], c["of"]]
    if k == "largest":
        return [c["a"]] + list(c["among"])
    if k in ("gt", "eq"):
        return [c["a"], c["b"]]
    if k == "sum":
        return list(c["parts"]) + [c["to"]]
    if k == "range":
        return [c["a"] + ".lo", c["a"] + ".hi"]
    return [c["a"]]


def claim_text(c):
    k = c["kind"]
    return {"most": lambda: f"most {c['a']} of {c.get('of')}",
            "largest": lambda: f"largest {c['a']} among {','.join(c.get('among', []))}",
            "gt": lambda: f"gt {c['a']} than {c.get('b')}", "eq": lambda: f"eq {c['a']} to {c.get('b')}",
            "sum": lambda: f"sum {','.join(c.get('parts', []))} to {c.get('to')}"}.get(
        k, lambda: f"{k} {c['a']}")()


def holds(root, facts, c):
    """True, or the reason the claim fails on current facts."""
    vals = {}
    for key in claim_keys(c):
        found, v = value(root, facts, key)
        if not found or v is None:
            return f"{key} is not measured"
        vals[key] = v
    k = c["kind"]
    if k == "code":
        return True
    nums = {key: v for key, v in vals.items() if isinstance(v, (int, float)) and not isinstance(v, bool)}
    if k not in ("eq",) and len(nums) != len(vals):
        return f"{claim_text(c)} needs numbers"
    a = vals.get(c["a"])
    if k == "most":
        return True if a * 2 > vals[c["of"]] else f"{c['a']} is {a}, not over half of {vals[c['of']]}"
    if k == "largest":
        beat = [b for b in c["among"] if vals[b] >= a]
        return True if not beat else f"{c['a']} is {a}, not above " + ", ".join(f"{b} {vals[b]}" for b in beat)
    if k == "zero":
        return True if a == 0 else f"{c['a']} is {a}, not 0"
    if k == "nonzero":
        return True if a != 0 else f"{c['a']} is 0"
    if k == "gt":
        return True if a > vals[c["b"]] else f"{c['a']} is {a}, not above {vals[c['b']]}"
    if k == "eq":
        return True if a == vals[c["b"]] else f"{c['a']} is {a}, not {vals[c['b']]}"
    if k == "sum":
        got = sum(vals[p] for p in c["parts"])
        return True if got == vals[c["to"]] else f"{' + '.join(str(vals[p]) for p in c['parts'])} is {got}, not {vals[c['to']]}"
    if k == "range":
        lo, hi = vals[c["a"] + ".lo"], vals[c["a"] + ".hi"]
        return True if lo != hi else f"{c['a']} is one value, {lo}"
    return f"unknown claim kind {k}"


# --- text rules ---

WORDS = re.compile(r"\b(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|"
                   r"sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|hundred|thousand|dozens?|half|"
                   r"twice|double)\b", re.I)
NUMBER = re.compile(r"(?<![\w.+-])[+-]?\d+(?:,\d{3})*(?:\.\d+)?%?(?![\w-])")


def plain_parts(text):
    """The text with {refs}, `code`, link targets and entry ids blanked out."""
    t = REF.sub(" ", text)
    t = re.sub(r"`[^`]*`", " ", t)
    t = re.sub(r"\]\([^)]*\)", "] ", t)
    t = re.sub(r"\b[A-Za-z]+(?:-[A-Za-z]+)*-\d+\b", " ", t)
    t = re.sub(r"\bT\+\d+\b", " ", t)
    return t


def names_of(f):
    out = []
    subj = f.get("subject")
    if subj and "::" in subj:
        out.append(subj.rsplit("::", 1)[1])
    elif subj:
        base = os.path.basename(subj)
        out += [base, os.path.splitext(base)[0]]
    lab = (f.get("label") or "").strip("`")
    if lab and lab not in out:
        out.append(lab)
    out += list(f.get("alias") or [])
    return [n for n in out if len(n) > 2]


def rule_problems(root, facts, rec):
    """Text rules over the text and every prose field of the record."""
    out = []
    for field in ("text",) + PROSE_FIELDS:
        if rec.get(field):
            out += [p if field == "text" else f"{field}: {p}" for p in text_problems(root, facts, rec, rec[field])]
    return out


def text_problems(root, facts, rec, text):
    out = []
    for m in REF.finditer(text):
        key = m.group(1)
        if not value(root, facts, key)[0]:
            out.append(f"{{{key}}} names no fact")
        elif key not in rec.get("rests_on", {}) and key.removesuffix(".label") not in rec.get("rests_on", {}):
            out.append(f"{{{key}}} is not in rests_on")
    plain = plain_parts(text)
    for m in NUMBER.finditer(plain):
        out.append(f"the number {m.group(0)!r} is typed. Cite the fact as {{key}}")
    for m in WORDS.finditer(plain):
        out.append(f"the count {m.group(0)!r} is typed as a word. Cite the fact as {{key}}")
    rests = set(rec.get("rests_on", {}))
    cited = {facts[k].get("subject") for k in rests if k in facts}
    seen = set()
    raw = re.sub(r"`[^`]*`", lambda m: m.group(0).strip("`"), REF.sub(" ", text))
    for key, f in facts.items():
        subj = f.get("subject")
        if not subj or subj in cited or subj in seen:
            continue
        for n in names_of(f):
            if re.search(r"(?<![\w.])" + re.escape(n) + r"(?![\w])", raw):
                seen.add(subj)
                out.append(f"{n!r} names {subj}, but no fact about it is in rests_on. Cite one, as --rests {key}")
                break
    return out


# --- state ---

SUPERLATIVE = re.compile(r"\b(?:most|least|largest|biggest|smallest|highest|lowest|fewest|more than|less than|"
                         r"fewer than|only|every|all|none|no other|never|always)\b", re.I)


def claim_problems(rec):
    """A comparison or a whole-set word in the text needs a claim the facts can hold it to."""
    if rec.get("cut") or rec.get("claims"):
        return []
    for field in ("text",) + PROSE_FIELDS:
        m = SUPERLATIVE.search(plain_parts(rec.get(field) or ""))
        if m:
            return [f"'{m.group(0)}' compares or covers a whole set, so add a --claim that holds it "
                    "(most, largest, zero, nonzero, gt, eq), or drop the word"]
    return []


def state(root, facts, rec):
    """(stale keys as (key, was, now), failed claims as reasons, rule problems)."""
    stale = []
    for key, was in (rec.get("rests_on") or {}).items():
        found, now = value(root, facts, key)
        if not found:
            stale.append((key, was, "gone"))
        elif now != was:
            stale.append((key, was, now))
    false = []
    for c in rec.get("claims") or []:
        h = holds(root, facts, c)
        if h is not True:
            false.append(f"{claim_text(c)}: {h}")
    return stale, false, ([] if rec.get("cut") else rule_problems(root, facts, rec) + claim_problems(rec)
                          + parts_problems(root, facts, rec))


# A total and the fact keys of its parts. A sentence that names two or more
# parts must account for the whole: demo-qs-2's said +16 lines were +12 and +2,
# and the other 2 sat in a file it never named (cold-read panel 2).
PARTS = [("gain.lines.delta", re.compile(r"^gain\.module\.[^.]+\.gain$"), "gain.other_files.gain")]


def parts_problems(root, facts, rec):
    """A record that cites two or more parts of a total, and neither the rest nor a sum claim, fails.

    So does a code or show cite of a markdown file's line 1, a title, as
    evidence: run demo-qs-2's PRESENT cited harness/README.md:1 for the
    spend stop and the line gain, which it doesn't hold."""
    if rec.get("cut"):
        return []
    out = []
    for field in CODE_FIELDS:
        v = rec.get(field) or ""
        if re.match(r"^.+\.(?:md|rst|txt)#L1$", v):
            out.append(f"{field}: cites {v}, a title line that holds none of the facts. Cite the lines that hold "
                       "them, or leave the field out")
    cited = set(REF.findall(rec.get("text") or ""))
    summed = {p for c in rec.get("claims") or [] if c.get("kind") == "sum" for p in c.get("parts", [])}
    for total, part, rest in PARTS:
        mine = sorted(k for k in cited if part.match(k))
        if len(mine) < 2 or rest in cited or set(mine) <= summed:
            continue
        vals = [value(root, facts, k)[1] for k in mine + [total]]
        if any(not isinstance(v, (int, float)) or isinstance(v, bool) for v in vals) or sum(vals[:-1]) == vals[-1]:
            continue
        out.append(f"names {' + '.join(str(v) for v in vals[:-1])} of {total} {vals[-1]}, so name the rest "
                   f"({{{rest}}}) or add a --claim sum that holds it")
    return out


def short(v):
    s = json.dumps(v, ensure_ascii=False) if not isinstance(v, str) else v
    return s if len(s) <= 40 else s[:37] + "..."


def marker(stale, false):
    parts = []
    if stale:
        parts.append("Stale: " + ", ".join(f"{k} was {short(w)}, now {short(n)}" for k, w, n in stale) + ".")
    if false:
        parts.append("False: " + ", ".join(false) + ".")
    return " ".join(parts) + (" Rewrite queued." if parts else "")


# --- commands ---

def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def cmd_write(root, doc, opts, cut=False):
    facts = factlib.load(root)
    if not facts:
        print("prose.py: no .framer/docs/facts.json. Run facts.py ROOT first.", file=sys.stderr)
        return 2
    rec = {"id": opts["id"], "slot": opts["slot"]}
    if opts.get("order") is not None:
        rec["order"] = int(opts["order"])
    extra = []
    for kv in opts.get("field", []):
        k, _, v = kv.partition("=")
        rec[k] = v
        # A cited code line or test is a fact the record rests on too.
        if k in CODE_FIELDS and re.match(r"^.+#L\d+(-L?\d+)?$", v):
            extra.append("code:" + v)
        if k == "test":
            extra += [f"test.{v}.driver", f"test.{v}.oracle"]
        if k == "bead" and f"brief.{v}.oracle" in facts:
            extra.append(f"brief.{v}.oracle")
        if k in PROSE_FIELDS:
            extra += [m.group(1) for m in REF.finditer(v)]
    if cut:
        rec.update({"cut": True, "text": "", "rests_on": {}, "claims": [], "at": now()})
    else:
        rec["text"] = opts["text"]
        try:
            rec["claims"] = [parse_claim(c) for c in opts.get("claim", [])]
        except ValueError as e:
            print(f"prose.py: {e}", file=sys.stderr)
            return 1
        keys = [m.group(1) for m in REF.finditer(rec["text"])] + list(opts.get("rests", [])) + extra
        for c in rec["claims"]:
            keys += claim_keys(c)
        rests = {}
        for key in keys:
            base = key.removesuffix(".label") if key.endswith(".label") and key not in facts else key
            found, v = value(root, facts, base)
            if not found:
                print(f"prose.py: {key} names no fact", file=sys.stderr)
                return 1
            rests[base] = v
        rec["rests_on"] = rests
        rec["at"] = now()
        _, false, problems = state(root, facts, rec)
        if false or problems:
            for p in false:
                print(f"prose.py: {opts['id']}: false now: {p}", file=sys.stderr)
            for p in problems:
                print(f"prose.py: {opts['id']}: {p}", file=sys.stderr)
            return 1
    records = [r for r in load(root, doc) if r["id"] != rec["id"]]
    records.append(rec)
    save(root, doc, records)
    rerender(root, doc)
    print(f"prose.py: {doc} {rec['id']} written: " + (render_text(root, facts, rec["text"]) if not cut else "cut"))
    return 0


def rerender(root, doc):
    """A doc with a layout shows each record as soon as it's written."""
    here = os.path.dirname(os.path.abspath(__file__))
    if os.path.isfile(os.path.join(here, "layouts", doc + ".json")) and \
            os.path.isfile(os.path.join(root, ".framer", doc + ".md")):
        import docs_layout
        docs_layout.write(root, doc)


def cmd_todo(root, doc):
    """What the docs agent has left: empty slots with what to write, then stale, false or broken records."""
    import docs_layout
    out = [f"{doc} slot '{sid}': {msg}" for sid, msg in docs_layout.layout_problems(root, doc)]
    out += [f"{doc} prose {rid}: {p}" for rid, p in problems(root, doc)]
    for line in out:
        print(line)
    return 1 if out else 0


def cmd_drop(root, doc, rid):
    records = load(root, doc)
    keep = [r for r in records if r["id"] != rid]
    save(root, doc, keep)
    rerender(root, doc)
    print(f"prose.py: {doc} {rid} " + ("dropped" if len(keep) < len(records) else "not found"))
    return 0


def problems(root, doc, facts=None):
    """Each record's problems as (id, line), the reviewer's disputes included (review.py)."""
    facts = facts if facts is not None else factlib.load(root)
    out = []
    for rec in load(root, doc):
        stale, false, rules = state(root, facts, rec)
        if stale or false:
            out.append((rec["id"], marker(stale, false)))
        for p in rules:
            out.append((rec["id"], p))
    import review
    out += review.problems(root, doc, facts)
    return out


def cmd_review(root, doc):
    import review
    try:
        n, bad = review.review(root, doc)
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as e:
        print(f"prose.py: review failed: {e}", file=sys.stderr)
        return 2
    rerender(root, doc)
    print(f"prose.py: {doc}: reviewed {n} record{'s' if n != 1 else ''}, {bad} disputed")
    for rid, p in review.problems(root, doc):
        print(f"{doc} prose {rid}: {p}")
    return 1 if bad else 0


def cmd_check(root, doc):
    out = problems(root, doc)
    for rid, p in out:
        print(f"{doc} prose {rid}: {p}")
    return 1 if out else 0


def cmd_show(root, doc):
    facts = factlib.load(root)
    for rec in sorted(load(root, doc), key=lambda r: (r.get("slot", ""), r.get("order", 0))):
        stale, false, rules = state(root, facts, rec)
        tag = "stale" if stale else ("false" if false else ("broken" if rules else "ok"))
        print(f"[{tag}] {rec['id']} ({rec['slot']}): " + (render_text(root, facts, rec.get("text", "")) or "cut"))
    return 0


def parse(argv):
    opts = {"claim": [], "rests": [], "field": []}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a.startswith("--") and i + 1 < len(argv):
            k = a[2:]
            if k in ("claim", "rests", "field"):
                opts[k].append(argv[i + 1])
            else:
                opts[k] = argv[i + 1]
            i += 2
        else:
            raise ValueError(f"unknown argument {a!r}")
    return opts


def main():
    a = sys.argv[1:]
    if len(a) < 3 or a[0] not in ("write", "cut", "drop", "check", "show", "todo", "review") or a[2] not in DOCS \
            or not os.path.isabs(a[1]):
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        sys.exit(2)
    cmd, root, doc = a[0], a[1], a[2]
    try:
        opts = parse(a[3:])
    except ValueError as e:
        print(f"prose.py: {e}", file=sys.stderr)
        sys.exit(2)
    if cmd in ("write", "cut", "drop") and "id" not in opts:
        print("prose.py: --id is required", file=sys.stderr)
        sys.exit(2)
    if cmd in ("write", "cut") and "slot" not in opts:
        print("prose.py: --slot is required", file=sys.stderr)
        sys.exit(2)
    if cmd == "write" and "text" not in opts:
        print("prose.py: --text is required", file=sys.stderr)
        sys.exit(2)
    sys.exit({"write": lambda: cmd_write(root, doc, opts), "cut": lambda: cmd_write(root, doc, opts, cut=True),
              "drop": lambda: cmd_drop(root, doc, opts["id"]), "check": lambda: cmd_check(root, doc),
              "show": lambda: cmd_show(root, doc), "todo": lambda: cmd_todo(root, doc), "review": lambda: cmd_review(root, doc)}[cmd]())


if __name__ == "__main__":
    main()
