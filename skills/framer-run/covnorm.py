#!/usr/bin/env python3
"""Put a per-test cover report in the one form every reader joins on.

usage: covnorm.py REPORT ROOT

trace.sh covers runs this on each report a cover-run writes, and on each
one it reuses. It does two things, then prints the report's path.

- The extension follows the content. A report that starts with "{" is
  coverage.py JSON and ends in .json. Anything else is lcov and ends in
  .info. trace.sh names OUT .json unless the cover-run says lcov, so a
  cover-run that pipes XML through covxml.py wrote lcov to N.json. trace.py
  read it as lcov and covunion.py skipped it as bad JSON. Run auto-scala-1
  gave TRACE 930 lines for one test and gain.md "at least +0" from the same
  reports (testFramer-own.228).
- Each file key becomes a path from ROOT. A file in a copy of the SUT, such
  as the mutation copy at .framer/logs/mutation/inc/work, maps to the file
  under sut/ with the longest matching tail. A copy file with no match
  under sut/, such as generated code in the copy's target/, isn't SUT
  source, so it's dropped. In auto-scala-1 TRACE's By module table named 91
  copy paths and no sut/ path.

- A path relative to sut/, as node's coverage writes from the cover-run's
  cwd, becomes a path from ROOT. One that leaves sut/ ends up under
  harness/, as a harness support file does, or is dropped, as the rig's
  js-deps.mjs hook under .claude/ is. Smoke run cc-smoke-2's reports named
  both as sut/../..., and every reader counted them as SUT source
  (testFramer-6w8.27).

A path under sut/ or harness/ stays. So does one outside ROOT with no match
under sut/, which every reader already treats as not SUT code. Any other
file under ROOT isn't SUT source, so it's dropped. Exit 1 when the report
can't be read, 2 on usage.
"""
import json
import os
import sys


def mapper(root):
    """A function from a report's file key to its key from ROOT, or None to drop it."""
    root = os.path.normpath(os.path.abspath(root))
    real = os.path.realpath(root)
    sut = os.path.join(root, "sut")
    seen = {}

    def tail(parts):
        for i in range(len(parts)):
            cand = os.path.join(*parts[i:])
            if os.path.isfile(os.path.join(sut, cand)):
                return "sut/" + cand
        return None

    def under_root(r):
        """A path from ROOT, normalized: sut/ and harness/ stay, a copy under
        .framer maps to sut/, and any other file under ROOT is dropped."""
        if r.startswith("sut/") or r.startswith("harness/"):
            return r
        if r.startswith(".framer/"):
            return tail(r.split(os.sep))
        return r if r.startswith("../") or not os.path.exists(os.path.join(root, r)) else None

    def key(path):
        if path in seen:
            return seen[path]
        p = os.path.normpath(path)
        out = p
        r = None
        for base in (root, real):
            if p.startswith(base + os.sep):
                r = p[len(base) + 1:]
                break
        if r is not None:
            out = under_root(r)
        elif os.path.isabs(p):
            # A copy outside ROOT, as a cover-run in /tmp would make.
            out = tail(p.strip(os.sep).split(os.sep)) or p
        elif not (p.startswith("sut/") or p.startswith("harness/")):
            if p.startswith(".framer/"):
                out = tail(p.split(os.sep))
            elif not os.path.exists(os.path.join(root, p)) and os.path.exists(os.path.join(sut, p)):
                out = under_root(os.path.normpath(os.path.join("sut", p)))
            elif os.path.exists(os.path.join(root, p)):
                out = under_root(p)
        seen[path] = out
        return out
    return key


def norm_json(doc, key):
    files = {}
    for k, v in (doc.get("files") or {}).items():
        nk = key(k)
        if nk is not None and nk not in files:
            files[nk] = v
    doc["files"] = files
    return json.dumps(doc) + "\n"


def norm_lcov(text, key):
    out, keep = [], True
    for line in text.splitlines():
        if line.startswith("SF:"):
            nk = key(line[3:].strip())
            keep = nk is not None
            if keep:
                out.append("SF:" + nk)
        elif keep:
            out.append(line)
        if line.strip() == "end_of_record":
            keep = True
    return "\n".join(out) + "\n"


def main(argv):
    if len(argv) != 3:
        print("usage: covnorm.py REPORT ROOT", file=sys.stderr)
        return 2
    path, root = argv[1], argv[2]
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as e:
        print("covnorm: can't read %s (%s)" % (path, e), file=sys.stderr)
        return 1
    key = mapper(root)
    stem = path.rsplit(".", 1)[0] if path.endswith((".json", ".info")) else path
    if text.lstrip().startswith("{"):
        try:
            body, ext = norm_json(json.loads(text), key), ".json"
        except ValueError as e:
            print("covnorm: %s starts like JSON but isn't (%s)" % (path, e), file=sys.stderr)
            return 1
    else:
        body, ext = norm_lcov(text, key), ".info"
    dest = stem + ext
    with open(dest + ".tmp", "w", encoding="utf-8") as f:
        f.write(body)
    os.replace(dest + ".tmp", dest)
    if dest != path:
        os.remove(path)
    print(dest)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
