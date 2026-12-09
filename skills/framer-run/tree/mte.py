#!/usr/bin/env python3
"""Mutation reports in the mutation testing elements schema, in and out of the rig.

usage: mte.py from-mutmut ROOT SIDE [--out FILE]
       mte.py read REPORT [--base SUT_ROOT]
       mte.py check REPORT...

The schema is Stryker's report format (mte/VERSION names the copy). StrykerJS,
Stryker.NET and Stryker4s write it as mutation.json, and inside their HTML
report. PIT writes it through pitest-mutation-testing-elements-plugin as
report.js. The rig takes it as its mutation interchange format.

from-mutmut writes one side of the rig's own results as a report: the rows
of .framer/gain/mutants-SIDE.tsv, the triage class from survivors-SIDE.tsv,
and the tests that killed each mutant from harness/trace.tsv. SIDE is
before, harness or after.

read prints the mutants of any report, from JSON, a Stryker HTML report or
a PIT report.js, in the rig's form. explore.py reads reports in
.framer/logs/mutation/<side>/ the same way.

check holds a report to the schema, and its x-framer keys to
mte/x-framer.schema.json, the rig's extension (TREE.md, "Mutation reports").
"""
import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import check  # noqa: E402

SCHEMA = os.path.join(HERE, "mte", "mutation-testing-report-schema.json")
EXT = os.path.join(HERE, "mte", "x-framer.schema.json")
SIDES = ("before", "harness", "after")
CLASSES = ("behavior", "documented-message", "wording-only", "equivalent")
# Report status to the rig's outcome word. BuildError and Skipped are the
# names older Stryker.NET reports use.
STATUS_IN = {"Killed": "killed", "Survived": "survived", "NoCoverage": "no-tests", "Timeout": "timeout",
             "CompileError": "compile-error", "BuildError": "compile-error", "RuntimeError": "runtime-error",
             "Ignored": "ignored", "Skipped": "ignored", "Pending": "pending"}
# mutmut's words to report statuses. Anything else goes to RuntimeError with its word kept.
STATUS_OUT = {"killed": "Killed", "survived": "Survived", "no-tests": "NoCoverage", "no tests": "NoCoverage",
              "timeout": "Timeout", "suspicious": "RuntimeError", "segfault": "RuntimeError",
              "skipped": "Ignored", "not checked": "Pending"}
# Stryker's own defaults, there so the report validates. The rig doesn't read them.
THRESHOLDS = {"high": 80, "low": 60}
ASSIGN = re.compile(r"\.report\s*=\s*")


# ---- reading ----

def js_literal(s):
    """A JS object literal, such as a prettier-formatted report.js, as Python data.

    It takes quoted keys or bare ones, single or double quotes, string
    concatenation with +, trailing commas and comments, and nothing that runs."""
    out, i, n, depth = [], 0, len(s), 0
    esc = {"n": "\n", "t": "\t", "r": "\r", "b": "\b", "f": "\f", "v": "\v", "0": "\0"}

    def skip(i):
        while i < n:
            if s[i] in " \t\r\n":
                i += 1
            elif s.startswith("//", i):
                j = s.find("\n", i)
                i = n if j < 0 else j + 1
            elif s.startswith("/*", i):
                j = s.find("*/", i + 2)
                i = n if j < 0 else j + 2
            else:
                break
        return i

    def string(i):
        q, j, buf = s[i], i + 1, []
        while j < n and s[j] != q:
            if s[j] == "\\" and j + 1 < n:
                c = s[j + 1]
                if c == "u" and re.match(r"[0-9a-fA-F]{4}", s[j + 2:j + 6]):
                    buf.append(chr(int(s[j + 2:j + 6], 16)))
                    j += 6
                    continue
                if c == "x" and re.match(r"[0-9a-fA-F]{2}", s[j + 2:j + 4]):
                    buf.append(chr(int(s[j + 2:j + 4], 16)))
                    j += 4
                    continue
                if c == "\n":
                    j += 2
                    continue
                buf.append(esc.get(c, c))
                j += 2
                continue
            if q == "`" and s.startswith("${", j):
                raise ValueError("a template literal with ${} at %d" % j)
            buf.append(s[j])
            j += 1
        if j >= n:
            raise ValueError("a string that never ends at %d" % i)
        return "".join(buf), j + 1

    while i < n:
        i = skip(i)
        if i >= n:
            break
        c = s[i]
        if c in "'\"`":
            text, i = string(i)
            while True:
                k = skip(i)
                if k < n and s[k] == "+":
                    k = skip(k + 1)
                    if k < n and s[k] in "'\"`":
                        more, i = string(k)
                        text += more
                        continue
                    raise ValueError("a + that doesn't join two strings at %d" % k)
                break
            out.append(json.dumps(text))
        elif c in "{[":
            depth += 1
            out.append(c)
            i += 1
        elif c in "}]":
            depth -= 1
            if out and out[-1] == ",":
                out.pop()
            out.append(c)
            i += 1
            if depth == 0:
                break
        elif c in ",:":
            out.append(c)
            i += 1
        else:
            m = re.compile(r"-?(?:\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)").match(s, i)
            if m:
                out.append(m.group(0))
                i = m.end()
                continue
            m = re.compile(r"[A-Za-z_$][\w$]*").match(s, i)
            if not m:
                raise ValueError("unexpected %r at %d" % (c, i))
            word = m.group(0)
            i = m.end()
            if word in ("true", "false", "null"):
                out.append(word)
            elif word == "undefined":
                out.append("null")
            else:
                out.append(json.dumps(word))
    return json.loads("".join(out))


