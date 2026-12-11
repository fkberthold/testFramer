#!/usr/bin/env python3
"""The hand-back's file work (testFramer-6w8.16). handback.sh calls it.

usage: handback.py rewrite ROOT CLONE MOVED TESTS
       handback.py deps CLONE TREE MOVED
       handback.py depcheck BEFORE AFTER SPEC...
       handback.py summary ROOT STATE OUT

People want the tests a run wrote merged into their own repo, so each one
has to read like theirs and run under their entry point. MOVED is a TSV of
"<path in the working repo> TAB <path in the clone>" for each file the
hand-back moved.

rewrite turns the rig's plumbing in each moved file into the project's own:
- A provenance block (Driver, Proves, Oracle, Kind, Reference lines, in a
  docstring or a comment block) becomes one "Source:" comment above the
  test, naming the doc, docstring, commit or issue its Oracle entries
  cite in .framer/expectations.md. A docstring that held only the block
  keeps its Proves line.
- FRAMER_SUT, which harness/run sets to sut/, becomes the repo root found
  from the test file's own path.
- A pytest xfail turns strict, and its reason names the source and the
  issue in place of the rig's entry ids and sut/ paths.
It appends "<file>::<test> TAB <source> TAB <bug reason>" to TESTS and
prints a "left:" line for each rig name still in a file.

deps prints "<manifest> TAB <package>" for each package the moved tests
need that the project's manifest doesn't declare: lines of
harness/**/requirements*.txt for Python, a JS file's bare imports for JS
as <name>@<version>, the version from harness/package.json or
harness/<layer>/package.json (testFramer-6w8.28). A package it can't add
gets a third column saying why: no manifest, or no version in the harness.

depcheck exits 0 when AFTER is BEFORE plus the new packages, each at the
version its spec gives, else prints why and exits 1. A line may gain a
trailing comma.

summary reads what handback.sh left in STATE, judges the install and the
entry point run against recon's baseline, and writes OUT/SUMMARY.md and
OUT/result. It prints one line and exits 0 when the hand-back passed, 1
when it failed.
"""
import ast
import collections
import difflib
import glob
import json
import os
import re
import sys

KEYS = ("Driver", "Proves", "Oracle", "Kind", "Reference")
PROV_RE = re.compile(r"^\s*(Driver|Proves|Oracle|Kind|Reference):\s?(.*?)\s*$")
CPROV_RE = re.compile(r"^(\s*)(//|#|\*)\s*(Driver|Proves|Oracle|Kind|Reference):\s?(.*?)\s*$")
ENTRY = r"(?:doc|inv|dict|char)-[A-Za-z0-9_.-]*[A-Za-z0-9]"
ENTRY_RE = re.compile(r"^" + ENTRY + r"$")
ENTRY_ANY = re.compile(r"(?<![\w-])" + ENTRY + r"(?![\w-])")
URL_RE = re.compile(r"https?://[^\s\"'<>)]+")
ISSUE_RE = re.compile(r"https?://[^\s\"'<>)]+/(?:issues|pull)/\d+")
SUT_RE = re.compile(r"(?<![\w/.-])sut/")
JS_EXT = (".js", ".mjs", ".cjs", ".jsx", ".ts", ".mts", ".cts", ".tsx")
NODE_BUILTINS = set("""assert async_hooks buffer child_process cluster console constants crypto dgram
diagnostics_channel dns domain events fs http http2 https inspector module net os path perf_hooks process
punycode querystring readline repl stream string_decoder sys test timers tls trace_events tty url util v8 vm
wasi worker_threads zlib""".split())


def read(path):
    try:
        with open(path, encoding="utf-8", errors="surrogateescape") as f:
            return f.read()
    except OSError:
        return None


