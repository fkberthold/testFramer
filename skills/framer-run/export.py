"""Write a static, read-only copy of a finished run for plain hosting.

usage: export.py export <root> <out> [<viewer dir>] [--repo URL]
       export.py check <out>

export copies the viewer, the three docs, expectations.md, picks.md, the
Explore data and each file the docs link to into <out>, which must be new
or empty (testFramer-1mq.3). Then it runs check on <out>.

The harness is the run's product, so every file git tracks under harness/
goes out, harness/run among them. So does each SUT code file Explore's
code view shows, with the SUT's license, so a cited line has its file
beside it. A facts.json over MAX_BYTES goes out as two files: facts.json
with every fact, and docs/facts-lists.json holding each long list value,
which facts.json names in its place.

<out> works from any static server under any sub-path, as GitHub Pages
serves a repo at /<repo>/:
  index.html            the report page (report.py), built from facts and
                        prose records, linking into the viewer and the run
  .nojekyll             so Pages serves files whose names start with _
  framer/               the run's .framer, renamed, since a dot path may not
                        be served: docs, linked files, viewer/
  sut/, harness/, ...   each file a doc links to, at its path in the run
  tour/                 the page scripts: the guided tour's steps.js from
                        layouts/TOUR.json and facts, and tour.js from the
                        rig, which both pages load, and nav.js, which marks
                        the report page's side nav
  export-manifest.tsv   every other file: path, bytes, sha256, why, scrubs
  export-dropped.tsv    each link the export dropped, and why

The tour (testFramer-9hl) walks a reader from the report page into the
viewer and back, one stop at a time, with the stop in the URL as ?tour=N.
A stop whose when fact isn't measured, or whose anchor or route this export
lacks, is left out with a note.

The viewer is the rig's templates/framer/viewer when this file sits in the
rig, else the run's .framer/viewer. <html> gets data-snapshot (the run's
date), data-sut-commit and data-sut, so the page shows a snapshot line and
starts no poll, inbox, Ask or banner.

A link from a copied markdown file is kept, rewritten relative to the copy,
when its target is a text file in the run under MAX_BYTES with no dot
segment past .framer and no private name. Each copied markdown file's own
links are followed the same way. A log comes in only when a doc links that
log. Any other link turns into its text and a line in export-dropped.tsv.
Every copied text file has each absolute host or VM path replaced: a path
through the run becomes <run>/<rest>, any other <path>. A file that still
looks like it holds a credential is dropped.

check proves <out> stands alone: every manifest line matches its file and
no other file is there, every relative link in every markdown file and in
index.html resolves to a file in <out> (a #L line within it, an
#explore/file, test or group address to a key in tree.json, an
#explore/code address to a function or lines tree.json's code map holds),
every chunk tree.json names exists, each tour stop's page, anchor and route
are in the export with every fact its text cites and its jargon defined, and
no file holds an absolute host path, the
viewer token, a credential pattern or the name of the person who directed the
run. Every copied text file outside sut/ says "the user" for that person, and
[user] for the [frank] tag (testFramer-1mq.14). It prints one line a check and exits
1 on any FAIL.
"""
import datetime
import hashlib
import html
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import canon  # noqa: E402
import coderefs  # noqa: E402
import docs_layout  # noqa: E402
import prose  # noqa: E402
import report  # noqa: E402

# What a page says for a prose slot nobody wrote: the docs budget's cut, a
# slot still pending, and a replay's cut, each as the reader sees it.
UNWRITTEN = (docs_layout.CUT, docs_layout.PENDING.strip("_"), docs_layout.REPLAY_CUT.split(". ")[0] + ".")

MAX_BYTES = 1_000_000
FACTS = ".framer/docs/facts.json"
# A fact value over this many bytes of JSON goes to facts-lists.json when facts.json is split.
LIST_BYTES = 2_000
DOCS = ["RECON", "BUILD", "PRESENT"]
# Agent text the viewer reads besides the docs: entries.js reads both.
EXTRA = ["expectations.md", "picks.md"]
IMAGES = {".png", ".jpg", ".jpeg", ".gif", ".webp"}
META = {"export-manifest.tsv", "export-dropped.tsv", ".nojekyll"}

# An absolute path on the host or in the VM. The lookbehinds keep a
# relative path's middle and a URL's host out. A colon may come before one,
# as in json:/home/... or host:/tmp/..., and so may file://. Run demo-qs-1
# leaked the path after --cov-report=json: (testFramer-own.247). scrub and
# check share it, so check fails on any path scrub left.
ABS = re.compile(r"(?<![\w.~$-])(?:(?<!/)|(?<=://))"
                 r"/(?:home|root|tmp|var/tmp|nix|Users|private|run/user|var/folders)/[^\s\"'`<>()\[\]{},;|*]*")
# Segments that mark a path inside a working repo.
RUN_SEG = re.compile(r"/(\.framer|sut|harness|\.venv|\.devbox|\.beads|\.claude)(/|$)")
# Credential shapes that must never go out.
SECRET = re.compile(
    r"sk-ant-[A-Za-z0-9_-]{8,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}"
    r"|xox[abprs]-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----")
# Names that hold run state or secrets, never copied even when linked.
PRIVATE = re.compile(r"(?i)(token|credential|secret|passw|\.pem$|\.key$|id_rsa|id_ed25519|netrc)")
PRIVATE_PATHS = (".framer/inbox.tsv", ".framer/inbox-state.tsv", ".framer/logs/viewer.")
SCHEME = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")
EXPLORE = re.compile(r"^#explore/(file|test|group)/(.+)$")
# The guided tour (testFramer-9hl): where each page sits in the export, and the rig's script.
TOUR_PAGES = {"report": "index.html", "viewer": "framer/viewer/index.html"}
TOUR_JS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tour.js")
# The report page's side nav marks the section in view with this (testFramer-9hl).
NAV_JS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "nav.js")
TOUR_TAGS = '<script src="{up}tour/steps.js{v}"></script>\n<script src="{up}tour/tour.js{v}"></script>\n'


