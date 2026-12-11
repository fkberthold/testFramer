#!/usr/bin/env bats
# The mutmut bodies of list-mutants, mutate and apply-mutant
# (testFramer-2fw.2). They wrap the rig scripts the Python run bp-pc2 used,
# where the mutation pipeline held and three JS runs' improvised ones broke
# (handoffs/evidence-2026-12-11/inv-b-run-time-scripts.md).
#
# mutmut and pytest are stand-ins. A fake python puts a fake mutmut package
# and a fake pytest module first on PYTHONPATH and runs the host's python3,
# so mutprep.py's _gen and the preflight's own python code run for real.
# The fake mutmut keeps each file's exit codes in mutants/<path>.meta, as
# mutmut 3.8.1 does, and its status words are 3.8.1's.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  unset MUTMUT_PYTHON MUTMUT_VERSION MUTMUT_TEST_SELECTION MUTMUT_GEN_SECS MUTMUT_CHILDREN \
    MUTMUT_ENV MUTMUT_SUT_ENV_FLAGS MUTMUT_COPY JUNIT VERB_SCRIPT FRAMER_VERBS HARNESS_JUNIT \
    PYTEST_ADDOPTS PYTEST_PLUGINS FRAMER_MUTANTS MUTANT_UNDER_TEST FAKE_BASELINE FAKE_PREFAIL
  V="$BATS_TEST_DIRNAME"
  LM="$V/list-mutants/mutmut.sh" MT="$V/mutate/mutmut.sh" AM="$V/apply-mutant/mutmut.sh"
  D="$BATS_TEST_TMPDIR"
  R="$D/root" L="$D/root/.framer/logs/mutation" W="$D/root/.framer/logs/mutation/work"
  export ROOT="$R"

  # The working repo: sut/ committed, .framer/ ignored.
  git init -q -b main "$R"
  mkdir -p "$R/sut/qs" "$R/sut/tests" "$W"
  printf '.framer/\n' > "$R/.gitignore"
  : > "$R/sut/qs/__init__.py"
  cat > "$R/sut/qs/stats.py" <<'PY'
def sharpe(r, n):
    if r < n:
        return r
    return n


class Box:
    def fits(self, a, b):
        return a and b
PY
  printf 'def prep(r):\n    return r\n' > "$R/sut/qs/utils.py"
  printf 'from qs import stats\n\ndef test_sharpe():\n    assert stats.sharpe(1, 2) == 1\n' > "$R/sut/tests/test_stats.py"
  git -C "$R" add -A && git -C "$R" commit -qm base
  # The SUT's test env, which sut-env.sh loads for a run and the preflight.
  printf 'export FAKE_TESTENV=loaded\n' > "$R/.framer/test.env"

  # The mutation copy, as the lane's rsync makes it, with its config.
  cp -r "$R/sut/." "$W/"
  printf '[project]\nname = "qs"\n\n[tool.mutmut]\npytest_add_cli_args_test_selection = ["tests"]\n' > "$W/pyproject.toml"
  printf 'sut/qs/stats.py\n' > "$D/targets.txt"

  # mutmut's generated file for stats.py: the original and each mutant, renamed.
  mkdir -p "$D/gen/qs"
  cat > "$D/gen/qs/stats.py" <<'PY'
def x_sharpe__mutmut_orig(r, n):
    if r < n:
        return r
    return n


def x_sharpe__mutmut_1(r, n):
    if r <= n:
        return r
    return n


def x_sharpe__mutmut_2(r, n):
    if r < n:
        return None
    return n


class Box:
    def xǁBoxǁfits__mutmut_orig(self, a, b):
        return a and b

    def xǁBoxǁfits__mutmut_1(self, a, b):
        return a or b
PY
  fake_tools
  export MUTMUT_PYTHON="$D/bin/python-mm" FAKE_LOG="$D/calls" FAKE_GEN="$D/gen" FAKE_OUTCOMES="$D/outcomes"
  : > "$D/outcomes"
}

