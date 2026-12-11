#!/usr/bin/env python3
"""The report page: one self-contained HTML page, the export's front door.

usage: report.py render ROOT OUT.html [REPO_URL]   write the page, links relative to OUT.html
       report.py check ROOT                        empty slots, stale, false or disputed prose, undefined jargon and
                                                   counts that disagree across pages, exit 1 on any

testFramer-1mq.4 [frank 2026-12-08]. The page is built like the docs
(docs-from-data.md). layouts/REPORT.json lists its sections. Each table
here is built from .framer/docs/facts.json, and each sentence a script
can't write is a prose record in .framer/docs/prose/REPORT.json, written
and checked by prose.py, review included. Nobody types the page.

export.py writes it as the export's index.html, with an href function that
copies each linked run file into the export. A number with no fact says
not measured. A stale, false or disputed record shows its marker on the page.

The page has inline CSS and no script, font or image of its own, so it
reads in full offline and with JS off. Its Content-Security-Policy allows
same-origin script only, for the export's guided tour (testFramer-9hl):
export.py adds tour/steps.js and tour/tour.js. Each block carries
data-block, its table name or <section>/<slot>, so a tour stop can point at it.
"""
import html
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import canon  # noqa: E402
import coderefs  # noqa: E402
import docs_layout  # noqa: E402
import prose  # noqa: E402

DOC = "REPORT"
VIEWER = ".framer/viewer/index.html"
# The export splits a facts.json over its size cap into facts.json and this (export.py).
FACTS_LISTS = ".framer/docs/facts-lists.json"


def esc(s):
    return html.escape(str(s), quote=True)


def section_id(name):
    """A section's id from its name: Measured gain is measured-gain, the unnamed first section top."""
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-") or "top"


def src_route(path, frag=""):
    """The viewer's #src route for run file path: '#src/gain.md/L9', or None for a frag it can't carry."""
    m = re.fullmatch(r"#?(?:L(\d+(?:-L?\d+)?))?", frag or "")
    if not m:
        return None
    rel = os.path.relpath(path, ".framer").replace(os.sep, "/")
    return "#src/" + rel + (f"/L{m.group(1)}" if m.group(1) else "")


