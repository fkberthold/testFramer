#!/usr/bin/env python3
"""Read .framer/conventions.md, the SUT's own test conventions and its Map.

usage: conventions.py check FILE
       conventions.py get ROOT KEY
       conventions.py show ROOT [--json]
       conventions.py where ROOT PATH [PATH ...]
       conventions.py lay ROOT TREE [--bead PATH ...]

People want the new tests merged into their own repo, so workers write each
test the way the SUT writes its own, at a harness/ path the Map sends to the
SUT's own test directory (testFramer-6w8.13). The tests lane writes the file,
and the gate's conv-check and the hand-back move files by it.

The file is one `Key: value` line per key, then a `Map:` line followed by
`harness/<dir>/ -> <dir>/` lines. Lines starting with # are comments, and a
`---` line ends it, so evidence below can say anything. A value may end with
a note in parentheses, such as `(Makefile:7, run 1 exit 0)`, which get and
the commands leave off.

check prints one `FILE:LINE: problem` per problem and exits 1 when it printed
any. A file that says `STATUS: running` may lack keys. get prints one value.
show prints the keys and the Map as the picks leave it, or JSON with --json.
where prints `PATH -> TARGET` for each path, the target relative to sut/,
`PATH stays: <why>` for a file that stays in harness/, or `PATH unmapped:
<why>`. A filled home-<layer> or home-support pick in .framer/picks.md
overrides that Map line. where exits 1 when a path is unmapped.

lay copies each file under TREE/harness to its home under TREE/sut, where
TREE is a scratch copy of the working repo (testFramer-6w8.15). It rewrites
a JS or TS file's relative imports, and its imports through FRAMER_SUT, to
point from the new place. Python imports by module name, so a Python file
moves as it is. A --bead file whose home is one of the SUT's files, or
another harness file's, collides, and lay exits 1. Every command exits 2
when the file is missing or a usage error.
"""
import fnmatch
import json
import os
import re
import sys

KEYS = ["STATUS", "UPDATED", "Framework", "Roots", "Test glob", "Naming", "Helpers",
        "Assertions", "Markers", "Lint", "Format", "Entry point", "Narrow", "CI", "Map", "Skip"]
OPTIONAL = {"Skip"}
STATUSES = ("pending", "running", "done", "failed")
# Commands that run on the new files name them with {files}.
FILES_KEYS = ("Lint", "Format", "Narrow")
NO_VALUE = ("none", "unknown")
LAYERS = ("unit", "component", "api", "e2e")
# Files a harness/<dir>/ holds for the harness itself. They never move.
PLUMBING = {"run", "env.sh", "ready.sh", ".gitignore", "requirements.txt"}
KEY_RE = re.compile(r"^([A-Za-z][A-Za-z ]*?):(?:\s+(.*?))?\s*$")
MAP_RE = re.compile(r"^\s*(\S+)\s*->\s*(\S+)\s*$")
NOTE_RE = re.compile(r"^(.*?)\s+\(([^()]*)\)\s*$")


class Conventions:
    def __init__(self, path):
        self.path = path
        self.keys = {}       # key -> (line, raw value)
        self.order = []      # (key, line) in file order, duplicates included
        self.unknown = []    # (line, key)
        self.maps = []       # (line, source, target)
        self.badmap = []     # (line, text)
        self.map_line = 0
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.read().split("\n")
        in_map = False
        for n, line in enumerate(lines, 1):
            if line.strip() == "---":
                break
            if not line.strip() or line.lstrip().startswith("#"):
                in_map = False
                continue
            m = MAP_RE.match(line)
            if in_map and m:
                self.maps.append((n, m.group(1), m.group(2)))
                continue
            k = KEY_RE.match(line)
            if not k:
                if in_map:
                    self.badmap.append((n, line.strip()))
                else:
                    self.unknown.append((n, line.strip()))
                continue
            in_map = False
            key, value = k.group(1), k.group(2) or ""
            if key not in KEYS:
                self.unknown.append((n, key + ":"))
                continue
            self.order.append((key, n))
            if key not in self.keys:
                self.keys[key] = (n, value)
            if key == "Map":
                in_map = True
                self.map_line = n

    def raw(self, key):
        return self.keys.get(key, (0, None))[1]

    def value(self, key):
        """The value without a trailing note in parentheses."""
        v = self.raw(key)
        if v is None:
            return None
        m = NOTE_RE.match(v)
        return m.group(1) if m else v

    def note(self, key):
        v = self.raw(key)
        m = NOTE_RE.match(v or "")
        return m.group(2) if m else ""

    def status(self):
        v = self.value("STATUS") or ""
        return v.split()[0] if v.split() else ""

    def skips(self):
        v = self.value("Skip") or ""
        if v.strip().lower() in NO_VALUE or not v.strip():
            return []
        return [s for s in re.split(r"[,\s]+", v) if s]