fake_tools() {
  mkdir -p "$D/bin" "$D/lib/mutmut" "$D/lib/mutmut-3.8.1.dist-info"
  : > "$D/lib/mutmut/__init__.py"
  printf 'Metadata-Version: 2.1\nName: mutmut\nVersion: 3.8.1\n' > "$D/lib/mutmut-3.8.1.dist-info/METADATA"
  cat > "$D/lib/mutmut/__main__.py" <<'PY'
import json, os, re, sys, tomllib

STATUS = {None: "not checked", 0: "survived", 1: "killed", 5: "no tests", 33: "no tests", 34: "skipped",
          35: "suspicious", 36: "timeout", 37: "caught by type check", 2: "check was interrupted by user",
          -9: "segfault"}


def conf():
    with open("pyproject.toml", "rb") as f:
        return tomllib.load(f)["tool"]["mutmut"]


def metas():
    for dp, ds, fs in os.walk("mutants"):
        ds.sort()
        for f in sorted(fs):
            if f.endswith(".py.meta"):
                yield os.path.join(dp, f)


# The steps mutprep.py's _gen calls. Only create_mutants does anything:
# it copies the canned file for the last only_mutate path.
def set_mutant_under_test(name):
    os.environ["MUTANT_UNDER_TEST"] = name


def config():
    pass


copy_src_dir = copy_also_copy_files = setup_source_paths = store_lines_covered_by_tests = config


class Stats:
    ignored = unmodified = 0


def create_mutants(children):
    rel = conf()["only_mutate"][-1]
    with open(os.path.join(os.environ["FAKE_GEN"], rel)) as f:
        text = f.read()
    dst = os.path.join("mutants", rel)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "w") as f:
        f.write(text)
    mod = rel[:-3].replace("/", ".")
    keys = {f"{mod}.{m.group(1)}__mutmut_{m.group(2)}": None
            for m in re.finditer(r"^\s*def ((?:x_|xǁ)\S*?)__mutmut_(\d+)\(", text, re.M)}
    with open(dst + ".meta", "w") as f:
        json.dump({"exit_code_by_key": keys}, f)
    st = Stats()
    st.mutated = len(keys)
    return st


def cli(argv):
    if argv[:3] == ["results", "--all", "true"]:
        for p in metas():
            for k, v in json.load(open(p))["exit_code_by_key"].items():
                print(f"    {k}: {STATUS[v]}")
        return 0
    if argv[:2] == ["run", "--max-children"]:
        names = argv[3:]
        base = os.environ.get("FAKE_BASELINE", "")
        if base == "clean":
            print("FAILED tests/test_stats.py::test_sharpe - AssertionError: boom")
            print("Failed to run clean test")
            return 1
        if base == "stats":
            print("ERROR tests/test_x.py - ModuleNotFoundError: No module named 'hypothesis'")
            print("failed to collect stats. runner returned 2")
            return 1
        if base == "crash":
            print("Traceback (most recent call last):")
            print("BadTestExecutionCommandsException: no")
            return 1
        codes = {}
        for line in open(os.environ["FAKE_OUTCOMES"]):
            if line.split():
                codes[line.split()[0]] = int(line.split()[1])
        for p in metas():
            d = json.load(open(p))
            for k in d["exit_code_by_key"]:
                if k in names:
                    d["exit_code_by_key"][k] = codes.get(k, 0)
            json.dump(d, open(p, "w"))
        print(f"ran {len(names)} mutants")
        return 0
    print(f"fake mutmut: unexpected {argv}", file=sys.stderr)
    return 99


if __name__ == "__main__":
    sys.exit(cli(sys.argv[1:]))
PY
  # pytest, for the preflight: it logs where it ran and writes JUnit.
  cat > "$D/lib/pytest.py" <<'PY'
import os, sys


