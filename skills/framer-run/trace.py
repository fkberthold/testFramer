"""Build the trace table that ships with the harness, and its measures.

usage: trace.py covers DATA JSON|- ROOT
       trace.py covers-reports DIR ROOT
       trace.py tests ROOT
       trace.py junit RUNDIR ...
       trace.py kills KILLDIR MUTANTS_TSV [OUTDIR]
       trace.py kills-mutate KILLDIR MUTANTS_TSV OUTDIR
       trace.py table ROOT

covers reads a coverage.py data file recorded with test contexts
(--cov-context=test) and prints one row per test and SUT file: the lines
and branches the test runs, and the lines no other test runs. Branches
need the JSON report of the same run (coverage json), else they read -.
It reads the SQLite file with the standard library, so it needs no
coverage install.

covers-reports gives the same rows from one report per test, run alone:
DIR/<n>.id holds file::test, and DIR/<n>.json (coverage.py JSON) or
DIR/<n>.info (lcov) its coverage. A test that reaches the SUT through a
server or a subprocess needs this, since contexts see only in-process code.
Node's lcov numbers a branch by its place in each run's list, so its
branches count as slots per line, as covunion.py counts them.

tests prints each traced test as file TAB test.

junit counts runs and passes per test case over run directories of JUnit
XML, one directory per harness run. An expected failure that held (pytest's
xfail) counts as a pass, and its own column counts it.

kills reads KILLDIR/base (the harness with no mutant) and KILLDIR/<n>/,
each with an id file naming the mutant, and prints each test that failed
under a mutant after passing at base. MUTANTS_TSV gives each mutant's file.
OUTDIR gets kill-results.tsv, each test's result under each mutant
(killed, survived or not run, with why), and kills-notrun.tsv, the mutants
no test ran under. A collection error is not run, never survived.

kills-mutate gives the same output from trace.sh kills --mutate, which
runs the mutate verb once a test in place of an apply and a harness run
(testFramer-2fw.14). KILLDIR/ids.txt holds the mutants every call ran.
Call k ran them against the one test id in KILLDIR/t<k>.ids, with its
stdout in t<k>.out and its exit in t<k>.rc. KILLDIR/cut.txt names the
tests the budget cut. A mutant none of the run tests killed is not run
when tests were cut, since a cut one might have.

table joins each test's provenance block (provenance.py list) with the
measures under ROOT/.framer/logs/trace/ (covers.tsv, reruns.tsv, kills.tsv,
kills-ran.txt), the per-merge kill matrix under
ROOT/.framer/logs/mutation/inc/matrix/ (killmatrix.py) and each gate kill
check under ROOT/.framer/logs/kill/, and writes ROOT/harness/TRACE.md and
ROOT/harness/trace.tsv. Verdicts rest only on live mutants on the test's
own lines, from its per-test cover report (testFramer-own.208). A weak or
redundant verdict needs TRACE_KILL_MIN (default 20) of them run against
the test, or all when fewer. Below that it's not measured. A strict
expected failure gets its own verdict.
A test under sut/ counts when it changed since the sut-import tag.
It prints one summary line. A measure with no file reads "not measured".
"""
import collections
import glob
import json
import os
import re
import sqlite3
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "framer-gate"))
sys.path.append(HERE)  # after the standard library, which has its own trace
import provenance  # noqa: E402
import mutapply  # noqa: E402
import covunion  # noqa: E402


def rel(path, root):
    root = root.rstrip("/") + "/"
    return path[len(root):] if path.startswith(root) else path


def norm_path(p, root):
    """A report path from the repo root. A relative one is tried as given, then under sut/."""
    if os.path.isabs(p):
        return rel(p, root)
    return p if os.path.exists(os.path.join(root, p)) else "sut/" + p


def sut_file(path):
    # A .framer path is a copy covnorm.py couldn't map to sut/, never SUT
    # source. auto-scala-1's TRACE keyed 91 modules to the mutation copy
    # (testFramer-own.228).
    return (not path.startswith("/") and not path.startswith("harness/") and not path.startswith(".framer/")
            and not provenance.TEST_FILE.search(path))


def node(ctx):
    """A pytest context, test file::name[param]|phase, as file::name."""
    ctx = ctx.split("|")[0]
    return re.sub(r"\[.*\]$", "", ctx)


HEADER = "test\tfile\tlines\tbranches\tonly\tonly_branches\tnote"


def numbits(blob):
    return {i * 8 + b for i, byte in enumerate(blob) for b in range(8) if byte & (1 << b)}


def cmd_covers(data, report, root):
    c = sqlite3.connect(f"file:{data}?mode=ro", uri=True)
    files = {i: norm_path(p, root) for i, p in c.execute("select id, path from file")}
    ctxs = {i: node(x) for i, x in c.execute("select id, context from context") if x}
    branch = collections.defaultdict(set)
    if report != "-":
        with open(report, encoding="utf-8") as f:
            for p, v in json.load(f).get("files", {}).items():
                p = norm_path(p, root)
                for a in v.get("executed_branches", []) + v.get("missing_branches", []):
                    branch[p].add(tuple(a))
    lines = collections.defaultdict(set)   # (test, file) -> lines
    arcs = collections.defaultdict(set)
    for fid, cid, a, b in c.execute("select file_id, context_id, fromno, tono from arc"):
        if cid not in ctxs or not sut_file(files[fid]):
            continue
        k = (ctxs[cid], files[fid])
        lines[k].update(x for x in (a, b) if x > 0)
        arcs[k].add((a, b))
    try:
        for fid, cid, bits in c.execute("select file_id, context_id, numbits from line_bits"):
            if cid in ctxs and sut_file(files[fid]):
                lines[(ctxs[cid], files[fid])].update(numbits(bits))
    except sqlite3.OperationalError:
        pass
    by_line, by_arc = collections.Counter(), collections.Counter()
    for (t, f), ls in lines.items():
        by_line.update((f, l) for l in ls)
        by_arc.update((f, a) for a in arcs[(t, f)] & branch[f])
    print(HEADER)
    for (t, f) in sorted(lines):
        ls = lines[(t, f)]
        bs = arcs[(t, f)] & branch[f]
        br = str(len(bs)) if report != "-" else "-"
        only = sum(1 for l in ls if by_line[(f, l)] == 1)
        only_br = sum(1 for a in bs if by_arc[(f, a)] == 1) if report != "-" else "-"
        print(f"{t}\t{f}\t{len(ls)}\t{br}\t{only}\t{only_br}\t")
    return 0


def outcome(tc):
    """pass, xfail (an expected failure that held), skip or fail."""
    for ch in tc:
        if ch.tag in ("failure", "error"):
            return "fail"
        if ch.tag == "skipped":
            return "xfail" if "xfail" in (ch.get("type", "") + ch.get("message", "")[:5]).lower() else "skip"
    return "pass"


