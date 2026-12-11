#!/usr/bin/env python3
"""Ready recon's per-merge mutation copy, and prove it runs the merged harness.

usage: mutprep.py prep WORK
       mutprep.py args WORK
       mutprep.py gen WORK TARGETS LOGDIR [--secs N] [--until EPOCH] [--children N] -- PYTHON...
       mutprep.py check TESTS_TSV JUNIT [--skip FILE]... [--ext EXT]... [--blind FILE]
       mutprep.py split TESTS_TSV BLIND_OUT --ext EXT...
       mutprep.py partial-fold INC RUN_DIR IDS
       mutprep.py partial-init INC

gen readies recon's mutmut copy and generates its mutants, running no test
(testFramer-own.245, own.248). TARGETS is mutants.sh targets' list. It sets
source_paths to each target's whole package and only_mutate to the targets,
so the baseline imports every module the package does. A test selection of
plain paths becomes its test files, less those that exercise only modules
that render output (mutants.py render). Then each target generates in its
own call of PYTHON (a python that imports mutmut) under a cap of --secs
(default 90), or less to --until. A file past its cap, killed (with the
kernel's OOM line when readable) or failed is not measured and the rest go
on. It writes LOGDIR/gen.tsv (file, status, mutants, seconds, note),
LOGDIR/generated.txt (the files with mutants) and rows in
LOGDIR/left-out.tsv (path, kind, reason). Exit 1 when no file generated.

In run 11 the copy couldn't run the harness three ways, and each took a
hand fix in run state (testFramer-own.204). Two layers' test_pattern.py
clashed, since [tool.mutmut] set --import-mode=importlib only in
pytest_add_cli_args_test_selection, which a run by mutant name drops. The
package's whatsapp.html never reached mutants/, since source_paths lists
.py files and also_copy held no package data. The Android export test
failed there with TemplateNotFound, and the jobs at merges 10 and 11 ran
1,649 mutants without it.

prep fixes a mutmut copy's pyproject.toml in place. A selection that names
harness/<layer> folders gets the layers that hold tests now. When the test selection
names an import mode, or two harness test files share a basename, it puts
that mode (else importlib) in pytest_add_cli_args, unless that list already
names one. It lists each non-.py file of every package a source path lies
in, one file at a time, in also_copy, and copies it into WORK/mutants. A
whole package dir in also_copy would copy the plain .py files over the
mutated ones. It prints one PREP line a change.

args prints the selection and the added args, quoted for bash, in the order
mutmut's pytest runner passes them.

check reads the preflight's JUnit against the merged tests (file TAB test,
as trace.py tests prints them). Each test must have a case that passed, or
an xfail that held. A failure, an error, a skip or no case at all fails the
check, and each is named with its reason. --skip files hold test ids left
out on purpose, such as Frank's picks and the slow-test list. --ext keeps
only tests in files with that suffix. --blind names a file split wrote,
and the summary line counts its tests and their layers. Exit 1 on a failure.

split prints the merged tests the mutation tool can run, those in a file
with one of the EXT suffixes (an EXT may hold several, space separated).
It writes the rest to BLIND_OUT as file TAB test TAB layer. The layer is
the folder under harness/, else the path's first folder. In run
auto-scala-1 the Stryker4s copy ran sbt alone, so the hurl e2e test never
reached its JUnit. Every job from merge 5 on failed its preflight, and
wrap gave no after score (testFramer-own.227). A test the tool can't run
is no fault of the copy. It ran in no mutation run, and gain.md and TRACE
say so.

partial-fold and partial-init keep INC/partial.tsv: id TAB the tests a run
left out. A mutant run while a merged test was deselected reads survived or
no-tests with that test missing, so it stays due until a run with every
test gives it a status (testFramer-own.206). A killed one stays killed.
partial-fold takes the rows a batch folded (id, file, line, status) and the
run dir's ran-deselect.tsv, which mutbatch.sh writes,
less the run's deselect-seed.txt (Frank's picks). partial-init builds the
file once from inc/deselects.tsv for runs from before it existed, a whole
run at a time.
"""
import glob
import json
import os
import re
import shlex
import shutil
import sys
import tomllib
import xml.etree.ElementTree as ET

