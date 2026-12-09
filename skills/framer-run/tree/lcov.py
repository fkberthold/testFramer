#!/usr/bin/env python3
"""Connector: an LCOV tracefile to a coverage tree.

usage: lcov.py REPORT [--base SUT_ROOT] [--out FILE]

LCOV comes from c8, Istanbul and nyc for JS and TS, Node's own test runner,
gcov and lcov for C and C++, grcov and cargo-llvm-cov for Rust, and Go
through a converter such as gcov2lcov. It reads SF, DA, BRDA, FN and FNDA
records. A DA line with a count above 0 is hit. BRDA gives branches per
line, where a taken count of - or 0 is a missed branch. FN gives a
function's first line, and lcov 2's FN:<first>,<last>,<name> or
FNL and FNA give its last too. Groups follow the
language rule in groups.py for each file's extension.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import treebuild  # noqa: E402


def finish(cur, fn):
    cur["miss"] -= cur["hit"]
    cur["functions"] = [(name, s, e, None, None) for name, (s, e) in fn.items()]


def parse(text, base):
    records, cur, fn, fnl = [], None, {}, {}
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("SF:"):
            cur = {"path": line[3:], "hit": set(), "miss": set(), "branches": {}, "functions": []}
            fn, fnl = {}, {}
            records.append(cur)
        elif cur is None:
            continue
        elif line.startswith("DA:"):
            parts = line[3:].split(",")
            n, hits = int(parts[0]), parts[1] if len(parts) > 1 else "0"
            (cur["hit"] if hits.strip() not in ("", "0", "-") and int(float(hits)) > 0 else cur["miss"]).add(n)
        elif line.startswith("BRDA:"):
            d = line[5:].split(",")
            if len(d) >= 4:
                c = cur["branches"].setdefault(int(d[0]), [0, 0, []])
                c[1] += 1
                if d[3].strip() not in ("-", "", "0"):
                    c[0] += 1
        elif line.startswith("FN:"):
            parts = line[3:].split(",")
            if len(parts) >= 3:  # lcov 2: FN:<first>,<last>,<name>
                fn[parts[2]] = [int(parts[0]), int(parts[1])]
            elif len(parts) == 2:
                fn[parts[1]] = [int(parts[0]), None]
        elif line.startswith("FNL:"):  # lcov 2.2: FNL:<index>,<first>[,<last>]
            parts = line[4:].split(",")
            if len(parts) >= 2:
                fnl[parts[0]] = [int(parts[1]), int(parts[2]) if len(parts) > 2 else None]
        elif line.startswith("FNA:"):  # FNA:<index>,<hits>,<name>
            parts = line[4:].split(",", 2)
            if len(parts) == 3 and parts[0] in fnl:
                fn[parts[2]] = fnl[parts[0]]
        elif line == "end_of_record":
            finish(cur, fn)
            cur = None
    if cur is not None:
        finish(cur, fn)
    if not records:
        raise ValueError("no SF records")
    return records, None


if __name__ == "__main__":
    sys.exit(treebuild.main(parse, "lcov", __doc__))