def cases(rundir):
    """(classname, name, passed) for each test case in a run's JUnit files."""
    for x in sorted(glob.glob(os.path.join(rundir, "*.xml"))):
        try:
            tree = ET.parse(x)
        except ET.ParseError:
            continue
        for tc in tree.iter("testcase"):
            yield tc.get("classname", ""), tc.get("name", ""), outcome(tc)


def cmd_junit(dirs):
    runs, passed, xfail, order = collections.Counter(), collections.Counter(), collections.Counter(), []
    for d in dirs:
        for cl, name, oc in cases(d):
            k = (cl, name)
            if k not in runs:
                order.append(k)
            runs[k] += 1
            passed[k] += oc in ("pass", "xfail")
            xfail[k] += oc == "xfail"
    print("classname\tname\truns\tpassed\txfail")
    for k in order:
        print(f"{k[0]}\t{k[1]}\t{runs[k]}\t{passed[k]}\t{xfail[k]}")
    return 0


def read_tsv(path, skip_header=True):
    try:
        with open(path, encoding="utf-8") as f:
            rows = [l.rstrip("\n").split("\t") for l in f if l.strip() and not l.startswith("#")]
    except OSError:
        return None
    return rows[1:] if skip_header and rows else rows


def mutant_files(path):
    return {r[0]: r[1] for r in (read_tsv(path, False) or []) if len(r) > 1}


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


class Misplaced:
    """Whether an old kill run's saved mutant.src went into the wrong function.

    Runs before testFramer-own.209 used mutmut 3.8.1's apply, which takes
    the first method with the mutant's name in any class. Only a name that
    apply would find in another function first needs the check, so the
    rest cost one parse per file.
    """

    def __init__(self, root):
        self.root, self.src = root, {}

    def __call__(self, f, mid, saved):
        p = mutapply.parse_id(mid)
        if not self.root or not p or not f.endswith(".py") or not os.path.isfile(saved):
            return ""
        if f not in self.src:
            text = read_text(os.path.join(self.root, f))
            try:
                self.src[f] = (text + "\n", mutapply.ast.parse(text)) if text else None
            except SyntaxError:
                self.src[f] = None
        if self.src[f] is None:
            return ""
        text, tree = self.src[f]
        cls, name, _ = p
        if mutapply.first_named(tree, name) is mutapply.find(tree, cls, name):
            return ""
        with open(saved, encoding="utf-8", errors="replace") as fh:
            rc, why = mutapply.check(text, fh.read(), mid)
        return why if rc == 1 else ""


def kill_runs(kdir, files, misplaced=None):
    """Each mutant run under KDIR, as (mutant, file, classname, name, result, reason) rows.

    A row per test that passed at base: killed, survived, or not run. A run
    the apply step marked (KDIR/<n>/notrun), one with no JUnit, and a test
    missing from the run's JUnit, as a collection error leaves it, are not
    run, never survived (testFramer-own.209).
    """
    base = [(cl, n) for cl, n, oc in cases(os.path.join(kdir, "base")) if oc == "pass"]
    out = []
    for d in sorted(glob.glob(os.path.join(kdir, "*", "id")), key=lambda p: int(re.sub(r"\D", "", p.split("/")[-2]) or 0)):
        run = os.path.dirname(d)
        mid = read_text(d)
        f = files.get(mid, "")
        why = read_text(os.path.join(run, "notrun"))
        if not why and misplaced:
            why = misplaced(f, mid, os.path.join(run, "mutant.src"))
        got = {} if why else {(cl, n): oc for cl, n, oc in cases(run)}
        if not why and not got:
            why = "the run wrote no JUnit"
        coll = ""
        if not why and any(cl == "" and oc == "fail" and (cl, n) not in base for (cl, n), oc in got.items()):
            coll = "collection error: " + (log_reason(run + ".log") or "see the run's log")
        for cl, n in base:
            oc = got.get((cl, n))
            if oc is None:
                out.append([mid, f, cl, n, "not run", why or coll or "no result for the test"])
            else:
                out.append([mid, f, cl, n, "killed" if oc == "fail" else "survived", ""])
    return out


# mutate's words (VERBS.md) for a test that failed under the mutant, and
# for one that ran and passed or never reached it. Any other word is a run
# that tested nothing, such as compile-error, so not run.
DEAD = ("killed", "timeout", "segfault")
LIVE = ("survived", "no-tests")


def test_key(tid):
    """A file::name test id as JUnit's (classname, name), as run-layer's JUnit names it.

    The classname is the file's path dotted, without its extension, and any
    class part of the name after it. junit_key_matches and the kill check's
    new-test match both read it.
    """
    f, _, rest = tid.partition("::")
    parts = rest.split("::")
    cl = os.path.splitext(f)[0].replace("/", ".")
    return ".".join([cl] + parts[:-1]), parts[-1]


def call_why(rc, out, log):
    """Why a mutate call with exit RC tested nothing, from its stdout lines."""
    nm = next((l for l in out if l.startswith("not measured:")), "")
    if rc == "2":
        return nm or "mutate exited 2"
    if rc == "3":
        why = next((l for l in out[1:] if l.strip()), "")
        return "the baseline failed" + (f": {why[:160]}" if why else "")
    if rc in ("124", "137"):
        return "mutate ran past its time"
    return f"mutate exited {rc or 'with no code'}, see {log}"


def mutate_runs(kdir, files):
    """Each mutate call under KDIR as kill_runs' rows, and the mutants the budget left unmeasured."""
    ids = [l.strip() for l in read_text(os.path.join(kdir, "ids.txt")).splitlines() if l.strip()]
    cut = [l for l in read_text(os.path.join(kdir, "cut.txt")).splitlines() if l.strip()]
    out = []
    calls = glob.glob(os.path.join(kdir, "t*.ids"))
    for p in sorted(calls, key=lambda x: int(re.sub(r"\D", "", os.path.basename(x)) or 0)):
        stem = p[:-len(".ids")]
        cl, n = test_key(read_text(p))
        rc = read_text(stem + ".rc")
        lines = read_text(stem + ".out").splitlines()
        got = {}
        for l in lines:
            parts = l.split("\t")
            if len(parts) == 2:
                got[parts[0]] = parts[1].strip()
        why = "" if rc == "0" else call_why(rc, lines, stem + ".log")
        for mid in ids:
            st = got.get(mid)
            if why:
                r, w = "not run", why
            elif st in DEAD:
                r, w = "killed", ""
            elif st in LIVE:
                r, w = "survived", ""
            elif st is None:
                r, w = "not run", "mutate printed no status for it"
            else:
                r, w = "not run", f"mutate read it {st}"
            out.append([mid, files.get(mid, ""), cl, n, r, w])
    short = {}
    if cut:
        dead = {r[0] for r in out if r[4] == "killed"}
        for mid in ids:
            if mid not in dead:
                short[mid] = f"the budget cut {len(cut)} of its {len(cut) + len(calls)} tests, and none that ran killed it"
    return out, short


