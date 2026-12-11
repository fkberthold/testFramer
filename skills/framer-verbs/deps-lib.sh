#!/usr/bin/env bash
# The helpers set variables for the body that sources this, so shellcheck
# can't see them used here.
# shellcheck disable=SC2034
# Source it, don't run it, after lib.sh. What install-deps' and run-layer's
# bodies share (testFramer-2fw.4): where the harness's own test packages
# go, the run's tools, and the tools.tsv rows.
#
# The harness's packages go into one deps folder per tree, never into the
# SUT's venv or node_modules: <harness>/results/deps for JS, where
# harness/run's js-deps.sh call puts them too, so neither installs twice,
# and <harness>/results/deps/py for Python. install-deps --harness fills
# it and run-layer only reads it. In every run with a property layer an
# agent installed these packages its own way. cc-smoke-1's mutation copy
# couldn't load them, and bp-pc2's e2e runner pip-installed into the shared
# venv on every run (handoffs/evidence-2026-12-11/inv-b, rows 15 and 16).

# The main checkout of TREE, which holds the shared venv. A worktree has
# its own sut/ but no venv (.113). A tree outside git is its own.
deps_main_of() {
  local d
  d=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && dirname "$d" || echo "$1"
}

# The run's tools from devbox, as mutinc.sh and the layer template take
# them. In the VM node and npm are nowhere else. The caller's PYTHONPATH,
# NODE_OPTIONS and NODE_PATH stay first: harness/run put the tree's import
# root and the js-deps hook there, and devbox can set PYTHONPATH outright
# (mutinc.sh run_env).
deps_devbox() {
  local d out pp=${PYTHONPATH-} no=${NODE_OPTIONS-} np=${NODE_PATH-}
  for d in "$@"; do [[ -f $d/devbox.json ]] && break; done
  [[ -f $d/devbox.json ]] && command -v devbox > /dev/null 2>&1 || return 0
  out=$(devbox shellenv -c "$d" 2>/dev/null) || return 0
  eval "$out"
  [[ ${PYTHONPATH-} == "$pp" ]] || export PYTHONPATH="$pp${pp:+${PYTHONPATH:+:}}${PYTHONPATH-}"
  [[ ${NODE_PATH-} == "$np" ]] || export NODE_PATH="$np${np:+${NODE_PATH:+:}}${NODE_PATH-}"
  [[ ${NODE_OPTIONS-} == "$no" ]] || export NODE_OPTIONS="$no${no:+${NODE_OPTIONS:+ }}${NODE_OPTIONS-}"
}

# A setting's value as shell words, expanded now. A <verb>.env single-quotes
# the whole value, so a variable the body sets, such as "$FRAMER_SUT" in it,
# expands at run time, and an argument can hold a quoted space. Globs stay
# as written. Sets the array WORDS.
deps_words() {
  WORDS=()
  [[ -n ${1:-} ]] || return 0
  set -f
  eval "WORDS=($1)"
  set +f
}

