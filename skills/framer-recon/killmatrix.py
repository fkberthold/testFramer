"""The per-test kill matrix mutinc.sh builds during the build (testFramer-own.195).

usage: killmatrix.py plan ROOT TESTS FRESH OUTDIR K
       killmatrix.py run OUTDIR END JOBS
       killmatrix.py fold ROOT OUTDIR K
       killmatrix.py short ROOT
       killmatrix.py mte ROOT K DIR [--since EPOCH]

A mutation tool stops at the first failing test, so its results can't say
which test killed a mutant. Run 10's TRACE then judged redundancy on the 7
mutants its wrap step had time for, and called the only killer of the
time-offset boundary mutant redundant. Each merge job runs the mutants on
its new tests' lines against those tests, one mutant at a time, and JUnit
names the tests that failed. The rows accumulate in
.framer/logs/mutation/inc/matrix/matrix.tsv, which trace.py table reads.

plan picks each test's sample, at most KILL_MATRIX_PER_TEST (default 40)
mutants it hasn't run yet, from the after queue's live mutants on the lines
its per-merge cover run recorded. Live means not killed before the harness
(gain/mutants-before.tsv), and on its lines means in a statement it runs,
or for a def line, in a function whose body it runs (trace.py's Reach,
testFramer-own.208). First come the mutants its Driver line names
or the gate's kill check verified for it, then this job's new kills
(FRESH), then mutants on lines no other test runs, then the rest, one
function at a time. TESTS holds file TAB test rows. It writes
OUTDIR/plan.tsv (mutant, file, test ids) and each test's candidate count
to matrix/candidates.tsv. A mutant runs against every planned test whose
lines hold it, so one run serves several tests.

run starts INC_KILLS from the environment once with no mutant (MUTANT
empty), then once per planned mutant, JOBS at a time, until epoch END. Each
call gets MUTANT and JUNIT (the report to write) in its environment and the
test ids as arguments. A call past KILL_MATRIX_TEST_SECONDS (default 60) is
stopped and its mutant counts for no test.

fold compares each run's JUnit to the clean run and adds a row per test:
mutant, file, classname, name, killed or survived, merge seq K, test id. A
test that fails with no mutant gets no row, and fold says so.

mte folds the per-test kills a tool's own reports give, for a tool that
runs every covering test against each mutant, as Stryker4s does
(testFramer-own.197). DIR holds mutation testing elements reports whose
mutant ids are the rig's and whose test ids are file::test, as stryker.py
run writes them. --since keeps the reports written at or after EPOCH. A
test in a mutant's killedBy gets a killed row. One in its coveredBy gets a
survived row only when testsCompleted shows every covering test ran.
Otherwise the kills are partial, so the rest get no row and read not
measured.

short prints the traced tests whose sample is under the floor trace.py
needs (TRACE_KILL_MIN, default 20, or every candidate when fewer), for
wrap to top up.
"""
import collections
import glob
import hashlib
import os
import re
import subprocess
import sys
import time
import importlib.util
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
# framer-run's trace.py, loaded by path, since the standard library has a trace too.
_spec = importlib.util.spec_from_file_location("framer_trace", os.path.join(os.path.dirname(HERE), "framer-run", "trace.py"))
tr = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tr)

HEADER = ["mutant", "file", "classname", "name", "result", "k", "node"]


def paths(root):
    L = os.path.join(root, ".framer", "logs", "mutation")
    return L, os.path.join(L, "inc"), os.path.join(L, "inc", "matrix")


def rows(path):
    return tr.read_tsv(path) or []


def write_tsv(path, header, body):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("\t".join(header) + "\n")
        for r in body:
            f.write("\t".join(str(x).replace("\t", " ") for x in r) + "\n")
    os.replace(tmp, path)


def covers(I, root):
    """{test id: {file: lines}} from every per-merge cover run, a later report winning."""
    return tr.cover_lines(root, (os.path.join(os.path.relpath(I, root), "covers", "*", "covers", "*.id"),))


def dead(root):
    """Mutants killed before the harness, which say nothing about a harness test (testFramer-own.208)."""
    return {r[0] for r in tr.read_tsv(os.path.join(root, ".framer", "gain", "mutants-before.tsv"), False) or []
            if len(r) > 3 and r[3] in ("killed", "timeout")}


