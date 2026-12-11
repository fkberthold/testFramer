#!/usr/bin/env bash
# framer verb body: cover-suite on node
# env: COVER_NODE=node  the node command
# env: COVER_NODE_ARGS=  more node --test flags the tests lane proved, as shell words, such as --import=tsx
# env: COVER_SUT_TESTS=  the SUT's test files or globs from sut/, as shell words (empty: node --test's own search)
# proof: the SUT's own suite: the working repo's absolute path, then --out and a folder under .framer/logs/verbs/cover-suite/
#
# Runs a whole suite under node's own coverage and writes DIR/lcov.info,
# every path from the tree (sut/..., harness/...), DIR/cov.tsv in
# cov2tsv.sh's form for sut/ files, DIR/junit.xml, DIR/run.log and the
# SUBPROCESS: line (VERBS.md, testFramer-2fw.3). The suite is the SUT's
# own, run from <tree>/sut as the coverage lane runs it, with sut-env.sh's
# test.env. With --harness it's the harness tests on the tree's git, as
# trace.py lists them, with what harness/run gives a layer and js-deps.sh
# for the harness's own packages (testFramer-6w8.22). --ids runs the tests
# it names, by --test-name-pattern when every line names a test.
#
# Tests .framer/deselect.txt and slow.txt name leave the SUT's run by
# --test-skip-pattern, as sut-env.sh leaves them out of a pytest run, unless
# --ids names them. node's coverage follows a node child process, which
# inherits NODE_V8_COVERAGE, so a CLI test's child counts. A child in
# another language doesn't.
#
# --combine reads not measured. node's lcov numbers each branch by its
# place in that run's list of ranges, so two runs' branches can't be added
# by id. cc-smoke-3's gain.md read after 1081 of 1084 that way
# (testFramer-6w8.29). gain.sh then counts a line covered after unless
# both runs missed it.
#
# Exit 0 with a non-empty cov.tsv, whether or not each test passed, since a
# failing test still ran its lines. 2 not measured with why: no node, no
# test ran, or no sut/ file in the report.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../cover-lib.sh"

verb_body() {
  local tree out cwd node rc n f line pat='' skip='' list
  local -a files=() names=() skips=()
  [[ -d $V_TREE ]] || verb_usage "no tree at $V_TREE"
  tree=$(cd "$V_TREE" && pwd) out=$(cover_abs "$V_OUT")
  mkdir -p "$out" && : > "$out/run.log"
  rm -f "$out/lcov.node.info" "$out/lcov.info" "$out/junit.xml" "$out/cov.tsv" "$out/subprocess.txt"
  ((${#V_COMBINE[@]} == 0)) ||
    verb_not_measured "node's coverage can't combine runs: its lcov numbers each branch by its place in one run's list (testFramer-6w8.29)"
  [[ -z $V_IDS ]] || cover_ids "$tree" "$(cover_abs "$V_IDS")"
  cwd=$tree/sut node=${COVER_NODE:-node}
  [[ -d $cwd ]] || verb_not_measured "no sut/ in $tree"
  # The tree's own variables, never a caller's from another tree.
  unset HARNESS_DIR HARNESS_TREE FRAMER_TREE FRAMER_SUT FRAMER_ROOT
  if ((V_HARNESS)); then
    cover_harness_env "$tree"
    if [[ -n $V_IDS ]]; then
      files=("${COVER_ID_FILES[@]}")
    else
      while IFS= read -r f; do
        [[ $f =~ \.[cm]?[jt]sx?$ ]] && files+=("$tree/$f")
      done < <(cover_harness_files "$tree")
      ((${#files[@]})) || verb_not_measured "no JS harness test on $tree's git"
    fi
  else
    # shellcheck source=/dev/null
    . "$COVER_SKILLS/framer-recon/sut-env.sh" "$tree" ${V_IDS:+--slow} || verb_not_measured "$tree/.framer/test.env failed"
    if [[ -n $V_IDS ]]; then
      files=("${COVER_ID_FILES[@]}")
    else
      cover_words COVER_SUT_TESTS
      files=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"})
      for list in "${FRAMER_DESELECT:-}" "${FRAMER_SLOW:-}"; do
        [[ -s $list ]] || continue
        while IFS= read -r line || [[ -n $line ]]; do
          [[ -z ${line//[[:space:]]/} ]] || skips+=("$(cover_rx "${line##*::}")")
        done < "$list"
      done
      if ((${#skips[@]})); then skip="^($(IFS='|'; echo "${skips[*]}"))\$"; fi
    fi
  fi
  if [[ -n $V_IDS ]] && ((!COVER_ID_BARE)); then
    for f in "${COVER_ID_NAMES[@]}"; do names+=("$(cover_rx "$f")"); done
    pat="^($(IFS='|'; echo "${names[*]}"))\$"
  fi
  if ((V_HARNESS)); then
    # shellcheck source=/dev/null
    . "$COVER_SKILLS/framer-recon/js-deps.sh" "$HARNESS_DIR" "$HARNESS_DIR/results/deps" "$FRAMER_SUT" "$FRAMER_ROOT/sut" 2>> "$out/run.log" ||
      echo "cover-suite: js-deps.sh couldn't install a harness package, see $out/run.log" >&2
  fi
  cover_words COVER_NODE_ARGS
  local -a args=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"})
  cover_tool_path "$node" "$cwd"
  (cd "$cwd" && command -v "$node") >/dev/null 2>&1 || verb_not_measured "no $node on PATH, for node's test runner"
  (cd "$cwd" && "$node" --test --experimental-test-coverage ${args[@]+"${args[@]}"} \
    ${pat:+--test-name-pattern="$pat"} ${skip:+--test-skip-pattern="$skip"} \
    --test-reporter=lcov --test-reporter-destination="$out/lcov.node.info" \
    --test-reporter=junit --test-reporter-destination="$out/junit.xml" \
    ${files[@]+"${files[@]}"}) >> "$out/run.log" 2>&1
  rc=$?
  n=$(cover_cases "$out/junit.xml" "$cwd")
  ((n > 0)) || verb_not_measured "no test ran, node exit $rc: $(grep -v '^[[:space:]]*$' "$out/run.log" | tail -n 1)"
  [[ -s $out/lcov.node.info ]] || verb_not_measured "node wrote no lcov report, exit $rc, see $out/run.log"
  cover_norm "$out/lcov.node.info" "$cwd" "$tree" "$out/lcov.info" ||
    verb_not_measured "covnorm.py couldn't read node's report"
  rm -f "$out/lcov.node.info"
  echo "tests: $n ran, node exit $rc, log $out/run.log"
  cover_subprocess "$out" "coverage includes node child processes via NODE_V8_COVERAGE, a child in another language is a blind spot"
  cover_tsv "$out/lcov.info" "$tree" "$out"
}

verb_main cover-suite "$@"