def cmd_kills(kdir, mtsv, outdir=None, mutate=False):
    files = mutant_files(mtsv)
    runs, short = mutate_runs(kdir, files) if mutate else (kill_runs(kdir, files), {})
    print("mutant\tfile\tclassname\tname")
    for r in runs:
        if r[4] == "killed":
            print("\t".join(r[:4]))
    if outdir:
        os.makedirs(outdir, exist_ok=True)
        with open(os.path.join(outdir, "kill-results.tsv"), "w", encoding="utf-8") as f:
            f.write("mutant\tfile\tclassname\tname\tresult\treason\n")
            for r in runs:
                f.write("\t".join(x.replace("\t", " ") for x in r) + "\n")
        notrun = collections.OrderedDict()
        ran = set()
        for r in runs:
            if r[4] == "not run":
                notrun.setdefault(r[0], r[5])
            else:
                ran.add(r[0])
        for m, why in short.items():
            if m in ran:
                ran.discard(m)
                notrun[m] = why
        with open(os.path.join(outdir, "kills-notrun.tsv"), "w", encoding="utf-8") as f:
            for m, why in notrun.items():
                if m not in ran:
                    f.write(f"{m}\t{why}\n")
    return 0


# ---- the table ----


# A JS test named in a template literal, as `for ${n} strings`, runs under
# its filled-in name, as `for 3 strings`. Each ${...} in the name read from
# the source matches any text. In smoke run cc-smoke-4, 3 of 32 merged tests
# were named that way, never matched their JUnit cases, and the mutation
# preflight failed on them (trace.py and mutprep.py keep the same rule).
TEMPLATE = re.compile(r"\$\{[^}]*\}")


def same_name(junit_name, source_name):
    """A JUnit case's name is the test's, less a [param] suffix, or fills its ${...}."""
    plain = re.sub(r"\[.*\]$", "", junit_name)
    if "${" not in source_name:
        return plain == source_name
    rx = ".+?".join(re.escape(p) for p in TEMPLATE.split(source_name))
    return any(re.fullmatch(rx, n, re.S) for n in (junit_name, plain))

def junit_key_matches(cl, name, path, test):
    """A JUnit case belongs to the provenance row for path and test."""
    func = test.split("::")[-1]
    if not same_name(name, func):
        return False
    stem = os.path.splitext(os.path.basename(path))[0]
    want = stem + ("." + test.split("::")[0] if "::" in test else "")
    return cl == want or cl.endswith("." + want)


def match_rows(rows, prov):
    """Map each (classname, name) row to a provenance index, by module, then by unique name."""
    out = collections.defaultdict(list)
    for r in rows:
        cl, name = r[0], r[1]
        hit = [i for i, p in enumerate(prov) if junit_key_matches(cl, name, p["file"], p["test"])]
        if not hit:
            # By name alone when exactly one test has it, filled in or not.
            hit = [i for i, p in enumerate(prov) if same_name(name, p["test"].split("::")[-1])]
            if len(hit) != 1:
                hit = []
        if hit:
            out[hit[0]].append(r)
    return out


def stakes(fdir):
    try:
        with open(os.path.join(fdir, "stakes.md"), encoding="utf-8") as f:
            return [l.strip() for l in f if l.strip() and not l.lstrip().startswith("#")]
    except OSError:
        return []


def cell(s):
    return (s or "none").replace("|", "/")


def traced(root):
    """Each harness test in the tree, with its provenance fields."""
    prov = []
    files = provenance.git(root, "ls-files", "--", "harness").stdout.split()
    # A harness test can live at the SUT's test path. The SUT's own tests
    # came with it at the sut-import tag, so only files changed since count.
    files += provenance.git(root, "diff", "--name-only", "--diff-filter=AMR", "sut-import", "--", "sut").stdout.split()
    for path in sorted(set(files)):
        if not provenance.TEST_FILE.search(path) or provenance.lang(path) is None:
            continue
        try:
            with open(os.path.join(root, path), encoding="utf-8") as f:
                src = f.read()
        except OSError:
            continue
        for t in provenance.tests_in(path, src) or []:
            prov.append({"file": path, "test": t["test"], "f": t["fields"], "asserts": t["asserts"],
                         "pins": bool(t.get("pins"))})
    return prov


def cmd_tests(root):
    for p in traced(root.rstrip("/")):
        print(f"{p['file']}\t{p['test']}")
    return 0


def report_hits(path, root):
    """{file: (lines, branches)} a test ran, from its coverage.py JSON or lcov report."""
    out = {}
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if text.lstrip().startswith("{"):
        for p, v in json.loads(text).get("files", {}).items():
            p = norm_path(p, root)
            out[p] = (set(v.get("executed_lines", [])), {tuple(a) for a in v.get("executed_branches", [])})
        return out
    cur = None
    for line in text.split("\n"):
        if line.startswith("SF:"):
            p = line[3:].strip()
            cur = norm_path(p, root)
            out[cur] = (set(), set())
        elif cur and line.startswith("DA:"):
            n, hits = line[3:].split(",")[:2]
            if int(hits or 0) > 0:
                out[cur][0].add(int(n))
        elif cur and line.startswith("BRDA:"):
            d = line[5:].split(",")
            if len(d) >= 4 and d[3] not in ("-", "") and int(d[3]) > 0:
                out[cur][1].add(tuple(d[:3]))
    return out


def node_branches(reps, root):
    """{test: {file: branches}} for node's lcov reports, or {} when the lcov
    reports give branches ids of their own (testFramer-6w8.31).

    Node numbers each lcov branch by its place in that run's list of V8
    ranges, so one branch gets a new id in each test's report. Keyed on
    those ids, a branch two tests took read as only here in each. So a
    branch is a slot on its line, one set for every test, as covunion.py
    counts gain's. A test takes slots from 0 up, as many as covunion.took
    gives it. A slot is only here when no other test took that many on
    the line. coverage.py JSON reports keep their arcs."""
    texts = {}
    for t, rep in reps.items():
        with open(rep, encoding="utf-8") as f:
            text = f.read()
        if not text.lstrip().startswith("{"):
            texts[t] = text
    if {covunion.branch_ids(x) for x in texts.values()} - {None} != {"v8"}:
        return {}
    recs = {t: covunion.lcov_lines(x, lambda p: norm_path(p, root)) for t, x in texts.items()}
    slots = covunion.v8_slots(recs.values())
    return {t: {p: {(n, j) for n, total in (slots.get(p) or {}).items() for j in range(covunion.took(r, n, total))}
                for p, r in rec.items()} for t, rec in recs.items()}