def explore_key(frag):
    """(kind, key) an #explore address names, read the way explore.js's route reads it, or None.

    A test id holds slashes (harness/e2e/test_x.py::test_y) and the route
    joins every segment after test/. A file's key runs to its first mode,
    line or test segment. A group's runs to a trailing mode."""
    m = EXPLORE.match("#" + urllib.parse.unquote(frag))
    if not m:
        return None
    kind, segs = m.group(1), m.group(2).split("/")
    if kind == "file":
        name = []
        for s in segs:
            if s in ("before", "after", "tree", "test") or re.fullmatch(r"L\d+", s):
                break
            name.append(s)
        return kind, "/".join(name)
    if kind == "group" and segs[-1] in ("before", "after", "gain"):
        segs = segs[:-1]
    return kind, "/".join(segs)


def scrub(text):
    """text with each absolute path replaced, and how many were."""
    n = 0

    def one(m):
        nonlocal n
        n += 1
        seg = RUN_SEG.search(m.group(0))
        return "<run>" + m.group(0)[seg.start():] if seg else "<path>"
    return ABS.sub(one, text), n


def person(rel, text):
    """text with the person's name as the user, a tag such as needs-frank included.

    The SUT's own files go out as they are. The run keeps its data as stored."""
    return text if rel == "sut" or rel.startswith("sut/") else canon.data_words(text)


def out_path(rel):
    """Where a run path lands in the export."""
    return "framer" + rel[len(".framer"):] if rel == ".framer" or rel.startswith(".framer/") else rel


# ---- markdown links ----

def code_mask(line):
    """line with each inline code span blanked, so a link inside one is skipped."""
    out, i = list(line), 0
    while True:
        m = re.compile(r"`+").search(line, i)
        if not m:
            return "".join(out)
        end = line.find(m.group(0), m.end())
        if end < 0:
            return "".join(out)
        for k in range(m.start(), end + len(m.group(0))):
            out[k] = " "
        i = end + len(m.group(0))


def links(text):
    """Each link as (line no, start, end, label start, label end, target), in order.

    Inline links and images, [text](target "title"), and reference
    definitions, [id]: target. Fenced code is skipped."""
    found, fence, offset = [], None, 0
    for no, line in enumerate(text.split("\n"), 1):
        f = re.match(r"^\s{0,3}(`{3,}|~{3,})", line)
        if f and (fence is None or f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence)):
            fence = None if fence else f.group(1)
        elif fence is None:
            masked = code_mask(line)
            d = re.match(r"^\s{0,3}\[[^\]]+\]:\s*<?([^\s>]+)>?", masked)
            if d:
                found.append((no, offset, offset + len(line), None, None, d.group(1)))
            else:
                for m in re.finditer(r"!?\[((?:[^\[\]]|\[[^\]]*\])*)\]\(", masked):
                    j, depth = m.end(), 1
                    while j < len(masked) and depth:
                        depth += {"(": 1, ")": -1}.get(masked[j], 0)
                        j += 1
                    if depth:
                        continue
                    inner = line[m.end():j - 1].strip()
                    t = re.match(r"^<([^>]*)>|^(\S+)", inner)
                    if t:
                        found.append((no, offset + m.start(), offset + j, offset + m.start(1), offset + m.end(1),
                                      t.group(1) if t.group(1) is not None else t.group(2)))
        offset += len(line) + 1
    return found


def split_target(target):
    t = urllib.parse.unquote(target)
    path, _, frag = t.partition("#")
    return path.split("?", 1)[0], frag


# ---- export ----