def load(text):
    """A report from mutation.json, a Stryker HTML report, or a PIT report.js."""
    t = text.lstrip("﻿ \t\r\n")
    if t.startswith("{"):
        return json.loads(t)
    # The HTML report bundles the elements' own code, which assigns .report too.
    # The data is the last assignment of an object.
    found = [m for m in ASSIGN.finditer(text) if text[m.end():m.end() + 1] == "{"]
    if not found:
        raise ValueError("no report JSON, and no .report = assignment")
    body = text[found[-1].end():]
    # Stryker's HTML splits "<" from what follows it with "+" so no </script> closes the tag.
    # A quote inside a JSON string is always escaped, so a bare "+" is always a join.
    try:
        rep, _ = json.JSONDecoder().raw_decode(body.replace('"+"', ""))
        return rep
    except ValueError:
        return js_literal(body)


def source_line(source, n):
    lines = (source or "").splitlines()
    return lines[n - 1] if 0 < n <= len(lines) else None


def mutated(source, loc, replacement):
    """The source line with the replacement in place, when the mutant sits on one line."""
    s, e = loc.get("start") or {}, loc.get("end") or {}
    line = source_line(source, s.get("line", 0))
    if line is None or replacement is None or s.get("line") != e.get("line"):
        return None
    a, b = max(0, s.get("column", 1) - 1), max(0, e.get("column", 1) - 1)
    return line[:a] + replacement + line[b:]


def test_names(rep):
    names = {}
    for tfile, tf in (rep.get("testFiles") or {}).items():
        for t in (tf or {}).get("tests") or []:
            tid, name = str(t.get("id", "")), str(t.get("name", ""))
            if tid in names or not tid:
                continue
            # The rig's own ids are file::test already.
            names[tid] = tid if "::" in tid else ("%s::%s" % (tfile, name) if tfile else name)
    return names


def mutants(rep, where=lambda key: key):
    """The rig's mutants from a report: [{id, file, line, operator, text, outcome, class, triage, killers}].
    where maps a report's file key to the rig's path for it."""
    if not isinstance(rep, dict) or not isinstance(rep.get("files"), dict):
        raise ValueError("no files map")
    names = test_names(rep)
    out = []
    for key, f in rep["files"].items():
        src = (f or {}).get("source")
        path = where(key)
        for m in (f or {}).get("mutants") or []:
            loc = m.get("location") or {}
            line = int((loc.get("start") or {}).get("line") or 0)
            ext = m.get("x-framer") if isinstance(m.get("x-framer"), dict) else {}
            status = str(m.get("status", ""))
            text = mutated(src, loc, m.get("replacement"))
            if text is None:
                text = str(m.get("replacement") if m.get("replacement") is not None else m.get("description", ""))
            cls = ext.get("class") if ext.get("class") in CLASSES else None
            out.append({"id": str(m.get("id", "")), "file": path, "line": line,
                        "operator": str(m.get("mutatorName", "")), "text": text,
                        "outcome": ext.get("outcome") or STATUS_IN.get(status, status.lower() or None),
                        "class": cls, "triage": ext.get("triage") if isinstance(ext.get("triage"), dict) else None,
                        "killers": [names.get(str(k), str(k)) for k in m.get("killedBy") or []]})
    return out


# ---- writing ----

