#!/usr/bin/env bats
# The shipped cover-test and cover-suite bodies for node and coverage.py
# (testFramer-2fw.3). Every run's agent wrote its own .framer/cover-run, and
# it broke or went unused in 3 of 4: cc-smoke-1's had a syntax error, so
# every TRACE Covers read "error" (handoffs/evidence-2026-12-11/inv-b, row 12).
#
# The node tests run the host's node on the fixture below, which this file
# writes: two SUT files, a CLI and a harness. coverage.py isn't on the host,
# so a fake python stands in for it, logs each call and writes canned
# reports, as stryker.bats fakes its tool.

setup() {
  S=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
  D="$BATS_TEST_TMPDIR"
  R="$D/run"
  SD="$R/.framer/scripts"
  mkdir -p "$R/.claude/skills"
  # A copy, not a link: node names a module by its real path, and a rig
  # file outside the repo would stay in the report.
  for k in framer-verbs framer-recon framer-run framer-gate; do cp -r "$S/$k" "$R/.claude/skills/"; done
  VS="$R/.claude/skills/framer-verbs/verbs.sh"
  T="$R/.claude/skills/framer-run/trace.py"
  unset ROOT FRAMER_VERBS VERB_SCRIPT HARNESS_JUNIT HARNESS_DIR HARNESS_TREE HARNESS_LAYER FRAMER_TREE FRAMER_SUT \
    FRAMER_ROOT NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS PYTEST_ADDOPTS FRAMER_DESELECT FRAMER_SLOW COVERAGE_PROCESS_START
}

commit() {
  printf '.framer/\nharness/results/\n' > "$R/.gitignore"
  git -C "$R" add -A sut harness .gitignore
  git -C "$R" -c user.email=t@t -c user.name=t commit -qm base
  git -C "$R" tag sut-import
}

# A JS SUT whose CLI runs as a child, its own test, and a harness whose
# first file's tests need a support env.sh and carry names with regex
# characters and an escaped quote.
node_repo() {
  command -v node >/dev/null || skip "no node"
  git init -q -b main "$R"
  mkdir -p "$R/sut/lib" "$R/sut/bin" "$R/sut/test" "$R/harness/unit" "$R/harness/support/greet"
  echo '{"name": "fixture", "type": "module"}' > "$R/sut/package.json"
  printf 'export function add(a, b) {\n  if (a < 0) {\n    return -1;\n  }\n  return a + b;\n}\n' > "$R/sut/lib/a.js"
  printf 'export function sub(a, b) {\n  return a - b;\n}\n' > "$R/sut/lib/b.js"
  printf 'import { sub } from "../lib/b.js";\nconsole.log(sub(5, 2));\n' > "$R/sut/bin/cli.js"
  cat > "$R/sut/test/a.test.js" <<'JS'
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { add } from "../lib/a.js";

test("sut adds", () => {
  assert.equal(add(2, 3), 5);
});

test("cli subtracts", () => {
  const cli = fileURLToPath(new URL("../bin/cli.js", import.meta.url));
  assert.equal(execFileSync(process.execPath, [cli]).toString().trim(), "3");
});
JS
  echo 'export FIXTURE_GREETING=hi' > "$R/harness/support/greet/env.sh"
  cat > "$R/harness/unit/a-test.js" <<'JS'
import { test, describe, it } from "node:test";
import assert from "node:assert/strict";
import { add } from "../../sut/lib/a.js";
import { sub } from "../../sut/lib/b.js";

test("adds", () => {
  assert.equal(process.env.FIXTURE_GREETING, "hi");
  assert.equal(add(2, 3), 5);
});

test("adds two (a+b)*[c]? {x} | y / z.$", () => {
  assert.equal(add(-1, 1), -1);
});

test('doesn\'t drop', () => {
  assert.equal(add(1, 1), 2);
});

describe("group", () => {
  it("subtracts", () => {
    assert.equal(sub(3, 1), 2);
  });
});
JS
  cat > "$R/harness/unit/b-test.js" <<'JS'
import { test } from "node:test";
import assert from "node:assert/strict";
import { add } from "../../sut/lib/a.js";

test("fails on purpose", () => {
  assert.equal(add(1, 1), 3, "one and one make two");
});
JS
  commit
  bash "$VS" ship cover-test node "$SD" > /dev/null
  bash "$VS" ship cover-suite node "$SD" > /dev/null
}