def log_reason(path):
    """The first error line a per-test run logged, such as pytest's `E   KeyError: ...`."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return ""
    for pat in (r"^E\s+(\S.*)$", r"^(\w*(?:Error|Exception)\b.*)$", r"^(ERROR\b.*)$"):
        m = re.search(pat, text, re.M)
        if m:
            return m.group(1).strip()[:160]
    return ""


def junit_trouble(path):
    """Why a per-test run's JUnit says its test didn't pass, or "" when it passed or there's no file."""
    if not os.path.isfile(path):
        return ""
    try:
        cs = list(ET.parse(path).iter("testcase"))
    except ET.ParseError:
        return ""
    if not cs:
        return "no test case ran"
    for tc in cs:
        for ch in tc:
            if ch.tag in ("failure", "error"):
                return (ch.get("message") or ch.tag).split("\n")[0][:160]
    return ""


def cmd_covers_reports(cdir, root):
    """One row per test and SUT file. A test whose run recorded nothing real is one error row.

    A run with no report, no SUT line, or a JUnit case that failed or never
    ran is an error, never a zero. A collection error still records the
    SUT's import-time lines, so those lines don't count (testFramer-own.172).
    Error rows' lines stay out of every other test's only-here counts.
    """
    hits, errors, reps = {}, {}, {}
    for idf in sorted(glob.glob(os.path.join(cdir, "*.id"))):
        stem = idf[:-3]
        with open(idf, encoding="utf-8") as f:
            t = f.read().strip()
        log = rel(stem + ".log", root)
        why = log_reason(stem + ".log")
        tail = (f": {why}" if why else "") + (f", see {log}" if os.path.isfile(stem + ".log") else "")
        rep = next((stem + e for e in (".json", ".info") if os.path.isfile(stem + e)), None)
        if rep is None:
            errors[t] = "error: no coverage report" + tail
            continue
        try:
            h = {p: v for p, v in report_hits(rep, root).items() if sut_file(p) and v[0]}
        except (OSError, ValueError) as e:
            errors[t] = f"error: unreadable report {rel(rep, root)} ({e})" + tail
            continue
        bad = junit_trouble(stem + ".xml")
        if bad:
            errors[t] = f"error: the test didn't pass under the cover run ({bad})" + tail
        elif not h:
            errors[t] = "error: empty footprint, no SUT line recorded" + tail
        else:
            hits[t], reps[t] = h, rep
    # Node's lcov branches count as slots per line, one set for every test (testFramer-6w8.31).
    for t, br in node_branches(reps, root).items():
        hits[t] = {p: (ls, br.get(p, set())) for p, (ls, _) in hits[t].items()}
    by_line = collections.Counter((p, l) for h in hits.values() for p, (ls, _) in h.items() for l in ls)
    by_arc = collections.Counter((p, a) for h in hits.values() for p, (_, bs) in h.items() for a in bs)
    print(HEADER)
    for t in sorted(set(hits) | set(errors)):
        if t in errors:
            print(f"{t}\t\t0\t0\t0\t0\t{errors[t]}")
            continue
        for p in sorted(hits[t]):
            ls, bs = hits[t][p]
            only = sum(1 for l in ls if by_line[(p, l)] == 1)
            only_br = sum(1 for a in bs if by_arc[(p, a)] == 1)
            print(f"{t}\t{p}\t{len(ls)}\t{len(bs)}\t{only}\t{only_br}\t")
    return 0


# A weak or redundant verdict needs this many mutants run against the test,
# or every mutant on its lines when fewer. Run 10's TRACE called the only
# killer of the time-offset boundary mutant redundant on a sample of 7
# (testFramer-own.195). Below the floor a unique kill still makes a keep.
KILL_MIN_DEFAULT = 20


def kill_min():
    try:
        return max(1, int(os.environ.get("TRACE_KILL_MIN", KILL_MIN_DEFAULT)))
    except ValueError:
        return KILL_MIN_DEFAULT


KILL_FLOOR_DEFAULT = 5


def kill_floor():
    """The fewest live mutants on a test's lines that can judge it weak or
    redundant, at most TRACE_KILL_MIN (testFramer-0bd). The 2026-12-07
    replay called a test weak on 1 live mutant, the only one of 73 in
    readable_to_bytes the before run didn't kill, and likely equivalent."""
    try:
        n = max(1, int(os.environ.get("TRACE_KILL_FLOOR", KILL_FLOOR_DEFAULT)))
    except ValueError:
        n = KILL_FLOOR_DEFAULT
    return min(n, kill_min())


def cover_lines(root, patterns):
    """{test id: {file: lines}} from the per-test cover reports PATTERNS match under ROOT, a later report winning."""
    out = {}
    ids = [p for pat in patterns for p in glob.glob(os.path.join(root, pat))]
    for idf in sorted(ids, key=os.path.getmtime):
        stem = idf[:-3]
        rep = next((stem + e for e in (".json", ".info") if os.path.isfile(stem + e)), None)
        if rep is None:
            continue
        try:
            hits = report_hits(rep, root)
        except (OSError, ValueError):
            continue
        out[read_text(idf)] = {p: v[0] for p, v in hits.items() if sut_file(p) and v[0]}
    return out


COVER_REPORTS = (".framer/logs/mutation/inc/covers/*/covers/*.id", ".framer/logs/trace/covers/*.id")


