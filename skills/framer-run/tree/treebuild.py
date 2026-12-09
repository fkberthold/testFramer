"""Shared parts of the coverage connectors: paths, groups, totals and the CLI.

A connector parses one report format into a list of file records, then
calls coverage_tree() to get a coverage document (TREE.md, kind coverage).
A record holds:
  path       as the report names it
  hit, miss  sets of line numbers run and not run. hit may be None when
             the report keeps only missed lines.
  branches   {line: [covered, total, [missed targets]]}, targets may be []
  functions  [(name, first line, last line or None, covered or None, total or None)]
  group      (name, kind) when the report names a package, else None
"""
import argparse
import datetime
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import groups  # noqa: E402

SCHEMA = "explore-tree/1"


def rel_path(p, base):
    """A report path relative to base when it sits under it. Others stay as given.

    ./ and doubled slashes come off first, so one file has one key
    (testFramer-own.182)."""
    p = p.strip()
    if p:
        p = os.path.normpath(p)
    if p == ".":
        p = ""
    if os.path.isabs(p) and base:
        for b in {os.path.abspath(base), os.path.realpath(base)}:
            b = b.rstrip("/") + "/"
            if p.startswith(b):
                return p[len(b):]
    return p


def counts(c, t):
    return [int(c), int(t)]


def function_spans(funcs, last_line):
    """Fill in each function's last line when the report leaves it out: the
    line before the next function starts, or the file's last known line."""
    fs = sorted(funcs, key=lambda f: (f[1], f[0]))
    out = []
    for i, (name, start, end, cov, tot) in enumerate(fs):
        if end is None:
            nxt = next((g[1] for g in fs[i + 1:] if g[1] > start), None)
            end = (nxt - 1) if nxt else max(start, last_line)
        out.append((name, start, max(start, end), cov, tot))
    return out


def file_node(rec, base, read):
    path = rel_path(rec["path"], base)
    hit = None if rec.get("hit") is None else sorted(set(rec["hit"]))
    miss = sorted(set(rec.get("miss") or []) - set(hit or []))
    known = set(hit or []) | set(miss)
    hs = set(hit or [])
    last = max(known) if known else 0
    funcs = []
    for name, start, end, cov, tot in function_spans(rec.get("functions") or [], last):
        if cov is None or tot is None:
            inside = [n for n in known if start <= n <= end]
            tot = len(inside)
            cov = len([n for n in inside if n in hs]) if hit is not None else tot - len(
                [n for n in miss if start <= n <= end])
        funcs.append({"name": str(name), "line": int(start), "end": int(end), "lines": counts(cov, tot)})
    br = {}
    bc = bt = 0
    for line, (c, t, missed) in sorted((rec.get("branches") or {}).items(), key=lambda kv: int(kv[0])):
        if int(t) <= 0:
            continue
        node = {"covered": int(c), "total": int(t)}
        if missed:
            node["missed"] = sorted({int(m) for m in missed})
        br[str(int(line))] = node
        bc += int(c)
        bt += int(t)
    stmts = len(known) if hit is not None else rec.get("stmts", len(miss))
    covered = len(hit) if hit is not None else stmts - len(miss)
    if rec.get("group"):
        lang = groups.lang_of(path)
        gname, gkind = rec["group"]
    else:
        lang, gname, gkind = groups.group_of(path, read)
    return {
        "path": path, "lang": lang, "group": [gname, gkind],
        "lines": {"hit": hit, "miss": miss},
        "branches": br,
        "functions": funcs,
        "totals": {"lines": counts(covered, stmts), "branches": counts(bc, bt) if bt else None},
    }


def coverage_tree(records, fmt, base=None, when=None, name=None):
    """A coverage document from a connector's file records."""
    read = groups.Reader(base)
    byg, seen = {}, {}
    for rec in records:
        f = file_node(rec, base, read)
        # One file in two path forms would sit in the tree twice and double
        # its totals, as gain.md's did in run 10 (testFramer-own.182).
        if f["path"] in seen:
            raise ValueError("%s appears twice in the report, as %s and %s" % (f["path"], seen[f["path"]], rec["path"]))
        seen[f["path"]] = rec["path"]
        gname, gkind = f.pop("group")
        key = (f["lang"], gname, gkind)
        byg.setdefault(key, []).append(f)
    names = {}
    for lang, gname, gkind in byg:
        names[gname] = names.get(gname, 0) + 1
    out = []
    for (lang, gname, gkind), files in sorted(byg.items(), key=lambda kv: (kv[0][1], kv[0][0])):
        gid = gname if names[gname] == 1 else "%s (%s)" % (gname, lang)
        out.append({"id": gid, "name": gname, "kind": gkind, "lang": lang,
                    "files": sorted(files, key=lambda f: f["path"])})
    return {"schema": SCHEMA, "kind": "coverage", "format": fmt, "when": when,
            "project": {"name": name or (os.path.basename(os.path.abspath(base)) if base else ""), "groups": out}}


def main(parse, fmt, doc):
    """The CLI every connector shares: REPORT [--base DIR] [--out FILE]."""
    ap = argparse.ArgumentParser(description=doc.strip().splitlines()[0])
    ap.add_argument("report")
    ap.add_argument("--base", default=None, help="the SUT root: report paths under it become relative, "
                                                  "and language rules read its files to pick groups")
    ap.add_argument("--out", default=None, help="write here instead of stdout")
    a = ap.parse_args()
    try:
        with open(a.report, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as e:
        print("%s: %s" % (os.path.basename(sys.argv[0]), e), file=sys.stderr)
        return 2
    try:
        records, when = parse(text, a.base)
    except (ValueError, KeyError, TypeError) as e:
        print("%s: %s isn't a %s report: %s" % (os.path.basename(sys.argv[0]), a.report, fmt, e), file=sys.stderr)
        return 1
    when = when or datetime.datetime.fromtimestamp(os.path.getmtime(a.report)).isoformat(timespec="seconds")
    try:
        tree = coverage_tree(records, fmt, a.base, when)
    except ValueError as e:
        print("%s: %s: %s" % (os.path.basename(sys.argv[0]), a.report, e), file=sys.stderr)
        return 1
    text = json.dumps(tree, separators=(",", ":"))
    if a.out:
        with open(a.out + ".tmp", "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(a.out + ".tmp", a.out)
    else:
        print(text)
    return 0
