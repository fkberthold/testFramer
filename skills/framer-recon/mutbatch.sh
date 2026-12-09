#!/usr/bin/env bash
# Run a mutant queue in batches sized by a live time budget.
# usage: mutbatch.sh <queue> <stop epoch> <log dir> [--first <n>] [--budget <min>]
#          [--abort <regex>] [--each <command>] [--stop-file <file>] [--batch-secs <n>]
#          -- <command> [args...]
#
# <queue> holds one mutant a line, best first, its id in the first tab field
# (mutants.sh queue writes it). Each batch runs <command> with the batch's
# ids appended, as in `mutmut run --max-children 4 <id> ...`. The first
# batch has --first ids (MUTATION_FIRST, default 20). Its wall time gives
# the seconds a mutant, and `mutants.sh size` turns the time left into the
# next batch. Each batch after is timed again. The run ends at the stop,
# or --budget minutes from now when that comes first, less
# MUTBATCH_MARGIN seconds (default 15) for writing results. A fixed sample
# of 30 a file tested 108 mutants in about a minute on rehearsal 1 run 7
# and left 25 minutes unused (testFramer-own.123).
#
# The tool's output goes to stdout, so deselect-loop.sh can wrap this
# script and read its FAILED lines. A batch that fails with --abort's
# pattern in its output is a baseline failure. It stops the run with the
# tool's exit code and records nothing, as does a tool that won't start
# (exit 126 or 127). A batch whose output shows the tests didn't collect,
# or collected none, stops the run with exit 65 and records nothing,
# whatever the tool's exit code. In run 9 mutmut printed "Failed to collect
# list of tests" after a harness test couldn't import hypothesis, and each
# batch recorded its mutants as no-tests in 1 s (testFramer-own.161).
# MUTBATCH_COLLECT replaces that pattern. Every other batch adds its ids to
# <log dir>/ran.txt and a line to <log dir>/batches.txt. A rerun skips the
# ids already in ran.txt, so a deselect round resumes where it stopped. A
# batch cut by the stop keeps its ids in ran.txt, and the tool reports the
# unfinished ones as not checked. Exit 124 means the clock ended the run
# before the queue did.
#
# A batch the stop cuts (the tool's exit is timeout's 124 at the stop) is
# logged as `cut by the stop`, never as a tool failure, and its ids also go
# to <log dir>/cut.txt. A tool that keeps results between runs can show an
# earlier run's status for an id the cut batch never reached, so a caller
# that reruns ids in one copy leaves cut.txt's ids out. In run 10 every
# per-merge job's last batch was cut, mutinc.sh read exit 124 as a failure,
# and 10 jobs kept no rows (testFramer-own.181).
#
# --each <command> runs after each batch that finished with exit 0, with a
# file of that batch's ids appended, so a caller can keep each batch's
# results before a later batch is cut or the run is killed. Its failure
# doesn't stop the run.
# --stop-file <file> ends the run with exit 124 before the next batch once
# <file> exists. Wrap uses it to stop a per-merge job and take the copy.
# --yield <dir> ends it the same way while a gate suite waits for the suite
# lock, as a live <dir>/suite.want.<pid> file says (testFramer-lag). A batch
# running when one starts to wait is stopped, and its ids stay due. In run
# 12 per-merge jobs held the lock about 6.5 minutes each, and 5 beads sat
# awaiting their suites with workers at 0 of 3.
# Each batch that runs with --deselect=<id> flags in PYTEST_ADDOPTS writes a
# line per id to <log dir>/ran-deselect.tsv: id TAB the deselected test ids,
# space separated. Those mutants ran without those tests, so mutinc.sh
# reruns them once a job runs every merged test (testFramer-own.206). In run
# 11 the jobs at merges 10 and 11 ran 1,649 mutants without the Android
# export test, and none ran again.
# --batch-secs <n> sizes each batch after the first to about n seconds, so
# a cut batch loses at most that much, and grows each batch at most 4 times
# the last. In run 10's replay a first batch of cheap mutants sized the next
# at 1264, and the stop cut all 278 s of it.
set -euo pipefail

