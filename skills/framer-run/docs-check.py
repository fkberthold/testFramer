"""Check .framer/RECON.md, BUILD.md or PRESENT.md against the rules in docs.md.

usage: python3 docs-check.py <.framer dir> <RECON|BUILD|PRESENT> ...

Prints one "<DOC>.md:<line>: <problem>" per problem and exits 1 when it
printed any. RECON also checks picks.md's open picks and report.md's DECIDE
lines, and prints their problems as "picks.md:<line>" or "report.md:<line>". Exit 2 means it couldn't run. The section order and table
columns come from <.framer dir>/templates/<DOC>.md. Bead ids come from bd
when it answers, else from plan.json and briefs/.
"""
import json
import os
import re
import subprocess
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import coderefs  # noqa: E402

STATUS = {
    "done", "passed", "failed", "red", "fixed", "found", "decide", "risk", "pending",
    "planned", "picked", "stake", "in cut", "not cut", "skipped", "dropped",
    "accepted", "reworked", "open", "answer", "say", "must", "ignore", "default", "unknown",
    "reserve", "unfinished", "unread", "read", "tested",
}
CONFIDENCE = ("high", "medium", "low", "none")
INTENT_KINDS = ("spec", "characterization", "intent pick")
INTENT_SECTION = "What does the stakeholder mean?"
FAIL_WORDS = r"(?:failed|failures?|failing|errors?|errored|skipped|skips?|deselected|conflicts?)"
# A number after a colon is a line or a time, as in "utils.py:88 skip the
# empty check", never a count (testFramer-own.252).
COUNT_RE = re.compile(r"(?<![\w.,/%+=:-])(\d+) (?!(?:s|ms|min|minutes?|seconds?) )(?:[A-Za-z][\w-]* ){0,2}?"
                      + FAIL_WORDS + r"\b")
ITEM_RE = re.compile(r"^[A-Za-z`'\"(][^,:;|]*?\s(\d+)\s*$")
LINK_RE = re.compile(r"\[([^\]]*)\]\(([^)\s]+)\)")
GLANCE_MAX = 12

problems = []


def report(doc, line, msg):
    problems.append(f"{doc}.md:{line}: {msg}")


def strip_inline(text):
    """Markdown inline text as the viewer shows it."""
    text = LINK_RE.sub(lambda m: m.group(1), text)
    text = re.sub(r"`([^`]*)`", r"\1", text)
    return text.replace("**", "").replace("__", "")


def norm(text):
    return re.sub(r"\s+", " ", strip_inline(text)).strip().lower()


def slug(text):
    t = strip_inline(text).strip().lower()
    return re.sub(r"[^A-Za-z0-9_\- ]+", "", t).replace(" ", "-")


def cells(line):
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|"):
        s = s[:-1]
    return [c.strip() for c in re.split(r"(?<!\\)\|", s)]


class Doc:
    """A markdown file cut into headings, tables with their notes, and prose."""

    def __init__(self, path):
        with open(path, encoding="utf-8") as f:
            self.lines = f.read().split("\n")
        self.headings = []  # (line no, level, text)
        self.tables = []    # dict(line, section, header, rows=[(line no, cells)], notes)
        self.code = set()   # line numbers inside fences
        self.prose = []     # (line no, text) outside fences
        self.h1 = None
        section = ""
        fence = False
        lines = self.lines
        i = 0
        while i < len(lines):
            line = lines[i]
            n = i + 1
            if re.match(r"^ *```", line):
                fence = not fence
                self.code.add(n)
                i += 1
                continue
            if fence:
                self.code.add(n)
                i += 1
                continue
            if line.startswith("<!--"):
                while i < len(lines) and "-->" not in lines[i]:
                    self.code.add(i + 1)
                    i += 1
                self.code.add(i + 1)
                i += 1
                continue
            m = re.match(r"^(#{1,6}) (.*)$", line)
            if m:
                level = len(m.group(1))
                self.headings.append((n, level, m.group(2).strip()))
                if level == 1 and self.h1 is None:
                    self.h1 = (n, m.group(2).strip())
                if level == 2:
                    section = m.group(2).strip()
                self.prose.append((n, line))
                i += 1
                continue
            if line.startswith("|") and i + 1 < len(lines) and re.match(r"^\|[\s:|-]+\|?\s*$", lines[i + 1]):
                t = {"line": n, "section": section, "header": cells(line), "rows": [], "notes": []}
                j = i + 2
                while j < len(lines) and lines[j].startswith("|"):
                    t["rows"].append((j + 1, cells(lines[j])))
                    self.prose.append((j + 1, lines[j]))
                    j += 1
                k = j
                while k < len(lines) and lines[k].strip() == "":
                    k += 1
                if k < len(lines) and lines[k].startswith("- "):
                    j = k
                    while j < len(lines):
                        l = lines[j]
                        if l.startswith("- "):
                            t["notes"].append([j + 1, l[2:]])
                        elif l.startswith("  ") or l.strip() == "":
                            if re.match(r"^ *```", l):
                                fence = not fence
                            if t["notes"]:
                                t["notes"][-1][1] += "\n" + l
                        else:
                            break
                        if l.strip() and not re.match(r"^ *```", l) and not fence:
                            self.prose.append((j + 1, l))
                        else:
                            self.code.add(j + 1)
                        j += 1
                    fence = False
                t["end"] = j
                self.tables.append(t)
                i = j
                continue
            self.prose.append((n, line))
            i += 1

    def sections(self):
        return [(n, t) for n, lv, t in self.headings if lv == 2]

    def slugs(self):
        return {slug(t) for n, lv, t in self.headings if lv in (2, 3, 4)}


def note_label(text):
    m = re.match(r"^\*\*(.+?):\*\*\s*(.*)$", text, re.S) or re.match(r"^\*\*(.+?)\*\*:\s*(.*)$", text, re.S)
    if not m:
        return None, text
    return m.group(1), m.group(2)


def nested_list(text):
    """True when a note holds an indented list item outside a fenced block."""
    fence = False
    for line in text.split("\n")[1:]:
        if re.match(r"^ *```", line):
            fence = not fence
        elif not fence and re.match(r"^ +(?:[-*+]|\d+[.)]) ", line):
            return True
    return False


def key_col(header):
    for i, h in enumerate(header):
        if h.strip().lower() != "status":
            return i
    return 0


# ---- checks ----

def check_order(name, doc, tmpl):
    want = [t for n, t in tmpl.sections()]
    got = doc.sections()
    if [t for n, t in got] != want:
        for idx, w in enumerate(want):
            if idx >= len(got):
                report(name, len(doc.lines), f"section '{w}' is missing, the template's order is: {', '.join(want)}")
                break
            if got[idx][1] != w:
                report(name, got[idx][0], f"section '{got[idx][1]}' where the template has '{w}'")
                break
        else:
            report(name, got[len(want)][0], f"section '{got[len(want)][1]}' isn't in the template")
    if doc.h1 is None:
        report(name, 1, "no # title")
    elif tmpl.h1:
        prefix = tmpl.h1[1].split(":")[0]
        if not doc.h1[1].startswith(prefix + ":"):
            report(name, doc.h1[0], f"title should start '{prefix}:'")