cases() { grep -o '<testcase' "$1" | wc -l; }

@test "cover-test node: one test's lcov at OUT names sut/ paths from the repo, its JUnit lands beside it, and trace.py's reader takes it" {
  node_repo
  head -5 "$R/.claude/skills/framer-verbs/cover-test/node.sh" | grep -qx '# report: lcov'
  run "$SD/cover-test" harness/unit/a-test.js adds "$D/c/1.info"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "${lines[-1]}" = "cover-test: harness/unit/a-test.js \"adds\" ran, 2 sut/ files, report $D/c/1.info" ]
  grep -qx 'SF:sut/lib/a.js' "$D/c/1.info"
  [ -z "$(grep '^SF:' "$D/c/1.info" | grep -v -e '^SF:sut/' -e '^SF:harness/')" ]
  # The one test: add(2, 3) never takes the a < 0 branch.
  grep -qx 'DA:3,0' <(sed -n '/^SF:sut\/lib\/a.js$/,/^end_of_record/p' "$D/c/1.info")
  [ "$(cases "$D/c/1.info.junit.xml")" -eq 1 ]
  # node's own branch ids stay, for covunion.py's slots (testFramer-6w8.29).
  run python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import covunion; print(covunion.branch_ids(open(sys.argv[2]).read()))' \
    "$R/.claude/skills/framer-run" "$D/c/1.info"
  [ "$output" = v8 ]
  # trace.sh's reader: an id, the report and the JUnit, as trace.sh covers keeps them.
  mkdir -p "$D/covers"
  echo 'harness/unit/a-test.js::adds' > "$D/covers/1.id"
  cp "$D/c/1.info" "$D/covers/1.info"
  cp "$D/c/1.info.junit.xml" "$D/covers/1.xml"
  python3 "$R/.claude/skills/framer-run/covnorm.py" "$D/covers/1.info" "$R" > /dev/null
  cmp "$D/c/1.info" "$D/covers/1.info"
  run python3 "$T" covers-reports "$D/covers" "$R"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qP '^harness/unit/a-test.js::adds\tsut/lib/a.js\t[1-9][0-9]*\t[0-9]+\t[0-9]+\t[0-9]+\t$'
  [[ $output != *error* ]]
  # The proof recon runs: the same call from cover-test.proof.
  printf '%s\n' harness/unit/a-test.js adds "$D/p.info" > "$SD/cover-test.proof"
  run "$SD/cover-test" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = 'proof: pass harness/unit/a-test.js "adds" named a sut/ file' ]
}

@test "cover-test node: a name with regex characters runs that test alone, and a quote provenance.py left escaped is node's name" {
  node_repo
  name='adds two (a+b)*[c]? {x} | y / z.$'
  run python3 "$T" tests "$R"
  [[ $output == *"harness/unit/a-test.js"$'\t'"$name"* ]]
  [[ $output == *"harness/unit/a-test.js"$'\t'"doesn\\'t drop"* ]]
  run "$SD/cover-test" harness/unit/a-test.js "$name" "$D/r.info"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cases "$D/r.info.junit.xml")" -eq 1 ]
  grep -qF 'name="adds two (a+b)*[c]? {x} | y / z.$"' "$D/r.info.junit.xml"
  # add(-1, 1) takes the a < 0 branch.
  grep -qx 'DA:3,1' <(sed -n '/^SF:sut\/lib\/a.js$/,/^end_of_record/p' "$D/r.info")
  run "$SD/cover-test" harness/unit/a-test.js "doesn\\'t drop" "$D/q.info"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -qF "name=\"doesn&apos;t drop\"" "$D/q.info.junit.xml" || grep -qF "name=\"doesn't drop\"" "$D/q.info.junit.xml"
  # A test inside a describe, by its own name.
  run "$SD/cover-test" harness/unit/a-test.js subtracts "$D/s.info"
  [ "$status" -eq 0 ]
  grep -qx 'SF:sut/lib/b.js' "$D/s.info"
}

