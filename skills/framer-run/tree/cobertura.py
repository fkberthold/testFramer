#!/usr/bin/env python3
"""Connector: a Cobertura XML report to a coverage tree.

usage: cobertura.py REPORT [--base SUT_ROOT] [--out FILE]

Cobertura XML comes from coverage.py (coverage xml), coverlet and
ReportGenerator for .NET, the Cobertura plugin for Java, PHPUnit and
others. Each class element names a file. Its line elements give hits, and a
branch line gives its condition-coverage as "50% (1/2)" and, from
coverage.py, the missed targets in missing-branches. Method elements give
functions, with their first and last line. A file named by several classes
(a .NET partial class, or a Java inner class) merges into one. The group is
the report's package name: the assembly, so the project, for coverlet, and
the package the tool chose for the rest.
"""
import os
import re
import sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import groups  # noqa: E402
import treebuild  # noqa: E402

COND = re.compile(r"\((\d+)/(\d+)\)")


def kind_of(fname):
    """coverlet names each package for its assembly, which is a .NET project."""
    return "project" if groups.lang_of(fname) in groups.DOTNET else "package"


def parse(text, base):
    root = ET.fromstring(text)
    if root.tag != "coverage":
        raise ValueError("root element is %s, not coverage" % root.tag)
    sources = [s.text.strip() for s in root.iter("source") if s.text and s.text.strip()]
    ts = root.get("timestamp")
    when = None
    if ts and ts.isdigit():
        import datetime
        n = int(ts)
        when = datetime.datetime.fromtimestamp(n / 1000 if n > 10 ** 11 else n).isoformat(timespec="seconds")
    files = {}
    for pkg in root.iter("package"):
        pname = pkg.get("name") or ""
        for cls in pkg.iter("class"):
            fname = cls.get("filename") or ""
            if not fname:
                continue
            path = fname
            if not os.path.isabs(fname):
                # A source dir from another machine, such as the VM, isn't here,
                # so the filename stays relative to the SUT root.
                for s in sources:
                    if os.path.isabs(s) and os.path.exists(os.path.join(s, fname)):
                        path = os.path.join(s, fname)
                        break
            rec = files.setdefault(path, {"path": path, "hit": set(), "miss": set(), "branches": {},
                                          "functions": [], "group": (pname, kind_of(fname)) if pname else None})
            for ln in cls.findall("./lines/line"):
                add_line(rec, ln)
            for m in cls.findall("./methods/method"):
                nums = [int(l.get("number")) for l in m.findall("./lines/line") if (l.get("number") or "").isdigit()]
                if nums:
                    rec["functions"].append((m.get("name") or "?", min(nums), max(nums), None, None))
                for ln in m.findall("./lines/line"):
                    add_line(rec, ln)
    for rec in files.values():
        rec["miss"] -= rec["hit"]
    if not files:
        raise ValueError("no class elements with a filename")
    return list(files.values()), when


def add_line(rec, ln):
    num = ln.get("number") or ""
    if not num.isdigit():
        return
    n = int(num)
    hits = ln.get("hits") or "0"
    (rec["hit"] if hits.isdigit() and int(hits) > 0 else rec["miss"]).add(n)
    if (ln.get("branch") or "").lower() == "true":
        m = COND.search(ln.get("condition-coverage") or "")
        if m and n not in rec["branches"]:
            missed = [int(x) for x in (ln.get("missing-branches") or "").split(",") if x.strip().lstrip("-").isdigit()]
            rec["branches"][n] = [int(m.group(1)), int(m.group(2)), missed]


if __name__ == "__main__":
    sys.exit(treebuild.main(parse, "cobertura", __doc__))