def target_problem(target):
    """Why a Map target can't be a path inside sut/, or None."""
    if target.startswith("/") or target.startswith("~"):
        return "leaves sut/"
    parts = [p for p in target.split("/") if p not in ("", ".")]
    if ".." in parts:
        return "leaves sut/"
    return None


def norm_target(target):
    parts = [p for p in target.split("/") if p not in ("", ".")]
    if not parts:
        return ""
    return "/".join(parts) + ("/" if target.endswith("/") or target in (".", "./") else "")


def check(path):
    c = Conventions(path)
    out = []
    st = c.status()
    st_line = c.keys.get("STATUS", (1, ""))[0]
    if "STATUS" in c.keys and st not in STATUSES:
        out.append((st_line, f"STATUS is {st or 'empty'}, not pending, running, done or failed"))
    if st == "pending":
        out.append((st_line, "STATUS is pending, so the tests lane hasn't written it yet"))
    seen = {}
    for key, n in c.order:
        if key in seen:
            out.append((n, f"{key}: twice, first on line {seen[key]}"))
        else:
            seen[key] = n
    for n, key in c.unknown:
        out.append((n, f"unknown key {key}" if key.endswith(":") else f"not a Key: value line: {key}"))
    complete = st not in ("running", "pending", "failed")
    if complete:
        for key in KEYS:
            if key not in c.keys and key not in OPTIONAL:
                out.append((1, f"no {key}: line"))
    for key in FILES_KEYS:
        v = c.value(key)
        if v is not None and v.strip().lower() not in NO_VALUE and "{files}" not in v:
            out.append((c.keys[key][0], f"{key}: has no {{files}} and isn't none"))
    for n, text in c.badmap:
        out.append((n, f"not a Map line: {text}"))
    for n, src, dst in c.maps:
        if not src.startswith("harness/") or src == "harness/":
            out.append((n, f"Map source {src} isn't under harness/"))
        why = target_problem(dst)
        if why:
            out.append((n, f"Map target {dst} {why}"))
    if complete and "Map" in c.keys:
        srcs = [s for _, s, _ in c.maps]
        if "harness/support/" not in srcs:
            out.append((c.map_line, "Map has no harness/support/ line"))
        if not any(s.startswith(f"harness/{layer}/") for s in srcs for layer in LAYERS):
            out.append((c.map_line, "Map has no harness/<layer>/ line"))
    for n, msg in sorted(out, key=lambda x: x[0]):
        print(f"{path}:{n}: {msg}")
    return 1 if out else 0


def picks(root):
    """Filled home- picks from .framer/picks.md, as {source dir: (key, value)}."""
    found = {}
    path = os.path.join(root, ".framer", "picks.md")
    if not os.path.isfile(path):
        return found
    key = None
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("## "):
                key = line[3:].strip()
                continue
            if key and key.startswith("home-") and line.startswith("Pick:"):
                v = re.sub(r"(\s*\[[^\]]*\])+\s*$", "", line[5:].strip()).strip()
                name = key[5:]
                if v and (name in LAYERS or name == "support"):
                    found[f"harness/{name}/"] = (key, v.split()[0])
                key = None
    return found