@test "cover-test node: a name that matches no test, or only part of one, exits 1 and says so, never 0" {
  node_repo
  for name in 'no such test' add dds 'adds.*'; do
    run "$SD/cover-test" harness/unit/a-test.js "$name" "$D/n.info"
    [ "$status" -eq 1 ] || { echo "$name: $status $output"; false; }
    [[ ${lines[-1]} == "cover-test: no test named \"$name\" ran: the JUnit has "* ]] || { echo "$output"; false; }
  done
  run "$SD/cover-test" harness/unit/no-such-test.js adds "$D/n.info"
  [ "$status" -eq 1 ]
  [ "$output" = "cover-test: no test file harness/unit/no-such-test.js under $R" ]
}

@test "cover-test node: the JUnit goes to \$HARNESS_JUNIT, and a failing test exits 1 with its message, its report still written" {
  node_repo
  HARNESS_JUNIT="$D/j/t.xml" run "$SD/cover-test" harness/unit/a-test.js adds "$D/o.info"
  [ "$status" -eq 0 ]
  [ "$(cases "$D/j/t.xml")" -eq 1 ]
  [ ! -e "$D/o.info.junit.xml" ]
  run "$SD/cover-test" harness/unit/b-test.js 'fails on purpose' "$D/f.info"
  [ "$status" -eq 1 ]
  [[ ${lines[-1]} == 'cover-test: "fails on purpose" failed: one and one make two'* ]] || { echo "$output"; false; }
  grep -qx 'SF:sut/lib/a.js' "$D/f.info"
}

@test "cover-test and cover-suite node: no node reads not measured with the reason, exit 2" {
  node_repo
  echo "COVER_NODE=$D/no/node" > "$SD/cover-test.env"
  run "$SD/cover-test" harness/unit/a-test.js adds "$D/o.info"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no $D/no/node on PATH, for node's test runner" ]
  echo "COVER_NODE=$D/no/node" > "$SD/cover-suite.env"
  run "$SD/cover-suite" "$R" --out "$D/s"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no $D/no/node on PATH, for node's test runner" ]
  [ ! -e "$D/s/cov.tsv" ]
}

@test "cover-suite node: the SUT's suite writes lcov, cov.tsv and the SUBPROCESS line, and a CLI child's lines count" {
  node_repo
  run "$SD/cover-suite" "$R" --out "$D/s"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$D/s/run.log"; false; }
  sp='SUBPROCESS: coverage includes node child processes via NODE_V8_COVERAGE, a child in another language is a blind spot'
  [[ $output == *"tests: 2 ran, node exit 0, log $D/s/run.log"* ]]
  [[ $output == *"$sp"* ]]
  [ "$(cat "$D/s/subprocess.txt")" = "$sp" ]
  [[ ${lines[-1]} == "cov.tsv: "*" sut/ files, "*" lines" ]]
  [ -z "$(cut -f1 "$D/s/cov.tsv" | grep -v '^sut/')" ]
  # Only the child process ran bin/cli.js.
  grep -qP '^sut/bin/cli.js\t2\t2\t' "$D/s/cov.tsv"
  grep -qP '^sut/lib/a.js\t' "$D/s/cov.tsv"
  grep -qx 'SF:sut/lib/b.js' "$D/s/lcov.info"
  printf '%s\n' "$R" --out "$D/p" > "$SD/cover-suite.proof"
  run "$SD/cover-suite" --self-test
  [ "$status" -eq 0 ]
  [[ $output == "proof: pass "*" coverage rows" ]]
  # A test .framer/deselect.txt names stays out, as sut-env.sh leaves it out of pytest.
  mkdir -p "$R/.framer"
  echo 'test/a.test.js::cli subtracts' > "$R/.framer/deselect.txt"
  run "$SD/cover-suite" "$R" --out "$D/d"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == *"tests: 1 ran, node exit 0"* ]]
  ! grep -q '^sut/bin/cli.js' "$D/d/cov.tsv"
}