def check_tables(name, doc, tmpl):
    allowed = {}
    for t in tmpl.tables:
        allowed.setdefault(t["section"], []).append(t["header"])
    glance = [t for t in doc.tables if t["section"] == ""]
    if not glance or glance[0]["line"] > (doc.sections()[0][0] if doc.sections() else 10 ** 9):
        report(name, doc.h1[0] if doc.h1 else 1, "no at-a-glance table under the title")
    elif len(glance[0]["rows"]) > GLANCE_MAX:
        report(name, glance[0]["line"], f"the at-a-glance table has {len(glance[0]['rows'])} rows, {GLANCE_MAX} at most")
    for t in doc.tables:
        heads = allowed.get(t["section"], [])
        if heads and t["header"] not in heads:
            report(name, t["line"], "columns " + " | ".join(t["header"]) + " aren't the template's: " +
                   " or ".join(" | ".join(h) for h in heads))
        if t["header"] and t["header"][0].lower() == "status":
            for n, row in t["rows"]:
                m = re.match(r"^\*\*([^*]+)\*\*", row[0] if row else "")
                if not m:
                    report(name, n, "status cell isn't a bold word")
                elif m.group(1).strip().lower() not in STATUS:
                    report(name, n, f"status '{m.group(1)}' isn't one of docs.md's words")
        if t["section"] == "Sources":
            continue
        check_notes(name, t)


def check_notes(name, t):
    col = key_col(t["header"])
    by_key, by_cell = {}, {}
    for n, row in t["rows"]:
        for i, c in enumerate(row):
            k = norm(c)
            (by_key if i == col else by_cell).setdefault(k, n)
    noted = set()
    for n, text in t["notes"]:
        label, body = note_label(text)
        if label is None:
            report(name, n, "note doesn't start with the row's key cell in bold plus a colon")
            continue
        k = norm(label)
        row_n = by_key.get(k) or by_cell.get(k)
        if row_n is None:
            report(name, n, f"note '{label}' matches no row of the table at line {t['line']}")
            continue
        noted.add(row_n)
        row = dict(t["rows"])[row_n]
        b = norm(body)
        if b and any(b == norm(c) or (len(b) > 12 and b in norm(c)) for c in row):
            report(name, n, f"note '{label}' restates the row. Say what the row doesn't")
        if not b:
            report(name, n, f"note '{label}' is empty")
        if nested_list(text):
            report(name, n, f"note '{label}' holds a nested list. Put its themes in the note's sentence")
    for n, row in t["rows"]:
        if n not in noted:
            report(name, n, f"row '{strip_inline(row[col]) if col < len(row) else ''}' has no note")


def check_links(name, doc, fdir):
    root = os.path.realpath(os.path.join(fdir, ".."))
    own = doc.slugs()
    for n, line in doc.prose:
        for m in LINK_RE.finditer(re.sub(r"`[^`]*`", "", line)):
            target = m.group(2)
            if re.match(r"^[a-z][a-z0-9+.-]*:", target):
                continue
            path, _, frag = target.partition("#")
            if not path:
                if frag not in own:
                    report(name, n, f"link #{frag} matches no heading here")
                continue
            if explore_frag(target) is not None and os.path.normpath(path) == EXPLORE_PAGE:
                # The viewer ships with the rig and stays out of git. check_explore checks the view.
                continue
            full = os.path.realpath(os.path.join(fdir, path))
            if not (full == root or full.startswith(root + os.sep)):
                report(name, n, f"link {target} leaves the working repo")
                continue
            if not os.path.exists(full):
                report(name, n, f"link {target}: {path} doesn't exist")
                continue
            if os.path.isdir(full):
                report(name, n, f"link {target} is a directory. Link a file in it")
                continue
            if not frag:
                continue
            lm = re.match(r"^L(\d+)(?:-L?(\d+))?$", frag)
            if lm:
                with open(full, "rb") as f:
                    count = f.read().count(b"\n") + 1
                hi = int(lm.group(2) or lm.group(1))
                if int(lm.group(1)) < 1 or hi > count or hi < int(lm.group(1)):
                    report(name, n, f"link {target}: the file has {count - 1} lines")
            elif path.endswith(".md"):
                try:
                    other = Doc(full)
                except (OSError, UnicodeDecodeError):
                    continue
                if frag not in other.slugs():
                    report(name, n, f"link {target}: no heading #{frag} in {path}")


# ---- Explore links (testFramer-own.127) ----

EXPLORE_PAGE = "viewer/index.html"
EXPLORE_VIEWS = ("map", "group", "file", "tests", "test", "stakes", "stake", "code")
CODE_EXT = {"py", "js", "jsx", "ts", "tsx", "mjs", "cjs", "go", "rb", "java", "kt", "rs", "c", "h", "cc", "cpp",
            "cs", "scala", "php", "sh", "swift"}
SUT_TEST = re.compile(r"(^|/)(tests?/|test_[^/]*$|[^/]*_test\.\w+$|[^/]*\.(spec|test)\.\w+$|conftest\.py$)")


