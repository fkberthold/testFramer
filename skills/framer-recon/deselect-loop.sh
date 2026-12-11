#!/usr/bin/env bash
# Rerun a pytest-based tool, deselecting each test that fails its clean
# baseline, until the baseline passes.
# usage: deselect-loop.sh <deselect file> <log> [--rounds <n>] [--until <epoch>]
#          [--abort <regex>] -- <command> [args...]
#
# mutmut stops its baseline at the first failing test, and a test that reads
# its module name or a signal can fail only under the tool. On procrastinate
# one deselect a turn used the mutation run's whole budget (testFramer-own.95).
# Each round passes the file's ids to pytest as --deselect flags through
# PYTEST_ADDOPTS, after whatever the caller set there. A round that fails
# with new `FAILED <id>` lines adds them and runs again. A failing round
# stops the loop when no new id shows, or when --abort is given and its
# pattern isn't in the output, since then the tool got past its baseline.
# --until bounds each round with timeout, and a round that would start past
# it doesn't run (exit 124). Output goes to <log>, a line a round to stdout.
#
# Each deselect also lands in <file>-why.txt (<file> without .txt), with the
# reason from its FAILED line. A call appends to <log> under a `== call`
# header. In run 7 a rerun emptied the log and the reason for a harness
# test's deselect was lost (testFramer-own.118).
set -euo pipefail

usage() {
  echo "usage: deselect-loop.sh <deselect file> <log> [--rounds <n>] [--until <epoch>] [--abort <regex>] -- <command> [args...]" >&2
  exit 2
}
[[ $# -ge 2 ]] || usage
des=$1 log=$2 rounds=8 until='' abort=''
shift 2
while [[ ${1:-} == --* && $1 != -- ]]; do
  [[ $# -ge 2 ]] || usage
  case $1 in
    --rounds) [[ $2 =~ ^[0-9]+$ ]] || usage; rounds=$2 ;;
    --until) [[ $2 =~ ^[0-9]+$ ]] || usage; until=$2 ;;
    --abort) abort=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[[ ${1:-} == -- && $# -ge 2 ]] || usage
shift

touch "$des"
why=${des%.txt}-why.txt
echo "== call $(date '+%F %T')" >> "$log"
base=${PYTEST_ADDOPTS:-}
rc=0
for ((r = 1; r <= rounds; r++)); do
  run=("$@")
  if [[ -n $until ]]; then
    left=$((until - $(date +%s)))
    if ((left <= 0)); then
      echo "round $r: past --until, not run"
      exit 124
    fi
    run=(timeout "$left" "$@")
  fi
  # Each id quoted, since pytest splits PYTEST_ADDOPTS like a shell and a
  # parametrized id can hold spaces, as test_naturalsize[test_args3-1.0 kB]
  # in smoke run py-smoke-2 (testFramer-2fw.11).
  flags=$(while IFS= read -r d; do [[ -z $d ]] || printf -- '--deselect=%q ' "$d"; done < "$des")
  out=$(mktemp)
  set +e
  PYTEST_ADDOPTS="${base:+$base }${flags% }" "${run[@]}" > "$out" 2>&1
  rc=$?
  set -e
  { echo "== round $r"; cat "$out"; } >> "$log"
  # The id is everything up to pytest's " - " before the message, spaces
  # and all. Cut at the first space, py-smoke-2 deselected
  # test_naturalsize[test_args3-1.0, which matched nothing.
  new=$(tr '\r' '\n' < "$out" | awk '/^FAILED / { s = substr($0, 8); i = index(s, " - "); if (i) s = substr(s, 1, i - 1); sub(/[ \t]+$/, "", s); if (s != "") print s }' | sort -u | grep -vxF -f "$des" || true)
  said='' whys=''
  while IFS= read -r id; do
    [[ -n $id ]] || continue
    reason=$(tr '\r' '\n' < "$out" | grep -m1 -F "FAILED $id - " | awk -v p="FAILED $id - " '{ print substr($0, length(p) + 1) }' || true)
    # mutmut prints a bare FAILED line after the traceback, so take the
    # traceback's last exception line, as in `KeyError: 'HARNESS_RUN_ID'`.
    [[ -n $reason ]] || reason=$(tr '\r' '\n' < "$out" | grep -E '^(E +)?[A-Za-z_][A-Za-z0-9_.]*(Error|Exception|Exit|Interrupt)(:|$)' | tail -1 | sed -E 's/^E +//' | cut -c1-200 || true)
    whys+=$(printf '%s\tround %s: %s' "$id" "$r" "${reason:-no reason on the FAILED line, see $log}")$'\n'
    said+="${said:+ }$id${reason:+ ($reason)}"
  done <<< "$new"
  hit=1
  [[ -z $abort ]] || tr '\r' '\n' < "$out" | grep -qE "$abort" || hit=0
  rm -f "$out"
  echo "round $r: exit $rc${said:+, deselected $said}"
  if ((rc == 0 || hit == 0)) || [[ -z $new ]]; then exit "$rc"; fi
  echo "$new" >> "$des"
  printf '%s' "$whys" >> "$why"
done
exit "$rc"