@test "cover-suite node --harness: the harness tests on git, and --ids runs only the tests it names" {
  node_repo
  # Not on git, so not merged: it stays out.
  printf 'import { test } from "node:test";\ntest("untracked", () => {});\n' > "$R/harness/unit/c-test.js"
  run "$SD/cover-suite" "$R" --harness --out "$D/h"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$D/h/run.log"; false; }
  # One test fails, and its lines still count.
  [[ $output == *"tests: 5 ran, node exit 1"* ]]
  ! grep -q untracked "$D/h/junit.xml"
  [ "$(cut -f1 "$D/h/cov.tsv")" = "$(printf 'sut/lib/a.js\nsut/lib/b.js')" ]
  printf 'harness/unit/a-test.js::subtracts\nharness/unit/a-test.js::adds two (a+b)*[c]? {x} | y / z.$\n' > "$D/ids"
  run "$SD/cover-suite" "$R" --harness --ids "$D/ids" --out "$D/i"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cases "$D/i/junit.xml")" -eq 2 ]
  grep -q 'name="subtracts"' "$D/i/junit.xml"
}

@test "cover-suite node: --combine, and a run where no test ran, read not measured with why" {
  node_repo
  run "$SD/cover-suite" "$R" --combine "$D/other.info" --out "$D/s"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: node's coverage can't combine runs: its lcov numbers each branch by its place in one run's list (testFramer-6w8.29)" ]
  echo 'harness/unit/a-test.js::no such test' > "$D/ids"
  run "$SD/cover-suite" "$R" --harness --ids "$D/ids" --out "$D/n"
  [ "$status" -eq 2 ] || { echo "$output"; cat "$D/n/run.log"; false; }
  [[ $output == "not measured: no test ran, node exit 0"* ]]
  [ ! -e "$D/n/cov.tsv" ]
  run "$SD/cover-suite" "$R" --out
  [ "$status" -eq 64 ]
}

