#!/usr/bin/env bash
# framer verb body: mutate on mutmut
# env: MUTMUT_PYTHON=<copy>/.venv/bin/python  the python that imports mutmut, split on spaces, run from the copy
# env: MUTMUT_VERSION=  the mutmut version recon recorded, such as 3.8.1, checked when set
# env: MUTMUT_CHILDREN=  mutmut's --max-children, empty for half the cores, 1 when the tests share a service
# env: MUTMUT_ENV=<copy>/../mutsub.env  the env file mutsub.sh wrote, loaded before each mutmut command when it exists
# env: MUTMUT_SUT_ENV_FLAGS=  flags for sut-env.sh, such as --git when the SUT's tests read git
# proof: mutate on the copy list-mutants made, with --tests for the tests its [tool.mutmut] selects and the catalog's first id, which prints that id and its status
#
# Runs mutmut on named mutants in the mutation copy, as the per-merge
# INC_CMD ran it in the Python run bp-pc2, where it held (testFramer-2fw.2):
# sut-env.sh for the SUT's test env and deselects, mutsub.env loaded, then
# `mutmut run --max-children N <ids>` from the copy. The caller's own env
# stays the caller's, such as mutinc.sh's devbox env and inc/deps.
#
# Run: prints `id TAB status` for each id asked, from `mutmut results --all
# true`, in mutants.sh rows' words. An id mutmut never ran is not-checked.
# mutmut's clean run failing (`failed to collect stats` or `Failed to run
# clean test`) exits 3 with `baseline TAB fail` and pytest's FAILED and
# ERROR lines. Any other failure is not measured with its why.
# --results: the stored statuses, every id when none is asked. No run.
# --preflight: the selected tests once, unmutated, as mutinc.sh's
# pf_default runs them: pytest in mutants/ with MUTANT_UNDER_TEST naming no
# mutant, so every function runs its original from mutants/. JUnit to
# $JUNIT when the caller set it. `preflight TAB pass`, or exit 3 with
# `preflight TAB fail` and each failing test's line.
#
# --tests: mutmut's test set is the copy's [tool.mutmut] selection. The
# verb checks it and never switches it. Every selected path under harness/
# is the harness, none is the SUT's tests. Another --tests than the copy's
# is not measured, since only the mutation lane sets a copy up for the
# harness (PHASE after step 1, inc-setup step 2).
#
# The tool's output goes to stderr, so a caller that merges the streams,
# as mutbatch.sh and deselect-loop.sh do, reads it as before.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../mutmut-lib.sh"

# pytest in mutants/, from a python started in the copy. `uv run` started
# in mutants/ would take mutants/pyproject.toml for its project, so the
# python changes folder itself and puts that folder first on sys.path,
# as `cd mutants && python -m pytest` does.
PYTEST_IN_MUTANTS='import os, sys
os.chdir("mutants")
sys.path[0] = os.getcwd()
import pytest
sys.exit(pytest.main(sys.argv[1:]))'

# What the copy's [tool.mutmut] selects: kind TAB the selection.
selects() {
  python3 - "$MM_COPY/pyproject.toml" <<'PY'
import sys, tomllib
try:
    with open(sys.argv[1], "rb") as f:
        conf = tomllib.load(f).get("tool", {}).get("mutmut")
except (OSError, tomllib.TOMLDecodeError) as e:
    print(f"none\tcan't read {sys.argv[1]}: {e}")
    sys.exit()
if conf is None:
    print(f"none\tno [tool.mutmut] in {sys.argv[1]}")
    sys.exit()
sel = [str(a) for a in conf.get("pytest_add_cli_args_test_selection", [])]
paths = [a for a in sel if not a.startswith("-")]
h = [a for a in paths if a.rstrip("/") == "harness" or a.startswith("harness/")]
kind = "harness" if h and len(h) == len(paths) else ("mixed" if h else "sut")
print(f"{kind}\t{' '.join(sel) or 'none, so pytest finds the tests'}")
PY
}

check_tests() {
  local s kind sel
  s=$(selects)
  kind=${s%%$'\t'*} sel=${s#*$'\t'}
  case $kind in
    none) verb_not_measured "$sel" ;;
    mixed) verb_not_measured "the copy's [tool.mutmut] selects harness and SUT tests together: $sel" ;;
  esac
  [[ $kind == "$V_TESTS" ]] ||
    verb_not_measured "--tests $V_TESTS, but the copy's [tool.mutmut] selects the $([[ $kind == sut ]] && echo "SUT's tests" || echo harness): $sel"
}