class Reach:
    """Whether a mutant sits on lines a test runs (testFramer-own.208).

    A test runs a mutant's line when it runs the statement holding it. A
    mutant in a def line, as in a default argument, counts only when the
    test runs the function's body. Every test runs def lines at import, so
    run 11 sampled readable_bytes on check_update's default, a function it
    never calls. A function or class the module calls at import, as in a
    default argument or a module-level call, runs for every test, so its
    mutants are no test's own. Run 11 built Timing(0) as a default, so each
    test ran Timing.__init__. A file Python can't parse goes by the
    mutant's line alone.
    """

    def __init__(self, root):
        self.root, self.cache = root, {}

    def stmts(self, f):
        """({line: innermost statement}, {line: function called at import}) for a Python file, else None."""
        if f not in self.cache:
            out = None
            if f.endswith(".py"):
                try:
                    tree = mutapply.ast.parse(read_text(os.path.join(self.root, f)))
                except (SyntaxError, ValueError):
                    tree = None
                if tree is not None:
                    out = (self.starts(tree), self.at_import(tree))
            self.cache[f] = out
        return self.cache[f]

    @staticmethod
    def starts(tree):
        ast = mutapply.ast
        spans = sorted(((n.end_lineno - n.lineno, n) for n in ast.walk(tree) if isinstance(n, ast.stmt)),
                       key=lambda x: -x[0])
        start = {}
        for _, n in spans:
            for ln in range(n.lineno, n.end_lineno + 1):
                start[ln] = n
        return start

    @staticmethod
    def at_import(tree):
        """{line: function} for the lines of top-level functions and methods the module calls by name at import."""
        ast = mutapply.ast
        fdef = (ast.FunctionDef, ast.AsyncFunctionDef)
        calls = set()

        def walk(node):
            # A function's body runs only when called. Its defaults and decorators run at import.
            if isinstance(node, fdef):
                for x in node.decorator_list + node.args.defaults + [d for d in node.args.kw_defaults if d]:
                    walk(x)
                return
            if isinstance(node, ast.Lambda):
                return
            if isinstance(node, ast.Call) and isinstance(node.func, ast.Name):
                calls.add(node.func.id)
            for c in ast.iter_child_nodes(node):
                walk(c)

        walk(tree)
        hot = {}
        for n in tree.body:
            if isinstance(n, fdef) and n.name in calls:
                hot.update((ln, n) for ln in range(n.lineno, n.end_lineno + 1))
            elif isinstance(n, ast.ClassDef) and n.name in calls:
                for m in n.body:
                    if isinstance(m, fdef) and m.name in ("__new__", "__init__", "__post_init__"):
                        hot.update((ln, m) for ln in range(m.lineno, m.end_lineno + 1))
        return hot

    def on(self, f, line, lines):
        cov = lines.get(f)
        if not cov:
            return False
        info = self.stmts(f)
        if info and line in info[1]:
            return False
        n = info[0].get(line) if info else None
        if n is None:
            return line in cov
        ast = mutapply.ast
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)):
            body = [s for s in n.body if not (isinstance(s, ast.Expr) and isinstance(s.value, ast.Constant)
                                              and isinstance(s.value.value, str))] or n.body
            return any(s.lineno in cov for s in body)
        return n.lineno in cov


def redundancy(prov, measured):
    """Each test's unique kills, verdict and flag, judged on the live mutants on its own lines.

    The run 9 kill matrix defined the verdicts (testFramer-own.174). weak:
    no kill. keep: a unique kill, or a unique line or branch. redundant:
    neither, so every mutant it kills also dies to another test. A keep
    whose kills are all a subset of one other test's, with no unique kill,
    is flagged "mutants can't distinguish": the two run different code, but
    no mutant tells them apart. Run 9's vCard pair did that.

    Only live mutants on the test's own lines judge it (testFramer-own.208):
    p["live_killed"] and p["live_sample"], out of p["cands"]. A mutant
    killed before the harness, or in code the test never runs, says
    nothing about it. Run 11 called readable_bytes weak on 38 such mutants.
    A unique kill is one no other test killed in any run. A weak or
    redundant verdict needs TRACE_KILL_MIN of them run, or all when fewer.
    A strict expected failure records a bug, so kills don't judge it, and
    it gets its verdict even with no mutation data. Without kills, with no line footprint, or with a coverage error and no
    unique kill, the verdict is not measured. Sets p["uniq"], p["verdict"]
    and p["flag"] and returns the Redundancy table's rows and the counts.
    """
    by_mut = collections.Counter(m for p in prov for m in p["killed"])
    rows, counts = [], collections.Counter()
    floor = kill_min()
    for p in prov:
        ks = set(p["live_killed"])
        uniq = sum(1 for m in ks if by_mut[m] == 1)
        p["uniq"], p["flag"], p["short"] = ("" if not measured else str(uniq)), "", ""
        cov_ok = p["only"] is not None
        extra = (p["only"] or 0) + (p["only_br"] or 0)
        n_run, cands = len(p["live_sample"]), p["cands"]
        need = min(floor, cands)
        # A strict xfail records a bug whatever the kills say, so it comes
        # first. Run demo-qs-1 had no mutants and lost all 5 (testFramer-own.246).
        if p["xfail"]:
            v = "expected failure"
            p["short"] = "expected failure, it records a bug, so kills don't judge it"
        elif not measured and not p.get("blind"):
            v = "not measured"
        elif uniq:
            v = "keep"
        elif p.get("blind"):
            # The mutation tool can't run its layer, so its kills are only
            # what kill checks found (testFramer-own.227).
            v = "not measured"
            counts["blind"] += 1
            p["short"] = f"not measured, the mutation tool can't run its layer ({p['blind']})"
        elif p["lines"] is None and not (cov_ok and extra and ks):
            v = "not measured"
            p["short"] = "not measured, no per-test line footprint to place mutants on"
        elif not cands and not (cov_ok and extra and ks):
            v = "not measured"
            p["short"] = "not measured, no live mutant on its lines"
        elif cands < kill_floor() and not (cov_ok and extra and ks):
            v = "not measured"
            p["short"] = (f"not measured, only {cands} live mutant{'' if cands == 1 else 's'} on its lines, "
                          f"under the {kill_floor()} a verdict needs")
        elif n_run < need and not (cov_ok and extra and ks):
            v = "not measured"
            p["short"] = f"not measured, {n_run} of the {need} live mutants on its lines a verdict needs ran against it"
        elif not ks:
            v = "weak"
            p["short"] = f"weak, none of {n_run} live mutant{'' if n_run == 1 else 's'} on its lines killed"
        elif not cov_ok:
            v = "not measured"
        elif extra:
            v = "keep"
            over = [q for q in prov if q is not p and ks <= set(q["killed"])]
            if over:
                q = min(over, key=lambda q: (len(q["killed"]), q["name"]))
                p["flag"], p["flag_of"] = f"mutants can't distinguish it from {q['name']}", q["name"]
        else:
            v = "redundant"
            # Two tests that kill the same mutants and run nothing new are
            # each redundant, yet dropping both loses their kills. Run 9's
            # w3css pair did that.
            twin = [q for q in prov if q is not p and set(q["live_killed"]) == ks
                    and q["only"] == 0 and not q["only_br"]]
            if twin:
                q = min(twin, key=lambda q: q["name"])
                p["flag"], p["flag_of"] = f"same kills as {q['name']}, drop one of the two, not both", q["name"]
        p["verdict"] = v
        counts[v] += 1
        counts["flagged"] += bool(p["flag"]) and v == "keep"
        if p["cov_error"]:
            lb = "error"
        elif not cov_ok:
            lb = "not measured"
        else:
            lb = f"{p['only']}, {p['only_br']}"
        if p["short"]:
            vt = p["short"]
        elif not p["flag"]:
            vt = v
        elif v == "redundant":
            vt = f"{v}, same kills as `{p['flag_of']}`, drop one of the two, not both"
        else:
            vt = f"{v}, mutants can't distinguish it from `{p['flag_of']}`"
        rows.append(f"| `{p['name']}` | {len(ks) if measured else 'not measured'} | "
                    f"{p['uniq'] or 'not measured'} | {lb} | {vt} |")
    return rows, counts