class Explore:
    """What an Explore link may name: SUT source files, harness tests and stakes."""

    def __init__(self, fdir):
        self.root = os.path.realpath(os.path.join(fdir, ".."))
        self.files = []
        for dirpath, dirs, names in os.walk(os.path.join(self.root, "sut")):
            dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("node_modules", "__pycache__")]
            for nm in names:
                rel = os.path.relpath(os.path.join(dirpath, nm), self.root)
                if nm.rsplit(".", 1)[-1].lower() in CODE_EXT and not SUT_TEST.search(rel[4:]):
                    self.files.append(rel)
        # Once explore.py writes its tree, a link may name only a file the tree
        # holds. Run bp-pc2's hotspot setup.py had no mutants and no coverage,
        # so Explore had no page for it, and the export check failed RECON's
        # link while this check passed it (testFramer-1mq.5, testFramer-own.272).
        import docs_layout
        held = docs_layout.explore_files(self.root)
        if held is not None:
            self.files = [f for f in self.files if f in held]
        self.tests = set()
        for dirpath, dirs, names in os.walk(os.path.join(self.root, "harness")):
            dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("node_modules", "__pycache__")]
            for nm in names:
                full = os.path.join(dirpath, nm)
                try:
                    with open(full, encoding="utf-8", errors="replace") as f:
                        text = f.read()
                except OSError:
                    continue
                rel = os.path.relpath(full, self.root)
                for m in re.finditer(r"^\s*(?:async\s+)?def (test\w*)|^\s*@test \"([^\"]+)\"|\b(?:it|test)\(\s*['\"]([^'\"]+)['\"]", text, re.M):
                    t = m.group(1) or m.group(2) or m.group(3)
                    self.tests.update({t, rel + "::" + t, rel.removeprefix("harness/") + "::" + t})
        frank = [l for l in (read(os.path.join(fdir, "stakes.md")) or "").split("\n")
                 if l.strip() and not l.lstrip().startswith("#")]
        self.stakes = {"stake-%d" % (i + 1) for i in range(len(frank))}
        self.stakes |= {"area-" + m for m in re.findall(r"^(\d+)\. [^.]+\. ", read(os.path.join(fdir, "recon", "stakes.md")) or "", re.M)}
        self.code = coderefs.Index.load(os.path.join(fdir, "viewer", "explore"))

    def file(self, name):
        """The SUT file a name picks out: a path from the root or from sut/, or a basename only one file has."""
        for cand in (name, "sut/" + name):
            if cand in self.files:
                return cand
        hits = [f for f in self.files if f.endswith("/" + name)]
        return hits[0] if len(hits) == 1 else None

    def target(self, frag):
        """The problem with an #explore/... fragment, or None. Also the (kind, id) it names."""
        parts = [urllib.parse.unquote(p) for p in frag.split("/")]
        view = parts[1] if len(parts) > 1 and parts[1] else "map"
        if view not in EXPLORE_VIEWS:
            return f"no Explore view named {view}", None
        if view == "file" and len(parts) > 2:
            name, rest = [], parts[2:]
            while rest and not (rest[0] in ("before", "after", "test") or re.match(r"^L\d+$", rest[0])):
                name.append(rest.pop(0))
            name = "/".join(name)
            f = self.file(name)
            if not f:
                return f"no SUT file named {name}", None
            for k, r in enumerate(rest):
                if re.match(r"^L\d+$", r):
                    with open(os.path.join(self.root, f), "rb") as fh:
                        count = fh.read().rstrip(b"\n").count(b"\n") + 1
                    if int(r[1:]) > count:
                        return f"{name} has {count} lines", None
                if r == "test" and "/".join(rest[k + 1:]) not in self.tests:
                    return f"no harness test named {'/'.join(rest[k + 1:])}", None
            return None, ("file", f)
        if view == "code":
            # The code view (testFramer-1mq.13) shows what tree.json's code map holds.
            err = self.code.check(frag)
            return (err, None) if err else (None, ("code", self.code.parse(frag)[0]))
        if view == "test" and len(parts) > 2:
            t = "/".join(parts[2:])
            return (None, ("test", t)) if t in self.tests else (f"no harness test named {t}", None)
        if view == "stake" and len(parts) > 2:
            return (None, ("stake", parts[2])) if parts[2] in self.stakes else (f"no {parts[2]} in stakes.md or recon/stakes.md", None)
        return None, (view, "")


def explore_frag(target):
    """The #explore/... fragment of a link to the viewer page, else None."""
    path, _, frag = target.partition("#")
    if os.path.normpath(path) in (EXPLORE_PAGE, "viewer") and re.match(r"^explore(/|$)", frag):
        return frag
    return None


def check_explore(name, doc, fdir):
    ex = Explore(fdir)
    for n, line in doc.prose:
        for m in LINK_RE.finditer(re.sub(r"`[^`\[\]]*`(?!\])", "", line)):
            frag = explore_frag(m.group(2))
            if frag is not None:
                err, _ = ex.target(frag)
                if err:
                    report(name, n, f"link {m.group(2)}: {err}")
    for t in doc.tables:
        if t["section"] == "Sources":
            continue
        for n, row in t["rows"]:
            text = "|".join(row)
            linked = set()
            for m in LINK_RE.finditer(text):
                frag = explore_frag(m.group(2))
                if frag is not None:
                    err, got = ex.target(frag)
                    if got:
                        linked.add(got)
            plain = LINK_RE.sub(lambda m: m.group(1), text)
            for tok in dict.fromkeys(re.findall(r"`([^`]+)`", plain)):
                f = ex.file(tok)
                if f and ("file", f) not in linked:
                    report(name, n, f"row names `{tok}`. Link it to {EXPLORE_PAGE}#explore/file/{tok}")
                elif not f and tok in ex.tests and not any(k == "test" and (i == tok or i.endswith("::" + tok))
                                                           for k, i in linked):
                    report(name, n, f"row names `{tok}`. Link it to {EXPLORE_PAGE}#explore/test/{tok}")
            # A code span quotes the program's words, as in run demo-qs-1's
            # `[XPASS(strict)] char-2 stake 2 real bug`, and can't hold a link
            # (testFramer-own.252).
            for num in dict.fromkeys(re.findall(r"(?<![\w-])stake (\d+)\b", re.sub(r"`[^`]*`", "", plain))):
                sid = "stake-" + num
                if sid in ex.stakes and ("stake", sid) not in linked:
                    report(name, n, f"row names stake {num}. Link it to {EXPLORE_PAGE}#explore/stake/{sid}")


def bead_ids(fdir):
    ids = set()
    root = os.path.join(fdir, "..")
    try:
        out = subprocess.run(["bd", "list", "--all", "--limit", "0", "--json"], cwd=root,
                             capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)
        if out.returncode == 0:
            ids |= {b["id"] for b in json.loads(out.stdout or "[]")}
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    try:
        with open(os.path.join(fdir, "plan.json"), encoding="utf-8") as f:
            ids |= {n["id"] for n in json.load(f).get("nodes", []) if n.get("id")}
    except (OSError, ValueError, AttributeError):
        pass
    if os.path.isdir(os.path.join(fdir, "briefs")):
        ids |= {f[:-3] for f in os.listdir(os.path.join(fdir, "briefs")) if f.endswith(".md")}
    forms = set(ids)
    for i in ids:
        short = i[len("framer-"):] if i.startswith("framer-") else ""
        # A short form without a hyphen, like e2e, is also a layer name.
        if "-" in short:
            forms.add(short)
    return forms


def check_ids(name, doc, ids):
    if not ids:
        return
    pat = re.compile(r"(?<![\w./-])(" + "|".join(sorted(map(re.escape, ids), key=len, reverse=True)) +
                     r")(?![\w-])(?!\.\w)")
    section = ""
    for n, line in doc.prose:
        if line.startswith("## "):
            section = line[3:].strip()
        if section == "Terms":
            continue
        text = re.sub(r"`[^`]*`", lambda m: " " * len(m.group(0)), line)
        text = LINK_RE.sub(lambda m: "[" + m.group(1) + "]" + " " * (len(m.group(2)) + 2), text)
        for m in pat.finditer(text):
            a, b = m.start(), m.end()
            if text[a - 1:a] == "(" and text[b:b + 1] == ")" and a >= 2 and text[a - 2] == " ":
                continue
            report(name, n, f"bare bead id {m.group(1)}. Give a plain name with the id in parentheses")


