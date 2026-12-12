#!/usr/bin/env python3
"""StrykerJS behind the list-mutants, mutate and apply-mutant verbs (testFramer-2fw.2).

usage: strykerjs.py list TARGETS UNTIL OUT                            (from the copy)
       strykerjs.py catalog LISTING
       strykerjs.py mutate LISTING sut|harness run|preflight|results [ID...]   (from the copy)
       strykerjs.py has LISTING ID

In all three JS smoke runs the mutation lane wrote its own Stryker driver,
result parser, per-id runner and kind map, with four id schemes among them,
and the mutation pipeline broke every time (inv-b rows 1-13). This is the
one driver the three verbs share. The verbs' bodies under
skills/framer-verbs/<verb>/strykerjs.sh call it, and set its settings from
<verb>.env. It reuses stryker.py's report helpers, kind map, inputs hash
and apply, and changes nothing Stryker4s gets from them.

The id is <path under sut>#<line>:<col>:<Mutator>:<n>, as in
lib/mocompiler.js#13:33:BlockStatement:0 (VERBS.md rule 1). n counts the
file's mutants from 0 by start line, start column, end line, end column,
mutator and replacement, over the file's full listing, so the same mutant
has the same id in every later run. stryker.py's by_stable reads the form.

list runs StrykerJS once a target, from the copy, with the command runner
and `true` as its test command, coverage analysis off and the json
reporter. No test runs: every mutant "survives" a no-op, so the report
lists them all with their places. It stops at UNTIL and marks the targets
it didn't finish. OUT/strykerjs/list/ keeps each target's report and log,
and OUT/strykerjs/listing.json joins them with stable ids, the status of
each mutant Pending, so nobody reads them as results. A target listed
again replaces its entry, and the others stay. OUT/catalog.tsv is the
listing's catalog and OUT/gen.tsv has a row a target: file, ok or why not,
and the count of mutants it added to the catalog. Exit 0 when a target
generated, else 1.

catalog prints id, file, line, kind and change for each mutant a listing
holds, less the ones a Stryker disable comment marked Ignored, which never
run. The kind is stryker.py's map. An EqualityOperator reads negate
between == and != or === and !==, judged on the changed tokens, since a
StrykerJS replacement is the whole expression (a !== b), not the operator.

mutate runs the given ids in one StrykerJS call. StrykerJS can't select a
mutant by id, so each id becomes a mutate range around its place:
file:line:col-endLine:endCol. A range's lines count from 1 as the report's
do, and its columns from 0, one less than the report's
(project-reader.ts parses the range, and instrumenter.ts adds 1 to its
lines only). StrykerJS mutates every mutant wholly inside a range, so a
block's range pulls in the mutants inside it. Each result maps back to its
catalog id by file, place, mutator and replacement, never by Stryker's own
per-run id, and the extra ones are kept as statuses too. Statuses go to
the copy's .stryker-lane/results.tsv under a key: a hash of the copy's
inputs (stryker.py's: every file outside dot dirs, node_modules and
results), the test set and the run's settings. So a changed harness reruns
its mutants, and an id with a status under the current key doesn't run
again. Each call's report, with stable ids and killers named
<test file>::<test name> from the repo root, goes to .stryker-lane/reports/,
where killmatrix.py mte reads them. A tap runner's test is a whole file,
so its killers name the file alone, and mte gives them no per-test row.
It prints id TAB status for each id asked, in mutants.sh rows' words. A
failed initial test run exits 3 with a `failed: <test>` line a failing
test. run's exit is 0, 3, 124 when MUTATE_SECONDS cut the call, or 1 when
StrykerJS failed past its baseline.

For --tests harness on the vitest runner, the run's vitest config is one
mutate writes in the copy's .stryker-lane/: the project's own vitest
config with only the harness globs included and a ../sut/ alias to the
SUT at the root. vitest dir=harness kept the project's include, so in
ts-smoke-1 no harness test ran (testFramer-2fw.13). A vitest configFile in
MUTATE_STRYKER_CONFIG replaces it.

preflight runs the chosen tests once, unmutated. For the tap runner it
runs node on each test file with the run's node args, as the tap runner
does, with node:test's junit reporter beside tap, and joins the JUnit, each
case with its file, into $JUNIT. vitest, and jest with jest-junit in the
copy, run their own CLI with a JUnit reporter, and each case gets its file
and its own title, as mutprep.py check matches a test. MUTATE_PREFLIGHT_CMD
replaces any of them: it runs from the copy with the test files as its "$@"
and $JUNIT set. With none, StrykerJS's own dry run (dryRunOnly) is the
preflight, and it writes no JUnit. It prints `preflight TAB pass`, or
exits 3 with a `failed:` line a failing test.

results prints the statuses under the current key, for the ids given or
all, without running anything.

has prints the listing's file for ID, or exits 1 when the listing lacks it.
"""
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
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "framer-recon"))
import mutants  # noqa: E402
import stryker  # noqa: E402