def write(path, text):
    with open(path, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write(text)


def tsv(path, n):
    out = []
    for line in (read(path) or "").splitlines():
        if line.strip():
            out.append((line.split("\t") + [""] * n)[:n])
    return out


# ---- sources ----

class Sources:
    """Expectation entries from .framer/expectations.md, for Source lines."""

    def __init__(self, root):
        self.entries, self.later = {}, {}
        cur = None
        for line in (read(os.path.join(root, ".framer", "expectations.md")) or "").splitlines():
            m = re.match(r"^### (" + ENTRY + r")\b", line)
            if m:
                cur = self.entries.setdefault(m.group(1), {})
                continue
            if line.startswith("#"):
                cur = None
                continue
            if cur is not None and ":" in line:
                k, v = line.split(":", 1)
                cur.setdefault(k.strip(), v.strip())
        for eid, f in self.entries.items():
            sup = (f.get("Supersedes") or "").split()
            if sup:
                self.later[sup[0].rstrip(",")] = eid

    def entry(self, eid):
        seen = set()
        while eid in self.later and eid not in seen:
            seen.add(eid)
            eid = self.later[eid]
        return self.entries.get(eid)

    def of_entry(self, eid):
        """(sources, issue URL) one entry cites."""
        e = self.entry(eid)
        if not e:
            return [], None
        out, issue = [], None
        src = clean(e.get("Source", ""))
        if src and not looks_cited(src):
            src = "a walkthrough of the system" if eid.startswith("dict-") else src
        if src:
            out.append(src)
        for k in ("Issue", "Source"):
            m = ISSUE_RE.search(e.get(k, ""))
            if m:
                issue = issue or m.group(0)
                if m.group(0) not in out and not any(m.group(0) in s for s in out):
                    out.append(m.group(0))
        return out, issue

    def resolve(self, fields):
        """(sources, issue URL) for one provenance block."""
        srcs, issue = [], None

        def add(s):
            if s and s not in srcs:
                srcs.append(s)

        for tok in tokens(fields.get("Oracle", "")):
            if ENTRY_RE.match(tok):
                s, i = self.of_entry(tok)
                for x in s:
                    add(x)
                issue = issue or i
            elif tok.startswith("docstring "):
                add("docstring " + clean(tok[len("docstring "):]))
            elif tok.startswith("definition "):
                ref = fields.get("Reference", "").strip()
                add(tok + (", " + ref if ref else ""))
            elif URL_RE.match(tok) or tok.startswith(("commit ", "issue ")):
                add(clean(tok))
        for tok in tokens(fields.get("Driver", "")):
            if URL_RE.match(tok) or tok.startswith(("commit ", "issue ")):
                add(clean(tok))
        for s in srcs:
            m = ISSUE_RE.search(s)
            if m:
                issue = issue or m.group(0)
        if not srcs:
            kind = fields.get("Kind", "")
            srcs = ["current behavior, a characterization test"] if "char" in kind else ["none recorded"]
        return srcs, issue

    def of_id(self, eid):
        s, _ = self.of_entry(eid)
        return s[0] if s else ""


def tokens(text):
    """Comma separated items, a comma inside double quotes kept."""
    return [t.strip() for t in re.findall(r'(?:"[^"]*"|[^,])+', text or "") if t.strip()]


def clean(s):
    s = re.sub(r"\s*\(read [^)]*\)", "", s.strip())
    return SUT_RE.sub("", s).strip()


def looks_cited(s):
    return bool(URL_RE.match(s) or s.startswith(("commit ", "docstring ")) or re.match(r"^[\w./-]+(:\d+(-\d+)?)?$", s))


def plain(s):
    """Text safe inside a quoted string literal."""
    return re.sub(r"[\"'\\`$]", "", s)


# ---- rewrite ----

def root_expr(dst):
    rel = os.path.relpath(".", os.path.dirname(dst) or ".")
    if rel == ".":
        return "os.path.dirname(os.path.abspath(__file__))"
    return 'os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "%s"))' % rel


PY_ENV = re.compile(r"""(?:\bos\.)?\benviron\s*\[\s*(['"])FRAMER_SUT\1\s*\]"""
                    r"""|(?:\bos\.)?\benviron\.get\(\s*(['"])FRAMER_SUT\2\s*(?:,[^()]*)?\)"""
                    r"""|\bos\.getenv\(\s*(['"])FRAMER_SUT\3\s*(?:,[^()]*)?\)""")
JS_ENV = re.compile(r"""\bprocess\.env\.FRAMER_SUT\b|\bprocess\.env\[\s*(['"])FRAMER_SUT\1\s*\]""")


def ensure_import_os(text):
    if re.search(r"^\s*import\s+(?:[\w.]+\s*,\s*)*os\b", text, re.M):
        return text
    try:
        tree = ast.parse(text)
    except SyntaxError:
        return "import os\n" + text
    at = 0
    for i, node in enumerate(tree.body):
        doc = i == 0 and isinstance(node, ast.Expr) and isinstance(getattr(node, "value", None), ast.Constant) \
            and isinstance(node.value.value, str)
        future = isinstance(node, ast.ImportFrom) and node.module == "__future__"
        if doc or future:
            at = node.end_lineno
        else:
            break
    lines = text.split("\n")
    lines[at:at] = ["import os"]
    return "\n".join(lines)


def fix_reason(text, src, issue):
    """An xfail reason with sources in place of entry ids and paths from the repo root."""
    m = re.match(r"^\s*((?:" + ENTRY + r"[\s,]*)+)(?:real bug)\s*:?\s*(.*)$", text)
    if m:
        cites = [plain(src.of_id(e)) for e in ENTRY_ANY.findall(m.group(1))]
        cites = [c for c in cites if c]
        out = "real bug: " + SUT_RE.sub("", m.group(2)).strip()
        if cites:
            out += ", expected per " + " and ".join(dict.fromkeys(cites))
    else:
        out = SUT_RE.sub("", ENTRY_ANY.sub(lambda x: plain(src.of_id(x.group(0))) or x.group(0), text))
    if issue and issue not in out:
        out += " " + issue
    return out


REASON_RE = re.compile(r"""\breason\s*=\s*(?P<p>[rRuU]?)(?P<q>["'])(?P<t>(?:\\.|(?!(?P=q)).)*)(?P=q)""")


def fix_xfail(seg, src, issue):
    """(decorator text with a strict xfail, its reason) or (seg, None)."""
    if not re.search(r"\bxfail\b", seg):
        return seg, None
    if re.search(r"\bstrict\s*=\s*False\b", seg):
        seg = re.sub(r"\bstrict\s*=\s*False\b", "strict=True", seg)
    elif not re.search(r"\bstrict\s*=", seg):
        if re.search(r"\bxfail\s*\(", seg):
            seg = re.sub(r"\bxfail\s*\(\s*(\))?", lambda m: "xfail(strict=True)" if m.group(1) else "xfail(strict=True, ",
                         seg, count=1)
        else:
            seg = re.sub(r"\bxfail\b", "xfail(strict=True)", seg, count=1)
    reason = [""]

    def sub(m):
        reason[0] = fix_reason(m.group("t"), src, issue)
        return "reason=%s%s%s%s" % (m.group("p"), m.group("q"), reason[0], m.group("q"))

    seg = REASON_RE.sub(sub, seg, count=1)
    return seg, reason[0] or "expected failure"


def new_docstring(lines, ds, fields, single_stmt):
    """The docstring's lines with the block gone, or [] to drop it."""
    seg = lines[ds.lineno - 1:ds.end_lineno]
    col, ecol = ds.col_offset, ds.end_col_offset
    indent = seg[0][:col]
    tail = seg[-1][ecol:]
    lit = "\n".join(seg)[col:len("\n".join(seg)) - len(tail)]
    m = re.match(r'([rRuU]*)("""|\'\'\'|"|\')', lit)
    if not m or not lit.endswith(m.group(2)):
        return None
    pre, q = m.group(1), m.group(2)
    body = lit[len(pre) + len(q):len(lit) - len(q)].split("\n")
    keep = [x for x in body if not PROV_RE.match(x)]
    while keep and not keep[0].strip():
        keep.pop(0)
    while keep and not keep[-1].strip():
        keep.pop()
    out = []
    for x in keep:
        if x.strip() or (out and out[-1].strip()):
            out.append(x.rstrip())
    if not out:
        proves = fields.get("Proves", "").strip()
        if proves:
            proves = proves[0].upper() + proves[1:]
            out = [proves if proves[-1] in ".!?" else proves + "."]
    if not out:
        return [indent + "pass" + tail] if single_stmt else []
    if len(out) == 1:
        return [indent + pre + q + out[0].strip() + q + tail]
    return [indent + pre + q + out[0].strip()] + out[1:] + [indent + q + tail]


def py_pass(text, dst, src, rows):
    """The provenance docstrings and xfails of a Python file, rewritten."""
    try:
        tree = ast.parse(text)
    except SyntaxError:
        return text
    lines = text.split("\n")
    edits = []
    found = []
    for node in ast.walk(tree):
        if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        b0 = node.body[0] if node.body else None
        ds = b0 if isinstance(b0, ast.Expr) and isinstance(getattr(b0, "value", None), ast.Constant) \
            and isinstance(b0.value.value, str) else None
        fields = {}
        if ds is not None:
            for line in ds.value.value.splitlines():
                m = PROV_RE.match(line)
                if m:
                    fields.setdefault(m.group(1), m.group(2))
        decos = [d for d in node.decorator_list if re.search(r"\bxfail\b", ast.get_source_segment(text, d) or "")]
        if not fields and not decos:
            continue
        srcs, issue = src.resolve(fields) if fields else (None, None)
        bug = None
        for d in decos:
            a, b = d.lineno - 1, d.end_lineno
            seg, why = fix_xfail("\n".join(lines[a:b]), src, issue)
            bug = bug or why
            edits.append((a, b, seg.split("\n")))
        if fields:
            new = new_docstring(lines, ds, fields, len(node.body) == 1)
            if new is not None:
                edits.append((ds.lineno - 1, ds.end_lineno, new))
            start = (node.decorator_list[0].lineno if node.decorator_list else node.lineno) - 1
            # A decorator's line starts with @ one column left of the expression.
            ind = re.match(r"\s*", lines[start]).group(0)
            edits.append((start, start, [ind + "# Source: " + ", ".join(srcs)]))
        found.append((node.lineno, node, srcs, bug))
    for _, node, srcs, bug in sorted(found, key=lambda x: x[0]):
        rows.append((dst + "::" + qualname(tree, node), ", ".join(srcs) if srcs else "", bug or ""))
    for a, b, new in sorted(edits, key=lambda e: (e[0], e[1]), reverse=True):
        lines[a:b] = new
    return "\n".join(lines)


def qualname(tree, target):
    for node in ast.walk(tree):
        if isinstance(node, ast.ClassDef) and target in node.body:
            return node.name + "::" + target.name
    return target.name


TEST_NAME = re.compile(r"""\b(?:test|it)(?:\.(?:failing|fails|fail|only|skip|todo|concurrent))?\s*\(\s*(["'`])(.*?)\1""")
JS_BUG = re.compile(r"""\b(?:test|it)\.(?:failing|fails)\s*\(\s*(["'`])(.*?)\1""")


def comment_pass(text, dst, src, rows):
    """Comment-block provenance, as JS, TS, Go or JVM tests write it, becomes one Source line."""
    lines = text.split("\n")
    out, i = [], 0
    while i < len(lines):
        m = CPROV_RE.match(lines[i])
        if not m:
            out.append(lines[i])
            i += 1
            continue
        fields, j = {}, i
        while j < len(lines):
            mm = CPROV_RE.match(lines[j])
            if not mm or mm.group(2) != m.group(2):
                break
            fields.setdefault(mm.group(3), mm.group(4))
            j += 1
        srcs, issue = src.resolve(fields)
        out.append("%s%s Source: %s" % (m.group(1), m.group(2), ", ".join(srcs)))
        name, bug = "", ""
        for k in range(j, min(j + 4, len(lines))):
            b = JS_BUG.search(lines[k])
            if b:
                why = fix_reason(b.group(2), src, issue)
                lines[k] = lines[k][:b.start(2)] + plain(why) + lines[k][b.end(2):]
                name = bug = plain(why)
                break
            t = TEST_NAME.search(lines[k])
            if t:
                name = t.group(2)
                break
            dm = re.search(r"\b(?:def|func|fun|void)\s+(\w+)", lines[k])
            if dm:
                name = dm.group(1)
                break
        rows.append((dst + "::" + (name or "line %d" % (len(out))), ", ".join(srcs), bug))
        i = j
    return "\n".join(out)


def rewrite_file(path, dst, src, rows):
    text = read(path)
    if text is None or "\0" in text:
        return []
    new = text
    if dst.endswith(".py"):
        if PY_ENV.search(new):
            new = ensure_import_os(PY_ENV.sub(root_expr(dst), new))
        new = py_pass(new, dst, src, rows)
    elif dst.endswith(JS_EXT):
        esm = dst.endswith((".mjs", ".mts")) or re.search(r"^\s*(import|export)\s", new, re.M)
        rel = os.path.relpath(".", os.path.dirname(dst) or ".")
        rep = ('new URL("%s/", import.meta.url).pathname' % rel) if esm else \
            ('require("node:path").resolve(__dirname, "%s")' % rel)
        new = JS_ENV.sub(rep, new)
    new = comment_pass(new, dst, src, rows)
    if new != text:
        write(path, new)
    return sorted(set(re.findall(r"\b(?:FRAMER|HARNESS)_[A-Z_]+\b", new)))


def cmd_rewrite(root, clone, moved, tests):
    src = Sources(root)
    rows = []
    for _, dst in tsv(moved, 2):
        left = rewrite_file(os.path.join(clone, dst), dst, src, rows)
        for name in left:
            print("left: %s still reads %s" % (dst, name))
    with open(tests, "a", encoding="utf-8") as f:
        for r in rows:
            f.write("\t".join(x.replace("\t", " ").replace("\n", " ") for x in r) + "\n")
    return 0


# ---- deps ----

def norm(name):
    return re.sub(r"[-_.]+", "-", name.lower())


def py_manifest(clone):
    """The Python manifest the dev dependencies go in: a dev or test group first."""
    text = read(os.path.join(clone, "pyproject.toml")) or ""
    if re.search(r"(?m)^\[(dependency-groups|project\.optional-dependencies|tool\.poetry\.group\.|tool\.poetry\.dev-dependencies)",
                 text):
        return "pyproject.toml"
    for r in ("requirements-dev.txt", "requirements_dev.txt", "dev-requirements.txt", "requirements-test.txt",
              "requirements_test.txt", "test-requirements.txt", "requirements/dev.txt", "requirements/test.txt",
              "requirements/testing.txt"):
        if os.path.isfile(os.path.join(clone, r)):
            return r
    for r in ("pyproject.toml", "setup.cfg", "setup.py", "Pipfile", "requirements.txt"):
        if os.path.isfile(os.path.join(clone, r)):
            return r
    return None


def py_declared(clone):
    texts = []
    for pat in ("pyproject.toml", "setup.cfg", "setup.py", "Pipfile", "tox.ini", "*requirements*.txt",
                "requirements/*.txt", "noxfile.py"):
        for p in glob.glob(os.path.join(clone, pat)):
            texts.append(read(p) or "")
    return norm("\n".join(texts))


def py_needs(clone, tree):
    have = py_declared(clone)
    out = []
    for req in sorted(glob.glob(os.path.join(tree, "harness", "**", "requirements*.txt"), recursive=True)):
        for line in (read(req) or "").splitlines():
            line = line.split("#", 1)[0].strip()
            if not line or line.startswith("-"):
                continue
            m = re.match(r"[A-Za-z0-9][A-Za-z0-9._-]*", line)
            if not m:
                continue
            if re.search(r"(?<![a-z0-9-])" + re.escape(norm(m.group(0))) + r"(?![a-z0-9-])", have):
                continue
            spec = re.sub(r"\s+", "", line)
            if spec not in out:
                out.append(spec)
    return out


JS_IMPORT = re.compile(r"""(?:\bfrom\s*|\bimport\s*\(\s*|\brequire\s*\(\s*|^\s*import\s+)(['"])([^'"\n]+)\1""", re.M)


def harness_js_pins(tree):
    """{package: version} from harness/package.json and harness/<layer>/package.json.

    A version with no digit, such as * or latest, gives way to the version
    the lock beside that manifest resolved. In smoke run cc-smoke-2 the
    hand-back wrote "fast-check": "*" while the harness pinned 4.11.0.
    """
    pins = {}
    h = os.path.join(tree, "harness")
    for p in [os.path.join(h, "package.json")] + sorted(glob.glob(os.path.join(h, "*", "package.json"))):
        if os.path.basename(os.path.dirname(p)) in ("node_modules", "results"):
            continue
        try:
            pj = json.loads(read(p) or "{}")
            lock = json.loads(read(os.path.join(os.path.dirname(p), "package-lock.json")) or "{}")
        except ValueError:
            continue
        locked = lock.get("packages") if isinstance(lock, dict) else None
        locked = locked if isinstance(locked, dict) else {}
        for k in ("devDependencies", "dependencies", "optionalDependencies", "peerDependencies"):
            group = pj.get(k) if isinstance(pj, dict) else None
            for name, ver in (group.items() if isinstance(group, dict) else []):
                if name in pins:
                    continue
                ver = ver.strip() if isinstance(ver, str) else ""
                if not re.search(r"\d", ver) or re.match(r"^(file|link|workspace|git|https?):", ver):
                    entry = locked.get("node_modules/" + name)
                    ver = str(entry.get("version") or "") if isinstance(entry, dict) else ""
                if re.search(r"\d", ver):
                    pins[name] = ver
    return pins


def js_needs(clone, files):
    pj = {}
    try:
        pj = json.loads(read(os.path.join(clone, "package.json")) or "{}")
    except ValueError:
        pass
    have = {pj.get("name")} if isinstance(pj, dict) else set()
    for k in ("dependencies", "devDependencies", "peerDependencies", "optionalDependencies"):
        if isinstance(pj, dict) and isinstance(pj.get(k), dict):
            have |= set(pj[k])
    out = []
    for f in files:
        for m in JS_IMPORT.finditer(read(os.path.join(clone, f)) or ""):
            spec = m.group(2)
            if spec.startswith((".", "/", "node:", "#")) or ":" in spec:
                continue
            parts = spec.split("/")
            name = "/".join(parts[:2]) if spec.startswith("@") else parts[0]
            if name in NODE_BUILTINS or name in have or name in out:
                continue
            out.append(name)
    return out


def cmd_deps(clone, tree, moved):
    dsts = [d for _, d in tsv(moved, 2)]
    if any(d.endswith(".py") for d in dsts):
        pkgs = py_needs(clone, tree)
        m = py_manifest(clone)
        for p in pkgs:
            print("%s\t%s" % (m, p) if m else "-\t%s\tno Python manifest in their repo" % p)
    js = [d for d in dsts if d.endswith(JS_EXT)]
    if js:
        pins = harness_js_pins(tree)
        for p in js_needs(clone, js):
            if p in pins:
                print("package.json\t%s@%s" % (p, pins[p]))
            else:
                print("package.json\t%s\tno version for it in the harness's package.json files or their locks" % p)
    return 0


def cmd_depcheck(before, after, specs):
    b, a = (read(before) or "").splitlines(), (read(after) or "").splitlines()
    removed, added = [], []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, b, a).get_opcodes():
        if tag in ("replace", "delete"):
            removed += b[i1:i2]
        if tag in ("replace", "insert"):
            added += a[j1:j2]

    def key(s):
        return s.rstrip().rstrip(",").rstrip()

    pool = collections.Counter(key(x) for x in added)
    for r in removed:
        if pool[key(r)] > 0:
            pool[key(r)] -= 1
        else:
            print("the agent changed a line other than the new dependencies: %s" % r.strip()[:120])
            return 1
    text = norm("\n".join(a))
    for s in specs:
        name = re.match(r"@?[A-Za-z0-9][A-Za-z0-9._/-]*", s)
        if not name:
            continue
        if norm(name.group(0)) not in text:
            print("the agent didn't add %s" % s)
            return 1
        # The version the spec gives, such as 4.11.0 in fast-check@4.11.0,
        # sits on a line the agent added with the name.
        ver = re.search(r"\d[\w.+-]*", s[name.end():].lstrip("@"))
        if ver and not any(norm(name.group(0)) in norm(x) and ver.group(0) in x for x in added):
            print("the agent didn't add %s at %s" % (name.group(0), ver.group(0)))
            return 1
    return 0


