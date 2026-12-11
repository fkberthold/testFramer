#!/usr/bin/env bash
# Sourced by the StrykerJS bodies of list-mutants and mutate, never run
# (testFramer-2fw.2). After lib.sh, since it calls verb_not_measured.
#
# strykerjs_ready COPY [RUNNER] loads devbox's env when PATH has no node,
# as in the VM, where node and npx come only from devbox. With the default
# STRYKER_CMD it then wants StrykerJS, and RUNNER's plugin, installed in
# the copy, and says not measured when either is absent. All three JS
# smoke runs installed them with `npm install --no-save` in the copy (inv-b
# row 4). A custom STRYKER_CMD names its own install, so nothing is checked.

STRYKERJS_CMD_DEFAULT='npx --no-install stryker'

strykerjs_ready() {
  local copy=$1 runner=${2:-}
  if ! command -v node > /dev/null 2>&1 && command -v devbox > /dev/null 2>&1 && [[ -f ${ROOT:-}/devbox.json ]]; then
    eval "$(devbox shellenv -c "$ROOT")"
  fi
  [[ $STRYKER_CMD == "$STRYKERJS_CMD_DEFAULT" ]] || return 0
  [[ -f $copy/node_modules/@stryker-mutator/core/package.json ]] ||
    verb_not_measured "StrykerJS isn't installed in the copy"
  case $runner in
    '' | command) ;;
    *) [[ -f $copy/node_modules/@stryker-mutator/$runner-runner/package.json ]] ||
      verb_not_measured "StrykerJS's $runner runner (@stryker-mutator/$runner-runner) isn't installed in the copy" ;;
  esac
  command -v npx > /dev/null 2>&1 || verb_not_measured "npx isn't on PATH, so StrykerJS can't start"
}
