#!/usr/bin/env python3
"""Stryker4s through the mutation lane, by mutant id (testFramer-own.197).

usage: stryker.py list [--cmd CMD] [--prefix P] FILE...   (from the copy)
       stryker.py catalog REPORT
       stryker.py by-file                                 (queue rows on stdin)
       stryker.py run [--cmd CMD] [--prefix P] ID...      (from the copy)
       stryker.py results                                 (from the copy)
       stryker.py apply REPORT... MUTANT TARGET
       stryker.py junit DIR OUT [--since EPOCH]

The lane drives a tool by mutant id. Stryker4s runs every mutant of the
files its mutate globs match, in one pass, with ids it numbers afresh each
run. It has no per-mutant filter and no apply. This script gives it what
the lane needs.

An id is the file from the copy root, the start line and column, and a
number among the mutants that start there, as in
src/main/scala/tiny/Price.scala:6:30:1. The number follows end, mutator and
replacement, so the same source gives the same ids on any run.

list runs Stryker4s once on FILEs with a test filter that matches no test,
so every mutant reads NoCoverage and no test runs. It keeps that report in
.stryker-lane/list.json and prints catalog rows, as catalog does.
catalog prints id, file, line, kind, change for each mutant of a report.
The file gets PREFIX (default sut/), or none for a path under harness/.
The kind is mutants.py's, except where the mutator says more:
EqualityOperator is boundary, or negate between == and !=.
LogicalOperator and ConditionalExpression are logic, BooleanLiteral is
negate, StringLiteral and RegularExpression are string.

by-file reorders a mutants.sh queue so each file's mutants run together,
files in the order they first show. Stryker4s runs a whole file at a time,
so a queue that gives files turns runs every file in its first batch.

run runs the files that hold the given ids, one Stryker4s call a file, and
keeps each mutant's status in .stryker-lane/results.tsv under a hash of
the copy's inputs: every file outside target, results and dot dirs, and
stryker4s.conf as the SUT wrote it. An id that already has a status under
the current hash doesn't run again. When the harness changes, the hash
does, so a per-merge job reruns its mutants. Each call puts the file in
mutate, json in reporters and 0 in thresholds.break, after a marker line at
the end of stryker4s.conf. It takes them out again when the call ends or is
stopped, and any call first strips a marker a killed run left. Each run's
report, with stable ids and the rig's test names, goes to
.stryker-lane/reports/. A killer's name is its test file from the repo
root, then ::, then its test name, as provenance.py names it. Stryker4s
names a test file from its test source root, so run finds the file in the
copy. The exit is Stryker4s's first failing one, and its output passes
through, so mutbatch.sh's --abort sees "Initial test run failed".
CMD defaults to `sbt --batch stryker`, with `--java-home "$JAVA_HOME"`
when JAVA_HOME is set. devbox's sbt runs on its own JDK 21 and ignores
JAVA_HOME, so a SUT on another JDK needs the flag (profiles/scala.md).
When ROOT names the working repo and no caller sourced sut-env.sh (no
FRAMER_TREE), list and run source it for ROOT first. A SUT whose tests
need a service then gets the settings in .framer/test.env, as the other
lanes' runs do. A test.env that fails to load stops the call.

results prints id TAB status for the current hash, for mutants.sh rows:
killed, survived, no-tests, timeout, compile-error, runtime-error or
ignored. A pending mutant never ran, so it reads not-checked.

apply puts one mutant into TARGET, for the kill check's .framer/kill-apply.
For Stryker4s, REPORT is list.json. It checks that TARGET holds the mutated
span's text where the report puts it, and exits 1 with the reason when it
doesn't. It takes several REPORTs, and expands one that holds * ? or [ as
a glob, so a quoted glob reads whatever reports exist when it runs. A
report that doesn't load is skipped with a note. An id that names different
mutants in two reports isn't applied, since StrykerJS numbers each run from
0. A StrykerJS lane's stable id, as in lib/mocompiler.js#13:33:BlockStatement:0,
names the file, the start line and column, the mutator and a number n
(testFramer-6w8.21). apply finds the report file whose key ends with that
path, and its mutants there. The same mutant in several reports is one.
When more than one matches, n counts that file's mutants by start line and
column, end, mutator and replacement, else in the report's own order, and
stderr says which it took.

junit joins the JUnit files under DIR into OUT, for a preflight. sbt
writes one TEST-<suite>.xml a suite under target/test-reports. --since
keeps only files written at or after EPOCH.
"""
import argparse
import glob
import hashlib
import json
import os
import re
import shlex
import signal
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "framer-run", "tree"))
import mutants  # noqa: E402
import mte  # noqa: E402

