#!/usr/bin/env bats
# mutprep.py readies recon's per-merge mutation copy and proves it runs the
# merged harness before any mutant does (testFramer-own.204). In run 11 the
# copy couldn't run the harness three ways: two test_pattern.py files clashed
# without --import-mode=importlib, mutants/ lacked the package's whatsapp.html,
# and the copy's venv had no pip. Jobs at merges 10 and 11 ran 1,649 mutants
# without the Android export test.

setup() {
  MP="$BATS_TEST_DIRNAME/mutprep.py"
  D="$BATS_TEST_TMPDIR"
  W="$D/work"
  mkdir -p "$W/pkg/templates" "$W/pkg/sub" "$W/mutants/pkg/sub" "$W/harness/unit" "$W/harness/e2e"
  touch "$W/pkg/__init__.py" "$W/pkg/sub/__init__.py"
  printf 'def a():\n    return 1\n' > "$W/pkg/a.py"
  printf 'def b():\n    return 2\n' > "$W/pkg/sub/b.py"
  echo '<html>{{ x }}</html>' > "$W/pkg/templates/page.html"
  echo '{"k": 1}' > "$W/pkg/sub/data.json"
  mkdir -p "$W/pkg/__pycache__" && touch "$W/pkg/__pycache__/a.cpython-313.pyc"
  printf 'MUTATED\n' > "$W/mutants/pkg/a.py"
  cat > "$W/pyproject.toml" <<'EOF'
[project]
name = "pkg"

[tool.setuptools.package-data]
pkg = ["templates/*.html"]

[tool.mutmut]
source_paths = [
  "pkg/a.py",
  "pkg/sub/b.py",
]
pytest_add_cli_args_test_selection = ["harness", "--import-mode=importlib"]
also_copy = ["scripts", "harness"]
timeout_multiplier = 3.0

[tool.other]
x = 1
EOF
}

toml() { python3 -c 'import sys, tomllib, json; print(json.dumps(tomllib.load(open(sys.argv[1], "rb"))["tool"]["mutmut"].get(sys.argv[2])))' "$W/pyproject.toml" "$1"; }

@test "prep: puts the selection's import mode in pytest_add_cli_args, so a run by mutant name gets it too" {
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  [ "$(toml pytest_add_cli_args)" = '["--import-mode=importlib"]' ]
  [ "$(toml pytest_add_cli_args_test_selection)" = '["harness", "--import-mode=importlib"]' ]
  [[ $output == *"PREP: pytest_add_cli_args gets --import-mode=importlib"* ]]
  # The rest of the file is untouched.
  grep -q '^timeout_multiplier = 3.0$' "$W/pyproject.toml"
  grep -q '^\[tool.other\]$' "$W/pyproject.toml"
}

@test "prep: two harness files with one basename get importlib even when the selection has no import mode" {
  sed -i 's/^pytest_add_cli_args_test_selection = .*/pytest_add_cli_args_test_selection = ["harness"]/' "$W/pyproject.toml"
  touch "$W/harness/unit/test_pattern.py" "$W/harness/e2e/test_pattern.py"
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  [ "$(toml pytest_add_cli_args)" = '["--import-mode=importlib"]' ]
}

@test "prep: an import mode the config already sets stays" {
  sed -i 's/^also_copy = .*/&\npytest_add_cli_args = ["--import-mode=prepend", "-x"]/' "$W/pyproject.toml"
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  [ "$(toml pytest_add_cli_args)" = '["--import-mode=prepend", "-x"]' ]
}