class Export:
    def __init__(self, root, out, viewer, repo=None):
        self.root, self.out, self.viewer, self.repo = root, out, viewer, repo
        self.report_problems = []
        self.files = {}      # export path -> (why, scrubs)
        self.dropped = []    # (from, line, target, reason)
        self.queue = []
        self.copied = {}     # run path -> export path, or None when refused
        self.steps = []      # the guided tour's stops
        self.tour_notes = []

    def write(self, dest, data, why, scrubs=0):
        full = os.path.join(self.out, dest)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "wb") as f:
            f.write(data if isinstance(data, bytes) else data.encode("utf-8"))
        self.files[dest] = (why, scrubs)

    def refuse(self, rel):
        """Why a run path can't go out, or None."""
        segs = rel.split("/")
        if rel.startswith("../") or rel == "..":
            return "outside the run"
        if any(s.startswith(".") for s in (segs[1:] if segs[0] == ".framer" else segs)):
            return "a dot path, which holds run state and static hosts may not serve"
        if PRIVATE.search(segs[-1]) or rel.startswith(PRIVATE_PATHS):
            return "a private file"
        if rel == ".framer/viewer" or rel.startswith(".framer/viewer/"):
            return "viewer files come from the export, not the run"
        full = os.path.join(self.root, rel)
        if os.path.islink(full) and not os.path.realpath(full).startswith(os.path.realpath(self.root) + os.sep):
            return "a link out of the run"
        if os.path.isdir(full):
            return "a directory, which a static host can't list"
        if not os.path.isfile(full):
            return "missing in the run"
        if os.path.getsize(full) > MAX_BYTES:
            return "over %d bytes" % MAX_BYTES
        return None

    def take(self, rel, why):
        """Copy run file rel, scrubbed, and return its export path, or None and a reason."""
        if rel in self.copied:
            return self.copied[rel]
        if rel == FACTS and os.path.isfile(os.path.join(self.root, rel)) and \
                os.path.getsize(os.path.join(self.root, rel)) > MAX_BYTES:
            return self.split_facts()
        reason = self.refuse(rel)
        if reason:
            self.copied[rel] = (None, reason)
            return self.copied[rel]
        with open(os.path.join(self.root, rel), "rb") as f:
            raw = f.read()
        dest = out_path(rel)
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            if posixpath.splitext(rel)[1].lower() not in IMAGES:
                self.copied[rel] = (None, "not text")
                return self.copied[rel]
            self.write(dest, raw, why)
            self.copied[rel] = (dest, None)
            return self.copied[rel]
        if SECRET.search(text):
            self.copied[rel] = (None, "holds what looks like a credential")
            return self.copied[rel]
        self.copied[rel] = (dest, None)
        if rel.endswith(".md"):
            self.queue.append((rel, text, why))
        else:
            clean, n = scrub(text)
            self.write(dest, person(rel, clean), why, n)
        return self.copied[rel]

    def split_facts(self):
        """facts.json as two files under MAX_BYTES: each fact, and each long list value apart.

        Run demo-qs-2's facts.json ran 1.5 MB, so the export dropped it and the
        page's "every number is a fact in facts.json" pointed at nothing."""
        with open(os.path.join(self.root, FACTS), encoding="utf-8") as f:
            facts = json.load(f)
        lists, small = {}, {}
        for k, v in facts.items():
            val = v.get("value") if isinstance(v, dict) else None
            if isinstance(val, (list, dict)) and len(json.dumps(val)) > LIST_BYTES:
                lists[k] = val
                v = dict(v, value=None, value_in="facts-lists.json")
            small[k] = v
        texts = []
        for name, data in (("facts.json", small), ("facts-lists.json", lists)):
            clean, n = scrub(json.dumps(data, separators=(",", ":"), sort_keys=True))
            clean = canon.data_words(clean)
            if len(clean.encode("utf-8")) > MAX_BYTES:
                self.copied[FACTS] = (None, "over %d bytes after a split" % MAX_BYTES)
                return self.copied[FACTS]
            texts.append((name, clean, n))
        for name, clean, n in texts:
            self.write("framer/docs/" + name, clean, "the facts every number on the report page cites, "
                       "split under %d bytes" % MAX_BYTES, n)
        self.copied[FACTS] = ("framer/docs/facts.json", None)
        self.copied[report.FACTS_LISTS] = ("framer/docs/facts-lists.json", None)
        return self.copied[FACTS]

    def product(self):
        """The harness git tracks, and the SUT code Explore shows with the SUT's license."""
        try:
            r = subprocess.run(["git", "ls-files", "-z", "harness"], cwd=self.root, capture_output=True,
                               stdin=subprocess.DEVNULL, timeout=60)
            tracked = [p for p in r.stdout.decode("utf-8", "replace").split("\0") if p] if r.returncode == 0 else []
        except (OSError, subprocess.TimeoutExpired):
            tracked = []
        for rel in tracked:
            if not any(s.startswith(".") for s in rel.split("/")):
                self.take(rel, "the harness, the run's product")
        tree = os.path.join(self.root, ".framer", "viewer", "explore", "tree.json")
        try:
            with open(tree, encoding="utf-8") as f:
                code = coderefs.Index(json.load(f))
        except (OSError, ValueError):
            return
        cited = sorted(p for p in code.files if p.startswith("sut/"))
        for rel in cited:
            self.take(rel, "SUT source a code link cites")
        if cited:
            for name in sorted(os.listdir(os.path.join(self.root, "sut"))):
                if re.match(r"(?i)^(licen[cs]e|copying|notice)(\.\w+)?$", name):
                    self.take("sut/" + name, "the SUT's license, which covers the SUT files here")

    def resolve(self, src, target):
        """The run path a relative or absolute link target names."""
        path, _ = split_target(target)
        if path.startswith("/"):
            root, real = os.path.realpath(self.root), os.path.realpath(path)
            if not (real + "/").startswith(root + "/"):
                return None
            return posixpath.normpath(real[len(root) + 1:] or ".")
        return posixpath.normpath(posixpath.join(posixpath.dirname(src), path))

    def markdown(self, rel, text, why):
        dest = out_path(rel)
        pieces, last = [], 0
        for no, start, end, ls, le, target in links(text):
            if target.startswith("#") or (SCHEME.match(target) and target.split(":", 1)[0].lower() in ("http", "https", "mailto")):
                continue
            reason, new = None, None
            if SCHEME.match(target):
                reason = "a %s: link" % target.split(":", 1)[0]
            else:
                run_path = self.resolve(rel, target)
                _, frag = split_target(target)
                if run_path is None:
                    reason = "an absolute path outside the run"
                elif run_path in (".framer/viewer/index.html", ".framer/viewer"):
                    new = posixpath.relpath("framer/viewer/index.html", posixpath.dirname(dest)) + ("#" + frag if frag else "")
                else:
                    got, reason = self.take(run_path, "linked from " + out_path(rel))
                    if got:
                        new = posixpath.relpath(got, posixpath.dirname(dest)) + ("#" + frag if frag else "")
            if new is not None:
                if ls is None:
                    seg = text[start:end]
                    pieces.append(text[last:start] + seg.replace(target, new, 1))
                else:
                    seg = text[start:end]
                    k = seg.index("](") + 2
                    pieces.append(text[last:start] + seg[:k] + seg[k:].replace(target, new, 1))
                last = end
            else:
                self.dropped.append((out_path(rel), no, target, reason))
                pieces.append(text[last:start] + ("" if ls is None else text[ls:le]))
                last = end
        out = "".join(pieces) + text[last:]
        clean, n = scrub(out)
        self.write(dest, person(rel, clean), why, n)

    def run(self):
        fr = os.path.join(self.root, ".framer")
        for name in DOCS:
            if os.path.isfile(os.path.join(fr, name + ".md")):
                self.take(".framer/%s.md" % name, "doc")
            else:
                self.dropped.append(("framer/viewer/index.html", 0, ".framer/%s.md" % name, "the run didn't write it"))
        for name in EXTRA:
            if os.path.isfile(os.path.join(fr, name)):
                self.take(".framer/" + name, "read by the viewer's entry references")
        # The report page links files of its own (gain.md, the tests, facts.json),
        # so it renders before the queue drains (testFramer-1mq.4).
        self.product()
        page, self.report_problems = report.render(self.root, self.report_href, self.repo)
        while self.queue:
            self.markdown(*self.queue.pop(0))
        self.explore()
        self.steps = self.tour(page)
        self.copy_viewer()
        with open(NAV_JS, encoding="utf-8") as f:
            self.write("tour/nav.js", f.read(), "marks the report page's side nav link for the section in view")
        tags = '<script src="tour/nav.js"></script>\n' + (TOUR_TAGS.format(up="", v="") if self.steps else "")
        page = page.replace("</body>", tags + "</body>", 1)
        self.write("index.html", page, "the report page, from facts and prose records (report.py)")
        self.write(".nojekyll", "", "tells GitHub Pages to serve files as they are")

    def report_href(self, rel, frag=""):
        """The report page's href for run file rel, copying it into the export, or None and a dropped line."""
        if rel == ".framer/viewer/index.html":
            return "framer/viewer/index.html" + frag
        if rel == report.FACTS_LISTS:
            # Written only when the export split facts.json, and then no dropped line.
            self.take(FACTS, "linked from index.html")
            got = (self.copied.get(rel) or (None,))[0]
            return got + frag if got else None
        got, reason = self.take(rel, "linked from index.html")
        if got:
            return got + frag
        self.dropped.append(("index.html", 0, rel + frag, reason))
        return None

    def explore(self):
        src = os.path.join(self.root, ".framer", "viewer", "explore")
        tree = os.path.join(src, "tree.json")
        if not os.path.isfile(tree):
            self.dropped.append(("framer/viewer/index.html", 0, "explore/tree.json", "the run has no Explore data"))
            return
        with open(tree, encoding="utf-8") as f:
            text = f.read()
        data = json.loads(text)
        chunks = [g.get("chunk") for g in (data.get("project") or {}).get("groups") or [] if g.get("chunk")]
        for name, why in [("tree.json", "Explore index")] + [(c, "Explore chunk") for c in chunks]:
            p = posixpath.normpath(name)
            if p.startswith("..") or p.startswith("/"):
                raise SystemExit("export: tree.json names a chunk outside explore/: " + name)
            with open(os.path.join(src, p), encoding="utf-8") as f:
                clean, n = scrub(f.read())
            clean = canon.data_words(clean)
            json.loads(clean)
            self.write("framer/viewer/explore/" + p, clean, why, n)

    def tour(self, page):
        """The guided tour's stops (testFramer-9hl), written to tour/ with the rig's tour.js.

        layouts/TOUR.json with each fact ref filled. A stop whose when fact is
        null or missing is left out, and so is one whose anchor or route this
        export lacks, each with a note."""
        lay = docs_layout.layout("TOUR")
        facts = docs_layout.factlib.load(self.root)
        viewer = {}
        for name in sorted(os.listdir(self.viewer)):
            if name.endswith((".js", ".html")):
                with open(os.path.join(self.viewer, name), encoding="utf-8") as f:
                    viewer[name] = f.read()
        docs = {}
        for name in DOCS:
            got = (self.copied.get(".framer/%s.md" % name) or (None,))[0]
            if got:
                with open(os.path.join(self.out, got), encoding="utf-8") as f:
                    docs[name] = f.read()
        tree = None
        try:
            with open(os.path.join(self.out, "framer/viewer/explore/tree.json"), encoding="utf-8") as f:
                tree = json.load(f)
        except (OSError, ValueError):
            pass
        ctx = tour_context(page, viewer, docs, tree)
        steps = []
        for st in lay["steps"]:
            when = st.get("when") or []
            gone = [k for k in ([when] if isinstance(when, str) else when) if (facts.get(k) or {}).get("value") is None]
            if gone:
                self.tour_notes.append("tour: stop %s left out, %s isn't measured" % (st["id"], gone[0]))
                continue
            s = {"id": st["id"], "page": st["page"], "anchor": st["anchor"]}
            for k in ("route", "title", "text"):
                if st.get(k):
                    s[k] = canon.data_words(scrub(prose.render_text(self.root, facts, st[k]))[0])
            err = tour_problem(s, ctx)
            if err:
                self.tour_notes.append("tour: stop %s left out, %s" % (st["id"], err))
                continue
            steps.append(s)
        for _, msg in docs_layout.jargon_problems(tour_words(steps), lay.get("defines") or []):
            self.tour_notes.append("tour: " + msg)
        if not steps:
            return []
        data = {"start": lay.get("start") or "Take the tour", "pages": TOUR_PAGES,
                "defines": lay.get("defines") or [], "steps": steps}
        self.write("tour/steps.js", "// The guided tour's stops, from layouts/TOUR.json and facts.json (export.py).\n"
                   "window.FRAMER_TOUR = %s;\n" % json.dumps(data, indent=1, sort_keys=True),
                   "the guided tour's stops, from layouts/TOUR.json and facts")
        with open(TOUR_JS, encoding="utf-8") as f:
            self.write("tour/tour.js", f.read(), "the guided tour, from the rig")
        return steps

    def copy_viewer(self):
        stamp = "snap-%d" % int(time.time())
        for dirpath, dirs, names in os.walk(self.viewer):
            dirs[:] = sorted(d for d in dirs if d != "explore")
            for name in sorted(names):
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, self.viewer).replace(os.sep, "/")
                with open(full, "rb") as f:
                    raw = f.read()
                if rel == "index.html":
                    raw = self.index_html(raw.decode("utf-8"), stamp).encode("utf-8")
                self.write("framer/viewer/" + rel, raw, "viewer")

    def index_html(self, text, stamp):
        if 'id="snapshot"' not in text:
            raise SystemExit("export: this viewer predates static export. Run the rig's framer.sh export.")
        env = read_env(os.path.join(self.root, ".framer", "sut.env"))
        commit = env.get("SUT_COMMIT", "")
        url = re.sub(r"\.git$", "", env.get("SUT_URL", ""))
        attrs = ' data-snapshot="%s" data-sut-commit="%s"' % (html.escape(run_date(self.root)),
                                                              html.escape(commit[:12] if re.fullmatch(r"[0-9a-f]{7,64}", commit) else "unknown"))
        if re.fullmatch(r"https://[A-Za-z0-9./_-]+", url):
            attrs += ' data-sut="%s"' % html.escape(url)
        text = re.sub(r"\?v=[\w-]+\"", "?v=%s\"" % stamp, text)
        if self.steps:
            text = text.replace("</body>", TOUR_TAGS.format(up="../../", v="?v=" + stamp) + "</body>", 1)
        return text.replace('<html lang="en">', '<html lang="en"%s>' % attrs, 1)

    def manifest(self):
        rows = ["# path\tbytes\tsha256\twhy\tpaths scrubbed. Every file in the export but this one and export-dropped.tsv."]
        for dest in sorted(self.files):
            if dest in META - {".nojekyll"}:
                continue
            with open(os.path.join(self.out, dest), "rb") as f:
                raw = f.read()
            why, n = self.files[dest]
            rows.append("%s\t%d\t%s\t%s\t%d" % (dest, len(raw), hashlib.sha256(raw).hexdigest(), why, n))
        with open(os.path.join(self.out, "export-manifest.tsv"), "w", encoding="utf-8") as f:
            f.write("\n".join(rows) + "\n")
        rows = ["# from\tline\ttarget\treason. Each link the export dropped. The copy keeps the link's text."]
        rows += ["%s\t%d\t%s\t%s" % (f, no, scrub(t)[0], why) for f, no, t, why in self.dropped]
        with open(os.path.join(self.out, "export-dropped.tsv"), "w", encoding="utf-8") as f:
            f.write("\n".join(rows) + "\n")




