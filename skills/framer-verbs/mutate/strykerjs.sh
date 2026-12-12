#!/usr/bin/env bash
# framer verb body: mutate on strykerjs
# env: STRYKER_CMD=npx --no-install stryker  the Stryker command, run from the copy
# env: MUTATE_RUNNER=tap  StrykerJS's test runner: tap (node:test), mocha, jest, vitest or command
# env: MUTATE_SUT_TESTS=  globs of the SUT's own test files, space separated (empty: the runner's default)
# env: MUTATE_HARNESS_TESTS=harness/**/*.@(test|spec).@(js|mjs|cjs|ts|mts|cts|jsx|tsx) harness/**/*-test.@(js|mjs|cjs|ts|mts|cts)  globs of the merged harness tests in the copy
# env: MUTATE_NODE_ARGS=  node args for the tap runner, such as --import tsx. The body always adds --test-reporter=tap
# env: MUTATE_COVERAGE=perTest  StrykerJS's coverageAnalysis
# env: MUTATE_CONCURRENCY=3  Stryker workers, half the VM's cores
# env: MUTATE_TIMEOUT_MS=5000  StrykerJS's timeoutMS a mutant
# env: MUTATE_TIMEOUT_FACTOR=1.5  StrykerJS's timeoutFactor
# env: MUTATE_SECONDS=  a cap on one call's wall time (empty: none)
# env: MUTATE_PREFLIGHT_CMD=  the preflight: a command run from the copy, the test files its "$@", writing JUnit to $JUNIT (empty: the body's own for tap, vitest, and jest with jest-junit in the copy)
# env: MUTATE_PREFLIGHT_SECONDS=600  a cap on each preflight run
# env: MUTATE_STRYKER_CONFIG=  JSON merged into each run's config, such as {"mochaOptions":{"require":["tsx"]}}
# env: MUTATE_JS_DEPS=  the folder js-deps.sh installs the harness's packages in (empty: deps/js beside the copy)
# env: MUTATION_DIR=  the mutation lane's folder, with strykerjs/listing.json (empty: $ROOT/.framer/logs/mutation)
# proof: mutate on the mutation copy with --tests sut and the first catalog id: exit 0 and an id TAB status line
#
# The StrykerJS body of mutate (VERBS.md, testFramer-2fw.2). In all three
# JS smoke runs the lane wrote its own per-id runner, and it broke each
# time: after FAILED in cc-smoke-1, never ran in cc-smoke-2, mostly exit
# 124 in cc-smoke-3 (inv-b rows 8-11). This one runs the given catalog ids
# in one StrykerJS call, each as a mutate range around its place, and maps
# every result back to its catalog id by file, place, mutator and
# replacement through list-mutants' listing. Statuses stay in the copy's
# .stryker-lane/results.tsv under a hash of the copy's inputs, so --results
# prints them and a changed harness reruns them. Each call's report, with
# stable ids, goes to .stryker-lane/reports/ for killmatrix.py mte.
#
# --tests harness runs the merged harness tests with the harness's packages
# loadable, as harness/run and mutinc.sh run them: js-deps.sh's hook on
# NODE_OPTIONS, unless the caller put it there. In cc-smoke-1 the copy ran
# plain node, fast-check never loaded, and every job failed its preflight
# (testFramer-6w8.22). With ROOT's .framer and no caller that sourced it,
# sut-env.sh loads the SUT's test.env first, as stryker.py run does.
# --preflight writes JUnit to $JUNIT when the caller sets it, as
# mutinc.sh's preflight reads it. Its config goes in the copy's
# .stryker-lane/, never in sut/. strykerjs.py beside lib.sh does the work.
#
# Another runner is one setting away: MUTATE_RUNNER=mocha, jest or vitest
# with its @stryker-mutator plugin in the copy. vitest's preflight runs
# vitest with its junit reporter, and jest's runs jest-junit when the copy
# has it. For mocha, or jest without it, MUTATE_PREFLIGHT_CMD gives a
# preflight with JUnit, such as
# 'npx --no-install mocha --reporter xunit --reporter-option output="$JUNIT" "$@"'.
# --tests harness on vitest runs with a vitest config mutate writes in the
# copy's .stryker-lane/: the project's own, with only the harness globs
# included. In ts-smoke-1 the project's include matched no harness test
# (testFramer-2fw.13).
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
recon=$here/../../framer-recon
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../strykerjs-env.sh"