# ---- summary ----

FAILING_PY = re.compile(r"^(FAILED|ERROR) (\S+)")
COUNT_RE = re.compile(r"[0-9]+ (passed|failed|passing|failing)|^# (tests|pass|fail) [0-9]+|^Tests:")


def failing(log, clone):
    """(ids or files that failed, whether any parser understood the log)."""
    out, known = [], False
    lines = (log or "").splitlines()
    for i, line in enumerate(lines):
        m = FAILING_PY.match(line)
        if m:
            out.append(m.group(2))
            known = True
            continue
        m = re.match(r"^\s*FAIL\s+(\S+)", line)  # jest, vitest
        if m:
            out.append(m.group(1))
            known = True
            continue
        m = re.match(r"^\s*location:\s*'([^']+?):\d+:\d+'", line)  # node --test TAP, after a not ok
        if m and any(re.match(r"^\s*not ok ", lines[k]) for k in range(max(0, i - 8), i)):
            out.append(m.group(1))
            known = True
            continue
        m = re.match(r"^\s*test at (\S+?):\d+:\d+", line)  # node --test spec
        if m:
            out.append(m.group(1))
            known = True
    rel = []
    for x in out:
        x = x.split(" - ")[0]
        if x.startswith(clone.rstrip("/") + "/"):
            x = x[len(clone.rstrip("/")) + 1:]
        if x not in rel:
            rel.append(x)
    return rel, known