def read_env(path):
    """KEY=value lines, the first of each key, without shell quoting."""
    out = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                m = re.match(r"^([A-Z_][A-Z0-9_]*)=(.*)$", line.strip())
                if m and m.group(1) not in out:
                    out[m.group(1)] = m.group(2).strip("'\"")
    except OSError:
        pass
    return out


def run_date(root):
    """The UTC date of the run's first RUN_START. A replay appends a shifted one later."""
    start = read_env(os.path.join(root, ".framer", "run.env")).get("RUN_START", "")
    if not start.isdigit():
        return "an unknown date"
    return datetime.datetime.fromtimestamp(int(start), datetime.timezone.utc).strftime("%Y-%m-%d")


def export(root, out, viewer=None, repo=None):
    root = os.path.realpath(root)
    out = os.path.realpath(out)
    if not os.path.isdir(os.path.join(root, ".framer")):
        raise SystemExit("export: %s isn't a working repo, it has no .framer" % root)
    if out == root or out.startswith(root + os.sep):
        raise SystemExit("export: write the export outside the run, not in %s" % out)
    if os.path.exists(out) and (not os.path.isdir(out) or os.listdir(out)):
        raise SystemExit("export: %s exists and isn't empty. Pick a new directory." % out)
    if viewer is None:
        rig = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "templates", "framer", "viewer")
        viewer = rig if os.path.isfile(os.path.join(rig, "index.html")) else os.path.join(root, ".framer", "viewer")
    os.makedirs(out, exist_ok=True)
    ex = Export(root, out, viewer, repo)
    ex.run()
    ex.manifest()
    token = ""
    try:
        with open(os.path.join(root, ".framer", "logs", "viewer.token"), encoding="utf-8") as f:
            token = f.read().strip()
    except OSError:
        pass
    print("export: wrote %d files to %s, dropped %d links. Review export-manifest.tsv before publishing." %
          (len(ex.files), out, len(ex.dropped)))
    for p in ex.report_problems:
        print("note " + p)
    print("export: the guided tour has %d stops." % len(ex.steps))
    for p in ex.tour_notes:
        print("note " + p)
    print("export: the report page has %d prose problems. report.py check ROOT must pass before publishing."
          % len(ex.report_problems))
    return check(out, token)


