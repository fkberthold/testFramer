#!/usr/bin/env bash
# Run a test command and keep its whole output under the root's .framer/logs/.
# usage: run-log.sh <name> -- <command> [arg ...]
#        run-log.sh --path <name>     the next free log path, not written
#        run-log.sh --latest <name>   the newest log of that name
#
# Names go by bead and kind: <id>-green, <id>-gate, wrap-suite. The first
# run writes <name>.log and each rerun writes <name>.2.log, <name>.3.log and
# on. Nothing is renamed or overwritten, so a path quoted in a note stays
# true. The log holds a Command: line, the output and an Exit: line. The
# last 30 lines print numbered, so a quote can cite <path>:<line>. The exit
# code is the command's, or 2 for a usage error.
set -uo pipefail

usage() {
  echo "usage: run-log.sh <name> -- <command> [arg ...] | --path <name> | --latest <name>" >&2
  exit 2
}

ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)") || exit 2
LOGS=$ROOT/.framer/logs

next_path() {
  local n=2
  [[ -e $LOGS/$1.log ]] || { echo "$LOGS/$1.log"; return; }
  while [[ -e $LOGS/$1.$n.log ]]; do n=$((n + 1)); done
  echo "$LOGS/$1.$n.log"
}

latest() {
  local n=2 last=$LOGS/$1.log
  [[ -e $last ]] || return 1
  while [[ -e $LOGS/$1.$n.log ]]; do last=$LOGS/$1.$n.log; n=$((n + 1)); done
  echo "$last"
}

case ${1:-} in
  '' | --) usage ;;
  --path) [[ $# -eq 2 ]] || usage; next_path "$2"; exit 0 ;;
  --latest) [[ $# -eq 2 ]] || usage; latest "$2"; exit ;;
esac
name=$1
[[ ${2:-} == -- && $# -ge 3 ]] || usage
shift 2

mkdir -p "$LOGS"
log=$(next_path "$name")
(
  echo "Command: $*"
  "$@" 2>&1
  rc=$?
  echo "Exit: $rc"
  exit "$rc"
) > "$log" < /dev/null
rc=$?
awk -v from="$(($(wc -l < "$log") - 29))" 'NR >= from { print NR ": " $0 }' "$log"
echo "exit $rc, log $log"
exit "$rc"
