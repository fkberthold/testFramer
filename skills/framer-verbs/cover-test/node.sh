#!/usr/bin/env bash
# framer verb body: cover-test on node
# report: lcov
# env: COVER_NODE=node  the node command
# env: COVER_NODE_ARGS=  more node --test flags the tests lane proved, as shell words, such as --import=tsx
# proof: one harness test on main that imports the SUT, as harness/unit/a-test.js, then its name, then OUT under .framer/logs/verbs/cover-test/
#
# Runs one harness test alone under node's own coverage and writes its lcov
# at OUT, every path from the working repo (sut/..., harness/...), with
# its JUnit at $HARNESS_JUNIT (VERBS.md, testFramer-2fw.3). Each JS smoke
# run's agent wrote this as .framer/cover-run. cc-smoke-1's had a syntax
# error, so every TRACE Covers read "error". cc-smoke-2's was never
# invoked, and cc-smoke-3's worked only as a copy of cc-smoke-2's (inv-b
# row 12).
#
# The test runs from sut/, as those cover-runs ran it, with what harness/run
# gives a layer: its variables, .framer/test.env, each support env.sh, and
# js-deps.sh for the harness's own packages and its resolve hook
# (testFramer-6w8.22). js-deps.sh installs only when a harness package.json
# changed since harness/run last installed it. --test-name-pattern picks
# the test by its name, escaped as a regular expression and anchored, so
# "adds" never runs "adds two" too. Node matches a test inside a describe
# by its own name. A name as provenance.py reads it from the source, with
# a quote escaped, loses the backslash first.
#
# Exit 0 when the JUnit shows the test passed and the report names a sut/
# file it ran a line of. 1 when the test didn't run, failed or reached no
# SUT file, with why on the last line. 2 not measured, when node can't run.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../cover-lib.sh"

verb_body() {
  local out junit file name q cwd node pat raw rc
  out=$(cover_abs "$V_OUT") junit=$(cover_abs "$V_JUNIT")
  cover_harness_env "$ROOT"
  file=$ROOT/$V_TEST_FILE
  [[ -f $file ]] || { echo "cover-test: no test file $V_TEST_FILE under $ROOT"; return 1; }
  name=$V_TEST_NAME
  for q in "'" '"' '`'; do name=${name//"\\$q"/$q}; done
  cwd=$FRAMER_SUT node=${COVER_NODE:-node}
  cover_words COVER_NODE_ARGS
  local -a args=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"})
  cover_tool_path "$node" "$cwd"
  (cd "$cwd" && command -v "$node") >/dev/null 2>&1 || verb_not_measured "no $node on PATH, for node's test runner"
  # shellcheck source=/dev/null
  . "$COVER_SKILLS/framer-recon/js-deps.sh" "$HARNESS_DIR" "$HARNESS_DIR/results/deps" "$FRAMER_SUT" "$FRAMER_ROOT/sut" ||
    echo "cover-test: js-deps.sh couldn't install a harness package, so a test that imports one fails" >&2
  pat="^$(cover_rx "$name")\$"
  mkdir -p "$(dirname "$out")" "$(dirname "$junit")"
  raw=$out.node.info
  rm -f "$raw" "$junit" "$out"
  (cd "$cwd" && "$node" --test --experimental-test-coverage ${args[@]+"${args[@]}"} --test-name-pattern="$pat" \
    --test-reporter=lcov --test-reporter-destination="$raw" \
    --test-reporter=junit --test-reporter-destination="$junit" "$file")
  rc=$?
  if [[ ! -s $raw && ! -s $junit ]]; then
    verb_not_measured "node --test wrote no report and no JUnit, exit $rc"
  fi
  if [[ -s $raw ]]; then
    cover_norm "$raw" "$cwd" "$ROOT" "$out" || echo "cover-test: covnorm.py couldn't read node's report" >&2
  fi
  rm -f "$raw"
  cover_verdict "$out" "$junit" "$name" node
}

verb_main cover-test "$@"