def groups(text):
    """Sums of each run of 'theme <n>' items, comma separated or one per list line."""
    sums = []
    lists = []
    for seg in re.split(r"[:;|\n]", text):
        run = []
        for part in re.split(r",| and ", seg):
            part = part.strip().rstrip(".")
            m = ITEM_RE.match(part)
            if m:
                run.append(int(m.group(1)))
            else:
                if run:
                    lists.append(run)
                run = []
        if run:
            lists.append(run)
    items = []
    for line in text.split("\n"):
        m = re.match(r"^\s*- ([^:]*?)\s(\d+)\s*(?::.*)?$", line)
        if m and re.match(r"^[A-Za-z`'\"(]", m.group(1)):
            items.append(int(m.group(2)))
        elif items and line.strip():
            lists.append(items)
            items = []
    if items:
        lists.append(items)
    for run in lists:
        sums.extend(runs(run))
    # Any run of consecutive items counts, so one list can theme two counts.
    return sums


def runs(values):
    out = set()
    for i in range(len(values)):
        t = 0
        for v in values[i:]:
            t += v
            out.add(t)
    return out


def check_themes(name, doc):
    units = []  # (line no, text that needs themes, text that may hold them)
    in_table = set()
    for t in doc.tables:
        notes = {}
        col = key_col(t["header"])
        for n, text in t["notes"]:
            label, body = note_label(text)
            if label:
                notes[norm(label)] = body
        for n, row in t["rows"]:
            in_table.add(n)
            key = norm(row[col]) if col < len(row) else ""
            note = notes.get(key, "")
            if not note:
                for c in row:
                    note = notes.get(norm(c), note)
            units.append((n, " | ".join(row[1:]), " | ".join(row[1:]) + "\n" + note))
        in_table.update(range(t["line"], t["end"] + 1))
        for n, text in t["notes"]:
            label, body = note_label(text)
            units.append((n, body, body))
    paras = []
    cur = []
    for idx, line in enumerate(doc.lines):
        n = idx + 1
        if n in doc.code or n in in_table or line.startswith("#") or line.startswith("|"):
            if cur:
                paras.append(cur)
            cur = []
            continue
        if line.strip() == "" and cur and not (idx + 1 < len(doc.lines) and doc.lines[idx + 1].startswith(("- ", "  "))):
            paras.append(cur)
            cur = []
            continue
        cur.append((n, line))
    if cur:
        paras.append(cur)
    for p in paras:
        text = "\n".join(l for n, l in p)
        units.append((p[0][0], text, text))
    for n, need, has in units:
        # A code span or a quoted message is the program's words, not a count the doc claims.
        need = re.sub(r'"[^"\n]{1,300}"', "", re.sub(r"`[^`]*`", "", need))
        for m in COUNT_RE.finditer(strip_inline(need)):
            k = int(m.group(1))
            if k == 0:
                continue
            if k not in groups(strip_inline(has)):
                report(name, n, f"'{m.group(0)}' gives no themes with counts that add up to {k}")


def check_terms(name, doc):
    secs = doc.sections()
    if not secs or secs[-1][1] != "Terms":
        report(name, len(doc.lines), "the last section isn't ## Terms")
        return
    start = secs[-1][0]
    items = [l for l in doc.lines[start:] if l.startswith("- ")]
    if not items:
        report(name, start, "## Terms holds no '- **term:** meaning' item")
    for i, l in enumerate(doc.lines[start:], start + 1):
        if l.startswith("- ") and note_label(l[2:])[0] is None:
            report(name, i, "a Terms item doesn't start with the term in bold plus a colon")


def check_jargon(name, doc, fdir):
    """Rig jargon left on the page with no definition in its Terms (testFramer-1mq.12).

    The list lives in layouts/jargon.json. A word there needs its term in
    the page's Terms list, or plain words instead. A rig token like
    CHECK_STOP needs plain words whatever the Terms say."""
    # Only a doc docs-render wrote from data, as check_prose: its Terms come from terms.json.
    if not os.path.isfile(os.path.join(fdir, "docs", "facts.json")):
        return
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import docs_layout
    text = "\n".join(doc.lines)
    for n, msg in docs_layout.jargon_problems(text, docs_layout.terms_defined(text)):
        report(name, n or 1, msg)


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def check_numbers(name, doc, fdir):
    text = "\n".join(doc.lines)
    if name == "RECON":
        cov = read(os.path.join(fdir, "recon", "coverage.md"))
        m = re.search(r"^MATURITY:\s*(\w+)", cov, re.M)
        if m and not re.search(r"\b" + re.escape(m.group(1)) + r"\b", text, re.I):
            report(name, 1, f"the maturity class '{m.group(1)}' from recon/coverage.md isn't shown")
        mut = read(os.path.join(fdir, "recon", "mutation.md"))
        if re.match(r"STATUS: done", mut):
            m = re.search(r"^LINE:.*?(\d+)/(\d+) killed", mut, re.M)
            if m and f"{m.group(1)}/{m.group(2)}" not in text and f"{m.group(1)} of {m.group(2)}" not in text:
                report(name, 1, f"the mutation result {m.group(1)} of {m.group(2)} killed isn't shown")
        elif mut and not re.search(r"mutation", text, re.I):
            report(name, 1, "the mutation state isn't shown")
        check_suite(name, doc, fdir)
        check_slow(name, doc, fdir)
        return
    check_slow(name, doc, fdir)
    check_reserve(name, doc, fdir)
    if name == "PRESENT":
        check_survivors(name, doc, fdir)
    if os.path.isfile(os.path.join(fdir, "..", "harness", "TRACE.md")) and "../harness/TRACE.md" not in text:
        report(name, 1, "harness/TRACE.md exists, so link it as ../harness/TRACE.md")
    gain = read(os.path.join(fdir, "gain.md"))
    if not gain:
        if name == "PRESENT":
            report(name, 1, "gain.md is missing. Write it before PRESENT.md")
        return
    want = []
    m = re.search(r"([\d.]+)% before, ([\d.]+)% after", gain)
    if m:
        want += [m.group(1) + "%", m.group(2) + "%"]
    m = re.search(r"^\| Harness alone \| .*? \| ([\d.]+%) \|", gain, re.M)
    if m:
        want.append(m.group(1))
    m = re.search(r"^\| All \| \d+ \| \d+, ([\d.]+%) \| \d+, ([\d.]+%) \|", gain, re.M)
    if m:
        want += [m.group(1), m.group(2)]
    for w in want:
        if w not in text:
            report(name, 1, f"{w} from gain.md isn't shown")
    m = re.search(r"^Branches: ([\d.]+%) before, ([\d.]+%) after", gain, re.M)
    for w in (m.groups() if m else ()):
        if w not in text:
            report(name, 1, f"{w} branches from gain.md isn't shown")


