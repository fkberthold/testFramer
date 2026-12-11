#!/usr/bin/env bash
# framer verb body: install-deps on python
# env: PYTHON=python3  the python that makes TREE/.venv when there is none, and runs the harness's installs when no venv is there
# env: UV=uv  the uv command, else FRAMER_UV when that is set, as mutinc.sh reads it
# env: UV_SYNC_ARGS=  more arguments for uv sync --locked, as shell words, such as --all-extras
# env: PIP_INSTALL=  pip's arguments for the SUT, as shell words, run in its folder. Default -e . with a project file, then -r requirements.txt when there is one
# env: PY_DEPS=  a command that installs one harness requirements file, called with the deps folder and the file, as mutinc.sh's INC_DEPS
# env: SETUPTOOLS_SCM_PRETEND_VERSION=  the version a git-versioned SUT builds as (empty: 0+framer when its folder has no .git)
# proof: install-deps on the working repo: uv sync --locked or pip into .venv, exit 0, python and uv or pip in tools.tsv
#
# install-deps for a Python repo (testFramer-2fw.4, VERBS.md). Without
# --harness it installs the SUT's packages from its folder, TREE/sut or a
# copy's root, into TREE/.venv, the venv the profile names
# ($FRAMER_ROOT/.venv on the working repo, profiles/python.md). With a
# uv.lock that is uv sync --locked, with UV_PROJECT_ENVIRONMENT at that venv,
# and a lock uv refuses as out of step is not measured, "stale lock".
# Otherwise it makes the venv with PYTHON when there is none and installs
# with its pip, or with uv pip when the venv has no pip. A poetry, pdm or
# Pipfile lock is not measured, since pip would install other versions.
#
# With --harness it installs every harness/requirements*.txt and
# harness/<layer>/requirements*.txt with --target into
# harness/results/deps/py, never into the SUT's venv, as mutinc.sh does for
# inc/deps. bp-pc2's e2e runner pip-installed into the shared venv on every
# run. It installs again only when a file's text changed. The installer is
# PY_DEPS, else uv, else the venv python's pip, else the pip of another
# python of the same version (testFramer-own.204: run 11's copy venv had no
# pip and uv wasn't on PATH). The python is TREE/.venv's, else the main
# checkout's, else PYTHON, so the packages suit the python run-layer uses.
#
# Then each --extra command, in the SUT's folder, with TREE/.venv active.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../deps-lib.sh"

# A python's version, as 3.14.
py_minor() { "$1" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null; }

# A pip row: its version and where it lives, from "pip X from DIR (python Y)".
pip_tool() {
  local v
  v=$("$1" -m pip --version 2>/dev/null) || return 0
  deps_tool pip "$(sed -n 's/^pip [^ ]* from \(.*\) (python .*/\1/p' <<<"$v")" "$(awk '{ print $2 }' <<<"$v")"
}

have_uv() {
  local p
  p=$(command -v "$UV" 2>/dev/null) || return 1
  deps_tool uv "$p" "$(deps_version "$UV")"
}