class Page:
    def __init__(self, root, href, repo=None):
        self.root = root
        self.href = href  # (run path, fragment) -> href, or None when the file can't be linked
        self.repo = repo if repo and re.fullmatch(r"https://[A-Za-z0-9./_-]+", repo) else None
        self.c = docs_layout.Ctx(root, DOC)
        self.f = self.c.facts
        self.lay = docs_layout.layout(DOC)
        self.files, self.tests = {}, set()
        self.code = coderefs.Index()
        try:
            with open(os.path.join(root, ".framer", "viewer", "explore", "tree.json"), encoding="utf-8") as fh:
                tree = json.load(fh)
            for g in (tree.get("project") or {}).get("groups") or []:
                for fl in g.get("files") or []:
                    if fl.get("path"):
                        self.files[fl["path"]] = fl.get("key") or fl["path"]
            self.tests = {str(t.get("key") or t.get("id") or "") for t in tree.get("tests") or []}
            self.code = coderefs.Index(tree)
        except (OSError, ValueError):
            pass

    # --- values ---

    def v(self, key):
        return self.c.v(key)

    def n(self, key):
        """A fact's value as the page shows it, or not measured."""
        return prose.fmt(self.f.get(key), self.v(key))

    def known(self, *keys):
        return all(self.v(k) is not None for k in keys)

    def why(self, *keys):
        """The open watch fault's sentence that broke one of keys' measures, or "" (testFramer-6w8.24)."""
        return docs_layout.fault_why(self.c, *keys)

    def nm(self, *keys):
        """not measured, with the reason when an open watch fault broke the measure."""
        return docs_layout.not_measured(self.c, *keys)

    def why_sub(self, src, *keys):
        """A key-number tile's small line: the fault that left it not measured, then its source."""
        w = self.why(*keys)
        return f"{esc(w[0].upper() + w[1:])}. {src}" if w else src

    # --- links ---

    def a(self, label, path, frag="", raw=False):
        """A link to a run file, or the label alone when the file can't go out.

        A file other than the viewer opens in the viewer's source panel, its
        cited line marked, unless raw. Run demo-qs-2's gain.md#L9 opened as
        plain text at the top, and trace.tsv downloaded."""
        h = self.href(path, frag)
        if h is None:
            return esc(label)
        if not raw and path != VIEWER:
            route = src_route(path, frag)
            v = self.href(VIEWER, route) if route else None
            if v is not None:
                h = v
        return f'<a href="{esc(h)}">{esc(label)}</a>'

    def ext(self, label, url):
        return f'<a href="{esc(url)}">{esc(label)}</a>'

    def viewer(self, label, route):
        return self.a(label, VIEWER, route)

    def code_link(self, ref, label=None, fn=None):
        """path#Ln, or the function fn in path, as Explore's code view (testFramer-1mq.13) when
        Explore has the file's source, else as an Explore file view, else the file itself."""
        m = re.match(r"^(.+?)(?:#L(\d+)(?:-L?(\d+))?)?$", ref or "")
        if not m:
            return "not measured"
        path, line, hi = m.group(1), m.group(2), m.group(3)
        label = label or (os.path.basename(path) + (f":{line}" if line else "") + (f"-{hi}" if hi else ""))
        c = self.code.files.get(path)
        # A module with no line or function keeps its file view, which holds its coverage.
        if c and (line or fn or path not in self.files):
            f = self.code.fn(path, fn) if fn else None
            a, b = (int(line), int(hi or line)) if line else (None, None)
            if f:
                return self.viewer(label, self.code.route(path, fn=f[0]))
            if a and 1 <= a <= b <= c["lines"]:
                return self.viewer(label, self.code.route(path, a=a, b=b))
            return self.viewer(label, self.code.route(path))
        if path in self.files:
            return self.viewer(label, f"#explore/file/{self.files[path]}" + (f"/L{line}" if line else ""))
        return self.a(label, path, f"#L{line}" if line else "")

    def refs(self, text):
        """Plain text as HTML, each function name and file:line in it a code view link."""
        if not self.code:
            return esc(text)
        out, last = [], 0
        for m in self.code.REF.finditer(text):
            r = self.code.ref(m, text)
            if r:
                out.append(esc(text[last:m.start()]) + self.viewer(m.group(0), r))
                last = m.end()
        return "".join(out) + esc(text[last:])

    def source(self, key):
        """Where a fact came from, as a link when it's a file in the run."""
        f = self.f.get(key) or {}
        at = f.get("at") or f.get("source") or ""
        m = re.match(r"^(\.\./)?([\w./-]+\.\w+)(?::(\d+))?$", at)
        if not m:
            return esc(at or "not measured")
        path = m.group(2) if m.group(1) else ".framer/" + m.group(2)
        if not os.path.isfile(os.path.join(self.root, path)):
            return esc(at)
        return self.a(os.path.basename(path) + (f":{m.group(3)}" if m.group(3) else ""), path,
                      f"#L{m.group(3)}" if m.group(3) else "")

    # --- prose ---

    def inline(self, text):
        """Rendered prose as HTML: `code` spans, **bold**, and a backticked SUT file or test linked into Explore."""
        out, last = [], 0
        for m in re.finditer(r"`([^`]+)`|\*\*([^*]+)\*\*", text):
            out.append(self.refs(text[last:m.start()]))
            if m.group(1) is not None:
                tok = m.group(1)
                path = next((p for p in self.files if os.path.basename(p) == tok), None)
                linked = self.code.span("`%s`" % tok, "", text) if self.code else ""
                route = re.search(r"\]\((#explore/code/[^)]*)\)$", linked)
                if route:
                    out.append(self.viewer("", route.group(1)).replace("></a>", f"><code>{esc(tok)}</code></a>"))
                elif path:
                    out.append(self.viewer("", f"#explore/file/{self.files[path]}").replace("></a>", f"><code>{esc(tok)}</code></a>"))
                elif tok in self.tests:
                    out.append(self.viewer("", f"#explore/test/{tok}").replace("></a>", f"><code>{esc(tok)}</code></a>"))
                else:
                    out.append(f"<code>{esc(tok)}</code>")
            else:
                out.append(f"<strong>{esc(m.group(2))}</strong>")
            last = m.end()
        out.append(self.refs(text[last:]))
        return "".join(out)

    def slot(self, section, blk):
        rec = (self.c.by_slot.get(f"{section}/{blk['slot']}") or [None])[0]
        if rec is None or rec.get("cut"):
            word = self.c.empty if rec is None else docs_layout.CUT
            return f'<p class="pending">{esc(word)}</p>'
        text = prose.render_text(self.root, self.f, rec.get("text") or "")
        mark = self.c.mark(rec).strip()
        tail = f' <em class="stale">{esc(mark.strip("_() "))}</em>' if mark else ""
        return f'<p class="prose">{self.inline(text)}{tail}</p>'

    # --- tables: each a builder over facts ---

    def b_headline(self):
        sut = esc(self.n("run.sut_name"))
        if self.v("run.sut_url"):
            sut = self.ext(self.n("run.sut_name"), self.v("run.sut_url"))
        commit = f"<code>{esc(self.n('run.sut_commit'))}</code>"
        if self.known("run.sut_url", "run.sut_commit"):
            commit = self.ext("", f"{self.v('run.sut_url')}/tree/{self.v('run.sut_commit')}").replace(
                "></a>", f">{commit}</a>")
        return (f'<p class="lede">Agents, directed by one person, wrote {esc(self.n("trace.tests"))} new tests for '
                f'{sut} at commit {commit}, a set of tests called a test harness. That person, called the user on every page, '
                f'answered their questions and read their work. They added the tests in '
                f'{esc(self.n("merges.count"))} separate changes (merges), then measured how much more the project\'s '
                f'own tests plus the new ones run and catch.</p>'
                '<p class="note">Terms are defined where they first appear: hover a dotted word. Every term is also '
                'in Words used on this page, at the end.</p>')

    def pct_pair(self, base, lo_key=None, hi_key=None):
        before = self.n(f"{base}.before_pct")
        lo, hi = self.v(lo_key or f"{base}.after_pct"), self.v(hi_key) if hi_key else None
        after = self.n(lo_key or f"{base}.after_pct")
        if hi is not None and lo is not None and hi != lo:
            after = f"{after} to {self.n(hi_key)}"
        return before, after

    def ck_head(self):
        """The checked decisions headline: the core math when a rendering module is split out, else every probe."""
        if set(self.v("checked.areas") or []) - {"core"} and "core" in (self.v("checked.areas") or []):
            return "checked.area.core", "Math decision outcomes"
        return "checked", "Decision outcomes"

    def b_key_numbers(self):
        tiles = []
        lb = "at least " if self.v("gain.lines.lower_bound") else ""
        b, a = self.pct_pair("gain.lines")
        tiles.append(("Line coverage", f"{b} → {lb}{a}",
                      self.why_sub(self.source("gain.lines.after_pct"), "gain.lines.after_pct")))
        b, a = self.pct_pair("gain.branches")
        tiles.append(("Branch coverage", f"{b} → {a}", self.source("gain.branches.after_pct")))
        state = self.v("gain.mutants.state")
        if state == "measured":
            b, a = self.pct_pair("gain.mutants", "gain.mutants.after.lo_pct", "gain.mutants.after.hi_pct")
            tiles.append(("Mutants killed", f"{b} → {a}", self.source("gain.mutants.after.lo_pct")))
        else:
            tiles.append(("Mutants killed", f"after run {state}" if state in ("failed", "pending") else "not measured",
                          self.why_sub(self.source("gain.mutants.state"), "gain.mutants.state", "gain.mutants.after.lo")))
        h, what = self.ck_head()
        if self.known(f"{h}.before_deliberate_pct", f"{h}.after_deliberate_pct"):
            tiles.append((f"{what} checked on purpose", f"{self.n(h + '.before_deliberate_pct')} → "
                          f"{self.n(h + '.after_deliberate_pct')}", self.source(f"{h}.after_deliberate_pct")))
        else:
            tiles.append((f"{what} checked on purpose", "not measured",
                          self.why_sub(self.source("checked.state"), "checked.state")))
        # The bug cards, not trace.tsv, which downloaded (cold-read panels 1 and 2).
        tiles.append(("Bugs found", self.n("bugs.count"), '<a href="#bugs-found">the bug cards</a>'))
        cells = "".join(f'<div class="tile"><div class="k">{esc(k)}</div><div class="v">{esc(v)}</div>'
                        f'<div class="s">{s}</div></div>' for k, v, s in tiles)
        return f'<div class="tiles">{cells}</div>'

    def b_bases(self):
        """What each headline number counts and out of what, said once near the top.

        Cold-read panel 2 on demo-qs-2 found decisions, decision outcomes,
        probes and forced changes over six bases. The page uses one unit,
        the decision outcome, and names each tile's base here."""
        h, what = self.ck_head()
        items = []
        if self.known("gain.lines.total"):
            items.append(f"Line coverage: of the project's {esc(self.n('gain.lines.total'))} code lines")
        if self.known("gain.branches.total"):
            items.append(f"Branch coverage: of {esc(self.n('gain.branches.total'))} branches")
        if self.known("gain.mutants.scored"):
            items.append(f"Mutants killed: of {esc(self.n('gain.mutants.scored'))} scored mutants")
        if self.known(f"{h}.before.reached", f"{h}.after.reached", f"{h}.after.total"):
            items.append(f"{esc(what)} checked on purpose: of those a test reached, "
                         f"{esc(self.n(h + '.before.reached'))} before and {esc(self.n(h + '.after.reached'))} after, "
                         f"of {esc(self.n(h + '.after.total'))} in all")
        if self.known("bugs.count"):
            items.append("Bugs found: distinct causes, however many tests pin each")
        if not items:
            return ""
        return ('<p class="note">A decision outcome is one way a decision in the code can go: an if taken or not, '
                'a condition true or false, or a function\'s result. The run tests each one with a probe, a forced '
                'change to that outcome. Each headline number has its own base:</p>'
                '<ul class="note">' + "".join(f"<li>{i}</li>" for i in items) + '</ul>')

    def b_value_tests(self):
        """Which functions a merged test holds to a value, and the planned value tests that didn't merge.

        Run demo-qs-2's stake 1 asked for every metric, and no page said that
        Sharpe, CAGR and drawdown had no merged value test (cold-read panel 2)."""
        rows = self.v("value_tests.rows")
        if not rows:
            return ""
        out = []
        files = sorted(dict.fromkeys(r["file"] for r in rows), key=lambda f: -sum(1 for r in rows if r["file"] == f))
        for path in files:
            stem = os.path.splitext(os.path.basename(path))[0]
            mine = [r for r in rows if r["file"] == path]
            done = [r for r in mine if r["merged"]]
            todo = [r for r in mine if not r["merged"]]
            p = f"value_tests.file.{stem}"
            of = (f" of its {esc(self.n(p + '.functions'))} functions" if self.known(p + ".functions") else "")
            def names(rs):
                return ", ".join("<code>" + self.code_link(r["file"] + "#L" + str(r["line"]), r["function"],
                                                           fn=r["function"]) + "</code>" for r in rs)
            text = (f'{self.code_link(path, os.path.basename(path))}: a merged test holds '
                    f'{esc(self.n(p + ".merged"))}{of} to a documented or standard value'
                    + (f" ({names(done)})" if done else "") + ".")
            if todo:
                text += (f" The plan's value tests for {len(todo)} more didn't merge, most run by the project's own "
                         f"tests first: {names(todo)}.")
            out.append(f"<li>{text}</li>")
        return ('<p class="cap">Functions a merged test holds to a value. A value test checks a function\'s result '
                'against its docs or a standard definition, computed apart from the code:</p>'
                f'<ul>{"".join(out)}</ul><p class="note">Source: {self.source("value_tests.rows")}.</p>')

    def b_trace_verdicts(self):
        """TRACE's verdict on each test, as counts, with the weak tests named (cold-read panel 2)."""
        if not self.known("trace.keep", "trace.redundant", "trace.weak"):
            return ""
        parts = [f"Keep: {esc(self.n('trace.keep'))}, each with a kill, line or branch no other test has",
                 f"Redundant: {esc(self.n('trace.redundant'))}, since other tests do all they do",
                 f"Weak: {esc(self.n('trace.weak'))}, killing no mutant on their own lines"]
        if self.v("trace.expected_failure"):
            parts.append(f"Expected failures: {esc(self.n('trace.expected_failure'))}, which record a bug, so kills "
                         "don't judge them")
        if self.v("trace.unjudged"):
            parts.append(f"No verdict: {esc(self.n('trace.unjudged'))}, since too few mutants on their lines ran")
        weak = self.v("trace.weak.rows") or []
        names = ", ".join(f"<code>{esc(w['test'])}</code>" for w in weak)
        return (f'<p>TRACE judges each of the {esc(self.n("trace.tests"))} tests by the mutants on its own lines:</p>'
                '<ul>' + "".join(f"<li>{x}</li>" for x in parts) + '</ul>' +
                (f'<p>The weak ones: {names}.</p>' if weak else '') +
                f'<p class="note">Source: {self.source("trace.redundant")}.</p>')

    def table(self, head, rows, cls=""):
        th = "".join(f"<th>{esc(h)}</th>" for h in head)
        body = "".join("<tr>" + "".join(f"<td>{c}</td>" for c in r) + "</tr>" for r in rows)
        return f'<div class="scroll"><table class="{cls}"><thead><tr>{th}</tr></thead><tbody>{body}</tbody></table></div>'

    def count_of(self, base, k, total):
        if not self.known(f"{base}.{k}"):
            return self.nm(f"{base}.{k}")
        return f"{self.n(f'{base}.{k}')} of {self.n(total)}, {self.n(f'{base}.{k}_pct')}"

    def b_gain(self):
        rows = []
        lb = "at least " if self.v("gain.lines.lower_bound") else ""
        if self.known("gain.lines.before"):
            d = self.v("gain.lines.delta")
            rows.append(["Lines covered", esc(self.count_of("gain.lines", "before", "gain.lines.total")),
                         esc(lb + self.count_of("gain.lines", "after", "gain.lines.total")),
                         esc(f"{lb}{d:+d} lines, {self.v('gain.lines.points'):+} points" if d is not None else "not measured"),
                         self.source("gain.lines.after")])
        else:
            rows.append(["Lines covered", "not measured", esc(self.nm("gain.lines.after")), "not measured",
                         self.source("gain.lines.delta")])
        if self.known("gain.branches.before", "gain.branches.after"):
            d = self.v("gain.branches.after") - self.v("gain.branches.before")
            pts = self.v("gain.branches.points")
            rows.append(["Branches covered", esc(self.count_of("gain.branches", "before", "gain.branches.total")),
                         esc(self.count_of("gain.branches", "after", "gain.branches.total")),
                         esc(f"{d:+d} branches" + (f", {pts:+} points" if pts is not None else "")),
                         self.source("gain.branches.after")])
        elif self.known("gain.branches.before_pct"):
            rows.append(["Branches covered", esc(self.n("gain.branches.before_pct")), esc(self.n("gain.branches.after_pct")),
                         esc(f"{self.v('gain.branches.points'):+} points" if self.known("gain.branches.points") else "not measured"),
                         self.source("gain.branches.after_pct")])
        else:
            rows.append(["Branches covered", "not measured", "not measured", "not measured", "not measured"])
        note = ""
        state = self.v("gain.mutants.state")
        if state == "measured":
            t = self.n("gain.mutants.scored")
            lo, hi = self.v("gain.mutants.after.lo"), self.v("gain.mutants.after.hi")
            before = self.v("gain.mutants.before")
            after = (f"{self.n('gain.mutants.after.lo')} of {t}, {self.n('gain.mutants.after.lo_pct')}" if lo == hi else
                     f"{self.n('gain.mutants.after.lo')} to {self.n('gain.mutants.after.hi')} of {t}, "
                     f"{self.n('gain.mutants.after.lo_pct')} to {self.n('gain.mutants.after.hi_pct')}")
            change = f"{lo - before:+d}" + (f" to {hi - before:+d}" if hi != lo else "") + " killed"
            unrun = self.v("gain.mutants.unrun")
            rows.append(["Mutants killed, of those scored" if unrun or self.v("gain.mutants.excluded") else
                         "Mutants killed, whole project",
                         esc(f"{self.n('gain.mutants.before')} of {t}, "
                                                          f"{self.n('gain.mutants.before_pct')}"),
                         esc(after), esc(change), self.source("gain.mutants.after.lo")])
            if hi != lo:
                note = ('<p class="note">The after score is a range because some results aren\'t known. The high end '
                        'counts each mutant that was due but never ran after the last merge, or whose result predates '
                        'a later merge, since each could still die.</p>')
            # Only when it differs from the row above, which it repeats otherwise (testFramer-1mq.14).
            if self.known("gain.mutants.reach.total") and self.v("gain.mutants.reach.total") != self.v("gain.mutants.scored"):
                rn = self.n("gain.mutants.reach.total")
                d = self.v("gain.mutants.reach.after") - self.v("gain.mutants.reach.before")
                rows.append(["Mutants killed where the harness runs",
                             esc(f"{self.n('gain.mutants.reach.before')} of {rn}, {self.n('gain.mutants.reach.before_pct')}"),
                             esc(f"{self.n('gain.mutants.reach.after')} of {rn}, {self.n('gain.mutants.reach.after_pct')}"),
                             esc(f"{d:+d} killed"), self.source("gain.mutants.reach.after")])
        lo = self.v("gain.mutants.before_left_out")
        if state == "measured" and lo:
            names = ", ".join(lo[:-1]) + " and " + lo[-1] if len(lo) > 1 else lo[0]
            note = (f'<p class="caveat"><b>Caveat on the mutant gain.</b> The two mutant scores don\'t run the same tests. The before score ran without '
                    f'{esc(names)}: the project\'s own run left out '
                    f'{esc(self.v("gain.mutants.before_left_out.why") or "tests that only render")}. The after score '
                    f'adds the new tests, report tests among them, which also call the math. So the gain may count kills '
                    f'the left-out files would have made before. Source: {self.source("gain.mutants.before_left_out")}.</p>') + note
        words = canon.mutant_scope(self.v)
        if words:
            words = words.replace("Recon made", "Recon, the run's first look at the project, made", 1)
            note = f'<p class="note">{esc(words)} Source: {self.source("gain.mutants.generated")}.</p>' + note
        if state != "measured":
            w = self.why("gain.mutants.state", "gain.mutants.after.lo")
            rows.append(["Mutants killed, whole project", "not measured",
                         esc((f"after run {state}" if state in ("failed", "pending") else "not measured") +
                             (f": {w}" if w else "")), "not measured",
                         self.source("gain.mutants.state")])
        h, _ = self.ck_head()
        heads = [(h, "Math decision outcomes checked on purpose, of those reached")] if h != "checked" else []
        heads.append(("checked", "Decision outcomes checked on purpose, of those reached" if h == "checked" else
                      "All decision outcomes checked on purpose, rendering included"))
        if self.known("checked.before.deliberate", "checked.after.deliberate", "checked.before.reached",
                      "checked.after.reached"):
            for p, label in heads:
                d = self.v(f"{p}.after.deliberate") - self.v(f"{p}.before.deliberate")
                rows.append([label,
                             esc(f"{self.n(p + '.before.deliberate')} of {self.n(p + '.before.reached')}, "
                                 f"{self.n(p + '.before_deliberate_pct')}"),
                             esc(f"{self.n(p + '.after.deliberate')} of {self.n(p + '.after.reached')}, "
                                 f"{self.n(p + '.after_deliberate_pct')}"),
                             esc(f"{d:+d} on purpose"), self.source(f"{p}.after_deliberate_pct")])
            # The base is what a test reached, so it grows when the new tests
            # run more of the code (testFramer-1mq.14).
            p = heads[0][0]
            if self.v(p + ".before.reached") != self.v(p + ".after.reached") and self.known(p + ".after.total"):
                note += (f'<p class="note">Each decision outcome row counts out of those a test reached, of '
                         f'{esc(self.n(p + ".after.total"))} decision outcomes in all in the first row\'s code. The new '
                         f'tests reached more of them, {esc(self.n(p + ".before.reached"))} before and '
                         f'{esc(self.n(p + ".after.reached"))} after, so the base moves.</p>')
        else:
            rows.append(["Decision outcomes checked on purpose", "not measured", esc(self.nm("checked.state")), "not measured",
                         self.source("checked.catches" if self.f.get("checked.catches") else "checked.state")])
        lead = (f'<p>{esc(docs_layout.BEFORE_AFTER)} Coverage is the share of code lines or branches some test '
                'runs. A mutant is a copy of the code with one small planted change. It is killed when some test '
                'fails on it, which shows the tests would catch that kind of bug.</p>')
        return lead + self.table(["Measure", "Before", "After", "Change", "Source"], rows) + note

    def b_checked(self):
        """Checked decisions (checked.py, testFramer-6ew.1): a test runs it, and would a test notice a change."""
        if self.v("checked.state") != "measured":
            why = (self.f.get("checked.state") or {}).get("why") or "checked.py hasn't run"
            return f'<p>Not measured: {esc(why)}.</p>'
        lead = ('<p>A line a test runs is covered. It is checked only if some test fails when that code does '
                'something else. For each function, branch arm and condition in the riskiest files, the run forced '
                'the other outcome in a copy of the code and ran only the tests that reached it. Checked on purpose '
                'means a test\'s assert or raises check failed. Caught by a crash means a test only crashed or '
                'timed out. Unchecked means every one still passed.</p>')
        rows = []
        # Every row counts decision outcomes, out of those a test reached, so the
        # rows add up to the All row (run demo-qs-2 mixed functions in).
        fnk = "fnprobe" if self.known("checked.fnprobe.before.reached") else "fn"
        for kind, label in ((fnk, "Function results, each forced to a constant"),
                            ("arm", "Branch arms"), ("cond", "Conditions inside and or or"),
                            ("", "All decision outcomes")):
            b, a = (f"checked.{kind}.before", f"checked.{kind}.after") if kind else ("checked.before", "checked.after")
            if not self.known(f"{b}.reached", f"{a}.reached"):
                rows.append([esc(label)] + ["not measured"] * 5)
                continue
            rows.append([esc(label),
                         esc(f"{self.n(b + '.deliberate')} of {self.n(b + '.reached')}, "
                             f"{self.n(b + '_deliberate_pct')}"),
                         esc(f"{self.n(a + '.deliberate')} of {self.n(a + '.reached')}, "
                             f"{self.n(a + '_deliberate_pct')}"),
                         esc(f"{self.n(b + '.incidental')} → {self.n(a + '.incidental')}"),
                         esc(f"{self.n(b + '.unchecked')} → {self.n(a + '.unchecked')}"),
                         esc(self.n(a + ".not_reached"))])
        unit = ('<p class="cap">Each cell counts decision outcomes (probes). The before and after columns '
                'count those checked on purpose out of those a test reached.' +
                (f' The function row forces each function\'s result, up to 2 ways per function: '
                 f'{esc(self.n("checked.fn.after.reached"))} of {esc(self.n("checked.fn.after.total"))} '
                 f'functions were reached after.' if fnk == "fnprobe" and self.known("checked.fn.after.reached") else '') +
                '</p>')
        out = lead + unit + self.table(["Decision outcomes", "On purpose before", "On purpose after", "Crash or fail only",
                                        "Unchecked", "Not reached, with new tests"], rows)
        top = self.v("checked.telling") or []
        if top:
            words = {"zero": "returning a zero of its type", "none": "returning None",
                     "const": "returning a constant"}
            afters = {"deliberate": "the harness checks it on purpose", "checked": "the harness catches it",
                      "incidental": "the harness catches it only by a crash",
                      "unchecked": "still unchecked with the harness"}
            items = []
            for t in top[:6]:
                link = self.code_link(f"{t['file']}#L{t['line']}", t["function"], fn=t["function"])
                after = afters.get(t["after"], "after not measured")
                items.append(f"<li><code>{link}</code> {esc(words.get(t['probe'], t['probe']))} passed all "
                             f"{esc(t['tests'])} of the project's own tests that ran it, {esc(after)}.</li>")
            out += ('<p class="cap">Functions the project\'s own tests run and never check, most tests first:</p>'
                    f'<ul>{"".join(items)}</ul>')
        unf = self.v("checked.unfinished")
        note = (f'{esc(self.n("checked.probes"))} forced changes (probes), one per decision outcome, run in '
                f'{esc(self.n("checked.secs"))} s. ' +
                (f'{esc(self.n("checked.unfinished"))} ran out of time and are not measured. ' if unf else '') +
                f'Source: {self.source("checked.probes")}.')
        return out + f'<p class="note">{note}</p>'

    # --- checked decisions, start to finish (testFramer-6ew.3) ---
    # Each state pairs a color with a pattern and a letter, so it reads without color too.

    def ck_states(self):
        return [(s, letter, name, means) for s, letter, name, means in self.lay.get("checked_states", [])]

    def ck_split(self):
        """Why the start-to-finish view can't be drawn, or None when it can."""
        if self.v("checked.state") != "measured":
            return "checked.py hasn't run"
        if self.v("checked.catches") != "measured":
            return (self.f.get("checked.catches") or {}).get("why") or "how each probe was caught wasn't recorded"
        return None

    def ck_cell(self, state, title="", moved=False):
        info = {s: (letter, name) for s, letter, name, _ in self.ck_states()}
        letter, name = info.get(state, ("?", state))
        cls = "ck-" + re.sub(r"[^a-z]+", "-", state) + (" moved" if moved else "")
        t = f' title="{esc(title)}"' if title else f' title="{esc(name)}"'
        return f'<span class="ck {cls}"{t}>{esc(letter)}</span>'

    def b_checked_key(self):
        if self.ck_split():
            return ""
        items = "".join(f'<li>{self.ck_cell(s)} <span><b>{esc(name)}</b>: {esc(means)}</span></li>'
                        for s, _, name, means in self.ck_states())
        return f'<h3 class="ckh">Start to finish</h3><ul class="ckkey">{items}</ul>'

    def b_checked_bars(self):
        """Per module, a before bar and an after bar stacked by state, on one scale."""
        if self.v("checked.state") != "measured":
            return ""
        why = self.ck_split()
        if why:
            return f'<p class="note">The start-to-finish view is not measured: {esc(why)}.</p>'
        mods = sorted(k.split(".")[2] for k in self.f if k.startswith("checked.module.") and k.count(".") == 2)
        if not mods:
            return ""
        render = {self.v(k): k for k in self.f if k.startswith("checked.render.")}
        areas = self.v("checked.areas") or []
        split = bool(set(areas) - {"core"})
        # Bars in the order a reader wants them: the core math, each core module, then each rendering kind.
        bars = []
        if split and "core" in areas:
            bars.append(("checked.area.core", '<b>Core math</b>',
                         ", ".join(os.path.basename(f) for f in self.v("checked.area.core.files") or []), True))
        for m in mods:
            path = self.v(f"checked.module.{m}")
            if split and path in render:
                continue
            bars.append((f"checked.module.{m}", self.code_link(path, os.path.basename(path or m)), "", False))
        kinds = (self.lay.get("checked_areas") or {})
        rnames = ", ".join(os.path.basename(p) for p in sorted(render))
        for a in ("data", "html", "plot"):
            if split and a in areas:
                bars.append((f"checked.area.{a}", f"<b>{esc(rnames)}</b>, {esc(kinds.get(a, a))}", "", False))
        top = max((self.v(f"{p}.after.total") or 0) for p, _, _, _ in bars) or 1
        out = [self.bar_pair(p, title, sub, top, big) for p, title, sub, big in bars]
        note = ""
        if split:
            whys = "; ".join(((self.f.get(k) or {}).get("why") or "").replace("renders output, ", "")
                             for k in render.values())
            note = (f'<p class="note">{esc(rnames)} renders output ({esc(whys)}), so it is measured function by '
                    f'function and kept out of the core math. {esc(kinds.get("rule", ""))}</p>')
        return ('<p class="cap">Before and after, every bar on one scale. A bar\'s length is its decision '
                'outcomes.</p>' + "".join(out) + note +
                f'<p class="note">Source: {self.source(f"checked.module.{mods[0]}.after.deliberate")}.</p>')

    def bar_pair(self, p0, title, sub, top, big=False):
        """A before and an after bar for the tallies under fact prefix p0, on a scale where top fills the width."""
        keys = {"deliberate": "deliberate", "incidental": "incidental", "unchecked": "unchecked",
                "not reached": "not_reached", "not measured": "not_measured"}
        rows = []
        for side, label in (("before", "Own tests"), ("after", "With new tests")):
            p = f"{p0}.{side}"
            total = self.v(p + ".total") or 0
            segs, words = [], []
            for s, letter, name, _ in self.ck_states():
                n = self.v(f"{p}.{keys[s]}")
                if n is None:
                    words.append(f'{self.ck_cell(s)} not measured')
                    continue
                if s == "not measured" and not n:
                    continue
                if n:
                    w = 100.0 * n / total if total else 0
                    segs.append(f'<span class="seg ck-{re.sub(r"[^a-z]+", "-", s)}" style="width:{w:.2f}%" '
                                f'title="{esc(name)}: {esc(self.n(f"{p}.{keys[s]}"))}"></span>')
                words.append(f'{self.ck_cell(s)}&nbsp;{esc(self.n(f"{p}.{keys[s]}"))}')
            pct = (f'<b class="bp">{esc(self.n(p + "_deliberate_pct"))} on purpose</b>'
                   if self.known(p + "_deliberate_pct") else "")
            width = 100.0 * total / top
            aria = ", ".join(f"{name} {self.n(f'{p}.{keys[s]}')}" for s, _, name, _ in self.ck_states()
                             if s != "not measured" or self.v(f"{p}.{keys[s]}"))
            rows.append(f'<div class="barrow"><span class="bl">{esc(label)}</span>'
                        f'<span class="bar" role="img" aria-label="{esc(label)}: {esc(aria)}" '
                        f'style="width:{width:.2f}%">{"".join(segs)}</span>'
                        f'<span class="bc">{pct}{" ".join(words)}</span></div>')
        sub = f'{esc(sub)}, ' if sub else ""
        return (f'<div class="mod{" big" if big else ""}"><h4>{title} <span class="sub">{sub}'
                f'{esc(self.n(f"{p0}.after.total"))} decision outcomes</span></h4>{"".join(rows)}</div>')

    def ck_pick(self):
        """The functions to draw: those whose state changed, most changed cells first, then unchanged
        functions the SUT's tests run and never check, the telling list's order first."""
        fns = self.v("checked.functions") or []
        cap = self.lay.get("checked_grid", {})
        changed, still = [], []
        for f in fns:
            moved = sum(1 for c in f["cells"] if c[4] != c[5])
            if moved:
                changed.append((-moved, f["file"], f["line"], f))
            elif any(c[5] == "unchecked" for c in f["cells"]):
                still.append(f)
        changed.sort(key=lambda t: t[:3])
        order = {(t["file"], t["function"]): i for i, t in enumerate(self.v("checked.telling") or [])}
        still.sort(key=lambda f: (order.get((f["file"], f["function"]), len(order)),
                                  -sum(1 for c in f["cells"] if c[5] == "unchecked"), f["file"], f["line"]))
        return ([t[3] for t in changed[:cap.get("changed", 10)]], still[:cap.get("unchanged", 4)], len(changed))

    def ck_grid(self, f):
        way = {"T": "true way", "F": "false way", "zero": "returning a zero", "none": "returning None",
               "const": "returning a constant"}
        names = {s: name for s, _, name, _ in self.ck_states()}
        panes = []
        for i, label in ((4, "Own tests"), (5, "With new tests")):
            cells = []
            for c in f["cells"]:
                line, kind, node, side, text = c[0], c[1], c[2], c[3], c[6]
                w = way.get(side, side) if kind != "arm" or node != "while" else "body"
                w = f"{w} of {node} {text}" if kind != "fn" else w
                moved = i == 5 and c[4] != c[5]
                cells.append(self.ck_cell(c[i], f"L{line} {w}: {names.get(c[i], c[i])}"
                                          + (f", was {names.get(c[4], c[4])}" if moved else ""), moved))
            panes.append(f'<div class="pane"><div class="pl">{esc(label)}</div><div class="cells">{"".join(cells)}'
                         f'</div></div>')
        moved = sum(1 for c in f["cells"] if c[4] != c[5])
        link = self.code_link(f"{f['file']}#L{f['line']}", f["function"], fn=f["function"])
        sub = (f"{moved} of {len(f['cells'])} outcomes changed" if moved else
               f"{sum(1 for c in f['cells'] if c[5] == 'unchecked')} of {len(f['cells'])} outcomes unchecked")
        kind = (self.lay.get("checked_areas") or {}).get(f.get("area") or "core")
        where = os.path.basename(f["file"]) + (f", {kind[:-1]}" if kind else "")
        return (f'<div class="fgrid"><h4><code>{link}</code> <span class="sub">{esc(where)}, '
                f'{esc(sub)}</span></h4><div class="panes">{"".join(panes)}</div></div>')

    def b_checked_grid(self):
        """Per function, one cell per decision outcome, before and after side by side."""
        if self.ck_split():
            return ""
        changed, still, n_changed = self.ck_pick()
        out = []
        if changed:
            shown = (f"The {len(changed)} with the most changed outcomes are drawn here"
                     if n_changed > len(changed) else "Each is drawn here")
            out.append(f'<p class="cap">{esc(n_changed)} functions changed state from start to finish. '
                       f'{esc(shown)}, one cell per decision outcome in source order. A ringed cell changed. Hover a cell for its line.</p>')
            out += [self.ck_grid(f) for f in changed]
        if still:
            out.append('<p class="cap">Functions where the project\'s tests leave some outcomes unchecked, which the '
                       'new tests left unchanged. Some of their other outcomes are checked:</p>')
            out += [self.ck_grid(f) for f in still]
        if out:
            out.append(f'<p class="note">Source: {self.source("checked.functions")}. Each name opens the function '
                       f'in Explore.</p>')
        return "".join(out)

    def b_checked_writer(self):
        """Beads another merge closed first, targets no test can be built on, and probes caught after a merge."""
        if self.v("checked.state") != "measured":
            return ""
        out = ['<h3 class="ckh">Tasks closed early, and code set aside</h3>']
        sup = self.v("writer.superseded")
        if sup is None:
            out.append('<p class="note">Tasks (beads) closed early: not measured, since the step that '
                       'records them didn\'t run in this run.</p>')
        elif not sup:
            out.append(f'<p class="note">No task (bead) was closed early. Source: {self.source("writer.superseded")}.</p>')
        else:
            rows = [[f"<code>{esc(r['bead'])}</code>", esc(r["closed_by"]), esc(r["minute"] or "not measured")]
                    for r in sup]
            out.append(f'<p class="cap">Tasks (beads) closed before an agent started them, since other merged '
                       f'tasks already checked all the code they named: {esc(self.n("writer.superseded.count"))}.</p>' +
                       self.table(["Task", "Its code checked by", "Minute"], rows))
        gaps = self.v("writer.gaps")
        if gaps is None:
            out.append('<p class="note">Code set aside: not measured, since the step that records it didn\'t '
                       'run in this run.</p>')
        elif not gaps:
            out.append(f'<p class="note">No target was set aside. Source: {self.source("writer.gaps")}.</p>')
        else:
            kinds = {"no oracle": "no doc says what it should give", "unkillable": "no test can catch a change"}
            rows = [[f"<code>{esc(g['target'])}</code>", esc(kinds.get(g["kind"], g["kind"])), esc(g["why"])]
                    for g in gaps]
            out.append(f'<p class="cap">Code decisions the run chose not to write a test for. Each is named '
                       f'file:function, and an arm id adds the line, column and T or F for the if\'s true or '
                       f'false way. No doc says '
                       f'what the value should be: {esc(self.n("writer.gaps.no_oracle"))}. No test can catch it: '
                       f'{esc(self.n("writer.gaps.unkillable"))}.</p>' +
                       self.table(["Target", "Kind", "Why"], rows))
        kills = self.v("writer.kills")
        if kills is None:
            out.append('<p class="note">Forced changes caught after a merge: not measured, since the step that '
                       're-checks them after each merge didn\'t run in this run.</p>')
        elif self.v("writer.kills.probes") is not None:
            # One row per probe, not per test and probe (demo-qs-2 panel 2: 67 rows, 45 probes).
            probes = self.v("writer.kills.probes")
            how = {"deliberate": "checked on purpose", "incidental": "caught only by a crash or a fail",
                   "unchecked": "unchecked", "not reached": "not reached"}
            rows = []
            for k in probes[:20]:
                t = k["tests"][0] + (f", and {len(k['tests']) - 1} more" if len(k["tests"]) > 1 else "")
                rows.append([f"<code>{esc(k['probe'])}</code>", esc(t), f"<code>{esc(k['bead'])}</code>",
                             esc(how.get(k["state"], k["state"] or "not measured"))])
            more = (f" The first 20 of {esc(self.n('writer.kills.distinct'))} are shown." if len(probes) > 20 else "")
            other = (f' The other {esc(self.n("writer.kills.other"))} are caught only by a crash or a fail, or not '
                     f'at all, by the final measure.' if self.v("writer.kills.other") else "")
            d = self.v("writer.kills.deliberate")
            out.append(f'<p class="cap">Forced changes (probes) a merged test caught with its own check: '
                       f'{esc(self.n("writer.kills.deliberate"))} distinct probe{"" if d == 1 else "s"}. A merged '
                       f'bead\'s tests were written for {esc(self.n("writer.kills.distinct"))} probes in all, in '
                       f'{esc(self.n("writer.kills.count"))} test and probe pairs.{other}{more}</p>' +
                       (self.table(["Forced change", "Test", "Task", "Result at the end"], rows) if rows else ""))
        else:
            rows = [[f"<code>{esc(k['probe'])}</code>", esc(k["test"]), f"<code>{esc(k['bead'])}</code>",
                     esc(k["result"])] for k in kills[:20]]
            more = (f" The first 20 of {esc(self.n('writer.kills.count'))} are shown." if len(kills) > 20 else "")
            out.append(f'<p class="cap">Test and probe pairs a merged test caught after its merge: '
                       f'{esc(self.n("writer.kills.count"))}.{more}</p>' + (self.table(["Forced change", "Test", "Task", "Result"], rows)
                                                              if rows else ""))
        srcs = [self.source(k) for k in ("writer.superseded", "writer.gaps", "writer.kills") if self.v(k) is not None]
        if srcs:
            out.append(f'<p class="note">Source: {", ".join(srcs)}.</p>')
        return "".join(out)

    def b_gain_modules(self):
        mods = sorted({k.split(".")[2] for k in self.f if k.startswith("gain.module.") and k.count(".") == 2},
                      key=lambda m: -(self.v(f"gain.module.{m}.gain") or 0))
        if not mods:
            return ""
        rows = []
        for m in mods:
            p = f"gain.module.{m}"
            mk = "gain.mutants.module." + os.path.splitext(os.path.basename(self.v(p) or ""))[0]
            kills = (f"{self.n(mk + '.before')} → {self.n(mk + '.after')} of {self.n(mk + '.run')}"
                     if self.known(mk + ".run") else
                     "none, recon's mutation run didn't mutate this file" if self.known("gain.mutants.scored")
                     else "not measured")
            g = self.v(f"{p}.gain")
            rows.append([self.code_link(self.v(p), f"{os.path.basename(self.v(p) or m)}"),
                         esc(f"{self.n(p + '.before')} → {self.n(p + '.after')} of {self.n(p + '.total')}"),
                         esc(f"{g:+d}" if g is not None else "not measured"), esc(kills), self.source(p + ".gain")])
        return ('<p class="cap">The files recon ranked riskiest, where a bug would cost most:</p>' +
                self.table(["Module", "Lines covered", "Line gain", "Mutants killed, of those scored", "Source"], rows))

    def b_bugs_lead(self):
        n = self.v("bugs.count")
        if n is None:
            return f'<p>Not measured. {esc((self.f.get("bugs.count") or {}).get("why", ""))}.</p>'
        pins = self.v("bugs.pins")
        pinned = (f', pinned by {esc(self.n("bugs.pins"))} harness test{"s" if pins != 1 else ""}'
                  if pins is not None else "")
        # Bugs count causes, not tests (testFramer-own.265). Run demo-qs-2 pinned one bug with 3 tests.
        return (f'<p>{esc(self.n("bugs.count"))} bug{"s" if n != 1 else ""}{pinned}. Each test fails on '
                'today\'s code and is marked as a strict expected failure (xfail), so the suite passes while the bug '
                'stands. When someone fixes the bug, the test passes, and the strict mark turns that pass into a '
                'red run. The red run tells them to drop the mark and keep the test as a normal check.' +
                (' Tests that pin the same function sit under one heading.' if pins is not None and pins != n else '') +
                '</p>')

    def b_bugs(self):
        causes = self.v("bugs.causes")
        if not causes:
            return self.bug_cards(self.v("bugs.tests") or [])
        out = []
        for c in causes:
            tests = c.get("tests") or []
            if len(tests) < 2:
                out.append(self.bug_cards(tests))
                continue
            where = (f"<code>{esc(c['function'])}</code> in {esc(os.path.basename(c['file']))}" if c.get("function")
                     else esc(c.get("id", "")))
            out.append(f'<section class="cause"><h3>One bug in {where}, held by the {len(tests)} tests below</h3>'
                       f'{self.bug_cards(tests, "h4")}</section>')
        return "".join(out)

    def bug_cards(self, keys, tag="h3"):
        out = []
        for key in keys:
            b = f"bug.{key}"
            path, _, name = (self.v(b) or "").partition("::")
            test = (self.viewer(name, f"#explore/test/{name}") if name in self.tests else esc(name))
            src = (self.code_link(f"{path}#L{self.v(b + '.line')}", f"{os.path.basename(path)}:{self.n(b + '.line')}")
                   if self.known(b + ".line") else esc(path))
            held = []
            if self.known(b + ".pick"):
                held.append(f"The user's answer, {self.a(self.n(b + '.pick'), '.framer/picks.md', '#L' + str(self.v(b + '.pick_line')))}"
                            f": <code>{esc(str(self.n(b + '.pick_answer')).rstrip('.'))}</code>.")
            if self.known(b + ".entry"):
                es = self.v(b + ".entry_source")
                where = (" Source: " + (self.code_link(es.replace(":", "#L", 1)) if re.match(r"^[\w./-]+:\d+$", es or "")
                                         else esc(es)) + ".") if es else ""
                held.append(f"Entry {self.a(self.n(b + '.entry'), '.framer/expectations.md', '#L' + str(self.v(b + '.entry_line')))}."
                            + where)
            if self.known(b + ".stake"):
                held.append(f"{self.a(self.n(b + '.stake').capitalize(), '.framer/stakes.md', '#L' + str(self.v(b + '.stake_line')))}"
                            ", a line the user, who directed the run, typed in stakes.md.")
            rule = esc(self.n(b + ".rule"))
            if self.known(b + ".rule_evidence", b + ".rule_evidence_at"):
                at = self.v(b + ".rule_evidence_at")
                rule += (f'<br>The line that offers it: <q>{esc(self.v(b + ".rule_evidence"))}</q>, '
                         f'{self.code_link(at)}')
            rows = [("Expects", esc(self.n(b + ".expects"))),
                    ("Expected from", f"{rule}<br><span class=\"sub\">{' '.join(held) or 'not measured'}</span>"),
                    ("Code", self.code_link(self.v(b + ".code")) if self.known(b + ".code") else "not measured"),
                    ("Test", src),
                    ("Found by", self.found_by(b)),
                    ("Test's note", f"<q>{esc(self.n(b + '.reason'))}</q>" if self.known(b + ".reason") else "not measured")]
            for cited, code in self.v(b + ".moved") or []:
                rows.append(("Line", f"{esc(cited)} in these notes is a comment line. The code it means is "
                                     f"{self.code_link(code)}."))
            dl = "".join(f"<dt>{k}</dt><dd>{v}</dd>" for k, v in rows)
            out.append(f'<article class="bug"><{tag}>{test}</{tag}><dl>{dl}</dl></article>')
        return "".join(out)

    def b_bugs_known(self):
        """Bugs a run showed before the build that no merged test pins, then bugs workers reported in beads that
        didn't merge. Run demo-qs-2 named only its 2 pinned bugs, and a reader took calmar's inf for fine."""
        known, rep_ = self.v("bugs.known"), self.v("bugs.reported")
        if known is None and rep_ is None:
            return ""
        out = []
        if known:
            rows = []
            for k in known:
                who = self.a(k["id"], ".framer/" + k["source"], f"#L{k['line']}")
                beads = ", ".join(f"<code>{esc(b['id'])}</code>, {esc(STATE_WORD.get(b['status'], b['status']))}"
                                  for b in k["beads"]) or "no bead planned it"
                rows.append([who, self.inline(k["code"]), esc(k["answer"] or "the doc entry states it"), beads])
            out.append(f'<p class="cap">Known, not pinned: {esc(self.n("bugs.known.count"))}. A run before the build '
                       'showed the code doing one thing, and the user said it should do another. The beads that '
                       'would pin them didn\'t merge, so no test on main holds the code to the answer. An answer such '
                       'as NaN for a zero spread sets a convention. It is the user\'s choice, not the metric\'s '
                       'standard definition.</p>' +
                       self.table(["Pick or entry", "What the code does", "The user's answer", "Bead"], rows))
        elif known is not None:
            out.append('<p class="note">Known, not pinned: none. Every bug a run showed before the build has a '
                       'test on main.</p>')
        if rep_:
            items = "".join(self.report_item(r) for r in rep_)
            beads = self.v("bugs.reported.beads")
            many = (f' {esc(self.n("bugs.reported.beads"))} beads that didn\'t merge name them in their notes, and '
                    'beads that name the same code line count once' if beads and beads != len(rep_)
                    else ' Each is named in the notes of a bead that didn\'t merge')
            out.append(f'<p class="cap">Reported by a worker, not confirmed: {esc(self.n("bugs.reported.count"))}.'
                       f'{many}. No test on main confirms these, and no one ran them for this page.</p>'
                       f'<details><summary>Each report, with its bead notes</summary><ul>{items}</ul>'
                       '</details>')
        for s in self.v("bugs.reported.pinned") or []:
            fn = s["cause"].split("::")[-1]
            out.append(f'<p class="note">Bead <code>{esc(s["bead"])}</code> reports the pinned bug in '
                       f'<code>{esc(fn)}</code> again, so it isn\'t counted here.</p>')
        out.append('<p class="note">Source: each known bug\'s pick or entry, linked in its row, and each '
                   'report\'s bead notes in the task tracker.</p>')
        return "".join(out)

    def report_item(self, r):
        """One worker's bug report: its bead and notes, any bead that names the same line, and the CHANGELOG lines
        that name its function, since a promise there makes it the project's own rule."""
        out = f"<li><code>{esc(r['bead'])}</code>, {esc(r['title'])}: <q>{self.refs(r['text'])}</q>"
        for a in r.get("also") or []:
            out += f"<br>Also <code>{esc(a['bead'])}</code>, {esc(a['title'])}: <q>{self.refs(a['text'])}</q>"
        cl = r.get("changelog")
        if cl:
            lines = "<br>".join(f"{self.a(os.path.basename(cl['file']) + ':' + str(x['line']), cl['file'], '#L' + str(x['line']))}"
                              f" <q>{esc(x['text'])}</q>" for x in cl["lines"])
            out += (f'<br><span class="sub">The project\'s CHANGELOG names <code>{esc(cl["function"])}</code>: '
                    f'{lines}</span>')
        return out + "</li>"

    def found_by(self, b):
        """Which bead found a bug and what its notes said, so each card has its story (testFramer-1mq.14)."""
        if not self.known(b + ".bead"):
            return esc("not measured: " + ((self.f.get(b + ".bead") or {}).get("why") or "no bead is on record"))
        bid = self.v(b + ".bead")
        title = self.v(f"bead.{bid}.title")
        out = (f"Bead {self.viewer(bid, '#BUILD')}" + (f", {esc(title)}" if title else "") +
               f", while building its tests. Its gate check saw the expected failure.")
        if self.known(b + ".found"):
            text = re.split(r"(?<=\.)\s+(?=Pinned by|Hypothesis found|The |hypothesis==)", self.v(b + ".found"))[0]
            out += f'<br><span class="sub">Its notes: <q>{self.refs(text)}</q></span>'
        return out

    def b_drivers(self):
        d = self.v("trace.drivers")
        if not d:
            return f'<p>Not measured. {esc((self.f.get("trace.tests") or {}).get("why", "harness/trace.tsv has no drivers"))}.</p>'
        mean = self.lay.get("drivers", {})
        rows = [[f"<code>{esc(k)}</code>", esc(n), esc(mean.get(k, "not described in the layout"))]
                for k, n in sorted(d.items(), key=lambda kv: (-kv[1], kv[0]))]
        trace = self.a("TRACE.md", "harness/TRACE.md") if os.path.isfile(os.path.join(self.root, "harness", "TRACE.md")) \
            else self.source("trace.tests")
        return (f'<p>Each of the {esc(self.n("trace.tests"))} harness tests names what made it worth writing. '
                f'A test counts once, by its first driver. The full trace is in {trace}.</p>' +
                self.table(["Driver", "Tests", "Means"], rows, "narrow"))

    def b_gates(self):
        rows = []
        for key, label in self.lay.get("gates", []):
            rows.append([esc(label), esc(self.n(key)), self.source(key)])
        return ('<p>A merge lands on its own when its scripted checks pass, a red run against a planted break among '
                'them. Any other merge waits for a person to read it live.</p>' +
                self.table(["Merges", "Count", "Source"], rows, "narrow"))

    def b_stages(self):
        n = self.n
        rows = [
            # Recon's conflicts are what it saw before any test. The build's pins
            # found more (cold-read panel 2: "1 where the code disagrees" beside 4 more).
            ["Recon", esc(f"The first look at the project. {n('entries.count')} rules logged from its docs, messages "
                          f"and code. Before any test, recon saw the code break {n('entries.conflicts')} of them." +
                          (f" The build's tests later found the code breaking {n('bugs.rules.new')} more rules, "
                           "from the docs or the user's answers." if self.v("bugs.rules.new") else "") +
                          f" {n('picks.count')} choices "
                          f"recorded: the person directing the run answered {n('picks.answered')}, recon decided "
                          f"{n('picks.default')} by default, and {n('picks.open')} were left open."),
             self.a("RECON", VIEWER, "#RECON")],
            # The parts add up to beads.total. Run demo-qs-2 said 76, 0 and 3
            # made 82, leaving out 3 survivor beads the build added.
            ["Plan", esc(self.plan_words()), self.source("plan.planned")],
            ["Build", esc(f"{n('beads.merged')} of the {n('beads.to_build')} beads to build merged, each "
                          f"built by its own agent in a separate copy of the code and checked by script, the last at "
                          f"minute {n('merges.last_minute')} of the build." +
                          (f" The build stopped at minute {n('run.check_stop')} with {n('beads.unfinished')} beads "
                           "unfinished." if self.known("run.check_stop") and self.v("beads.unfinished") else "")),
             self.a("BUILD", VIEWER, "#BUILD")],
            ["Measure", esc("Coverage and mutants, before and after, then a record of why each new test exists."),
             self.source("gain.lines.after")],
            ["Docs", esc("RECON, BUILD, PRESENT and this page rendered from facts and checked prose."),
             self.a("PRESENT", VIEWER, "#PRESENT")],
        ]
        return self.table(["Stage", "What it did", "Read"], rows)

    def plan_words(self):
        """The bead ledger in one form on every page: planned + added = to build, plus left out = in all.

        Run demo-qs-2 said 0 held back, 0 in reserve, 3 reserve beads started
        and 3 added for the same 3 beads, and its sums didn't meet."""
        n = self.n
        out = f"{n('plan.planned')} tasks (beads) planned"
        plus = ([f"{n('plan.reserve')} held in reserve for spare time"] if self.v("plan.reserve") else []) + \
            ([f"{n('beads.added')} added during the build from the reserve queue"] if self.v("beads.added") else [])
        if plus:
            out += ", plus " + " and ".join(plus) + f", {n('beads.to_build')} beads to build"
        out += "."
        if self.v("plan.skipped"):
            out += f" {n('plan.skipped')} more were left out of the plan, {n('beads.total')} beads in all."
        return out

    def b_links(self):
        items = [
            ("The full docs", " ".join([self.viewer("RECON", "#RECON"), self.viewer("BUILD", "#BUILD"),
                                     self.viewer("PRESENT", "#PRESENT"), self.viewer("Explore", "#explore")])),
        ]
        if self.repo:
            items.append(("The harness repo", self.ext(self.repo, self.repo)))
        elif self.href("harness/run") is not None:
            readme = (f"{self.a('harness/README.md', 'harness/README.md')}, and " if
                      self.href("harness/README.md") is not None else "")
            items.append(("The new tests", f"{readme}the tests in harness/ in this export, run by "
                          f"{self.a('harness/run', 'harness/run')}. Their own repository isn't linked"))
        else:
            items.append(("The new tests", "not in this export. Their own repository isn't linked"))
        if self.known("run.sut_url"):
            items.append(("The project tested", self.ext(self.v("run.sut_url"), self.v("run.sut_url"))))
        docs = (".framer/RECON.md", ".framer/BUILD.md", ".framer/PRESENT.md")
        items.append(("The three docs as markdown", " ".join(self.a(os.path.basename(d), d, raw=True) for d in docs)))
        lis = "".join(f"<li><b>{esc(k)}:</b> {v}</li>" for k, v in items)
        return f"<ul class=\"links\">{lis}</ul>"

    def b_sources(self):
        facts = self.a("facts.json", ".framer/docs/facts.json")
        lists = self.href(FACTS_LISTS) is not None
        if facts == "facts.json":
            return ('<p class="note">The sentences on this page are prose records that cite facts, and a script '
                    'checks each one against them. A number the run didn\'t measure says not measured. The facts '
                    'file isn\'t in this copy.</p>')
        split = (f' Facts whose value is a long list, such as every survivor\'s row, sit in '
                 f'{self.a("facts-lists.json", FACTS_LISTS)} beside it, to keep each file small.' if lists else '')
        return (f'<p class="note">Every number on this page is a fact in {facts}, with the file and line it came '
                f'from.{split} A number the run didn\'t measure says not measured. The sentences are prose records '
                f'that cite those facts, and a script checks each one against them.</p>')

    # --- the page ---

    def render(self):
        body = []
        for sec in self.lay["sections"]:
            parts = []
            sid = section_id(sec["name"])
            for blk in sec["blocks"]:
                part = ""
                if blk.get("table") == "glossary":
                    part = GLOSSARY
                elif "table" in blk:
                    part = getattr(self, "b_" + blk["table"])()
                elif "slot" in blk:
                    part = self.slot(sec["name"], blk)
                elif "text" in blk:
                    part = f"<p>{self.inline(prose.render_text(self.root, self.f, blk['text']))}</p>"
                name = blk.get("table") or (f"{sid}/{blk['slot']}" if "slot" in blk else "")
                parts.append(f'<div data-block="{esc(name)}">{part}</div>' if part and name else part)
            head = f"<h2>{esc(sec['name'])}</h2>" if sec["name"] else ""
            body.append(f'<section id="{sid}">{head}{"".join(p for p in parts if p)}</section>')
        # The person shows as the user, in agent text too (testFramer-1mq.14).
        html_ = canon.user_words("\n".join(body))
        gloss = docs_layout.glossary()
        used = [t for t in docs_layout.used_terms(plain(html_), gloss) if not gloss[t].startswith("status word:")]
        self.defined = used
        self.words = plain(html_.split(GLOSSARY)[0])
        html_ = define_first(html_.split(GLOSSARY)[0], used, gloss) + (
            self.glossary(used, gloss) + html_.split(GLOSSARY, 1)[1] if GLOSSARY in html_ else "")
        title = prose.REF.sub(lambda m: self.n(m.group(1)), self.lay["title"])
        return PAGE.format(title=esc(title), body=html_, css=CSS, nav=self.nav())

    def nav(self):
        """The side nav: a link to each named section, by its id. The tour's start button fills its slot."""
        items = "".join(f'<li><a href="#{section_id(s["name"])}">{esc(s["name"])}</a></li>'
                        for s in self.lay["sections"] if s["name"])
        return (f'<nav class="toc" aria-label="Sections"><p class="toc-h">On this page</p><ul>{items}</ul>'
                '<p class="toc-tour" data-tour-start hidden></p></nav>')

    def glossary(self, used, gloss):
        """Words used on this page: every glossary term the page uses, in the glossary's order (testFramer-1mq.12)."""
        if not used:
            return '<p class="note">No term on this page needs a definition.</p>'
        items = "".join(f"<dt>{esc(t)}</dt><dd>{esc(gloss[t])}</dd>" for t in used)
        return f'<dl class="gloss">{items}</dl>'