def measured(X):
    return {(r[0], r[6]) for r in rows(os.path.join(X, "matrix.tsv")) if len(r) > 6}


def func_of(mid):
    return re.sub(r"__mutmut_\d+$", "", mid)


def cmd_plan(root, tests, fresh, out, k):
    root = root.rstrip("/")
    L, I, X = paths(root)
    os.makedirs(X, exist_ok=True)
    os.makedirs(out, exist_ok=True)
    per = int(os.environ.get("KILL_MATRIX_PER_TEST", "40") or 40)
    queue = [r[0] for r in tr.read_tsv(os.path.join(L, "before", "ran.txt"), False) or []]
    cat = {r[0]: (r[1], int(r[2])) for r in tr.read_tsv(os.path.join(L, "catalog.tsv"), False) or []
           if len(r) > 2 and r[2].isdigit()}
    gone = dead(root)
    queue = [m for m in queue if m in cat and m not in gone]
    want = [f"{r[0]}::{r[1]}" for r in tr.read_tsv(tests, False) or [] if len(r) > 1]
    want = list(dict.fromkeys(want))
    cov = covers(I, root)
    owners = collections.Counter((p, l) for t, h in cov.items() for p, ls in h.items() for l in ls)
    new = [r[0] for r in tr.read_tsv(fresh, False) or []] if fresh and os.path.isfile(fresh) else []
    done = measured(X)
    # The mutants a test's Driver names, and those the gate verified it kills.
    named = collections.defaultdict(list)
    for p in tr.traced(root):
        node = f"{p['file']}::{p['test']}"
        for m in re.findall(r"survivor\s+(\S+)", p["f"].get("Driver", "")):
            named[node].append(m.rstrip(",.;"))
    for r in tr.read_tsv(os.path.join(root, ".framer", "gain", "survivor-kills.tsv"), False) or []:
        if len(r) > 5 and r[3] != "-" and r[5] == "killed":
            stem, _, name = r[3].partition("::")
            for node in want:
                f, _, t = node.partition("::")
                if os.path.splitext(os.path.basename(f))[0] == stem and t == re.sub(r"\[.*\]$", "", name):
                    named[node].append(r[0])
    cands_out, picks = {}, {}
    reach = tr.Reach(root)
    for node in want:
        lines = cov.get(node)
        on = [m for m in queue if lines and reach.on(cat[m][0], cat[m][1], lines)]
        first = [m for m in named.get(node, []) if m in cat]
        cands_out[node] = len(set(on) | set(first))
        seed = int(hashlib.sha1(node.encode()).hexdigest()[:8], 16)
        on_set = set(on)
        fresh_on = [m for m in new if m in on_set]
        only = [m for m in on if owners[cat[m]] == 1]
        by_func = collections.OrderedDict()
        for m in sorted(on, key=lambda m: hashlib.sha1(f"{seed}{m}".encode()).hexdigest()):
            by_func.setdefault(func_of(m), []).append(m)
        spread = []
        while any(by_func.values()):
            for f in list(by_func):
                if by_func[f]:
                    spread.append(by_func[f].pop(0))
        order = list(dict.fromkeys(first + fresh_on + only + spread))
        picks[node] = [m for m in order if (m, node) not in done][:per]
    # Interleave the tests, so a cut budget leaves each some sample.
    plan = collections.OrderedDict()
    i = 0
    while any(i < len(v) for v in picks.values()):
        for node in want:
            if i < len(picks[node]):
                plan.setdefault(picks[node][i], set())
        i += 1
    with open(os.path.join(out, "plan.tsv"), "w", encoding="utf-8") as f:
        for m in plan:
            f_, line = cat[m]
            run = [n for n in want if m in picks[n] or
                   ((m, n) not in done and cov.get(n) and reach.on(f_, line, cov[n]))]
            f.write(f"{m}\t{f_}\t{' '.join(run)}\n")
    old = {r[0]: r[1] for r in rows(os.path.join(X, "candidates.tsv")) if len(r) > 1}
    old.update({n: str(c) for n, c in cands_out.items()})
    write_tsv(os.path.join(X, "candidates.tsv"), ["node", "candidates"], sorted(old.items()))
    with open(os.path.join(out, "tests.txt"), "w", encoding="utf-8") as f:
        f.write("".join(n + "\n" for n in want if picks[n]))
    print(f"{len(plan)} mutants for {sum(1 for n in want if picks[n])} tests")
    return 0


