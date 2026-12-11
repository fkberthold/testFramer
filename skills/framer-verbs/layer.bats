#!/usr/bin/env bats
# run-layer's node:test and pytest bodies (testFramer-2fw.4). Layer runners
# were improvised in 4 of 4 runs, and cc-smoke-1's hid 14 of 15 tests from
# the trace (handoffs/evidence-2026-12-11/inv-b, rows 14 to 16). The verb is
# what a layer's run will call, so it keeps harness/run's env, and its JUnit
# names tests the way trace.py and provenance.py read them.
#
# The SUT and harness are fixtures made here. The harness's packages come
# from install-deps --harness, offline: npm from local folders, as
# js-deps.bats does, and Python's from a PY_DEPS stub.

setup() {
  V="$BATS_TEST_DIRNAME"
  D="$BATS_TEST_TMPDIR"
  R="$D/run"
  SD="$R/.framer/scripts"
  J="harness/results/unit.xml"
  unset ROOT VERB_SCRIPT HARNESS_JUNIT HARNESS_DIR HARNESS_TREE HARNESS_RESULTS HARNESS_LAYER HARNESS_RUN_ID \
    FRAMER_ROOT FRAMER_SUT FRAMER_TREE FRAMER_BEAD NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS FRAMER_NPM FRAMER_UV \
    PYTHONPATH VIRTUAL_ENV PYTEST_ADDOPTS
  export FRAMER_VERBS="$V"
  export npm_config_offline=true npm_config_cache="$D/npm-cache" npm_config_userconfig=/dev/null \
    npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
  mkdir -p "$R/sut" "$R/harness/unit" "$R/harness/e2e" "$R/harness/support/svc"
  # A capability's env.sh, as harness/run sources them.
  printf 'export SVC_URL="http://127.0.0.1:${SVC_PORT:-4321}"\n' > "$R/harness/support/svc/env.sh"
  bash "$V/verbs.sh" ship install-deps npm "$SD" > /dev/null
}

need_node() { command -v node > /dev/null && command -v npm > /dev/null || skip "needs node and npm"; }
need_pytest() { python3 -c 'import pytest' 2> /dev/null || skip "needs python3 with pytest"; }

# The JUnit's cases as classname TAB name TAB outcome, in order.
cases() {
  python3 - "${1:-$R/$J}" <<'PY'
import sys, xml.etree.ElementTree as ET
for tc in ET.parse(sys.argv[1]).iter("testcase"):
    kids = [c.tag for c in tc]
    oc = "fail" if "failure" in kids or "error" in kids else "skip" if "skipped" in kids else "pass"
    print(f"{tc.get('classname')}\t{tc.get('name')}\t{oc}")
PY
}