def red_summary(c, n):
    if not n:
        return "No harness tests."
    s = (f"{c['redundant']} of {n} tests are redundant, with no unique kill and no unique line or branch. "
         f"{c['weak']} are weak, with no kill. Each is judged only on the live mutants on its own lines.")
    if c["flagged"]:
        s += f" {c['flagged']} share every kill with one other test that runs different code, so mutants can't distinguish them."
    if c["expected failure"]:
        s += f" {c['expected failure']} are expected failures that record a bug, so kills don't judge them."
    if c["not measured"]:
        s += (f" {c['not measured']} have no verdict, since fewer than {kill_min()} live mutants on their lines "
              "ran against them, or a measure is missing.")
    if c["blind"]:
        s += (f" {c['blind']} of those ran in no mutation run, since the mutation tool can't run "
              f"{'its' if c['blind'] == 1 else 'their'} layer.")
    return s


def cmd_table(root):
    root = root.rstrip("/")
    fdir, L = os.path.join(root, ".framer"), os.path.join(root, ".framer", "logs", "trace")
    prov = traced(root)
    # The kind the evidence supports, and where the expected value comes
    # from, beside the Kind line the worker wrote (testFramer-1mq.14).
    answers = provenance.picks(fdir)
    for p in prov:
        p["kind"], p["from"] = provenance.kind_from(p["f"], p.get("pins"), answers)

    covers = read_tsv(os.path.join(L, "covers.tsv"))
    cov_by = collections.defaultdict(list)
    for r in covers or []:
        f, _, t = r[0].partition("::")
        # pytest names a context from its rootdir, which may be the layer's directory.
        for i, p in enumerate(prov):
            if (p["file"] == f or p["file"].endswith("/" + f)) and p["test"] == t:
                cov_by[i].append(r)
    reruns = read_tsv(os.path.join(L, "reruns.tsv"))
    rerun_by = match_rows(reruns or [], prov)
    kills = read_tsv(os.path.join(L, "kills.tsv"))
    ran = read_tsv(os.path.join(L, "kills-ran.txt"), False)
    by_node = {f"{p['file']}::{p['test']}": i for i, p in enumerate(prov)}
    # Each test's result under each mutant run against it, killed winning
    # over survived. Sources: the per-merge kill matrix (killmatrix.py,
    # testFramer-own.195), wrap's and each merge's trace.sh kills, and each
    # gate kill check under logs/kill/<bead> (testFramer-own.208). A run's
    # kill-results.tsv, else its kills/ JUnit, gives survivals too. An older
    # trace with only kills.tsv and kills-ran.txt counts every test as run.
    res = collections.defaultdict(dict)

    def put(i, m, r):
        if r == "killed" or m not in res[i]:
            res[i][m] = r

    X = os.path.join(fdir, "logs", "mutation", "inc", "matrix")
    matrix = [r for r in read_tsv(os.path.join(X, "matrix.tsv")) or [] if len(r) >= 5 and r[4] in ("killed", "survived")]
    loose = []
    for r in matrix:
        i = by_node.get(r[6]) if len(r) > 6 else None
        if i is None:
            loose.append(r)
        else:
            put(i, r[0], r[4])
    for i, rs in match_rows([[r[2], r[3], r[0], r[1], r[4]] for r in loose], prov).items():
        for x in rs:
            put(i, x[2], x[4])
    files = mutant_files(os.path.join(fdir, "gain", "mutants-before.tsv"))
    files.update(mutant_files(os.path.join(fdir, "gain", "mutants-harness.tsv")))
    misplaced = Misplaced(root)
    dirs = [L, os.path.join(fdir, "logs", "mutation", "inc", "kills")]
    dirs += sorted(d for d in glob.glob(os.path.join(fdir, "logs", "kill", "*")) if os.path.isdir(d))
    found = matrix or kills is not None
    loose_kills = []
    for d in dirs:
        rows_ = read_tsv(os.path.join(d, "kill-results.tsv"))
        if rows_ is None and os.path.isdir(os.path.join(d, "kills", "base")):
            rows_ = kill_runs(os.path.join(d, "kills"), files, misplaced)
        dk = (kills or []) if d == L else read_tsv(os.path.join(d, "kills.tsv")) or []
        found = found or rows_ is not None or bool(dk)
        if rows_:
            for i, rs in match_rows([[r[2], r[3], r[0], r[1], r[4]] for r in rows_ if len(r) > 4 and r[4] != "not run"],
                                    prov).items():
                for x in rs:
                    put(i, x[2], x[4])
        got = match_rows([[r[2], r[3], r[0], r[1]] for r in dk], prov)
        for i, rs in got.items():
            for x in rs:
                put(i, x[2], "killed")
        matched = {(x[2], x[0], x[1]) for rs in got.values() for x in rs}
        loose_kills += [r for r in dk if (r[0], r[2], r[3]) not in matched]
        dran = ran if d == L else read_tsv(os.path.join(d, "kills-ran.txt"), False)
        if rows_ is None and dran:
            for i in range(len(prov)):
                for r in dran:
                    put(i, r[0], "survived")
    measured = bool(found)
    ran_ids = [r[0] for r in ran or []]
    if matrix:
        seen = set(ran_ids)
        ran_ids += [m for m in dict.fromkeys(r[0] for r in matrix) if m not in seen]
        ran = [[m] for m in ran_ids]
    nran = len(ran) if ran is not None else (0 if measured else None)
    if ran is None and measured:
        ran = []

    # Live mutants on each test's own lines (testFramer-own.208). A mutant
    # killed before the harness is dead.
    where, dead = {}, set()
    for t in ("mutants-harness.tsv", "mutants-before.tsv"):
        for r in read_tsv(os.path.join(fdir, "gain", t), False) or []:
            if len(r) > 3 and r[2].isdigit():
                where[r[0]] = (r[1], int(r[2]))
                if r[3] in ("killed", "timeout", "killed-before") and t == "mutants-before.tsv" or r[3] == "killed-before":
                    dead.add(r[0])
    for r in read_tsv(os.path.join(fdir, "logs", "mutation", "catalog.tsv"), False) or []:
        if len(r) > 2 and r[2].isdigit():
            where.setdefault(r[0], (r[1], int(r[2])))
    lines_by = cover_lines(root, COVER_REPORTS)
    reach = Reach(root)
    live = [m for m in where if m not in dead]
    for i, p in enumerate(prov):
        node = f"{p['file']}::{p['test']}"
        lines = lines_by.get(node)
        if lines is None:
            lines = next((v for k, v in lines_by.items() if k.partition("::")[2] == p["test"]
                          and (node.endswith("/" + k) or k.endswith("/" + node.partition("::")[0] + "::" + p["test"]))), None)
        p["lines"] = lines
        on = {m for m in live if lines and reach.on(where[m][0], where[m][1], lines)}
        p["cands"] = len(on)
        p["results"] = res.get(i, {})
        p["live_sample"] = sorted(m for m in p["results"] if m in on)
        p["live_killed"] = sorted(m for m in p["live_sample"] if p["results"][m] == "killed")
    sampled = collections.Counter(mutant_files(os.path.join(fdir, "gain", "mutants-before.tsv")).values())
    ran_files = collections.Counter()
    if ran is not None:
        mf = mutant_files(os.path.join(fdir, "gain", "mutants-before.tsv"))
        mf.update(mutant_files(os.path.join(fdir, "gain", "mutants-harness.tsv")))
        ran_files.update(mf.get(r[0], "") for r in ran)

    rows, tsv, xf_all = [], [], {}
    for i, p in enumerate(prov):
        f = p["f"]
        err = next((r[6] for r in cov_by.get(i, []) if len(r) > 6 and r[6].startswith("error")), "")
        p["cov_error"] = err
        p["only"] = p["only_br"] = None
        if covers is None or i not in cov_by:
            cv, cvt = "not measured", ["", "", ""]
        elif err:
            # An empty footprint is an error, never a zero (testFramer-own.172).
            cv, cvt = cell(err), ["error", "error", "error"]
        else:
            ls = sum(int(r[2]) for r in cov_by[i])
            br = "-" if any(r[3] == "-" for r in cov_by[i]) else str(sum(int(r[3]) for r in cov_by[i]))
            on = sum(int(r[4]) for r in cov_by[i])
            cv = f"{ls} lines, {br} branches, {on} only here" if br != "-" else f"{ls} lines, {on} only here"
            cvt = [str(ls), br, str(on)]
            p["only"] = on
            p["only_br"] = sum(int(r[5]) for r in cov_by[i] if len(r) > 5 and r[5].isdigit())
        if reruns is None or i not in rerun_by:
            rr, rrt = "not measured", ["", ""]
        else:
            n = sum(int(r[2]) for r in rerun_by[i])
            ok = sum(int(r[3]) for r in rerun_by[i])
            xf = sum(int(r[4]) for r in rerun_by[i] if len(r) > 4)
            rr, rrt = f"{ok}/{n}" + (f", {xf} as expected failures" if xf else ""), [str(ok), str(n)]
            # Every run an expected failure that held: a strict xfail.
            xf_all[i] = n > 0 and xf == n
        killed = sorted(m for m, r in p["results"].items() if r == "killed")
        nres = len(p["results"])
        p["xfail"] = bool(rrt[1]) and xf_all.get(i, False)
        if nran is None:
            kl, klt = "not measured", ["", ""]
        else:
            kl, klt = f"{len(killed)} of {nres}", [str(len(killed)), str(nres)]
            if killed:
                kl += ": " + ", ".join(f"`{x}`" for x in killed)
        name = f"{p['file'].removeprefix('harness/')}::{p['test']}"
        p["name"] = name
        said = (f.get("Kind") or "").strip()
        kind = p["kind"] + (f" (its file says {said})" if said and said != p["kind"] else "")
        rows.append(f"| `{name}` | {cell(f.get('Driver'))} | {cell(f.get('Proves'))} | {cell(p['from'])} | "
                    f"{cell(kind)} | {cv} | {rr} | {kl} |")
        tsv.append([p["file"], p["test"], f.get("Driver", ""), f.get("Proves", ""), f.get("Oracle", ""), p["kind"]]
                   + cvt + rrt + klt + [",".join(killed)])
        p["killed"] = killed
        p["covered"] = {r[1] for r in cov_by.get(i, []) if r[1]}
        p["reruns"] = rrt

    # Tests in a layer the mutation tool can't run, from mutinc.sh's last
    # preflight (testFramer-own.227).
    blind = {(r[0], r[1]): r[2] for r in read_tsv(os.path.join(fdir, "logs", "mutation", "inc", "blind.tsv"), False) or []
             if len(r) > 2}
    for p in prov:
        p["blind"] = blind.get((p["file"], p["test"]), "")
    red_rows, verdicts = redundancy(prov, measured)
    for p, r in zip(prov, tsv):
        r += [p["uniq"], "" if p["only_br"] is None else str(p["only_br"]), p["verdict"], p["flag"],
              str(len(p["live_sample"])) if measured else "", str(len(p["live_killed"])) if measured else "",
              p["from"], (p["f"].get("Kind") or "").strip()]

    kill_file = {}
    for r in (kills or []) + matrix:
        kill_file[r[0]] = r[1]
    for m in {m for p in prov for m in p["killed"]} - set(kill_file):
        f_ = files.get(m) or where.get(m, ("",))[0]
        if f_:
            kill_file[m] = f_

    # By module: every SUT file a test covers or a mutant was sampled in.
    mods = sorted(set(sampled) | {m for p in prov for m in p["covered"]} | set(kill_file.values()))
    harness_cov = {r[0]: r for r in read_tsv(os.path.join(fdir, "gain", "harness.tsv"), False) or []}
    mod_rows = []
    for m in mods:
        tests = [p for p in prov if m in p["covered"] or any(kill_file.get(k) == m for k in p["killed"])]
        k = {x for p in prov for x in p["killed"] if kill_file.get(x) == m}
        if nran is None:
            ks = "not measured"
        elif not sampled[m]:
            ks = "none sampled"
        else:
            ks = f"{len(k)} of {sampled[m]} sampled, {len(k)} of {ran_files[m]} run"
        h = harness_cov.get(m)
        if h is None:
            lb = "not measured"
        else:
            lb = f"{h[1]} of {h[2]} lines" + (f", {h[4]} of {h[5]} branches" if len(h) >= 6 else "")
        mod_rows.append(f"| `{m}` | {len(tests)} | {lb} | {ks} |")

    # By mutant: each mutant run, with the tests that failed on it. A killed
    # case no provenance row matches keeps its JUnit name.
    killers = collections.defaultdict(set)
    for p in prov:
        for m in p["killed"]:
            killers[m].add(p["name"])
    for r in loose_kills:
        killers[r[0]].add(f"{r[2]}::{r[3]}")
    mtext = {}
    for t in ("mutants-before.tsv", "mutants-harness.tsv"):
        for r in read_tsv(os.path.join(fdir, "gain", t), False) or []:
            if len(r) > 4 and r[0] not in mtext:
                mtext[r[0]] = r[4]
    mut_files = mutant_files(os.path.join(fdir, "gain", "mutants-before.tsv"))
    mut_files.update(mutant_files(os.path.join(fdir, "gain", "mutants-harness.tsv")))
    mut_files.update(kill_file)
    mut_rows = []
    for r in ran or []:
        m = r[0]
        ks = ", ".join(f"`{k}`" for k in sorted(killers.get(m, ()))) or "none"
        f = mut_files.get(m, "")
        mut_rows.append(f"| `{m}` | {'`' + f + '`' if f else 'none'} | {cell(mtext.get(m))} | {ks} |")

    # By stake: each stake a test names, then the tests that name none, by driver kind.
    st = stakes(fdir)
    groups = collections.OrderedDict()
    for n in range(1, len(st) + 1):
        groups[f"stake {n}"] = (st[n - 1], [])
    for p in prov:
        items = [d.strip() for d in p["f"].get("Driver", "").split(",") if d.strip()]
        named = [d for d in items if re.match(r"^stake [0-9]+$", d)]
        for d in named:
            groups.setdefault(d, ("none", []))[1].append(p)
        if not named:
            kind = re.split(r"[\s-]", items[0])[0] if items else "none"
            groups.setdefault(f"no stake: {kind}", ("none", []))[1].append(p)
    stake_rows = []
    for g, (text, tests) in groups.items():
        killed = collections.defaultdict(set)
        for p in tests:
            for x in p["killed"]:
                killed[kill_file.get(x, "")].add(x)
        if nran is None:
            ks = "not measured"
        elif not killed:
            ks = "none killed"
        else:
            ks = ", ".join(f"{len(v)} of {sampled[m]} sampled in `{m}`" for m, v in sorted(killed.items()))
        rr = [p["reruns"] for p in tests if p["reruns"][0]]
        rs = f"{sum(int(a) for a, b in rr)}/{sum(int(b) for a, b in rr)}" if rr else "not measured"
        stake_rows.append(f"| {g} | {cell(text)} | {len(tests)} | {ks} | {rs} |")

    missing = sum(1 for p in prov if not all(p["f"].get(k) for k in provenance.FIELDS))
    out = ["# Why each test exists", "",
           f"{len(prov)} harness tests, {missing} without a provenance block. Driver and Proves come from each "
           "test's own docstring or comment. Expected from and Kind come from its Oracle, its answered picks and "
           "whether it's a strict expected failure, so a Kind line the evidence doesn't back shows both. "
           "Covers, Reruns and Kills come from scripts "
           "(`trace.py`, `trace.sh`), never from the agent that wrote the test.", "",
           "| Test | Driver | Proves | Expected from | Kind | Covers | Reruns | Kills |",
           "|---|---|---|---|---|---|---|---|"] + rows + [
           "", "## Redundancy", "", red_summary(verdicts, len(prov)), "",
           "| Test | Kills | Unique kills | Unique lines, branches | Verdict |", "|---|---|---|---|---|"] + red_rows + [
           "", "## By module", "",
           "| Module | Tests | Lines, branches | Sampled mutants killed |", "|---|---|---|---|"] + (
           mod_rows or ["| none | 0 | not measured | not measured |"]) + [
           "", "## By mutant", "",
           "| Mutant | File | Mutation | Killed by |", "|---|---|---|---|"] + (
           mut_rows or ["| none | none | none | not measured |"]) + [
           "", "## By stake", "",
           "| Stake | Stake line | Tests | Sampled mutants killed | Reruns |", "|---|---|---|---|---|"] + stake_rows + [
           "", "## How each column was measured", "",
           "- Driver: why the test exists. A stake is its line number in `.framer/stakes.md`. "
           "doc-, inv- and dict- ids are entries in `.framer/expectations.md`. hole, survivor and hotspot name a "
           "coverage hole, a surviving mutant or a git hotspot.",
           "- Proves, Expected from, Kind: what the test checks, where its expected value comes from, and whether "
           "that source is a doc, a definition or the user's answer (spec) or the code's current behavior "
           "(characterization). A strict expected failure says today's code is wrong, so it's never characterization.",
           "- Covers: lines and branches of SUT code the test runs, from coverage.py test contexts. "
           "\"only here\" counts lines no other harness test runs.",
           "- Reruns: passes over runs of `harness/run` at wrap. Anything short of all is a flake.",
           "- Unique kills: mutants this test kills that no other harness test kills. Unique lines, branches: "
           "SUT lines and branches no other harness test runs.",
           "- Verdict: weak kills no mutant. keep has a unique kill, line or branch. redundant has none, so "
           "another test already does all it does. A test whose kills all fall to one other test, while it "
           "runs code that test doesn't, is flagged: mutants can't distinguish the two, which points at a gap "
           "in the mutants more than a wasted test.",
           "- Lines, branches: what `harness/run` alone covered in the module at wrap, from `.framer/gain/harness.tsv`.",
           "- Kills: sampled mutants this test fails on, out of those run, then their ids. Each run puts one "
           "mutant in a worktree's SUT and runs every layer, so a kill names the tests that failed. "
           "By mutant lists each run mutant with the tests that killed it.", ""]
    with open(os.path.join(root, "harness", "TRACE.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(out))
    with open(os.path.join(root, "harness", "trace.tsv"), "w", encoding="utf-8") as f:
        f.write("\t".join(["file", "test", "driver", "proves", "oracle", "kind", "lines", "branches", "only",
                           "reruns_passed", "reruns_run", "kills", "kills_run", "killed",
                           "unique_kills", "only_branches", "verdict", "flag", "live_sample", "live_kills",
                           "expected_from", "kind_declared"]) + "\n")
        for r in tsv:
            f.write("\t".join(x.replace("\t", " ") for x in r) + "\n")
    errs = sum(1 for p in prov if p["cov_error"])
    print(f"trace: {len(prov)} tests, {missing} without provenance, {verdicts['redundant']} redundant, "
          f"{verdicts['weak']} weak" + (f", {errs} with no footprint (an error)" if errs else "") +
          ". Wrote harness/TRACE.md and harness/trace.tsv")
    return 0


def main(argv):
    cmds = {"covers": (cmd_covers, 3), "covers-reports": (cmd_covers_reports, 2), "kills": (cmd_kills, 2),
            "table": (cmd_table, 1), "tests": (cmd_tests, 1)}
    if len(argv) >= 2 and argv[1] == "junit" and len(argv) > 2:
        return cmd_junit(argv[2:])
    if len(argv) == 5 and argv[1] == "kills":
        return cmd_kills(*argv[2:])
    if len(argv) == 5 and argv[1] == "kills-mutate":
        return cmd_kills(*argv[2:], mutate=True)
    if len(argv) < 2 or argv[1] not in cmds or len(argv) - 2 != cmds[argv[1]][1]:
        print("\n".join(__doc__.split("\n")[2:9]), file=sys.stderr)
        return 2
    return cmds[argv[1]][0](*argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
