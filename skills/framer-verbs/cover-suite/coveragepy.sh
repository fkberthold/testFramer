#!/usr/bin/env bash
# framer verb body: cover-suite on coveragepy
# env: COVER_PYTHON=python3  the python that imports coverage and pytest, run from sut/, as shell words, such as uv run --with coverage --with pytest python
# env: COVER_RCFILE=  a coverage config file (empty: subcov.sh's when recon/coverage.md says coverage follows subprocesses)
# env: COVER_PYTEST_ARGS=  more pytest arguments the tests lane proved, as shell words
# env: COVER_SOURCE=  coverage run --source, the SUT's packages, as the lane's --cov= (empty: the coverage config's)
# env: COVER_SUT_TESTS=  the SUT's test paths from sut/, as shell words (empty: pytest's own search)
# proof: the SUT's own suite: the working repo's absolute path, then --out and a folder under .framer/logs/verbs/cover-suite/
#
# Runs a whole suite under coverage.py with branches, as `coverage run
# --branch -m pytest`, and writes DIR/coverage.json, every path from the
# tree (sut/..., harness/...), DIR/cov.tsv in cov2tsv.sh's form for sut/
# files, the data file DIR/.coverage, DIR/junit.xml, DIR/run.log and the
# SUBPROCESS: line (VERBS.md, testFramer-2fw.3). The suite is the SUT's
# own, run from <tree>/sut with sut-env.sh, which leaves out the tests
# .framer/deselect.txt and slow.txt name, as the coverage lane's baseline
# did. With --harness it's each harness layer's folder that holds a test on
# the tree's git, as its own test path, with --import-mode=importlib, since
# two layers' test_pattern.py clash otherwise and pytest takes
# pytest_plugins only from a folder it was given (framer-recon-mutation's
# inc-setup). They get what harness/run gives a layer. --ids runs the
# pytest ids it names, slow ones included.
#
# --combine adds each DATA file, such as recon's .framer/logs/coverage/.coverage,
# to this run's data with --keep, so cov.tsv counts both and DATA stays.
# When recon/coverage.md has a `SUBPROCESS: coverage includes` line the run
# takes the same rig config, so a CLI the tests start is measured.
#
# Exit 0 with a non-empty cov.tsv, whether or not each test passed, since a
# failing test still ran its lines. 2 not measured with why: no coverage or
# pytest, no test ran, or no sut/ file in the report.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../cover-lib.sh"

verb_body() {
  local tree out cwd data rc n f d
  local -a targets=() combine=() src=() rcf=()
  [[ -d $V_TREE ]] || verb_usage "no tree at $V_TREE"
  tree=$(cd "$V_TREE" && pwd) out=$(cover_abs "$V_OUT")
  mkdir -p "$out" && : > "$out/run.log"
  rm -f "$out/coverage.json" "$out/junit.xml" "$out/cov.tsv" "$out/subprocess.txt"
  for f in ${V_COMBINE[@]+"${V_COMBINE[@]}"}; do
    f=$(cover_abs "$f")
    [[ -f $f ]] || verb_not_measured "no coverage data at $f to combine"
    combine+=("$f")
  done
  [[ -z $V_IDS ]] || cover_ids "$tree" "$(cover_abs "$V_IDS")"
  cwd=$tree/sut
  [[ -d $cwd ]] || verb_not_measured "no sut/ in $tree"
  # The tree's own variables, never a caller's from another tree.
  unset HARNESS_DIR HARNESS_TREE FRAMER_TREE FRAMER_SUT FRAMER_ROOT
  if ((V_HARNESS)); then
    cover_harness_env "$tree"
    cover_sut_py
    if [[ -n $V_IDS ]]; then
      targets=("${COVER_IDS[@]}")
    else
      while IFS= read -r d; do targets+=("$tree/$d"); done < <(
        cover_harness_files "$tree" | grep '\.py$' | sed -E 's#^(harness/[^/]+)/.*#\1#' | awk '!seen[$0]++')
      ((${#targets[@]})) || verb_not_measured "no Python harness test on $tree's git"
    fi
    targets=(--import-mode=importlib "${targets[@]}")
  else
    # shellcheck source=/dev/null
    . "$COVER_SKILLS/framer-recon/sut-env.sh" "$tree" ${V_IDS:+--slow} || verb_not_measured "$tree/.framer/test.env failed"
    if [[ -n $V_IDS ]]; then
      targets=("${COVER_IDS[@]}")
    else
      cover_words COVER_SUT_TESTS
      targets=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"})
    fi
  fi
  cover_py_setup "$cwd"
  [[ -z $COVER_RC ]] || rcf=(--rcfile="$COVER_RC")
  [[ -z ${COVER_SOURCE:-} ]] || src=(--source="$COVER_SOURCE")
  cover_words COVER_PYTEST_ARGS
  local -a args=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"})
  data=$out/.coverage
  for f in "$data" "$data".*; do [[ ! -e $f ]] || rm -f "$f"; done
  # shellcheck disable=SC2153 # cover_py_setup sets COVER_PY
  (cd "$cwd" && COVERAGE_FILE=$data "${COVER_PY[@]}" -m coverage run --branch ${rcf[@]+"${rcf[@]}"} ${src[@]+"${src[@]}"} \
    -m pytest -p no:cacheprovider ${args[@]+"${args[@]}"} --junitxml="$out/junit.xml" \
    ${targets[@]+"${targets[@]}"}) >> "$out/run.log" 2>&1
  rc=$?
  n=$(cover_cases "$out/junit.xml")
  ((n > 0)) || verb_not_measured "no test ran, pytest exit $rc: $(grep -v '^[[:space:]]*$' "$out/run.log" | tail -n 1)"
  cover_py_report "$cwd" "$data" "$out/coverage.json" "$tree" ${combine[@]+"${combine[@]}"} 2>> "$out/run.log" ||
    verb_not_measured "coverage couldn't write its report, see $out/run.log"
  echo "tests: $n ran, pytest exit $rc, log $out/run.log"
  if [[ -n $COVER_RC ]]; then
    cover_subprocess "$out" "coverage includes Python subprocesses via ${COVER_RC#"$ROOT"/}"
  else
    cover_subprocess "$out" "blind spot, coverage.py measures the test process only, with no rig subprocess config"
  fi
  cover_tsv "$out/coverage.json" "$tree" "$out"
}

verb_main cover-suite "$@"