sut_install() {
  local f py venv=$TREE/.venv
  # A SUT that takes its version from git, through hatch-vcs or
  # setuptools-scm, finds no git root in sut/ or in a copy, and its build
  # fails. The stand-up sets the same pretend version. In smoke run
  # py-smoke-2 (humanize) install-deps was written missing for want of it,
  # where py-smoke-1's scripts step had set it by hand (testFramer-2fw.4).
  if [[ ! -e $SUT/.git && -z ${SETUPTOOLS_SCM_PRETEND_VERSION:-} ]]; then
    export SETUPTOOLS_SCM_PRETEND_VERSION=0+framer
  fi
  if [[ -f $SUT/uv.lock ]]; then
    have_uv || deps_nm "$(deps_rel "$SUT/uv.lock") locks the SUT's packages and $UV isn't on PATH"
    deps_words "${UV_SYNC_ARGS:-}"
    echo "install-deps: uv sync --locked in $(deps_rel "$SUT") into $(deps_rel "$venv")" >> "$LOG"
    if ! (cd "$SUT" && UV_PROJECT_ENVIRONMENT=$venv "$UV" sync --locked ${WORDS[@]+"${WORDS[@]}"}) >> "$LOG" 2>&1; then
      # uv's words: "The lockfile at `uv.lock` needs to be updated, but `--locked` was provided."
      # shellcheck disable=SC2016 # the backticks are uv's
      grep -q 'needs to be updated, but `--locked` was provided' "$LOG" &&
        deps_nm "stale lock: $(deps_rel "$SUT/uv.lock") disagrees with its pyproject.toml"
      deps_fail "uv sync --locked in $(deps_rel "$SUT")"
    fi
    deps_tool python "$venv/bin/python" "$(deps_version "$venv/bin/python")"
    return 0
  fi
  for f in poetry.lock pdm.lock Pipfile.lock; do
    [[ -f $SUT/$f ]] && deps_nm "$(deps_rel "$SUT/$f") locks the SUT's packages and this body reads only uv.lock"
  done
  if [[ -n ${PIP_INSTALL:-} ]]; then
    deps_words "$PIP_INSTALL"
  else
    WORDS=()
    [[ -f $SUT/pyproject.toml || -f $SUT/setup.py || -f $SUT/setup.cfg ]] && WORDS+=(-e .)
    [[ -f $SUT/requirements.txt ]] && WORDS+=(-r requirements.txt)
    ((${#WORDS[@]})) || deps_nm "no pyproject.toml, setup.py, setup.cfg or requirements.txt in $(deps_rel "$SUT"), and no PIP_INSTALL"
  fi
  if [[ ! -x $venv/bin/python ]]; then
    command -v "$PYTHON" > /dev/null 2>&1 || deps_nm "$PYTHON isn't on PATH to make $(deps_rel "$venv")"
    echo "install-deps: $PYTHON -m venv $(deps_rel "$venv")" >> "$LOG"
    "$PYTHON" -m venv "$venv" >> "$LOG" 2>&1 || deps_fail "$PYTHON -m venv $(deps_rel "$venv")"
  fi
  py=$venv/bin/python
  deps_tool python "$py" "$(deps_version "$py")"
  echo "install-deps: install ${WORDS[*]} in $(deps_rel "$SUT")" >> "$LOG"
  if "$py" -m pip --version > /dev/null 2>&1; then
    pip_tool "$py"
    (cd "$SUT" && "$py" -m pip install --disable-pip-version-check "${WORDS[@]}") >> "$LOG" 2>&1 ||
      deps_fail "pip install ${WORDS[*]} in $(deps_rel "$SUT")"
  elif have_uv; then
    (cd "$SUT" && "$UV" pip install --python "$py" "${WORDS[@]}") >> "$LOG" 2>&1 ||
      deps_fail "uv pip install ${WORDS[*]} in $(deps_rel "$SUT")"
  else
    deps_nm "$(deps_rel "$venv") has no pip and $UV isn't on PATH"
  fi
}

harness_install() {
  local reqs=() f sum py c how pip=() main d=$DEPS/py
  while IFS= read -r f; do [[ -n $f ]] && reqs+=("$f"); done < <(deps_py_reqs "$TREE")
  main=$(deps_main_of "$TREE")
  for py in "$TREE/.venv/bin/python" "$main/.venv/bin/python" "$(command -v "$PYTHON" 2>/dev/null)"; do
    [[ -n $py && -x $py ]] && break
  done
  [[ -n $py && -x $py ]] || deps_nm "no python: no .venv in $(deps_rel "$TREE") or the main checkout, and $PYTHON isn't on PATH"
  deps_tool python "$py" "$(deps_version "$py")"
  if ((${#reqs[@]} == 0)); then
    echo "install-deps: no requirements file in $(deps_rel "$HARNESS") or a layer, nothing to install" >> "$LOG"
    return 0
  fi
  sum=$(deps_py_sum "$TREE" "${reqs[@]}")
  if [[ $sum == "$(cat "$d/.deps.sha" 2>/dev/null)" ]]; then
    echo "install-deps: ${reqs[*]} unchanged since the last install into $(deps_rel "$d")" >> "$LOG"
    return 0
  fi
  pip=("$py" -m pip)
  if [[ -n ${PY_DEPS:-} ]]; then how=PY_DEPS
  elif have_uv; then how=uv
  elif "$py" -m pip --version > /dev/null 2>&1; then how=pip
  else
    for c in "$main/.venv/bin/python" "$(command -v "$PYTHON" 2>/dev/null)"; do
      if [[ -n $c && -x $c && $c != "$py" ]] && "$c" -m pip --version > /dev/null 2>&1 &&
        [[ $(py_minor "$c") == "$(py_minor "$py")" ]]; then
        how=pip pip=("$c" -m pip)
        break
      fi
    done
    [[ -n ${how:-} ]] || deps_nm "$UV isn't on PATH and no pip for python $(py_minor "$py") ($py)"
  fi
  [[ $how == pip ]] && pip_tool "${pip[0]}"
  mkdir -p "$d"
  rm -f "$d/.deps.sha"
  for f in "${reqs[@]}"; do
    echo "install-deps: $f into $(deps_rel "$d") with $how" >> "$LOG"
    case $how in
      PY_DEPS) bash -c "$PY_DEPS \"\$@\"" deps "$d" "$TREE/$f" ;;
      uv) "$UV" pip install --python "$py" --target "$d" -r "$TREE/$f" ;;
      # --upgrade, so a pin that changed replaces what an earlier install left.
      pip) "${pip[@]}" install --disable-pip-version-check --upgrade --target "$d" -r "$TREE/$f" ;;
    esac >> "$LOG" 2>&1 || deps_fail "couldn't install $f for the harness with $how"
  done
  echo "$sum" > "$d/.deps.sha"
}

verb_body() {
  deps_start
  PYTHON=${PYTHON:-python3} UV=${UV:-${FRAMER_UV:-uv}}
  deps_system
  if ((V_HARNESS)); then harness_install; else sut_install; fi
  if [[ -x $TREE/.venv/bin/python ]]; then
    export VIRTUAL_ENV=$TREE/.venv PATH=$TREE/.venv/bin:$PATH
  fi
  deps_extras
  deps_done
}

verb_main install-deps "$@"