def main(args):
    with open(os.environ["FAKE_LOG"], "a") as f:
        f.write("pytest\t%s\t%s\t%s\t%s\t%s\n" % (os.getcwd(), sys.path[0], os.environ.get("MUTANT_UNDER_TEST", ""),
                                               os.environ.get("FAKE_TESTENV", ""), " ".join(args)))
    junit = next(a.split("=", 1)[1] for a in args if a.startswith("--junitxml="))
    fail = os.environ.get("FAKE_PREFAIL", "")
    cases = '<testcase classname="tests.test_stats" name="test_sharpe"/>'
    if fail:
        cases += f'<testcase classname="tests.test_stats" name="{fail}"><failure message="AssertionError: boom"/></testcase>'
    with open(junit, "w") as f:
        f.write(f"<testsuites><testsuite>{cases}</testsuite></testsuites>\n")
    if fail:
        print(f"FAILED tests/test_stats.py::{fail} - AssertionError: boom")
        print("1 failed, 1 passed in 0.01s")
        return 1
    print("1 passed in 0.01s")
    return int(os.environ.get("FAKE_PYTEST_RC", "0"))
PY
  # The python with mutmut: logs each call, then runs the host's python3.
  cat > "$D/bin/python-mm" <<'SH'
#!/usr/bin/env bash
printf 'call\t%s\t%s\t%s\t%s\n' "$PWD" "${FRAMER_MUTANTS:-}" "${FAKE_TESTENV:-}" "$*" >> "$FAKE_LOG"
PYTHONPATH="${FAKE_LIB}${PYTHONPATH:+:$PYTHONPATH}" exec python3 "$@"
SH
  chmod +x "$D/bin/python-mm"
  export FAKE_LIB="$D/lib"
}

# The copy after list-mutants: mutants/ with stats.py's mutants, none run.
generated() {
  mkdir -p "$W/mutants/qs"
  cp "$D/gen/qs/stats.py" "$W/mutants/qs/stats.py"
  printf '{"exit_code_by_key": {"qs.stats.x_sharpe__mutmut_1": null, "qs.stats.x_sharpe__mutmut_2": null, "qs.stats.xǁBoxǁfits__mutmut_1": null}}' > "$W/mutants/qs/stats.py.meta"
}


# Each call the fake tools logged, as "<kind> <args>".
calls() { awk -F'\t' '{ print $1, $NF }' "$D/calls" 2>/dev/null; }

# How many logged calls match a pattern, 0 for none.
ncalls() { grep -c -e "$1" "$D/calls" 2>/dev/null; }

# Run a command with its stderr in $D/err, so `run` sees stdout alone.
stdout_of() { "$@" 2> "$D/err"; }

@test "list-mutants: catalogs every mutant of each generated target, from a stubbed generation" {
  run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ "$output" = "catalog: 3 mutants in 1 file, mutmut 3.8.1, $L/catalog.tsv" ]
  [ "$(cat "$L/catalog.tsv")" = "$(printf '%s\n' \
    $'qs.stats.x_sharpe__mutmut_1\tsut/qs/stats.py\t2\tboundary\t< -> <=' \
    $'qs.stats.x_sharpe__mutmut_2\tsut/qs/stats.py\t3\tnone\tr -> None' \
    $'qs.stats.xǁBoxǁfits__mutmut_1\tsut/qs/stats.py\t9\tlogic\tand -> or')" ]
  # mutprep.py gen wrote its files beside the catalog, and set the copy's config.
  [ "$(tail -n +2 "$L/gen.tsv" | cut -f1-3)" = $'sut/qs/stats.py\tok\t3' ]
  [ "$(cat "$L/generated.txt")" = sut/qs/stats.py ]
  [ "$(grep -c . "$L/all.txt")" -eq 3 ]
  grep -q '^only_mutate = \["qs/stats.py"\]$' "$W/pyproject.toml"
  grep -q '^source_paths = \["qs"\]$' "$W/pyproject.toml"
  # The python with mutmut ran from the copy: the version check, _gen and results.
  [ "$(cut -f2 "$D/calls" | sort -u)" = "$W" ]
  [ "$(ncalls $'\t-c import importlib.metadata')" = 1 ]
  [ "$(ncalls '/framer-recon/mutprep.py _gen 2$')" = 1 ]
  [ "$(ncalls $'\t-m mutmut results --all true$')" = 1 ]
  # No test runs, since recon's lanes may hold the suite.
  [ "$(ncalls 'mutmut run')" = 0 ]
}