STATE = stryker.STATE
PREFIX = "sut/"
# tap-runner's own default test files (docs/tap-runner.md).
TAP_DEFAULT = "{**/@(test|tests|__test__|__tests__)/**,**/*.@(test|tests|spec)}.@(cjs|mjs|js|jsx|ts|tsx|mts|cts)"
NEGATE_JS = ({"==", "!="}, {"===", "!=="})
# Where StrykerJS runs a test file: .stryker-tmp/sandbox-<id>/ under the copy.
SANDBOX = re.compile(r"(?:^|/)\.stryker-tmp/sandbox-[^/]+/")
# The lines core's dry-run executor logs for a failed initial test run.
BASE_FAIL = "One or more tests failed in the initial test run"
BASE_ERROR = "One or more tests resulted in an error"
BASE_TIMEOUT = "Initial test run timed out"
NO_TESTS = "No tests were executed"
# A StrykerJS log entry starts with its time and pid: 12:00:01 (4242) ERROR ...
ENTRY = re.compile(r"^\d\d:\d\d:\d\d(\.\d+)? \(\d+\) [A-Z]+ ")
ANSI = re.compile(r"\x1b\[[0-9;]*m")
RUNNER_TESTS = {"tap": ("tap", "testFiles"), "mocha": ("mochaOptions", "spec")}
# The project's own vitest config, in the order vitest looks for one.
VITEST_OWN = [f"{n}.config.{e}" for n in ("vitest", "vite") for e in ("ts", "mts", "cts", "js", "mjs", "cjs")]
VITEST_HARNESS = "vitest.harness.config.mjs"
# The config mutate writes for --tests harness on vitest (testFramer-2fw.13).
# StrykerJS's vitest runner loads it from the copy, by its full path, in a
# worker whose working directory is a sandbox with the mutated code. So the
# test dir and the SUT alias are the working directory, never a fixed path.
# A project config that builds paths from its own folder still points them
# at the copy.
VITEST_JS = """\
// Written by strykerjs.py for mutate --tests harness on vitest (testFramer-2fw.13).
// The project's own vitest config, running only the merged harness tests.
import fs from 'node:fs';
import path from 'node:path';
import { configDefaults, defineConfig, mergeConfig } from 'vitest/config';
@OWN@

const include = @INCLUDE@;
const skip = @SKIP@;

export default defineConfig(async (env) => {
  const base = typeof own === 'function' ? await own(env) : await own;
  // The copy, or StrykerJS's sandbox of it, which holds the mutated code.
  const here = process.cwd();
  const more = { test: { dir: here } };
  // A harness test imports the SUT by ../../sut/, and the copy holds it at its root.
  if (!fs.existsSync(path.join(here, 'sut'))) {
    more.resolve = { alias: [{ find: /^(\\.\\.\\/)+sut\\//, replacement: here + '/' }] };
  }
  const cfg = mergeConfig(base || {}, more);
  // mergeConfig joins arrays, so the include is set after it. The project's
  // own projects, in-source tests and type tests aren't the harness's.
  cfg.test.include = include;
  cfg.test.exclude = [...(cfg.test.exclude || configDefaults.exclude), ...skip];
  cfg.test.includeSource = [];
  cfg.test.typecheck = { ...cfg.test.typecheck, enabled: false };
  delete cfg.test.projects;
  delete cfg.test.workspace;
  return cfg;
});
"""


def env(key, default=""):
    return os.environ.get(key) or default


def note(msg):
    print(f"strykerjs: {msg}", file=sys.stderr)


# ---- paths, ids and the listing ----

def norm(p):
    """A report or log path as the copy-relative path: no sandbox, no copy root, no ./."""
    p = str(p).replace("\\", "/")
    m = None
    for m in SANDBOX.finditer(p):
        pass
    if m:
        p = p[m.end():]
    cwd = os.getcwd().replace("\\", "/").rstrip("/") + "/"
    if p.startswith(cwd):
        p = p[len(cwd):]
    while p.startswith("./"):
        p = p[2:]
    return p


def stable_ids(path, entry):
    """The file entry with each mutant's id stable: path#line:col:Mutator:n."""
    ms = sorted((entry or {}).get("mutants") or [], key=stryker.order)
    out = []
    for n, m in enumerate(ms):
        s = (m.get("location") or {}).get("start") or {}
        out.append(dict(m, id=f"{path}#{s.get('line', 0)}:{s.get('column', 0)}:{m.get('mutatorName', '')}:{n}"))
    return dict(entry, mutants=out)


def key_of(path, m):
    return (path,) + stryker.place(m) + (str(m.get("mutatorName", "")), str(m.get("replacement", "")))


def load(path):
    return stryker.load_report(path)


def load_listing(path):
    try:
        rep = load(path)
    except (OSError, ValueError):
        return None
    return rep if isinstance(rep, dict) and isinstance(rep.get("files"), dict) else None


