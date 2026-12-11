"""The measure watch: after each merge, check that each measure saw the merged tests (testFramer-6w8.24).

usage: watch.py check <root> [--wrap]
       watch.py repair <root> <fault>
       watch.py repair-all <root>
       watch.py list <root>

In smoke run cc-smoke-1 the per-merge mutation preflight failed at T+41,
the harness held 1 test file while 8 beads had merged, and wrap printed
"not measured". Nothing said so while there was time to fix it.

check finds each fault, a place a measure didn't see the merged tests, and
keeps one row a fault in .framer/logs/watch/faults.tsv: "<epoch> TAB
<fault> TAB <kind> TAB <detail> TAB <state>", state open, blocked, repaired
or cleared. The faults, by id and kind:
- mutation:preflight (preflight): mutinc.sh's preflight failed, by a
  "mutation: preflight:" line in logs/mutation/inc/broken.
- mutation:missed (preflight-missed): a merged test the latest preflight's
  tests.tsv lacks, though it landed on main before that preflight began.
- mutation:stale (report-stale): a merge on main that inc/merges.tsv lacks
  FRAMER_WATCH_STALE_MIN minutes (10) after it landed, while no job holds
  inc/lock and wrap doesn't own the run.
- harness:sut:<bead> (sut-path): the bead's merge changed paths under sut/
  outside run.env's SUT_TEST_PATHS that still differ from tag sut-import.
- coverage:bounds:lines, coverage:bounds:branches (coverage-bounds): that
  kind's before, harness-alone and after numbers can't all hold, by gain.sh
  --bounds. Each file must have one count of lines or branches in every run
  that lists it, and after must be at least before and harness alone and at
  most both. In smoke run cc-smoke-3 branches read 380 before, 688 harness
  alone and 1081 after, of 1084 (testFramer-6w8.29). gain.md then reads
  not measured for that kind, with the same three numbers and why.
- mutation:job:mutinc-wrap, coverage:job:trace-wrap (dead-job): that job
  died with no exit code, by health.py's own job check.
- harness:untraced (untraced): a bead merge whose test-named files under
  harness/, in a language the trace reads, are all missing from trace.py
  tests. Per-test coverage and the mutation preflight start from that list.
  In smoke run cc-smoke-2 it held none of 36 tests, and every measure
  missed all 18 test beads with no word (testFramer-6w8.27).
- coverage:harness-alone (harness-zero): gain/harness.tsv covers no line,
  or has no row, while a bead merge changed harness/.
- mutation:wrap:mutinc-wrap, coverage:wrap:trace-wrap (wrap-job): at wrap,
  that measure job ended without its result (inc/wrap.done and
  gain/mutants-harness.tsv, or gain/harness.tsv, not written since it
  started, or mutinc-wrap's exit code not 0), or never ran. A job never
  ran once wrap's gain step has run check --wrap, or for mutinc-wrap, once
  trace-wrap started. mutinc-wrap counts only with inc/tool.env. In
  cc-smoke-2 mutinc-wrap exited 0 after 4 s with no mutant run.
- verbs:shadow:cover-run, verbs:shadow:kill-apply (verb-shadow): a
  run-written .framer/cover-run or kill-apply newer than
  .framer/scripts/INDEX.md while the verb that replaces it, cover-test or
  apply-mutant, is present (testFramer-2fw.7). Callers run the verb, so
  the file is a script someone wrote for a proved verb's job.

A new fault with a scripted repair gets it once, as framer.sh job
watch-<fault>, and the measure reruns in that job. A preflight whose logs
say ERR_MODULE_NOT_FOUND or "Cannot find package" gets the harness's JS
packages installed into inc/deps/js again (js-deps.sh), then mutinc.sh
preflight. mutation:missed gets mutinc.sh preflight, mutation:stale
mutinc.sh merge, and a dead job framer.sh job start <name> --again. A
wrap-job fault, coverage:harness-alone and coverage:bounds get no repair,
since a rerun gives the same result until its cause is fixed. The first
two's block retry starts the job again. No script moves a file out of
sut/. harness:sut:<bead> gets a fix bead, as framer-gate's rework-merged
line makes one, naming the files and their home under harness/<layer>/.
That fault stays open until a merge puts sut/ back. A verb-shadow fault
gets no repair either, since only the agent that wrote the file can call
the verb instead.

A fault with no repair, or still there once its repair ended, raises one
measure-fault block with the fault as its source. It says in one sentence
what failed, what the watch tried and what happened. Its retry runs repair
<fault>, which starts the fault's repair again, or reruns mutinc.sh
preflight for a preflight with no scripted repair. A fault that's gone is
repaired, when a repair ran, else cleared, and its block clears.

repair-all, at wrap before the measures, runs each open fault's fix once in
line and leaves the measure to wrap's own runs. list prints the open and
blocked faults. check --wrap, from wrap's gain step, marks wrap's measure
jobs due, so one that never ran is a fault from then on.

framer.sh post-merge runs check in the background. health.py runs it when
due() says main moved, a file it reads changed, or FRAMER_WATCH_EVERY
seconds (60) passed with a fault open or a merge not processed. It never
runs a suite itself.
"""
import fcntl
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.append(os.path.join(os.path.dirname(HERE), "framer-gate"))
import blocks  # noqa: E402
import health  # noqa: E402
import provenance  # noqa: E402