DEAD = ("killed", "timeout", "segfault")
SECTION = re.compile(r"^\[tool\.mutmut\]\s*(#.*)?$")
HEADER = re.compile(r"^\[\[?[^\]]+\]\]?\s*(#.*)?$")


def say(msg):
    print(f"PREP: {msg}")


def usage_of(cmd):
    return next(l.strip() for l in __doc__.split("\n") if l.strip().startswith(("usage: mutprep.py " + cmd + " ", "mutprep.py " + cmd + " ")))


def value_end(lines, i):
    """Index past the last line of the value that starts on line i."""
    text = lines[i].split("=", 1)[1]
    depth, j, quote = 0, i, None
    while True:
        k = 0
        while k < len(text):
            c = text[k]
            if quote:
                if c == "\\" and quote == '"':
                    k += 1
                elif c == quote:
                    quote = None
            elif c in "\"'":
                quote = c
            elif c == "#":
                break
            elif c == "[":
                depth += 1
            elif c == "]":
                depth -= 1
            k += 1
        if depth <= 0 or j + 1 >= len(lines):
            return j + 1
        j += 1
        text = lines[j]


def set_key(lines, start, end, key, values):
    """Set key to a list of strings in the section lines[start:end]."""
    new = f"{key} = {json.dumps(values)}\n"
    pat = re.compile(rf"^{re.escape(key)}\s*=")
    for i in range(start, end):
        if pat.match(lines[i]):
            lines[i:value_end(lines, i)] = [new]
            return
    at = end
    while at > start + 1 and not lines[at - 1].strip():
        at -= 1
    lines.insert(at, new)


def section(lines):
    for i, line in enumerate(lines):
        if SECTION.match(line.strip()):
            end = next((j for j in range(i + 1, len(lines)) if HEADER.match(lines[j])), len(lines))
            return i, end
    return None


def package_root(work, path):
    """The top package dir a source path lies in, relative to work, or None."""
    p = os.path.join(work, path)
    d = p if os.path.isdir(p) else os.path.dirname(p)
    if not os.path.isfile(os.path.join(d, "__init__.py")):
        return None
    while os.path.isfile(os.path.join(os.path.dirname(d), "__init__.py")) and os.path.dirname(d) != d:
        d = os.path.dirname(d)
    rel = os.path.relpath(d, work)
    return None if rel.startswith("..") else rel


def data_files(work, pkg):
    out = []
    for dirpath, dirs, files in os.walk(os.path.join(work, pkg)):
        dirs[:] = sorted(x for x in dirs if x != "__pycache__" and not x.startswith("."))
        for f in files:
            if f.startswith(".") or f.endswith((".py", ".pyc", ".pyo")):
                continue
            out.append(os.path.relpath(os.path.join(dirpath, f), work))
    return out


def covered(path, entries):
    return any(path == e or path.startswith(e.rstrip("/") + "/") for e in entries)


def basename_clash(work, selection):
    roots = [a for a in selection if not a.startswith("-")] or ["harness"]
    seen = {}
    for r in roots:
        for p in glob.glob(os.path.join(work, r, "**", "test_*.py"), recursive=True) + \
                glob.glob(os.path.join(work, r, "**", "*_test.py"), recursive=True):
            b = os.path.basename(p)
            if b in seen and seen[b] != p:
                return True
            seen[b] = p
    return False


def layers(work):
    """harness/<layer> dirs in WORK that hold a test file, sorted. support/ is helpers."""
    out = []
    for d in sorted(glob.glob(os.path.join(work, "harness", "*"))):
        name = os.path.basename(d)
        if not os.path.isdir(d) or name == "support" or name.startswith((".", "_")):
            continue
        if glob.glob(os.path.join(d, "**", "test_*.py"), recursive=True) or \
                glob.glob(os.path.join(d, "**", "*_test.py"), recursive=True):
            out.append(f"harness/{name}")
    return out


