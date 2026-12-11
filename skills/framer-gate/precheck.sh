#!/usr/bin/env bash
# Run the gate's checks and suite ahead of the gate (testFramer-own.150).
# usage: precheck.sh checks ROOT ID [--no-wait]
#        precheck.sh suite ROOT ID [--no-wait]
#        precheck.sh next ROOT | bead ROOT ID | ready ROOT ID | wait ROOT [S] | batch ROOT | batched ROOT
#
# In run 8 each merge waited on the checks, Frank's read, the merge and the
# suite, one after another, and workers sat idle at 0 of 3 in 25 of 42
# status lines. While Frank reads one bead, `next` runs the checks and the
# suite for each other awaiting bead, so its read starts ready.
#
# It runs framer-gate's own snippets from the SKILL.md beside it, with the
# gate's names set (ID, ROOT, WT, BR, run.env and T), so a pre-check and
# the gate run the same commands.
#
# checks runs sut-check, verb-check, check-tests, check-brief, kill-check,
# dup-check, conv-check and paths, in order, and prints what each prints. It reuses the last result while the bead's
# branch is still at the head they ran on, or at the merge of main the
# suite step made on it. The checks read the branch against its merge base
# with main, so a merge on main doesn't change them. A rework's new commit
# does.
#
# suite runs merge-main, then gate-suite, unless the conflict line shows.
# It reuses the last result while main and the branch are where it ran.
# Another merge on main makes it stale, so it merges main in and runs the
# suite again. It prints `suite=<exit>` last.
#
# A call waits for a run of the same step on the same bead, then reuses it.
# Each result lives in .framer/logs/gate-<ID>.pre and gate-<ID>.pre.<step>.
#
# next takes each bead awaiting read in the gate's order (capabilities,
# then priority, then the oldest), skips the one framer-gate shows Frank
# (its gate-<ID>.start, newer than the branch's last commit), and runs
# checks then suite on each one not
# current. A bead its checks send back (sut=1, verb=1, tests=1, kill=1,
# dup=1 or conv=1) gets no suite. A second `next` exits while one runs.
#
# The gate never runs a check in the session's own turn (testFramer-own.210).
# In run 11 the session ran 3 beads' checks one after another in its
# foreground, and workers sat at 0 of 3 for 8 minutes. So next runs up to
# GATE_JOBS beads at once (default 4).
#
# Kill checks and suites run side by side, capped by free memory
# (testFramer-0sf). Each runs in its bead's own worktree. In demo-qs-2 one
# VM-wide kill.lock made the gate merge about one bead per 5 minutes, with
# 60 waiting. A kill check or suite starts only while MemAvailable, less
# what running ones may still grow by, keeps GATE_CHECK_MB for it and
# GATE_MEM_FLOOR_MB spare, and fewer than GATE_HEAVY_JOBS run. One always
# may run. A test-only bead's kill check holds kill.lock shared. Any other
# bead's holds it alone, since its change can reach shared code or the
# shared venv. Suites hold suite.lock shared unless a harness/support
# ready.sh says the stand-up has a service, or GATE_SUITE_SHARED=0. The
# per-merge mutation job still takes suite.lock alone.
#
# A test-only bead adds or changes test files under harness/<layer>/ and
# nothing else: no SUT, no harness/support, no conftest.py or runner. Its
# suite stays current while main gains only other test files whose names
# differ from its own. batch merges such beads together once each passed
# its checks, its route says auto and its own suite passed. It merges them
# in .framer/wt/batch, runs one suite there, and moves main only when that
# passes. A failing batch splits in halves until the bead that fails alone
# goes back as rework. Each bead still gets its own merge commit, gate-log
# entry and close. batched prints what batches merged or sent back since
# its last call, one line each.
#
# checks and suite with --no-wait print a current result, or start `bead`
# in the background and exit 3, so the gate returns to framer-run at once.
# bead runs checks then suite for one bead, as next does.
# ready prints ID when its checks are current, or the first other awaiting
# bead whose checks are, an accepted one with its suite current first.
# With none, it starts next in the background, prints "running <ids>" and
# exits 3. wait waits up to S seconds (default 300, at most 900) for a
# result newer than the call, prints "precheck: <id> ready" and exits.
# One wait runs at a time.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SKILL=$here/SKILL.md
usage() { sed -n '3,5p' "$0" >&2; exit 2; }
TR=$here/../framer-run
[[ $# -ge 2 ]] || usage
cmd=$1 ROOT=${2%/}
nowait=''
[[ ${*: -1} == --no-wait ]] && { nowait=1; set -- "${@:1:$#-1}"; }
[[ $ROOT == /* ]] || { echo "precheck: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
LG=$ROOT/.framer/logs
mkdir -p "$LG"

snippet() {
  NAME=$1 awk '
    !on && $0 ~ /^ *```bash / { t = $0; sub(/^ */, "", t); if (t == "```bash " ENVIRON["NAME"]) { on = 1; ind = length($0) - length(t); next } }
    on && $0 ~ /^ *```$/ { exit }
    on { print substr($0, ind + 1) }' "$SKILL"
}

# Run one snippet as the gate would, its output to stdout.
run_snippet() {
  local body
  body=$(snippet "$1")
  [[ -n $body ]] || { echo "precheck: no snippet $1 in $SKILL"; return 2; }
  # shellcheck disable=SC2016 # expanded in the snippet's shell
  ID=$2 ROOT=$ROOT bash -c 'WT="$ROOT/.framer/wt/$ID"; BR="bead/$ID"; . "$ROOT/.framer/run.env"; T=$(( ($(date +%s) - ${BUILD_START:-$(date +%s)}) / 60 )); mkdir -p "$ROOT/.framer/logs"
'"$body" </dev/null
}

sha() { git -C "$ROOT" rev-parse -q --verify "$1" 2>/dev/null; }

# A knob from the environment, else run.env's last value, else the default.
knob() {
  local v=${!1:-}
  [[ -n $v ]] || v=$(sed -n "s/^$1=//p" "$ROOT/.framer/run.env" 2>/dev/null | tail -n 1)
  echo "${v:-$2}"
}

# MemAvailable in MB. PRECHECK_MEMINFO stands in for /proc/meminfo in tests.
avail_mb() { awk '/^MemAvailable:/ { print int($2 / 1024) }' "${PRECHECK_MEMINFO:-/proc/meminfo}"; }

# The RSS of a process and all its children, in MB.
tree_mb() {
  ps -eo pid=,ppid=,rss= | awk -v root="$1" '{ up[$1] = $2; r[$1] = $3 } END {
    in_[root] = 1; more = 1
    while (more) { more = 0; for (k in up) if (!(k in in_) && (up[k] in in_)) { in_[k] = 1; more = 1 } }
    s = 0; for (k in in_) s += r[k]; print int(s / 1024) }'
}

# Wait for room to start one kill check or suite, then register this
# process under logs/mem/. Each running one may still grow to GATE_CHECK_MB,
# so what it hasn't reached yet counts as taken. Exit 75 past the wait.
mem_take() {
  local need floor cap fd f pid n owed av t0 m
  need=$(knob GATE_CHECK_MB 600) floor=$(knob GATE_MEM_FLOOR_MB 1000) cap=$(knob GATE_HEAVY_JOBS 4)
  mkdir -p "$LG/mem"
  t0=$(date +%s)
  exec {fd}>> "$LG/mem.lock"
  while :; do
    flock "$fd"
    n=0 owed=0
    for f in "$LG"/mem/*; do
      [[ -e $f ]] || continue
      pid=${f##*/}
      kill -0 "$pid" 2>/dev/null || { rm -f "$f"; continue; }
      n=$((n + 1))
      m=$(( $(cat "$f" 2>/dev/null || echo "$need") - $(tree_mb "$pid") ))
      (( m <= 0 )) || owed=$((owed + m))
    done
    av=$(avail_mb)
    if (( n == 0 || (n < cap && ${av:-0} - owed - need >= floor) )); then
      echo "$need" > "$LG/mem/$BASHPID"
      echo "$(date +%s) take $BASHPID running=$n avail=${av}MB owed=${owed}MB" >> "$LG/mem.log"
      flock -u "$fd"; exec {fd}>&-
      return 0
    fi
    flock -u "$fd"
    if (( $(date +%s) - t0 >= ${PRECHECK_LOCK_WAIT:-3600} )); then exec {fd}>&-; return 75; fi
    sleep "${PRECHECK_MEM_POLL:-2}"
  done
}

mem_give() { rm -f "$LG/mem/$BASHPID"; }

# A test file under harness/<layer>/, outside harness/support. conftest.py,
# __init__.py, runners, requirements and helpers don't match, so a bead
# that changes one isn't test-only.
is_test_path() {
  [[ $1 == harness/*/* && $1 != harness/support/* ]] || return 1
  [[ ${1##*/} =~ ^test_[^/]*\.py$|_test\.(py|go|rb|js|ts)$|\.(test|spec)\.(js|jsx|ts|tsx|mjs)$|\.bats$ ]]
}

# The bead's own changes, "status TAB path" a line, against its merge base.
bead_changes() { git -C "$ROOT" diff --name-status --no-renames "main...bead/$1" 2>/dev/null; }

# True when every line of "status TAB path" adds or changes a test file.
all_tests() {
  local s p n=0
  while IFS=$'\t' read -r s p; do
    [[ -n $s ]] || continue
    [[ ($s == A || $s == M) ]] && is_test_path "$p" || return 1
    n=$((n + 1))
  done <<< "$1"
  (( n > 0 ))
}

test_only() { all_tests "$(bead_changes "$1")"; }

# True when two "status TAB path" lists share no file name. pytest without
# an __init__.py can't hold two test files of one name in a layer, so a
# shared name counts as a clash, even in other folders.
disjoint() {
  ! comm -12 <(cut -f2 <<< "$1" | sed 's|.*/||' | sort -u) <(cut -f2 <<< "$2" | sed 's|.*/||' | sort -u) | grep -q .
}

# True when any of the paths exists, as a glob that matched.
any() { local f; for f in "$@"; do [[ -e $f ]] && return 0; done; return 1; }

# kill.lock is shared for a test-only bead's kill check. suite.lock is
# shared unless the stand-up has a service (a harness/support ready.sh in
# main or the tree) or GATE_SUITE_SHARED=0.
lock_mode() {
  local lock=$1 id=$2 tree=${3:-}
  case $lock in
    kill.lock) test_only "$id" && echo -s || echo -x ;;
    suite.lock)
      case $(knob GATE_SUITE_SHARED auto) in
        0) echo -x ;;
        1) echo -s ;;
        *) if any "$ROOT"/harness/support/*/ready.sh || { [[ -n $tree ]] && any "$tree"/harness/support/*/ready.sh; }; then echo -x; else echo -s; fi ;;
      esac ;;
    *) echo -x ;;
  esac
}

# Run a command that runs the harness: take kill.lock or suite.lock in its
# mode, then room in memory. Exit 75 when either never came.
# usage: heavy LOCK MODE COMMAND...
heavy() {
  local lock=$1 mode=$2 fd rc
  shift 2
  exec {fd}>> "$LG/$lock"
  # A gate suite outranks a per-merge mutation batch: while this waits, a
  # suite.want file tells mutbatch.sh to stop before its next batch
  # (testFramer-lag). The pid ends its name, so a dead waiter's file is ignored.
  if ! flock -n "$mode" "$fd"; then
    [[ $lock != suite.lock ]] || : > "$LG/suite.want.$BASHPID"
    if ! flock -w "${PRECHECK_LOCK_WAIT:-3600}" "$mode" "$fd"; then
      rm -f "$LG/suite.want.$BASHPID"; exec {fd}>&-; echo "precheck: $lock stayed held"; return 75
    fi
  fi
  if ! mem_take; then
    rm -f "$LG/suite.want.$BASHPID"; exec {fd}>&-; echo "precheck: no room in memory for $lock's run"; return 75
  fi
  rm -f "$LG/suite.want.$BASHPID"
  # pytest's cache under a shared rootdir, such as sut/ for the cover run,
  # would take writes from several checks at once.
  PYTEST_ADDOPTS="${PYTEST_ADDOPTS:+$PYTEST_ADDOPTS }-p no:cacheprovider" "$@"
  rc=$?
  mem_give
  exec {fd}>&-
  return "$rc"
}

# True when a run of this bead's checks (or suite) holds its lock now.
busy() {
  local fd
  exec {fd}>> "$LG/precheck-$1.lock"
  if flock -n "$fd"; then exec {fd}>&-; return 1; fi
  exec {fd}>&-
  return 0
}

# Close every file this shell holds open past stderr, so a long child holds
# none of this process's locks. A batch's post-merge started mutinc.sh, which
# kept batch.lock and precheck.lock held through a 12 minute mutation job
# in the demo-qs-2 replay (testFramer-0sf), and no bead was checked or merged.
nofds() {
  local f n
  for f in "/proc/$BASHPID/fd"/*; do
    n=${f##*/}
    [[ $n =~ ^[0-9]+$ ]] && (( n > 2 && n != 255 )) && eval "exec $n>&-"
  done
  return 0
}

bg_self() {
  ( nofds; exec setsid nohup bash "$here/precheck.sh" "$@" >> "$LG/precheck.log" 2>&1 < /dev/null ) &
}

awaiting_ids() {
  bd list --status in_progress --label awaiting-read --limit 0 --json </dev/null 2>/dev/null | jq -r '
    def has($l): (.labels // []) | index($l) != null;
    [.[] | select(has("awaiting-read"))] | sort_by((has("capability") | not), .priority, .created_at, .id) | .[].id'
}

# Load gate-<ID>.pre into pre_* names. save_pre reads them back by name.
# shellcheck disable=SC2034
load_pre() {
  local k v
  pre_head0='' pre_head1='' pre_tests='' pre_check='' pre_kill='' pre_dup='' pre_conv='' pre_sut='' pre_verb='' pre_checked=''
  pre_suite='' pre_main='' pre_suite_head='' pre_suited='' pre_merge='' pre_route=''
  [[ -f $LG/gate-$1.pre ]] || return 0
  while IFS='=' read -r k v; do
    case $k in head0|head1|tests|check|kill|dup|conv|sut|verb|checked|suite|main|suite_head|suited|merge|route) printf -v "pre_$k" '%s' "$v" ;; esac
  done < "$LG/gate-$1.pre"
}

save_pre() {
  local id=$1
  {
    for k in head0 head1 tests check kill dup conv sut verb checked suite main suite_head suited merge route; do
      v=pre_$k
      printf '%s=%s\n' "$k" "${!v}"
    done
  } > "$LG/gate-$id.pre.tmp" && mv "$LG/gate-$id.pre.tmp" "$LG/gate-$id.pre"
}

# The check snippets, in the order they run. sut-check goes first, since a
# bead that changes sut/ goes back whatever the others say. verb-check is
# next, for the same reason: a bead that writes a verb's script goes back
# (testFramer-2fw.7).
CHECKS="sut-check verb-check check-tests check-brief kill-check dup-check conv-check paths"

# After load_pre: true when a check sends the bead back, so it gets no suite.
sent_back() { [[ $pre_sut == 1 || $pre_verb == 1 || $pre_tests == 1 || $pre_kill == 1 || $pre_dup == 1 || $pre_conv == 1 ]]; }

code() { sed -nE "s/^$1=([0-9]+)\$/\\1/p" "$2" 2>/dev/null | tail -n 1; }

checks_current() {
  local head=$2
  load_pre "$1"
  [[ -n $pre_tests && -n $head && ( $head == "$pre_head0" || $head == "$pre_head1" ) ]]
}

# After load_pre: true when the bead's suite result still stands on this
# main. It does when it ran on this main, or (testFramer-0sf) when it
# passed, the bead is test-only, and main since then gained only test
# files whose names differ from the bead's. Everything else runs again.
suite_holds() {
  local id=$1 head=$2 main=$3 gained
  [[ -n $pre_suited && -n $head && $pre_suite_head == "$head" ]] || return 1
  [[ $pre_main == "$main" ]] && return 0
  [[ $pre_suite == 0 && $pre_merge == ok && -n $pre_main ]] || return 1
  git -C "$ROOT" merge-base --is-ancestor "$pre_main" "$main" 2>/dev/null || return 1
  gained=$(git -C "$ROOT" diff --name-status --no-renames "$pre_main" "$main")
  all_tests "$gained" || return 1
  local own
  own=$(bead_changes "$id")
  all_tests "$own" && disjoint "$own" "$gained"
}

do_checks() {
  local id=$1 fd head s
  # The lock is held through this call only. next calls this again for a
  # bead in the same process, and a second open of a held lock waits on it.
  exec {fd}>> "$LG/precheck-$id.lock"
  if ! flock -w "${PRECHECK_WAIT:-900}" "$fd"; then exec {fd}>&-; echo "precheck: $id's checks are still running elsewhere"; return 2; fi
  head=$(sha "bead/$id") || { exec {fd}>&-; echo "precheck: no branch bead/$id"; return 2; }
  if checks_current "$id" "$head"; then
    echo "precheck: from the pre-check at $(date -d "@$pre_checked" +%H:%M:%S) on bead/$id ${head:0:7}"
  else
    echo "precheck: ran the checks now on bead/$id ${head:0:7}"
    for s in $CHECKS; do
      if [[ $s == kill-check ]]; then
        heavy kill.lock "$(lock_mode kill.lock "$id")" run_snippet "$s" "$id" > "$LG/gate-$id.pre.$s" 2>&1
        [[ $? -ne 75 ]] || { exec {fd}>&-; echo "precheck: $id's kill check waited too long for kill.lock or memory"; return 2; }
      else
        run_snippet "$s" "$id" > "$LG/gate-$id.pre.$s" 2>&1
      fi
    done
    # The route too, so batch knows which beads merge on their own. The
    # gate's route step runs it again on the same files.
    run_snippet route "$id" > "$LG/gate-$id.pre.route" 2>&1
    load_pre "$id"
    pre_head0=$head pre_head1=$head pre_checked=$(date +%s)
    # shellcheck disable=SC2034 # save_pre writes them by name
    pre_tests=$(code tests "$LG/gate-$id.pre.check-tests")
    # shellcheck disable=SC2034
    pre_check=$(code check "$LG/gate-$id.pre.check-brief")
    pre_kill=$(code kill "$LG/gate-$id.pre.kill-check")
    pre_dup=$(code dup "$LG/gate-$id.pre.dup-check")
    # shellcheck disable=SC2034
    pre_route=$(code route "$LG/gate-$id.pre.route")
    # shellcheck disable=SC2034
    pre_conv=$(code conv "$LG/gate-$id.pre.conv-check")
    # shellcheck disable=SC2034
    pre_sut=$(code sut "$LG/gate-$id.pre.sut-check")
    # shellcheck disable=SC2034
    pre_verb=$(code verb "$LG/gate-$id.pre.verb-check")
    pre_tests=${pre_tests:-2}
    save_pre "$id"
  fi
  exec {fd}>&-
  for s in $CHECKS; do cat "$LG/gate-$id.pre.$s"; done
}

do_suite() {
  local id=$1 fd head main rc merge
  exec {fd}>> "$LG/precheck-$id.suite.lock"
  if ! flock -w "${PRECHECK_WAIT:-900}" "$fd"; then exec {fd}>&-; echo "precheck: $id's suite is still running elsewhere"; return 2; fi
  head=$(sha "bead/$id") || { exec {fd}>&-; echo "precheck: no branch bead/$id"; return 2; }
  main=$(sha main)
  load_pre "$id"
  if [[ -n $pre_suited && $pre_main == "$main" && $pre_suite_head == "$head" ]]; then
    echo "precheck: suite from the pre-check at $(date -d "@$pre_suited" +%H:%M:%S) on main ${main:0:7}"
  elif suite_holds "$id" "$head" "$main"; then
    echo "precheck: suite from the pre-check at $(date -d "@$pre_suited" +%H:%M:%S) on main ${pre_main:0:7}. Main gained only other test files since, so it stands on ${main:0:7}"
  else
    echo "precheck: ran the suite now on main ${main:0:7}"
    : > "$LG/gate-$id.pre.gate-suite"
    run_snippet merge-main "$id" > "$LG/gate-$id.pre.merge-main" 2>&1
    if grep -q '^CONFLICT' "$LG/gate-$id.pre.merge-main"; then
      merge=conflict rc=''
    else
      heavy suite.lock "$(lock_mode suite.lock "$id" "$ROOT/.framer/wt/$id")" run_snippet gate-suite "$id" > "$LG/gate-$id.pre.gate-suite" 2>&1
      rc=$?
      [[ $rc -ne 75 ]] || { exec {fd}>&-; echo "precheck: $id's suite waited too long for suite.lock or memory"; return 2; }
      merge=ok
      echo "suite=$rc" >> "$LG/gate-$id.pre.gate-suite"
    fi
    load_pre "$id"
    # shellcheck disable=SC2034 # save_pre writes them by name
    pre_merge=$merge pre_suite=$rc pre_main=$main pre_suited=$(date +%s)
    pre_suite_head=$(sha "bead/$id")
    # The merge made a new head. The checks still hold on it.
    [[ -z $pre_tests ]] || pre_head1=$pre_suite_head
    save_pre "$id"
  fi
  exec {fd}>&-
  cat "$LG/gate-$id.pre.merge-main" "$LG/gate-$id.pre.gate-suite"
}

# A background pre-check that can't run raises a block on the page
# (testFramer-6w8.5), with this bead's rerun as its retry, and one that
# runs clears it. block STEP REASON raises, block_ok clears.
BLOCKS_PY=$here/../framer-run/blocks.py
block() {
  python3 "$BLOCKS_PY" raise "$ROOT" precheck "The gate's $2 for $1 couldn't run: ${3#precheck: }" --source "precheck:$1" \
    --retry "$(printf '%q ' bash "$here/precheck.sh" bead "$ROOT" "$1")" >/dev/null 2>&1 || true
}
block_ok() {
  [[ -f $ROOT/.framer/blocks.tsv ]] && grep -qF "precheck:$1" "$ROOT/.framer/blocks.tsv" || return 0
  python3 "$BLOCKS_PY" clear "$ROOT" --kind precheck --source "precheck:$1" >/dev/null 2>&1 || true
}

# Checks, then the suite unless the checks send the bead back.
do_bead() {
  local id=$1 out
  if ! out=$(do_checks "$id"); then
    block "$id" checks "$(tail -n 1 <<<"$out")"
    echo "precheck: $id's checks couldn't run"
    return 0
  fi
  load_pre "$id"
  if sent_back; then
    block_ok "$id"
    echo "precheck: $id checked, its checks send it back, no suite"
    return 0
  fi
  if ! out=$(do_suite "$id"); then
    block "$id" suite "$(tail -n 1 <<<"$out")"
    echo "precheck: $id's suite couldn't run"
    return 0
  fi
  block_ok "$id"
  echo "precheck: $id checked and its suite run"
}

# True when the bead needs nothing run: its checks hold, and they send it
# back or its suite still stands on this main.
current() {
  local b=$1 head main
  head=$(sha "bead/$b") || return 0
  main=$(sha main)
  checks_current "$b" "$head" && { sent_back || suite_holds "$b" "$head" "$main"; }
}

# Shown live since its last commit. A rework's commit is newer.
shown() {
  local head
  head=$(sha "bead/$1") || return 1
  [[ -f $LG/gate-$1.start ]] && (( $(stat -c %Y "$LG/gate-$1.start") >= $(git -C "$ROOT" log -1 --format=%ct "$head") ))
}

# The session took the bead at the gate's auto-read since its last commit.
taken() {
  local head
  head=$(sha "bead/$1") || return 1
  [[ -f $LG/gate-$1.depth ]] && (( $(stat -c %Y "$LG/gate-$1.depth") >= $(git -C "$ROOT" log -1 --format=%ct "$head") ))
}

# True when a batch may merge the bead: test-only, every check passed, its
# route is auto, its own suite passed and still stands on main, and no one
# shows or merges it live.
batchable() {
  local id=$1 head main
  head=$(sha "bead/$id") || return 1
  main=$(sha main)
  checks_current "$id" "$head" || return 1
  [[ $pre_tests == 0 && $pre_kill == 0 && $pre_dup == 0 && $pre_route == 0 && $pre_suite == 0 ]] || return 1
  suite_holds "$id" "$head" "$main" || return 1
  [[ ! -e $LG/gate-$id.accepted && ! -e $LG/gate-$id.start ]] || return 1
  taken "$id" && return 1
  test_only "$id"
}

do_next() {
  local g ids b jobs main
  jobs=$(knob GATE_JOBS 4)
  exec {g}>> "$LG/precheck.lock"
  flock -n "$g" || { echo "precheck: one is running"; return 0; }
  for _ in $(seq 20); do
    ids=()
    while read -r b; do
      [[ -n $b ]] || continue
      sha "bead/$b" >/dev/null || continue
      shown "$b" && continue
      current "$b" && continue
      ids+=("$b")
    done < <(awaiting_ids)
    for b in "${ids[@]}"; do
      while (( $(jobs -rp | wc -l) >= jobs )); do
        wait -n
        # A bead just finished, so a batch may have one more to take.
        ( start_batch )
      done
      do_bead "$b" &
    done
    wait
    # A batch running now may have missed the last bead, so wait for it and
    # run one more. A batch that moved main can make other beads stale.
    main=$(sha main)
    do_batch wait > /dev/null
    (( ${#ids[@]} )) || [[ $(sha main) != "$main" ]] || break
  done
  echo "precheck: every awaiting bead is current"
}

# The bead the gate takes: this one when its checks are current, else the
# first other awaiting bead that is, and an accepted bead whose suite ran
# on this main before either. A bead a batch will merge isn't taken.
do_ready() {
  local id=$1 b head order=() main
  order=("$id")
  while read -r b; do [[ -n $b && $b != "$id" ]] && order+=("$b"); done < <(awaiting_ids)
  main=$(sha main)
  for b in "${order[@]}"; do
    [[ -f $LG/gate-$b.accepted ]] || continue
    head=$(sha "bead/$b") || continue
    load_pre "$b"
    if suite_holds "$b" "$head" "$main" && ! busy "$b.suite"; then echo "$b"; return 0; fi
  done
  for b in "${order[@]}"; do
    head=$(sha "bead/$b") || continue
    [[ ! -e $LG/gate-$b.batch ]] || continue
    batchable "$b" && continue
    if checks_current "$b" "$head" && ! busy "$b"; then echo "$b"; return 0; fi
  done
  bg_self next "$ROOT"
  echo "running ${order[*]}"
  return 3
}

do_wait() {
  local g t0 cap=${1:-300} f b
  (( cap <= 900 )) || cap=900
  exec {g}>> "$LG/precheck-wait.lock"
  flock -n "$g" || { echo "precheck: a wait is running"; return 0; }
  t0=$(date +%s)
  for _ in $(seq $(( cap * 2 ))); do
    for f in "$LG"/gate-*.pre "$LG/batch/report.tsv"; do
      [[ -f $f ]] || continue
      if (( $(stat -c %Y "$f") >= t0 )); then
        b=${f##*/gate-}
        [[ $f != */report.tsv ]] || b=batch.pre
        echo "precheck: ${b%.pre} ready"
        return 0
      fi
    done
    sleep 0.5
  done
  echo "precheck: nothing new in $cap s"
}

# --no-wait: print a current result, or start the bead in the background.
start_bead() {
  busy "$1" || busy "$1.suite" || bg_self bead "$ROOT" "$1"
  echo "precheck: $1's $2 are running in the background, log .framer/logs/precheck.log"
  return 3
}

# ---- batches (testFramer-0sf) ----

BD=$LG/batch

start_batch() {
  local fd
  exec {fd}>> "$LG/batch.lock"
  if flock -n "$fd"; then exec {fd}>&-; bg_self batch "$ROOT"; else exec {fd}>&-; fi
}

report() { mkdir -p "$BD"; printf '%s\t%s\n' "$(date +%s)" "$*" >> "$BD/report.tsv"; }

# Up to GATE_BATCH batchable beads in the gate's order, no two sharing a
# file name, each claimed with a gate-<id>.batch file. The session writes
# gate-<id>.depth at its auto-read and checks the claim before it merges,
# and the batch checks the depth file after it claims, so one of them
# always yields.
batch_pick() {
  local cap b got='' own n=0
  cap=$(knob GATE_BATCH 8)
  while read -r b; do
    [[ -n $b ]] || continue
    (( n < cap )) || break
    [[ ! -e $LG/gate-$b.batch ]] || continue
    batchable "$b" || continue
    own=$(bead_changes "$b")
    [[ -z $got ]] || disjoint "$own" "$got" || continue
    : > "$LG/gate-$b.batch"
    if taken "$b"; then rm -f "$LG/gate-$b.batch"; continue; fi
    got+=${got:+$'\n'}$own
    n=$((n + 1))
    echo "$b"
  done < <(awaiting_ids)
}

# The auto read, as the gate's auto-read snippet records it, before the
# merge empties the three-dot diff.
batch_read() { run_snippet auto-read "$1" > "$LG/gate-$1.pre.auto-read" 2>&1; }

# Merge IDS onto main in .framer/wt/batch, one merge commit each, and run
# the suite there. Exit 0 and main moved, 1 the suite failed or a merge
# clashed, 2 it couldn't run, 3 the stop is reached, 4 main moved meanwhile.
# BATCH_LOG names the suite's log after.
batch_try() {
  local wt=$ROOT/.framer/wt/batch main id title rc tip
  main=$(sha main)
  BATCH_LOG=''
  git -C "$ROOT" worktree remove --force "$wt" 2>/dev/null
  git -C "$ROOT" worktree prune 2>/dev/null
  git -C "$ROOT" worktree add -q --detach "$wt" "$main" || { echo "precheck: batch: couldn't add $wt"; return 2; }
  for id in "$@"; do
    title=$(bd show "$id" --json </dev/null 2>/dev/null | jq -r '.[0].title // ""')
    if ! git -C "$wt" merge -q --no-ff -m "Merge $id: $title" "bead/$id" > "$BD/merge-$id.out" 2>&1; then
      git -C "$wt" merge --abort 2>/dev/null
      echo "precheck: batch: $id didn't merge with main and the beads before it"
      BATCH_LOG="$BD/merge-$id.out"
      return 1
    fi
  done
  BATCH_LOG=$(cd "$ROOT" && bash "$here/../framer-work/run-log.sh" --path batch-gate)
  ( cd "$ROOT" && heavy suite.lock "$(lock_mode suite.lock "${1}" "$wt")" \
    bash "$here/../framer-work/run-log.sh" batch-gate -- env FRAMER_BEAD=batch "$wt/harness/run" ) > "$BD/suite.out" 2>&1
  rc=$?
  (( rc != 75 )) || { echo "precheck: batch: the suite waited too long for suite.lock or memory"; return 2; }
  (( rc == 0 )) || return 1
  tip=$(git -C "$wt" rev-parse HEAD)
  ( cd "$ROOT" && bash "$TR/framer.sh" merge-batch "$main" "$tip" "$@" ) > "$BD/land.out" 2>&1
  rc=$?
  cat "$BD/land.out"
  case $rc in 0) return 0 ;; 3) return 3 ;; 4) return 4 ;; *) return 2 ;; esac
}

# The close the gate's close step makes, with the batch's suite as the
# suite result, then remove-worktree as written. batch_land starts one
# post-merge for the whole batch after.
batch_finish() {
  local id=$1 n=$2 t s res title rel
  t=$(( ($(date +%s) - $(knob BUILD_START "$(date +%s)")) / 60 ))
  s=$(git -C "$ROOT" log main --merges -F --grep="Merge $id: " --format=%h -1)
  rel=${BATCH_LOG#"$ROOT"/}
  res=$(grep -E '^harness: (PASS|FAIL)' "$BATCH_LOG" 2>/dev/null | tail -1)
  title=$(bd show "$id" --json </dev/null | jq -r '.[0].title')
  bd update "$id" --remove-label awaiting-read --set-metadata merged_minute=$t </dev/null >/dev/null
  bd close "$id" --reason "merged $s in a batch of $n, ${res:-harness/run passed} on the merged main, log $rel" </dev/null >/dev/null
  bash "$here/gate-log.sh" auto --framer "$ROOT/.framer" --id "$id" --t "$t" --sha "${s:-none}" --title "$title" --suite "$BATCH_LOG" --depth auto
  ( cd "$ROOT" && bash "$TR/framer.sh" status "merged $id" >/dev/null 2>&1 )
  run_snippet remove-worktree "$id" >> "$BD/remove.out" 2>&1
  rm -f "$LG/gate-$id.batch"
  report "merged $id $s batch of $n, log $rel"
}

# The bead failed the suite alone on main, or didn't merge with it. It
# goes back as rework, as a red gate suite does.
batch_rework() {
  local id=$1 line rel why
  rel=${BATCH_LOG#"$ROOT"/}
  line=$(grep -nE '^(FAIL|harness: FAIL)|FAILED|^E  |CONFLICT' "$BATCH_LOG" 2>/dev/null | head -1)
  why="harness/run failed with $id merged on main, \"${line#*:}\", log $rel:${line%%:*}"
  [[ -n $line ]] || why="harness/run failed with $id merged on main, log $rel"
  bd update "$id" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by the batch suite: $why" </dev/null >/dev/null
  rm -f "$LG/gate-$id.batch"
  report "rework $id $why"
}

# Merge IDS together. When the suite fails, split them in halves and
# merge each half on the main the other left, down to one bead, which goes
# back as rework. A bad bead never lands, and good ones still merge.
batch_land() {
  local n=$# rc tries=0 half id
  while :; do
    batch_try "$@"
    rc=$?
    (( rc == 4 && tries++ < 3 )) || break
  done
  case $rc in
    0)
      for id in "$@"; do batch_finish "$id" "$n"; done
      ( nofds; cd "$ROOT" && bash "$TR/framer.sh" post-merge "$@" ) >> "$BD/post-merge.out" 2>&1 ;;
    1)
      if (( n == 1 )); then batch_rework "$1"
      else
        half=$(( n / 2 ))
        report "split a batch of $n, its suite failed, log ${BATCH_LOG#"$ROOT"/}"
        batch_land "${@:1:half}"
        batch_land "${@:half+1}"
      fi ;;
    3) for id in "$@"; do rm -f "$LG/gate-$id.batch"; report "stop $id not merged, stop reached"; done; return 3 ;;
    *) for id in "$@"; do rm -f "$LG/gate-$id.batch"; done; report "error a batch of $n couldn't run: $(tail -1 "$BD/suite.out" 2>/dev/null)"; return 2 ;;
  esac
  return 0
}

do_batch() {
  local g ids=() b
  mkdir -p "$BD"
  exec {g}>> "$LG/batch.lock"
  # The lock goes with this call, since next calls it again in one process.
  if [[ ${1:-} == wait ]]; then
    flock -w "${PRECHECK_LOCK_WAIT:-3600}" "$g" || { exec {g}>&-; return 0; }
  else
    flock -n "$g" || { exec {g}>&-; echo "precheck: a batch is running"; return 0; }
  fi
  for _ in $(seq 50); do
    mapfile -t ids < <(batch_pick)
    (( ${#ids[@]} )) || break
    for b in "${ids[@]}"; do batch_read "$b"; done
    echo "precheck: batch of ${#ids[@]}: ${ids[*]}"
    batch_land "${ids[@]}" || break
  done
  for b in "$LG"/gate-*.batch; do [[ -e $b ]] && rm -f "$b"; done
  git -C "$ROOT" worktree remove --force "$ROOT/.framer/wt/batch" 2>/dev/null
  exec {g}>&-
  return 0
}

# Each batch line since the last call: merged, rework, split, stop or error.
do_batched() {
  local fd n=0 seen
  [[ -f $BD/report.tsv ]] || return 0
  exec {fd}>> "$BD/report.lock"
  flock "$fd"
  seen=$(cat "$BD/reported" 2>/dev/null || echo 0)
  n=$(wc -l < "$BD/report.tsv")
  (( n > seen )) && tail -n +"$((seen + 1))" "$BD/report.tsv" | head -n "$((n - seen))" | cut -f2-
  echo "$n" > "$BD/reported"
  exec {fd}>&-
}

case $cmd in
  checks)
    [[ $# -eq 3 ]] || usage
    if [[ -n $nowait ]]; then
      head=$(sha "bead/$3") || { echo "precheck: no branch bead/$3"; exit 2; }
      if busy "$3" || ! checks_current "$3" "$head"; then start_bead "$3" checks; exit 3; fi
    fi
    do_checks "$3" ;;
  suite)
    [[ $# -eq 3 ]] || usage
    # A batch claimed it. The session's auto-read came after the claim, so
    # the batch merges it.
    if [[ -e $LG/gate-$3.batch ]]; then echo "precheck: $3 is merging in a batch"; exit 3; fi
    if [[ -n $nowait ]]; then
      head=$(sha "bead/$3") || { echo "precheck: no branch bead/$3"; exit 2; }
      load_pre "$3"
      if busy "$3.suite" || ! suite_holds "$3" "$head" "$(sha main)"; then
        start_bead "$3" suite; exit 3
      fi
    fi
    do_suite "$3" ;;
  next) [[ $# -eq 2 ]] || usage; do_next ;;
  bead) [[ $# -eq 3 ]] || usage; do_bead "$3" ;;
  ready) [[ $# -eq 3 ]] || usage; do_ready "$3" ;;
  wait) [[ $# -le 3 ]] || usage; do_wait "${3:-300}" ;;
  batch) [[ $# -eq 2 ]] || usage; do_batch ;;
  batched) [[ $# -eq 2 ]] || usage; do_batched ;;
  *) usage ;;
esac