# The harness's JS pins as js-deps.sh installs them: each package.json in
# HARNESS or a folder just below it, the folder under DEPS it goes to, and
# the sum js-deps.sh writes to that folder's .js-deps.sha once it installed.
# One "file TAB folder TAB sum" line each. With a LAYER, only harness/ and
# harness/LAYER/.
deps_js_pins() {
  local h=$1 d=$2 layer=${3:-} pj src rel files
  [[ -d $h ]] || return 0
  while IFS= read -r pj; do
    src=${pj%/package.json} rel=${src#"$h"} rel=${rel#/}
    [[ -z $layer || -z $rel || $rel == "$layer" ]] || continue
    files=("$pj")
    [[ -f $src/package-lock.json ]] && files+=("$src/package-lock.json")
    printf '%s\t%s\t%s\n' "harness/${rel:+$rel/}package.json" "$d${rel:+/$rel}" "$(cat "${files[@]}" | sha1sum | cut -c1-40)"
  done < <(find "$h" -maxdepth 2 \( -name node_modules -o -path "$h/results" \) -prune -o -name package.json -type f -print 2>/dev/null | sort)
}

# The harness's Python pins, as mutinc.sh reads them for inc/deps: every
# harness/requirements*.txt and harness/<layer>/requirements*.txt, one path
# under TREE a line.
deps_py_reqs() {
  (cd "$1" 2>/dev/null && find harness -maxdepth 2 -path harness/results -prune -o -name 'requirements*.txt' -type f -print | sort)
}

# Their sum, which install-deps writes to the deps folder's .deps.sha.
deps_py_sum() {
  local t=$1
  shift
  (cd "$t" && cat "$@" | sha1sum | cut -c1-40)
}

# A tool's version: the first number its --version prints, as 22.23.2 from
# v22.23.2 or 3.14.4 from Python 3.14.4.
deps_version() {
  { timeout 30 "$@" --version 2>&1 || true; } | head -n 5 | grep -oE '[0-9]+(\.[0-9]+)*' | head -n 1
}

# One tools.tsv row: tool, path, version, and inside-root, yes when the path
# is under the working repo, as devbox's tools and the venv are. Stand-up
# checks that (agents/framer-recon-standup.md step 5). A tool already listed
# keeps its first row.
deps_tool() {
  local tool=$1 path=$2 ver=$3 inside=no
  awk -F'\t' -v t="$tool" '$1 == t { f = 1 } END { exit !f }' "$TOOLS" && return 0
  case $path in "$ROOT_ABS"/*) inside=yes ;; esac
  printf '%s\t%s\t%s\t%s\n' "$tool" "$path" "${ver:--}" "$inside" >> "$TOOLS"
}

# --system PKG@VER: PKG on PATH at VER or a version under it, so node@22
# takes 22.15.0. Each is a tools.tsv row. One that isn't there is not
# measured, before anything installs.
deps_system() {
  local s pkg want path ver
  for s in ${V_SYSTEM[@]+"${V_SYSTEM[@]}"}; do
    pkg=${s%%@*} want=''
    [[ $s == *@* ]] && want=${s#*@}
    path=$(command -v "$pkg" 2>/dev/null) && [[ $path == /* ]] || deps_nm "$s isn't on PATH"
    ver=$(deps_version "$path")
    if [[ -n $want && $ver != "$want" && $ver != "$want".* ]]; then
      deps_nm "$s isn't on PATH: $pkg there is ${ver:-of no version} at $path"
    fi
    deps_tool "$pkg" "$path" "$ver"
  done
}

# install-deps' start: the tree's parts, the log and tools.tsv, emptied.
# TREE is a checkout, with sut/ and harness/, or a copy with the SUT at its
# root and the harness in harness/, as mutinc.sh's inc/work holds them. A
# tree with no sut/ is the SUT.
deps_start() {
  [[ -d $V_TREE ]] || verb_not_measured "no tree at $V_TREE"
  TREE=$(cd "$V_TREE" && pwd)
  SUT=$TREE
  [[ -d $TREE/sut ]] && SUT=$TREE/sut
  HARNESS=$TREE/harness DEPS=$TREE/harness/results/deps
  ROOT_ABS=$(cd "$ROOT" 2>/dev/null && pwd) || ROOT_ABS=$ROOT
  mkdir -p "$V_OUT" || verb_not_measured "can't write $V_OUT"
  V_OUT=$(cd "$V_OUT" && pwd)
  LOG=$V_OUT/install.log TOOLS=$V_OUT/tools.tsv
  : > "$TOOLS"
  local what="the SUT's packages"
  ((V_HARNESS)) && what="the harness's packages"
  echo "install-deps $(date -u +%FT%TZ): $what for $TREE" > "$LOG"
  deps_devbox "$ROOT" "$TREE"
}

# A path for messages: under the working repo, or as it is.
deps_rel() { echo "${1#"$ROOT_ABS"/}"; }

# Not measured, in the log too.
deps_nm() {
  echo "not measured: $*" >> "$LOG"
  verb_not_measured "$*"
}

# Failed: the reason on stdout, where a proof reads the last line, and in the log.
deps_fail() {
  echo "install-deps: failed: $*, see $(deps_rel "$LOG")" | tee -a "$LOG"
  exit 1
}

# Each --extra command, in the SUT's folder after the install, where CI ran
# its install lines (the tests lane's INSTALL:, agents/framer-recon-tests.md).
deps_extras() {
  local c rc
  for c in ${V_EXTRA[@]+"${V_EXTRA[@]}"}; do
    echo "install-deps: extra in $(deps_rel "$SUT"): $c" >> "$LOG"
    (cd "$SUT" && bash -c "$c") >> "$LOG" 2>&1
    rc=$?
    ((rc == 0)) || deps_fail "--extra exited $rc: $c"
  done
}

deps_done() {
  echo "install-deps: ok, $(grep -c '' "$TOOLS") tools in $(deps_rel "$TOOLS")" | tee -a "$LOG"
}

# ---- run-layer ----

# The env harness/run gives a layer (templates/harness/README.md,
# Variables), so a layer's run, trace.sh or the mutation copy can call
# run-layer alike. A caller's values win. Under harness/run, which sets
# HARNESS_RUN_ID, the env.sh files already ran. Otherwise .framer/test.env
# and each harness/support/<name>/env.sh are sourced here, as harness/run
# sources them, and one that fails stops the layer.
layer_env() {
  local e rc
  HARNESS_DIR=${HARNESS_DIR:-$ROOT/harness}
  [[ -d $HARNESS_DIR ]] || verb_not_measured "no harness at $HARNESS_DIR"
  HARNESS_DIR=$(cd "$HARNESS_DIR" && pwd)
  LAYER_DIR=$HARNESS_DIR/$V_LAYER
  [[ -d $LAYER_DIR ]] || verb_not_measured "no $V_LAYER layer: $LAYER_DIR isn't a folder"
  HARNESS_TREE=${HARNESS_TREE:-$(dirname "$HARNESS_DIR")}
  HARNESS_RESULTS=${HARNESS_RESULTS:-$HARNESS_DIR/results}
  HARNESS_LAYER=$V_LAYER
  HARNESS_JUNIT=${HARNESS_JUNIT:-$HARNESS_RESULTS/$V_LAYER.xml}
  # The tool runs from the layer, so a caller's relative path is made whole.
  [[ $HARNESS_JUNIT == /* ]] || HARNESS_JUNIT=$PWD/$HARNESS_JUNIT
  FRAMER_ROOT=${FRAMER_ROOT:-$(deps_main_of "$HARNESS_TREE")}
  FRAMER_SUT=${FRAMER_SUT:-$HARNESS_TREE/sut} FRAMER_TREE=${FRAMER_TREE:-$HARNESS_TREE}
  export HARNESS_DIR HARNESS_TREE HARNESS_RESULTS HARNESS_LAYER HARNESS_JUNIT FRAMER_ROOT FRAMER_SUT FRAMER_TREE
  DEPS=$HARNESS_DIR/results/deps
  mkdir -p "$(dirname "$HARNESS_JUNIT")"
  rm -f "$HARNESS_JUNIT"
  deps_devbox "$HARNESS_TREE" "$ROOT"
  [[ -z ${HARNESS_RUN_ID:-} ]] || return 0
  FRAMER_BEAD=${FRAMER_BEAD:-main}
  HARNESS_RUN_ID=$FRAMER_BEAD-$(date +%s)-$$
  export FRAMER_BEAD HARNESS_RUN_ID
  set +u
  for e in "$HARNESS_TREE/.framer/test.env" "$HARNESS_DIR"/support/*/env.sh; do
    [[ -f $e ]] || continue
    # shellcheck source=/dev/null
    . "$e"
    rc=$?
    if ((rc != 0)); then
      set -u
      echo "run-layer: ${e#"$HARNESS_TREE"/} failed with exit $rc, so no test ran"
      exit 1
    fi
  done
  set -u
}

# A test file as a caller names it, made absolute: as given when absolute,
# else from the tree (harness/unit/a.js), the layer (a.js), harness/
# (unit/a.js) or the caller's folder, the first that exists.
layer_path() {
  local p=$1 c
  [[ $p == /* ]] && { echo "$p"; return; }
  [[ $p == harness/* ]] && c=$HARNESS_DIR/${p#harness/} || c=$LAYER_DIR/$p
  for c in "$c" "$HARNESS_DIR/$p" "$PWD/$p"; do
    [[ -e $c ]] && { echo "$c"; return; }
  done
  echo "$LAYER_DIR/$p"
}

# The tests a call picks, as TESTS: the absolute files of --files, each
# under harness/<layer>/ (a bad call otherwise), or for --ids FILE one
# "file TAB name" line each from its "file::name" lines, the trace's ids
# (trace.sh covers). An id outside the layer or whose file is gone is left
# out with a line on stderr, so one ids file serves every layer. PICKED is
# 0 when the call named none: the whole layer runs.
layer_pick() {
  local f p line n=0 out=0
  TESTS=() PICKED=1
  if [[ -n $V_IDS ]]; then
    [[ -f $V_IDS ]] || verb_usage "no ids file $V_IDS"
    while IFS= read -r line || [[ -n $line ]]; do
      [[ -n $line && $line == *::* ]] || continue
      n=$((n + 1))
      p=$(layer_path "${line%%::*}")
      if [[ $p != "$LAYER_DIR"/* || ! -f $p ]]; then out=$((out + 1)); continue; fi
      TESTS+=("$p"$'\t'"${line#*::}")
    done < "$V_IDS"
    ((out == 0)) || echo "run-layer: $out of $n ids aren't tests in harness/$V_LAYER/, left out" >&2
  elif ((${#V_FILES[@]})); then
    for f in "${V_FILES[@]}"; do
      p=$(layer_path "$f")
      [[ -e $p ]] || verb_usage "no file $f"
      [[ $p == "$LAYER_DIR"/* ]] || verb_usage "$f isn't in harness/$V_LAYER/"
      TESTS+=("$p")
    done
  else
    PICKED=0
  fi
}

# A call whose --ids hold no test in this layer runs nothing: JUnit with no
# case, and exit 0.
layer_none_picked() {
  ((PICKED && ${#TESTS[@]} == 0)) || return 1
  printf '<?xml version="1.0" encoding="utf-8"?>\n<testsuites tests="0"></testsuites>\n' > "$HARNESS_JUNIT"
  echo "run-layer: no test picked in harness/$V_LAYER/"
}
