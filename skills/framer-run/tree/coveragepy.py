#!/usr/bin/env python3
"""Connector: a coverage.py JSON report (coverage json) to a coverage tree.

usage: coveragepy.py REPORT [--base SUT_ROOT] [--out FILE]

Lines come from executed_lines and missing_lines, branches from
executed_branches and missing_branches, and functions from the report's
functions map (coverage.py 7.5 and later). A report with no functions map
gives files with no function level. Groups follow the Python rule in
groups.py: the dotted path of the file's directory.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import treebuild  # noqa: E402


def branches(entry):
    """{line: [covered, total, [missed targets]]} from arc lists. A negative target is an exit."""
    out = {}
    for key, hit in (("executed_branches", True), ("missing_branches", False)):
        for arc in entry.get(key) or []:
            a, b = int(arc[0]), int(arc[1])
            c = out.setdefault(a, [0, 0, []])
            c[1] += 1
            if hit:
                c[0] += 1
            else:
                c[2].append(b)
    return out


def parse(text, base):
    rep = json.loads(text)
    if not isinstance(rep, dict) or not isinstance(rep.get("files"), dict):
        raise ValueError("no files map")
    records = []
    for path, entry in rep["files"].items():
        funcs = []
        for name, fn in (entry.get("functions") or {}).items():
            if not name:
                continue  # the module's own lines, outside any function
            lines = set(fn.get("executed_lines") or []) | set(fn.get("missing_lines") or [])
            start = int(fn.get("start_line") or (min(lines) if lines else 0))
            if not start:
                continue
            s = fn.get("summary") or {}
            funcs.append((name, start, max(lines) if lines else start,
                          s.get("covered_lines", len(fn.get("executed_lines") or [])),
                          s.get("num_statements", len(lines))))
        records.append({"path": path, "hit": entry.get("executed_lines") or [],
                        "miss": entry.get("missing_lines") or [], "branches": branches(entry), "functions": funcs})
    return records, (rep.get("meta") or {}).get("timestamp")


if __name__ == "__main__":
    sys.exit(treebuild.main(parse, "coverage.py json", __doc__))