def write_json(path, data):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        json.dump(data, f, separators=(",", ":"))
    os.replace(path + ".tmp", path)


def catalog_rows(listing):
    rows = []
    for path, f in sorted((listing.get("files") or {}).items()):
        src = (f or {}).get("source") or ""
        for m in sorted((f or {}).get("mutants") or [], key=stryker.order):
            if m.get("status") == "Ignored":
                continue
            loc = m.get("location") or {}
            old = stryker.snippet(src, loc)
            new = str(m.get("replacement", ""))
            k, change = mutants.kind(old if old is not None else "", new)
            mut = str(m.get("mutatorName", ""))
            if mut == "EqualityOperator":
                k = "negate" if set(mutants.split_change(old or "", new)) in NEGATE_JS else "boundary"
            k = stryker.BY_MUTATOR.get(mut, k)
            change = re.sub(r"\s+", " ", change)
            line = int((loc.get("start") or {}).get("line") or 0)
            rows.append([str(m["id"]), stryker.rig_path(path, PREFIX), str(line), k, change])
    return rows


# ---- running StrykerJS ----

def stop(p):
    """Stop StrykerJS and every worker it started: they share its process group."""
    if p.poll() is not None:
        return
    try:
        os.killpg(p.pid, signal.SIGTERM)
    except OSError:
        pass
    try:
        p.wait(timeout=20)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except OSError:
            pass
        p.wait()


def run_group(argv, log_path, secs=None, extra_env=None):
    """Run ARGV in its own process group, output to LOG_PATH. Returns (exit, cut).
    A cut or a signal to this script stops the whole group."""
    child = {}

    def on_signal(sig, _frame):
        if child.get("p"):
            stop(child["p"])
        sys.exit(128 + sig)

    old = {s: signal.signal(s, on_signal) for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)}
    try:
        with open(log_path, "a", encoding="utf-8") as log:
            child["p"] = subprocess.Popen(argv, stdout=log, stderr=subprocess.STDOUT, start_new_session=True,
                                          env=dict(os.environ, **(extra_env or {})))
            try:
                return child["p"].wait(timeout=secs if secs and secs > 0 else None), False
            except subprocess.TimeoutExpired:
                stop(child["p"])
                return child["p"].returncode, True
    finally:
        for s, h in old.items():
            signal.signal(s, h)


def stryker_run(cfg, log_path, secs=None):
    cmd = env("STRYKER_CMD", "npx --no-install stryker")
    return run_group(["bash", "-c", cmd + ' run "$1"', "stryker", cfg], log_path, secs)


def merge(a, b):
    """B over A, dicts merged key by key, anything else replaced."""
    out = dict(a)
    for k, v in b.items():
        out[k] = merge(out[k], v) if isinstance(v, dict) and isinstance(out.get(k), dict) else v
    return out


def extra(key):
    text = env(key)
    if not text:
        return {}
    try:
        v = json.loads(text)
    except ValueError as e:
        raise SystemExit(f"not measured: {key} isn't JSON: {e}")
    if not isinstance(v, dict):
        raise SystemExit(f"not measured: {key} isn't a JSON object")
    return v


def base_config(report, concurrency, more):
    """What every call needs, over the caller's extra settings."""
    cfg = merge(more, {
        "reporters": ["json"],
        "jsonReporter": {"fileName": report},
        "concurrency": int(concurrency),
        "thresholds": {"high": 80, "low": 60, "break": None},
        "tempDirName": ".stryker-tmp",
        "cleanTempDir": True,
        # Plain log lines, so baseline() reads the failing tests.
        "allowConsoleColors": False,
    })
    # The lane's state stays out of every sandbox.
    ign = [x for x in cfg.get("ignorePatterns") or [] if isinstance(x, str)]
    cfg["ignorePatterns"] = ign + ([f"/{STATE}"] if f"/{STATE}" not in ign else [])
    return cfg


def write_config(name, cfg):
    path = os.path.join(STATE, name)
    os.makedirs(STATE, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)
    return path


# ---- list ----