usage() {
  echo "usage: mutbatch.sh <queue> <stop epoch> <log dir> [--first <n>] [--budget <min>] [--abort <regex>] [--each <command>] [--stop-file <file>] [--yield <dir>] [--batch-secs <n>] -- <command> [args...]" >&2
  exit 2
}
[[ $# -ge 3 && $2 =~ ^[0-9]+$ ]] || usage
queue=$1 stop=$2 dir=$3 first=${MUTATION_FIRST:-20} budget='' abort='' each='' stopf='' bsecs='' ydir=''
shift 3
while [[ ${1:-} == --* && $1 != -- ]]; do
  [[ $# -ge 2 ]] || usage
  case $1 in
    --first) [[ $2 =~ ^[1-9][0-9]*$ ]] || usage; first=$2 ;;
    --budget) [[ $2 =~ ^[0-9]+$ ]] || usage; budget=$2 ;;
    --abort) abort=$2 ;;
    --each) each=$2 ;;
    --stop-file) stopf=$2 ;;
    --yield) ydir=$2 ;;
    --batch-secs) [[ $2 =~ ^[1-9][0-9]*$ ]] || usage; bsecs=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[[ ${1:-} == -- && $# -ge 2 ]] || usage
shift
[[ -f $queue ]] || { echo "mutbatch.sh: no queue at $queue" >&2; exit 2; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$dir"
ran=$dir/ran.txt log=$dir/batches.txt
collect=${MUTBATCH_COLLECT:-'Failed to collect|ERROR collecting |[0-9]+ errors? during collection|(^|[^0-9])0 tests collected|collected 0 items|no tests ran|could not find any test case'}
touch "$ran"
end=$((stop - ${MUTBATCH_MARGIN:-15}))
[[ -z $budget ]] || { b=$(($(date +%s) + budget * 60)); ((b >= end)) || end=$b; }

desel=$(grep -oE -- '--deselect=[^ ]+' <<< "${PYTEST_ADDOPTS:-}" | sed 's/^--deselect=//' | paste -sd' ' - || true)
todo=$(mktemp) bids=$(mktemp)
trap 'rm -f "$todo" "$bids"' EXIT
cut -f1 "$queue" | sed '/^$/d' | grep -vxF -f "$ran" > "$todo" || true
total=$(cut -f1 "$queue" | sed '/^$/d' | wc -l | tr -d ' ')
size=$first batch=0 pos=0
left_n=$(wc -l < "$todo" | tr -d ' ')
echo "== call $(date '+%F %T'), $left_n of $total mutants to run, ends $(date -d "@$end" +%T 2> /dev/null || echo "$end")" >> "$log"

# True while a live gate suite waits for the suite lock (--yield).
gate_waits() {
  local w
  [[ -n $ydir ]] || return 1
  for w in "$ydir"/suite.want.*; do
    [[ -e $w ]] && kill -0 "${w##*.}" 2>/dev/null && return 0
  done
  return 1
}

while ((left_n > 0)); do
  now=$(date +%s)
  left=$((end - now))
  if ((left <= 0 || size < 1)); then
    echo "stopped: $(wc -l < "$ran" | tr -d ' ') of $total mutants, $((left > 0 ? left : 0)) s left" | tee -a "$log"
    exit 124
  fi
  if [[ -n $stopf && -e $stopf ]]; then
    echo "stopped: $(wc -l < "$ran" | tr -d ' ') of $total mutants, the stop file $stopf is there" | tee -a "$log"
    exit 124
  fi
  if gate_waits; then
    echo "yielded: $(wc -l < "$ran" | tr -d ' ') of $total mutants, a gate suite waits for the suite lock" | tee -a "$log"
    exit 124
  fi
  ((size <= left_n)) || size=$left_n
  mapfile -t ids < <(sed -n "$((pos + 1)),$((pos + size))p" "$todo")
  batch=$((batch + 1))
  out=$(mktemp)
  t0=$(date +%s)
  set +e
  # Its own process group, so a gate suite that starts waiting can stop the
  # whole batch, children included, at once (testFramer-lag). In the run 12
  # roll-forward one batch ran 182 s and the gate waited it out.
  setsid timeout "$left" "$@" "${ids[@]}" > "$out" 2>&1 &
  bpid=$!
  yielded=''
  while kill -0 "$bpid" 2>/dev/null; do
    # The stop file too: wrap takes the copy, and in the run 12 roll-forward
    # a 60-mutant batch ran 235 s while wrap waited for the lock.
    if gate_waits || [[ -n $stopf && -e $stopf ]]; then
      yielded=1
      kill -TERM -- "-$bpid" 2>/dev/null || kill -TERM "$bpid" 2>/dev/null
      break
    fi
    sleep 1
  done
  wait "$bpid"
  rc=$?
  set -e
  if [[ -n $yielded ]]; then
    rm -f "$out"
    why="a gate suite"
    [[ -z $stopf || ! -e $stopf ]] || why="the stop file $stopf"
    echo "batch $batch: $size mutants stopped after $(($(date +%s) - t0)) s for $why, kept out of the results and still due" >> "$log"
    echo "yielded: $(wc -l < "$ran" | tr -d ' ') of $total mutants, for $why" | tee -a "$log"
    exit 124
  fi
  secs=$(($(date +%s) - t0))
  cat "$out"
  if ((rc != 0)) && [[ -n $abort ]] && grep -qE "$abort" "$out"; then
    rm -f "$out"
    echo "batch $batch: baseline failed, exit $rc, nothing recorded" >> "$log"
    exit "$rc"
  fi
  bad=$(tr '\r' '\n' < "$out" | grep -m1 -E "$collect" || true)
  if [[ -n $bad ]]; then
    why=$(tr '\r' '\n' < "$out" | grep -m1 -E '^E +[A-Za-z_.]*(Error|Exception)' || true)
    rm -f "$out"
    echo "batch $batch: the tests didn't collect, exit $rc, nothing recorded: ${why:-$bad}" >> "$log"
    exit 65
  fi
  rm -f "$out"
  if ((rc == 126 || rc == 127)); then
    echo "batch $batch: the tool didn't start, exit $rc, nothing recorded" >> "$log"
    exit "$rc"
  fi
  printf '%s\n' "${ids[@]}" >> "$ran"
  if [[ -n $desel ]]; then
    for id in "${ids[@]}"; do printf '%s\t%s\n' "$id" "$desel"; done >> "$dir/ran-deselect.tsv"
  fi
  pos=$((pos + size)) left_n=$((left_n - size))
  if ((rc == 124 && $(date +%s) >= end - 1)); then
    printf '%s\n' "${ids[@]}" >> "$dir/cut.txt"
    echo "batch $batch: $size mutants in $secs s, cut by the stop, exit 124, kept out of the results" >> "$log"
    echo "stopped: $(wc -l < "$ran" | tr -d ' ') of $total mutants, $(grep -c . "$dir/cut.txt") cut, 0 s left" | tee -a "$log"
    exit 124
  fi
  room=$((end - $(date +%s)))
  [[ -z $bsecs ]] || ((room <= bsecs)) || room=$bsecs
  next=$(bash "$here/mutants.sh" size "$room" "$secs" "$size" "$left_n")
  # Cheap mutants early don't say what the next ones cost, so a batch
  # grows at most MUTBATCH_GROWTH times the last one (default 4).
  grow=${MUTBATCH_GROWTH:-4}
  [[ -z $bsecs ]] || ((next <= size * grow)) || next=$((size * grow))
  # MUTBATCH_MAX caps a batch outright. A merge job's batch can be stopped
  # for a gate suite and its work lost, and per-mutant cost varies 5 times
  # within a run, so a time estimate alone let one batch run 236 s.
  [[ -z ${MUTBATCH_MAX:-} ]] || ((next <= MUTBATCH_MAX)) || next=$MUTBATCH_MAX
  # The cap alone can't stop a run that has time for one more mutant.
  if [[ -n $bsecs ]] && ((next == 0 && left_n > 0 && end - $(date +%s) > secs / size + 1)); then next=1; fi
  echo "batch $batch: $size mutants in $secs s, $(awk -v s="$secs" -v n="$size" 'BEGIN { printf "%.2f", (s < 1 ? 1 : s) / n }') s each, exit $rc, $((end - $(date +%s))) s left, next $next" >> "$log"
  if [[ -n $each ]] && ((rc == 0)); then
    printf '%s\n' "${ids[@]}" > "$bids"
    bash -c "$each \"\$@\"" each "$bids" || echo "batch $batch: --each failed, exit $?" >> "$log"
  fi
  size=$next
done
echo "queue done: $(wc -l < "$ran" | tr -d ' ') of $total mutants in $batch batches" | tee -a "$log"