# ---- the guided tour (testFramer-9hl) ----

def slug(text):
    """A doc section's id, as viewer.js's slug makes it from the heading."""
    return re.sub(r"[^\w\- ]+", "", text.strip().lower(), flags=re.A).replace(" ", "-")


def tree_index(data):
    """({file, test, group: keys}, code index): what Explore's addresses can name in tree.json."""
    keys = {"file": set(), "test": set(), "group": set()}
    for t in data.get("tests") or []:
        # explore.js finds a test by its key, its id (file::name) or its name
        # (findTest). The docs link the id (testFramer-1mq.4).
        keys["test"].update(str(t[k]) for k in ("key", "id", "name") if t.get(k))
    for g in (data.get("project") or {}).get("groups") or []:
        keys["group"].add(str(g.get("id")))
        for fl in g.get("files") or []:
            keys["file"].update({str(fl.get("key") or fl.get("path")), str(fl.get("path"))})
    return keys, coderefs.Index(data)


def tour_context(page, viewer, docs, tree):
    """What a tour stop may point at: the report page's blocks and sections, the viewer's
    data-tour names, each doc's sections and Explore's keys."""
    keys, code = tree_index(tree) if tree else ({"file": set(), "test": set(), "group": set()}, coderefs.Index())
    names = set()
    for text in viewer.values():
        names.update(re.findall(r'dataset\.tour = "([\w-]+)"', text))
        names.update(re.findall(r'data-tour="([\w-]+)"', text))
    return {"blocks": {html.unescape(b) for b in re.findall(r'data-block="([^"]+)"', page)},
            "ids": set(re.findall(r'<section id="([^"]+)"', page)), "names": names,
            "docs": {d: {slug(h) for h in re.findall(r"^## (.+)$", t, re.M)} for d, t in docs.items()},
            "keys": keys, "code": code}