def cmd_list(targets_file, until, out):
    until = int(until)
    d = os.path.join(out, "strykerjs")
    os.makedirs(os.path.join(d, "list"), exist_ok=True)
    lpath = os.path.join(d, "listing.json")
    listing = load_listing(lpath) or {"schemaVersion": "1", "thresholds": {"high": 80, "low": 60}, "files": {}}
    with open(targets_file, encoding="utf-8") as f:
        targets = [t.strip() for t in f if t.strip() and not t.lstrip().startswith("#")]
    gen, made = [], 0
    for t in targets:
        p = t[len(PREFIX):] if t.startswith(PREFIX) else t
        left = until - time.time()
        if left <= 0:
            gen.append((t, "cut: --until passed before it ran", 0))
            continue
        if not os.path.isfile(p):
            gen.append((t, "not in the copy", 0))
            continue
        slug = re.sub(r"[^A-Za-z0-9]+", "_", p).strip("_")[-80:]
        raw = os.path.join(STATE, "list", slug + ".json")
        log = os.path.join(d, "list", slug + ".log")
        for x in (raw, log):
            if os.path.exists(x):
                os.remove(x)
        cfg = base_config(raw, env("LIST_CONCURRENCY", "3"), extra("LIST_STRYKER_CONFIG"))
        cfg.update({"testRunner": "command", "commandRunner": {"command": "true"},
                    "coverageAnalysis": "off", "mutate": [p]})
        t0 = time.time()
        rc, cut = stryker_run(write_config(f"list-{slug}.config.json", cfg), log, left)
        rel = os.path.relpath(log, out)
        if cut:
            gen.append((t, f"cut: --until passed during its run, see {rel}", 0))
            continue
        if rc != 0 or not os.path.isfile(raw):
            gen.append((t, f"stryker exited {rc}" + ("" if os.path.isfile(raw) else " with no report") + f", see {rel}", 0))
            continue
        try:
            rep = load(raw)
        except (OSError, ValueError) as e:
            gen.append((t, f"its report doesn't load: {e}", 0))
            continue
        with open(os.path.join(d, "list", slug + ".json"), "w", encoding="utf-8") as fh:
            json.dump(rep, fh, separators=(",", ":"))
        entry = next((f for k, f in (rep.get("files") or {}).items() if norm(k) == p), None)
        if not entry or not entry.get("mutants"):
            listing["files"].pop(p, None)
            gen.append((t, "no mutants", 0))
            continue
        entry = stable_ids(p, entry)
        for m in entry["mutants"]:
            if m.get("status") != "Ignored":
                m["status"] = "Pending"
            for k in ("killedBy", "coveredBy", "testsCompleted", "statusReason"):
                m.pop(k, None)
        listing["files"][p] = entry
        write_json(lpath, listing)
        n = sum(1 for m in entry["mutants"] if m.get("status") != "Ignored")
        ign = len(entry["mutants"]) - n
        gen.append((t, "ok", n))
        made += 1
        note(f"{p}: {n} mutants" + (f", {ign} a disable comment ignored" if ign else "") + f" in {int(time.time() - t0)} s")
    write_json(lpath, listing)
    with open(os.path.join(out, "gen.tsv"), "w", encoding="utf-8") as f:
        f.write("".join(f"{t}\t{why}\t{n}\n" for t, why, n in gen))
    rows = catalog_rows(listing)
    with open(os.path.join(out, "catalog.tsv"), "w", encoding="utf-8") as f:
        f.write("".join("\t".join(r) + "\n" for r in rows))
    note(f"listed {sum(n for _, _, n in gen)} mutants in {made} of {len(targets)} targets, "
         f"{len(rows)} in the catalog")
    return 0 if made else 1


def cmd_catalog(lpath):
    listing = load_listing(lpath)
    if listing is None:
        print(f"strykerjs: no listing loads from {lpath}", file=sys.stderr)
        return 1
    for r in catalog_rows(listing):
        print("\t".join(r))
    return 0


def cmd_has(lpath, mid):
    listing = load_listing(lpath) or {"files": {}}
    for path, f in listing["files"].items():
        if any(str(m.get("id")) == mid for m in (f or {}).get("mutants") or []):
            print(path)
            return 0
    return 1


# ---- the tests a call runs ----

def expand(p):
    """{a,b} and @(a|b) as one pattern a choice, innermost first."""
    m = re.search(r"\{([^{}]*)\}|@\(([^()]*)\)", p)
    if not m:
        return [p]
    alts = m.group(1).split(",") if m.group(1) is not None else m.group(2).split("|")
    out = []
    for a in alts:
        out += expand(p[:m.start()] + a + p[m.end():])
    return out


def glob_re(p):
    """A path glob as a regex: ** spans folders, * and ? stay in one."""
    out, i = "", 0
    while i < len(p):
        if p.startswith("**/", i):
            out, i = out + "(?:.*/)?", i + 3
        elif p.startswith("/**", i) and i + 3 == len(p):
            out, i = out + "(?:/.*)?", i + 3
        elif p.startswith("**", i):
            out, i = out + "[^/]*", i + 2
        elif p[i] == "*":
            out, i = out + "[^/]*", i + 1
        elif p[i] == "?":
            out, i = out + "[^/]", i + 1
        elif p[i] == "[" and "]" in p[i + 1:]:
            j = p.index("]", i + 1)
            out, i = out + "[" + p[i + 1:j].replace("\\", "\\\\") + "]", j + 1
        else:
            out, i = out + re.escape(p[i]), i + 1
    return re.compile(out)