# trace.py's own test that a JUnit case is the provenance row's test.
traced() {
  python3 - "$V/../framer-run/trace.py" "$@" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("tracepy", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
sys.exit(0 if m.junit_key_matches(*sys.argv[2:6]) else 1)
PY
}

sut_state() { find "$R/sut" -printf '%p %s %T@\n' | sort; }

# A JS SUT and a node:test harness: two unit files that share a test name,
# one with a describe block, an e2e file, and a package only the harness pins.
node_repo() {
  mkdir -p "$R/sut/lib" "$D/pkgs/fakeprop"
  printf '{"name": "fakeprop", "version": "1.0.0", "type": "module", "main": "index.js"}\n' > "$D/pkgs/fakeprop/package.json"
  printf 'export const prop = () => "held";\n' > "$D/pkgs/fakeprop/index.js"
  printf '{"name": "mysut", "version": "1.0.0", "type": "module"}\n' > "$R/sut/package.json"
  printf 'export const add = (a, b) => a + b;\n' > "$R/sut/lib/core.js"
  printf '{"name": "harness", "private": true, "devDependencies": {"fakeprop": "file:%s"}}\n' "$D/pkgs/fakeprop" > "$R/harness/package.json"
  cat > "$R/harness/unit/a.test.mjs" <<'JS'
import test, { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { prop } from 'fakeprop';
import { add } from '../../sut/lib/core.js';

test('adds one', () => { assert.equal(add(1, 1), 2); });
test('holds (prop)', () => { assert.equal(prop(), 'held'); });
describe('group', () => {
  it('adds one', () => { assert.equal(add(0, 1), 1); });
});
JS
  cat > "$R/harness/unit/b-test.mjs" <<'JS'
import test from 'node:test';
import assert from 'node:assert/strict';

test('adds one', () => { assert.equal(process.env.SVC_URL, 'http://127.0.0.1:4321'); });
test('b only', () => { assert.ok(process.env.FRAMER_SUT.endsWith('/sut')); });
JS
  cat > "$R/harness/e2e/c.test.mjs" <<'JS'
import test from 'node:test';
test('e2e one', () => {});
JS
  bash "$V/verbs.sh" ship run-layer node-test "$SD" > /dev/null
}

@test "node: without install-deps --harness the layer is not measured, and run-layer installs nothing" {
  need_node
  node_repo
  run "$SD/run-layer" unit
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: harness/package.json isn't installed as it stands: run install-deps on the tree with --harness" ]
  [ ! -e "$R/harness/results/deps" ]
  # An --ids call with nothing in the layer runs nothing, so it needs nothing.
  echo 'harness/e2e/c.test.mjs::e2e one' > "$D/ids"
  cd "$R"
  HARNESS_JUNIT=out/u.xml run "$SD/run-layer" unit --ids "$D/ids"
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "run-layer: no test picked in harness/unit/" ]
  grep -q 'tests="0"' "$R/out/u.xml"
}

@test "node: the layer's tests alone, with the harness's packages from install-deps' folder, and JUnit that names each case's file as trace.py reads it" {
  need_node
  node_repo
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  before=$(sut_state)
  run "$SD/run-layer" unit
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == *"✔ holds (prop)"* ]]
  # node runs files at once, so the order across files varies.
  [ "$(cases | sort)" = "$(printf '%s\n' \
    $'harness.unit.a.test\tadds one\tpass' $'harness.unit.a.test\tholds (prop)\tpass' $'harness.unit.a.test\tadds one\tpass' \
    $'harness.unit.b-test\tadds one\tpass' $'harness.unit.b-test\tb only\tpass' | sort)" ]
  grep -q 'file="harness/unit/b-test.mjs" line="5"' "$R/$J"
  grep -q '<testsuite name="harness/unit" tests="5" failures="0"' "$R/$J"
  # Two tests named alike in two files: trace.py tells them apart by file.
  traced harness.unit.b-test 'adds one' harness/unit/b-test.mjs 'adds one'
  ! traced harness.unit.b-test 'adds one' harness/unit/a.test.mjs 'adds one'
  # Nothing written under sut/.
  [ "$(sut_state)" = "$before" ]
  # The proof.
  echo unit > "$SD/run-layer.proof"
  run "$SD/run-layer" --self-test
  [ "$output" = "proof: pass layer unit ran, exit 0" ]
}