@test "list-mutants: a target that didn't generate is named, and the rest still catalog" {
  printf 'sut/qs/utils.py\nsut/qs/stats.py\n' > "$D/targets.txt"
  run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 )) --out "$D/out"
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ "$output" = "catalog: 3 mutants in 1 file, mutmut 3.8.1, $D/out/catalog.tsv, 1 of 2 targets not measured, see gen.tsv" ]
  grep -qP '^sut/qs/utils.py\tfailed\t0\t' "$D/out/gen.tsv"
  [ ! -e "$L/catalog.tsv" ]
}

@test "list-mutants: nothing generated exits 2 with gen.tsv's notes, and writes no catalog" {
  printf 'sut/qs/utils.py\n' > "$D/targets.txt"
  run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 2 ]
  [[ $output == "not measured: no target generated (sut/qs/utils.py: generation failed, exit 1: FileNotFoundError: "*")" ]]
  [ ! -e "$L/catalog.tsv" ]
  # Out of time before any target's turn reads the same way, with its own note.
  printf 'sut/qs/stats.py\n' > "$D/targets.txt"
  run stdout_of bash "$LM" "$W" "$D/targets.txt" --until "$(date +%s)"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no target generated (sut/qs/stats.py: out of time before its turn)" ]
  # A copy with no [tool.mutmut], and no selection in list-mutants.env, gives gen's why.
  printf '[project]\nname = "qs"\n' > "$W/pyproject.toml"
  run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no target generated (no [tool.mutmut] in $W/pyproject.toml)" ]
  [ ! -e "$L/catalog.tsv" ]
}

@test "list-mutants: the tests lane's selection goes in [tool.mutmut], with the profile's timeouts in a new one" {
  printf '[project]\nname = "qs"\n' > "$W/pyproject.toml"
  MUTMUT_TEST_SELECTION='tests "-k not slow"' run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  python3 - "$W/pyproject.toml" <<'PY'
import sys, tomllib
c = tomllib.load(open(sys.argv[1], "rb"))
m = c["tool"]["mutmut"]
assert c["project"]["name"] == "qs", c
assert m["pytest_add_cli_args_test_selection"] == ["tests", "-k not slow"], m
assert m["timeout_multiplier"] == 3.0 and m["timeout_constant"] == 10.0, m
PY
  # An existing [tool.mutmut] keeps its other keys and takes the new selection.
  MUTMUT_TEST_SELECTION='tests/unit' run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  grep -q '^pytest_add_cli_args_test_selection = \["tests/unit"\]$' "$W/pyproject.toml"
  grep -q '^timeout_constant = 10.0$' "$W/pyproject.toml"
}

@test "list-mutants: a python without mutmut, or with another version than recorded, is not measured" {
  printf '#!/usr/bin/env bash\nexec python3 "$@"\n' > "$D/bin/plain-python"
  chmod +x "$D/bin/plain-python"
  MUTMUT_PYTHON="$D/bin/plain-python" run bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: $D/bin/plain-python has no mutmut" ]
  MUTMUT_VERSION=3.10.0 run bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: $D/bin/python-mm has mutmut 3.8.1, and list-mutants.env records 3.10.0" ]
  # With no MUTMUT_PYTHON it's the copy's venv, which this copy lacks.
  MUTMUT_PYTHON='' run bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 2 ]
  [[ $output == "not measured: no python with mutmut: $W/.venv/bin/python is missing"* ]]
  [ "$(ncalls '_gen')" = 0 ]
}