def match_files(globs, skip_harness=False):
    """The copy's files GLOBS match, a leading ! taking a match out."""
    want, drop = [], []
    for g in globs:
        neg = g.startswith("!")
        g = g[1:] if neg else g
        while g.startswith("./"):
            g = g[2:]
        (drop if neg else want).extend(glob_re(x) for x in expand(g))
    out = []
    for p in stryker.walk("."):
        p = p.replace(os.sep, "/")
        if skip_harness and p.startswith("harness/"):
            continue
        if any(r.fullmatch(p) for r in want) and not any(r.fullmatch(p) for r in drop):
            out.append(p)
    return out


def test_globs(tests):
    runner = env("MUTATE_RUNNER", "tap")
    if tests == "harness":
        return env("MUTATE_HARNESS_TESTS").split()
    g = env("MUTATE_SUT_TESTS").split()
    return g or ([TAP_DEFAULT] if runner == "tap" else [])


def test_files(tests):
    """The test files the call runs, or None when the runner's own default picks them."""
    g = test_globs(tests)
    return match_files(g, skip_harness=tests == "sut") if g else None


def run_key(tests, files):
    """The copy's inputs, the test set and the settings that change a result."""
    h = hashlib.sha1(stryker.inputs_hash().encode())
    for k in ("MUTATE_RUNNER", "MUTATE_NODE_ARGS", "MUTATE_COVERAGE", "MUTATE_TIMEOUT_MS", "MUTATE_TIMEOUT_FACTOR",
              "MUTATE_STRYKER_CONFIG"):
        h.update(f"\0{k}={env(k)}".encode())
    h.update(f"\0tests={tests}\0".encode() + "\0".join(files or ["(runner default)"]).encode())
    return h.hexdigest()


def vitest_glob(g):
    """A glob as vitest's include reads it: @(a|b) as {a,b}, innermost first, no leading ./."""
    while g.startswith("./"):
        g = g[2:]
    prev = None
    while prev != g:
        prev, g = g, re.sub(r"@\(([^()]*)\)", lambda m: "{" + m.group(1).replace("|", ",") + "}", g)
    return g


def vitest_named():
    """The vitest configFile the lane set in MUTATE_STRYKER_CONFIG, or None."""
    f = (extra("MUTATE_STRYKER_CONFIG").get("vitest") or {}).get("configFile")
    return f if isinstance(f, str) and f else None


def vitest_own():
    """The copy's own vitest config: the lane's, else the first vitest finds, else None."""
    return vitest_named() or next((n for n in VITEST_OWN if os.path.isfile(n)), None)


def vitest_harness_config():
    """Write the copy's vitest config for --tests harness, and return its full path.

    It imports the project's own config when the copy has one and includes
    only MUTATE_HARNESS_TESTS' globs under harness/. A !glob is left out."""
    want, skip, off = [], [], []
    for g in env("MUTATE_HARNESS_TESTS").split():
        neg = g.startswith("!")
        p = vitest_glob(g[1:] if neg else g)
        if neg:
            skip.append(p)
        elif p.startswith("harness/"):
            want.append(p)
        else:
            off.append(g)
    if off:
        note(f"the harness's vitest config leaves out globs outside harness/: {' '.join(off)}")
    path = os.path.abspath(os.path.join(STATE, VITEST_HARNESS))
    own = vitest_own()
    if own:
        rel = os.path.relpath(os.path.abspath(own), os.path.dirname(path)).replace(os.sep, "/")
        line = f"import own from {json.dumps(rel if rel.startswith('.') else './' + rel)};"
    else:
        line = "const own = {};"
    text = (VITEST_JS.replace("@OWN@", line).replace("@INCLUDE@", json.dumps(want))
            .replace("@SKIP@", json.dumps(skip)))
    os.makedirs(STATE, exist_ok=True)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(path + ".tmp", path)
    return path


def run_config(report, mutate, files, tests):
    runner = env("MUTATE_RUNNER", "tap")
    cfg = base_config(report, env("MUTATE_CONCURRENCY", "3"), extra("MUTATE_STRYKER_CONFIG"))
    cfg.update({"testRunner": runner, "coverageAnalysis": env("MUTATE_COVERAGE", "perTest"), "mutate": mutate,
                "timeoutMS": int(env("MUTATE_TIMEOUT_MS", "5000")),
                "timeoutFactor": float(env("MUTATE_TIMEOUT_FACTOR", "1.5"))})
    if runner == "tap":
        # The tap runner reads a test's result from its TAP output. node args
        # without --test-reporter=tap print node:test's default spec output,
        # so in cc-smoke-3 the first pass killed nothing.
        args = shlex.split(env("MUTATE_NODE_ARGS"))
        tap = dict(cfg.get("tap") or {})
        tap["nodeArgs"] = ["--test-reporter=tap"] + [a for a in args if not a.startswith("--test-reporter")]
        cfg["tap"] = tap
    if files is not None:
        if runner in RUNNER_TESTS:
            sec, key = RUNNER_TESTS[runner]
            cfg[sec] = dict(cfg.get(sec) or {}, **{key: files})
        elif runner == "jest":
            jest = dict(cfg.get("jest") or {})
            jest["config"] = dict(jest.get("config") or {}, testMatch=["<rootDir>/" + f for f in files])
            cfg["jest"] = jest
        elif runner == "vitest" and tests == "harness" and not vitest_named():
            # Not dir=harness, which kept the project's include: in ts-smoke-1
            # it matched no harness test (testFramer-2fw.13).
            cfg["vitest"] = dict(cfg.get("vitest") or {}, configFile=vitest_harness_config())
    return cfg