# A Python SUT and harness, never run: the fake python below answers for
# coverage and pytest. It logs each call as `cwd :: args`, and the
# environment a test would see, then writes what the real ones would.
py_repo() {
  git init -q -b main "$R"
  mkdir -p "$R/sut/pk" "$R/sut/tests" "$R/harness/unit" "$R/harness/e2e" "$R/harness/support/greet" "$D/bin"
  printf '[project]\nname = "pk"\n' > "$R/sut/pyproject.toml"
  : > "$R/sut/pk/__init__.py"
  printf 'def f(x):\n    if x:\n        return 1\n    return 0\n' > "$R/sut/pk/m.py"
  printf 'from pk.m import f\n\ndef test_a():\n    assert f(1) == 1\n' > "$R/sut/tests/test_m.py"
  printf 'from pk.m import f\n\ndef test_pos():\n    assert f(1) == 1\n\ndef test_par():\n    assert f(0) == 0\n' > "$R/harness/unit/test_m.py"
  printf 'def test_cli():\n    assert True\n' > "$R/harness/e2e/test_cli.py"
  echo 'export FIXTURE_GREETING=hi' > "$R/harness/support/greet/env.sh"
  commit
  cat > "$D/bin/fakepy" <<'SH'
#!/usr/bin/env bash
echo "$PWD :: $*" >> "$FAKE_LOG"
echo "env :: FIXTURE_GREETING=${FIXTURE_GREETING:-} PYTHONPATH=${PYTHONPATH:-} PYTEST_ADDOPTS=${PYTEST_ADDOPTS:-}" >> "$FAKE_LOG"
if [[ $1 == -c ]]; then
  [[ -z ${FAKE_NOCOV:-} ]] || { echo "ModuleNotFoundError: No module named 'coverage'" >&2; exit 1; }
  echo 7.18.0
  exit 0
fi
[[ $1 == -m && $2 == coverage ]] || exit 2
sub=$3
shift 3
rcfile=''
for a in "$@"; do [[ $a != --rcfile=* ]] || rcfile=${a#--rcfile=}; done
case $sub in
  run)
    junit='' names=()
    for a in "$@"; do
      case $a in
        --junitxml=*) junit=${a#--junitxml=} ;;
        *::*) names+=("${a##*::}") ;;
      esac
    done
    [[ ${#names[@]} -gt 0 ]] || names=(test_a test_b)
    {
      echo '<?xml version="1.0" encoding="utf-8"?><testsuites><testsuite name="pytest">'
      for n in "${names[@]}"; do
        case $n in
          *nope*) ;;
          test_par) echo '<testcase classname="harness.unit.test_m" name="test_par[0]"/><testcase classname="harness.unit.test_m" name="test_par[1]"/>' ;;
          *) echo "<testcase classname=\"harness.unit.test_m\" name=\"$n\"/>" ;;
        esac
      done
      echo '</testsuite></testsuites>'
    } > "$junit"
    # A config with patch = subprocess writes one data file a process.
    if [[ -n $rcfile ]]; then echo data > "$COVERAGE_FILE.host.1.a"; else echo data > "$COVERAGE_FILE"; fi ;;
  combine)
    for f in "$COVERAGE_FILE".*; do [[ ! -e $f ]] || { cat "$f" >> "$COVERAGE_FILE"; rm "$f"; }; done ;;
  json)
    out=''
    while (($#)); do [[ $1 != -o ]] || out=$2; shift; done
    [[ -s $COVERAGE_FILE ]] || { echo "No data to report." >&2; exit 1; }
    printf '{"meta": {"branch_coverage": true}, "files": {"pk/m.py": {"executed_lines": [1, 2, 3], "missing_lines": [4], "excluded_lines": [], "executed_branches": [[2, 3]], "missing_branches": [[2, 4]], "summary": {"covered_lines": 3, "num_statements": 4, "missing_lines": 1, "excluded_lines": 0, "num_branches": 2, "covered_branches": 1, "missing_branches": 1}}, "%s/harness/unit/test_m.py": {"executed_lines": [1, 3, 4], "missing_lines": [], "excluded_lines": [], "summary": {"covered_lines": 3, "num_statements": 3, "missing_lines": 0, "excluded_lines": 0, "num_branches": 0, "covered_branches": 0, "missing_branches": 0}}}}\n' "$FAKE_ROOT" > "$out" ;;
esac
SH
  chmod +x "$D/bin/fakepy"
  export FAKE_LOG="$D/py.log" FAKE_ROOT="$R"
  bash "$VS" ship cover-test coveragepy "$SD" > /dev/null
  bash "$VS" ship cover-suite coveragepy "$SD" > /dev/null
  printf 'COVER_PYTHON=%q\n' "$D/bin/fakepy" | tee "$SD/cover-test.env" > "$SD/cover-suite.env"
}

@test "cover-test coveragepy: coverage run --branch on file::name from sut/, the JSON at OUT names sut/ paths, and trace.py's reader takes it" {
  py_repo
  head -5 "$R/.claude/skills/framer-verbs/cover-test/coveragepy.sh" | grep -qx '# report: json'
  echo "COVER_PYTEST_ARGS='-q -p no:randomly'" >> "$SD/cover-test.env"
  run "$SD/cover-test" harness/unit/test_m.py test_pos "$D/c/1.json"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$D/py.log"; false; }
  [ "${lines[-1]}" = "cover-test: harness/unit/test_m.py \"test_pos\" ran, 1 sut/ files, report $D/c/1.json" ]
  grep -qxF "$R/sut :: -m coverage run --branch -m pytest -p no:cacheprovider -q -p no:randomly --junitxml=$D/c/1.json.junit.xml $R/harness/unit/test_m.py::test_pos" "$D/py.log"
  grep -qxF "$R/sut :: -m coverage json -i -o $D/c/1.json.raw.json" "$D/py.log"
  # What harness/run gives a layer: support env.sh, and this tree's SUT first.
  grep -q "^env :: FIXTURE_GREETING=hi PYTHONPATH=$R/sut" "$D/py.log"
  [ "$(jq -r '.files | keys | join(",")' "$D/c/1.json")" = harness/unit/test_m.py,sut/pk/m.py ]
  # No data file stays beside the report.
  [ "$(ls -A "$D/c" | paste -sd' ')" = "1.json 1.json.junit.xml" ]
  mkdir -p "$D/covers"
  echo 'harness/unit/test_m.py::test_pos' > "$D/covers/1.id"
  cp "$D/c/1.json" "$D/covers/1.json"
  cp "$D/c/1.json.junit.xml" "$D/covers/1.xml"
  run python3 "$T" covers-reports "$D/covers" "$R"
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = "$(printf 'harness/unit/test_m.py::test_pos\tsut/pk/m.py\t3\t1\t3\t1\t')" ]
  # A parametrized test runs each case, and the JUnit goes to $HARNESS_JUNIT.
  HARNESS_JUNIT="$D/j/p.xml" run "$SD/cover-test" harness/unit/test_m.py test_par "$D/c/2.json"
  [ "$status" -eq 0 ]
  [ "$(cases "$D/j/p.xml")" -eq 2 ]
}