@test "list-mutants: a test that runs the SUT as a process gets mutsub's hook, loaded for gen and the listing" {
  printf 'import subprocess\n\ndef test_cli():\n    subprocess.run(["qs"])\n' > "$R/sut/tests/test_cli.py"
  git -C "$R" add -A && git -C "$R" commit -qm cli
  run stdout_of bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ -f "$L/mutsub.env" ]
  grep -q '^SUBPROCESS: sut/tests/test_cli.py:4:' "$L/mutsub.log"
  # FRAMER_MUTANTS comes from mutsub.env, so both calls had it.
  [ "$(ncalls "$(printf 'call\t%s\t%s/mutants\t\t.*mutprep.py _gen' "$W" "$W")")" = 1 ]
  [ "$(ncalls "$(printf 'call\t%s\t%s/mutants\t\t-m mutmut results' "$W" "$W")")" = 1 ]
}

@test "mutate: a run prints id TAB status for each id asked, from the copy with the SUT's env and mutsub.env" {
  generated
  printf 'FRAMER_MUTANTS=%s/mutants\n' "$W" > "$L/mutsub.env"
  printf 'qs.stats.x_sharpe__mutmut_1 1\nqs.stats.x_sharpe__mutmut_2 33\n' > "$D/outcomes"
  MUTMUT_CHILDREN=3 run stdout_of bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1 qs.stats.x_sharpe__mutmut_2 'qs.stats.xǁBoxǁfits__mutmut_9'
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  # stdout has the statuses alone, and the tool's output went to stderr.
  [ "$output" = "$(printf '%s\n' $'qs.stats.x_sharpe__mutmut_1\tkilled' $'qs.stats.x_sharpe__mutmut_2\tno-tests' $'qs.stats.xǁBoxǁfits__mutmut_9\tnot-checked')" ]
  grep -q '^ran 3 mutants$' "$D/err"
  [ "$(grep $'\t-m mutmut run ' "$D/calls")" = "$(printf 'call\t%s\t%s/mutants\tloaded\t-m mutmut run --max-children 3 qs.stats.x_sharpe__mutmut_1 qs.stats.x_sharpe__mutmut_2 qs.stats.xǁBoxǁfits__mutmut_9' "$W" "$W")" ]
  # The mutant not asked for didn't run.
  python3 -c 'import json, sys; d = json.load(open(sys.argv[1]))["exit_code_by_key"]; assert d["qs.stats.xǁBoxǁfits__mutmut_1"] is None, d' "$W/mutants/qs/stats.py.meta"
}

@test "mutate: --results prints the stored statuses and runs nothing" {
  generated
  printf 'qs.stats.x_sharpe__mutmut_1 1\n' > "$D/outcomes"
  bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1 > /dev/null 2>&1
  : > "$D/calls"
  run stdout_of bash "$MT" "$W" --results
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ "$output" = "$(printf '%s\n' $'qs.stats.x_sharpe__mutmut_1\tkilled' $'qs.stats.x_sharpe__mutmut_2\tnot-checked' $'qs.stats.xǁBoxǁfits__mutmut_1\tnot-checked')" ]
  run stdout_of bash "$MT" "$W" --results qs.stats.x_sharpe__mutmut_1
  [ "$output" = $'qs.stats.x_sharpe__mutmut_1\tkilled' ]
  [ "$(calls | sort -u)" = "call -m mutmut results --all true" ]
}

@test "mutate: every mutmut 3.8.1 status reads as mutants.sh rows reads it" {
  generated
  # One mutant a status, by the exit codes mutmut 3.8.1 keeps (mutmut/stats.py).
  python3 -c '
import json, sys
codes = [None, 0, 1, 33, 34, 35, 36, 37, 2, -9]
json.dump({"exit_code_by_key": {f"qs.stats.x_f{i}__mutmut_1": c for i, c in enumerate(codes)}}, open(sys.argv[1], "w"))
' "$W/mutants/qs/stats.py.meta"
  run stdout_of bash "$MT" "$W" --results
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ "$(cut -f2 <<< "$output" | sort | paste -sd' ')" = "caught-by-type-check check-was-interrupted-by-user killed no-tests not-checked segfault skipped survived suspicious timeout" ]
  # rows gives each the same word, and drops not-checked as it always has.
  cut -f1 <<< "$output" | awk -v OFS='\t' '{ print $1, "sut/qs/stats.py", 1, "k", "c" }' > "$D/catalog.tsv"
  cut -f1 <<< "$output" > "$D/ran.txt"
  (cd "$W" && PYTHONPATH="$D/lib" python3 -m mutmut results --all true) |
    bash "$V/../framer-recon/mutants.sh" rows "$D/catalog.tsv" "$D/ran.txt" | cut -f1,4 > "$D/rows.tsv"
  [ "$(cat "$D/rows.tsv")" = "$(grep -v $'\tnot-checked$' <<< "$output")" ]
}