@test "prep: copies the package's data files into mutants/ and lists each in also_copy, never a .py or a cache" {
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  [ "$(toml also_copy)" = '["scripts", "harness", "pkg/sub/data.json", "pkg/templates/page.html"]' ]
  cmp "$W/pkg/templates/page.html" "$W/mutants/pkg/templates/page.html"
  cmp "$W/pkg/sub/data.json" "$W/mutants/pkg/sub/data.json"
  # The mutated source stays mutated.
  [ "$(cat "$W/mutants/pkg/a.py")" = MUTATED ]
  [ ! -e "$W/mutants/pkg/__pycache__" ]
  [[ $output == *"PREP: also_copy gets 2 package data files: pkg/sub/data.json, pkg/templates/page.html"* ]]
  # A second prep changes nothing.
  cp "$W/pyproject.toml" "$D/p1"
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  cmp "$W/pyproject.toml" "$D/p1"
  [[ $output == *"PREP: the copy's config needs no change"* ]]
}

@test "prep: a config with no [tool.mutmut] is left alone" {
  printf '[project]\nname = "x"\n' > "$W/pyproject.toml"
  cp "$W/pyproject.toml" "$D/p0"
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  cmp "$W/pyproject.toml" "$D/p0"
  [[ $output == *"PREP: no [tool.mutmut] in"* ]]
}

@test "args: prints the selection and the added args, quoted for bash" {
  python3 "$MP" prep "$W" > /dev/null
  run python3 "$MP" args "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "harness --import-mode=importlib --import-mode=importlib" ]
}

# check reads the preflight's JUnit against the merged tests.
junit() {
  { echo '<testsuites><testsuite>'; cat; echo '</testsuite></testsuites>'; } > "$D/pre.xml"
}

@test "check: every merged test passed unmutated, an xfail counts, a pick is left out" {
  printf 'harness/unit/test_a.py\ttest_a1\nharness/unit/test_a.py\ttest_a2\nharness/e2e/test_x.py\tTestX::test_y\nharness/unit/test_p.py\ttest_p\n' > "$D/tests.tsv"
  printf 'harness/unit/test_p.py::test_p\n' > "$D/deselect.txt"
  junit <<'EOF'
<testcase classname="harness.unit.test_a" name="test_a1"/>
<testcase classname="harness.unit.test_a" name="test_a2[1]"/>
<testcase classname="harness.unit.test_a" name="test_a2[2]"><skipped type="pytest.xfail" message="known bug"/></testcase>
<testcase classname="harness.e2e.test_x.TestX" name="test_y"/>
EOF
  run python3 "$MP" check "$D/tests.tsv" "$D/pre.xml" --skip "$D/deselect.txt"
  [ "$status" -eq 0 ]
  [ "$output" = "PREFLIGHT: ok, 3 of 3 merged tests passed in the copy, 1 left out as a pick" ]
}

@test "check: a failing test and one that didn't collect fail it, each named with its reason" {
  printf 'harness/unit/test_a.py\ttest_a1\nharness/e2e/test_export.py\ttest_export\nharness/e2e/test_gone.py\ttest_gone\n' > "$D/tests.tsv"
  junit <<'EOF'
<testcase classname="harness.unit.test_a" name="test_a1"/>
<testcase classname="harness.e2e.test_export" name="test_export"><failure message="jinja2.exceptions.TemplateNotFound: whatsapp.html">long trace</failure></testcase>
EOF
  run python3 "$MP" check "$D/tests.tsv" "$D/pre.xml"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "PREFLIGHT: FAILED, 2 of 3 merged tests don't pass unmutated in the copy" ]
  [[ $output == *"harness/e2e/test_export.py::test_export: failed: jinja2.exceptions.TemplateNotFound: whatsapp.html"* ]]
  [[ $output == *"harness/e2e/test_gone.py::test_gone: didn't run, not in the JUnit, so it didn't collect or was deselected"* ]]
}

@test "check: a skip fails it, since a skipped test proves nothing, and a missing JUnit fails it" {
  printf 'harness/unit/test_a.py\ttest_a1\n' > "$D/tests.tsv"
  junit <<'EOF'
<testcase classname="harness.unit.test_a" name="test_a1"><skipped message="no fixture"/></testcase>
EOF
  run python3 "$MP" check "$D/tests.tsv" "$D/pre.xml"
  [ "$status" -eq 1 ]
  [[ $output == *"harness/unit/test_a.py::test_a1: skipped: no fixture"* ]]
  run python3 "$MP" check "$D/tests.tsv" "$D/none.xml"
  [ "$status" -eq 1 ]
  [[ $output == *"PREFLIGHT: FAILED, the preflight wrote no JUnit"* ]]
}

