#!/usr/bin/env bash
# What the mutmut bodies of list-mutants, mutate and apply-mutant share
# (testFramer-2fw.2). Each sources it after lib.sh, and nothing runs it.
# list-mutants and mutate drive mutmut the way the Python run bp-pc2 did,
# where it held: from the copy, with mutsub.sh's env loaded, through the
# python that imports mutmut.

MM_HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# The bodies that source this run framer-recon's scripts from here.
# shellcheck disable=SC2034
MM_RECON=$(cd "$MM_HERE/../framer-recon" 2>/dev/null && pwd)

mm_abs() {
  case $1 in /*) printf '%s\n' "$1" ;; *) printf '%s/%s\n' "$PWD" "$1" ;; esac
}

# Not measured when PATH lies in the working repo's sut/, which a verb
# never changes (VERBS.md rule 4). WHAT names it in the line.
mm_not_sut() {
  local p s
  p=$(realpath -m "$1") s=$(realpath -m "$ROOT")/sut
  [[ $p != "$s" && $p != "$s"/* ]] || verb_not_measured "$2 $1 is in the working repo's sut/, and a verb never changes sut/"
}

# MM_COPY: the mutation copy, absolute. It's recon's copy of sut/ under
# .framer/logs/mutation/, never sut/ itself.
mm_copy() {
  [[ -d $1 ]] || verb_not_measured "no mutation copy at $1"
  MM_COPY=$(cd "$1" && pwd)
  mm_not_sut "$MM_COPY" "the copy"
}

# MM_PY: the python that imports mutmut, as words, so `uv run --with
# mutmut==3.8.1 python` works too. MUTMUT_PYTHON, else the copy's venv. It
# runs from the copy, so a relative path is the copy's.
mm_python() {
  if [[ -n ${MUTMUT_PYTHON:-} ]]; then
    read -ra MM_PY <<< "$MUTMUT_PYTHON"
    return
  fi
  [[ -x $MM_COPY/.venv/bin/python ]] ||
    verb_not_measured "no python with mutmut: $MM_COPY/.venv/bin/python is missing, and $VERB.env sets no MUTMUT_PYTHON"
  MM_PY=("$MM_COPY/.venv/bin/python")
}

# MM_VERSION: the mutmut MM_PY imports. Not measured when it has none, or
# another version than MUTMUT_VERSION, the one recon recorded. mutapply.py
# and mutprep.py's _gen are written against mutmut 3.8.1's internals.
mm_version() {
  MM_VERSION=$(cd "$MM_COPY" && "${MM_PY[@]}" -c 'import importlib.metadata as m; print(m.version("mutmut"))' 2>/dev/null | tail -n 1)
  [[ -n $MM_VERSION ]] || verb_not_measured "${MM_PY[*]} has no mutmut"
  [[ -z ${MUTMUT_VERSION:-} || $MM_VERSION == "$MUTMUT_VERSION" ]] ||
    verb_not_measured "${MM_PY[*]} has mutmut $MM_VERSION, and $VERB.env records $MUTMUT_VERSION"
}

# Load an env file as mutsub.sh writes it, for the mutmut command after.
mm_load() {
  [[ -n $1 && -f $1 ]] || return 0
  set -a
  # shellcheck source=/dev/null
  . "$1"
  set +a
}

# mutmut results --all true as `id TAB status`, the statuses as mutants.sh
# rows reads them: spaces become dashes, so `no tests` is no-tests. Writes
# OUT, the tool's stderr to ERR, and returns mutmut's exit. ENV is the env
# file to load first.
mm_results() {
  local out=$1 err=$2 env=${3:-} raw rc
  raw=$(mktemp "${TMPDIR:-/tmp}/mutmut-results.XXXXXX")
  (cd "$MM_COPY" && mm_load "$env" && "${MM_PY[@]}" -m mutmut results --all true) > "$raw" 2> "$err"
  rc=$?
  awk -v OFS='\t' '{
      l = $0; sub(/^[[:space:]]+/, "", l); i = index(l, ": "); if (!i) next
      st = substr(l, i + 2); gsub(/[[:space:]]+$/, "", st); gsub(/[[:space:]]+/, "-", st)
      print substr(l, 1, i - 1), st
    }' "$raw" > "$out"
  rm -f "$raw"
  return "$rc"
}

# The line in a tool log that says why it stopped: the first error-like
# line, else the last line.
mm_why() {
  local w
  w=$(tr '\r' '\n' < "$1" | grep -m1 -E '^E +|(Error|Exception)(:|$)|[Ff]ailed|nothing matches|could not find' | cut -c1-200)
  [[ -n $w ]] || w=$(tr '\r' '\n' < "$1" | grep -v '^[[:space:]]*$' | tail -n 1 | cut -c1-200)
  printf '%s' "${w:-no output}"
}

# pytest's summary lines for each test that failed or errored, as in
# `FAILED tests/test_a.py::test_x - KeyError`, the form deselect-loop.sh
# reads, once each.
mm_failing() {
  tr '\r' '\n' < "$1" | grep -E '^(FAILED|ERROR) [^ ]' | cut -c1-300 | awk '!seen[$0]++'
}