@test "mutate: a failed clean run exits 3 with the failing tests, and prints no status" {
  generated
  FAKE_BASELINE=clean run stdout_of bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1
  [ "$status" -eq 3 ]
  [ "$output" = "$(printf '%s\n' $'baseline\tfail' 'FAILED tests/test_stats.py::test_sharpe - AssertionError: boom')" ]
  # The tool's own output, which deselect-loop.sh and mutbatch.sh read, is on stderr.
  grep -q '^Failed to run clean test$' "$D/err"
  FAKE_BASELINE=stats run stdout_of bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1
  [ "$status" -eq 3 ]
  [ "${lines[1]}" = "ERROR tests/test_x.py - ModuleNotFoundError: No module named 'hypothesis'" ]
  # Any other failure is not measured, with the tool's why.
  FAKE_BASELINE=crash run stdout_of bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: mutmut run failed, exit 1: BadTestExecutionCommandsException: no" ]
}

@test "mutate: --preflight runs the selected tests once in mutants/, unmutated, and writes JUnit to \$JUNIT" {
  generated
  JUNIT="$D/pre.xml" run stdout_of bash "$MT" "$W" --preflight
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ "$output" = $'preflight\tpass' ]
  grep -q 'name="test_sharpe"' "$D/pre.xml"
  # In mutants/, first on sys.path, no mutant live, the SUT's test env loaded,
  # with pf_default's flags and mutprep.py's args for the selection.
  m=$(cd "$W/mutants" && pwd -P)
  [ "$(grep '^pytest' "$D/calls")" = "$(printf 'pytest\t%s\t%s\tframer_preflight\tloaded\t--rootdir=. -q -p no:cacheprovider tests --junitxml=%s' "$m" "$m" "$D/pre.xml")" ]
  [ "$(ncalls 'mutmut run')" = 0 ]
  # A failing test exits 3 and names it, and its JUnit is still written.
  FAKE_PREFAIL=test_window JUNIT="$D/pre.xml" run stdout_of bash "$MT" "$W" --preflight
  [ "$status" -eq 3 ]
  [ "$output" = "$(printf '%s\n' $'preflight\tfail' 'FAILED tests/test_stats.py::test_window - AssertionError: boom')" ]
  grep -q 'name="test_window"><failure' "$D/pre.xml"
  # No test collected proves nothing.
  FAKE_PYTEST_RC=5 run stdout_of bash "$MT" "$W" --preflight
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: the copy's selection collected no test" ]
}

@test "mutate: --tests must match what the copy's [tool.mutmut] selects" {
  generated
  run bash "$MT" "$W" --tests harness --results
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: --tests harness, but the copy's [tool.mutmut] selects the SUT's tests: tests" ]
  sed -i 's|^pytest_add_cli_args_test_selection = .*|pytest_add_cli_args_test_selection = ["harness/unit", "harness/e2e", "--import-mode=importlib"]|' "$W/pyproject.toml"
  run bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: --tests sut, but the copy's [tool.mutmut] selects the harness: harness/unit harness/e2e --import-mode=importlib" ]
  run stdout_of bash "$MT" "$W" --tests harness --results
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  sed -i 's|^pytest_add_cli_args_test_selection = .*|pytest_add_cli_args_test_selection = ["harness/unit", "tests"]|' "$W/pyproject.toml"
  run bash "$MT" "$W" --tests harness --preflight
  [ "$status" -eq 2 ]
  [[ $output == "not measured: the copy's [tool.mutmut] selects harness and SUT tests together: "* ]]
  [ "$(ncalls 'mutmut run')" = 0 ]
  [ "$(ncalls '^pytest')" = 0 ]
}