# testFramer-6w8.27: node:test's JUnit names a test by its title, with the
# describe() name or "test" as its classname, and node 24 adds its file. In
# smoke run cc-smoke-2's replay the preflight read 36 of 36 tests as not run.
@test "check: a node:test case matches by its title and file, or its title alone with no file, and another file's same title doesn't" {
  printf 'harness/component/po-test.js\tshould parse a header\nharness/component/mo-test.js\tshould parse a header\nharness/e2e/round-test.mjs\tround trips\n' > "$D/tests.tsv"
  junit <<'EOF'
<testcase name="should parse a header" classname="PO parser" file="/w/.framer/logs/mutation/inc/work/harness/component/po-test.js"/>
<testcase name="should parse a header" classname="MO parser" file="/w/.framer/logs/mutation/inc/work/harness/component/mo-test.js"><failure message="expected 2"/></testcase>
<testcase name="round trips" classname="test"/>
EOF
  run python3 "$MP" check "$D/tests.tsv" "$D/pre.xml"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "PREFLIGHT: FAILED, 1 of 3 merged tests don't pass unmutated in the copy" ]
  [ "${lines[1]}" = "  harness/component/mo-test.js::should parse a header: failed: expected 2" ]
}

# The same replay's last miss: a strict expected failure under node:test's
# todo, which runs it, read as skipped (testFramer-6w8.27).
@test "check: a node:test todo case ran, so it passes, and one with a failure beside it fails" {
  printf 'harness/component/mo-test.js	skips a bad entry
harness/component/mo-test.js	counts N
' > "$D/tests.tsv"
  junit <<'EOF'
<testcase name="skips a bad entry" classname="MO" file="/w/harness/component/mo-test.js"><skipped type="todo" message="doc-1 real bug: sut/lib/mo.js:49"/></testcase>
<testcase name="counts N" classname="MO" file="/w/harness/component/mo-test.js"><skipped type="todo" message="doc-2 real bug: sut/lib/mo.js:50"/><failure message="expected failure passed"/></testcase>
EOF
  run python3 "$MP" check "$D/tests.tsv" "$D/pre.xml"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "PREFLIGHT: FAILED, 1 of 2 merged tests don't pass unmutated in the copy" ]
  [ "${lines[1]}" = "  harness/component/mo-test.js::counts N: failed: expected failure passed" ]
}

@test "check: --ext keeps only the tests the tool runs" {
  printf 'harness/unit/test_a.py\ttest_a1\nharness/api/smoke.hurl\tget-health\n' > "$D/tests.tsv"
  junit <<'EOF'
<testcase classname="harness.unit.test_a" name="test_a1"/>
EOF
  run python3 "$MP" check "$D/tests.tsv" "$D/pre.xml" --ext .py
  [ "$status" -eq 0 ]
  [[ $output == *"1 of 1 merged tests passed"* ]]
}

# Run auto-scala-1: the Stryker4s copy runs sbt alone, so a hurl e2e test
# never reaches its JUnit, and every job from merge 5 on failed its
# preflight (testFramer-own.227).
@test "split: keeps the tests the tool runs and names the rest by layer" {
  printf 'sut/test/org/x/framer/TaskSpec.scala\tPUT stores Fixed\nharness/e2e/fixflow.hurl\tfixflow.hurl\nharness/api/Api.java\tgets\nharness/cli/smoke.bats\truns\n' > "$D/tests.tsv"
  run python3 "$MP" split "$D/tests.tsv" "$D/blind.tsv" --ext '.scala .java'
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'sut/test/org/x/framer/TaskSpec.scala\tPUT stores Fixed\nharness/api/Api.java\tgets')" ]
  [ "$(cat "$D/blind.tsv")" = "$(printf 'harness/e2e/fixflow.hurl\tfixflow.hurl\te2e\nharness/cli/smoke.bats\truns\tcli')" ]
}

