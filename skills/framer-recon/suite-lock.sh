#!/usr/bin/env bash
# Run one SUT suite at a time against the stand-up's services.
# usage: suite-lock.sh <root> <who> [--wait <secs>] [--defer <dir>] -- <command> [args...]
#
# The tests and coverage lanes and the mutation run share the stand-up's
# services, such as its database. On one run an early mutation baseline and
# the tests lane ran at once on one Postgres, and the SUT's fixed test
# database names let each drop the other's (testFramer-own.95). Every run of
# the SUT's tests goes through this lock, so a lane that starts early waits.
#
# It waits up to --wait seconds (default 540), then exits 75 naming the
# holder. Otherwise it returns the command's exit status. The lock is
# <root>/.framer/logs/suite.lock, and suite.holder names who holds it.
#
# --defer <dir> lets a gate suite go first: having taken the lock, it lets
# go and waits again while a live <dir>/suite.want.<pid> says a gate suite
# waits (testFramer-lag). In the run 12 roll-forward a mutation job already
# waiting here took the lock as the last one yielded, and the gate waited
# another 20 to 50 s.
set -euo pipefail

usage() {
  echo "usage: suite-lock.sh <root> <who> [--wait <secs>] [--defer <dir>] -- <command> [args...]" >&2
  exit 2
}
[[ $# -ge 2 ]] || usage
root=$1 who=$2 wait=540
[[ $root == /* ]] || { echo "suite-lock: root must be an absolute path, got '$root'" >&2; exit 2; }
shift 2
defer=''
if [[ ${1:-} == --wait ]]; then
  [[ ${2:-} =~ ^[0-9]+$ ]] || usage
  wait=$2
  shift 2
fi
if [[ ${1:-} == --defer ]]; then
  [[ -n ${2:-} ]] || usage
  defer=$2
  shift 2
fi
[[ ${1:-} == -- && $# -ge 2 ]] || usage
shift
command -v flock > /dev/null || {
  echo "suite-lock: flock not found (util-linux)" >&2
  exit 127
}

logs=$root/.framer/logs
mkdir -p "$logs"
lock=$logs/suite.lock holder=$logs/suite.holder
exec {fd}>> "$lock"
start=$(date +%s)
if ! flock -n "$fd"; then
  by=$(cat "$holder" 2> /dev/null || true)
  echo "suite-lock: $who waits for ${by:-unknown}" >&2
  if ! flock -w "$wait" "$fd"; then
    echo "suite-lock: suite busy, held by ${by:-unknown} after ${wait}s" >&2
    exit 75
  fi
  echo "suite-lock: $who waited $(($(date +%s) - start))s for ${by:-unknown}" >&2
fi
# A live gate suite want file means a gate suite waits for this lock.
gate_waits() {
  local w
  [[ -n $defer ]] || return 1
  for w in "$defer"/suite.want.*; do
    [[ -e $w ]] && kill -0 "${w##*.}" 2> /dev/null && return 0
  done
  return 1
}
while gate_waits && (($(date +%s) - start < wait)); do
  flock -u "$fd"
  echo "suite-lock: $who lets a waiting gate suite go first" >&2
  while gate_waits && (($(date +%s) - start < wait)); do sleep 0.5; done
  left=$((wait - ($(date +%s) - start)))
  ((left > 0)) || left=1
  if ! flock -w "$left" "$fd"; then
    echo "suite-lock: suite busy, held by $(cat "$holder" 2> /dev/null || echo unknown) after ${wait}s" >&2
    exit 75
  fi
done
echo "$who pid $$ since $(date +%H:%M:%S)" > "$holder"
# The command inherits the lock, so it holds while any child lives. It can
# let go and take it back at its own yield points through SUITE_LOCK_FD,
# since a flock belongs to the open file, which the child shares.
export SUITE_LOCK_FD=$fd
set +e
"$@"
rc=$?
: > "$holder"
exit "$rc"
