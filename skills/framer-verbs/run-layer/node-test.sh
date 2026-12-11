#!/usr/bin/env bash
# framer verb body: run-layer on node-test
# env: NODE=node  the node command
# env: NODE_ARGS=  more arguments for node --test, as shell words, such as --experimental-strip-types or --test-concurrency=1
# env: NODE_TEST_GLOB=  the layer's test file globs from harness/<layer>/, as shell words. Empty takes node's own (*.test.js, *-test.js, test/**/*.js and the rest)
# proof: run-layer on a layer that holds node:test tests: exit 0 or 1, and $HARNESS_JUNIT lists each test with its file
#
# run-layer for a node:test layer (testFramer-2fw.4, VERBS.md). It runs
# node --test from harness/<layer>/ on the layer's tests, the --files given
# or the --ids given, and writes JUnit to $HARNESS_JUNIT through
# node-junit.mjs beside this file, which names each case's file. node's
# spec report goes to stdout. Layer runners were improvised in 4 of 4 runs,
# and cc-smoke-1's hid 14 of 15 tests from the trace
# (handoffs/evidence-2026-12-11/inv-b, row 14).
#
# --ids takes the trace's file::name lines. node runs once a file, with
# each of its names as an anchored --test-name-pattern, so a name in one
# file never picks a test in another. node matches a pattern against a
# test's own name or its describe path, so a test in a describe block is
# picked by its own name, as provenance.py names it.
#
# It installs nothing (VERBS.md rule 5). harness/package.json and
# harness/<layer>/package.json come from install-deps --harness's folder,
# harness/results/deps, through js-deps.sh's resolve hook on NODE_OPTIONS,
# as harness/run loads it. A pin not installed as it stands is not measured.
# Exit 0 when every test passed or none ran, 1 on a failure.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../deps-lib.sh"
JSDEPS=$here/../../framer-recon/js-deps.sh
REPORTER=$here/node-junit.mjs

# The harness's packages through js-deps.sh's hook, and the tree's sut/ and
# main's, since a worktree's sut/ has no node_modules, as harness/run does.
# A harness path that isn't a folder makes js-deps.sh install nothing and
# only export the folders it's given.
layer_js_deps() {
  local file dir sum dirs=()
  while IFS=$'\t' read -r file dir sum; do
    [[ -d $dir/node_modules && $sum == "$(cat "$dir/.js-deps.sha" 2>/dev/null)" ]] ||
      verb_not_measured "$file isn't installed as it stands: run install-deps on the tree with --harness"
    dirs+=("$dir")
  done < <(deps_js_pins "$HARNESS_DIR" "$DEPS" "$V_LAYER")
  ((${#dirs[@]})) || [[ -f $FRAMER_SUT/package.json ]] || return 0
  [[ -f $JSDEPS ]] || verb_not_measured "the rig's framer-recon/js-deps.sh is missing"
  # shellcheck source=/dev/null
  . "$JSDEPS" /dev/null "$DEPS" ${dirs[@]+"${dirs[@]}"} "$FRAMER_SUT" "$FRAMER_ROOT/sut"
}

# A test's name as a regular expression that matches only it.
name_pattern() {
  printf '^%s$' "$(sed 's/[][\\^$.|?*+(){}/]/\\&/g' <<<"$1")"
}

# $HARNESS_JUNIT from the reporter's cases: one suite, the layer.
write_junit() {
  local n f s
  n=$(cat "$@" | grep -c '<testcase ')
  f=$(cat "$@" | grep -c '<failure ')
  s=$(cat "$@" | grep -c '<skipped ')
  {
    printf '<?xml version="1.0" encoding="utf-8"?>\n<testsuites tests="%d" failures="%d" skipped="%d">\n' "$n" "$f" "$s"
    printf '<testsuite name="harness/%s" tests="%d" failures="%d" errors="0" skipped="%d">\n' "$V_LAYER" "$n" "$f" "$s"
    cat "$@"
    printf '</testsuite>\n</testsuites>\n'
  } > "$HARNESS_JUNIT"
}

verb_body() {
  local base=() frags=() frag t u f rc=0 pats=()
  local -A seen=()
  layer_env
  layer_pick
  layer_none_picked && return 0
  NODE=${NODE:-node}
  command -v "$NODE" > /dev/null 2>&1 || verb_not_measured "$NODE isn't on PATH"
  [[ -f $REPORTER ]] || verb_not_measured "the rig's run-layer/node-junit.mjs is missing"
  layer_js_deps
  deps_words "${NODE_ARGS:-}"
  base=("$NODE" --test ${WORDS[@]+"${WORDS[@]}"} --test-reporter=spec --test-reporter-destination=stdout --test-reporter="$REPORTER")
  if [[ -n $V_IDS ]]; then
    for t in "${TESTS[@]}"; do
      f=${t%%$'\t'*}
      [[ -z ${seen[$f]:-} ]] || continue
      seen[$f]=1 pats=()
      for u in "${TESTS[@]}"; do
        [[ ${u%%$'\t'*} == "$f" ]] && pats+=("--test-name-pattern=$(name_pattern "${u#*$'\t'}")")
      done
      frag=$(mktemp "${TMPDIR:-/tmp}/run-layer.XXXXXX")
      frags+=("$frag")
      (cd "$LAYER_DIR" && "${base[@]}" --test-reporter-destination="$frag" "${pats[@]}" "$f") || rc=1
    done
  else
    if ((PICKED)); then WORDS=("${TESTS[@]}"); else deps_words "${NODE_TEST_GLOB:-}"; fi
    frag=$(mktemp "${TMPDIR:-/tmp}/run-layer.XXXXXX")
    frags+=("$frag")
    (cd "$LAYER_DIR" && "${base[@]}" --test-reporter-destination="$frag" ${WORDS[@]+"${WORDS[@]}"}) || rc=1
  fi
  write_junit "${frags[@]}"
  rm -f "${frags[@]}"
  return "$rc"
}

verb_main run-layer "$@"