@test "node: --files runs those files, and --ids picks each name in its own file, from the trace's file::name lines" {
  need_node
  node_repo
  bash "$SD/install-deps" "$R" --harness > /dev/null
  run "$SD/run-layer" unit --files harness/unit/b-test.mjs
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cases | cut -f1,2)" = "$(printf 'harness.unit.b-test\tadds one\nharness.unit.b-test\tb only')" ]
  printf '%s\n' 'harness/unit/a.test.mjs::adds one' 'unit/a.test.mjs::holds (prop)' 'b-test.mjs::b only' \
    'harness/e2e/c.test.mjs::e2e one' 'harness/unit/gone.test.mjs::x' > "$D/ids"
  run "$SD/run-layer" unit --ids "$D/ids"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == *"run-layer: 2 of 5 ids aren't tests in harness/unit/, left out"* ]]
  # a.test.mjs's two "adds one", the top one and the describe's, but never b-test.mjs's.
  [ "$(cases | cut -f1,2 | sort)" = "$(printf 'harness.unit.a.test\tadds one\nharness.unit.a.test\tadds one\nharness.unit.a.test\tholds (prop)\nharness.unit.b-test\tb only')" ]
  # An ids file with nothing in this layer runs nothing.
  echo 'harness/e2e/c.test.mjs::e2e one' > "$D/ids"
  run "$SD/run-layer" unit --ids "$D/ids"
  [ "$status" -eq 0 ]
  [ "$(cases)" = "" ]
  run "$SD/run-layer" e2e --ids "$D/ids"
  [ "$status" -eq 0 ]
  [ "$(cases "$R/harness/results/e2e.xml")" = "$(printf 'harness.e2e.c.test\te2e one\tpass')" ]
  # A file outside the layer, or none, is a bad call.
  run "$SD/run-layer" unit --files harness/e2e/c.test.mjs
  [ "$status" -eq 64 ]
  run "$SD/run-layer" unit --files nosuch.test.mjs
  [ "$status" -eq 64 ]
}

@test "node: a failing test exits 1 with a failure case, a file that won't load is a failure too, and a layer with no tests exits 0" {
  need_node
  node_repo
  bash "$SD/install-deps" "$R" --harness > /dev/null
  printf "import test from 'node:test';\ntest('breaks', () => { throw new Error('<boom> & \"more\"'); });\n" > "$R/harness/unit/d.test.mjs"
  printf "import x from 'nosuchpkg';\n" > "$R/harness/unit/e.test.mjs"
  HARNESS_JUNIT="$D/out/u.xml" run "$SD/run-layer" unit
  [ "$status" -eq 1 ]
  cases "$D/out/u.xml" | grep -qxP 'harness\.unit\.d\.test\tbreaks\tfail'
  cases "$D/out/u.xml" | grep -qP '^harness\.unit\.e\.test\te\.test\.mjs\tfail$'
  grep -q 'message="&lt;boom&gt; &amp; &quot;more&quot;"' "$D/out/u.xml"
  [ ! -e "$R/$J" ]
  mkdir -p "$R/harness/api"
  run "$SD/run-layer" api
  [ "$status" -eq 0 ]
  grep -q '<testsuite name="harness/api" tests="0"' "$R/harness/results/api.xml"
  run "$SD/run-layer" nosuchlayer
  [ "$status" -eq 2 ]
  [[ $output == "not measured: no nosuchlayer layer: "* ]]
}

@test "node: under harness/run's env it keeps the caller's values and runs no env.sh again" {
  need_node
  node_repo
  bash "$SD/install-deps" "$R" --harness > /dev/null
  # harness/run sourced env.sh with its own port and set HARNESS_RUN_ID.
  HARNESS_RUN_ID=main-1-2 SVC_URL=http://127.0.0.1:9999 HARNESS_JUNIT="$D/h.xml" run "$SD/run-layer" unit --files b-test.mjs
  [ "$status" -eq 1 ]
  cases "$D/h.xml" | grep -qxP 'harness\.unit\.b-test\tadds one\tfail'
}