def file_of(tid):
    return re.split(r"::| > | › ", tid)[0]


def baseline(root):
    """Ids recon's tests lane saw fail: its FAILED lines and failed SLOW lines."""
    out = []
    for line in (read(os.path.join(root, ".framer", "recon", "tests.md")) or "").splitlines():
        if line.strip() == "---":
            break
        if line.startswith("FAILED:"):
            out.append(line[7:].split("|")[0].strip())
        elif line.startswith("SLOW:") and "failed" in line.split("|", 2)[-1]:
            out.append(line[5:].split("|")[0].strip())
    return [x for x in out if x]


def counts(log):
    hits = [line.strip() for line in (log or "").splitlines() if COUNT_RE.search(line)]
    return hits[-1] if hits else ""


def kv(path):
    out = {}
    for line in (read(path) or "").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            out[k] = v
    return out


def judge(root, st, out):
    """(passed, why, lines for the Entry point section)."""
    info = kv(os.path.join(st, "info.env"))
    clone = info.get("CLONE", "")
    sec = []
    irc = (read(os.path.join(st, "install.rc")) or "").strip()
    if irc:
        how = kv(os.path.join(st, "install.env")).get("SHOW", "the install")
        sec.append("Install: %s, exit %s. Log: .framer/handback/install.log" % (how, irc))
        if irc != "0":
            sec.append("Command: %s didn't run, since the install failed" % info.get("ENTRY", "?"))
            return False, "the install failed: %s exited %s, see .framer/handback/install.log" % (how, irc), sec
    rc = int((read(os.path.join(st, "entry.rc")) or "2").strip() or 2)
    log = read(os.path.join(out, "entry.log")) or ""
    new_files = [x for x in (read(os.path.join(st, "new-tests.txt")) or "").splitlines() if x]
    # Each file the commit adds, test or not. Recon's baseline never ran
    # one, so it can't regress. In smoke run cc-smoke-2 a new helper under
    # test/ failed and was called a regression.
    added = set(new_files) | {x for x in (read(os.path.join(st, "added.txt")) or "").splitlines() if x}
    bugs = [r for r in tsv(os.path.join(st, "tests.tsv"), 3) if r[2]]
    sec += ["Command: %s (.framer/conventions.md's Entry point, run from the repo root)" % info.get("ENTRY", "?"),
            "Result: exit %d%s. Log: .framer/handback/entry.log" % (rc, ", " + counts(log) if counts(log) else "")]
    problems = []
    if not new_files:
        problems.append("no test file moved into the repo")
    fails, _ = failing(log, clone)
    base = baseline(root)
    base_files = {file_of(b) for b in base}
    new_fail = [f for f in fails if file_of(f) in added]
    old_fail = [f for f in fails if f not in new_fail]
    # A failing file with no test id counts as one of the baseline's when
    # the baseline names a test in it.
    worse = [f for f in old_fail if f not in base and not ("::" not in f and f in base_files)]
    sure = rc == 0 or bool(fails)
    if rc == 124:
        problems.append("the entry point ran over %s s" % info.get("TIMEOUT", "?"))
    elif not sure:
        problems.append("the entry point exited %d and its log names no failing test" % rc)
    problems += ["%s fails now and passed in recon's baseline" % f for f in worse]
    problems += ["%s fails" % f for f in new_fail]
    if sure and not worse:
        better = [b for b in base if b not in fails and file_of(b) not in fails]
        if base and not better:
            sec.append("Their tests: same as recon's baseline, %d failing before and now (%s)" % (len(base), ", ".join(base)))
        elif base:
            sec.append("Their tests: no new failures. %d that failed in recon's baseline pass now (%s)" % (
                len(better), ", ".join(better)))
        else:
            sec.append("Their tests: all pass, as in recon's baseline")
    elif worse:
        sec.append("Their tests: %d fail now that passed in recon's baseline (%s)" % (len(worse), ", ".join(worse)))
    nrc = (read(os.path.join(st, "new.rc")) or "").strip()
    nlog = read(os.path.join(out, "new.log")) or ""
    if nrc and nrc != "0" and not new_fail:
        problems.append("the new tests exit %s when run alone, see .framer/handback/new.log" % nrc)
    if sure and not new_fail and nrc in ("", "0") and new_files:
        sec.append("New tests: all pass, %d expected failure%s" % (len(bugs), "" if len(bugs) == 1 else "s"))
    if nrc:
        sec.append("New tests alone, through the Narrow command: exit %s%s. Log: .framer/handback/new.log" % (
            nrc, ", " + counts(nlog) if counts(nlog) else ""))
    why = ", ".join(problems[:3]) + (" and %d more" % (len(problems) - 3) if len(problems) > 3 else "")
    return not problems, why, sec


