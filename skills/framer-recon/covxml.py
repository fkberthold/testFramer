#!/usr/bin/env python3
"""Turn a Cobertura, scoverage or JaCoCo XML report into lcov on stdout.

usage: covxml.py REPORT [ROOT]

cov2tsv.sh reads XML through this, and a per-test cover run that gets XML
from its tool pipes it through here to write lcov at $OUT. trace.py,
covunion.py and the other per-test readers know coverage.py JSON and lcov,
so one converter keeps every one of them working (testFramer-own.198).

Cobertura comes from sbt-scoverage, coverlet, coverage.py and others. A
line counts once, ran when any of its line elements has hits. scoverage
writes one line element per statement, so line numbers repeat. A branch
line's condition-coverage "50% (1/2)" gives 2 lcov branches, the first 1
taken. It says how many ran, not which, so a union of two tests' reports
can undercount. A branch line with no condition-coverage, as scoverage
writes, gives no branches.

scoverage.xml gives a line for each statement's line. Each branch
statement is a branch, as scoverage counts them, numbered on its line by
its start offset. Ignored statements stay out.

A relative Cobertura filename joins the first absolute source it exists
under, else the first absolute source under ROOT, else stays relative.
Exit 1 when the XML is neither format or names no file.
"""
import os
import re
import sys
import xml.etree.ElementTree as ET

COND = re.compile(r"\((\d+)/(\d+)\)")


def cobertura_path(fname, sources, root):
    if os.path.isabs(fname):
        return fname
    absolute = [s for s in sources if os.path.isabs(s)]
    for s in absolute:
        if os.path.exists(os.path.join(s, fname)):
            return os.path.join(s, fname)
    if root:
        for s in absolute:
            if os.path.normpath(s).startswith(root + os.sep):
                return os.path.join(s, fname)
    return fname


def cobertura(doc, root):
    sources = [s.text.strip() for s in doc.iter("source") if s.text and s.text.strip()]
    files = {}
    for cls in doc.iter("class"):
        fname = cls.get("filename") or ""
        if not fname:
            continue
        f = files.setdefault(cobertura_path(fname, sources, root), {"da": {}, "br": {}})
        for ln in cls.iter("line"):
            num = ln.get("number") or ""
            if not num.isdigit():
                continue
            n = int(num)
            hits = ln.get("hits") or "0"
            f["da"][n] = max(f["da"].get(n, 0), int(hits) if hits.isdigit() else 0)
            m = COND.search(ln.get("condition-coverage") or "")
            if m and (ln.get("branch") or "").lower() == "true" and n not in f["br"]:
                c, t = int(m.group(1)), int(m.group(2))
                f["br"][n] = [1 if k < c else 0 for k in range(t)]
    return files


def scoverage(doc):
    files, branches = {}, {}
    for cls in doc.iter("class"):
        for st in cls.iter("statement"):
            if (st.get("ignored") or "").lower() == "true":
                continue
            num, cnt = st.get("line") or "", st.get("invocation-count") or "0"
            if not num.isdigit():
                continue
            path = st.get("source") or cls.get("filename") or ""
            if not path:
                continue
            n, hits = int(num), int(cnt) if cnt.isdigit() else 0
            f = files.setdefault(path, {"da": {}, "br": {}})
            f["da"][n] = max(f["da"].get(n, 0), hits)
            if (st.get("branch") or "").lower() == "true":
                start = st.get("start") or ""
                branches.setdefault((path, n), []).append((int(start) if start.isdigit() else 0, hits))
    for (path, n), arms in branches.items():
        files[path]["br"][n] = [h for _, h in sorted(arms)]
    return files


def jacoco(doc):
    """JaCoCo's report XML, as Java's profile writes it (testFramer-2fw).

    Each package's sourcefile has a line element a line, with mi and ci its
    missed and covered instructions and mb and cb its missed and covered
    branches. A line ran when ci is above 0. Its branches are cb taken, then
    mb not. A path is package/file, from the source root, such as
    org/apache/commons/cli/Option.java under src/main/java, so cov2tsv.sh's
    base or a cover-test body puts that root in front.
    """
    files = {}
    for pkg in doc.iter("package"):
        name = pkg.get("name") or ""
        for sf in pkg.iter("sourcefile"):
            path = (name + "/" if name else "") + (sf.get("name") or "")
            f = files.setdefault(path, {"da": {}, "br": {}})
            for ln in sf.iter("line"):
                nr = ln.get("nr") or ""
                if not nr.isdigit():
                    continue
                n = int(nr)

                def num(k):
                    v = ln.get(k) or "0"
                    return int(v) if v.isdigit() else 0
                f["da"][n] = max(f["da"].get(n, 0), 1 if num("ci") > 0 else 0)
                if num("mb") + num("cb"):
                    f["br"][n] = [1] * num("cb") + [0] * num("mb")
    return files


def lcov(files):
    out = []
    for path in sorted(files):
        f = files[path]
        out.append("SF:" + path)
        for n in sorted(f["br"]):
            out += ["BRDA:%d,0,%d,%d" % (n, k, h) for k, h in enumerate(f["br"][n])]
        if f["br"]:
            arms = [h for v in f["br"].values() for h in v]
            out += ["BRF:%d" % len(arms), "BRH:%d" % sum(1 for h in arms if h > 0)]
        out += ["DA:%d,%d" % (n, h) for n, h in sorted(f["da"].items())]
        out += ["LF:%d" % len(f["da"]), "LH:%d" % sum(1 for h in f["da"].values() if h > 0), "end_of_record"]
    return "\n".join(out) + "\n"


def main(argv):
    if len(argv) not in (2, 3):
        print("usage: covxml.py REPORT [ROOT]", file=sys.stderr)
        return 2
    report = argv[1]
    root = os.path.normpath(os.path.abspath(argv[2])) if len(argv) == 3 else ""
    try:
        doc = ET.parse(report).getroot()
    except (OSError, ET.ParseError) as e:
        print("covxml.py: can't read %s as XML (%s)" % (report, e), file=sys.stderr)
        return 1
    if doc.tag == "coverage":
        files = cobertura(doc, root)
    elif doc.tag == "scoverage":
        files = scoverage(doc)
    elif doc.tag == "report" and doc.find("package") is not None:
        files = jacoco(doc)
    else:
        print("covxml.py: %s isn't Cobertura, scoverage or JaCoCo XML, its root element is %s." % (report, doc.tag),
              file=sys.stderr)
        return 1
    if not files:
        print("covxml.py: %s names no files, so there's nothing to count." % report, file=sys.stderr)
        return 1
    sys.stdout.write(lcov(files))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