def tour_problem(s, ctx):
    """What keeps a tour stop from working in this export, or None."""
    if s.get("page") not in TOUR_PAGES:
        return "page %s isn't report or viewer" % s.get("page")
    for k in ("title", "text", "route"):
        if "no such fact" in (s.get(k) or ""):
            return "its %s cites a fact facts.json lacks: %s" % (k, s[k][:120])
    if not s.get("title") or not s.get("text"):
        return "it has no title or text"
    kind, _, name = (s.get("anchor") or "").partition(":")
    route = s.get("route") or ""
    if kind != s["page"]:
        return "anchor %s isn't on the %s page" % (s.get("anchor"), s["page"])
    if kind == "report":
        if name not in ctx["blocks"]:
            return "the report page has no data-block %s" % name
        if route and route not in ctx["ids"]:
            return "the report page has no section %s" % route
        return None
    doc, _, sec = name.partition("/")
    if sec and sec not in ctx["docs"].get(doc, set()):
        return "framer/%s.md has no section %s" % (doc, sec)
    if not sec and name not in ctx["names"]:
        return "the viewer sets no data-tour %s" % name
    if route.startswith("explore/code/"):
        err = ctx["code"].check(route)
        return "route %s: %s" % (route, err) if err else None
    if route.startswith("explore/"):
        e = explore_key(route)
        if e and e[1] not in ctx["keys"][e[0]]:
            return "route %s: Explore %s not in tree.json" % (route, e[0])
        return None
    d, _, sec = route.partition("/")
    if route and d not in DOCS:
        return "route %s names no doc or Explore view" % route
    if sec and sec not in ctx["docs"].get(d, set()):
        return "route %s: framer/%s.md has no section %s" % (route, d, sec)
    return None


def tour_words(steps):
    """Each stop's title and text, a line each, for the jargon check."""
    return "\n".join("%s\n%s" % (s.get("title", ""), s.get("text", "")) for s in steps)


def tour_check(out, present, keys, code, say):
    """Each tour stop works in <out>: its page, anchor and route are there, its text has every
    fact, its jargon is defined, and both pages load the tour under a CSP that allows it."""
    if "tour/steps.js" not in present:
        say("note", "tour: no tour/steps.js, so the pages have no tour")
        return
    with open(os.path.join(out, "tour/steps.js"), encoding="utf-8") as f:
        m = re.search(r"window\.FRAMER_TOUR = (\{.*\});\s*$", f.read(), re.S)
    try:
        data = json.loads(m.group(1)) if m else None
    except ValueError:
        data = None
    if not isinstance(data, dict) or not data.get("steps"):
        say("FAIL", "tour: tour/steps.js sets no window.FRAMER_TOUR with steps")
        return
    say("ok" if "tour/tour.js" in present else "FAIL", "tour: tour/tour.js is there")
    pages = {}
    for kind, p in TOUR_PAGES.items():
        if p not in present or (data.get("pages") or {}).get(kind) != p:
            say("FAIL", "tour: the %s page %s isn't in the export or steps.js" % (kind, p))
            continue
        with open(os.path.join(out, p), encoding="utf-8") as f:
            pages[kind] = f.read()
        up = "../" * p.count("/")
        loads = all(re.search(r'<script src="%stour/%s(\?v=[\w-]+)?"></script>' % (re.escape(up), re.escape(n)),
                              pages[kind]) for n in ("steps.js", "tour.js"))
        say("ok" if loads else "FAIL", "tour: %s loads tour/steps.js and tour/tour.js" % p)
        csp = re.search(r'<meta http-equiv="Content-Security-Policy" content="([^"]*)"', pages[kind])
        say("ok" if csp and "script-src 'self'" in csp.group(1) else "FAIL",
            "tour: %s allows same-origin script in its Content-Security-Policy" % p)
    viewer = {}
    for p in sorted(present):
        if p.startswith("framer/viewer/") and p.count("/") == 2 and p.endswith((".js", ".html")):
            with open(os.path.join(out, p), encoding="utf-8") as f:
                viewer[p] = f.read()
    docs = {}
    for d in DOCS:
        if "framer/%s.md" % d in present:
            with open(os.path.join(out, "framer/%s.md" % d), encoding="utf-8") as f:
                docs[d] = f.read()
    ctx = tour_context(pages.get("report", ""), viewer, docs, None)
    ctx["keys"], ctx["code"] = keys, code
    for i, s in enumerate(data["steps"], 1):
        err = tour_problem(s, ctx)
        say("FAIL" if err else "ok", "tour: stop %d, %s, %s" % (i, s.get("id"), err or "found"))
    probs = docs_layout.jargon_problems(tour_words(data["steps"]), data.get("defines") or [])
    for _, msg in probs:
        say("FAIL", "tour jargon: " + msg)
    say("ok" if not probs else "FAIL", "tour: %d stops, %d undefined terms" % (len(data["steps"]), len(probs)))