# ---- the baseline ----

def test_name(name):
    """A test as the rig names it: a test file from the repo root, else as Stryker gave it."""
    p = norm(name)
    if re.search(r"\.(c|m)?(j|t)sx?$", p) and " " not in p:
        return stryker.rig_path(p, PREFIX)
    return name.strip()


def baseline(log_path):
    """The `failed:` lines of a failed initial test run in a StrykerJS log, or None.

    core's dry-run executor logs the header, then a tab and each failing
    test's name, then two tabs and its message, which can run on over
    several lines. The next log entry starts with its time."""
    try:
        with open(log_path, encoding="utf-8", errors="replace") as f:
            lines = [ANSI.sub("", x) for x in f.read().splitlines()]
    except OSError:
        return None
    for i, line in enumerate(lines):
        if BASE_FAIL in line:
            out = []
            for x in lines[i + 1:]:
                if ENTRY.match(x) or "There were failed tests" in x:
                    break
                if x.startswith("\t\t"):
                    if out and not out[-1].endswith(")"):
                        out[-1] += f" ({x.strip()[:200]})"
                elif x.startswith("\t"):
                    out.append(f"failed: {test_name(x.strip())}")
            return out or ["failed: a test failed in the initial test run, and the log names none"]
        if BASE_ERROR in line:
            msg = lines[i + 1].strip() if i + 1 < len(lines) else ""
            return [f"failed: an error in the initial test run: {msg[:200]}"]
        if BASE_TIMEOUT in line:
            return ["failed: the initial test run timed out"]
        if NO_TESTS in line:
            return ["failed: no test ran in the initial test run"]
    return None


# ---- mutate ----

def fold(raw, key, by_key):
    """Map RAW's mutants to catalog ids, keep its report and the statuses. Returns {id: status}."""
    rep = load(raw)
    tests, test_files_out = {}, {}
    for k, tf in (rep.get("testFiles") or {}).items():
        path = norm(k)
        rp = stryker.rig_path(path, PREFIX) if path else ""
        out = []
        for t in (tf or {}).get("tests") or []:
            name = str(t.get("name", ""))
            # A tap runner's test is its file, so it names no test inside it.
            node = rp if (not path or norm(name) == path) and rp else (f"{rp}::{name}" if rp else name)
            tests[str(t.get("id"))] = node
            out.append(dict(t, id=node, name=name))
        if rp:
            test_files_out.setdefault(rp, {"tests": []})["tests"] += out
    files, got, lost = {}, {}, 0
    for k, f in (rep.get("files") or {}).items():
        path = norm(k)
        ms = []
        for m in (f or {}).get("mutants") or []:
            sid = by_key.get(key_of(path, m))
            if not sid:
                lost += 1
                continue
            m = dict(m, id=sid)
            for x in ("killedBy", "coveredBy"):
                if isinstance(m.get(x), list):
                    m[x] = [tests.get(str(t), str(t)) for t in m[x]]
            ms.append(m)
            st = str(m.get("status", ""))
            got[sid] = stryker.STATUS.get(st, st.lower() or "not-checked")
        if ms:
            files[path] = dict(f, mutants=sorted(ms, key=stryker.order))
    new = dict(rep, files=files)
    new.pop("testFiles", None)
    if test_files_out:
        new["testFiles"] = test_files_out
    saved = os.path.join(STATE, "reports", f"{int(time.time() * 1000)}-run.json")
    write_json(saved, new)
    with open(os.path.join(STATE, "results.tsv"), "a", encoding="utf-8") as out:
        out.write("".join(f"{key}\t{i}\t{s}\n" for i, s in got.items()))
    by = {}
    for s in got.values():
        by[s] = by.get(s, 0) + 1
    note(f"{len(got)} mutants, " + ", ".join(f"{v} {k}" for k, v in sorted(by.items()))
         + (f", {lost} the listing doesn't hold" if lost else "") + f"; report {saved}")
    return got