RED_COUNT = re.compile(r"\b\d+ of (?:the )?\d+ (?:measured )?(?:harness )?tests? (?:is|are) redundant", re.I)
NO_DATA = re.compile(r"not measured|not run|FAILED", re.I)
AFTER_SCORE = re.compile(r"(?=.*\b(?:mutants?|mutation)\b)(?=.*\bafter\b)(?=.*(?:\d+ of \d+|\d+(?:\.\d+)?%))", re.I)


def check_measured(name, doc, fdir):
    """No summary-doc number may come from missing data (testFramer-own.183).

    Run 10's TRACE had no verdict for any test, and PRESENT still said
    "0 of 23 harness tests are redundant". A redundancy count needs a
    verdict for every test it counts, and a mutation after score needs
    gain.md to have one. Either line passes when it says not measured.
    """
    tsv = read(os.path.join(fdir, "..", "harness", "trace.tsv"))
    rows = tsv.splitlines()
    head = rows[0].split("\t") if rows else []
    if "verdict" in head:
        k = head.index("verdict")
        vs = [(r.split("\t") + [""] * len(head))[k] for r in rows[1:] if r.strip()]
        missing = sum(1 for v in vs if v in ("", "not measured"))
        why = f"{missing} of {len(vs)} tests have no verdict in harness/trace.tsv" if missing else ""
    else:
        why = "harness/trace.tsv is missing" if not tsv else "harness/trace.tsv has no verdict column"
    gain = read(os.path.join(fdir, "gain.md"))
    m = re.search(r"After: (FAILED|not run)", gain)
    after = m.group(0) if m else ""
    for n, l in doc.prose:
        if why and RED_COUNT.search(l) and not NO_DATA.search(l):
            report(name, n, f"states a redundancy count, but {why}. Say not measured")
        if after and AFTER_SCORE.search(l) and not NO_DATA.search(l):
            report(name, n, f"states a mutation after score, but gain.md has none ({after}). Say not measured")


RESERVE_WORDS = {
    # state in reserve.tsv: (what BUILD's row says, what PRESENT's row says)
    "reserve": ("in reserve", "left in reserve"),
    "pulled": ("pulled", "started, not finished"),
    "merged": ("merged", "merged"),
    "started": ("started, not finished", "started, not finished"),
}


def check_reserve(name, doc, fdir):
    """The Reserve section (testFramer-own.84) against reserve.log and reserve.tsv.

    BUILD shows every pull line and the estimate rule. Both docs give each
    reserve bead a row in the Reserve section that says its state, and a
    bead still in reserve gives its reason in the row or its note.
    """
    text = "\n".join(doc.lines)
    if name == "BUILD":
        for line in read(os.path.join(fdir, "reserve.log")).splitlines():
            if line.strip() and line.strip() not in text:
                report(name, 1, f"the reserve pull '{line.strip()}' isn't shown. Copy every line of reserve.log")
    tsv = read(os.path.join(fdir, "reserve.tsv"))
    if not tsv:
        return
    rows = []
    for line in tsv.splitlines():
        if line.startswith("# "):
            if name == "BUILD" and line[2:].strip() not in text:
                report(name, 1, f"the estimate rule from reserve.tsv isn't shown: {line[2:].strip()}")
            continue
        f = line.split("\t")
        if len(f) >= 3 and f[0] != "rank":
            rows.append((f[1], f[2], f[5].strip() if len(f) > 5 else ""))
    tables = [t for t in doc.tables if t["section"] == "Reserve"]
    at = next((n for n, lvl, h in doc.headings if lvl == 2 and h == "Reserve"), 1)
    # facts.py reconciles reserve.tsv with git and reserve.log: a reserve bead
    # merged on main is merged, whatever reserve.tsv last said. Hold the doc
    # to the same reconciled state, so the check and the render agree.
    try:
        with open(os.path.join(fdir, "docs", "facts.json"), encoding="utf-8") as fh:
            fr = (json.load(fh).get("reserve.rows") or {}).get("value")
    except (OSError, ValueError):
        fr = None
    if fr:
        rows = [(r["id"], r["state"], r.get("reason") or "") for r in fr]
    for bid, state, reason in rows:
        forms = {f"({bid})"}
        if bid.startswith("framer-"):
            forms.add(f"({bid[len('framer-'):]})")
        hit = None
        for t in tables:
            for n, row in t["rows"]:
                if any(f in c for c in row for f in forms):
                    notes = [b for _, b in t["notes"] if any(f in b.split("\n")[0] for f in forms)]
                    hit = (n, norm(" ".join(row)), norm(" ".join(notes)))
                    break
            if hit:
                break
        if hit is None:
            report(name, at, f"{bid} from reserve.tsv has no row in the Reserve section")
            continue
        want = RESERVE_WORDS.get(state, (state, state))[0 if name == "BUILD" else 1]
        if want not in hit[1]:
            report(name, hit[0], f"{bid} is {state if state != 'reserve' else 'in reserve'}, so its row says {want}")
        if state == "reserve" and reason and norm(reason) not in hit[1] + " " + hit[2]:
            report(name, hit[0], f"{bid} is in reserve, so its row or note gives the reason: {reason}")


SURVIVOR_STATUS = {
    # state in survivors.tsv: the Status word docs.md gives it
    "test-killed": "done", "killed": "done", "test-survived": "reworked",
    "test-open": "pending", "accepted": "accepted", "left": "open",
}


def check_survivors(name, doc, fdir):
    """PRESENT's Survivors rows against .framer/survivors.tsv (testFramer-own.132).

    The Reserve section shows the count line framer.sh survivors prints, and
    a Survivors row per survivor whose Status is the word docs.md gives its
    state.
    """
    tsv = read(os.path.join(fdir, "survivors.tsv"))
    if not tsv:
        return
    text = "\n".join(doc.lines)
    at = next((n for n, lvl, h in doc.headings if lvl == 2 and h == "Reserve"), 1)
    tables = [t for t in doc.tables if t["section"] == "Reserve" and "Survivor" in t["header"]]
    for line in tsv.splitlines():
        if line.startswith("# "):
            if norm(line[2:]) not in norm(text):
                report(name, at, f"the count line from survivors.tsv isn't shown: {line[2:].strip()}")
            continue
        f = line.split("\t")
        if len(f) < 6 or f[0] == "id":
            continue
        mid, state = f[0], f[5]
        pat = re.compile(r"(?<![\w.])" + re.escape(mid) + r"(?![\w.])")
        hit = next(((n, row) for t in tables for n, row in t["rows"]
                    if pat.search(row[t["header"].index("Survivor")] if len(row) > t["header"].index("Survivor") else "")),
                   None)
        if hit is None:
            report(name, at, f"{mid} from survivors.tsv has no row in the Reserve section's Survivors table")
            continue
        want = SURVIVOR_STATUS.get(state)
        m = re.match(r"^\*\*([^*]+)\*\*", hit[1][0] if hit[1] else "")
        if want and (not m or m.group(1).strip().lower() != want):
            report(name, hit[0], f"{mid} is {state}, so its Status is {want.capitalize()}")