# Run 11's kill check put Message.__init__'s mutants into Timing.__init__,
# since mutmut 3.8.1's apply takes the first method with the name
# (testFramer-own.209).
apply_fixture() {
  T="$D/tree"
  git clone -q "$R" "$T"
  cat > "$T/sut/qs/stats.py" <<'PY'
class Timing:
    def __init__(self, offset):
        self.offset = offset


class Message:
    def __init__(self, n):
        self.n = n
PY
  git -C "$T" commit -qam two
  mkdir -p "$W/mutants/qs"
  cat > "$W/mutants/qs/stats.py" <<'PY'
class Timing:
    def xǁTimingǁ__init____mutmut_orig(self, offset):
        self.offset = offset


class Message:
    def xǁMessageǁ__init____mutmut_orig(self, n):
        self.n = n

    def xǁMessageǁ__init____mutmut_1(self, n):
        self.n = None

    def xǁMessageǁ__init____mutmut_2(self, n):
        self.n = n
PY
}

@test "apply-mutant: puts the mutant in the function its id names, and nowhere else" {
  apply_fixture
  run bash "$AM" 'qs.stats.xǁMessageǁ__init____mutmut_1' sut/qs/stats.py "$T"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "applied qs.stats.xǁMessageǁ__init____mutmut_1 to sut/qs/stats.py in $T" ]
  [ "$(git -C "$T" diff -U0 | grep '^[-+] ')" = "$(printf '%s\n' '-        self.n = n' '+        self.n = None')" ]
  grep -qx '        self.offset = offset' "$T/sut/qs/stats.py"
}

@test "apply-mutant: refuses an id with no function, a mutant that changes nothing, or another tool's id, and leaves the file" {
  apply_fixture
  cp "$T/sut/qs/stats.py" "$D/before.py"
  run bash "$AM" 'qs.stats.xǁBoxǁfits__mutmut_1' sut/qs/stats.py "$T"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: can't apply qs.stats.xǁBoxǁfits__mutmut_1: no Box.fits in the source" ]
  run bash "$AM" 'qs.stats.xǁMessageǁ__init____mutmut_2' sut/qs/stats.py "$T"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: can't apply qs.stats.xǁMessageǁ__init____mutmut_2: Message.__init__ is unchanged, so the mutant never went in" ]
  run bash "$AM" 'sut/qs/stats.py#1:3:logic:0' sut/qs/stats.py "$T"
  [ "$status" -eq 2 ]
  [[ $output == "not measured: can't apply "*"isn't a mutmut id" ]]
  run bash "$AM" 'qs.stats.xǁMessageǁ__init____mutmut_1' sut/qs/nope.py "$T"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no sut/qs/nope.py in $T" ]
  cmp "$D/before.py" "$T/sut/qs/stats.py"
  # MUTMUT_COPY names another copy, here one with no mutants/.
  MUTMUT_COPY="$D/elsewhere" run bash "$AM" 'qs.stats.xǁMessageǁ__init____mutmut_1' sut/qs/stats.py "$T"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no mutmut file for sut/qs/stats.py at $D/elsewhere/mutants/qs/stats.py" ]
  cmp "$D/before.py" "$T/sut/qs/stats.py"
}

