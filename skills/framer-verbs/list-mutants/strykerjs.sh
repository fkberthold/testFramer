#!/usr/bin/env bash
# framer verb body: list-mutants on strykerjs
# env: STRYKER_CMD=npx --no-install stryker  the Stryker command, run from the copy
# env: LIST_CONCURRENCY=3  Stryker workers in a listing run
# env: LIST_STRYKER_CONFIG=  JSON merged into each listing config, such as {"mutator":{"excludedMutations":["StringLiteral"]}}
# proof: list-mutants on the mutation copy with a targets file naming one small sut/ JS or TS file and --until ten minutes on: exit 0 and a catalog row a mutant
#
# The StrykerJS body of list-mutants (VERBS.md, testFramer-2fw.2). In all
# three JS smoke runs the mutation lane wrote its own Stryker driver and
# result parser, with four id schemes among them (inv-b rows 1-7). This one
# runs StrykerJS once a target with a no-op test command, so no test runs
# and every mutant shows in the report with its place, and gives each the
# stable id <path under sut>#<line>:<col>:<Mutator>:<n>. It writes
# DIR/catalog.tsv, DIR/gen.tsv, and under DIR/strykerjs/ each target's
# report and log and listing.json, which mutate and apply-mutant map ids
# through. Its config goes in the copy's .stryker-lane/, never in sut/.
# strykerjs.py beside lib.sh does the work and says how.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../strykerjs-env.sh"

verb_body() {
  : "${STRYKER_CMD:=$STRYKERJS_CMD_DEFAULT}" "${LIST_CONCURRENCY:=3}" "${LIST_STRYKER_CONFIG:=}"
  export STRYKER_CMD LIST_CONCURRENCY LIST_STRYKER_CONFIG
  [[ -d $V_COPY ]] || verb_not_measured "no copy at $V_COPY"
  [[ -f $V_TARGETS ]] || verb_not_measured "no targets file at $V_TARGETS"
  local copy targets out
  copy=$(cd "$V_COPY" && pwd)
  targets=$(realpath "$V_TARGETS")
  mkdir -p "$V_OUT" || verb_not_measured "can't write $V_OUT"
  out=$(cd "$V_OUT" && pwd)
  strykerjs_ready "$copy"
  cd "$copy" && python3 "$here/../strykerjs.py" list "$targets" "$V_UNTIL" "$out"
}

verb_main list-mutants "$@"