# Each id asked, or every id with none asked, and its status from RESULTS.
pick() {
  local res=$1
  shift
  if (($# == 0)); then cat "$res"; return; fi
  printf '%s\n' "$@" | awk -F'\t' -v OFS='\t' '
    FILENAME == ARGV[1] { st[$1] = $2; next }
    NF && !seen[$1]++ { print $1, ($1 in st ? st[$1] : "not-checked") }' "$res" -
}

# Run CMD... from the copy with the SUT's test env and the hook's env,
# its output to LOG and stderr. Returns its exit, 71 when sut-env.sh failed.
in_copy() {
  local log=$1 flags=()
  shift
  read -ra flags <<< "${MUTMUT_SUT_ENV_FLAGS:-}"
  (
    cd "$MM_COPY" || exit 70
    set +u
    # shellcheck source=/dev/null
    . "$MM_RECON/sut-env.sh" "$ROOT" "${flags[@]}" || exit 71
    set -u
    mm_load "$ENV_FILE"
    "$@"
  ) 2>&1 | tee "$log" >&2
  return "${PIPESTATUS[0]}"
}

verb_body() {
  local log res rc n junit sel args=()
  mm_copy "$V_COPY"
  mm_python
  check_tests
  [[ -z ${MUTMUT_VERSION:-} ]] || mm_version
  ENV_FILE=${MUTMUT_ENV:-$(dirname "$MM_COPY")/mutsub.env}
  log=$(mktemp "${TMPDIR:-/tmp}/mutate.XXXXXX") res=$(mktemp "${TMPDIR:-/tmp}/mutate.XXXXXX")
  # shellcheck disable=SC2064 # the paths are fixed now
  trap "rm -f '$log' '$res'" EXIT

  case $V_MODE in
    results)
      mm_results "$res" "$log" "$ENV_FILE" || verb_not_measured "mutmut results failed: $(mm_why "$log")"
      pick "$res" ${V_MUTANTS[@]+"${V_MUTANTS[@]}"}
      ;;

    preflight)
      [[ -d $MM_COPY/mutants ]] || verb_not_measured "no mutants/ in $MM_COPY, which list-mutants makes"
      junit=${JUNIT:-$(mktemp "${TMPDIR:-/tmp}/mutate-junit.XXXXXX")}
      junit=$(mm_abs "$junit")
      # shellcheck disable=SC2064 # the paths are fixed now
      [[ -n ${JUNIT:-} ]] || trap "rm -f '$log' '$res' '$junit'" EXIT
      # The selection and added args, quoted for bash by mutprep.py.
      sel=$(python3 "$MM_RECON/mutprep.py" args "$MM_COPY") ||
        verb_not_measured "mutprep.py args couldn't read $MM_COPY/pyproject.toml"
      eval "args=($sel)"
      in_copy "$log" env MUTANT_UNDER_TEST=framer_preflight "${MM_PY[@]}" -c "$PYTEST_IN_MUTANTS" \
        --rootdir=. -q -p no:cacheprovider ${args[@]+"${args[@]}"} --junitxml="$junit"
      rc=$?
      case $rc in
        0) printf 'preflight\tpass\n' ;;
        5) verb_not_measured "the copy's selection collected no test" ;;
        70 | 71) verb_not_measured "couldn't load the SUT's test env in $MM_COPY" ;;
        *)
          # A failure names its tests. One that names none, such as a path
          # pytest can't find, says why instead.
          [[ -n $(mm_failing "$log") ]] || verb_not_measured "the preflight failed, exit $rc, naming no test: $(mm_why "$log")"
          printf 'preflight\tfail\n'
          mm_failing "$log"
          exit 3
          ;;
      esac
      ;;

    run)
      n=${MUTMUT_CHILDREN:-$(( $(nproc 2>/dev/null || echo 2) / 2 ))}
      ((n >= 1)) || n=1
      in_copy "$log" "${MM_PY[@]}" -m mutmut run --max-children "$n" "${V_MUTANTS[@]}"
      rc=$?
      case $rc in
        0) ;;
        70 | 71) verb_not_measured "couldn't load the SUT's test env in $MM_COPY" ;;
        *)
          if tr '\r' '\n' < "$log" | grep -qE 'failed to collect stats|Failed to run clean test'; then
            printf 'baseline\tfail\n'
            mm_failing "$log"
            exit 3
          fi
          verb_not_measured "mutmut run failed, exit $rc: $(mm_why "$log")"
          ;;
      esac
      mm_results "$res" "$log" "$ENV_FILE" || verb_not_measured "mutmut results failed: $(mm_why "$log")"
      pick "$res" "${V_MUTANTS[@]}"
      ;;
  esac
}

verb_main mutate "$@"
