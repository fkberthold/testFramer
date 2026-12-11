#!/usr/bin/env bash
# framer verb body: cover-test on coveragepy
# report: json
# env: COVER_PYTHON=python3  the python that imports coverage and pytest, run from sut/, as shell words, such as uv run --with coverage --with pytest python
# env: COVER_RCFILE=  a coverage config file (empty: subcov.sh's when recon/coverage.md says coverage follows subprocesses)
# env: COVER_PYTEST_ARGS=  more pytest arguments the tests lane proved, as shell words
# proof: one harness test on main that imports the SUT, as harness/unit/test_m.py, then its name, then OUT under .framer/logs/verbs/cover-test/
#
# Runs one harness test alone under coverage.py with branches, as
# `coverage run --branch -m pytest <file>::<name>`, and writes the JSON
# report at OUT, every path from the working repo (sut/..., harness/...),
# with pytest's JUnit at $HARNESS_JUNIT (VERBS.md, testFramer-2fw.3). Each
# run's agent wrote this as .framer/cover-run (inv-b row 12).
#
# The test runs from sut/, where the coverage lane's command ran, with
# what harness/run gives a layer: its variables, .framer/test.env, each
# support env.sh, and the SUT's import root first on PYTHONPATH. When
# recon/coverage.md has a `SUBPROCESS: coverage includes` line, the run
# takes the same rig config, so a CLI the test starts is measured too.
# The data files go beside OUT, and pytest keeps no cache, so sut/ is left
# as it was (VERBS.md rule 4).
#
# Exit 0 when the JUnit shows the test passed and the report names a sut/
# file it ran a line of. 1 when the test didn't run, failed or reached no
# SUT file, with why on the last line. 2 not measured, when the python
# can't import coverage and pytest or the subprocess config is missing.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../cover-lib.sh"

verb_body() {
  local out junit cwd data rc f
  out=$(cover_abs "$V_OUT") junit=$(cover_abs "$V_JUNIT")
  cover_harness_env "$ROOT"
  cover_sut_py
  [[ -f $ROOT/$V_TEST_FILE ]] || { echo "cover-test: no test file $V_TEST_FILE under $ROOT"; return 1; }
  cwd=$FRAMER_SUT
  cover_py_setup "$cwd"
  cover_words COVER_PYTEST_ARGS
  local -a args=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"}) rcf=()
  [[ -z $COVER_RC ]] || rcf=(--rcfile="$COVER_RC")
  mkdir -p "$(dirname "$out")" "$(dirname "$junit")"
  data=$out.coverage
  for f in "$data" "$data".*; do [[ ! -e $f ]] || rm -f "$f"; done
  rm -f "$junit" "$out"
  # shellcheck disable=SC2153 # cover_py_setup sets COVER_PY
  (cd "$cwd" && COVERAGE_FILE=$data "${COVER_PY[@]}" -m coverage run --branch ${rcf[@]+"${rcf[@]}"} \
    -m pytest -p no:cacheprovider ${args[@]+"${args[@]}"} --junitxml="$junit" "$ROOT/$V_TEST_FILE::$V_TEST_NAME")
  rc=$?
  if [[ ! -s $junit ]] && ! cover_any "$data" "$data".*; then
    verb_not_measured "coverage run wrote no data and pytest no JUnit, exit $rc"
  fi
  cover_py_report "$cwd" "$data" "$out" "$ROOT" || echo "cover-test: coverage json wrote no report" >&2
  for f in "$data" "$data".*; do [[ ! -e $f ]] || rm -f "$f"; done
  cover_verdict "$out" "$junit" "$V_TEST_NAME" pytest
}

verb_main cover-test "$@"