def tsv(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return [line.rstrip("\n").split("\t") for line in f if line.strip() and not line.startswith("#")]
    except OSError:
        return None


def from_mutmut(root, side):
    """One side of the rig's mutmut results as a report."""
    if side not in SIDES:
        raise ValueError("side is %r, want before, harness or after" % side)
    rows = tsv(os.path.join(root, ".framer", "gain", "mutants-%s.tsv" % side))
    if rows is None:
        raise ValueError(".framer/gain/mutants-%s.tsv isn't there" % side)
    triage = {}
    if side != "harness":
        for r in tsv(os.path.join(root, ".framer", "gain", "survivors-%s.tsv" % side)) or []:
            if len(r) >= 7:
                triage[r[0]] = {"class": r[4], "equivalent": r[5], "why": r[6]}
    killers, tests, measured = {}, {}, False
    trace = tsv(os.path.join(root, "harness", "trace.tsv")) or []
    head = trace[0] if trace and trace[0][:2] == ["file", "test"] else None
    for r in trace[1:] if head else []:
        row = dict(zip(head, r))
        tid = "%s::%s" % (row.get("file", ""), row.get("test", ""))
        tests.setdefault(row.get("file", ""), []).append({"id": tid, "name": row.get("test", "")})
        if row.get("kills_run"):
            measured = True
        for k in (row.get("killed") or "").split(","):
            if k:
                killers.setdefault(k, []).append(tid)
    sources, files = {}, {}
    for r in rows:
        if len(r) < 4:
            continue
        mid, path, raw = r[0], r[1], r[3]
        if path not in sources:
            try:
                with open(os.path.join(root, path), encoding="utf-8", errors="replace") as f:
                    sources[path] = f.read()
            except OSError:
                sources[path] = ""
            lang = {"py": "python"}.get(path.rsplit(".", 1)[-1], "python")
            files[path] = {"language": lang, "source": sources[path], "mutants": []}
        line = int(r[2]) if r[2].isdigit() and int(r[2]) > 0 else 1
        text = r[4] if len(r) > 4 else ""
        src = source_line(sources[path], line) or ""
        start, end, repl = 1, len(src) + 1, None
        # mutmut's change reads "old -> new". When old sits once on the line,
        # the location covers it and new is the replacement.
        if " -> " in text:
            old, new = text.split(" -> ", 1)
            if old and src.count(old) == 1:
                start = src.index(old) + 1
                end, repl = start + len(old), new
        status = STATUS_OUT.get(raw, "RuntimeError")
        tr = triage.get(mid)
        cls = None
        if tr:
            cls = "equivalent" if tr["equivalent"] in ("likely", "yes") else (tr["class"] if tr["class"] in CLASSES else None)
        m = {"id": mid, "mutatorName": (r[5] if len(r) > 5 and r[5] else "mutmut"), "description": text,
             "location": {"start": {"line": line, "column": start}, "end": {"line": line, "column": end}},
             "status": status, "statusReason": "mutmut: %s" % raw,
             "x-framer": {"class": cls, "triage": tr, "killedByAll": measured, "outcome": raw}}
        if repl is not None:
            m["replacement"] = repl
        if status == "Killed" and killers.get(mid):
            m["killedBy"] = killers[mid]
        files[path]["mutants"].append(m)
    rep = {"schemaVersion": "1.0", "thresholds": dict(THRESHOLDS), "files": files,
           "framework": {"name": "mutmut"},
           "x-framer": {"version": "1", "side": side, "tool": "mutmut", "killsMeasured": measured}}
    if tests:
        rep["testFiles"] = {f: {"tests": ts} for f, ts in sorted(tests.items())}
    return rep


# ---- checking ----

def problems(rep):
    """Where a report breaks the upstream schema or the x-framer extension."""
    up, ext = check.Schema(SCHEMA), check.Schema(EXT)
    out = up.errors(rep, up.root)
    if isinstance(rep, dict) and "x-framer" in rep:
        out += ext.errors(rep["x-framer"], ext.root["definitions"]["report"], "$.x-framer")
    for key, f in (rep.get("files") or {}).items() if isinstance(rep, dict) else []:
        for i, m in enumerate((f or {}).get("mutants") or []):
            if isinstance(m, dict) and "x-framer" in m:
                out += ext.errors(m["x-framer"], ext.root["definitions"]["mutant"],
                                  "$.files[%s].mutants[%d].x-framer" % (json.dumps(key), i))
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.strip().splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("from-mutmut")
    a.add_argument("root")
    a.add_argument("side")
    a.add_argument("--out")
    b = sub.add_parser("read")
    b.add_argument("report")
    c = sub.add_parser("check")
    c.add_argument("reports", nargs="+")
    args = ap.parse_args(argv[1:])
    if args.cmd == "from-mutmut":
        try:
            rep = from_mutmut(args.root, args.side)
        except ValueError as e:
            print("mte.py: %s" % e, file=sys.stderr)
            return 1
        text = json.dumps(rep, separators=(",", ":"))
        if args.out:
            with open(args.out + ".tmp", "w", encoding="utf-8") as f:
                f.write(text)
            os.replace(args.out + ".tmp", args.out)
        else:
            print(text)
        return 0
    if args.cmd == "read":
        try:
            with open(args.report, encoding="utf-8", errors="replace") as f:
                ms = mutants(load(f.read()))
        except (OSError, ValueError) as e:
            print("mte.py: %s: %s" % (args.report, e), file=sys.stderr)
            return 1
        json.dump(ms, sys.stdout, separators=(",", ":"))
        print()
        return 0
    bad = 0
    for p in args.reports:
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                rep = load(f.read())
        except (OSError, ValueError) as e:
            print("%s: can't read it: %s" % (p, e))
            bad += 1
            continue
        probs = problems(rep)
        for w, msg in probs[:40]:
            print("%s: %s: %s" % (p, w, msg))
        if probs:
            bad += 1
        else:
            n = sum(len((f or {}).get("mutants") or []) for f in rep["files"].values())
            print("%s: ok, %d files, %d mutants" % (p, len(rep["files"]), n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