STATE = ".stryker-lane"
CONF = "stryker4s.conf"
MARK = "# stryker.py: lines below are its own, for one call"
NO_TEST = "framer.stryker.NoTestMatchesThis"
SKIP_DIRS = {"target", "results", "node_modules", "__pycache__"}
BY_MUTATOR = {"LogicalOperator": "logic", "ConditionalExpression": "logic", "BooleanLiteral": "negate",
              "StringLiteral": "string", "RegularExpression": "string"}
# Report status to the rig's word. Pending never ran, so mutants.sh rows drops it.
STATUS = dict(mte.STATUS_IN, Pending="not-checked")
# A StrykerJS lane's stable id: lib/mocompiler.js#13:33:BlockStatement:0.
STABLE_JS = re.compile(r"(.+)#(\d+):(\d+):([A-Za-z]\w*):(\d+)")


# ---- ids and reports ----

def rig_path(p, prefix):
    p = p.replace(os.sep, "/")
    while p.startswith("./"):
        p = p[2:]
    return p if p.startswith("harness/") else prefix + p


def stable(rep):
    """{Stryker's mutant id: the stable id} for a report."""
    out = {}
    for key, f in (rep.get("files") or {}).items():
        at = {}
        for m in (f or {}).get("mutants") or []:
            s = (m.get("location") or {}).get("start") or {}
            at.setdefault((s.get("line", 0), s.get("column", 0)), []).append(m)
        for (line, col), ms in at.items():
            ms.sort(key=lambda m: ((m.get("location") or {}).get("end", {}).get("line", 0),
                                   (m.get("location") or {}).get("end", {}).get("column", 0),
                                   str(m.get("mutatorName", "")), str(m.get("replacement", ""))))
            for i, m in enumerate(ms):
                out[str(m.get("id"))] = f"{key}:{line}:{col}:{i}"
    return out


def file_of(mid):
    """The copy-relative file of a stable id."""
    parts = mid.rsplit(":", 3)
    return parts[0] if len(parts) == 4 and all(p.isdigit() for p in parts[1:]) else None


def walk(root):
    """Copy-relative paths of the files that count as inputs, sorted."""
    out = []
    for d, dirs, files in os.walk(root):
        dirs[:] = sorted(x for x in dirs if not x.startswith(".") and x not in SKIP_DIRS)
        for f in files:
            out.append(os.path.relpath(os.path.join(d, f), root))
    return sorted(out)


def find_test_file(key, files, name):
    """The copy path of a test file Stryker4s names from its test source root."""
    hits = [p for p in files if p == key or p.endswith("/" + key)]
    if len(hits) > 1:
        short = name.rsplit(".", 1)[-1]
        with_name = []
        for p in hits:
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    if short and short in f.read():
                        with_name.append(p)
            except OSError:
                pass
        hits = with_name or hits
    return hits[0] if hits else key


def split_name(full, path):
    """(classname, test) from a Stryker4s test name such as tiny.PriceSuite.grade A."""
    stem = os.path.splitext(os.path.basename(path))[0]
    m = re.search(r"(?:^|\.)" + re.escape(stem) + r"\.", full)
    if not m:
        return "", full
    return full[:m.end() - 1], full[m.end():]


def normalize(rep, prefix, files=None):
    """The report with stable ids, test files from the repo root and tests as file::name."""
    ids = stable(rep)
    files = walk(".") if files is None else files
    tests, test_files = {}, {}
    for key, tf in (rep.get("testFiles") or {}).items():
        ts = (tf or {}).get("tests") or []
        path = find_test_file(key, files, str(ts[0].get("name", "")) if ts else "")
        rp = rig_path(path, prefix)
        out = []
        for t in ts:
            cl, name = split_name(str(t.get("name", "")), path)
            node = f"{rp}::{name}"
            tests[str(t.get("id"))] = node
            out.append(dict(t, id=node, name=str(t.get("name", ""))))
        test_files.setdefault(rp, {"tests": []})["tests"] += out
    new = dict(rep)
    new["files"] = {}
    for key, f in (rep.get("files") or {}).items():
        ms = []
        for m in (f or {}).get("mutants") or []:
            m = dict(m, id=ids[str(m.get("id"))])
            for k in ("killedBy", "coveredBy"):
                if isinstance(m.get(k), list):
                    m[k] = [tests.get(str(x), str(x)) for x in m[k]]
            ms.append(m)
        new["files"][key] = dict(f, mutants=sorted(ms, key=lambda m: m["id"]))
    if test_files:
        new["testFiles"] = test_files
    return new