def preflight_tap(files, d, secs):
    args = [a for a in shlex.split(env("MUTATE_NODE_ARGS")) if not a.startswith("--test-reporter")]
    parts, fails = [], []
    for i, f in enumerate(files):
        xml, log = os.path.join(d, f"{i}.xml"), os.path.join(d, f"{i}.log")
        rc, cut = run_group(["node", *args, "--test-reporter=tap", "--test-reporter-destination=stdout",
                             "--test-reporter=junit", f"--test-reporter-destination={xml}", f], log, secs)
        bad = junit_fails([(xml, f)])
        parts.append((xml, f))
        if (rc != 0 or cut) and not bad:
            why = f"stopped after {secs} s" if cut else f"exit {rc}"
            fails.append(f"failed: {stryker.rig_path(f, PREFIX)} ({why}, see {log})")
    return parts, fails


def junit_fails(parts):
    """A `failed:` line for each failing case, named file::test from the repo root."""
    out = []
    for xml, f in parts:
        try:
            root = ET.parse(xml).getroot()
        except (OSError, ET.ParseError):
            continue
        for tc in root.iter("testcase"):
            for ch in tc:
                if ch.tag in ("failure", "error"):
                    why = (ch.get("message") or (ch.text or "").strip()).split("\n")[0][:200]
                    src = norm(tc.get("file") or f)
                    where = stryker.rig_path(src, PREFIX) if src else tc.get("classname", "")
                    out.append(f"failed: {where}::{tc.get('name', '')}" + (f" ({why})" if why else ""))
                    break
    return out


def junit_join(parts, out):
    """The JUnit files as one, each case with its test file, as node 24 gives it."""
    root = ET.Element("testsuites")
    for xml, f in parts:
        try:
            t = ET.parse(xml).getroot()
        except (OSError, ET.ParseError):
            continue
        for tc in t.iter("testcase"):
            if not tc.get("file"):
                tc.set("file", f)
        if t.tag == "testsuites":
            root.extend(list(t))
        else:
            root.append(t)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    ET.ElementTree(root).write(out, encoding="utf-8", xml_declaration=True)


def default_preflight(tests):
    """The runner's own CLI with a JUnit reporter, as a preflight command, or None.

    In ts-smoke-1 the vitest lane set no MUTATE_PREFLIGHT_CMD, so the dry run
    was the preflight, it wrote no JUnit, and mutinc.sh failed every
    per-merge preflight (testFramer-2fw.13). jest needs jest-junit for JUnit."""
    runner = env("MUTATE_RUNNER", "tap")
    if runner == "vitest":
        conf = vitest_own() if tests == "sut" or vitest_named() else vitest_harness_config()
        arg = f" --config {shlex.quote(os.path.abspath(conf))}" if conf else ""
        return f'npx --no-install vitest run{arg} --reporter=junit --outputFile="$JUNIT" "$@"'
    if runner == "jest" and os.path.isfile(os.path.join("node_modules", "jest-junit", "package.json")):
        return ("JEST_JUNIT_OUTPUT_FILE=\"$JUNIT\" JEST_JUNIT_TITLE='{title}' JEST_JUNIT_ADD_FILE_ATTRIBUTE=true "
                'npx --no-install jest --ci --reporters=default --reporters=jest-junit "$@"')
    return None


def junit_tidy(path):
    """Each case with its file and its own title, as provenance.py reads a JS test.

    vitest names a case by its describe() names and title, joined by " > ",
    and gives its file as the classname. mutprep.py check matches the title
    alone, with the file, so every case read as not run."""
    try:
        tree = ET.parse(path)
    except (OSError, ET.ParseError):
        return
    for tc in tree.getroot().iter("testcase"):
        tc.set("name", tc.get("name", "").rsplit(" > ", 1)[-1])
        cl = tc.get("classname", "")
        if not tc.get("file") and re.search(r"\.(c|m)?(j|t)sx?$", cl):
            tc.set("file", cl)
    tree.write(path, encoding="utf-8", xml_declaration=True)


def preflight(listing, tests, files):
    d = os.path.join(STATE, "preflight", f"{int(time.time())}-{os.getpid()}")
    os.makedirs(d, exist_ok=True)
    out = env("JUNIT") or os.path.join(d, "junit.xml")
    secs = int(env("MUTATE_PREFLIGHT_SECONDS", "600"))
    if files is not None and not files:
        print(f"failed: no test file in the copy matches {' '.join(test_globs(tests))}")
        return 3
    cmd = env("MUTATE_PREFLIGHT_CMD")
    own = None if cmd else default_preflight(tests)
    if cmd or own:
        log = os.path.join(d, "run.log")
        rc, cut = run_group(["bash", "-c", cmd or own, "preflight", *(files or [])], log, secs, {"JUNIT": out})
        if own and os.path.isfile(out):
            junit_tidy(out)
        fails = junit_fails([(out, "")]) if os.path.isfile(out) else []
        if (rc != 0 or cut) and not fails:
            fails = ["failed: the preflight command " + (f"stopped after {secs} s" if cut else f"exited {rc}")
                     + f", see {log}"]
    elif env("MUTATE_RUNNER", "tap") == "tap":
        parts, fails = preflight_tap(files or [], d, secs)
        junit_join(parts, out)
        fails = junit_fails(parts) + fails
    else:
        # StrykerJS's own dry run, which names failing tests but writes no JUnit.
        raw = os.path.join(STATE, "raw", "preflight.json")
        cfg = run_config(raw, sorted((listing or {}).get("files", {})), files, tests)
        cfg["dryRunOnly"] = True
        log = os.path.join(d, "stryker.log")
        rc, cut = stryker_run(write_config(f"preflight-{os.getpid()}.config.json", cfg), log, secs)
        fails = [] if rc == 0 and not cut else (baseline(log) or [f"failed: StrykerJS's dry run exited {rc}, see {log}"])
        if env("JUNIT"):
            note("StrykerJS's dry run writes no JUnit. MUTATE_PREFLIGHT_CMD gives one, or for jest, jest-junit in the copy")
    if fails:
        for x in fails:
            print(x)
        return 3
    print("preflight\tpass")
    return 0


