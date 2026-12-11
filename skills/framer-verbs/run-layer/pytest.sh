#!/usr/bin/env bash
# framer verb body: run-layer on pytest
# env: PYTHON=  the python that runs pytest. Empty takes the tree's .venv, else the main checkout's, else python3
# env: PYTEST_ARGS=  more arguments for pytest, as shell words expanded at run time, as PYTEST_ARGS='-c "$FRAMER_SUT/pyproject.toml" -p tests.conftest' in the .env
# proof: run-layer on a layer that holds pytest tests: exit 0 or 1, and $HARNESS_JUNIT lists each test
#
# run-layer for a pytest layer (testFramer-2fw.4, VERBS.md). It runs pytest
# from harness/<layer>/ on the layer, the --files given or the --ids given
# as node ids, with --junitxml at $HARNESS_JUNIT. Layer runners were
# improvised in 4 of 4 runs (handoffs/evidence-2026-12-11/inv-b, row 14).
#
# --import-mode=importlib, since two test_pattern.py files clash otherwise
# (agents/framer-recon-mutation.md, PHASE inc-setup step 2). --rootdir is
# the tree, so a case's classname is its file's path dotted, as
# harness.unit.test_orders, the same in a whole-layer run and a one-file
# one, which trace.py's junit_key_matches reads. A --rootdir in PYTEST_ARGS
# wins. No cache and no bytecode is written, so nothing lands under sut/.
#
# The python finds this tree's SUT first, as harness/run puts its import
# root first on PYTHONPATH, then the caller's paths, then the harness's
# packages from install-deps --harness's folder, harness/results/deps/py.
# It installs nothing (VERBS.md rule 5), and a requirements file not
# installed as it stands is not measured. In run 9 hypothesis lived only in
# a layer's run script and the mutation copy couldn't import it.
# Exit 0 when every test passed or none was collected, 1 otherwise.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../deps-lib.sh"

# This tree's import root, as harness/run finds it: sut/src in a src
# layout, else sut, for a Python SUT. First on PYTHONPATH unless there.
sut_path() {
  local f p=$FRAMER_SUT
  [[ -f $p/pyproject.toml || -f $p/setup.py || -f $p/setup.cfg ]] || return 0
  for f in "$p"/src/*/__init__.py "$p"/src/*.py; do
    [[ -f $f ]] && { p=$p/src; break; }
  done
  case ":${PYTHONPATH:-}:" in *":$p:"*) ;; *) export PYTHONPATH="$p${PYTHONPATH:+:$PYTHONPATH}" ;; esac
}

# The harness's packages: on PYTHONPATH after the rest, once install-deps
# put the requirements as they stand there.
harness_path() {
  local reqs=() f d=$DEPS/py tree
  tree=$(dirname "$HARNESS_DIR")
  while IFS= read -r f; do [[ -n $f ]] && reqs+=("$f"); done < <(deps_py_reqs "$tree")
  ((${#reqs[@]})) || return 0
  [[ $(deps_py_sum "$tree" "${reqs[@]}") == "$(cat "$d/.deps.sha" 2>/dev/null)" ]] ||
    verb_not_measured "${reqs[*]} isn't installed as it stands: run install-deps on the tree with --harness"
  case ":${PYTHONPATH:-}:" in *":$d:"*) ;; *) export PYTHONPATH="${PYTHONPATH:+$PYTHONPATH:}$d" ;; esac
}

verb_body() {
  local py t targets=() rc
  layer_env
  layer_pick
  layer_none_picked && return 0
  py=${PYTHON:-}
  if [[ -z $py ]]; then
    for py in "$HARNESS_TREE/.venv/bin/python" "$FRAMER_ROOT/.venv/bin/python" python3; do
      [[ -x $py ]] || command -v "$py" > /dev/null 2>&1 && break
    done
  fi
  command -v "$py" > /dev/null 2>&1 || verb_not_measured "$py isn't on PATH"
  sut_path
  harness_path
  export PYTHONDONTWRITEBYTECODE=1
  "$py" -c 'import pytest' > /dev/null 2>&1 || verb_not_measured "pytest doesn't import in $py"
  for t in ${TESTS[@]+"${TESTS[@]}"}; do
    # A node id: the file, then the rest of the id, as test_a or Class::test_a.
    if [[ $t == *$'\t'* ]]; then targets+=("${t%%$'\t'*}::${t#*$'\t'}"); else targets+=("$t"); fi
  done
  ((PICKED)) || targets=("$LAYER_DIR")
  deps_words "${PYTEST_ARGS:-}"
  (cd "$LAYER_DIR" && "$py" -m pytest -p no:cacheprovider --import-mode=importlib --rootdir="$HARNESS_TREE" \
    --junitxml="$HARNESS_JUNIT" ${WORDS[@]+"${WORDS[@]}"} "${targets[@]}")
  rc=$?
  # pytest's 5 is no tests collected.
  ((rc == 0 || rc == 5)) && return 0
  return 1
}

verb_main run-layer "$@"