GATE_EVENT = re.compile(r"^## T\+(\d+) (auto|live|stop|read|rework) (\S+)$")


def gate_events(fdir):
    """The events in gate-log.md (testFramer-own.120): (minute, event, id), oldest first."""
    return [m.groups() for m in (GATE_EVENT.match(l) for l in read(os.path.join(fdir, "gate-log.md")).splitlines()) if m]


def check_queue(name, doc, fdir):
    """BUILD's Read queue and PRESENT's gate counts against gate-log.md.

    Each auto merge gets a row in BUILD's Read queue, Unread until a read or
    rework event names it, then Read. Capabilities come first, each Item
    starting Capability:, then tests, each in merge order (.170). PRESENT
    says how many beads merged auto and live, and how many queued tests
    Frank read.
    """
    ev = gate_events(fdir)
    if not ev:
        return
    caps = set(re.findall(r"^## T\+\d+ auto (\S+)\n(?:(?!## ).*\n)*?Kind: capability$",
                          read(os.path.join(fdir, "gate-log.md")), re.M))
    queue = [i for _, e, i in ev if e == "auto"]
    queue = [i for i in queue if i in caps] + [i for i in queue if i not in caps]
    done = {i for _, e, i in ev if e in ("read", "rework")}
    if name == "PRESENT":
        live = sum(1 for _, e, _ in ev if e == "live")
        want = (f"{len(queue)} merged on their checks alone, {live} read by the user before merging, "
                f"{len([i for i in queue if i in done])} of {len(queue)} read since")
        # Docs rendered before testFramer-1mq.14 named the person.
        if want not in norm("\n".join(doc.lines)) and want.replace("the user", "frank") not in norm("\n".join(doc.lines)):
            at = next((n for n, lvl, h in doc.headings if lvl == 2 and h == "Gate reads"), 1)
            report(name, at, f"the gate counts from gate-log.md aren't shown: {want}")
        return
    tables = [t for t in doc.tables if t["section"] == "Read queue"]
    at = next((n for n, lvl, h in doc.headings if lvl == 2 and h == "Read queue"), 1)
    seen = []
    for bid in queue:
        forms = {f"({bid})"}
        if bid.startswith("framer-"):
            forms.add(f"({bid[len('framer-'):]})")
        hit = next(((n, row) for t in tables for n, row in t["rows"] if any(f in c for c in row for f in forms)), None)
        if hit is None:
            report(name, at, f"{bid} from gate-log.md has no row in the Read queue section")
            continue
        seen.append((hit[0], bid))
        want = "read" if bid in done else "unread"
        if norm(hit[1][0]) != want:
            report(name, hit[0], f"{bid} is {want} in gate-log.md, so its row is {want.capitalize()}")
        if bid in caps and len(hit[1]) > 1 and not norm(hit[1][1]).lower().startswith("capability:"):
            report(name, hit[0], f"{bid} is a capability, so its row's Item starts Capability:")
    got = [b for _, b in sorted(seen)]
    if got != [b for b in queue if b in got]:
        report(name, at, "the Read queue rows aren't capabilities first, then tests in merge order: "
               + ", ".join(b for b in queue if b in got))


def check_slow(name, doc, fdir):
    """The background slow run (testFramer-own.111) against recon/slow.md.

    RECON shows the run's state while it runs, then each RESULT word next to
    the test's name. BUILD and PRESENT call a slow test passed only when a
    WRAP line passed it, and otherwise say not run at wrap."""
    slow = read(os.path.join(fdir, "recon", "slow.md"))
    tests = read(os.path.join(fdir, "recon", "tests.md")).split("\n---", 1)[0]
    ids = re.findall(r"^SLOW:\s*([^|]+?)\s*\|", tests, re.M)
    if not ids and not slow:
        return

    def short(test):
        return re.split(r"::|/", test)[-1]

    def lines_naming(test):
        return [l for l in doc.lines if short(test) in l or test in l]

    if name == "RECON":
        if not slow:
            return
        if not re.match(r"STATUS: done", slow):
            if not re.search(r"slow run", "\n".join(doc.lines), re.I):
                report(name, 1, "the slow run's state isn't shown. Say slow run pending, from recon/slow.md")
            return
        for test, word in re.findall(r"^RESULT:\s*([^|]+?)\s*\|\s*(\w+)", slow, re.M):
            if not any(re.search(r"\b" + re.escape(word) + r"\b", l, re.I) for l in lines_naming(test)):
                report(name, 1, f"the slow run's result for {short(test)} isn't shown. Say {word}, from recon/slow.md")
        return
    wrap = dict(re.findall(r"^WRAP:\s*([^|]+?)\s*\|\s*(\w+)", slow, re.M))
    for test in ids:
        word = wrap.get(test)
        want = f"{word} at wrap" if word else "not run at wrap"
        if not any(want in l.lower() for l in lines_naming(test)):
            report(name, 1, f"slow test {short(test)} must read {want}, from recon/slow.md")


def fail_picks(fdir):
    """{test id: (key, pick)} from picks.md's fail- blocks."""
    out = {}
    key = test = pick = None
    for line in read(os.path.join(fdir, "picks.md")).split("\n") + ["## end"]:
        if line.startswith("## "):
            if key and key.startswith("fail-") and test:
                out[test] = (key, pick or "")
            key, test, pick = line[3:].strip(), None, None
        elif line.startswith("Test:"):
            test = line[5:].strip()
        elif line.startswith("Pick:"):
            pick = line[5:].strip()
    return out