@test "cover-test coveragepy: recon's subprocess config comes along, and recon's line with no config reads not measured" {
  py_repo
  mkdir -p "$R/.framer/recon" "$R/.framer/logs/coverage"
  echo 'SUBPROCESS: coverage includes CLI subprocesses via patch = subprocess' > "$R/.framer/recon/coverage.md"
  run "$SD/cover-test" harness/unit/test_m.py test_pos "$D/o.json"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: recon/coverage.md says coverage follows subprocesses, but .framer/logs/coverage has no subprocess.cfg or subprocess.toml from subcov.sh" ]
  printf '[run]\npatch = subprocess\n' > "$R/.framer/logs/coverage/subprocess.cfg"
  run "$SD/cover-test" harness/unit/test_m.py test_pos "$D/o.json"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  cfg="--rcfile=$R/.framer/logs/coverage/subprocess.cfg"
  grep -qF -- "-m coverage run --branch $cfg -m pytest" "$D/py.log"
  # Each process's data file is combined before the report.
  grep -qxF "$R/sut :: -m coverage combine --append $cfg" "$D/py.log"
  grep -qxF "$R/sut :: -m coverage json -i $cfg -o $D/o.json.raw.json" "$D/py.log"
  # A config the env names wins, from the repo root.
  echo 'COVER_RCFILE=cov.toml' >> "$SD/cover-test.env"
  run "$SD/cover-test" harness/unit/test_m.py test_pos "$D/o.json"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: COVER_RCFILE cov.toml isn't a file" ]
}

@test "cover-test coveragepy: a name that matches nothing exits 1, and a python without coverage exits 2 with why" {
  py_repo
  run "$SD/cover-test" harness/unit/test_m.py test_nope "$D/o.json"
  [ "$status" -eq 1 ]
  [ "${lines[-1]}" = 'cover-test: no test named "test_nope" ran: the JUnit has 0 test cases' ]
  FAKE_NOCOV=1 run "$SD/cover-test" harness/unit/test_m.py test_pos "$D/o.json"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: $D/bin/fakepy can't import coverage and pytest: ModuleNotFoundError: No module named 'coverage'" ]
}