def many(n, word):
    return "%d %s%s" % (n, word, "" if n == 1 else "s")


def cmd_summary(root, st, out):
    info = kv(os.path.join(st, "info.env"))
    cant = (read(os.path.join(st, "cant")) or "").strip()
    if cant:
        ok, why, entry = False, "can't run, " + cant, []
    else:
        ok, why, entry = judge(root, st, out)
    lay = (read(os.path.join(st, "lay.out")) or "").splitlines()
    moved = tsv(os.path.join(st, "moved.tsv"), 2)
    rows = tsv(os.path.join(st, "tests.tsv"), 3)
    notes = [x for x in (read(os.path.join(st, "notes.txt")) or "").splitlines() if x]
    deps = [x for x in (read(os.path.join(st, "deps.txt")) or "").splitlines() if x]
    gain = (read(os.path.join(root, ".framer", "gain.md")) or "").splitlines()
    head = "# Hand-back: passed" if ok else "# FAILED: " + why
    md = [head, ""]
    if moved:
        md.append("%d files moved into %s on branch %s, one commit on %s." % (
            len(moved), info.get("URL", "their repo"), info.get("BRANCH", "?"), info.get("COMMIT", "?")[:12]))
    if ok:
        md.append("PR: run `./framer pr %s` on the host, from the rig's folder. It asks before it opens anything." % info.get("WORKDIR", root))
    else:
        md.append("The PR command refuses this hand-back until it passes.")
    md += ["", "## Entry point", ""] + ["- " + x for x in entry] if entry else []
    if gain[2:3] and gain[2].strip():
        md += ["", "## Gain", "", gain[2].strip()]
    md += ["", "## Files moved", ""]
    md += ["- %s -> %s" % (s, d) for s, d in moved] or ["- none"]
    inst = kv(os.path.join(st, "install.env"))
    if inst.get("LOCK"):
        md.append("- %s -> %s" % (inst.get("LOCK_BY", "the install"), inst["LOCK"]))
    left = []
    for line in lay:
        m = re.match(r"^(unmapped|collides): (.*)$", line)
        if m:
            left.append(m.group(2))
    if left:
        md += ["", "Left behind:", ""] + ["- " + x for x in left]
    if notes:
        md += ["", "Rig names still in a file:", ""] + ["- " + x for x in notes]
    md += ["", "## Dev dependencies", ""] + (["- " + x for x in deps] if deps else ["Dev dependencies: none needed"])
    md += ["", "## Tests and their sources", "", "| Test | Source |", "|---|---|"]
    md += ["| %s | %s |" % (r[0], r[1].replace("|", "/")) for r in rows] or ["| none | |"]
    bugs = [r for r in rows if r[2]]
    md += ["", "## Bugs pinned", ""]
    md += ["- %s: %s" % (r[0], r[2]) for r in bugs] or ["none"]
    os.makedirs(out, exist_ok=True)
    write(os.path.join(out, "SUMMARY.md"), "\n".join(md) + "\n")
    write(os.path.join(out, "result"), ("passed" if ok else "failed " + why) + "\n")
    print("Hand-back passed: %s moved, %s, %s pinned. .framer/handback/SUMMARY.md" % (
        many(len(moved), "file"), many(len(rows), "test"), many(len(bugs), "bug")) if ok
          else "Hand-back FAILED: %s. .framer/handback/SUMMARY.md" % why)
    return 0 if ok else 1


def main(argv):
    if len(argv) == 6 and argv[1] == "rewrite":
        return cmd_rewrite(*argv[2:6])
    if len(argv) == 5 and argv[1] == "deps":
        return cmd_deps(*argv[2:5])
    if len(argv) >= 4 and argv[1] == "depcheck":
        return cmd_depcheck(argv[2], argv[3], argv[4:])
    if len(argv) == 5 and argv[1] == "summary":
        return cmd_summary(*argv[2:5])
    sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