# A Python SUT and a pytest harness: two test_pattern.py in one layer, a
# test class, and a package only the harness pins.
py_repo() {
  mkdir -p "$R/sut/pkg" "$R/harness/unit/a" "$R/harness/unit/b"
  printf '[project]\nname = "pkg"\nversion = "1"\n' > "$R/sut/pyproject.toml"
  printf 'def add(a, b):\n    return a + b\n' > "$R/sut/pkg/m.py"
  : > "$R/sut/pkg/__init__.py"
  echo 'fakehyp==1.0' > "$R/harness/unit/requirements.txt"
  cat > "$R/harness/unit/a/test_pattern.py" <<'PY'
import os
import fakehyp
from pkg.m import add


def test_adds():
    assert add(1, 1) == 2 and fakehyp.VALUE == 1


class TestEnv:
    def test_env(self):
        assert os.environ["SVC_URL"] == "http://127.0.0.1:4321"
        assert os.environ["FRAMER_SUT"].endswith("/sut")
PY
  printf 'def test_adds():\n    assert True\n\n\ndef test_other():\n    assert True\n' > "$R/harness/unit/b/test_pattern.py"
  printf 'def test_e2e():\n    assert True\n' > "$R/harness/e2e/test_e2e.py"
  # The harness's install, as PY_DEPS: the deps folder and the file.
  printf '#!/usr/bin/env bash\nmkdir -p "$1/fakehyp" && echo "VALUE = 1" > "$1/fakehyp/__init__.py"\n' > "$D/pydeps"
  chmod +x "$D/pydeps"
  bash "$V/verbs.sh" ship install-deps python "$SD" > /dev/null
  printf 'PY_DEPS=%q\n' "$D/pydeps" > "$SD/install-deps.env"
  bash "$V/verbs.sh" ship run-layer pytest "$SD" > /dev/null
}

@test "pytest: the layer alone, two test_pattern.py under importlib, the SUT's import root first and the harness's packages from install-deps' folder, nothing under sut/" {
  need_pytest
  py_repo
  run "$SD/run-layer" unit
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: harness/unit/requirements.txt isn't installed as it stands: run install-deps on the tree with --harness" ]
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  before=$(sut_state)
  run "$SD/run-layer" unit
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cases | sort)" = "$(printf '%s\n' $'harness.unit.a.test_pattern\ttest_adds\tpass' \
    $'harness.unit.a.test_pattern.TestEnv\ttest_env\tpass' $'harness.unit.b.test_pattern\ttest_adds\tpass' \
    $'harness.unit.b.test_pattern\ttest_other\tpass' | sort)" ]
  traced harness.unit.a.test_pattern.TestEnv test_env harness/unit/a/test_pattern.py TestEnv::test_env
  [ "$(sut_state)" = "$before" ]
  [ -z "$(find "$R" -name .pytest_cache -o -name __pycache__)" ]
  # A requirements file that changed since the install is not measured.
  echo 'fakehyp==2.0' > "$R/harness/unit/requirements.txt"
  run "$SD/run-layer" unit
  [ "$status" -eq 2 ]
}

@test "pytest: --ids as node ids, a class's too, --files, a failure exits 1, and a layer with no tests exits 0" {
  need_pytest
  py_repo
  bash "$SD/install-deps" "$R" --harness > /dev/null
  printf '%s\n' 'harness/unit/a/test_pattern.py::TestEnv::test_env' 'b/test_pattern.py::test_other' 'harness/e2e/test_e2e.py::test_e2e' > "$D/ids"
  run "$SD/run-layer" unit --ids "$D/ids"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cases | cut -f1,2 | sort)" = "$(printf 'harness.unit.a.test_pattern.TestEnv\ttest_env\nharness.unit.b.test_pattern\ttest_other')" ]
  run "$SD/run-layer" unit --files harness/unit/b/test_pattern.py
  [ "$status" -eq 0 ]
  [ "$(cases | cut -f2)" = "$(printf 'test_adds\ntest_other')" ]
  printf 'def test_breaks():\n    assert 1 == 2\n' > "$R/harness/unit/test_broken.py"
  run "$SD/run-layer" unit
  [ "$status" -eq 1 ]
  cases | grep -qxP 'harness\.unit\.test_broken\ttest_breaks\tfail'
  mkdir -p "$R/harness/api"
  run "$SD/run-layer" api
  [ "$status" -eq 0 ]
  grep -q 'tests="0"' "$R/harness/results/api.xml"
  # PYTEST_ARGS expands the run's variables at run time.
  printf "PYTEST_ARGS='-k \"other or env\" --rootdir \"\$HARNESS_DIR\"'\n" > "$SD/run-layer.env"
  run "$SD/run-layer" unit --files b/test_pattern.py
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cases | cut -f1,2)" = "$(printf 'unit.b.test_pattern\ttest_other')" ]
}