@test "split: every test runnable leaves an empty blind file, and no --ext is a usage error" {
  printf 'harness/unit/test_a.py\ttest_a1\n' > "$D/tests.tsv"
  echo stale > "$D/blind.tsv"
  run python3 "$MP" split "$D/tests.tsv" "$D/blind.tsv" --ext .py
  [ "$status" -eq 0 ]
  [ ! -s "$D/blind.tsv" ]
  run python3 "$MP" split "$D/tests.tsv" "$D/blind.tsv"
  [ "$status" -eq 2 ]
}

@test "check: --blind counts the tests the tool can't run, with their layers, and they don't fail it" {
  printf 'sut/test/org/x/TaskSpec.scala\tstores Fixed\n' > "$D/run.tsv"
  printf 'harness/e2e/fixflow.hurl\tfixflow.hurl\te2e\n' > "$D/blind.tsv"
  junit <<'EOF'
<testcase classname="org.x.TaskSpec" name="stores Fixed"/>
EOF
  run python3 "$MP" check "$D/run.tsv" "$D/pre.xml" --blind "$D/blind.tsv"
  [ "$status" -eq 0 ]
  [ "$output" = "PREFLIGHT: ok, 1 of 1 merged tests passed in the copy, 1 the mutation tool can't run (layer e2e)" ]
}

# Run 12's selection named harness/unit and harness/component. The e2e
# layer's tests didn't collect until an agent added it, and a copy whose
# selection named a layer not yet there failed on "file or directory not found".
@test "prep: a selection of harness layers follows the layers that hold tests, and keeps its flags" {
  sed -i 's|^pytest_add_cli_args_test_selection = .*|pytest_add_cli_args_test_selection = ["harness/unit", "harness/component", "--import-mode=importlib"]|' "$W/pyproject.toml"
  touch "$W/harness/unit/test_a.py" "$W/harness/e2e/test_b.py"
  mkdir -p "$W/harness/support/x" && touch "$W/harness/support/x/test_helper_like.py"
  run python3 "$MP" prep "$W"
  [ "$status" -eq 0 ]
  [ "$(toml pytest_add_cli_args_test_selection)" = '["harness/e2e", "harness/unit", "--import-mode=importlib"]' ]
  [[ $output == *"PREP: pytest_add_cli_args_test_selection gets the layers that hold tests now: harness/e2e, harness/unit"* ]]
  # A second prep has nothing to change there.
  run python3 "$MP" prep "$W"
  [[ $output != *"test_selection gets"* ]]
}

@test "prep: a selection of the whole harness, or of other paths, is left alone" {
  touch "$W/harness/unit/test_a.py"
  run python3 "$MP" prep "$W"
  [ "$(toml pytest_add_cli_args_test_selection)" = '["harness", "--import-mode=importlib"]' ]
  sed -i 's|^pytest_add_cli_args_test_selection = .*|pytest_add_cli_args_test_selection = ["tests", "harness/unit"]|' "$W/pyproject.toml"
  run python3 "$MP" prep "$W"
  [ "$(toml pytest_add_cli_args_test_selection)" = '["tests", "harness/unit"]' ]
}

