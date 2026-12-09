"""Links from a function name or file:line in rendered text to Explore's code view.

testFramer-1mq.13 [frank 2026-12-08]. A reader who clicks a function name or
a file:line reference in RECON, BUILD, PRESENT, the report page or Explore
sees that function with its real line numbers and the cited lines marked.
The code view lives in explore.js and reads what explore.py writes, so it
works in a static export with no server. Its addresses:

    viewer/index.html#explore/code/<path>              the whole file
    viewer/index.html#explore/code/<path>/<function>   the function, its first line marked
    viewer/index.html#explore/code/<path>/L<a>[-L<b>]  lines a to b in the function that holds
                                                       them, else a window of lines around them

<path> is the file's path from the run root, such as sut/pkg/orders.py.
tree.json's "code" map says what a link may name: each file's line count
and its functions as [name, first line, last line]. explore.py writes it
from the same functions the file view draws, so it stays language-general.

linkify() turns the references in a rendered markdown doc into links:

    sut/pkg/orders.py:12, orders.py:12-14   a file:line, with or without its directory
    total L40, orders.total L40             a function name with the line it starts on
    total(), `total`, orders.total          a function name the SUT has once

A reference the map can't place stays text. A markdown link to a code
file's lines (../sut/pkg/orders.py#L12) becomes a code view link when the
map has the file. check() says what's wrong with a code address, for the
export's link check and docs-check.
"""
import json
import os
import re
import urllib.parse

ROUTE = "#explore/code/"
LINES = re.compile(r"^L(\d+)(?:-L?(\d+))?$")


def enc(s):
    return urllib.parse.quote(s, safe="/._-~")