@test "cover-suite coveragepy: the SUT's suite writes coverage.json, cov.tsv and the SUBPROCESS line, with recon's deselect list" {
  py_repo
  mkdir -p "$R/.framer"
  echo 'tests/test_m.py::test_slow' > "$R/.framer/slow.txt"
  echo "COVER_SOURCE=pk" >> "$SD/cover-suite.env"
  run "$SD/cover-suite" "$R" --out "$D/s"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$D/s/run.log"; false; }
  grep -qxF "$R/sut :: -m coverage run --branch --source=pk -m pytest -p no:cacheprovider --junitxml=$D/s/junit.xml" "$D/py.log"
  grep -qF 'PYTEST_ADDOPTS=--deselect=tests/test_m.py::test_slow' "$D/py.log"
  sp='SUBPROCESS: blind spot, coverage.py measures the test process only, with no rig subprocess config'
  [[ $output == *"tests: 2 ran, pytest exit 0, log $D/s/run.log"*"$sp"* ]]
  [ "$(cat "$D/s/subprocess.txt")" = "$sp" ]
  [ "$(cat "$D/s/cov.tsv")" = "$(printf 'sut/pk/m.py\t3\t4\t4\t1\t2\t2>4')" ]
  [ "${lines[-1]}" = "cov.tsv: 1 sut/ files, 3 of 4 lines" ]
  [ -s "$D/s/.coverage" ]
  printf '%s\n' "$R" --out "$D/p" > "$SD/cover-suite.proof"
  run "$SD/cover-suite" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = "proof: pass 1 coverage rows" ]
}

@test "cover-suite coveragepy: --harness runs each layer's folder, --ids runs those ids with the slow ones, --combine keeps recon's data" {
  py_repo
  mkdir -p "$R/.framer/recon" "$R/.framer/logs/coverage"
  echo 'SUBPROCESS: coverage includes CLI subprocesses via patch = subprocess' > "$R/.framer/recon/coverage.md"
  printf '[run]\npatch = subprocess\n' > "$R/.framer/logs/coverage/subprocess.cfg"
  echo data > "$R/.framer/logs/coverage/.coverage"
  cfg="--rcfile=$R/.framer/logs/coverage/subprocess.cfg"
  run "$SD/cover-suite" "$R" --harness --combine "$R/.framer/logs/coverage/.coverage" --out "$D/h"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$D/h/run.log"; false; }
  grep -qF -- "-m pytest -p no:cacheprovider --junitxml=$D/h/junit.xml --import-mode=importlib $R/harness/e2e $R/harness/unit" "$D/py.log"
  grep -qxF "$R/sut :: -m coverage combine --keep --append $cfg $R/.framer/logs/coverage/.coverage" "$D/py.log"
  [ -s "$R/.framer/logs/coverage/.coverage" ]
  grep -q "^env :: FIXTURE_GREETING=hi PYTHONPATH=$R/sut" "$D/py.log"
  [[ $output == *"SUBPROCESS: coverage includes Python subprocesses via .framer/logs/coverage/subprocess.cfg"* ]]
  [ "$(cut -f1 "$D/h/cov.tsv")" = sut/pk/m.py ]
  echo 'tests/test_m.py::test_slow' > "$R/.framer/slow.txt"
  printf 'tests/test_m.py::test_slow\nsut/tests/test_m.py::TestK::test_b\n' > "$D/ids"
  : > "$D/py.log"
  run "$SD/cover-suite" "$R" --ids "$D/ids" --out "$D/i"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -qF -- "--junitxml=$D/i/junit.xml $R/sut/tests/test_m.py::test_slow $R/sut/tests/test_m.py::TestK::test_b" "$D/py.log"
  ! grep -q 'deselect=tests/test_m.py::test_slow' "$D/py.log"
}

@test "cover-suite coveragepy: no coverage, no test run, or no data to combine reads not measured, exit 2" {
  py_repo
  FAKE_NOCOV=1 run "$SD/cover-suite" "$R" --out "$D/s"
  [ "$status" -eq 2 ]
  [[ $output == "not measured: $D/bin/fakepy can't import coverage and pytest: "* ]]
  echo 'tests/test_m.py::test_nope' > "$D/ids"
  run "$SD/cover-suite" "$R" --ids "$D/ids" --out "$D/n"
  [ "$status" -eq 2 ]
  [[ $output == "not measured: no test ran, pytest exit 0"* ]]
  [ ! -e "$D/n/cov.tsv" ]
  run "$SD/cover-suite" "$R" --combine "$D/none/.coverage" --out "$D/c"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no coverage data at $D/none/.coverage to combine" ]
}
