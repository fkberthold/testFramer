#!/usr/bin/env bash
# Source it, don't run it: . js-deps.sh <harness> <deps> [<dir> ...]
# Lets Node load the harness's own test packages, such as a property tool
# the SUT doesn't depend on, in every tree and copy that runs harness tests
# (testFramer-6w8.22). In smoke run cc-smoke-1 the e2e runner installed
# fast-check for itself. The mutation copy ran the tests with plain node,
# every import failed, and the run had no after score.
#
# Each package.json in <harness> or a folder just below it has its packages
# installed into the same place under <deps>: harness/package.json into
# <deps>, harness/e2e/package.json into <deps>/e2e. npm ci installs when a
# package-lock.json sits beside it, else npm install. An install whose
# package.json and lock haven't changed is skipped. An install holds
# <deps>/.lock, so two runs never install into one folder at once.
#
# Then FRAMER_JS_DEPS lists those folders and each <dir>, NODE_PATH gets
# their node_modules for require, and NODE_OPTIONS loads js-deps.mjs for
# import, which ignores NODE_PATH. js-deps.mjs retries a bare import that
# failed from each folder in turn. harness/run passes the tree's sut/ and
# main's as <dir>s, since a worktree's sut/ has no node_modules.
#
# npm is FRAMER_NPM, else npm, else devbox's npm from the nearest
# devbox.json above <harness>. npm's output goes to stderr. A failed install
# prints "js-deps: couldn't install <file> ..." and returns 1, after the
# exports for what did install.

_jd_usage='usage: . js-deps.sh <harness> <deps> [<dir> ...]'
_jd_h=${1:?$_jd_usage} _jd_d=${2:?$_jd_usage}
_jd_h=${_jd_h%/} _jd_d=${_jd_d%/}
# The hook reads these paths from any directory.
if [[ $_jd_d != /* ]]; then _jd_d=$PWD/$_jd_d; fi
_jd_mjs="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/js-deps.mjs"
_jd_rc=0 _jd_dirs=() _jd_npm=("${FRAMER_NPM:-npm}")

if [[ -d $_jd_h ]]; then
  _jd_h=$(cd "$_jd_h" && pwd)
  # In the VM, node and npm come only from devbox.
  if ! command -v "${_jd_npm[0]}" > /dev/null 2>&1 && command -v devbox > /dev/null 2>&1; then
    _jd_up=$_jd_h
    while [[ $_jd_up != / && ! -f $_jd_up/devbox.json ]]; do _jd_up=$(dirname "$_jd_up"); done
    if [[ -f $_jd_up/devbox.json ]]; then _jd_npm=(devbox run -q -c "$_jd_up" -- "${_jd_npm[@]}"); fi
  fi
  while IFS= read -r _jd_pj; do
    _jd_src=${_jd_pj%/package.json}
    _jd_rel=${_jd_src#"$_jd_h"}
    _jd_rel=${_jd_rel#/}
    _jd_to=$_jd_d${_jd_rel:+/$_jd_rel}
    _jd_name="${_jd_h##*/}/${_jd_rel:+$_jd_rel/}package.json"
    _jd_in=("$_jd_pj") _jd_how=install
    if [[ -f $_jd_src/package-lock.json ]]; then _jd_in+=("$_jd_src/package-lock.json") _jd_how=ci; fi
    _jd_sum=$(cat "${_jd_in[@]}" | sha1sum | cut -c1-40)
    if [[ $_jd_sum != "$(cat "$_jd_to/.js-deps.sha" 2> /dev/null || true)" || ! -d $_jd_to/node_modules ]]; then
      mkdir -p "$_jd_to"
      _jd_out=0
      # Exit 3: another run installed the same files while this one waited.
      (
        flock 9
        if [[ $_jd_sum == "$(cat "$_jd_to/.js-deps.sha" 2> /dev/null || true)" && -d $_jd_to/node_modules ]]; then exit 3; fi
        rm -f "$_jd_to/.js-deps.sha" "$_jd_to/package-lock.json"
        cp "${_jd_in[@]}" "$_jd_to/" || exit 1
        "${_jd_npm[@]}" "$_jd_how" --prefix "$_jd_to" --include=dev --no-audit --no-fund --prefer-offline >&2 || exit $?
        echo "$_jd_sum" > "$_jd_to/.js-deps.sha"
      ) 9>> "$_jd_d/.lock" || _jd_out=$?
      if [[ $_jd_out -eq 0 ]]; then
        echo "js-deps: installed $_jd_name into $_jd_to with npm $_jd_how" >&2
      elif [[ $_jd_out -ne 3 ]]; then
        echo "js-deps: couldn't install $_jd_name with npm $_jd_how, exit $_jd_out" >&2
        _jd_rc=1
      fi
    fi
    if [[ -d $_jd_to/node_modules ]]; then _jd_dirs+=("$_jd_to"); fi
  done < <(find "$_jd_h" -maxdepth 2 \( -name node_modules -o -path "$_jd_h/results" \) -prune -o -name package.json -type f -print 2> /dev/null | sort)
fi

for _jd_x in "${@:3}"; do
  if [[ $_jd_x != /* ]]; then _jd_x=$PWD/$_jd_x; fi
  _jd_dirs+=("${_jd_x%/}")
done
if [[ ${#_jd_dirs[@]} -gt 0 ]]; then
  _jd_all=${FRAMER_JS_DEPS:-} _jd_np=${NODE_PATH:-}
  for _jd_x in "${_jd_dirs[@]}"; do
    case ":$_jd_all:" in *":$_jd_x:"*) ;; *) _jd_all=${_jd_all:+$_jd_all:}$_jd_x ;; esac
    case ":$_jd_np:" in *":$_jd_x/node_modules:"*) ;; *) _jd_np=${_jd_np:+$_jd_np:}$_jd_x/node_modules ;; esac
  done
  export FRAMER_JS_DEPS=$_jd_all NODE_PATH=$_jd_np
  case ${NODE_OPTIONS:-} in
    *"$_jd_mjs"*) ;;
    *) export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--import=\"$_jd_mjs\"" ;;
  esac
fi

_jd_x=$_jd_rc
unset _jd_usage _jd_h _jd_d _jd_mjs _jd_rc _jd_dirs _jd_npm _jd_up _jd_pj _jd_src _jd_rel _jd_to _jd_name _jd_in _jd_how _jd_sum _jd_out _jd_all _jd_np
if [[ $_jd_x -ne 0 ]]; then unset _jd_x; return 1; fi
unset _jd_x
return 0