class Index:
    """tree.json's code map: path -> line count and functions."""

    def __init__(self, tree=None):
        self.files = {}
        self._names = None
        for path, c in ((tree or {}).get("code") or {}).items():
            fns = [(str(f[0]), int(f[1]), int(f[2])) for f in c.get("functions") or [] if len(f) >= 3]
            self.files[path] = {"lines": int(c.get("lines") or 0), "fns": fns, "kind": c.get("kind") or "sut"}

    @classmethod
    def load(cls, explore_dir):
        try:
            with open(os.path.join(explore_dir, "tree.json"), encoding="utf-8") as f:
                return cls(json.load(f))
        except (OSError, ValueError):
            return cls()

    @classmethod
    def for_run(cls, root):
        return cls.load(os.path.join(root, ".framer", "viewer", "explore"))

    def __bool__(self):
        return bool(self.files)

    # --- lookups ---

    def path(self, name):
        """The file a name picks out: a path from the root or from sut/, or a tail only one file has."""
        if name.startswith("./"):
            name = name[2:]
        for cand in (name, "sut/" + name):
            if cand in self.files:
                return cand
        hits = [p for p in self.files if p.endswith("/" + name)]
        return hits[0] if len(hits) == 1 else None

    def fn(self, path, name):
        """(name, first, last) of the function in path that name names, or None."""
        fns = self.files.get(path, {}).get("fns", [])
        exact = [f for f in fns if f[0] == name]
        if exact:
            return exact[0]
        stem = os.path.splitext(os.path.basename(path))[0]
        if "." in name:
            qual, last = name.rsplit(".", 1)
            if qual.split(".")[-1] == stem:
                return self.fn(path, last)
        return None

    def enclosing(self, path, a, b=None):
        """The innermost function that holds lines a to b, or None."""
        b = b or a
        hold = [f for f in self.files.get(path, {}).get("fns", []) if f[1] <= a and b <= f[2]]
        return min(hold, key=lambda f: f[2] - f[1]) if hold else None

    def named(self, name, context=""):
        """(path, fn) for the one SUT function name names, or None. A dotted name's head may
        name the file (stats.greeks). Files the context line names break a tie."""
        cands = []
        for p, c in self.files.items():
            if c["kind"] != "sut":
                continue
            f = self.fn(p, name)
            if f:
                cands.append((p, f))
        if len(cands) > 1 and context:
            near = [(p, f) for p, f in cands if p in context or re.search(r"(?<![\w.])%s\b" % re.escape(os.path.basename(p)), context)]
            if near:
                cands = near
        if len(cands) > 1:
            top = [(p, f) for p, f in cands if "." not in f[0]]
            if top:
                cands = top
        return cands[0] if len(cands) == 1 else None

    # --- addresses ---

    @staticmethod
    def route(path, fn=None, a=None, b=None):
        tail = ""
        if fn:
            tail = "/" + enc(fn)
        elif a:
            tail = "/L%d" % a + ("-L%d" % b if b and b != a else "")
        return ROUTE + enc(path) + tail

    def parse(self, frag):
        """(path, fn, a, b) a code address names, or None. Read the way explore.js reads it."""
        frag = urllib.parse.unquote(frag.lstrip("#"))
        if not frag.startswith(ROUTE[1:]):
            return None
        segs = [s for s in frag[len(ROUTE) - 1:].split("/") if s != ""]
        if not segs:
            return None
        if "/".join(segs) in self.files:
            return "/".join(segs), None, None, None
        last, path = segs[-1], "/".join(segs[:-1])
        m = LINES.match(last)
        if m:
            a = int(m.group(1))
            return path, None, a, int(m.group(2) or a)
        return path, last, None, None

    def check(self, frag):
        """What's wrong with a code address, or None when the code view can show it."""
        got = self.parse(frag)
        if got is None:
            return "not a code address"
        path, fn, a, b = got
        c = self.files.get(path)
        if c is None:
            return "Explore holds no source for %s" % (path or "an empty path")
        if fn is not None and not self.fn(path, fn):
            return "no function %s in %s" % (fn, path)
        if a is not None and not (1 <= a <= b <= c["lines"]):
            return "%s has %d lines, not %s" % (path, c["lines"], "%d-%d" % (a, b) if b != a else a)
        return None

    # --- markdown ---

    def linkify(self, text, viewer="viewer/index.html", up="../", root=None):
        """The doc with each code reference a code view link. viewer is the viewer page from the doc,
        up the run root from the doc. With root, a file:line in a file the map lacks but the run
        has, such as sut/CHANGELOG.md:62, links to that file's lines."""
        if not self.files:
            return text
        out, fence = [], None
        for line in text.split("\n"):
            f = re.match(r"^\s{0,3}(`{3,}|~{3,})", line)
            if f and (fence is None or (f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence))):
                fence = None if fence else f.group(1)
                out.append(line)
            elif fence is not None or line.startswith("#"):
                out.append(line)
            else:
                out.append(self.line(line, viewer, up, root))
        return "\n".join(out)

    SEG = re.compile(r"!?\[(?:[^\[\]]|\[[^\]]*\])*\]\((?:[^()\s]|\([^()\s]*\))*\)|`[^`]+`")
    REF = re.compile(
        r"(?P<fl>(?<![\w/.-])(?P<file>(?:[\w.-]+/)*[\w-][\w.-]*\.[A-Za-z]\w*):(?P<a>\d+)(?:-(?P<b>\d+))?(?!\d))"
        r"|(?P<nl>(?<![\w.])(?P<name>[A-Za-z_][\w.]*\w) L(?P<la>\d+)(?:-L?(?P<lb>\d+))?\b)"
        r"|(?P<call>(?<![\w.])(?P<cname>[A-Za-z_][\w.]*)\(\))"
        r"|(?P<dot>(?<![\w./])(?P<mod>[A-Za-z_]\w*)\.(?P<attr>[A-Za-z_]\w*)\b(?!\w|\(|/|\.\w))")

    def line(self, line, viewer, up, root):
        pieces, last = [], 0
        for m in self.SEG.finditer(line):
            pieces.append(self.plain(line[last:m.start()], viewer, up, root, line))
            seg = m.group(0)
            if seg.startswith("`"):
                pieces.append(self.span(seg, viewer, line, up, root))
            else:
                pieces.append(self.relink(seg, viewer, up))
            last = m.end()
        pieces.append(self.plain(line[last:], viewer, up, root, line))
        return "".join(pieces)

    def ref(self, m, context):
        """The code address a REF match names, or None."""
        if m.group("fl"):
            p = self.path(m.group("file"))
            if not p:
                return None
            a = int(m.group("a"))
            b = int(m.group("b") or a)
            return self.route(p, a=a, b=b) if 1 <= a <= b <= self.files[p]["lines"] else None
        if m.group("nl"):
            name, a = m.group("name"), int(m.group("la"))
            b = int(m.group("lb") or a)
            p = self.path(name)
            if p:
                return self.route(p, a=a, b=b) if 1 <= a <= b <= self.files[p]["lines"] else None
            hits = []
            for q, c in self.files.items():
                f = self.fn(q, name)
                if f and f[1] <= a <= f[2]:
                    hits.append((q, f))
            if len(hits) > 1:
                hits = [h for h in hits if h[0] in context or os.path.basename(h[0]) in context] or hits
            if len(hits) != 1:
                return None
            q, f = hits[0]
            return self.route(q, fn=f[0]) if a == f[1] and b == a else self.route(q, a=a, b=b)
        if m.group("call"):
            got = self.named(m.group("cname"), context)
            return self.route(got[0], fn=got[1][0]) if got else None
        if m.group("dot"):
            mod, attr = m.group("mod"), m.group("attr")
            files = [p for p, c in self.files.items()
                     if c["kind"] == "sut" and os.path.splitext(os.path.basename(p))[0] == mod]
            if len(files) == 1:
                f = self.fn(files[0], attr)
                return self.route(files[0], fn=f[0]) if f else None
        return None

    def plain(self, text, viewer, up, root, context):
        def sub(m):
            r = self.ref(m, context)
            if r:
                return "[%s](%s%s)" % (m.group(0), viewer, r)
            if m.group("fl") and root:
                return self.raw(m, up, root) or m.group(0)
            return m.group(0)
        return self.REF.sub(sub, text)

    def run_file(self, name, root):
        """The run file a name picks out: a path from the root, else a basename only one
        file under sut/ or harness/ has, such as CHANGELOG.md."""
        rel = os.path.normpath(name)
        if rel.startswith(".."):
            return None
        if "/" in rel:
            return rel if os.path.isfile(os.path.join(root, rel)) else None
        if self._names is None:
            self._names = {}
            for top in ("sut", "harness"):
                for dirpath, dirs, names in os.walk(os.path.join(root, top)):
                    dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("node_modules", "__pycache__")]
                    for nm in names:
                        self._names.setdefault(nm, []).append(os.path.relpath(os.path.join(dirpath, nm), root))
        hits = self._names.get(rel, [])
        return hits[0] if len(hits) == 1 else None

    def raw(self, m, up, root):
        """A file:line in a run file the map lacks, as a link to that file's lines."""
        rel = self.run_file(m.group("file"), root)
        if rel is None:
            return None
        full = os.path.join(root, rel)
        try:
            with open(full, "rb") as f:
                count = f.read().rstrip(b"\n").count(b"\n") + 1
        except OSError:
            return None
        a, b = int(m.group("a")), int(m.group("b") or m.group("a"))
        if not 1 <= a <= b <= count:
            return None
        return "[%s](%s%s#L%d%s)" % (m.group(0), up, rel, a, "-L%d" % b if b != a else "")

    def span(self, seg, viewer, context, up="../", root=None):
        tok = seg[1:-1]
        m = self.REF.fullmatch(tok)
        r = self.ref(m, context) if m else None
        if r is None and re.fullmatch(r"[A-Za-z_][\w.]*", tok):
            got = self.named(tok, context)
            r = self.route(got[0], fn=got[1][0]) if got else None
        if r is None and m and m.group("fl") and root:
            got = self.raw(m, up, root)
            return "[%s]%s" % (seg, got[got.index("]") + 1:]) if got else seg
        return "[%s](%s%s)" % (seg, viewer, r) if r else seg

    def relink(self, seg, viewer, up):
        """A link to a code file's lines, ../sut/pkg/x.py#L5, as a code view link."""
        m = re.match(r"^(\[(?:[^\[\]]|\[[^\]]*\])*\])\(([^)#\s]+)#L(\d+)(?:-L?(\d+))?\)$", seg)
        if not m or not m.group(2).startswith(up):
            return seg
        p = os.path.normpath(m.group(2)[len(up):])
        if p not in self.files:
            return seg
        a = int(m.group(3))
        b = int(m.group(4) or a)
        if not 1 <= a <= b <= self.files[p]["lines"]:
            return seg
        return "%s(%s%s)" % (m.group(1), viewer, self.route(p, a=a, b=b))

