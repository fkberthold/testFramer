#!/usr/bin/env bash
# Run a bead's layer with the break in place and keep the evidence.
# usage: red-run.sh <bead-id> [layer ...]
#
# The break is every uncommitted change in the bead's worktree, tracked or
# new and not ignored, so commit the test first, then change one line. The
# log goes to .framer/logs/<id>-red.log, or <id>-red.2.log and on for a
# rerun, so an earlier log is never overwritten. It holds the bead, the
# command, the exit code, the break as a diff and the run's output. framer-gate checks the brief against it.
# Exit 0 when the run went red, 1 when it stayed green, 2 when it couldn't run.
set -uo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: red-run.sh <bead-id> [layer ...]" >&2
  exit 2
fi
id=$1
shift
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)") || exit 2
WT=$ROOT/.framer/wt/$id
log=$(bash "$(dirname "$0")/run-log.sh" --path "$id-red") || exit 2

if [[ ! -d $WT ]]; then
  echo "red-run.sh: no worktree at $WT" >&2
  exit 2
fi
new=$(git -C "$WT" ls-files --others --exclude-standard)
if git -C "$WT" diff --quiet HEAD && [[ -z $new ]]; then
  echo "red-run.sh: no break. Commit the test, change one line, then run this." >&2
  exit 2
fi

mkdir -p "$ROOT/.framer/logs"
out=$(FRAMER_BEAD="$id" "$WT/harness/run" "$@" 2>&1)
rc=$?
{
  echo "Bead: $id"
  echo "Command: FRAMER_BEAD=$id harness/run${*:+ $*}"
  echo "Exit: $rc"
  echo "--- break"
  git -C "$WT" diff HEAD
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    (cd "$WT" && git diff --no-index -- /dev/null "$f")
  done <<<"$new"
  echo "--- output"
  printf '%s\n' "$out"
} > "$log"

if [[ $rc -eq 0 ]]; then
  echo "not red: harness/run passed with the break in place. Log $log"
  exit 1
fi
echo "red: exit $rc, log $log"