GLOSSARY = "<!--glossary-->"
STATE_WORD = {"deferred": "unfinished", "closed": "merged", "open": "not started", "in_progress": "in progress"}
# Text inside these tags isn't running prose, so it takes no definition.
NO_DEFINE = ("a", "code", "abbr", "h1", "h2", "h3", "h4", "th", "dt", "q", "style", "title")
# Labels, as a key number's name, take none either.
NO_DEFINE_CLASS = {"k", "bl", "pl", "ckkey", "stale"}
VOID = {"br", "img", "meta", "input", "hr", "link", "wbr"}


def plain(html_):
    """A page's words as text: no tags, no code."""
    t = re.sub(r"<code\b[^>]*>.*?</code>", " ", html_, flags=re.S)
    return html.unescape(re.sub(r"<[^>]+>", " ", t))


def define_first(html_, used, gloss):
    """The first use of each term in running text wrapped in <abbr title="...">, so a page with no script still
    defines a word where it first appears. Matching follows docs_layout.used_terms."""
    pats = []
    define, _ = docs_layout.jargon()
    for t in used:
        rx = [re.compile(r"(?<![\w-])" + re.escape(t) + r"s?(?![\w])", 0 if t[:1].isupper() else re.I)]
        rx += [docs_layout.jargon_re(p) for p, term in define.items() if term == t]
        pats.append((t, rx))
    done, out, stack = set(), [], []
    for part in re.split(r"(<[^>]+>)", html_):
        if part.startswith("<"):
            m = re.match(r"<(/?)(\w+)", part)
            if m and m.group(2).lower() not in VOID and not part.endswith("/>"):
                name = m.group(2).lower()
                if m.group(1):
                    while stack and stack.pop()[0] != name:
                        pass
                else:
                    cls = re.search(r'class="([^"]*)"', part)
                    label = bool(cls and set(cls.group(1).split()) & NO_DEFINE_CLASS)
                    stack.append((name, name in NO_DEFINE or label))
            out.append(part)
            continue
        if any(s for _, s in stack) or not part.strip():
            out.append(part)
            continue
        text = html.unescape(part)
        hits = []
        for t, rx in pats:
            if t in done:
                continue
            for r in rx:
                m = r.search(text)
                if m and not any(a < m.end() and m.start() < b for a, b, _ in hits):
                    hits.append((m.start(), m.end(), t))
                    done.add(t)
                    break
        hits.sort()
        last, piece = 0, []
        for a, b, t in hits:
            piece.append(esc(text[last:a]))
            piece.append(f'<abbr title="{esc(gloss[t])}">{esc(text[a:b])}</abbr>')
            last = b
        piece.append(esc(text[last:]))
        out.append("".join(piece) if hits else part)
    return "".join(out)