# ---- check ----

def check(out, token=""):
    out = os.path.realpath(out)
    lines, fails = [], 0

    def say(kind, msg):
        nonlocal fails
        fails += kind == "FAIL"
        lines.append("%s %s" % (kind, msg))

    present = set()
    for dirpath, dirs, names in os.walk(out):
        for name in names:
            present.add(os.path.relpath(os.path.join(dirpath, name), out).replace(os.sep, "/"))
    listed = {}
    try:
        with open(os.path.join(out, "export-manifest.tsv"), encoding="utf-8") as f:
            for row in f:
                if row.startswith("#") or not row.strip():
                    continue
                p, size, sha, why, _ = row.rstrip("\n").split("\t")
                listed[p] = (int(size), sha, why)
    except OSError:
        say("FAIL", "no export-manifest.tsv")
    for p in sorted(present - set(listed) - {"export-manifest.tsv", "export-dropped.tsv"}):
        say("FAIL", "manifest: %s is in the export but not the manifest" % p)
    for p, (size, sha, why) in sorted(listed.items()):
        if p not in present:
            say("FAIL", "manifest: %s is listed but missing" % p)
            continue
        with open(os.path.join(out, p), "rb") as f:
            raw = f.read()
        if len(raw) != size or hashlib.sha256(raw).hexdigest() != sha:
            say("FAIL", "manifest: %s doesn't match its line" % p)
    say("ok", "manifest: %d files listed, %d present" % (len(listed), len(present - {"export-manifest.tsv", "export-dropped.tsv"})))

    # Privacy: nothing private by name or content.
    hits = 0
    for p in sorted(present):
        segs = p.split("/")
        if p != ".nojekyll" and any(s.startswith(".") for s in segs):
            say("FAIL", "privacy: %s is a dot path" % p)
            hits += 1
        if PRIVATE.search(segs[-1]) or p.startswith(("framer/inbox", "framer/logs/viewer.")):
            say("FAIL", "privacy: %s has a private name" % p)
            hits += 1
        if p.startswith("framer/logs/") and not listed.get(p, (0, "", ""))[2].startswith("linked from"):
            say("FAIL", "privacy: %s is a log no doc links" % p)
            hits += 1
        with open(os.path.join(out, p), "rb") as f:
            raw = f.read()
        text = raw.decode("utf-8", "replace")
        for m in ABS.finditer(text):
            say("FAIL", "privacy: %s holds the absolute path %s" % (p, m.group(0)[:80]))
            hits += 1
        if SECRET.search(text):
            say("FAIL", "privacy: %s holds a credential pattern" % p)
            hits += 1
        if token and token in text:
            say("FAIL", "privacy: %s holds the viewer token" % p)
            hits += 1
        m = canon.PERSON.search(text)
        if m:
            say("FAIL", "privacy: %s names the person who directed the run: %s" % (p, text[max(0, m.start() - 30):m.end() + 30].replace("\n", " ")))
            hits += 1
    say("ok" if not hits else "FAIL", "privacy: %d files scanned, %d hits" % (len(present), hits))

    # Unwritten prose: a page that still says a slot wasn't written isn't
    # ready to publish. Run bp-pc2's report page went out with four "Not
    # written" leads, and only report.py check noticed (testFramer-1mq.5).
    holes = 0
    for p in sorted(x for x in present if x.endswith((".md", ".html"))):
        with open(os.path.join(out, p), encoding="utf-8", errors="replace") as f:
            for no, line in enumerate(f, 1):
                for words in UNWRITTEN:
                    if words in html.unescape(line):
                        say("FAIL", "unwritten: %s:%d still says %s" % (p, no, words))
                        holes += 1
    say("ok" if not holes else "FAIL", "unwritten: %d pages scanned, %d unwritten slots" %
        (sum(1 for x in present if x.endswith((".md", ".html"))), holes))

    # The viewer: snapshot mode, its assets and its data.
    vdir = "framer/viewer/"
    index = os.path.join(out, vdir, "index.html")
    tree_keys = {"file": set(), "test": set(), "group": set()}
    code = coderefs.Index()
    if not os.path.isfile(index):
        say("FAIL", "viewer: no %sindex.html" % vdir)
    else:
        with open(index, encoding="utf-8") as f:
            page = f.read()
        say("ok" if re.search(r"<html[^>]* data-snapshot=", page) else "FAIL", "viewer: index.html is in snapshot mode")
        say("ok" if re.search(r'<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'self\';', page)
            else "FAIL", "viewer: index.html keeps its Content-Security-Policy")
        for ref in re.findall(r'(?:src|href)="([^"#]+)', page):
            target = posixpath.normpath(posixpath.join(vdir, ref.split("?", 1)[0]))
            if SCHEME.match(ref) and not ref.startswith("data:"):
                say("FAIL", "viewer: index.html loads %s from off the site" % ref)
            elif not ref.startswith("data:"):
                say("ok" if target in present else "FAIL", "viewer asset %s" % target)
        for name in DOCS + ["expectations", "picks"]:
            p = "framer/%s.md" % name
            say("ok" if p in present else "note", "viewer fetch %s%s" % (p, "" if p in present else ", absent, so its tab says the run didn't write it" if name in DOCS else ", absent"))
        tree = vdir + "explore/tree.json"
        if tree not in present:
            say("note", "viewer fetch %s, absent, so Explore says it has no data" % tree)
        else:
            with open(os.path.join(out, tree), encoding="utf-8") as f:
                data = json.load(f)
            say("ok", "viewer fetch " + tree)
            tree_keys, code = tree_index(data)
            for g in (data.get("project") or {}).get("groups") or []:
                if g.get("chunk"):
                    c = posixpath.normpath(vdir + "explore/" + g["chunk"])
                    say("ok" if c in present else "FAIL", "viewer fetch %s, group %s's chunk" % (c, g.get("id")))

    # Every link in every markdown file and in the front page.
    n = 0
    for p in sorted(present):
        if p.endswith(".md"):
            with open(os.path.join(out, p), encoding="utf-8") as f:
                found = [(no, t) for no, _, _, _, _, t in links(f.read())]
        elif p == "index.html":
            with open(os.path.join(out, p), encoding="utf-8") as f:
                found = [(0, t) for t in re.findall(r'href="([^"]+)"', f.read())]
        else:
            continue
        for no, target in found:
            n += 1
            where = "%s:%d" % (p, no)
            if target.startswith("#"):
                say("ok", "link %s -> %s, an anchor in the page" % (where, target))
                continue
            if SCHEME.match(target):
                kind = target.split(":", 1)[0].lower()
                say("ok" if kind in ("http", "https", "mailto") else "FAIL", "link %s -> %s, off the site" % (where, target))
                continue
            path, frag = split_target(target)
            dest = posixpath.normpath(posixpath.join(posixpath.dirname(p), path))
            if path.startswith("/") or dest.startswith(".."):
                say("FAIL", "link %s -> %s leaves the export" % (where, target))
                continue
            if dest not in present:
                say("FAIL", "link %s -> %s, no file %s" % (where, target, dest))
                continue
            m = re.fullmatch(r"L(\d+)(?:-L?(\d+))?", frag)
            e = explore_key(frag)
            srcm = re.fullmatch(r"src/(.+?)(?:/L(\d+)(?:-L?(\d+))?)?", frag)
            if srcm and dest == vdir + "index.html":
                # The viewer opens it in its source panel, relative to the docs (framer/).
                f = posixpath.normpath(posixpath.join("framer", srcm.group(1)))
                if f.startswith("..") or f not in present:
                    say("FAIL", "link %s -> %s, no file %s for the source panel" % (where, target, f))
                elif srcm.group(2):
                    with open(os.path.join(out, f), "rb") as fh:
                        count = fh.read().count(b"\n") + 1
                    hi = int(srcm.group(3) or srcm.group(2))
                    say("ok" if hi <= count else "FAIL", "link %s -> %s, source panel line %d of %d" % (where, target, hi, count))
                else:
                    say("ok", "link %s -> %s, source panel" % (where, target))
                continue
            if frag.startswith("explore/code/") and dest == vdir + "index.html":
                # The code view (testFramer-1mq.13) shows what tree.json's code map holds.
                err = code.check(frag)
                say("FAIL" if err else "ok", "link %s -> %s, Explore code %s" % (where, target, err or "found"))
            elif m:
                with open(os.path.join(out, dest), "rb") as f:
                    count = f.read().count(b"\n") + 1
                hi = int(m.group(2) or m.group(1))
                say("ok" if hi <= count else "FAIL", "link %s -> %s, line %d of %d" % (where, target, hi, count))
            elif e and dest == vdir + "index.html":
                kind, key = e
                say("ok" if key in tree_keys[kind] else "FAIL",
                    "link %s -> %s, Explore %s %s" % (where, target, kind, "found" if key in tree_keys[kind] else "not in tree.json"))
            else:
                say("ok", "link %s -> %s" % (where, target))
    # Each script the report page loads is in the export, never off the site.
    if "index.html" in present:
        with open(os.path.join(out, "index.html"), encoding="utf-8") as f:
            for src in re.findall(r'<script src="([^"]+)"', f.read()):
                p = posixpath.normpath(src.split("?", 1)[0])
                say("ok" if not SCHEME.match(src) and p in present else "FAIL", "page script " + p)
    tour_check(out, present, tree_keys, code, say)
    lines.append("link check: %d links, %d checks failed" % (n, fails))
    print("\n".join(lines))
    return 1 if fails else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    repo = None
    if "--repo" in a:
        i = a.index("--repo")
        repo = a[i + 1] if i + 1 < len(a) else None
        a = a[:i] + a[i + 2:]
        if not repo or not re.fullmatch(r"https://[A-Za-z0-9./_-]+", repo):
            sys.exit("export: --repo takes an https URL")
    if len(a) in (3, 4) and a[0] == "export":
        sys.exit(export(*a[1:], repo=repo))
    if len(a) == 2 and a[0] == "check":
        sys.exit(check(a[1]))
    sys.exit(__doc__.split("\n\n")[1])