def check_suite(name, doc, fdir):
    """The suite's glance row against recon/tests.md's FAILED lines and the fail- picks."""
    tests = read(os.path.join(fdir, "recon", "tests.md")).split("\n---", 1)[0]
    text = "\n".join(doc.lines)
    for test in re.findall(r"^SLOW:\s*([^|]+?)\s*\|", tests, re.M):
        short = re.split(r"::|/", test)[-1]
        if short not in text and test not in text:
            report(name, 1, f"slow test {short} isn't named. Say it's deselected, with its time")
    left = re.findall(r"^FAILED:\s*([^|]+?)\s*\|\s*([\w-]+)", tests, re.M)
    if not left:
        return
    picks = fail_picks(fdir)
    classes = set()
    for test, cls in left:
        key, pick = picks.get(test, (None, ""))
        if pick.lower().startswith("deselect"):
            continue
        classes.add(cls.lower())
        if not pick:
            named = key if key else test
            if named not in text and test not in text:
                report(name, 1, f"the open pick {named} isn't named. Say which failures are still open")
    glance = [t for t in doc.tables if t["section"] == ""]
    if not glance:
        return
    want = "Failed" if "real" in classes else "Risk" if classes else None
    for n, row in glance[0]["rows"]:
        if not any("recon/tests.md" in c for c in row):
            continue
        m = re.match(r"^\*\*([^*]+)\*\*", row[0])
        got = m.group(1).strip() if m else ""
        label = strip_inline(row[1]) if len(row) > 1 else ""
        if want == "Risk" and got != "Risk":
            report(name, n, f"row '{label}' says {got}, but every failure left is sut-config. Use Risk")
        elif want == "Failed" and got != "Failed":
            report(name, n, f"row '{label}' says {got}, but a real failure is left. Use Failed")
        elif want is None and got in ("Failed", "Risk"):
            report(name, n, f"row '{label}' says {got}, but no failure is left open")


def pick_blocks(fdir):
    """[(line no, key, {field: (line no, value)}, [(line no, option, text)])] from picks.md."""
    out = []
    lines = read(os.path.join(fdir, "picks.md")).split("\n")
    cur = None
    for n, line in enumerate(lines, 1):
        if line.startswith("## "):
            cur = (n, line[3:].strip(), {}, [])
            out.append(cur)
            continue
        if cur is None:
            continue
        m = re.match(r"^If ([^\s:]+):\s*(.*)$", line)
        if m:
            cur[3].append((n, m.group(1), m.group(2)))
            continue
        m = re.match(r"^([A-Z][A-Za-z]*):\s?(.*)$", line)
        if m and m.group(1) not in cur[2]:
            cur[2][m.group(1)] = (n, m.group(2).strip())
    return out


def sentences(text):
    return len(re.findall(r"[^.!?]+[.!?](?=\s|$)", text.strip()))


def maturity_class(fdir):
    """The class on recon/coverage.md's MATURITY line, or "" with none.

    Only a mature suite asks the strategy. Any other class makes it a
    default, risk (testFramer-own.147)."""
    head = read(os.path.join(fdir, "recon", "coverage.md")).split("\n---", 1)[0]
    m = re.search(r"^MATURITY:\s*(\w+)", head, re.M)
    return m.group(1) if m else ""


def check_picks(fdir):
    """Every open pick is a decision brief (testFramer-own.112).

    Any open pick offers two or more options, its Rec among them. Each one
    but a fail- pick has Kind, Terms, an If line per option, Why in 2 or 3
    sentences and Unanswered. An intent pick also has Doc, a Code line with
    a path:line, and an Intent line rated high, medium or low, and each If
    line says what tests assert, what a user sees and the risk."""
    found = []
    cls = maturity_class(fdir)
    for at, key, f, ifs in pick_blocks(fdir):
        if "Pick" not in f or f["Pick"][1]:
            continue
        found.append((key, f))

        def say(n, msg):
            problems.append(f"picks.md:{n}: {msg}")
        if key == "strategy" and cls and cls != "mature":
            say(at, f"strategy is open on a {cls} suite. Make it a default, Pick: risk [default], "
                "with the class and its numbers on Why")
        opts = [o.strip() for o in f.get("Options", (at, ""))[1].split(",") if o.strip()]
        if len(opts) < 2:
            say(f.get("Options", (at,))[0], f"{key} offers {len(opts)} option{'' if len(opts) == 1 else 's'}. A pick needs two or more")
        rec = (f.get("Rec", (at, ""))[1].split() or [""])[0]
        if opts and rec not in opts:
            say(f.get("Rec", (at,))[0], f"{key}: Rec {rec or '(none)'} isn't one of its options")
        if key.startswith("fail-"):
            continue
        kind = f.get("Kind", (at, ""))[1]
        if kind not in ("intent", "stakes"):
            say(at, f"{key} has no Kind line, intent or stakes")
        if not f.get("Terms", (0, ""))[1]:
            say(at, f"{key} has no Terms line. Explain each flag, idiom and language term in plain words")
        intent = kind == "intent" or key.startswith("intent-")
        if intent:
            if not f.get("Doc", (0, ""))[1]:
                say(at, f"{key} has no Doc line. Quote the doc's words with a path, or say none found and what was searched")
            if "Code" not in f:
                say(at, f"{key} has no Code line. Quote the code lines with a path:line")
            elif not re.search(r"[\w./-]+:\d+", f["Code"][1]):
                say(f["Code"][0], f"{key}: the Code line quotes no path:line")
            if "Intent" not in f:
                say(at, f"{key} has no Intent line. Rate the evidence high, medium or low and say why")
            elif not re.match(r"^(high|medium|low)\b", f["Intent"][1], re.I):
                say(f["Intent"][0], f"{key}: the Intent line starts with high, medium or low")
        by_opt = {o: (n, t) for n, o, t in ifs}
        for o in opts:
            if o not in by_opt:
                say(at, f"{key} has no If {o}: line. Say what tests assert, what a user sees and the risk")
                continue
            n, t = by_opt[o]
            need = ("assert", "user", "Risk:") if intent else ("Risk:",)
            miss = [w for w in need if w.lower() not in t.lower()]
            if miss:
                say(n, f"{key}: If {o}: says no {', '.join(miss[:-1]) + ' and ' + miss[-1] if len(miss) > 1 else miss[0]}. "
                    "Say what tests assert, what a user sees and the risk")
        if not f.get("Why", (0, ""))[1]:
            say(at, f"{key} has no Why line. Give the reasoning in 2 or 3 sentences")
        else:
            k = sentences(f["Why"][1])
            if not 2 <= k <= 3:
                say(f["Why"][0], f"{key}: the Why line gives {k} sentence{'' if k == 1 else 's'}. Give 2 or 3")
        if not f.get("Unanswered", (0, ""))[1]:
            say(at, f"{key} has no Unanswered line. Say what happens if Frank doesn't answer")
    return found


def check_decide(fdir):
    """A DECIDE line in report.md offers two or more options."""
    for n, line in enumerate(read(os.path.join(fdir, "report.md")).split("\n"), 1):
        m = re.match(r"^DECIDE:\s+(\S+)\s+(.*?)\s*(?:\(rec [^)]*\))?\s*$", line)
        if not m or m.group(1).startswith("+"):
            continue
        opts = [o for o in re.split(r"\s*\|\s*", m.group(2)) if o.strip()]
        if len(opts) < 2:
            problems.append(f"report.md:{n}: DECIDE {m.group(1)} offers {len(opts)} option. Give two or more")