def call(out, n, mutant, tests, end, secs):
    left = end - time.time()
    if left <= 0:
        return
    env = dict(os.environ, MUTANT=mutant, JUNIT=os.path.join(out, f"{n}.xml"))
    with open(os.path.join(out, f"{n}.mut"), "w", encoding="utf-8") as f:
        f.write(mutant + "\n")
    with open(os.path.join(out, f"{n}.log"), "w", encoding="utf-8") as log:
        try:
            subprocess.run(["bash", "-c", os.environ["INC_KILLS"] + ' "$@"', "kills"] + tests, env=env,
                           stdout=log, stderr=subprocess.STDOUT, timeout=min(secs, max(left, 1)))
        except subprocess.TimeoutExpired:
            log.write(f"\nkill matrix: stopped after {min(secs, max(left, 1)):.0f}s\n")
            try:
                os.remove(env["JUNIT"])
            except OSError:
                pass


def cmd_run(out, end, jobs):
    end, jobs = int(end), max(1, int(jobs))
    secs = int(os.environ.get("KILL_MATRIX_TEST_SECONDS", "60") or 60)
    plan = [l.rstrip("\n").split("\t") for l in open(os.path.join(out, "plan.tsv"), encoding="utf-8") if l.strip()]
    tests = sorted({t for r in plan for t in r[2].split()})
    if not plan or not tests:
        return 0
    call(out, "base", "", tests, end, secs)
    with ThreadPoolExecutor(max_workers=jobs) as ex:
        for n, r in enumerate(plan, 1):
            ex.submit(call, out, n, r[0], r[2].split(), end, secs)
    return 0


def junit(path):
    try:
        return [(tc.get("classname", ""), tc.get("name", ""), tr.outcome(tc)) for tc in ET.parse(path).iter("testcase")]
    except (OSError, ET.ParseError):
        return None


def node_of(cl, name, tests):
    for t in tests:
        f, _, test = t.partition("::")
        if tr.junit_key_matches(cl, name, f, test):
            return t
    return ""


def cmd_fold(root, out, k):
    root = root.rstrip("/")
    _, I, X = paths(root)
    plan = {r[0]: r for r in (l.rstrip("\n").split("\t") for l in open(os.path.join(out, "plan.tsv"), encoding="utf-8")
                               if l.strip())}
    tests = sorted({t for r in plan.values() for t in r[2].split()})
    base = junit(os.path.join(out, "base.xml"))
    if base is None:
        print(f"kill matrix: the clean run wrote no JUnit, so no mutant counts, see {tr.rel(os.path.join(out, 'run.log'), root)}")
        return 1
    ok = {(c, re.sub(r"\[.*\]$", "", n)) for c, n, o in base if o in ("pass", "xfail")}
    bad = sorted({node_of(c, n, tests) or f"{c}::{n}" for c, n, o in base if o == "fail"})
    for t in bad:
        print(f"kill matrix: {t} failed with no mutant, so it has no kills")
    new = {}
    ran = 0
    for mf in glob.glob(os.path.join(out, "*.mut")):
        n = os.path.basename(mf)[:-4]
        if n == "base":
            continue
        with open(mf, encoding="utf-8") as f:
            m = f.read().strip()
        cs = junit(os.path.join(out, f"{n}.xml"))
        if cs is None or m not in plan:
            continue
        ran += 1
        fails = collections.defaultdict(bool)
        for c, nm, o in cs:
            key = (c, re.sub(r"\[.*\]$", "", nm))
            if key in ok:
                fails[key] = fails[key] or o == "fail"
        for (c, nm), dead in fails.items():
            node = node_of(c, nm, plan[m][2].split())
            if node:
                new[(m, node)] = [m, plan[m][1], c, nm, "killed" if dead else "survived", k, node]
    path = os.path.join(X, "matrix.tsv")
    keep = [r for r in rows(path) if len(r) > 6 and (r[0], r[6]) not in new]
    write_tsv(path, HEADER, keep + list(new.values()))
    nt = len({key[1] for key in new})
    print(f"kill matrix: {ran} mutants run against {nt} tests, {sum(1 for r in new.values() if r[4] == 'killed')} kills")
    return 0