verb_body() {
  : "${STRYKER_CMD:=$STRYKERJS_CMD_DEFAULT}" "${MUTATE_RUNNER:=tap}" "${MUTATE_SUT_TESTS:=}"
  : "${MUTATE_HARNESS_TESTS:=harness/**/*.@(test|spec).@(js|mjs|cjs|ts|mts|cts|jsx|tsx) harness/**/*-test.@(js|mjs|cjs|ts|mts|cts)}"
  : "${MUTATE_NODE_ARGS:=}" "${MUTATE_COVERAGE:=perTest}" "${MUTATE_CONCURRENCY:=3}" "${MUTATE_TIMEOUT_MS:=5000}"
  : "${MUTATE_TIMEOUT_FACTOR:=1.5}" "${MUTATE_SECONDS:=}" "${MUTATE_PREFLIGHT_CMD:=}" "${MUTATE_PREFLIGHT_SECONDS:=600}"
  : "${MUTATE_STRYKER_CONFIG:=}" "${MUTATE_JS_DEPS:=}"
  export STRYKER_CMD MUTATE_RUNNER MUTATE_SUT_TESTS MUTATE_HARNESS_TESTS MUTATE_NODE_ARGS MUTATE_COVERAGE \
    MUTATE_CONCURRENCY MUTATE_TIMEOUT_MS MUTATE_TIMEOUT_FACTOR MUTATE_SECONDS MUTATE_PREFLIGHT_CMD \
    MUTATE_PREFLIGHT_SECONDS MUTATE_STRYKER_CONFIG
  [[ -d $V_COPY ]] || verb_not_measured "no copy at $V_COPY"
  local copy listing
  copy=$(cd "$V_COPY" && pwd)
  listing=$(realpath -m "${MUTATION_DIR:-$ROOT/.framer/logs/mutation}/strykerjs/listing.json")
  [[ -z ${JUNIT:-} || $JUNIT == /* ]] || export JUNIT=$PWD/$JUNIT
  if [[ $V_MODE != results ]]; then
    strykerjs_ready "$copy" "$MUTATE_RUNNER"
    if [[ -z ${FRAMER_TREE:-} && -d $ROOT/.framer ]]; then
      # shellcheck source=/dev/null
      . "$recon/sut-env.sh" "$ROOT" || verb_not_measured "the SUT's .framer/test.env didn't load"
    fi
    if [[ $V_TESTS == harness && ${NODE_OPTIONS:-} != *js-deps.mjs* && -d $copy/harness ]]; then
      # shellcheck source=/dev/null
      . "$recon/js-deps.sh" "$copy/harness" "${MUTATE_JS_DEPS:-$(dirname "$copy")/deps/js}" >&2 ||
        verb_not_measured "the harness's test packages didn't install for the copy (js-deps.sh, above)"
    fi
    if [[ $V_TESTS == harness ]]; then
      # What harness/run gives a layer, with the copy's root as the SUT,
      # since the copy holds the SUT there and no sut/. Each support env.sh
      # runs once here, and strykerjs-harness.mjs points the SUT paths at
      # each node process's working directory: StrykerJS's sandbox, which
      # holds the mutated code (testFramer-2fw.2). In cc-smoke-4 a harness
      # test that loads the SUT by $FRAMER_SUT crashed at import.
      export HARNESS_DIR=$copy/harness HARNESS_TREE=$copy FRAMER_SUT=$copy FRAMER_TREE=$copy
      export FRAMER_ROOT=${FRAMER_ROOT:-$ROOT} HARNESS_RUN_ID=${HARNESS_RUN_ID:-mut$$}
      export HARNESS_RESULTS=${HARNESS_RESULTS:-$copy/.stryker-lane/harness-results}
      mkdir -p "$HARNESS_RESULTS"
      local e
      set +u
      for e in "$copy"/harness/support/*/env.sh; do
        # shellcheck source=/dev/null
        [[ ! -f $e ]] || . "$e" >&2 || verb_not_measured "${e#"$copy"/} failed, so no harness test can run"
      done
      set -u
      local pre
      pre=$(cd "$here/.." && pwd)/strykerjs-harness.mjs
      export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--import=$pre"
    fi
  fi
  cd "$copy" && python3 "$here/../strykerjs.py" mutate "$listing" "$V_TESTS" "$V_MODE" ${V_MUTANTS[@]+"${V_MUTANTS[@]}"}
}

verb_main mutate "$@"