def effective_map(root, c):
    """The Map as the picks leave it: [(source, target, by)] plus notes."""
    base = os.path.basename(c.path)
    rows, notes = {}, []
    for n, src, dst in c.maps:
        if src.startswith("harness/") and not target_problem(dst):
            rows.setdefault(src, (norm_target(dst), f"{base}:{n}"))
    for src, (key, v) in picks(root).items():
        if target_problem(v):
            notes.append(f"note: pick {key} {v} leaves sut/, so the Map line stands")
            continue
        t = norm_target(v if v.endswith("/") else v + "/")
        rows[src] = (t, f"pick {key}")
    return [(s, t, by) for s, (t, by) in rows.items()], notes


def where_one(path, rows, skips):
    """(kind, text) for one path: kind is to, stays or unmapped."""
    p = path[2:] if path.startswith("./") else path
    if p.startswith("sut/"):
        return "to", p[4:]
    if not p.startswith("harness/"):
        return "unmapped", "not under harness/ or sut/"
    if any(fnmatch.fnmatch(p, s) or (s.endswith("/") and p.startswith(s)) for s in skips):
        return "stays", "Skip names it"
    rest = p[len("harness/"):]
    if "/" not in rest or os.path.basename(p) in PLUMBING or rest.startswith("results/") \
            or "/__pycache__/" in "/" + rest:
        return "stays", "harness plumbing"
    best = None
    for src, dst, _ in rows:
        if src.endswith("/") and p.startswith(src) or p == src:
            if best is None or len(src) > len(best[0]):
                best = (src, dst)
    if best is None:
        return "unmapped", f"no Map line covers harness/{rest.split('/')[0]}/"
    src, dst = best
    if not src.endswith("/"):
        return "to", dst.rstrip("/")
    return "to", dst + p[len(src):]


JS_EXT = (".js", ".mjs", ".cjs", ".jsx", ".ts", ".mts", ".cts", ".tsx")
# A relative module path in an import, a dynamic import or a require.
SPEC_RE = re.compile(r"""(\bfrom\s*|\bimport\s*\(\s*|\brequire\s*\(\s*|\bimport\s+)(['"])(\.{1,2}/[^'"\n]*)\2""")
# The SUT reached through FRAMER_SUT, as framer-work's JS profile advises.
ENV_RE = re.compile(r"""process\.env\.FRAMER_SUT\s*\+\s*(['"])/([^'"\n]*)\1"""
                    r"""|`\$\{process\.env\.FRAMER_SUT\}/([^`$\n]*)`""")


def rel_spec(target, from_dir):
    r = os.path.relpath(target, from_dir or ".")
    return r if r.startswith("../") else "./" + r


def relink(text, src, dst, rows, skips):
    """A JS or TS file's text with its relative imports aimed from dst.

    src is the file's path in the working repo, such as
    harness/unit/a.test.js, and dst its path from sut/. A module path that
    reaches sut/ from src, or a harness file the Map moves, is rewritten
    relative to dst. Any other path is kept.
    """
    here, there = os.path.dirname(src), os.path.dirname(dst)

    def home(path):
        if path.startswith("sut/"):
            return path[4:]
        kind, t = where_one(path, rows, skips)
        return t if kind == "to" else None

    def spec(m):
        whole = os.path.normpath(os.path.join(here, m.group(3)))
        t = home(whole)
        if t is None:
            return m.group(0)
        return m.group(1) + m.group(2) + rel_spec(t, there) + m.group(2)

    def env(m):
        path = m.group(2) if m.group(2) is not None else m.group(3)
        q = m.group(1) or '"'
        return q + rel_spec(os.path.normpath(path), there) + q

    return ENV_RE.sub(env, SPEC_RE.sub(spec, text))