@test "nothing is written under sut/: every verb refuses it, and a full pass leaves it clean" {
  generated
  # sut/ itself as the copy, the output folder or the tree.
  run bash "$LM" "$R/sut" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: the copy $R/sut is in the working repo's sut/, and a verb never changes sut/" ]
  run bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 )) --out "$R/sut/x"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: the output folder $R/sut/x is in the working repo's sut/, and a verb never changes sut/" ]
  run bash "$MT" "$R/sut/" --results
  [ "$status" -eq 2 ]
  [[ $output == "not measured: the copy $R/sut is in the working repo's sut/"* ]]
  run bash "$AM" 'qs.stats.x_sharpe__mutmut_1' sut/qs/stats.py "$R"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: the file $R/sut/qs/stats.py is in the working repo's sut/, and a verb never changes sut/" ]
  # A whole pass in the copy and in a tree.
  bash "$LM" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 )) > /dev/null 2>&1
  bash "$MT" "$W" --preflight > /dev/null 2>&1
  bash "$MT" "$W" qs.stats.x_sharpe__mutmut_1 > /dev/null 2>&1
  git clone -q "$R" "$D/tree"
  run bash "$AM" qs.stats.x_sharpe__mutmut_1 sut/qs/stats.py "$D/tree"
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$R" status --porcelain --untracked-files=all --ignored sut/)" ]
}

@test "shipped: verbs.sh ship writes wrappers that run these bodies with the repo's .env, and each proof passes" {
  SD="$R/.framer/scripts"
  export FRAMER_VERBS="$V"
  for v in list-mutants mutate apply-mutant; do
    bash "$V/verbs.sh" ship "$v" mutmut "$SD" > /dev/null
    grep -q "^# body: shipped $v/mutmut.sh$" "$SD/$v"
  done
  unset MUTMUT_PYTHON ROOT
  printf 'MUTMUT_PYTHON=%s\nMUTMUT_VERSION=3.8.1\n' "$D/bin/python-mm" | tee "$SD/list-mutants.env" > "$SD/mutate.env"
  printf '%s\n' "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 )) --out "$D/proof" > "$SD/list-mutants.proof"
  run "$SD/list-mutants" --self-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "proof: pass 3 mutants" ]
  # ROOT comes from the wrapper's place, so the default --out is the lane's folder.
  run stdout_of "$SD/list-mutants" "$W" "$D/targets.txt" --until $(( $(date +%s) + 300 ))
  [ "$status" -eq 0 ] || { cat "$D/err"; false; }
  [ -s "$L/catalog.tsv" ]
  printf '%s\n' "$W" "$(head -n 1 "$L/catalog.tsv" | cut -f1)" > "$SD/mutate.proof"
  run "$SD/mutate" --self-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "proof: pass 1 statuses" ]
  git clone -q "$R" "$D/tree"
  printf '%s\n' "$(head -n 1 "$L/catalog.tsv" | cut -f1)" sut/qs/stats.py "$D/tree" > "$SD/apply-mutant.proof"
  run "$SD/apply-mutant" --self-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "proof: pass qs.stats.x_sharpe__mutmut_1 changed sut/qs/stats.py, restored" ]
  git -C "$D/tree" diff --quiet
}

@test "each body opens with its header: the verb and tool, one env line a setting, and its proof" {
  for v in list-mutants mutate apply-mutant; do
    b="$V/$v/mutmut.sh"
    [ "$(sed -n 2p "$b")" = "# framer verb body: $v on mutmut" ]
    [ "$(sed -n '3,/^# proof: /p' "$b" | grep -cvE '^# (env|proof): ')" = 0 ]
    grep -qE '^# proof: .+' "$b"
    # Every setting the body reads is on an env line, and no other. The
    # shared mm_python and mm_version read the python and the version.
    used=$(grep -v '^# env: ' "$b" | grep -oE '\$\{?MUTMUT_[A-Z_]+' | tr -d '${' | sort -u)
    if grep -q '^  mm_python$' "$b"; then used=$(printf '%s\nMUTMUT_PYTHON\nMUTMUT_VERSION\n' "$used" | sed '/^$/d' | sort -u); fi
    listed=$(sed -n 's/^# env: \(MUTMUT_[A-Z_]*\)=.*/\1/p' "$b" | sort -u)
    [ "$listed" = "$used" ] || { echo "$v: listed $listed, used $used"; false; }
  done
}