def cmd_mutate(lpath, tests, mode, ids):
    os.makedirs(STATE, exist_ok=True)
    files = test_files(tests)
    key = run_key(tests, files)
    have = stryker.stored(key)
    if mode == "results":
        for i in ids or sorted(have):
            print(f"{i}\t{have.get(i, 'not-checked')}")
        return 0
    listing = load_listing(lpath)
    if mode == "preflight":
        return preflight(listing, tests, files)
    if listing is None:
        print(f"not measured: no StrykerJS listing at {lpath}, so no id maps to a mutant. list-mutants writes it")
        return 2
    by_id, by_key = {}, {}
    for path, f in listing["files"].items():
        for m in (f or {}).get("mutants") or []:
            by_id[str(m.get("id"))] = (path, m)
            by_key[key_of(path, m)] = str(m.get("id"))
    todo = [i for i in dict.fromkeys(ids) if i not in have]
    unknown = [i for i in todo if i not in by_id]
    if unknown:
        note(f"{len(unknown)} ids aren't in the listing, so they don't run: {' '.join(unknown[:5])}")
    run = [i for i in todo if i in by_id]
    rc = 0
    if not run:
        note(f"all {len(ids) - len(unknown)} listed ids have a status for these inputs, so nothing ran")
    elif files is not None and not files:
        print(f"baseline failed: no test file in the copy matches {' '.join(test_globs(tests))}")
        print("failed: no test ran")
        return 3
    else:
        ranges = []
        for i in run:
            path, m = by_id[i]
            sl, sc, el, ec = stryker.place(m)
            r = f"{path}:{sl}:{max(sc - 1, 0)}-{el}:{max(ec - 1, 0)}"
            if r not in ranges:
                ranges.append(r)
        stamp = f"{int(time.time() * 1000)}-{os.getpid()}"
        raw = os.path.join(STATE, "raw", stamp + ".json")
        log = os.path.join(STATE, "logs", stamp + ".log")
        os.makedirs(os.path.dirname(log), exist_ok=True)
        cfg = write_config(f"run-{stamp}.config.json", run_config(raw, ranges, files, tests))
        secs = int(env("MUTATE_SECONDS", "0") or 0)
        t0 = time.time()
        rc, cut = stryker_run(cfg, log, secs)
        note(f"StrykerJS ran {len(run)} ids in {len(ranges)} ranges in {int(time.time() - t0)} s, exit {rc}, log {log}")
        if cut:
            note(f"MUTATE_SECONDS ({secs}) cut the call, so nothing is recorded")
            rc = 124
        elif rc != 0:
            fails = baseline(log)
            if fails is not None:
                print(f"baseline failed: StrykerJS's initial test run, see {log}")
                for x in fails:
                    print(x)
                return 3
            note("StrykerJS failed past its baseline, so nothing is recorded")
            rc = 1
        elif not os.path.isfile(raw):
            note(f"StrykerJS wrote no report at {raw}, so nothing is recorded")
            rc = 1
        else:
            have.update(fold(raw, key, by_key))
    for i in ids:
        print(f"{i}\t{have.get(i, 'not-checked')}")
    return rc


def main(argv):
    try:
        if len(argv) == 5 and argv[1] == "list":
            return cmd_list(argv[2], argv[3], argv[4])
        if len(argv) == 3 and argv[1] == "catalog":
            return cmd_catalog(argv[2])
        if len(argv) == 4 and argv[1] == "has":
            return cmd_has(argv[2], argv[3])
        if len(argv) >= 5 and argv[1] == "mutate" and argv[3] in ("sut", "harness") \
                and argv[4] in ("run", "preflight", "results"):
            return cmd_mutate(argv[2], argv[3], argv[4], argv[5:])
    except SystemExit as e:
        if isinstance(e.code, str):
            print(e.code)
            return 2
        raise
    print("\n".join(__doc__.split("\n")[2:6]), file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv))
