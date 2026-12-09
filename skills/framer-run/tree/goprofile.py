#!/usr/bin/env python3
"""Connector: a Go coverage profile (go test -coverprofile) to a coverage tree.

usage: goprofile.py REPORT [--base SUT_ROOT] [--out FILE]

Each profile line is <import path>:<first line>.<col>,<last line>.<col>
<statements> <count>. A line is hit when any block that spans it ran, and
missed when every such block didn't. Go measures statements, not
branches, so files carry no branch level. With --base, the module path from
go.mod comes off each import path, and each func line in the source starts
a function. go tool covdata textfmt writes the same format for a built
binary. Groups are Go packages, the file's directory.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import treebuild  # noqa: E402

BLOCK = re.compile(r"^(.+):(\d+)\.\d+,(\d+)\.\d+ (\d+) (\d+)$")
FUNC = re.compile(r"^func\s+(?:\([^)]*\)\s*)?(\w+)", re.M)


def module(base):
    try:
        with open(os.path.join(base, "go.mod"), encoding="utf-8") as f:
            m = re.search(r"^module\s+(\S+)", f.read(), re.M)
            return m.group(1) if m else None
    except (OSError, TypeError):
        return None


def parse(text, base):
    lines = text.splitlines()
    if not lines or not lines[0].startswith("mode:"):
        raise ValueError("no mode: line")
    mod = module(base) if base else None
    files = {}
    for line in lines[1:]:
        m = BLOCK.match(line.strip())
        if not m:
            continue
        path = m.group(1)
        if mod and path.startswith(mod + "/"):
            path = path[len(mod) + 1:]
        f = files.setdefault(path, {"hit": set(), "seen": set()})
        span = range(int(m.group(2)), int(m.group(3)) + 1)
        f["seen"].update(span)
        if int(m.group(5)) > 0:
            f["hit"].update(span)
    if not files:
        raise ValueError("no blocks")
    records = []
    for path, f in files.items():
        funcs = []
        src = None
        if base and not os.path.isabs(path):
            try:
                with open(os.path.join(base, path), encoding="utf-8", errors="replace") as fh:
                    src = fh.read()
            except OSError:
                src = None
        for fm in FUNC.finditer(src or ""):
            funcs.append((fm.group(1), src.count("\n", 0, fm.start()) + 1, None, None, None))
        records.append({"path": path, "hit": f["hit"], "miss": f["seen"] - f["hit"], "branches": {}, "functions": funcs})
    return records, None


if __name__ == "__main__":
    sys.exit(treebuild.main(parse, "go coverprofile", __doc__))