def lay(root, tree, bead):
    """Copy tree/harness files to the homes the Map gives, under tree/sut.

    tree holds harness/ and sut/, as a scratch copy of the working repo.
    bead lists the paths the bead changed. Their lines say bead:, collides:,
    stays: or unmapped:. Other harness files are laid quietly, as main:
    lines. Returns 1 when a bead file collides, else 0.
    """
    c = load(root)
    rows, notes = effective_map(root, c)
    skips = c.skips()
    sut = os.path.join(tree, "sut")
    theirs = set()
    for d, _, names in os.walk(sut):
        for n in names:
            theirs.add(os.path.relpath(os.path.join(d, n), sut))
    harness = []
    for d, dirs, names in os.walk(os.path.join(tree, "harness")):
        dirs[:] = [x for x in dirs if x != "__pycache__"]
        for n in names:
            harness.append(os.path.relpath(os.path.join(d, n), tree))
    bead = [b[2:] if b.startswith("./") else b for b in bead]
    order = sorted(p for p in harness if p not in bead) + sorted(p for p in harness if p in bead)
    laid, rc = {}, 0
    for p in order:
        mine = p in bead
        kind, t = where_one(p, rows, skips)
        if kind != "to":
            if mine:
                print(f"{kind}: {p} ({t})")
            continue
        if t in theirs:
            if mine:
                print(f"collides: {p} -> {t}, one of their files")
                rc = 1
            else:
                print(f"note: {p} -> {t} is one of their files, so it's left out")
            continue
        if t in laid:
            print(f"collides: {p} -> {t}, also {laid[t]}")
            rc = 1 if mine else rc
            continue
        with open(os.path.join(tree, p), "rb") as f:
            data = f.read()
        if p.endswith(JS_EXT):
            text = data.decode("utf-8", errors="surrogateescape")
            data = relink(text, p, t, rows, skips).encode("utf-8", errors="surrogateescape")
        out = os.path.join(sut, t)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, "wb") as f:
            f.write(data)
        os.chmod(out, os.stat(os.path.join(tree, p)).st_mode & 0o777)
        laid[t] = p
        print(f"{'bead' if mine else 'main'}: {p} -> {t}")
    for p in bead:
        if p.startswith("sut/") and os.path.isfile(os.path.join(tree, p)):
            print(f"bead: {p} -> {p[4:]}")
    for n in notes:
        print(n)
    return rc


def load(root):
    path = os.path.join(root, ".framer", "conventions.md")
    if not os.path.isfile(path):
        print(f"conventions: no .framer/conventions.md under {root}", file=sys.stderr)
        sys.exit(2)
    return Conventions(path)


def main(argv):
    if len(argv) < 3:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    cmd = argv[1]
    if cmd == "check":
        if not os.path.isfile(argv[2]):
            print(f"conventions: no file {argv[2]}", file=sys.stderr)
            return 2
        return check(argv[2])
    root = argv[2]
    if cmd == "get" and len(argv) == 4:
        c = load(root)
        v = c.value(argv[3])
        if v is None:
            print(f"conventions: no {argv[3]}: line in {c.path}", file=sys.stderr)
            return 1
        print(v)
        return 0
    if cmd == "show":
        c = load(root)
        rows, notes = effective_map(root, c)
        if "--json" in argv[3:]:
            keys = {k: {"value": c.value(k), "note": c.note(k), "line": c.keys[k][0]}
                    for k in KEYS if k in c.keys and k != "Map"}
            print(json.dumps({"status": c.status(), "keys": keys,
                              "map": [{"from": s, "to": t, "by": by} for s, t, by in rows],
                              "skip": c.skips(), "notes": notes}, indent=1))
            return 0
        for k in KEYS:
            if k in c.keys and k != "Map":
                print(f"{k}: {c.raw(k)}")
        print("Map:")
        for s, t, by in rows:
            print(f"{s} -> {t or './'}" + (f" ({by})" if by.startswith("pick") else ""))
        for n in notes:
            print(n)
        return 0
    if cmd == "where" and len(argv) >= 4:
        c = load(root)
        rows, notes = effective_map(root, c)
        rc = 0
        for p in argv[3:]:
            kind, text = where_one(p, rows, c.skips())
            if kind == "to":
                print(f"{p} -> {text}")
            else:
                print(f"{p} {kind}: {text}")
                rc = 1 if kind == "unmapped" else rc
        for n in notes:
            print(n)
        return rc
    if cmd == "lay" and len(argv) >= 4:
        args, bead = argv[4:], []
        while args:
            if args[0] != "--bead" or len(args) < 2:
                print(__doc__.split("\n\n")[1], file=sys.stderr)
                return 2
            bead.append(args[1])
            args = args[2:]
        return lay(root, argv[3], bead)
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