def sync_selection(work, sel):
    """SEL with its harness/<layer> paths replaced by the layers WORK holds now,
    or None when SEL names no such path or already matches (testFramer-own.204).
    Run 12's selection named harness/unit and harness/component. The e2e
    layer's tests never collected until an agent added it, and a copy from
    before harness/component existed failed on "file or directory not found"."""
    paths = [a for a in sel if not a.startswith("-")]
    if not paths or not all(re.fullmatch(r"harness/[^/]+/?", a) for a in paths):
        return None
    have = layers(work)
    if not have or [a.rstrip("/") for a in paths] == have:
        return None
    return have + [a for a in sel if a.startswith("-")]


def cmd_prep(work):
    py = os.path.join(work, "pyproject.toml")
    if not os.path.isfile(py):
        say(f"no {py}, so nothing to fix")
        return 0
    try:
        with open(py, encoding="utf-8") as f:
            lines = f.readlines()
        conf = tomllib.loads("".join(lines)).get("tool", {}).get("mutmut")
    except (OSError, tomllib.TOMLDecodeError) as e:
        say(f"can't read {py}: {e}")
        return 1
    sec = section(lines)
    if conf is None or sec is None:
        say(f"no [tool.mutmut] in {py}, so nothing to fix")
        return 0
    changed = False
    sel = [str(a) for a in conf.get("pytest_add_cli_args_test_selection", [])]
    add = [str(a) for a in conf.get("pytest_add_cli_args", [])]
    new_sel = sync_selection(work, sel)
    if new_sel is not None:
        set_key(lines, sec[0], sec[1], "pytest_add_cli_args_test_selection", new_sel)
        say(f"pytest_add_cli_args_test_selection gets the layers that hold tests now: {', '.join(a for a in new_sel if not a.startswith('-'))}")
        changed = True
        sec = section(lines)
        sel = new_sel
    if not any(a.startswith("--import-mode") for a in add):
        mode = next((a for a in sel if a.startswith("--import-mode=")), None)
        if mode is None and basename_clash(work, sel):
            mode = "--import-mode=importlib"
        if mode:
            set_key(lines, sec[0], sec[1], "pytest_add_cli_args", add + [mode])
            say(f"pytest_add_cli_args gets {mode}, so a run by mutant name collects as the clean run does")
            changed = True
            sec = section(lines)
    also = [str(a) for a in conf.get("also_copy", [])]
    pkgs = []
    for sp in conf.get("source_paths", conf.get("paths_to_mutate", [])) or []:
        r = package_root(work, str(sp))
        if r and r not in pkgs:
            pkgs.append(r)
    data = sorted({f for p in pkgs for f in data_files(work, p)})
    extra = [f for f in data if not covered(f, also)]
    if extra:
        set_key(lines, sec[0], sec[1], "also_copy", also + extra)
        say(f"also_copy gets {len(extra)} package data file{'s' if len(extra) != 1 else ''}: {', '.join(extra)}")
        changed = True
    if changed:
        text = "".join(lines)
        tomllib.loads(text)
        with open(py + ".tmp", "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(py + ".tmp", py)
    else:
        say("the copy's config needs no change")
    mut = os.path.join(work, "mutants")
    copied = 0
    if os.path.isdir(mut):
        for f in data:
            src, dst = os.path.join(work, f), os.path.join(mut, f)
            try:
                if os.path.isfile(dst) and open(src, "rb").read() == open(dst, "rb").read():
                    continue
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                shutil.copy2(src, dst)
                copied += 1
            except OSError as e:
                say(f"couldn't copy {f} into mutants/: {e}")
                return 1
    if copied:
        say(f"copied {copied} package data file{'s' if copied != 1 else ''} into mutants/")
    return 0


def mutants_py():
    import importlib.util
    spec = importlib.util.spec_from_file_location("mutants", os.path.join(os.path.dirname(os.path.abspath(__file__)), "mutants.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_files(work, path):
    p = os.path.join(work, path)
    if os.path.isfile(p):
        return [path]
    out = []
    for dirpath, dirs, files in os.walk(p):
        dirs[:] = sorted(x for x in dirs if x != "__pycache__" and not x.startswith("."))
        for f in sorted(files):
            if f.endswith(".py") and (f.startswith("test_") or f.endswith("_test.py")):
                out.append(os.path.relpath(os.path.join(dirpath, f), work))
    return out


def read_left(path, drop):
    return [l for l in lines_of(path) if l.split("\t")[1:2] and l.split("\t")[1] not in drop]


def write_left(path, rows):
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        f.writelines(r + "\n" for r in rows)
    os.replace(path + ".tmp", path)


def write_conf(py, updates):
    with open(py, encoding="utf-8") as f:
        lines = f.readlines()
    for key, values in updates.items():
        sec = section(lines)
        set_key(lines, sec[0], sec[1], key, values)
    text = "".join(lines)
    tomllib.loads(text)
    with open(py + ".tmp", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(py + ".tmp", py)


def meta_count(path):
    """Mutants mutmut wrote for one file, from its .meta, or None."""
    try:
        with open(path, encoding="utf-8") as f:
            return len(json.load(f).get("exit_code_by_key", {}))
    except (OSError, ValueError, AttributeError):
        return None


def oom_line():
    """The kernel's last OOM-kill line, when this user can read it."""
    import subprocess
    for cmd in (["dmesg"], ["journalctl", "-k", "-n", "200", "--no-pager"]):
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout
        except (OSError, subprocess.SubprocessError):
            continue
        hits = [l for l in out.split("\n") if re.search(r"out of memory|oom-kill|Killed process", l, re.I)]
        if hits:
            return hits[-1].strip()[:200]
    return ""


def run_capped(cmd, cwd, secs, log):
    """Run cmd in its own session, killing the whole group past secs.
    Returns (exit code, or 'timeout', seconds)."""
    import signal
    import subprocess
    import time
    t0 = time.time()
    with open(log, "ab") as out:
        p = subprocess.Popen(cmd, cwd=cwd, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            rc = p.wait(timeout=max(1, secs))
        except subprocess.TimeoutExpired:
            for sig in (signal.SIGTERM, signal.SIGKILL):
                try:
                    os.killpg(p.pid, sig)
                except ProcessLookupError:
                    break
                try:
                    p.wait(timeout=5)
                    break
                except subprocess.TimeoutExpired:
                    continue
            p.wait()
            return "timeout", int(time.time() - t0)
    return rc, int(time.time() - t0)


def cmd_gen(argv):
    """mutmut's mutant generation, one target file at a time under a cap
    (testFramer-own.245, own.248).

    In run demo-qs-1 the copy's source_paths named only the target files, so
    mutants/ lacked quantstats._compat and the baseline failed to collect.
    mutmut generated every target in one call, so reports.py's 6 minutes
    took the whole lane and no mutant ran. Here source_paths names each
    target's whole package and only_mutate the targets, so mutants/ holds all
    the package imports. Each file generates in its own call, killed past
    --secs. A file that times out, is killed or fails is not measured: its
    plain source goes in mutants/, it gets a row in left-out.tsv, and the
    rest go on. The selection drops test files that exercise only rendering
    modules, which would run for each mutant they reach."""
    import time
    usage = usage_of("gen")
    if "--" not in argv or argv.index("--") < 3:
        print(usage, file=sys.stderr)
        return 2
    cut = argv.index("--")
    work, targets_f, logdir, opts, py = argv[0], argv[1], argv[2], argv[3:cut], argv[cut + 1:]
    secs, until, children = 90, 0, 2
    while opts:
        if opts[0] == "--secs" and len(opts) > 1:
            secs = int(opts[1])
        elif opts[0] == "--until" and len(opts) > 1:
            until = int(opts[1])
        elif opts[0] == "--children" and len(opts) > 1:
            children = int(opts[1])
        else:
            print(usage, file=sys.stderr)
            return 2
        opts = opts[2:]
    if not py:
        print(usage, file=sys.stderr)
        return 2
    work = os.path.abspath(work)
    os.makedirs(logdir, exist_ok=True)
    pyproj = os.path.join(work, "pyproject.toml")
    try:
        with open(pyproj, "rb") as f:
            conf = tomllib.load(f).get("tool", {}).get("mutmut")
    except (OSError, tomllib.TOMLDecodeError) as e:
        print(f"GEN: FAILED, can't read {pyproj}: {e}")
        return 1
    if conf is None:
        print(f"GEN: FAILED, no [tool.mutmut] in {pyproj}")
        return 1
    targets = [t for t in lines_of(targets_f)]
    rels = [t[4:] if t.startswith("sut/") else t for t in targets]
    mu = mutants_py()
    # source_paths: each target's whole top package, or the file when it
    # sits in no package.
    srcs = []
    for r in rels:
        tp = mu.top_package(work, r)
        s = tp[1] if tp else r
        if s not in srcs:
            srcs.append(s)
    updates = {"source_paths": srcs}
    left_path = os.path.join(logdir, "left-out.tsv")
    # A rerun on a selection gen already narrowed keeps its test rows.
    left = read_left(left_path, {"gen"})
    sel = [str(a) for a in conf.get("pytest_add_cli_args_test_selection", [])]
    paths = [a for a in sel if not a.startswith("-")]
    if paths and all(os.path.exists(os.path.join(work, a)) for a in paths) and not any(
            a.startswith("harness") for a in paths):
        files = [t for a in paths for t in test_files(work, a)]
        drop = mu.render_tests(work, files, rels)
        if drop and len(drop) < len(files):
            updates["pytest_add_cli_args_test_selection"] = [f for f in files if f not in drop] + \
                [a for a in sel if a.startswith("-")]
            left = [l for l in left if l.split("\t")[1] != "test"]
            for t, mods in sorted(drop.items()):
                left.append(f"{t}\ttest\texercises only rendering ({', '.join(mods)}), left out of mutation runs")
                print(f"GEN: test selection leaves out {t}: it exercises only rendering ({', '.join(mods)})")
    # A doctest suite (testFramer-qkr). mutmut copies each docstring into
    # every mutant of its function, so mutants/ collected 687 doctests on
    # bond_pricing where the suite has 29. -k drops the copies and leaves the
    # suite's own ids. A run by mutant name drops the selection's options,
    # so --doctest-modules goes in pytest_add_cli_args.
    add = [str(a) for a in conf.get("pytest_add_cli_args", [])]
    cur = updates.get("pytest_add_cli_args_test_selection", sel)
    if "--doctest-modules" in cur or "--doctest-modules" in add:
        if "--doctest-modules" in cur:
            updates["pytest_add_cli_args_test_selection"] = [a for a in cur if a != "--doctest-modules"]
        if "--doctest-modules" not in add:
            add.append("--doctest-modules")
        if "-k" not in add:
            add += ["-k", "not __mutmut_"]
        updates["pytest_add_cli_args"] = add
        print("GEN: doctests: --doctest-modules and -k 'not __mutmut_' in pytest_add_cli_args, "
              "so each mutant runs the suite's doctests, never their copies")
    write_conf(pyproj, updates)
    print(f"GEN: source_paths {', '.join(srcs)}, so mutants/ holds every module the package imports")
    ok, rows = [], []
    log = os.path.join(logdir, "gen.log")
    me = os.path.abspath(__file__)
    for t, r in zip(targets, rels):
        src, out = os.path.join(work, r), os.path.join(work, "mutants", r)
        now = int(time.time())
        if not os.path.isfile(src):
            rows.append((t, "failed", 0, 0, "not in the copy"))
            continue
        cap = secs if not until else min(secs, until - now)
        if cap < 5:
            rows.append((t, "not-started", 0, 0, "out of time before its turn"))
            continue
        # A file mutmut only copied, with a newer mtime, reads as unmodified
        # and gets no mutants, so it goes before its turn.
        if not os.path.isfile(out + ".meta") and os.path.exists(out):
            os.remove(out)
        write_conf(pyproj, {"only_mutate": ok + [r]})
        with open(log, "a", encoding="utf-8") as f:
            f.write(f"== {t} cap {cap} s\n")
        rc, took = run_capped(py + [me, "_gen", str(children)], work, cap, log)
        n = meta_count(out + ".meta")
        if rc == 0 and n is not None:
            ok.append(r)
            rows.append((t, "ok", n, took, ""))
            print(f"GEN: {t} ok, {n} mutants in {took} s")
            continue
        if rc == "timeout":
            why = f"generation passed its {cap} s cap"
            st = "timeout"
        elif rc in (137, -9):
            line = oom_line()
            why = f"generation killed, exit {rc}" + (f", {line}" if line else ", I think out of memory")
            st = "killed"
        else:
            tail = [l for l in lines_of(log)[-5:] if l.strip()]
            why = f"generation failed, exit {rc}" + (f": {tail[-1][:160]}" if tail else "")
            st = "failed"
        for x in (out, out + ".meta", out + ".spans"):
            if os.path.exists(x):
                os.remove(x)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        shutil.copy2(src, out)
        rows.append((t, st, 0, took, why))
        left.append(f"{t}\tgen\tnot measured, {why}")
        print(f"GEN: {t} NOT MEASURED, {why}")
    write_conf(pyproj, {"only_mutate": ok or ["__framer_no_target__.py"]})
    with open(os.path.join(logdir, "gen.tsv"), "w", encoding="utf-8") as f:
        f.write("# file\tstatus\tmutants\tseconds\tnote\n")
        for row in rows:
            f.write("\t".join(str(c) for c in row) + "\n")
    for row in rows:
        if row[1] == "not-started":
            left.append(f"{row[0]}\tgen\tnot measured, {row[4]}")
        elif row[1] == "failed" and row[4] == "not in the copy":
            left.append(f"{row[0]}\tgen\tnot measured, {row[4]}")
    write_left(left_path, left)
    with open(os.path.join(logdir, "generated.txt"), "w", encoding="utf-8") as f:
        f.writelines(t + "\n" for t, r in zip(targets, rels) if r in ok)
    total = sum(row[2] for row in rows)
    print(f"GEN: {len(ok)} of {len(targets)} files generated, {total} mutants")
    return 0 if ok else 1


def cmd_gen_one(children):
    """Run under the tool's python, in the copy: mutmut 3's generation steps
    alone. `mutmut run 'pkg.none*'` goes on to run the tests for its stats,
    and the lane runs no test before the suite is free."""
    import mutmut.__main__ as m
    m.set_mutant_under_test("mutant_generation")
    m.config()
    # mutmut 3.8.1 writes to ./mutants, and 3.10 names it get_mutants_dir().
    os.makedirs(getattr(m, "get_mutants_dir", lambda: "mutants")(), exist_ok=True)
    m.copy_src_dir()
    m.copy_also_copy_files()
    m.setup_source_paths()
    m.store_lines_covered_by_tests()
    st = m.create_mutants(int(children))
    print(f"generated: {st.mutated} mutated, {st.ignored} ignored, {st.unmodified} unmodified")
    return 0


def cmd_args(work):
    with open(os.path.join(work, "pyproject.toml"), "rb") as f:
        conf = tomllib.load(f).get("tool", {}).get("mutmut", {})
    args = [str(a) for a in conf.get("pytest_add_cli_args_test_selection", [])] + \
        [str(a) for a in conf.get("pytest_add_cli_args", [])]
    print(" ".join(shlex.quote(a) for a in args))
    return 0


def outcome(tc):
    """pass, failed or skipped, and why. node:test runs a todo test and marks
    it skipped type="todo", with a failure beside it when it failed, so a
    todo with no failure ran and passed, as a held xfail does."""
    for ch in tc:
        if ch.tag in ("failure", "error"):
            return "failed", (ch.get("message") or (ch.text or "").strip()).split("\n")[0][:200]
    for ch in tc:
        if ch.tag == "skipped":
            kind = (ch.get("type", "") + " " + ch.get("message", "")[:5]).lower()
            if "xfail" in kind or ch.get("type") == "todo":
                return "pass", ""
            return "skipped", (ch.get("message") or "").split("\n")[0][:200]
    return "pass", ""


JS_TESTS = (".js", ".mjs", ".cjs", ".ts", ".mts", ".cts", ".jsx", ".tsx")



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

def matches(cl, name, path, test, file=""):
    """A JUnit case belongs to path and test, as trace.py matches them.

    node:test's JUnit gives classname the describe() name, or "test" at the
    top, and node 24 adds the test's file. So a JS test matches by its title
    and that file, or by its title alone when no file is given. In smoke run
    cc-smoke-2's replay the preflight read 36 of 36 tests as not run
    (testFramer-6w8.27)."""
    func = test.split("::")[-1]
    if not same_name(name, func):
        return False
    if path.endswith(JS_TESTS):
        f = file.replace("\\", "/")
        return not f or f == path or f.endswith("/" + path)
    mod = os.path.splitext(path)[0].replace("/", ".")
    stem = os.path.basename(os.path.splitext(path)[0])
    cls = "." + test.split("::")[0] if "::" in test else ""
    return cl in (mod + cls, stem + cls) or cl.endswith("." + stem + cls)


def layer_of(path):
    p = path.split("/")
    if p[0] == "harness" and len(p) > 2:
        return p[1]
    return p[0] if len(p) > 1 else "."


def read_blind(path):
    """(file, test, layer) rows of the BLIND_OUT split wrote."""
    out = []
    for line in lines_of(path):
        p = line.split("\t")
        if len(p) >= 2:
            out.append((p[0], p[1], p[2] if len(p) > 2 else layer_of(p[0])))
    return out


def blind_note(rows):
    """", 1 the mutation tool can't run (layer e2e)", or "" with none."""
    if not rows:
        return ""
    layers = sorted({r[2] for r in rows})
    return f", {len(rows)} the mutation tool can't run (layer{'s' if len(layers) > 1 else ''} {', '.join(layers)})"


def cmd_split(argv):
    usage = usage_of("split")
    tests_tsv, out, rest, exts = argv[0], argv[1], argv[2:], []
    while rest:
        if rest[0] == "--ext" and len(rest) > 1:
            exts += rest[1].split()
        else:
            print(usage, file=sys.stderr)
            return 2
        rest = rest[2:]
    if not exts:
        print(usage, file=sys.stderr)
        return 2
    blind = []
    for line in lines_of(tests_tsv):
        p = line.split("\t")
        if len(p) < 2:
            continue
        if p[0].endswith(tuple(exts)):
            print(f"{p[0]}\t{p[1]}")
        else:
            blind.append(f"{p[0]}\t{p[1]}\t{layer_of(p[0])}\n")
    with open(out + ".tmp", "w", encoding="utf-8") as f:
        f.writelines(blind)
    os.replace(out + ".tmp", out)
    return 0


def cmd_check(argv):
    tests_tsv, junit = argv[0], argv[1]
    skip, exts, blind, rest = set(), [], [], argv[2:]
    while rest:
        if rest[0] == "--skip" and len(rest) > 1:
            try:
                with open(rest[1], encoding="utf-8") as f:
                    skip |= {line.strip() for line in f if line.strip()}
            except OSError:
                pass
        elif rest[0] == "--ext" and len(rest) > 1:
            exts.append(rest[1])
        elif rest[0] == "--blind" and len(rest) > 1:
            blind = read_blind(rest[1])
        else:
            print(usage_of("check"), file=sys.stderr)
            return 2
        rest = rest[2:]
    want, left = [], 0
    with open(tests_tsv, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) < 2 or (exts and not p[0].endswith(tuple(exts))):
                continue
            if f"{p[0]}::{p[1]}" in skip:
                left += 1
                continue
            want.append((p[0], p[1]))
    try:
        cases = [(tc.get("classname", ""), tc.get("name", ""), *outcome(tc), tc.get("file", ""))
                 for tc in ET.parse(junit).iter("testcase")]
    except (OSError, ET.ParseError) as e:
        print(f"PREFLIGHT: FAILED, the preflight wrote no JUnit at {junit}: {e}")
        return 1
    bad = []
    for path, test in want:
        mine = [c for c in cases if matches(c[0], c[1], path, test, c[4])]
        tid = f"{path}::{test}"
        if not mine:
            bad.append(f"{tid}: didn't run, not in the JUnit, so it didn't collect or was deselected")
            continue
        for cl, name, oc, why, _ in mine:
            if oc != "pass":
                bad.append(f"{tid}: {oc}: {why or 'no message'}")
                break
    picks = (f", {left} left out as a pick" if left else "") + blind_note(blind)
    if bad:
        print(f"PREFLIGHT: FAILED, {len(bad)} of {len(want)} merged tests don't pass unmutated in the copy{picks}")
        for b in bad:
            print(f"  {b}")
        return 1
    print(f"PREFLIGHT: ok, {len(want)} of {len(want)} merged tests passed in the copy{picks}")
    return 0


def read_partial(inc):
    out = {}
    try:
        with open(os.path.join(inc, "partial.tsv"), encoding="utf-8") as f:
            for line in f:
                p = line.rstrip("\n").split("\t")
                if p and p[0]:
                    out[p[0]] = p[1] if len(p) > 1 else ""
    except OSError:
        pass
    return out


def write_partial(inc, rows):
    tmp = os.path.join(inc, "partial.tsv.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        for k, v in rows.items():
            f.write(f"{k}\t{v}\n")
    os.replace(tmp, os.path.join(inc, "partial.tsv"))


def lines_of(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [line.rstrip("\n") for line in f if line.strip()]
    except OSError:
        return []


def cmd_partial_fold(inc, run, ids):
    seed = set(lines_of(os.path.join(run, "deselect-seed.txt")))
    left = {}
    for line in lines_of(os.path.join(run, "ran-deselect.tsv")):
        p = line.split("\t")
        miss = [t for t in (p[1].split() if len(p) > 1 else []) if t not in seed]
        if miss:
            left[p[0]] = " ".join(miss)
        else:
            left.pop(p[0], None)
    rows = read_partial(inc)
    for line in lines_of(ids):
        p = line.split("\t")
        mid = p[0]
        if mid in left and not (len(p) > 3 and p[3] in DEAD):
            rows[mid] = left[mid]
        else:
            rows.pop(mid, None)
    write_partial(inc, rows)
    return 0


def cmd_partial_init(inc):
    if os.path.exists(os.path.join(inc, "partial.tsv")):
        return 0
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(inc)))))
    by_run = {}
    for line in lines_of(os.path.join(inc, "deselects.tsv")):
        p = line.split("\t")
        if len(p) >= 5 and p[2]:
            d = os.path.join(root, p[4]) if not os.path.isabs(p[4]) else p[4]
            by_run.setdefault(os.path.basename(d.rstrip("/")), []).append(p[2])
    rows = {}
    def started(d):
        m = re.match(r"run-(\d+)-", os.path.basename(d))
        return (int(m.group(1)) if m else 0, d)
    runs = sorted(glob.glob(os.path.join(inc, "run-*")), key=started)
    for d in runs:
        miss = " ".join(dict.fromkeys(by_run.get(os.path.basename(d), [])))
        for line in lines_of(os.path.join(d, "rows.tsv")):
            p = line.split("\t")
            mid = p[0]
            if miss and not (len(p) > 3 and p[3] in DEAD):
                rows[mid] = miss
            else:
                rows.pop(mid, None)
    write_partial(inc, rows)
    return 0


def main(argv):
    if len(argv) == 3 and argv[1] == "prep":
        return cmd_prep(argv[2])
    if len(argv) == 3 and argv[1] == "args":
        return cmd_args(argv[2])
    if len(argv) >= 4 and argv[1] == "check":
        return cmd_check(argv[2:])
    if len(argv) >= 4 and argv[1] == "split":
        return cmd_split(argv[2:])
    if len(argv) == 5 and argv[1] == "partial-fold":
        return cmd_partial_fold(*argv[2:])
    if len(argv) == 3 and argv[1] == "partial-init":
        return cmd_partial_init(argv[2])
    if len(argv) >= 2 and argv[1] == "gen":
        return cmd_gen(argv[2:])
    if len(argv) == 3 and argv[1] == "_gen":
        return cmd_gen_one(argv[2])
    print("\n".join(__doc__.split("\n")[2:10]), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