CSS = """
:root{--bg:#fff;--fg:#1b1f24;--mute:#57606a;--line:#d0d7de;--card:#f6f8fa;--link:#0550ae;--warn:#9a6700}
@media (prefers-color-scheme:dark){:root{--bg:#0d1117;--fg:#e6edf3;--mute:#9da7b3;--line:#30363d;--card:#161b22;--link:#6cb6ff;--warn:#d29922}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.55 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
.layout{display:grid;grid-template-columns:13rem minmax(0,68rem);justify-content:center;gap:0 2.5rem;padding:0 1.25rem}
main{min-width:0;padding:1.5rem 0 3rem}
main p,main li,.gloss,.caveat{max-width:70ch}
.toc{position:sticky;top:0;align-self:start;max-height:100vh;overflow:auto;padding:1.5rem 0;font-size:.9rem}
.toc-h{color:var(--mute);font-size:.8rem;margin:0 0 .4rem;text-transform:uppercase;letter-spacing:.04em}
.toc ul{list-style:none;margin:0;padding:0}
.toc a{display:block;padding:.2rem .6rem;border-left:2px solid var(--line);color:var(--fg);text-decoration:none}
.toc a:hover{color:var(--link)}
.toc a[aria-current]{border-left-color:var(--link);color:var(--link);font-weight:600}
.toc-tour{margin:.9rem 0 0}
.toc-tour button{font:inherit;font-size:.85rem;padding:.3rem .75rem;border-radius:6px;border:1px solid var(--link);background:var(--link);color:var(--bg);cursor:pointer}
@media (max-width:60rem){.layout{display:block;padding:0}main{padding:1rem 1rem 3rem}
.toc{display:flex;align-items:center;gap:.75rem;max-height:none;z-index:2;background:var(--bg);border-bottom:1px solid var(--line);padding:.45rem 1rem;overflow-x:auto;white-space:nowrap}
.toc-h{display:none}.toc ul{display:flex;gap:1rem}.toc a{border-left:0;padding:.15rem 0;border-bottom:2px solid transparent}
.toc a[aria-current]{border-bottom-color:var(--link)}.toc-tour{margin:0;order:-1}section{scroll-margin-top:3rem}}
h1{font-size:1.5rem;line-height:1.25;margin:0 0 .75rem}
h2{font-size:1.15rem;margin:2.25rem 0 .5rem;padding-top:.75rem;border-top:1px solid var(--line)}
h3{font-size:1rem;margin:0 0 .5rem;overflow-wrap:anywhere}
a{color:var(--link)}
code{font:.9em ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;overflow-wrap:anywhere}
.lede{font-size:1.1rem}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(10rem,1fr));gap:.5rem;margin:1rem 0}
.tile{background:var(--card);border:1px solid var(--line);border-radius:6px;padding:.6rem .75rem}
.tile .k{color:var(--mute);font-size:.85rem}
.tile .v{font-size:1.2rem;font-weight:600;font-variant-numeric:tabular-nums}
.tile .s{font-size:.8rem;color:var(--mute)}
.scroll{overflow-x:auto;margin:.5rem 0}
table{border-collapse:collapse;width:100%;font-size:.9rem;font-variant-numeric:tabular-nums}
table.narrow{width:auto}
th,td{border-bottom:1px solid var(--line);padding:.35rem .5rem;text-align:left;vertical-align:top}
th{color:var(--mute);font-weight:600}
.bug{background:var(--card);border:1px solid var(--line);border-radius:6px;padding:.75rem;margin:.75rem 0}
.bug dl{display:grid;grid-template-columns:5.5rem 1fr;gap:.25rem .75rem;margin:0;font-size:.92rem}
.bug dt{color:var(--mute)}
.bug dd{margin:0;overflow-wrap:anywhere}
.sub{color:var(--mute);font-size:.88rem}
.note,.cap{color:var(--mute);font-size:.9rem}
.caveat{border-left:3px solid var(--warn);padding:.25rem .6rem;margin:.75rem 0}
.pending{color:var(--warn);font-style:italic}
.stale{color:var(--warn)}
.links{padding-left:1.1rem}
.links a{margin-right:.5rem}
abbr[title]{text-decoration:underline dotted;text-underline-offset:.15em;cursor:help}
.gloss{display:grid;grid-template-columns:minmax(6rem,auto) 1fr;gap:.25rem .75rem;font-size:.92rem}
.gloss dt{font-weight:600}
.gloss dd{margin:0}
@media (max-width:30rem){.gloss{grid-template-columns:1fr}.gloss dd{margin-bottom:.4rem}}
@media (max-width:30rem){.bug dl{grid-template-columns:1fr}.bug dt{margin-top:.25rem}}
:root{--d:#257de0;--i:#f2a600;--i2:#fbd27a;--u:#d6407e;--u2:#ef9cbf;--nr:#8c959f;--ckfg:#fff;--ckfg2:#1b1f24}
@media (prefers-color-scheme:dark){:root{--d:#338ced;--i:#d28e05;--i2:#7a5303;--u:#e24d8b;--u2:#8a2754;--nr:#6e7681;--ckfg:#0d1117;--ckfg2:#0d1117}}
.ck{display:inline-flex;align-items:center;justify-content:center;width:1.15rem;height:1.15rem;border-radius:3px;font:700 .72rem/1 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;vertical-align:-.2rem;flex:none}
.ck-deliberate{background:var(--d);color:var(--ckfg)}
.ck-incidental{background:var(--i);color:var(--ckfg2);box-shadow:inset 0 0 0 2px var(--i2)}
.ck-unchecked{color:var(--ckfg)}
.ck-not-reached{background:transparent;border:1.5px dashed var(--nr);color:var(--mute)}
.ck-not-measured{background:repeating-linear-gradient(45deg,var(--nr) 0 2px,transparent 2px 4px);color:var(--fg)}
.seg.ck-unchecked{background:repeating-linear-gradient(90deg,var(--u) 0 4px,var(--u2) 4px 6px)}
.ck.ck-unchecked{background:var(--u);box-shadow:inset 0 -3px 0 var(--u2)}
.ckh{margin:1.25rem 0 .25rem}
.ckkey{list-style:none;padding:0;margin:.25rem 0 1rem;display:grid;grid-template-columns:repeat(auto-fit,minmax(16rem,1fr));gap:.3rem .75rem;font-size:.88rem}
.ckkey li{display:flex;gap:.4rem;align-items:baseline}
.mod{margin:.5rem 0 1rem}
.mod h4,.fgrid h4{font-size:.95rem;margin:0 0 .3rem;font-weight:600;overflow-wrap:anywhere}
.barrow{display:grid;grid-template-columns:6.5rem 1fr;gap:.15rem .5rem;align-items:center;margin:.2rem 0}
.bl{color:var(--mute);font-size:.82rem}
.bar{display:flex;gap:2px;height:1.3rem;min-width:2px}
.seg{display:block;height:100%;min-width:3px;border-radius:2px}
.seg.ck-deliberate{background:var(--d)}
.seg.ck-incidental{background:repeating-linear-gradient(135deg,var(--i) 0 4px,var(--i2) 4px 7px)}
.seg.ck-not-reached{background:repeating-linear-gradient(135deg,transparent 0 3px,var(--line) 3px 4px);box-shadow:inset 0 0 0 1.5px var(--nr)}
.seg.ck-not-measured{background:repeating-linear-gradient(45deg,var(--nr) 0 2px,transparent 2px 4px)}
.mod.big{background:var(--card);border:1px solid var(--line);border-radius:6px;padding:.5rem .6rem}
.bp{color:var(--fg);font-weight:600}
.bc{grid-column:2;font-size:.82rem;color:var(--mute);font-variant-numeric:tabular-nums;display:flex;flex-wrap:wrap;gap:.15rem .7rem}
.fgrid{border:1px solid var(--line);border-radius:6px;padding:.5rem .6rem;margin:.5rem 0}
.panes{display:grid;grid-template-columns:1fr 1fr;gap:.75rem}
.pl{color:var(--mute);font-size:.8rem;margin-bottom:.15rem}
.cells{display:grid;grid-template-columns:repeat(auto-fill,1.15rem);gap:5px;padding:2px}
.ck.moved{outline:2px solid var(--fg);outline-offset:1px}
@media (max-width:30rem){.panes{grid-template-columns:1fr}.barrow{grid-template-columns:1fr}.bc{grid-column:1}}
@media (forced-colors:active){.ck,.seg{border:1px solid CanvasText}}
"""

PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>{title}</title>
<style>{css}</style>
</head>
<body>
<div class="layout">
{nav}
<main>
<h1>{title}</h1>
{body}
</main>
</div>
</body>
</html>
"""


def render(root, href, repo=None):
    """(html, problems): the page, and each stale, false or disputed record and empty slot, as lines."""
    page = Page(root, href, repo)
    text = page.render()
    return text, problems(root, page.c.stale) + jargon(page) + counts(root, text)


def counts(root, text):
    """Each canonical count (canon.py) the same on this page, RECON, BUILD, PRESENT and Explore (testFramer-1mq.14)."""
    fr = os.path.join(root, ".framer")
    pages = {"REPORT": text}
    # gain.md too: its function row counted functions where the page counted outcomes (panel 2).
    for doc in ("RECON", "BUILD", "PRESENT", "gain"):
        try:
            with open(os.path.join(fr, doc + ".md"), encoding="utf-8") as f:
                pages[doc] = f.read()
        except OSError:
            pass
    facts = docs_layout.factlib.load(root)
    out = [f"REPORT count: {name}:{line}: {msg}" for name, line, msg in canon.check(pages, facts)]
    try:
        with open(os.path.join(fr, "viewer", "explore", "tree.json"), encoding="utf-8") as f:
            tree = json.load(f)
    except (OSError, ValueError):
        tree = None
    if tree:
        out += [f"REPORT count: {p}" for p in canon.check_explore(tree, facts)]
    return out


def jargon(page):
    """Rig jargon on the page with no definition in its Words used on this page (testFramer-1mq.12)."""
    return [f"REPORT jargon: {msg}" for _, msg in docs_layout.jargon_problems(page.words, page.defined)]


def problems(root, stale=None):
    out = [f"REPORT slot '{sid}': {msg}" for sid, msg in docs_layout.layout_problems(root, DOC)]
    out += [f"REPORT prose {rid}: {p}" for rid, p in prose.problems(root, DOC)]
    return list(dict.fromkeys(out))


def main():
    a = sys.argv[1:]
    if len(a) in (3, 4) and a[0] == "render" and os.path.isabs(a[1]):
        root, out = a[1], os.path.abspath(a[2])

        def href(path, frag=""):
            full = os.path.join(root, path)
            if not os.path.exists(full):
                return None
            return os.path.relpath(full, os.path.dirname(out)) + frag
        text, probs = render(root, href, a[3] if len(a) == 4 else None)
        with open(out, "w", encoding="utf-8") as f:
            f.write(text)
        for p in probs:
            print(p)
        print(f"report.py: wrote {out}, {len(probs)} prose problems")
        return 0
    if len(a) == 2 and a[0] == "check" and os.path.isabs(a[1]):
        probs = render(a[1], lambda path, frag="": None)[1]
        for p in probs:
            print(p)
        return 1 if probs else 0
    print(__doc__.split("\n\n")[0], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