def cmd_short(root):
    root = root.rstrip("/")
    _, _, X = paths(root)
    floor = tr.kill_min()
    got = collections.Counter(r[6] for r in rows(os.path.join(X, "matrix.tsv")) if len(r) > 6)
    cands = {r[0]: int(r[1]) for r in rows(os.path.join(X, "candidates.tsv")) if len(r) > 1 and r[1].isdigit()}
    for p in tr.traced(root):
        node = f"{p['file']}::{p['test']}"
        if got[node] < min(floor, cands.get(node) or floor):
            print(f"{p['file']}\t{p['test']}")
    return 0


def cmd_mte(root, k, d, since=0.0):
    sys.path.insert(0, os.path.join(os.path.dirname(HERE), "framer-run", "tree"))
    import mte
    root = root.rstrip("/")
    L, _, X = paths(root)
    os.makedirs(X, exist_ok=True)
    # The report keys files from the copy root, the catalog from the repo root.
    cat = {r[0]: r[1] for r in tr.read_tsv(os.path.join(L, "catalog.tsv"), False) or [] if len(r) > 1}
    new, nrep, partial = {}, 0, 0
    for p in sorted(glob.glob(os.path.join(d, "*.json")), key=os.path.getmtime):
        try:
            if os.path.getmtime(p) < since - 1:
                continue
            with open(p, encoding="utf-8", errors="replace") as f:
                rep = mte.load(f.read())
        except (OSError, ValueError):
            continue
        nrep += 1
        names = {str(t.get("id", "")): str(t.get("name", ""))
                 for tf in (rep.get("testFiles") or {}).values() for t in (tf or {}).get("tests") or []}
        for key, f in (rep.get("files") or {}).items():
            for m in (f or {}).get("mutants") or []:
                if m.get("status") not in ("Killed", "Survived"):
                    continue
                mid = str(m.get("id", ""))
                killers = [str(x) for x in m.get("killedBy") or []]
                covered = [str(x) for x in m.get("coveredBy") or []]
                done = m.get("testsCompleted")
                full = bool(covered) and isinstance(done, int) and done >= len(covered)
                partial += not full
                for node in dict.fromkeys(killers + (covered if full else [])):
                    if "::" not in node:
                        continue
                    test = node.split("::", 1)[1]
                    long = names.get(node, "")
                    cl = long[:-len(test) - 1] if long.endswith("." + test) else ""
                    new[(mid, node)] = [mid, cat.get(mid, key), cl, test, "killed" if node in killers else "survived", k, node]
    path = os.path.join(X, "matrix.tsv")
    keep = [r for r in rows(path) if len(r) > 6 and (r[0], r[6]) not in new]
    write_tsv(path, HEADER, keep + list(new.values()))
    print(f"kill matrix: {nrep} tool reports, {len({key[0] for key in new})} mutants against "
          f"{len({key[1] for key in new})} tests, {sum(1 for r in new.values() if r[4] == 'killed')} kills"
          + (f", {partial} mutants with partial kills, so their other tests aren't measured" if partial else ""))
    return 0


def main(argv):
    if len(argv) in (5, 7) and argv[1] == "mte" and (len(argv) == 5 or argv[5] == "--since"):
        return cmd_mte(argv[2], argv[3], argv[4], float(argv[6]) if len(argv) == 7 else 0.0)
    cmds = {"plan": (cmd_plan, 5), "run": (cmd_run, 3), "fold": (cmd_fold, 3), "short": (cmd_short, 1)}
    if len(argv) < 2 or argv[1] not in cmds or len(argv) - 2 != cmds[argv[1]][1]:
        print("\n".join(__doc__.split("\n")[2:7]), file=sys.stderr)
        return 2
    return cmds[argv[1]][0](*argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