# Run demo-qs-1's copy named only the two target files in source_paths, so
# the baseline failed on quantstats._compat. mutmut generated every target
# in one call, and reports.py's 6 minutes took the lane (testFramer-own.245).
# Its selection ran the plot and report tests for each mutant (own.248).
gen_work() {
  W="$D/gen"
  mkdir -p "$W/qs" "$W/tests" "$W/logs"
  printf 'from . import plots, stats\n' > "$W/qs/__init__.py"
  printf 'def helper():\n    return 1\n' > "$W/qs/_compat.py"
  printf 'from ._compat import helper\ndef sharpe(r):\n    return r\n' > "$W/qs/stats.py"
  printf 'def slow(r):\n    return r\n' > "$W/qs/slow.py"
  printf 'def prep(r):\n    return r\n' > "$W/qs/utils.py"
  printf 'import matplotlib\n' > "$W/qs/plots.py"
  printf 'from qs import stats\n' > "$W/tests/test_stats.py"
  printf 'from qs import plots\n' > "$W/tests/test_plots.py"
  printf 'import qs\ndef test_x():\n    qs.extend()\n' > "$W/tests/test_pkg.py"
  cat > "$W/pyproject.toml" <<'TOML'
[tool.mutmut]
source_paths = ["qs/stats.py", "qs/slow.py", "qs/utils.py"]
pytest_add_cli_args_test_selection = ["tests", "-x"]
TOML
  printf 'sut/qs/stats.py\nsut/qs/slow.py\nsut/qs/utils.py\n' > "$W/targets.txt"
  # A stand-in python: it generates the last only_mutate file, sleeps on
  # slow.py, and kills itself on utils.py when FAKE_KILL is set.
  cat > "$D/fakepy" <<'SH'
#!/usr/bin/env bash
f=$(python3 -c 'import tomllib; print(tomllib.load(open("pyproject.toml", "rb"))["tool"]["mutmut"]["only_mutate"][-1])')
case $f in
  qs/slow.py) sleep 30 ;;
  qs/utils.py) [[ -z ${FAKE_KILL:-} ]] || kill -9 $$ ;;
esac
mkdir -p "mutants/$(dirname "$f")"
echo MUTATED > "mutants/$f"
echo '{"exit_code_by_key": {"a": null, "b": null}}' > "mutants/$f.meta"
SH
  chmod +x "$D/fakepy"
}

@test "gen: the whole package is copied, each file generates alone, one past its cap is not measured" {
  gen_work
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" --secs 5 -- "$D/fakepy"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(toml source_paths)" = '["qs"]' ]
  [ "$(toml only_mutate)" = '["qs/stats.py", "qs/utils.py"]' ]
  [ "$(toml pytest_add_cli_args_test_selection)" = '["tests/test_pkg.py", "tests/test_stats.py", "-x"]' ]
  [[ $output == *"GEN: test selection leaves out tests/test_plots.py: it exercises only rendering (qs.plots)"* ]]
  [[ $output == *"GEN: sut/qs/slow.py NOT MEASURED, generation passed its 5 s cap"* ]]
  [[ $output == *"GEN: 2 of 3 files generated, 4 mutants"* ]]
  [ "$(cat "$W/logs/generated.txt")" = $'sut/qs/stats.py\nsut/qs/utils.py' ]
  [ "$(tail -n +2 "$W/logs/gen.tsv" | cut -f1-3)" = $'sut/qs/stats.py\tok\t2\nsut/qs/slow.py\ttimeout\t0\nsut/qs/utils.py\tok\t2' ]
  # The file past its cap holds its plain source, so the package imports.
  cmp "$W/qs/slow.py" "$W/mutants/qs/slow.py"
  [ ! -e "$W/mutants/qs/slow.py.meta" ]
  grep -qx $'sut/qs/slow.py\tgen\tnot measured, generation passed its 5 s cap' "$W/logs/left-out.tsv"
  grep -q $'^tests/test_plots.py\ttest\t' "$W/logs/left-out.tsv"
}

@test "gen: a killed generation is named with its exit, and no file generated exits 1" {
  gen_work
  printf 'sut/qs/utils.py\n' > "$W/targets.txt"
  FAKE_KILL=1 run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" --secs 5 -- "$D/fakepy"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"GEN: sut/qs/utils.py NOT MEASURED, generation killed, exit -9"* ]]
  [ "$(toml only_mutate)" = '["__framer_no_target__.py"]' ]
  [ ! -s "$W/logs/generated.txt" ]
}

