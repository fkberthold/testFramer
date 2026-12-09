#!/usr/bin/env python3
"""Connector: a JaCoCo XML report to a coverage tree.

usage: jacoco.py REPORT [--base SUT_ROOT] [--out FILE]

JaCoCo XML comes from the JaCoCo Maven and Gradle plugins and its CLI, for
Java, Kotlin and Scala on the JVM. Each package element holds sourcefile
elements, and each line element there gives missed and covered
instructions (mi, ci) and branches (mb, cb). A line with ci above 0 is hit.
Class method elements give functions, with their first line and their own
LINE counter. A report names a file by package dir and name, such as
shop/cart/Cart.java, which the connector looks for under the SUT's source
roots when --base is given. The group is the report's package.
"""
import os
import sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import treebuild  # noqa: E402

ROOTS = ("", "src/main/java", "src/main/kotlin", "src/main/scala", "src", "app/src/main/java")


def locate(rel, base):
    """The file's path from the SUT root, when it's under a source root there."""
    if not base:
        return rel
    for r in ROOTS:
        if os.path.isfile(os.path.join(base, r, rel)):
            return os.path.join(r, rel) if r else rel
    for dirpath, dirs, files in os.walk(base):
        dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("node_modules", "build", "target")]
        if os.path.join(dirpath, os.path.basename(rel)).endswith("/" + rel):
            return os.path.relpath(os.path.join(dirpath, os.path.basename(rel)), base)
    return rel


def counter(el, kind):
    for c in el.findall("counter"):
        if c.get("type") == kind:
            return int(c.get("covered") or 0), int(c.get("missed") or 0)
    return None


def parse(text, base):
    # The DOCTYPE names report.dtd, which ElementTree never fetches.
    root = ET.fromstring(text)
    if root.tag != "report":
        raise ValueError("root element is %s, not report" % root.tag)
    when = None
    s = root.find("sessioninfo")
    if s is not None and (s.get("dump") or "").isdigit():
        import datetime
        when = datetime.datetime.fromtimestamp(int(s.get("dump")) / 1000).isoformat(timespec="seconds")
    records = []
    for pkg in root.iter("package"):
        pname = (pkg.get("name") or "").replace("/", ".")
        methods = {}
        for cls in pkg.findall("class"):
            src = cls.get("sourcefilename")
            for m in cls.findall("method"):
                ln = m.get("line") or ""
                lc = counter(m, "LINE")
                if not ln.isdigit() or lc is None:
                    continue
                name = (cls.get("name") or "").rsplit("/", 1)[-1] + "." + (m.get("name") or "?")
                methods.setdefault(src, []).append((name, int(ln), None, lc[0], lc[0] + lc[1]))
        for sf in pkg.findall("sourcefile"):
            name = sf.get("name") or ""
            rel = (pkg.get("name") + "/" + name) if pkg.get("name") else name
            rec = {"path": locate(rel, base), "hit": set(), "miss": set(), "branches": {},
                   "functions": methods.get(name, []), "group": (pname or ".", "package")}
            for ln in sf.findall("line"):
                n = int(ln.get("nr"))
                ci, mb, cb = int(ln.get("ci") or 0), int(ln.get("mb") or 0), int(ln.get("cb") or 0)
                (rec["hit"] if ci > 0 else rec["miss"]).add(n)
                if mb + cb:
                    rec["branches"][n] = [cb, mb + cb, []]
            records.append(rec)
    if not records:
        raise ValueError("no sourcefile elements")
    return records, when


if __name__ == "__main__":
    sys.exit(treebuild.main(parse, "jacoco", __doc__))