def snippet(src, loc):
    """The source text a location covers, lines joined by a space."""
    lines = (src or "").splitlines()
    s, e = loc.get("start") or {}, loc.get("end") or {}
    a, b = s.get("line", 0), e.get("line", 0)
    if not (0 < a <= b <= len(lines)):
        return None
    if a == b:
        return lines[a - 1][s.get("column", 1) - 1:e.get("column", 1) - 1]
    part = [lines[a - 1][s.get("column", 1) - 1:]] + lines[a:b - 1] + [lines[b - 1][:e.get("column", 1) - 1]]
    return " ".join(x.strip() for x in part)


def catalog_rows(rep, prefix):
    out = []
    for key, f in sorted((rep.get("files") or {}).items()):
        src = (f or {}).get("source") or ""
        for m in (f or {}).get("mutants") or []:
            loc = m.get("location") or {}
            old = snippet(src, loc)
            new = str(m.get("replacement", ""))
            k, change = mutants.kind(old if old is not None else "", new)
            mut = str(m.get("mutatorName", ""))
            if mut == "EqualityOperator":
                k = "negate" if {(old or "").strip(), new.strip()} == {"==", "!="} else "boundary"
            k = BY_MUTATOR.get(mut, k)
            line = int((loc.get("start") or {}).get("line") or 0)
            out.append([str(m["id"]), rig_path(key, prefix), str(line), k, change])
    return sorted(out, key=lambda r: [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", r[0])])


def load_report(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return mte.load(f.read())


# ---- the copy's state ----

def strip_conf():
    """Take a marker and the lines after it out of stryker4s.conf. Returns the SUT's text, or None."""
    if not os.path.isfile(CONF):
        return None
    with open(CONF, encoding="utf-8") as f:
        text = f.read()
    if MARK in text:
        text = text[:text.index(MARK)].rstrip("\n")
        text = text + "\n" if text else ""
        if text:
            with open(CONF, "w", encoding="utf-8") as f:
                f.write(text)
        else:
            os.remove(CONF)
    return text if os.path.isfile(CONF) else None


def inputs_hash():
    h = hashlib.sha1()
    for p in walk("."):
        try:
            st = os.stat(p)
            h.update(p.encode() + b"\0")
            if st.st_size > 10 * 1024 * 1024:
                h.update(f"{st.st_size}:{int(st.st_mtime)}".encode())
            else:
                with open(p, "rb") as f:
                    h.update(hashlib.sha1(f.read()).digest())
        except OSError:
            continue
    return h.hexdigest()


def stored(key):
    """{stable id: status} under the inputs hash key."""
    out = {}
    try:
        with open(os.path.join(STATE, "results.tsv"), encoding="utf-8") as f:
            for line in f:
                r = line.rstrip("\n").split("\t")
                if len(r) >= 3 and r[0] == key:
                    out[r[1]] = r[2]
    except OSError:
        pass
    return out


def newest_report(t0):
    best = None
    for p in glob.glob(os.path.join("target", "stryker4s-report", "*", "report.json")) + \
            glob.glob(os.path.join("out", "**", "stryker4s-report", "*", "report.json"), recursive=True):
        try:
            mt = os.path.getmtime(p)
        except OSError:
            continue
        if mt >= t0 - 1 and (best is None or mt > best[0]):
            best = (mt, p)
    return best[1] if best else None


class Conf:
    """stryker4s.conf with one call's lines after the marker, put back on exit or a signal."""

    def __init__(self, lines):
        self.lines = lines

    def __enter__(self):
        self.had = strip_conf() is not None
        with open(CONF, "a", encoding="utf-8") as f:
            f.write(MARK + "\n" + "".join(x + "\n" for x in self.lines))
        return self

    def __exit__(self, *exc):
        strip_conf()
        if not self.had and os.path.isfile(CONF) and not os.path.getsize(CONF):
            os.remove(CONF)


def stryker(cmd, lines, out=None):
    """Run CMD with LINES in stryker4s.conf. Returns (exit, report path or None, seconds)."""
    t0 = time.time()
    child = {}

    def stop(sig, _frame):
        p = child.get("p")
        if p and p.poll() is None:
            try:
                os.killpg(p.pid, signal.SIGTERM)
            except OSError:
                pass
            try:
                p.wait(timeout=20)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, signal.SIGKILL)
        strip_conf()
        sys.exit(128 + sig)

    old = {s: signal.signal(s, stop) for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)}
    try:
        with Conf(lines):
            sys.stdout.flush()
            child["p"] = subprocess.Popen(["bash", "-c", with_env(cmd)], start_new_session=True, stdout=out)
            rc = child["p"].wait()
    finally:
        for s, h in old.items():
            signal.signal(s, h)
    return rc, newest_report(t0), int(time.time() - t0)


def with_env(cmd):
    """CMD after sut-env.sh for the working repo in ROOT, unless a caller sourced it."""
    root = os.environ.get("ROOT", "")
    if os.environ.get("FRAMER_TREE") or not root or not os.path.isdir(os.path.join(root, ".framer")):
        return cmd
    return f'. {shlex.quote(os.path.join(HERE, "sut-env.sh"))} "$ROOT" && {{ {cmd}\n}}'


def quote(xs):
    return "[" + ", ".join(json.dumps(x) for x in xs) + "]"


def save(rep, tag):
    d = os.path.join(STATE, "reports")
    os.makedirs(d, exist_ok=True)
    path = os.path.join(d, f"{int(time.time() * 1000)}-{tag}.json")
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        json.dump(rep, f, separators=(",", ":"))
    os.replace(path + ".tmp", path)
    return path


# ---- commands ----

def cmd_list(args):
    strip_conf()
    os.makedirs(STATE, exist_ok=True)
    lines = [f"stryker4s.mutate = {quote(args.files)}", f"stryker4s.test-filter = {quote([NO_TEST])}",
             'stryker4s.reporters = ["console", "json"]', "stryker4s.thresholds.break = 0"]
    rc, path, secs = stryker(args.cmd, lines, out=sys.stderr)
    if rc != 0 or not path:
        print(f"stryker: the listing run exited {rc}" + ("" if path else " and wrote no report.json"), file=sys.stderr)
        return rc or 1
    rep = normalize(load_report(path), args.prefix)
    with open(os.path.join(STATE, "list.json"), "w", encoding="utf-8") as f:
        json.dump(rep, f, separators=(",", ":"))
    rows = catalog_rows(rep, args.prefix)
    for r in rows:
        print("\t".join(r))
    print(f"stryker: listed {len(rows)} mutants in {len(rep['files'])} files in {secs} s", file=sys.stderr)
    return 0


def cmd_catalog(args):
    rep = load_report(args.report)
    if not all(file_of(str(m.get("id", ""))) for f in rep.get("files", {}).values() for m in f.get("mutants") or []):
        rep = normalize(rep, args.prefix, files=[])
    for r in catalog_rows(rep, args.prefix):
        print("\t".join(r))
    return 0


def cmd_by_file(_args):
    rows, order = [], {}
    for line in sys.stdin:
        r = line.rstrip("\n").split("\t")
        if len(r) < 2 or r[0].startswith("#"):
            continue
        order.setdefault(r[1], len(order))
        rows.append(r)
    for r in sorted(rows, key=lambda r: order[r[1]]):
        print("\t".join(r))
    return 0


def cmd_run(args):
    strip_conf()
    os.makedirs(STATE, exist_ok=True)
    key = inputs_hash()
    have = stored(key)
    todo = [i for i in args.ids if i not in have]
    files = list(dict.fromkeys(f for f in (file_of(i) for i in todo) if f))
    bad = [i for i in todo if not file_of(i)]
    if bad:
        print(f"stryker: {len(bad)} ids aren't Stryker ids from this script, so they don't run: {' '.join(bad[:5])}")
    if not files:
        print(f"stryker: all {len(args.ids)} ids have a status for these inputs, so nothing ran")
        return 0
    for f in files:
        if not os.path.isfile(f):
            print(f"stryker: {f} isn't in the copy, so its mutants don't run")
            continue
        lines = [f"stryker4s.mutate = {quote([f])}", 'stryker4s.reporters = ["console", "json"]',
                 "stryker4s.thresholds.break = 0"]
        rc, path, secs = stryker(args.cmd, lines)
        if rc != 0:
            print(f"stryker: {f}: Stryker4s exited {rc}, so nothing is recorded")
            return rc
        if not path:
            print(f"stryker: {f}: Stryker4s wrote no report.json, so nothing is recorded")
            return 1
        rep = normalize(load_report(path), args.prefix)
        save(rep, re.sub(r"[^A-Za-z0-9]+", "_", f)[-60:])
        n, by = 0, {}
        with open(os.path.join(STATE, "results.tsv"), "a", encoding="utf-8") as out:
            for rf in rep["files"].values():
                for m in rf.get("mutants") or []:
                    st = STATUS.get(str(m.get("status", "")), str(m.get("status", "")).lower() or "not-checked")
                    out.write(f"{key}\t{m['id']}\t{st}\n")
                    have[m["id"]] = st
                    by[st] = by.get(st, 0) + 1
                    n += 1
        print(f"stryker: {f}: {n} mutants in {secs} s, " + ", ".join(f"{v} {k}" for k, v in sorted(by.items())))
    miss = [i for i in args.ids if file_of(i) and i not in have]
    if miss:
        print(f"stryker: {len(miss)} ids aren't in Stryker4s's report, so they have no status: {' '.join(miss[:5])}")
    return 0


def cmd_results(_args):
    strip_conf()
    for mid, st in stored(inputs_hash()).items():
        print(f"{mid}\t{st}")
    return 0


def report_files(args):
    """The files REPORT arguments name. One holding * ? or [ is a glob, ** included."""
    out = []
    for a in args:
        for p in sorted(glob.glob(a, recursive=True)) if re.search(r"[*?[]", a) else [a]:
            if p not in out:
                out.append(p)
    return out


def load_reports(args):
    """[(path, report)] for each REPORT that loads, with a note for each that doesn't."""
    out = []
    for p in report_files(args):
        try:
            rep = load_report(p)
        except (OSError, ValueError) as e:
            print(f"stryker: skipped {p}: {e}", file=sys.stderr)
            continue
        if isinstance(rep, dict) and isinstance(rep.get("files"), dict):
            out.append((p, rep))
        else:
            print(f"stryker: skipped {p}: no files map", file=sys.stderr)
    return out


def place(m):
    loc = m.get("location") or {}
    s, e = loc.get("start") or {}, loc.get("end") or {}
    return s.get("line", 0), s.get("column", 0), e.get("line", 0), e.get("column", 0)


def order(m):
    """The counter's order: start line and column, end, mutator, replacement."""
    return place(m) + (str(m.get("mutatorName", "")), str(m.get("replacement", "")))


def by_id(reps, mid):
    """([(path, key, file, mutant)] for one mutant, note). Equal mutants in several reports are one."""
    same = {}
    for p, rep in reps:
        for key, f in rep["files"].items():
            for m in (f or {}).get("mutants") or []:
                if str(m.get("id")) == mid:
                    same.setdefault((key, order(m)), []).append((p, key, f, m))
    if len(same) > 1:
        return None, (f"{mid} names {len(same)} different mutants in {len(reps)} reports, so it isn't applied. "
                      "A stable id, file#line:column:mutator:n, names one")
    return next(iter(same.values()), []), None


def by_stable(reps, mid):
    """by_id for a StrykerJS stable id: the report file whose key ends with its path, the
    mutant at its line and column with its mutator. When several match, n counts that
    file's mutants in order(), else in the report's own order."""
    g = STABLE_JS.fullmatch(mid)
    path, line, col, mut, n = g.group(1), int(g.group(2)), int(g.group(3)), g.group(4), int(g.group(5))
    path = path.replace(os.sep, "/")
    while path.startswith("./"):
        path = path[2:]
    entries, same = [], {}
    for p, rep in reps:
        for key, f in rep["files"].items():
            k = key.replace(os.sep, "/")
            if not (k == path or k.endswith("/" + path) or path.endswith("/" + k)):
                continue
            ms = [m for m in (f or {}).get("mutants") or []
                  if place(m)[:2] == (line, col) and str(m.get("mutatorName", "")) == mut]
            if ms:
                entries.append((p, key, f, ms))
            for m in ms:
                same.setdefault((key, order(m)), []).append((p, key, f, m))
    if len(same) <= 1:
        return next(iter(same.values()), []), None
    # The file entry with the most mutants is likeliest the one the lane counted.
    entries.sort(key=lambda e: -len(e[2].get("mutants") or []))
    for label in ("line, column, end, mutator and replacement order", "own order"):
        for p, key, f, ms in entries:
            seq = list(f.get("mutants") or [])
            if label != "own order":
                seq.sort(key=order)
            if n < len(seq) and any(seq[n] is m for m in ms):
                where = label if label != "own order" else f"{p}'s own order"
                return same[(key, order(seq[n]))], (
                    f'{len(same)} mutants match {mid}. It took "{seq[n].get("replacement", "")}", '
                    f"number {n} of {key} in {where}")
    return None, f"{len(same)} mutants match {mid}, and number {n} is none of them in either order, so it isn't applied"


def cmd_apply(args):
    reps = load_reports(args.reports)
    if not reps:
        print(f"stryker: no report loads from {' '.join(args.reports)}, so {args.mutant} isn't applied", file=sys.stderr)
        return 1
    found, note = by_id(reps, args.mutant)
    if found == [] and STABLE_JS.fullmatch(args.mutant):
        found, note = by_stable(reps, args.mutant)
    if note:
        print(f"stryker: {note}", file=sys.stderr)
    if found is None:
        return 1
    if not found:
        where = reps[0][0] if len(reps) == 1 else f"{len(reps)} reports"
        print(f"stryker: no mutant {args.mutant} in {where}", file=sys.stderr)
        return 1
    try:
        with open(args.target, encoding="utf-8") as fh:
            text = fh.read()
    except OSError as e:
        print(f"stryker: can't read {args.target}: {e}", file=sys.stderr)
        return 1
    # The same mutant from several reports: the first whose source the target holds.
    for _p, key, f, m in found:
        loc = m.get("location") or {}
        want = snippet(f.get("source") or "", loc)
        if want is None or snippet(text, loc) != want or "replacement" not in m:
            continue
        lines = text.splitlines(keepends=True)
        s, e = loc["start"], loc["end"]
        a, b = s["line"] - 1, e["line"] - 1
        head = lines[a][:s["column"] - 1]
        tail = lines[b][e["column"] - 1:]
        new = lines[:a] + [head + str(m["replacement"]) + tail] + lines[b + 1:]
        with open(args.target, "w", encoding="utf-8") as fh:
            fh.write("".join(new))
        print(f"stryker: applied {args.mutant} ({m.get('mutatorName')}) at {key}:{s['line']}")
        return 0
    line = (found[0][3].get("location") or {}).get("start", {}).get("line")
    print(f"stryker: {args.target} doesn't hold {args.mutant}'s text at line {line}, so it isn't applied", file=sys.stderr)
    return 1


def cmd_junit(args):
    root = ET.Element("testsuites")
    n = 0
    for p in sorted(glob.glob(os.path.join(args.dir, "**", "*.xml"), recursive=True)):
        try:
            if os.path.getmtime(p) < args.since - 1:
                continue
            t = ET.parse(p).getroot()
        except (OSError, ET.ParseError):
            continue
        for s in ([t] if t.tag == "testsuite" else list(t.iter("testsuite"))):
            for props in s.findall("properties"):
                s.remove(props)
            root.append(s)
            n += 1
    ET.ElementTree(root).write(args.out, encoding="utf-8", xml_declaration=True)
    print(f"stryker: {n} suites into {args.out}")
    return 0 if n else 1


def main(argv):
    ap = argparse.ArgumentParser(prog="stryker.py", description=__doc__.strip().splitlines()[0])
    sub = ap.add_subparsers(dest="cmd_name", required=True)
    cmd = os.environ.get("STRYKER_CMD", 'sbt ${JAVA_HOME:+--java-home "$JAVA_HOME"} --batch stryker')
    a = sub.add_parser("list")
    a.add_argument("--cmd", default=cmd)
    a.add_argument("--prefix", default="sut/")
    a.add_argument("files", nargs="+")
    a.set_defaults(fn=cmd_list)
    b = sub.add_parser("catalog")
    b.add_argument("report")
    b.add_argument("--prefix", default="sut/")
    b.set_defaults(fn=cmd_catalog)
    c = sub.add_parser("by-file")
    c.set_defaults(fn=cmd_by_file)
    d = sub.add_parser("run")
    d.add_argument("--cmd", default=cmd)
    d.add_argument("--prefix", default="sut/")
    d.add_argument("ids", nargs="+")
    d.set_defaults(fn=cmd_run)
    e = sub.add_parser("results")
    e.set_defaults(fn=cmd_results)
    f = sub.add_parser("apply")
    f.add_argument("reports", nargs="+")
    f.add_argument("mutant")
    f.add_argument("target")
    f.set_defaults(fn=cmd_apply)
    g = sub.add_parser("junit")
    g.add_argument("dir")
    g.add_argument("out")
    g.add_argument("--since", type=float, default=0)
    g.set_defaults(fn=cmd_junit)
    args = ap.parse_args(argv[1:])
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