@test "gen: a file with no time left before its turn is not measured, and a rerun keeps one row a file" {
  gen_work
  printf 'sut/qs/stats.py\n' > "$W/targets.txt"
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" --until "$(date +%s)" -- "$D/fakepy"
  [ "$status" -eq 1 ]
  grep -qx $'sut/qs/stats.py\tgen\tnot measured, out of time before its turn' "$W/logs/left-out.tsv"
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" -- "$D/fakepy"
  [ "$status" -eq 0 ]
  ! grep -q $'\tgen\t' "$W/logs/left-out.tsv"
  [ "$(grep -c $'\ttest\t' "$W/logs/left-out.tsv")" = 1 ]
}

@test "gen: a selection of harness layers is left alone" {
  gen_work
  mkdir -p "$W/harness/unit" && printf 'from qs import plots\n' > "$W/harness/unit/test_p.py"
  sed -i 's|^pytest_add_cli_args_test_selection = .*|pytest_add_cli_args_test_selection = ["harness/unit"]|' "$W/pyproject.toml"
  printf 'sut/qs/stats.py\n' > "$W/targets.txt"
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" -- "$D/fakepy"
  [ "$status" -eq 0 ]
  [ "$(toml pytest_add_cli_args_test_selection)" = '["harness/unit"]' ]
}

@test "gen: a doctest suite runs its doctests by mutant name, never the copies in each mutant (testFramer-qkr)" {
  gen_work
  sed -i 's|^pytest_add_cli_args_test_selection = .*|pytest_add_cli_args_test_selection = ["qs", "--doctest-modules"]|' "$W/pyproject.toml"
  printf 'sut/qs/stats.py\n' > "$W/targets.txt"
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" -- "$D/fakepy"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(toml pytest_add_cli_args_test_selection)" = '["qs"]' ]
  [ "$(toml pytest_add_cli_args)" = '["--doctest-modules", "-k", "not __mutmut_"]' ]
  [[ $output == *"GEN: doctests: --doctest-modules and -k 'not __mutmut_' in pytest_add_cli_args"* ]]
  # A rerun changes nothing.
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" -- "$D/fakepy"
  [ "$(toml pytest_add_cli_args)" = '["--doctest-modules", "-k", "not __mutmut_"]' ]
}

@test "gen: a suite with no doctests gets no -k" {
  gen_work
  printf 'sut/qs/stats.py\n' > "$W/targets.txt"
  run python3 "$MP" gen "$W" "$W/targets.txt" "$W/logs" -- "$D/fakepy"
  [ "$status" -eq 0 ]
  ! grep -q '^pytest_add_cli_args =' "$W/pyproject.toml"
}

# testFramer-2fw.10, from smoke run cc-smoke-4: a JS test named in a
# template literal runs under its filled-in name, so 3 of 32 merged tests
# never matched their JUnit cases and the preflight failed on them.
@test "check: a JS test named in a template literal matches its filled-in JUnit cases" {
  d="$BATS_TEST_TMPDIR/tpl"
  mkdir -p "$d"
  printf '%s\t%s\n' harness/component/mo-hash-test.js 'puts the table after both for ${n} strings' \
    harness/component/lexer-test.js 'throws on a quote leaving key ${key}' \
    harness/component/lexer-test.js 'plain name' > "$d/tests.tsv"
  cat > "$d/junit.xml" <<'XML'
<testsuites>
<testcase name="puts the table after both for 3 strings" classname="test" file="harness/component/mo-hash-test.js"/>
<testcase name="puts the table after both for 40 strings" classname="test" file="harness/component/mo-hash-test.js"/>
<testcase name="throws on a quote leaving key msgid" classname="test" file="harness/component/lexer-test.js"><failure message="boom"/></testcase>
<testcase name="plain name" classname="test" file="harness/component/lexer-test.js"/>
</testsuites>
XML
  run python3 "$BATS_TEST_DIRNAME/mutprep.py" check "$d/tests.tsv" "$d/junit.xml" --ext .js
  [ "$status" -eq 1 ]
  [[ $output == *"1 of 3 merged tests"* ]]
  [[ $output == *'lexer-test.js::throws on a quote leaving key ${key}: fail'* ]]
  [[ $output != *"didn't run"* ]]
}