def check_pick_notes(name, doc, found):
    """Each open pick but a fail- pick has a User's answers note naming it,
    holding the doc's quoted words when it has them."""
    notes = [text for t in doc.tables if t["section"] in ("User's answers", "Frank's answers") for n, text in t["notes"]]
    for key, f in found:
        if key.startswith("fail-"):
            continue
        quote = re.search(r'"([^"]+)"', f.get("Doc", (0, ""))[1])
        ok = any(re.search(r"(?<![\w-])" + re.escape(key) + r"(?![\w-])", t) and
                 (not quote or quote.group(1) in t) for t in notes)
        if not ok:
            report(name, 1, f"the open pick {key} has no note in User's answers that names it"
                   f"{' and quotes the doc' if quote else ''}. Put its brief there")


def check_intent(name, doc):
    """The stakeholder section's rows: a confidence and kind word, spec only
    on found intent, characterization only when nothing was found, and a
    link to the source on every row."""
    counts = {k: 0 for k in INTENT_KINDS}
    seen = False
    for t in doc.tables:
        if t["section"] != INTENT_SECTION:
            continue
        h = [c.lower() for c in t["header"]]
        if "confidence" not in h or "kind" not in h:
            continue
        ci, ki = h.index("confidence"), h.index("kind")
        for n, row in t["rows"]:
            label = strip_inline(row[1]) if len(row) > 1 else ""
            conf = (strip_inline(row[ci]).strip().lower().split() or [""])[0] if ci < len(row) else ""
            kind = strip_inline(row[ki]).strip().lower() if ki < len(row) else ""
            seen = True
            if kind in counts:
                counts[kind] += 1
            if conf not in CONFIDENCE:
                report(name, n, f"row '{label}': confidence '{conf}' isn't high, medium, low or none")
            if kind not in INTENT_KINDS:
                report(name, n, f"row '{label}': kind '{kind}' isn't spec, characterization or intent pick")
            if kind == "spec" and conf in ("low", "none"):
                report(name, n, f"row '{label}' is spec on {conf} confidence. Intent found means high or medium, "
                       "else characterization or an intent pick")
            if kind == "characterization" and conf in ("high", "medium"):
                report(name, n, f"row '{label}' is characterization on {conf} confidence. Found intent makes it spec")
            if not LINK_RE.search(row[-1] if row else ""):
                report(name, n, f"row '{label}' cites no source. Link the doc, message, commit or code behind it")
    if not seen:
        return
    # The section's first sentence counts each kind, and the rows must agree.
    at = next((n for n, lv, t in doc.headings if lv == 2 and t == INTENT_SECTION), None)
    para = ""
    for line in doc.lines[at:] if at else []:
        if line.startswith("|") or line.startswith("#"):
            break
        para += " " + line
    for kind, word in (("spec", "spec"), ("characterization", "characterization"), ("intent pick", "intent picks?")):
        m = re.search(r"(\d+) " + word + r"\b", para)
        if m and int(m.group(1)) != counts[kind]:
            k = counts[kind]
            report(name, at, f"the stakeholder section says {m.group(1)} {kind}, and {k} "
                   f"{'row is' if k == 1 else 'rows are'} {kind}")


def check_prose(name, fdir):
    """A doc rendered from a layout: every slot it needs has a record, a data slot's
    record has a claim, and no record is stale, false or breaks a text rule
    (prose.py, testFramer-y7n)."""
    here = os.path.dirname(os.path.abspath(__file__))
    if not os.path.isfile(os.path.join(here, "layouts", name + ".json")):
        return
    sys.path.insert(0, here)
    import docs_layout
    import prose
    root = os.path.dirname(os.path.abspath(fdir))
    # docs-render writes facts.json before it renders. A doc with none wasn't rendered from data.
    if not os.path.isfile(os.path.join(fdir, "docs", "facts.json")):
        return
    rel = f"docs/prose/{name}.json"
    for sid, msg in docs_layout.layout_problems(root, name):
        problems.append(f"{rel}: slot '{sid}': {msg}")
    for rid, msg in prose.problems(root, name):
        problems.append(f"{rel}: {rid}: {msg}")


def check_counts(names, fdir):
    """Each canonical count (canon.py) says its fact's value in every doc named (testFramer-1mq.14).

    Run demo-qs-1's docs gave mutants out of 1607, 1620 and 3074, and tests as
    22, 31, 24 and 17, with nothing saying why. A count with no fact must
    still read the same in each doc. report.py check adds the report page and
    Explore."""
    here = os.path.dirname(os.path.abspath(__file__))
    sys.path.insert(0, here)
    import canon
    try:
        with open(os.path.join(fdir, "docs", "facts.json"), encoding="utf-8") as f:
            facts = json.load(f)
    except (OSError, ValueError):
        facts = {}
    pages = {}
    for name in names:
        text = read(os.path.join(fdir, name + ".md"))
        if text:
            pages[name] = text
    for name, line, msg in canon.check(pages, facts):
        report(name, line, "count: " + msg)


def main(argv):
    if len(argv) < 3:
        print(__doc__.strip().split("\n")[2], file=sys.stderr)
        return 2
    fdir = argv[1].rstrip("/")
    ids = None
    for name in argv[2:]:
        name = name.upper().removesuffix(".MD")
        if name not in ("RECON", "BUILD", "PRESENT"):
            print(f"docs-check: no doc named {name}", file=sys.stderr)
            return 2
        tpath = os.path.join(fdir, "templates", name + ".md")
        if not os.path.isfile(tpath):
            print(f"docs-check: {tpath} is missing", file=sys.stderr)
            return 2
        path = os.path.join(fdir, name + ".md")
        if not os.path.isfile(path):
            report(name, 1, "not written yet")
            continue
        doc, tmpl = Doc(path), Doc(tpath)
        if doc.lines and doc.lines[0].startswith("<!--"):
            report(name, 1, "starts with the template's comment. Drop it")
        for n, l in doc.prose:
            if re.search(r"<(Status|Item|SUT name|n|plain name|bead id|layer|term|note|file|path|gap|module|risk area|source|key)>",
                         re.sub(r"`[^`]*`", "", l)):
                report(name, n, "a template placeholder is left")
        if ids is None:
            ids = bead_ids(fdir)
        check_order(name, doc, tmpl)
        check_tables(name, doc, tmpl)
        check_links(name, doc, fdir)
        check_explore(name, doc, fdir)
        check_ids(name, doc, ids)
        check_themes(name, doc)
        check_terms(name, doc)
        check_jargon(name, doc, fdir)
        check_numbers(name, doc, fdir)
        if name in ("BUILD", "PRESENT"):
            check_queue(name, doc, fdir)
            check_measured(name, doc, fdir)
        check_prose(name, fdir)
        if name == "RECON":
            check_pick_notes(name, doc, check_picks(fdir))
            check_decide(fdir)
            check_intent(name, doc)
    check_counts([n.upper().removesuffix(".MD") for n in argv[2:]], fdir)
    for p in dict.fromkeys(problems):
        print(p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