FRAMER_SH = os.path.join(HERE, "framer.sh")
WATCH_PY = os.path.abspath(__file__)
RECON = os.path.join(os.path.dirname(HERE), "framer-recon")
JS_DEPS = os.path.join(RECON, "js-deps.sh")
GAIN_SH = os.path.join(HERE, "gain.sh")
MODULE_ERR = re.compile(r"ERR_MODULE_NOT_FOUND|Cannot find package")
COLS = ("time", "fault", "kind", "detail", "state")
LIVE = ("open", "blocked")
# The measure each watched job reruns, for its fault id.
JOB_MEASURE = {"mutinc-wrap": "mutation", "trace-wrap": "coverage"}
# A test file's name, by the watch's own rule, so a name trace.py's rule
# misses still counts (testFramer-6w8.27): test or spec as a word of the
# name, as in po_tests.js, a.test.js, FooTest.java or testFoo.js, never
# inside one, as in latest.js or inspect.js.
TEST_NAME = re.compile(r"(^|[-_.])([Tt]est|[Ss]pec)s?([-_.]|$)|[a-z0-9](Test|Spec)s?([A-Z_.-]|$)|^(test|spec)[A-Z0-9]")
# Labels a fix bead doesn't take from the bead it fixes, as in rework-merged.
DROP_LABELS = ("awaiting-read", "rework", "concern", "pulled", "reserve")
# The run-written files a verb replaces, and the verb (testFramer-2fw.7).
SHADOWED = (("cover-run", "cover-test"), ("kill-apply", "apply-mutant"))
TRIED = {
    "jsdeps": "reinstalled the harness's JS packages into the mutation copy and reran mutinc.sh's preflight",
    "preflight": "reran mutinc.sh's preflight at main's tip",
    "merge": "reran mutinc.sh merge",
    "again": "started job %s again",
    "rework": "tried to file a rework bead",
}


def mutinc():
    return os.environ.get("FRAMER_MUTINC") or os.path.join(RECON, "mutinc.sh")


def env_num(name, default):
    return health.env_num(name, default)



def verb_present(root, verb):
    """True when recon wrote VERB present (.framer/scripts, testFramer-2fw.6)."""
    d = os.path.join(root, ".framer", "scripts")
    m = os.path.join(d, verb + ".manifest")
    if not (os.path.isfile(os.path.join(d, "INDEX.md")) and os.path.isfile(m)):
        return False
    with open(m, encoding="utf-8", errors="replace") as f:
        return any(line.strip() == "status: present" for line in f)

def p(root, *parts):
    return os.path.join(root, ".framer", *parts)


def inc(root, *parts):
    return p(root, "logs", "mutation", "inc", *parts)


def read(path, limit=None):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            if limit:
                f.seek(max(0, os.path.getsize(path) - limit))
            return f.read()
    except OSError:
        return ""


def mtime(path):
    return health.mtime(path)


