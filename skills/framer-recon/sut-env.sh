#!/usr/bin/env bash
# Source it, don't run it: . sut-env.sh <tree> [--git] [--slow]
# Exports the environment the SUT's own tests expect, so a failure the rig's
# setup caused never reaches the report.
#
# <tree>/.framer/test.env comes first. The stand-up lane writes it with the
# service settings and PATH the SUT needs. It may use $FRAMER_TREE (this
# tree) and $FRAMER_ROOT (the main checkout, with the shared venv).
#
# --git points git at the SUT's own history in .framer/sut-src. Tests that
# read tags or diff from a release would otherwise see the working repo,
# whose only tag is sut-import and whose paths start with sut/. Use it only
# for tests that read git, since a test that writes git state would write
# into sut-src. If origin is out of reach, a fetch reads sut-src itself,
# which holds every tag the import cloned.
#
# --slow leaves .framer/slow.txt's tests in. framer-recon-slow runs them by
# id in the background, and every other run leaves them out.

_sut_env_tree=${1:?usage: . sut-env.sh <tree> [--git] [--slow]}
_sut_env_git='' _sut_env_slow=''
for _sut_env_arg in "${@:2}"; do
  case $_sut_env_arg in
    --git) _sut_env_git=1 ;;
    --slow) _sut_env_slow=1 ;;
  esac
done
unset _sut_env_arg
export FRAMER_TREE=$_sut_env_tree
# FRAMER_ROOT is the main checkout, which holds the shared venv and devbox
# profile. A worktree has its own sut/ but neither of those (.113).
FRAMER_ROOT=$(git -C "$_sut_env_tree" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) &&
  FRAMER_ROOT=$(dirname "$FRAMER_ROOT") || FRAMER_ROOT=$_sut_env_tree
export FRAMER_ROOT

if [[ -f $_sut_env_tree/.framer/test.env ]]; then
  # shellcheck source=/dev/null
  . "$_sut_env_tree/.framer/test.env" || { unset _sut_env_tree _sut_env_git _sut_env_slow; return 1; }
fi

# .framer/deselect.txt holds the test ids Frank picked `deselect` for, one a
# line (framer.sh pick fills it). .framer/slow.txt holds the tests over the
# slow-test cap (slow-tests.sh fills it). pytest takes both through
# PYTEST_ADDOPTS, after the caller's options. Another runner reads
# FRAMER_DESELECT and FRAMER_SLOW and passes the ids its own way.
_sut_env_add() {
  case " ${PYTEST_ADDOPTS:-} " in
    *" $1 "*) ;;
    *) export PYTEST_ADDOPTS="${PYTEST_ADDOPTS:+$PYTEST_ADDOPTS }$1" ;;
  esac
}
[[ -s $_sut_env_tree/.framer/deselect.txt ]] && export FRAMER_DESELECT=$_sut_env_tree/.framer/deselect.txt
[[ -z $_sut_env_slow && -s $_sut_env_tree/.framer/slow.txt ]] && export FRAMER_SLOW=$_sut_env_tree/.framer/slow.txt
for _sut_env_list in "${FRAMER_DESELECT:-}" "${FRAMER_SLOW:-}"; do
  [[ -s $_sut_env_list ]] || continue
  while IFS= read -r _sut_env_id || [[ -n $_sut_env_id ]]; do
    [[ -n $_sut_env_id ]] && _sut_env_add "--deselect=$_sut_env_id"
  done < "$_sut_env_list"
done
unset _sut_env_id _sut_env_list

# SLOW_TEST_SECONDS in run.env is the slow-test cap. pytest then lists each
# test over it in the log, where slow-tests.sh finds it.
_sut_env_cap=$(sed -n 's/^SLOW_TEST_SECONDS=\([0-9][0-9]*\).*/\1/p' "$_sut_env_tree/.framer/run.env" 2>/dev/null | tail -1)
if [[ -n $_sut_env_cap ]]; then
  case " ${PYTEST_ADDOPTS:-} " in
    *" --durations-min="*) ;;
    *) _sut_env_add "--durations=0 --durations-min=$_sut_env_cap" ;;
  esac
fi
unset -f _sut_env_add
unset _sut_env_cap

if [[ -n $_sut_env_git && -d $_sut_env_tree/.framer/sut-src ]]; then
  export GIT_DIR=$_sut_env_tree/.framer/sut-src GIT_WORK_TREE=$_sut_env_tree/sut
  _sut_env_url=$(git remote get-url origin 2>/dev/null)
  if [[ -n $_sut_env_url ]] && ! timeout 20 git ls-remote -q --tags origin >/dev/null 2>&1; then
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="url.$GIT_DIR.insteadOf" GIT_CONFIG_VALUE_0=$_sut_env_url
  fi
  unset _sut_env_url
fi
unset _sut_env_tree _sut_env_git _sut_env_slow
return 0