def git(root, *args):
    """git's stdout, or None when it failed."""
    try:
        r = subprocess.run(["git", "-C", root] + list(args), capture_output=True, text=True, timeout=60,
                           stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout if r.returncode == 0 else None


def paths0(out):
    return [x for x in (out or "").split("\0") if x]


def last_line(*texts):
    for t in texts:
        lines = [x.strip() for x in (t or "").splitlines() if x.strip()]
        if lines:
            return lines[-1][:300]
    return ""


def merges(root):
    """Each bead merge on main's first-parent line, newest first: (sha, epoch, bead)."""
    out = []
    for line in (git(root, "log", "main", "--first-parent", "--merges", "--format=%H%x09%ct%x09%s") or "").splitlines():
        sha, ct, subj = (line.split("\t", 2) + ["", ""])[:3]
        m = re.match(r"Merge ([^ :]+): ", subj)
        if m and ct.isdigit():
            out.append((sha, int(ct), m.group(1)))
    return out


def processed(root):
    """The merge shas mutinc.sh's inc/merges.tsv records."""
    return {c[1] for c in (line.split("\t") for line in read(inc(root, "merges.tsv")).splitlines()) if len(c) > 1}


def lock_held(path):
    if not os.path.exists(path):
        return False
    try:
        with open(path, "a") as f:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                return True
            fcntl.flock(f, fcntl.LOCK_UN)
    except OSError:
        pass
    return False


def latest_preflight(root):
    """The newest preflight folder mutinc.sh made, as (epoch, path), or None."""
    d = inc(root, "preflight")
    best = None
    try:
        names = os.listdir(d)
    except OSError:
        return None
    for n in names:
        m = re.match(r"(\d+)-", n)
        if m and os.path.isdir(os.path.join(d, n)) and (best is None or int(m.group(1)) > best[0]):
            best = (int(m.group(1)), os.path.join(d, n))
    return best


def job_name(fid):
    name = "watch-" + re.sub(r"[^A-Za-z0-9_.-]+", "-", fid).strip("-")
    if len(name) > 60:
        name = name[:51] + "-" + hashlib.sha1(fid.encode()).hexdigest()[:8]
    return name


def job_running(root, name):
    if not name:
        return False
    pid = health.read_pid(p(root, "logs", "jobs", name + ".pid"))
    args = health.cmdline(pid) if pid else None
    return bool(args) and ("rig-job:" + name) in args


def framer(root, *args, timeout=60):
    try:
        r = subprocess.run(["bash", FRAMER_SH] + list(args), cwd=root, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "no answer in %d s" % timeout
    return r.returncode, last_line(r.stdout if r.returncode in (0, 1) else r.stderr, r.stdout)


def fault(fid, kind, what, detail, fix, retry=None, **extra):
    f = {"id": fid, "kind": kind, "what": what, "detail": blocks.flat(detail or "", 300), "fix": fix,
         "retry": retry if retry is not None else fix}
    f.update(extra)
    return f


def some(items, n):
    """The first n items, comma separated, and how many more."""
    head = ", ".join(items[:n])
    return head + (", and %d more" % (len(items) - n) if len(items) > n else "")


def plural(n, word):
    return "%d %s%s" % (n, word, "" if n == 1 else "s")


# ---- finding the faults ----

def find_preflight(root):
    msgs = re.findall(r"^\d+ mutation: preflight: (.*)$", read(inc(root, "broken")), re.M)
    if not msgs:
        return []
    logs = msgs[-1]
    pf = latest_preflight(root)
    if pf:
        logs += read(os.path.join(pf[1], "run.log"), 200000) + read(os.path.join(pf[1], "check.txt"), 200000)
    fix = "jsdeps" if MODULE_ERR.search(logs) else None
    return [fault("mutation:preflight", "preflight", "The per-merge mutation preflight failed", msgs[-1], fix,
                  retry=fix or "preflight")]


def landed(root, files):
    """The epoch each file last changed on main's first-parent line."""
    out, t = {}, None
    log = git(root, "log", "main", "-m", "--first-parent", "--format=%x01%ct", "--name-only", "--", "harness", "sut")
    for line in (log or "").splitlines():
        if line.startswith("\x01"):
            t = int(line[1:]) if line[1:].isdigit() else None
        elif line in files and line not in out and t is not None:
            out[line] = t
    return out


def traced(root, cache):
    """trace.py tests' file TAB test lines at main's tip, cached by its sha, or None when it failed."""
    sha = (git(root, "rev-parse", "-q", "--verify", "main") or "").strip()
    if cache.get("sha") != sha or "lines" not in cache:
        try:
            r = subprocess.run([sys.executable, os.path.join(HERE, "trace.py"), "tests", root], cwd=root,
                               capture_output=True, text=True, timeout=120, stdin=subprocess.DEVNULL)
            lines = [line for line in r.stdout.splitlines() if "\t" in line] if r.returncode == 0 else None
        except (OSError, subprocess.TimeoutExpired):
            lines = None
        cache.clear()
        cache.update(sha=sha, lines=lines)
    return cache["lines"]


def find_missed(root, cache, tcache):
    if not os.path.isfile(inc(root, "tool.env")):
        return []
    pf = latest_preflight(root)
    if not pf or not os.path.isfile(os.path.join(pf[1], "tests.tsv")):
        return []
    key = "%s %s" % ((git(root, "rev-parse", "-q", "--verify", "main") or "").strip(), pf[1])
    if cache.get("key") != key:
        listed = {line for line in read(os.path.join(pf[1], "tests.tsv")).splitlines() if line}
        now = traced(root, tcache) or []
        new = [line for line in now if line not in listed]
        when = landed(root, {line.split("\t")[0] for line in new}) if new else {}
        cache.clear()
        cache.update(key=key, missing=[line for line in new if when.get(line.split("\t")[0], pf[0]) < pf[0]])
    ids = [line.replace("\t", "::") for line in cache.get("missing") or []]
    if not ids:
        return []
    return [fault("mutation:missed", "preflight-missed", "The latest per-merge mutation preflight left out %s"
                  % plural(len(ids), "merged test"), some(ids, 5), "preflight")]


def find_stale(root):
    if os.path.exists(inc(root, "wrap.stop")):
        return []
    done = processed(root)
    limit = env_num("FRAMER_WATCH_STALE_MIN", 10) * 60
    now = time.time()
    late = [(ct, bead) for sha, ct, bead in merges(root) if sha not in done and now - ct > limit]
    if not late or lock_held(inc(root, "lock")) or lock_held(inc(root, "wait.lock")):
        return []
    late.reverse()
    said = ["%s merged %d min ago" % (bead, (now - ct) // 60) for ct, bead in late]
    return [fault("mutation:stale", "report-stale", "The per-merge mutation run hasn't processed %s"
                  % plural(len(late), "merge"), some(said, 5), "merge")]


def test_prefixes(root):
    """run.env's SUT_TEST_PATHS as sut-check.sh reads it: each prefix under sut/, ending in /."""
    v = os.environ.get("SUT_TEST_PATHS")
    if v is None:
        vals = re.findall(r"^SUT_TEST_PATHS=(.*)$", read(p(root, "run.env")), re.M)
        v = vals[-1].strip().strip("\"'") if vals else ""
    out = []
    for x in v.split():
        x = x[2:] if x.startswith("./") else x
        x = x if x.startswith("sut/") else "sut/" + x
        out.append(x if x.endswith("/") else x + "/")
    return out


def find_sut(root, cache):
    ms = merges(root)
    if not ms:
        return []
    base = "sut-import" if git(root, "rev-parse", "-q", "--verify", "refs/tags/sut-import") else ms[-1][0] + "^1"
    now = set(paths0(git(root, "diff", "-z", "--name-only", "--no-renames", base, "main", "--", "sut")))
    if not now:
        return []
    allow = test_prefixes(root)
    per = cache.setdefault("paths", {})
    for sha in list(per):
        if sha not in {m[0] for m in ms}:
            del per[sha]
    out, seen = [], set()
    for sha, _, bead in reversed(ms):
        if sha not in per:
            per[sha] = paths0(git(root, "diff", "-z", "--name-only", "--no-renames", sha + "^1", sha, "--", "sut"))
        bad = sorted(x for x in per[sha] if x in now and not any(x.startswith(a) for a in allow))
        if not bad or bead in seen:
            continue
        seen.add(bead)
        out.append(fault("harness:sut:" + bead, "sut-path", "%s merged %s under sut/ outside SUT_TEST_PATHS"
                         % (bead, plural(len(bad), "path")), some(bad, 10), "rework", bead=bead, paths=bad))
    return out


def covered(path):
    total, seen = 0, False
    for line in read(path).splitlines():
        c = line.split("\t")
        if line.startswith("#") or len(c) < 3:
            continue
        try:
            total += int(float(c[1]))
            seen = True
        except ValueError:
            continue
    return total if seen else None


def find_bounds(root):
    """Each coverage kind whose three numbers can't all hold, with them and why, by gain.sh --bounds."""
    if not os.path.isfile(p(root, "gain", "harness.tsv")):
        return []
    try:
        r = subprocess.run(["bash", GAIN_SH, "--bounds", p(root)], capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        return []
    out = []
    for line in r.stdout.splitlines():
        kind, _, why = line.partition("\t")
        name = {"lines": "Line", "branches": "Branch"}.get(kind)
        if name and why.strip():
            out.append(fault("coverage:bounds:" + kind, "coverage-bounds",
                             "%s coverage's three numbers can't all hold" % name, why.strip().rstrip("."), None))
    return out


def find_jobs(root):
    out = []
    for name in health.dead_jobs(p(root, "logs")):
        if name in JOB_MEASURE:
            out.append(fault("%s:job:%s" % (JOB_MEASURE[name], name), "dead-job",
                             "The background job %s stopped with no result" % name, "", "again", job=name))
    return out


def harness_paths(root, ms, cache):
    """Each merge's changed paths under harness/, by sha, kept in cache."""
    per = cache.setdefault("harness", {})
    shas = {m[0] for m in ms}
    for sha in [s for s in per if s not in shas]:
        del per[sha]
    for sha, _, _ in ms:
        if sha not in per:
            per[sha] = paths0(git(root, "diff", "-z", "--name-only", "--no-renames", sha + "^1", sha, "--", "harness"))
    return per


def test_named(path):
    """A file under harness/ that the watch's own rule calls a test: test or
    spec in its name, in a language provenance.py reads, outside results/."""
    if "/results/" in path or "/node_modules/" in path:
        return False
    return bool(TEST_NAME.search(os.path.basename(path))) and provenance.lang(path) not in (None, ".yaml")


def find_untraced(root, cache, tcache):
    ms = merges(root)
    if not ms:
        return []
    lines = traced(root, tcache)
    if lines is None:
        return []
    seen = {line.split("\t")[0] for line in lines}
    per = harness_paths(root, ms, cache)
    out = []
    for sha, _, bead in reversed(ms):
        files = [x for x in per.get(sha) or [] if os.path.isfile(os.path.join(root, x))]
        named = [x for x in files if test_named(x)]
        if named and not any(x in seen for x in files):
            out.append("%s (%s)" % (bead, some(named, 3)))
    if not out:
        return []
    return [fault("harness:untraced", "untraced", "The trace lists no test in the test files of %s, so per-test "
                  "coverage and the mutation preflight miss them" % plural(len(out), "merged bead"), some(out, 5), None)]


def find_alone(root, cache):
    tsv = p(root, "gain", "harness.tsv")
    if not os.path.isfile(tsv) or covered(tsv):
        return []
    ms = merges(root)
    per = harness_paths(root, ms, cache)
    n = sum(1 for sha, _, _ in ms if per.get(sha))
    if not n:
        return []
    miss = [x.strip() for x in read(p(root, "gain", "harness.missing")).splitlines() if x.strip()]
    listed = [x for x in read(p(root, "logs", "trace", "covers-tests.tsv")).splitlines() if x.strip()]
    if miss:
        detail = "gain/harness.tsv covers no line, and %s no cover report (gain/harness.missing): %s" % (
            plural(len(miss), "harness test") + (" has" if len(miss) == 1 else " have"), some(miss, 3))
    elif not listed:
        detail = "gain/harness.tsv covers no line, and logs/trace/covers-tests.tsv lists no harness test"
    else:
        detail = "gain/harness.tsv covers no line"
    job = "trace-wrap" if os.path.isfile(p(root, "logs", "jobs", "trace-wrap.cmd")) else None
    return [fault("coverage:harness-alone", "harness-zero", "Harness-alone coverage reads 0 lines with %s on main"
                  % plural(n, "bead merge") + " that changed harness/", detail, None,
                  retry="again" if job else None, job=job)]


def find_wrap(root):
    """Wrap's measure jobs that never ran or ended without their result."""
    began = mtime(p(root, "logs", "wrap.started"))
    if not began:
        return []
    jd = p(root, "logs", "jobs")
    due = (mtime(p(root, "logs", "watch", "wrap-measured")) or 0) >= began
    trace_ran = (mtime(os.path.join(jd, "trace-wrap.cmd")) or 0) >= began
    out = []
    # trace-wrap writes harness.tsv only from a cover-run's per-test
    # reports. Without one, wrap's gain run wrote it before the trace.
    cover_run = os.path.getsize(p(root, "cover-run")) if os.path.isfile(p(root, "cover-run")) else 0
    # Or the cover-test verb, which replaces cover-run (testFramer-2fw.6).
    cover_run = cover_run or verb_present(root, "cover-test")
    # Each job, its measure, its result files and the log line that says why.
    jobs = (("mutinc-wrap", "mutation", [inc(root, "wrap.done"), p(root, "gain", "mutants-harness.tsv")],
             r"FAILED|isn't|didn't|can't|couldn't"),
            ("trace-wrap", "coverage", [p(root, "gain", "harness.tsv")] if cover_run else [],
             r"(covers|harness).*NOT MEASURED"))
    for name, measure, results, why in jobs:
        if name == "mutinc-wrap" and not os.path.isfile(inc(root, "tool.env")):
            continue
        fid = "%s:wrap:%s" % (measure, name)
        started = mtime(os.path.join(jd, name + ".cmd")) or 0
        if started < began:
            if due or (name == "mutinc-wrap" and trace_ran):
                out.append(fault(fid, "wrap-job", "Wrap's measure job %s never ran" % name,
                                 "logs/jobs/%s.cmd is %s" % (name, "older than wrap's start" if started else "missing"),
                                 None, retry="again" if started else None, job=name))
            continue
        rc = read(os.path.join(jd, name + ".rc")).strip()
        if not rc:
            continue
        stale = [os.path.relpath(f, p(root)) for f in results if (mtime(f) or 0) < started]
        if not stale and (name != "mutinc-wrap" or rc == "0"):
            continue
        log = read(os.path.join(jd, name + ".log"), 20000).splitlines()
        said = next((x for x in reversed(log) if re.search(why, x)), None) or last_line("\n".join(log))
        detail = "exit %s%s" % (rc, ", %s not written since it started" % " and ".join(stale) if stale else "")
        out.append(fault(fid, "wrap-job", "Wrap's measure job %s ended without its result" % name,
                         detail + (". Its log: " + said.strip() if said else ""), None, retry="again", job=name))
    return out


def find_shadow(root):
    """A run-written file newer than the verbs' INDEX.md while the verb that replaces it is present.

    Once recon proved a verb, no agent writes a script for its job
    (testFramer-2fw.7). verbs.sh cmd hands callers the verb, so a newer
    cover-run or kill-apply is an improvised script nothing should run. No
    script repairs it. The agent that wrote it calls the verb, or raises a
    block for what the verb can't do."""
    index = mtime(p(root, "scripts", "INDEX.md"))
    if not index:
        return []
    out = []
    for name, verb in SHADOWED:
        t = mtime(p(root, name))
        if t and t > index and verb_present(root, verb):
            out.append(fault("verbs:shadow:" + name, "verb-shadow",
                             "A run-written .framer/%s shadows the proved verb %s" % (name, verb),
                             ".framer/%s changed after .framer/scripts/INDEX.md. Callers run .framer/scripts/%s, "
                             "so remove the file, or raise a block naming what %s can't do" % (name, verb, verb), None))
    return out


def detect(root, st):
    found = []
    cache = st.setdefault("cache", {})
    tcache = cache.setdefault("traced", {})
    for name, fn in (("preflight", lambda: find_preflight(root)),
                     ("missed", lambda: find_missed(root, cache.setdefault("missed", {}), tcache)),
                     ("stale", lambda: find_stale(root)), ("sut", lambda: find_sut(root, cache.setdefault("sut", {}))),
                     ("bounds", lambda: find_bounds(root)), ("jobs", lambda: find_jobs(root)),
                     ("untraced", lambda: find_untraced(root, cache, tcache)),
                     ("alone", lambda: find_alone(root, cache)), ("wrap", lambda: find_wrap(root)),
                     ("shadow", lambda: find_shadow(root))):
        try:
            found += fn()
        except Exception as e:  # one broken finder never stops the rest
            print("watch.py: the %s finder failed: %s" % (name, e), file=sys.stderr)
    out = {f["id"]: f for f in found}
    # A failed preflight names why wrap's mutation run scored nothing.
    if "mutation:preflight" in out:
        out.pop("mutation:wrap:mutinc-wrap", None)
    return out


# ---- the files ----

class Lock:
    def __init__(self, root):
        self.path = p(root, "logs", "watch", "lock")

    def __enter__(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        self.fd = open(self.path, "a")
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        return self

    def __exit__(self, *exc):
        self.fd.close()


def read_rows(root):
    rows = {}
    for line in read(p(root, "logs", "watch", "faults.tsv")).splitlines():
        c = line.split("\t")
        if not line.startswith("#") and len(c) == len(COLS):
            rows[c[1]] = dict(zip(COLS, c))
    return rows


def write_rows(root, rows):
    f = p(root, "logs", "watch", "faults.tsv")
    with open(f + ".tmp", "w", encoding="utf-8") as out:
        out.write("# " + "\t".join(COLS) + "\n")
        for r in rows.values():
            out.write("\t".join(str(r[c]) for c in COLS) + "\n")
    os.replace(f + ".tmp", f)


def load_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            v = json.load(f)
        return v if isinstance(v, dict) else {}
    except (OSError, ValueError):
        return {}


def save_json(path, v):
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        json.dump(v, f, indent=1, sort_keys=True)
    os.replace(path + ".tmp", path)


def state_path(root):
    return p(root, "logs", "watch", "state.json")


def load_state(root):
    st = load_json(state_path(root))
    st.setdefault("faults", {})
    return st


# ---- check ----

def set_row(r, state, detail):
    detail = blocks.flat(detail)
    if (r["state"], r["detail"]) != (state, detail):
        r.update(state=state, detail=detail, time=int(time.time()))


def opened(f):
    return f["what"] + (": " + f["detail"] if f["detail"] else "")


def start(root, f, s, fix, out):
    """Start fix for fault f as a job, recording it in s."""
    for k in ("result", "filed", "noted"):
        s.pop(k, None)
    s["fault"], s["fixed_by"], s["at"] = f, fix, int(time.time())
    if fix == "again":
        s["tried"] = TRIED["again"] % f["job"]
        name = f["job"]
        rc, msg = framer(root, "job", "start", name, "--again")
    else:
        s["tried"] = TRIED[fix]
        name = job_name(f["id"])
        rc, msg = framer(root, "job", "start", name, "--", sys.executable, WATCH_PY, "_repair", root, f["id"])
    if rc in (0, 1):
        s["job"] = name
        out("watch: %s repair started as job %s" % (f["id"], name))
    else:
        s["job"] = None
        s["result"] = "the repair didn't start (%s)" % msg


def block(root, f, s, r, out):
    if s.get("tried"):
        res = s.get("result")
        if not res and s.get("fixed_by") == "again":
            res = "it stopped again with no result"
        elif not res and s.get("job") and not os.path.exists(p(root, "logs", "jobs", s["job"] + ".rc")):
            res = "its job %s stopped with no result" % s["job"]
        res = res or "it still fails"
        text = "%s, so the watch %s, and %s" % (f["what"], s["tried"], res)
    else:
        text = "%s, and no script repairs it, so the watch tried nothing" % f["what"]
    if f["detail"]:
        text += ": " + f["detail"]
    retry = " ".join(shlex.quote(a) for a in ["python3", WATCH_PY, "repair", root, f["id"]])
    bid, what = blocks.raise_block(root, "measure-fault", text, ["retry", "skip"], f["id"], retry)
    if what == "raised":
        out("raised %s measure-fault" % bid)
    set_row(r, "blocked", text)


def check(root, start_repairs=True, out=print):
    with Lock(root):
        st = load_state(root)
        rows = read_rows(root)
        found = detect(root, st)
        for fid, f in found.items():
            r = rows.get(fid)
            s = st["faults"].get(fid)
            if r is None or r["state"] not in LIVE or s is None:
                r = rows[fid] = {"time": int(time.time()), "fault": fid, "kind": f["kind"], "detail": "", "state": "open"}
                s = st["faults"][fid] = {}
                set_row(r, "open", opened(f))
                out("watch: %s open: %s" % (fid, opened(f)))
            s["fault"] = f
            if job_running(root, s.get("job")) or waiting(root, s):
                continue
            if not s.get("tried") and f["fix"]:
                if not start_repairs:
                    continue
                start(root, f, s, f["fix"], out)
                if s.get("job"):
                    continue
            if s.get("filed"):
                set_row(r, "open", "%s, so the watch filed %s, which waits to merge" % (opened(f), s["filed"]))
                if not s.get("noted"):
                    s["noted"] = True
                    out("watch: %s waits for %s to merge" % (fid, s["filed"]))
                continue
            block(root, f, s, r, out)
        for fid, r in rows.items():
            if r["state"] not in LIVE or fid in found:
                continue
            s = st["faults"].get(fid) or {}
            if job_running(root, s.get("job")):
                continue
            r.update(state="repaired" if s.get("tried") else "cleared", time=int(time.time()))
            out("watch: %s %s" % (fid, r["state"]))
            for bid in blocks.clear(root, kind="measure-fault", source=fid):
                out("cleared %s" % bid)
        write_rows(root, rows)
        save_json(state_path(root), st)
        last = load_json(p(root, "logs", "watch", "last.json"))
        save_json(p(root, "logs", "watch", "last.json"),
                  {"sig": signature(root), "time": time.time(), "runs": int(last.get("runs") or 0) + 1})
    return found


def waiting(root, s):
    """True while the wrap job repair-all left a fault to hasn't run since, for up to FRAMER_WATCH_WAIT s (600)."""
    name = s.get("waits")
    if not name:
        return False
    if job_running(root, name):
        return True
    at = float(s.get("at") or 0)
    started = mtime(p(root, "logs", "jobs", name + ".cmd")) or 0
    return started < at and time.time() - at < env_num("FRAMER_WATCH_WAIT", 600)


# ---- when health.py runs it ----

def signature(root):
    """main's tip, the times of each file the finders read, and the dead watched jobs."""
    files = [inc(root, x) for x in ("broken", "merges.tsv", "preflight", "tool.env", "wrap.stop", "wrap.done")]
    files += [p(root, "gain", x) for x in ("before.tsv", "combined.tsv", "harness.tsv", "harness.missing",
                                           "before-branches.tsv", "mutants-harness.tsv")]
    files += [p(root, "run.env"), p(root, "logs", "jobs"), p(root, "logs", "wrap.started"),
              p(root, "logs", "watch", "wrap-measured"), p(root, "scripts", "INDEX.md")]
    files += [p(root, name) for name, _ in SHADOWED]
    return json.dumps([(git(root, "rev-parse", "-q", "--verify", "main") or "").strip(), [mtime(f) for f in files],
                       [n for n in health.dead_jobs(p(root, "logs")) if health.watched_job(n)]])


def due(root):
    last = load_json(p(root, "logs", "watch", "last.json"))
    if signature(root) != last.get("sig"):
        return True
    if time.time() - float(last.get("time") or 0) < env_num("FRAMER_WATCH_EVERY", 60):
        return False
    if any(r["state"] in LIVE for r in read_rows(root).values()):
        return True
    done = processed(root)
    return any(sha not in done for sha, _, _ in merges(root))


# ---- the repairs ----

def reinstall_js(root):
    """Install the harness's JS packages into inc/deps/js again. (exit code, what happened)."""
    deps = inc(root, "deps", "js")
    for d, _, names in os.walk(deps):
        if ".js-deps.sha" in names:
            os.remove(os.path.join(d, ".js-deps.sha"))
    os.makedirs(deps, exist_ok=True)
    # devbox's env first, as mutinc.sh's deps_sync loads it for npm.
    code = ('if [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null; then eval "$(devbox shellenv -c "$ROOT")"; fi; '
            '. "$1" "$ROOT/harness" "$2"')
    try:
        r = subprocess.run(["bash", "-c", code, "js-deps", JS_DEPS, deps], cwd=root, env=dict(os.environ, ROOT=root),
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=900)
    except subprocess.TimeoutExpired:
        return 124, "js-deps.sh took over 900 s"
    lines = [x for x in r.stderr.splitlines() if x.startswith("js-deps: ")]
    return r.returncode, last_line("\n".join(x for x in lines if "couldn't" in x), "\n".join(lines), r.stderr)


def run_mutinc(root, cmd):
    try:
        r = subprocess.run(["bash", mutinc(), cmd, root], cwd=root, stdin=subprocess.DEVNULL, capture_output=True,
                           text=True, timeout=7200)
    except subprocess.TimeoutExpired:
        return 124, "mutinc.sh %s took over 2 hours" % cmd
    return r.returncode, last_line(r.stdout, r.stderr)


def bd(root, *args):
    try:
        r = subprocess.run(["bd"] + list(args), cwd=root, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           timeout=120)
    except (OSError, subprocess.TimeoutExpired) as e:
        return 1, str(e)
    return r.returncode, r.stdout if r.returncode == 0 else last_line(r.stderr, r.stdout)


def file_rework(root, f):
    """A fix bead for the bead whose merge left files under sut/, as framer-gate's
    rework-merged line makes one, with a [claude] note. (fix id or None, what happened)."""
    bid, paths = f["bead"], f.get("paths") or []
    rc, outp = bd(root, "show", bid, "--json")
    try:
        b = json.loads(outp)[0] if rc == 0 else None
    except (ValueError, IndexError, KeyError, TypeError):
        b = None
    if not isinstance(b, dict):
        return None, "bd show %s failed: %s" % (bid, last_line(outp))
    m = re.search(r"harness/([A-Za-z0-9_.-]+)/", b.get("description") or "")
    layer = m.group(1) if m else "<layer>"
    why = ("its files landed under sut/ (%s), and they belong under harness/%s/. Move each test there, and put "
           "the rest of sut/ back as it was before %s" % (some(paths, 10), layer, bid))
    n = ""
    while bd(root, "show", "%s-fix%s" % (bid, n), "--json")[0] == 0:
        n = str(int(n or 1) + 1)
    fix = "%s-fix%s" % (bid, n)
    node = {"key": "fix", "id": fix, "title": "Fix: " + (b.get("title") or bid), "priority": b.get("priority", 2),
            "description": (b.get("description") or "") + "\n\nFix after merge of " + bid + ": " + why}
    node["labels"] = [x for x in (b.get("labels") or []) if x not in DROP_LABELS]
    graph = {"nodes": [node], "edges": [{"from_key": "fix", "to_id": "framer-run", "type": "parent-child"},
                                        {"from_key": "fix", "to_id": bid, "type": "discovered-from"}]}
    os.makedirs(p(root, "beads"), exist_ok=True)
    gf = p(root, "beads", fix + ".json")
    save_json(gf, graph)
    for args in (("create", "--graph", gf), ("update", fix, "--set-metadata", "rework_of=" + bid),
                 ("update", bid, "--append-notes", "[claude] rework after merge: " + why)):
        rc, outp = bd(root, *args)
        if rc != 0:
            return None, "bd %s failed: %s" % (args[0], outp)
    return fix, ""


def do_fix(root, f, fix, rerun=True):
    """Run fix for fault f. Returns (what happened, extra state)."""
    if fix == "jsdeps":
        rc, msg = reinstall_js(root)
        if rc != 0:
            return "the install failed (%s)" % msg, {}
        if not rerun:
            return "", {}
        fix = "preflight"
    if fix == "preflight":
        if not rerun:
            return "", {}
        rc, msg = run_mutinc(root, "preflight")
        return ("it still fails" if rc in (0, 1) else "mutinc.sh preflight exited %d (%s)" % (rc, msg)), {}
    if fix == "merge":
        rc, msg = run_mutinc(root, "merge")
        return ("the merge job ended and the merge is still unprocessed" if rc == 0
                else "mutinc.sh merge exited %d (%s)" % (rc, msg)), {}
    if fix == "rework":
        fid, msg = file_rework(root, f)
        return (msg, {"filed": fid}) if fid else ("the rework bead wasn't filed: " + msg, {})
    return "", {}


def run_repair(root, fid):
    """A repair job's body: the fix, then its measure, and what happened, into the state."""
    with Lock(root):
        s = load_state(root)["faults"].get(fid) or {}
    f, fix = s.get("fault"), s.get("fixed_by")
    if not f or not fix:
        print("watch: no repair is due for %s" % fid)
        return 1
    result, extra = do_fix(root, f, fix)
    with Lock(root):
        st = load_state(root)
        s = st["faults"].setdefault(fid, {})
        s["result"] = result
        s.update(extra)
        save_json(state_path(root), st)
    print("watch: %s: %s" % (fid, extra.get("filed") and "filed " + extra["filed"] or result or "done"))
    return 0


def repair(root, fid):
    """The block's retry: start the fault's repair again."""
    with Lock(root):
        st = load_state(root)
        f = detect(root, st).get(fid)
        rows = read_rows(root)
        s = st["faults"].get(fid)
        if f is None or s is None or fid not in rows:
            save_json(state_path(root), st)
            print("watch: %s isn't open, so nothing ran" % fid)
            return 0
        fix = f["retry"]
        if f["kind"] == "sut-path" and s.get("filed"):
            fix = None
        if not fix:
            save_json(state_path(root), st)
            print("watch: %s has no repair to run. Fix its cause, and the next check clears it" % fid)
            return 0
        if job_running(root, s.get("job")):
            print("watch: %s's repair is running as job %s" % (fid, s["job"]))
            return 0
        s.pop("waits", None)
        start(root, f, s, fix, print)
        set_row(rows[fid], "open", opened(f))
        write_rows(root, rows)
        save_json(state_path(root), st)
    return 0


def repair_all(root):
    """At wrap: each open fault's fix once, in line. Wrap's measures rerun after."""
    found = check(root, start_repairs=False, out=lambda line: None)
    rows = read_rows(root)
    todo = [(fid, f) for fid, f in found.items() if fid in rows and rows[fid]["state"] in LIVE]
    if not todo:
        print("watch: no fault open")
        return 0
    for fid, f in todo:
        fix, said, extra, waits, tried = f["retry"], "", {}, None, None
        if fix == "jsdeps":
            result, extra = do_fix(root, f, "jsdeps", rerun=False)
            said = result or "reinstalled the harness's JS packages into the mutation copy"
            tried = "reinstalled the harness's JS packages into the mutation copy before wrap's mutation run"
        if fid in ("mutation:preflight", "mutation:missed"):
            try:
                os.remove(inc(root, "preflight.ok"))
            except OSError:
                pass
            said = (said or "dropped the kept preflight pass") + ". Wrap's mutation run reruns the preflight"
            waits, tried = "mutinc-wrap", tried or "left the preflight to wrap's mutation run"
        elif fid == "mutation:stale":
            said, waits = "wrap's mutation run processes every merge left", "mutinc-wrap"
            tried = "left the merges to wrap's mutation run"
        elif f["kind"] == "dead-job":
            said, waits, tried = "wrap starts its own jobs", f["job"], "left the job to wrap, which starts it again"
        elif fix == "rework":
            with Lock(root):
                filed = (load_state(root)["faults"].get(fid) or {}).get("filed")
            if filed:
                said = "%s waits to merge" % filed
            else:
                result, extra = do_fix(root, f, "rework")
                said = "filed " + extra["filed"] if extra.get("filed") else result
        else:
            said = "no script repairs it"
        with Lock(root):
            st = load_state(root)
            s = st["faults"].setdefault(fid, {})
            if waits:
                for k in ("result", "job"):
                    s.pop(k, None)
                s.update(tried=tried, fault=f, fixed_by=fix, waits=waits, at=time.time())
            s.update(extra)
            save_json(state_path(root), st)
        print("watch: %s: %s" % (fid, said))
    return 0


def cmd_list(root):
    for r in read_rows(root).values():
        if r["state"] in LIVE:
            print("%s %s %s" % (r["fault"], r["state"], r["detail"]))
    return 0


def main(argv):
    if len(argv) < 2 or argv[0] not in ("check", "repair", "repair-all", "list", "_repair"):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    cmd, root = argv[0], os.path.abspath(argv[1])
    if not os.path.isdir(os.path.join(root, ".framer")):
        print("watch.py: no .framer under %s" % root, file=sys.stderr)
        return 2
    os.makedirs(p(root, "logs", "watch"), exist_ok=True)
    if cmd in ("repair", "_repair"):
        if len(argv) != 3:
            print("watch.py: %s takes a root and a fault id" % cmd, file=sys.stderr)
            return 2
        return repair(root, argv[2]) if cmd == "repair" else run_repair(root, argv[2])
    if cmd == "check" and argv[2:] == ["--wrap"]:
        # Wrap's gain step: its measure jobs are due, so one that never ran is a fault.
        with open(p(root, "logs", "watch", "wrap-measured"), "w") as f:
            f.write("%d\n" % time.time())
        argv = argv[:2]
    if len(argv) != 2:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    if cmd == "check":
        check(root)
        return 0
    return repair_all(root) if cmd == "repair-all" else cmd_list(root)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
