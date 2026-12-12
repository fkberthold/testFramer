#!/usr/bin/env bash
# Helper for the framer-run skill. It works from the root, sut/ or any
# worktree and always acts on the root. Every command is safe to rerun.
set -euo pipefail

ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
FR=$ROOT/.framer
CHECKPOINTS="CHECK_STANDUP CHECK_FIXTURES CHECK_E2E CHECK_API CHECK_STOP"

usage() {
  cat >&2 <<'EOF'
usage: framer.sh <command>
  stage            first stage whose done test fails: setup recon picks plan approve build wrap done
  clock            T+mm, or pre+mm before BUILD_START, plus "unread n/cap workers w/max" during the build
  status [text]    rewrite .framer/status as one line and print it
  picks            each open pick key, one per line
  pick KEY ANSWER  set KEY's pick to "Pick: ANSWER [frank]". No ANSWER reads it from stdin.
                   deselect on a fail- key lists its Test: id in .framer/deselect.txt
  url              the stand-up URL for Frank's browser, port plus FRAMER_PORT_OFFSET
  go               Frank approved the plan: append PLAN_GO once. Refused while measures stops the run
  measures [--run] the full stop (testFramer-6ew.5): "STOP: ..." and exit 1 when recon's mutation run
                   scored no mutant or checked decisions measured no probe. --run runs checked.py first
                   when it hasn't measured. Plan, go and record wrap refuse while it stops
  unplan           before go, delete the run and its children so framer-plan can recreate them
  dispatch         claim ready beads after go, under WORKER_CAP and before CHECK_STOP, print each id.
                   UNREAD_CAP holds nothing since capabilities auto-merge (testFramer-own.170)
                   With a slot free and nothing ready, pull the top reserve bead that fits
  reserve          the reserve queue with estimates and reasons, also written to .framer/reserve.tsv
  hold [survivors] Frank's hold: stop pulling reserve beads. With survivors, stop only survivor beads
  unhold           Frank's resume: undo either hold
  pull ID          Frank's pull: make reserve bead ID the next pull, even under hold
  stop-at N|now    Frank's stop at T+N: no new dispatch from now (WORKER_CAP=0), merges until
                   T+N (CHECK_STOP=N), then wrap. A minute already past is now. BUILD_START never moves
  park             at wrap, mark the stop, defer each pulled bead not merged, its worktree kept,
                   and each bead awaiting read as "not merged, stop reached"
  merge ID BRANCH  merge a bead's branch into main. At CHECK_STOP or after park, refuse, defer the
                   bead and print "not merged, stop reached at T+mm", exit 3
  merge-batch BASE TIP ID...  move main from BASE to TIP, a batch's merge commits, under merge's lock and
                   stop. 3 at the stop with each bead deferred, 4 when main isn't BASE any more
  refill           with the reserve dry and time left, turn the top survivors into reserve beads
  writer-refill [--measure] [N]  draft one test bead per related group of open targets (probes the
                   tests run but never check, and survivors) that has an oracle, from .framer/checked/
                   (writer.py), and stop when none are left. N (PLAN_MAX_BEADS, 20) only stops a runaway.
                   --measure reruns checked.py first, so the checks merged beads added count
  survivors        each surviving mutant: turned into a test, killed, accepted or left.
                   Also written to .framer/survivors.tsv
  kill-check ID    run a survivor bead's mutants, then the live ones its new tests reach, against its branch. 0 killed or not a survivor
                   bead, 1 survived, 2 couldn't run
  resume           in_progress beads with no awaiting-read label
  blocked          blocked beads with their needs-* label
  defer-rest       defer every open, blocked, or in_progress and unread-free bead
  alarm            in build or wrap, sleep until T reaches the next checkpoint, then print it.
                   Any other stage, done included, prints "alarm off" and exits
  alarm stop       stop the running alarm, if any
  inbox wait       wait for a command from the viewer page, print each new one as
                   "inbox ID TARGET COMMAND", mark it seen and exit. Off at done
  inbox open       each page command seen but not done
  inbox done ID [REPLY]  mark page command ID done with a one-line reply (or stdin)
  inbox stop       stop the running inbox watcher, if any
  job start NAME -- CMD...  run CMD detached, with its pid, exit code, output and command under
                   logs/jobs/. --again in place of -- CMD reruns the stored command
  job status|wait|stop NAME  running, done with its exit code, dead, or never started. wait [S]
                   waits up to S seconds (540): exit 0 ended, 3 still running, 4 dead
  desk start|stop|status  the desk (desk.py), one per run: reads each page command once, applies the
                   mechanical words, hands judgment to the steward and queues the rest for the session
  event KIND TEXT  append "epoch TAB eN TAB KIND TAB TEXT" to .framer/events.tsv, print "event eN"
  events wait      wait for new events, print each as "event ID KIND TEXT", mark them seen and exit.
                   A queued event's text is "inbox ID TARGET COMMAND". Starts the desk when it's down.
                   Off at done, idle after FRAMER_EVENTS_WAIT seconds (3600)
  events open      each queued event whose page command has no reply yet
  events stop      stop the running events watcher, if any
  answer-check TARGET ID  a page gate answer's target (bead:<id> or -) against bead ID under read.
                   Prints "ok: ..." or the "refused: ..." reply for Frank, exit 1
  pulse            during a long wrap step, rewrite the status line every FRAMER_PULSE_SECONDS
                   (default 60) with the last event. Off at done
  pulse stop       stop the running pulse, if any
  record STAGE     commit tracked .framer files as "framer: record STAGE". At wrap it also stops the run's services
  services [stop]  list, or remove, the service containers labelled framer.root=<this root>
  docs-stale       each closed capability or test bead that guide.md, questions.md or BUILD.md doesn't name,
                   and each auto merge BUILD.md's read queue lacks or shows in the wrong state.
                   --lag S prints only what has been stale over S seconds since its merge.
                   --prose prints each merge the docs agent's last docs.log line lacks
  docs-render      render RECON.md and BUILD.md whole from facts and prose records, and move the Updated
                   lines of guide.md and questions.md. Calls that land during a render fold into one more render
  docs-render recon  render RECON.md whole now, once report.md is final. pick and record call it too
  docs-final       at wrap, render BUILD and PRESENT whole from the final state's facts and prose.
                   --close turns each prose slot the docs pass didn't reach into a one-line cut note
  docs-wait S      wait up to S seconds, capped at the wrap deadline, for the wrap docs pass's line
  wrap-left        seconds left before CHECK_STOP plus WRAP_MINUTES
  unclock          make this an unclocked run: append unclocked.env's keys to run.env once.
                   Every gate and value bar stays. Only time changes
  post-merge ID... after a merge, or a batch's merges, start the docs render, Explore's refresh, mutinc.sh, the
                   pre-check and the measure watch in the background. Every CHECKPOINT_EVERY merges, a checkpoint first
  watch [check]    the measure watch (watch.py): each place a measure didn't see the merged tests is a fault in
                   .framer/logs/watch/faults.tsv. A known fault gets one scripted repair as a job, and the rest
                   raise a measure-fault block. health.py runs it too
  watch check --wrap  at wrap's gain step: the check, with wrap's measure jobs due, so one that never ran is a fault
  watch repair F   start fault F's repair again, the block's retry
  watch repair-all at wrap before the measures, each open fault's fix once, in line
  watch list       the open and blocked faults
  checkpoint POINT save a checkpoint of this working repo at POINT (checkpoint.sh). Skips under
                   CHECKPOINT_MIN_FREE_GB free, and CHECKPOINT_SAVE=0 turns it off
  precheck         in the background, pre-check each awaiting bead not shown live, GATE_JOBS at once,
                   then merge test-only beads that passed in batches
  gate-wait [S]    wait up to S seconds (default 300) for a bead's gate checks or suite to land
  docs-check DOC   check RECON, BUILD or PRESENT against docs.md's rules, print each problem
  facts            rebuild .framer/docs/facts.json, every value the docs show, with its source
  prose CMD DOC .. write, cut, drop, check, show, todo or review prose records (prose.py), as prose todo PRESENT
  viewer           start the doc viewer's server unless it's up, print its URL
  propose KIND ARGS  file a bead for an Ask panel proposal: test MUTANT WHY, drop TEST WHY,
                   reclass MUTANT CLASS WHY. A test on a survivor goes to dispatch.
                   No ARGS reads them from stdin
  block raise KIND TEXT [--options a,b] [--source S] [--retry CMD]
                   raise a block on the page's strip (blocks.py), or update the open one of the same
                   kind and source. The retry command goes to logs/blocks/<id>.retry, never the page.
                   block clear ID (or --kind K [--source S]) clears it, block list prints the open ones
  session start [early|late] [unattended] | stop | status | restart | send TEXT
                   the orchestrator as a supervised claude -p stream-json session (session.sh). start
                   sends the start skill for MODE, restart sends "Resume the run.", send one message
  handback [start|status]  hand the tests back in the project's own layout (handback.sh): a clone
                   at the tested commit, each test at its home, their entry point run, and
                   .framer/handback/ with tests.patch, tests.bundle and SUMMARY.md. start runs it as
                   job handback, status prints its result
  export DIR [URL] write a static, read-only copy of the viewer, docs, Explore and linked files
                   to new DIR for plain hosting, with export-manifest.tsv, then check its links.
                   index.html is the report page (report.py). URL is the public harness repo it links
EOF
  exit 2
}

# run.env is shell. The last value of a key wins, so sourcing it is enough.
load_env() {
  RUN_START='' BUILD_START='' UNREAD_CAP='' CHECK_STOP='' PLAN_GO=''
  GATE_MINUTES=5 WRAP_BUFFER=3 WRAP_MINUTES=10 WRAP_DOCS_SECONDS=240 RESERVE_HOLD='' SURVIVOR_HOLD='' PULL_NEXT='' WORKER_CAP=3 MODE=''
  # shellcheck disable=SC2034 # read through ${!key} in cmd_alarm
  CHECK_STANDUP='' CHECK_FIXTURES='' CHECK_E2E='' CHECK_API=''
  # shellcheck source=/dev/null
  [[ ! -f $FR/run.env ]] || . "$FR/run.env"
  if [[ -z $CHECK_STOP || -z $UNREAD_CAP ]]; then
    echo "framer.sh: $FR/run.env has no CHECK_STOP or UNREAD_CAP. Copy templates/framer/run.env there." >&2
    exit 1
  fi
}

minutes_since() { echo $(( ($(date +%s) - $1) / 60 )); }

# Status of the run epic, or nothing when it doesn't exist yet.
run_status() {
  local out
  out=$(bd show framer-run --json </dev/null 2>/dev/null) || return 0
  jq -r '.[0].status' <<<"$out"
}

count_beads() {
  bd list --status "$1" --label-any capability,test --limit 0 --json </dev/null | jq length
}

# Capabilities being written or awaiting read, for the status line. A test
# or capability whose checks pass merges on its own (testFramer-own.120,
# .170), so no dispatch waits on this count.
unread() { bd count --status in_progress --label capability </dev/null; }

# Beads being written: in progress and not awaiting read. WORKER_CAP bounds them.
writing() {
  bd list --status in_progress --label-any capability,test --limit 0 --json </dev/null |
    jq '[.[] | select((.labels // []) | index("awaiting-read") | not)] | length'
}

GATE_LOG_SH=$(dirname "${BASH_SOURCE[0]}")/../framer-gate/gate-log.sh

# The read queue from gate-log.md: n, id, minute, unread or read.
read_queue() {
  [[ -f $FR/gate-log.md && -f $GATE_LOG_SH ]] || return 0
  bash "$GATE_LOG_SH" queue --framer "$FR"
}

open_pick_count() {
  local n
  n=$(grep -c '^Pick:[[:space:]]*$' "$FR/picks.md" 2>/dev/null || true)
  echo "${n:-0}"
}

cmd_stage() {
  if [[ ! -f $FR/sut.env || ! -d $ROOT/.beads ]]; then echo setup; return; fi
  local line1
  line1=$(head -n 1 "$FR/report.md" 2>/dev/null || true)
  if [[ $line1 != "STATUS: final"* ]]; then echo recon; return; fi
  load_env
  if [[ -z $BUILD_START || $(open_pick_count) -ne 0 ]]; then echo picks; return; fi
  local st
  st=$(run_status)
  if [[ -z $st ]]; then echo plan; return; fi
  if [[ -z $PLAN_GO ]]; then echo approve; return; fi
  if (( $(minutes_since "$BUILD_START") < CHECK_STOP )); then
    if (( $(count_beads open,in_progress,blocked) > 0 )) || [[ -n $(reserve_fits) ]] || survivor_fits || writer_fits || held_work; then
      echo build; return
    fi
  fi
  if [[ $st != closed ]]; then echo wrap; return; fi
  echo "done"
}

cmd_clock() {
  load_env
  local out st
  if [[ -n $BUILD_START ]]; then
    out="T+$(minutes_since "$BUILD_START")"
  elif [[ -n $RUN_START ]]; then
    out="pre+$(minutes_since "$RUN_START")"
  else
    out="pre+0"
  fi
  st=$(run_status)
  if [[ -n $st && $st != closed ]]; then out="$out unread $(unread)/$UNREAD_CAP workers $(writing)/$WORKER_CAP"; fi
  echo "$out"
}

# What the status line says about the current stage.
summary() {
  local f lane line1 lanes fails=''
  case $1 in
    setup) echo "setup incomplete" ;;
    recon)
      line1=$(head -n 1 "$FR/report.md" 2>/dev/null || true)
      lanes=$(grep -oE '[0-9]+/[0-9]+ lanes' <<<"$line1" || true)
      for f in "$FR"/recon/*.md; do
        [[ -f $f ]] || continue
        line1=$(head -n 1 "$f")
        if [[ $line1 == "STATUS: failed"* ]]; then
          lane=$(basename "$f" .md)
          fails="$fails, $lane failed: ${line1#STATUS: failed }"
        fi
      done
      echo "recon${lanes:+ $lanes}$fails" ;;
    picks)
      load_env
      if [[ -z $BUILD_START ]]; then echo "picks, report ready, waiting for the build to start"
      else echo "picks $(open_pick_count) open"; fi ;;
    approve) echo "plan ready, waiting for go or edit" ;;
    build)
      local closed active
      closed=$(count_beads closed)
      active=$(count_beads open,in_progress,blocked)
      echo "build $closed/$(( closed + active )) closed$(queue_summary)$(reserve_summary)" ;;
    *) echo "$1" ;;
  esac
}

queue_summary() {
  local n
  n=$(read_queue | awk -F'\t' '$4 == "unread"' | wc -l | tr -d ' ')
  (( n == 0 )) || printf ', queue %s unread' "$n"
}

cmd_status() {
  local line stage deaf
  stage=$(cmd_stage)
  line="$(date +%H:%M) $(cmd_clock) $(summary "$stage")"
  # A page command nobody is waiting for means the page is deaf (run 8, F2).
  deaf=$(page_deaf)
  if [[ -n $deaf ]]; then
    line="$line, page deaf, $deaf unseen"
    echo "framer.sh: no desk is running and $deaf page command(s) wait. Run framer.sh desk start." >&2
  fi
  # A failed per-merge mutation run shows until a run works. Run 9's failed
  # from T+26 on and only the final turn said so (testFramer-own.161).
  if [[ -f $FR/logs/mutation/inc/broken ]]; then
    deaf=$(sed -n 's/^[0-9]* mutation: //p' "$FR/logs/mutation/inc/broken" | tail -n 1)
    [[ -z $deaf ]] || line="$line, mutation FAILED: ${deaf:0:160}"
  fi
  status_blocks
  if [[ -n ${*:-} ]]; then
    line="$line, $*"
    # The pulse repeats the last event, so a long step keeps its name.
    if [[ -z ${FRAMER_PULSING:-} ]]; then mkdir -p "$FR/logs"; printf '%s\n' "$*" > "$FR/logs/status.event"; fi
  fi
  # The full stop (testFramer-6ew.5) shows on the status line and the page
  # from the plan on, until both measures have values.
  case $stage in
    plan|approve|wrap)
      if deaf=$(measures_stop); then line="$line, STOPPED: $(head -n 1 <<<"$deaf")"; else deaf=''; fi
      if mutation_going; then line="$line, waiting on recon's mutation run"; fi
      measures_blocks "$deaf" ;;
  esac
  printf '%s\n' "$line" > "$FR/status"
  progress "$stage" "$line"
  printf '%s\n' "$line"
}

# The bead under read: of the beads awaiting read in $1 (a JSON array of
# ids), the one whose gate-<id>.start framer-gate wrote last. The page's
# gate panel and answer-check both use it, so they agree.
live_of() {
  jq -r '.[]' <<<"$1" | while read -r id; do
    if [[ -f $FR/logs/gate-$id.start ]]; then printf '%s %s\n' "$(cat "$FR/logs/gate-$id.start")" "$id"; fi
  done | sort -n | tail -1 | cut -d' ' -f2
}

# A gate answer from the page names the bead the page showed, as target
# bead:<id> (or - when it named none). framer-gate acts on it for bead $2
# only when that's the bead under read. Otherwise it prints the reply for
# Frank and exits 1. In run auto-scala-1 a bare accept, read against one
# bead, merged a rework that came back 30 s later (testFramer-own.230).
cmd_answer_check() {
  [[ $# -eq 2 ]] || usage
  local target=$1 id=$2 live bead
  live=$(live_of "$(bd list --status in_progress --label awaiting-read --limit 0 --json </dev/null | jq -c '[.[].id]')")
  if [[ $target != bead:* ]]; then
    echo "refused: the answer names no bead. ${live:-No bead} is under read. Nothing done. Answer it from its gate panel."
    return 1
  fi
  bead=${target#bead:}
  if [[ -z $live ]]; then
    echo "refused: no bead is under read, so $bead isn't. Nothing done."
    return 1
  fi
  if [[ $bead != "$live" ]]; then
    echo "refused: $bead isn't under read, $live is. Nothing done. Read $live and answer again."
    return 1
  fi
  if [[ $id != "$live" ]]; then
    echo "refused: the gate holds $id, but $live is under read. Nothing done. Show $live again."
    return 1
  fi
  echo "ok: $bead is under read"
}

# The viewer's bar reads .framer/progress.json. Each number comes from files
# or beads, never from the status text. A number this stage can't know is
# left out, and the bar shows what it has. Written whole, then moved, so the
# viewer never reads half a file.
progress() {
  local stage=$1 args=() f n=0 mut=pending line1 st aw live
  case $stage in approve) stage=plan ;; esac
  args+=(--arg stage "$stage" --arg status "$2" --argjson updated "$(date +%s)")
  if [[ $stage != setup ]]; then
    # The page warns when no watcher would see its commands (testFramer-own.138).
    # The desk reads them too (testFramer-6w8.1).
    if inbox_pid >/dev/null || desk_pid >/dev/null; then args+=(--argjson watcher true); else args+=(--argjson watcher false); fi
    for f in shape map standup tests surface tools coverage stakes docs history; do
      if grep -qE '^STATUS: (done|failed)' "$FR/recon/$f.md" 2>/dev/null; then n=$((n + 1)); fi
    done
    line1=$(head -n 1 "$FR/recon/mutation.md" 2>/dev/null || true)
    case $line1 in
      "STATUS: done"*) mut="done" ;;
      "STATUS: failed"*) mut=failed ;;
      "STATUS: running"*) mut=running ;;
    esac
    args+=(--argjson lanes_done "$n" --argjson lanes_total 10 --arg mutation "$mut" --arg step "$1")
    # The background slow run (testFramer-own.111) shows only once its file exists.
    if [[ -f $FR/recon/slow.md ]]; then
      line1=$(head -n 1 "$FR/recon/slow.md")
      case $line1 in
        "STATUS: done"*) args+=(--arg slow "done") ;;
        "STATUS: failed"*) args+=(--arg slow failed) ;;
        "STATUS: running"*) args+=(--arg slow running) ;;
        *) args+=(--arg slow pending) ;;
      esac
    fi
    load_env
    if [[ -n $BUILD_START ]]; then
      args+=(--argjson t "$(minutes_since "$BUILD_START")" --argjson stop "$CHECK_STOP")
    fi
    st=$(run_status)
    if [[ -n $st ]]; then
      n=$(count_beads closed)
      args+=(--argjson merged "$n" --argjson planned "$(( n + $(count_beads open,in_progress,blocked,deferred) ))")
      n=$(reserve_left)
      (( n == 0 )) || args+=(--argjson reserve "$n")
      # The page's gate controls (testFramer-own.128): the beads awaiting
      # read, and the one framer-gate showed Frank last, from its start file.
      aw=$(bd list --status in_progress --label awaiting-read --limit 0 --json </dev/null | jq -c '[.[].id] | sort')
      args+=(--argjson awaiting "$aw")
      live=$(live_of "$aw")
      [[ -z $live ]] || args+=(--arg live "$live")
      # Each needs-frank bead and its latest note, the question, so the
      # page can answer it (testFramer-own.141).
      args+=(--argjson questions "$(bd list --status blocked --label needs-frank --limit 0 --json </dev/null |
        jq -c '[.[] | {id, q: ((.notes // "") | split("\n") | map(select(test("\\S"))) | last // "" | .[0:600])}] | sort_by(.id)')")
    fi
  fi
  jq -cn "${args[@]}" '$ARGS.named' > "$FR/progress.json.tmp"
  mv "$FR/progress.json.tmp" "$FR/progress.json"
}

cmd_picks() {
  [[ -f $FR/picks.md ]] || return 0
  awk '/^## / {key = $2} /^Pick:[[:space:]]*$/ {print key}' "$FR/picks.md"
}

cmd_pick() {
  [[ $# -ge 1 ]] || usage
  local key=$1 ans tmp="$FR/picks.md.tmp"
  shift
  # With no answer argument, the answer comes on stdin, lines joined by spaces.
  if [[ $# -gt 0 ]]; then ans="$*"; else ans=$(paste -sd ' ' -); fi
  [[ -n $ans ]] || usage
  # ENVIRON keeps the answer verbatim. awk -v would expand backslashes.
  if ! KEY=$key ANS=$ans awk '
      /^## / { cur = $2 }
      cur == ENVIRON["KEY"] && /^Pick:/ && !done { print "Pick: " ENVIRON["ANS"] " [frank]"; done = 1; next }
      { print }
      END { exit !done }' "$FR/picks.md" > "$tmp"; then
    rm -f "$tmp"
    echo "framer.sh: no pick named $key in $FR/picks.md" >&2
    exit 1
  fi
  mv "$tmp" "$FR/picks.md"
  [[ $key == fail-* ]] && deselect_pick "$key" "$ans"
  render_recon
  return 0
}

# RECON.md is rendered whole from facts and prose records (testFramer-y7n.5).
# A pick, a record and a merge each render it, so its rows follow the run.
# Run 12's typed RECON still said 17 entries and every plan row Planned at T+82.
render_recon() {
  [[ -f $FR/RECON.md ]] || grep -q '^STATUS: final' "$FR/report.md" 2>/dev/null || return 0
  mkdir -p "$FR/logs"
  # No __pycache__ under .claude/skills, so a record commits only the run's files.
  PYTHONDONTWRITEBYTECODE=1 flock -w 30 "$FR/logs/docs-render.lock" python3 "$HERE/docs-render.py" "$ROOT" recon >>"$FR/logs/docs-render.out" 2>&1 || true
}

# A fail- block names its test on a Test: line. Picking deselect lists that
# id in .framer/deselect.txt, which sut-env.sh hands to every later suite
# run. Any other pick takes it back out.
deselect_pick() {
  local id list=$FR/deselect.txt
  id=$(KEY=$1 awk '/^## / { cur = $2 } cur == ENVIRON["KEY"] && sub(/^Test:[[:space:]]*/, "") { print; exit }' "$FR/picks.md")
  id=${id%"${id##*[![:space:]]}"}
  [[ -n $id ]] || return 0
  touch "$list"
  # As docs_layout.py reads it: "Deselect." and "deselect, it's flaky" count.
  if [[ ${2,,} == deselect* ]]; then
    grep -qxF -- "$id" "$list" || printf '%s\n' "$id" >> "$list"
  else
    grep -vxF -- "$id" "$list" > "$list.tmp" || true
    mv "$list.tmp" "$list"
  fi
}

cmd_url() {
  local u off port
  # Only the lane header counts. Evidence below the --- may quote other URLs.
  u=$(awk '/^---/ {exit} /^URL:/ {sub(/^URL:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print; exit}' \
    "$FR/recon/standup.md" 2>/dev/null || true)
  # A lane that couldn't stand the SUT up may write "URL: none". Only a value
  # with a scheme is a URL.
  [[ $u =~ ^[a-zA-Z][a-zA-Z0-9+.-]*:// ]] || exit 1
  off=${FRAMER_PORT_OFFSET:-0}
  if [[ $u =~ ^([a-zA-Z][a-zA-Z0-9+.-]*://[^/:]+):([0-9]+)(.*)$ ]]; then
    echo "${BASH_REMATCH[1]}:$(( BASH_REMATCH[2] + off ))${BASH_REMATCH[3]}"
  elif (( off != 0 )) && [[ $u =~ ^(https?)://([^/]+)(.*)$ ]]; then
    port=80
    [[ ${BASH_REMATCH[1]} != https ]] || port=443
    echo "${BASH_REMATCH[1]}://${BASH_REMATCH[2]}:$(( port + off ))${BASH_REMATCH[3]}"
  else
    echo "$u"
  fi
}

# Frank's one word after he reads the graph. Only the first go counts.
cmd_go() {
  load_env
  if [[ -z $(run_status) ]]; then
    # The page shows this to the user, who pressed go before the plan was
    # drafted. In cc-smoke-4 it read "framer-run doesn't exist", which
    # named the run's epic bead and meant nothing on the page.
    echo "framer.sh: no plan yet. The plan comes after the picks, so press go again once the page shows it" >&2
    exit 1
  fi
  if [[ -z $PLAN_GO ]] && measures_stop > "$FR/measures.stop.tmp"; then
    sed 's/^/STOP: /' "$FR/measures.stop.tmp"
    echo "framer.sh: go refused until both measures have values. Fix them, then say go again." >&2
    cmd_status >/dev/null
    rm -f "$FR/measures.stop.tmp"
    exit 1
  fi
  rm -f "$FR/measures.stop.tmp"
  [[ -n $PLAN_GO ]] || echo "PLAN_GO=$(date +%s)" >> "$FR/run.env"
}

# Before go no worker has run, so the graph can be thrown away and created
# again from a revised plan.json.
cmd_unplan() {
  load_env
  local ids started
  if [[ -n $PLAN_GO ]]; then
    echo "framer.sh: Frank said go, so the plan stands. Drop beads at the gate instead." >&2
    exit 1
  fi
  [[ -n $(run_status) ]] || return 0
  ids=$(bd children framer-run --json </dev/null | jq -r '.[].id')
  started=$(bd children framer-run --json </dev/null |
    jq -r '.[] | select(.status == "in_progress" or .status == "closed") | .id')
  if [[ -n $started ]]; then
    echo "framer.sh: already started, can't unplan: $(paste -sd' ' <<<"$started")" >&2
    exit 1
  fi
  # shellcheck disable=SC2086 # one id per word
  bd delete $ids framer-run --force </dev/null >/dev/null
  echo "deleted $(( $(wc -w <<<"$ids") + 1 )) beads"
}

cmd_dispatch() {
  load_env
  [[ -n $BUILD_START && -n $PLAN_GO ]] || return 0
  local id claimed t ready
  while t=$(minutes_since "$BUILD_START"); (( t < CHECK_STOP )) && (( $(writing) < WORKER_CAP )); do
    ready=$(bd ready --label-any capability,test --json </dev/null)
    if [[ $(jq length <<<"$ready") -eq 0 ]]; then
      if pull_reserve "$t"; then continue; fi
      # A dry reserve with time left refills from the survivors (testFramer-own.122).
      if [[ -z $RESERVE_HOLD && -z $SURVIVOR_HOLD ]] && refill "$t" >&2 && pull_reserve "$t"; then continue; fi
      # Then checked-decision beads, until CHECKED_TARGET is met or time
      # runs out, whatever the stakes plan held (testFramer-6ew.5).
      if writer_fits && writer_more "$t" >&2; then continue; fi
      return 0
    fi
    # A capability goes at any unread count, as a test does (.170).
    read -r id claimed < <(jq -r '.[0] | select(. != null) | "\(.id) \(.metadata.claimed_minute // "-")"' <<<"$ready") || true
    [[ -n ${id:-} ]] || return 0
    # A bead whose targets another merge closed goes no further, and one with
    # some closed is narrowed to the rest (testFramer-6ew.5).
    if jq -e '.[0].description // "" | test("(^|\n)Driver:[^\n]*(probe|survivor) ")' <<<"$ready" >/dev/null && ! vet_bead "$id"; then
      id=''
      continue
    fi
    # claimed_minute is set once, so a reworked bead's time counts from its
    # first claim. The reserve estimates read it (testFramer-own.84).
    if [[ $claimed == - ]]; then
      bd update "$id" --claim --set-metadata claimed_minute="$t" </dev/null >/dev/null
    else
      bd update "$id" --claim </dev/null >/dev/null
    fi
    echo "$id"
    id=''
  done
}

# --- Reserve (testFramer-own.84) ---
# The planner keeps a ranked reserve of complete, ready test beads, labelled
# reserve in place of test, so dispatch and the counts don't see them. When a
# worker slot is free and no planned bead is ready, dispatch pulls the first
# one in rank order (Frank's named pull first) that fits:
# T + estimate + GATE_MINUTES + WRAP_BUFFER < CHECK_STOP. A pull swaps reserve
# for test and pulled, so from then on it's an ordinary test bead.
#
# The estimate is the planner's Reserve: line until 2 test beads have merged
# with claim and merge minutes. Then it's half that and half this run's
# median, claim to merge less Frank's read, rounded up.

# Every reserve or pulled bead, any status.
reserve_beads_json() { bd list --label-any reserve,pulled --all --limit 0 --json </dev/null; }

# Merged test beads with timings.
merged_tests_json() { bd list --status closed --label test --limit 0 --json </dev/null; }

# Reserve beads whose dependencies have merged.
ready_reserve_json() { bd ready --label reserve --limit 0 --json </dev/null; }

# One TSV row per reserve or pulled bead, in pull order: Frank's named pull,
# then rank. Fields: rank, id, state (reserve, pulled, merged, started),
# estimate, planner's estimate, fits (1 or 0), candidate (1 or 0), title,
# reason. A first row "#" carries the median and its count.
reserve_rows() {
  local t
  t=$(minutes_since "${BUILD_START:-$(date +%s)}")
  jq -rn --argjson t "$t" --argjson stop "$CHECK_STOP" --argjson gate "$GATE_MINUTES" --argjson buf "$WRAP_BUFFER" \
    --arg hold "$RESERVE_HOLD" --arg shold "$SURVIVOR_HOLD" --arg next "$PULL_NEXT" \
    --slurpfile all <(reserve_beads_json) --slurpfile ready <(ready_reserve_json) --slurpfile merged <(merged_tests_json) '
    def has($l): (.labels // []) | index($l) != null;
    def field($f): [(.description // "") | split("\n")[] | select(startswith($f + ":")) | sub("^[A-Za-z]+:\\s*"; "")] | first // "";
    def median: sort | length as $n | if $n % 2 == 1 then .[($n - 1) / 2] else ((.[$n / 2 - 1] + .[$n / 2]) / 2) end;
    ([$merged[0][] | .metadata as $m
      | select(($m.merged_minute | type) == "number" and ($m.claimed_minute | type) == "number")
      | ([($m.merged_minute - $m.claimed_minute - (($m.read_seconds // 0) / 60 | floor)), 1] | max)]) as $pace
    | (if ($pace | length) >= 2 then ($pace | median | ceil) else null end) as $med
    | ([$ready[0][] | .id]) as $ok
    | "#\t\($med // "-")\t\($pace | length)",
      ([$all[0][] | field("Reserve") as $r
        | ($r | capture("rank (?<n>[0-9]+)").n // "99" | tonumber) as $rank
        | ($r | capture("estimate (?<n>[0-9]+) min").n // "15" | tonumber) as $plan
        | (if $med == null then $plan else (($plan + $med) / 2 | ceil) end) as $est
        | (if has("pulled") then (if .status == "closed" then "merged" elif .status == "deferred" then "started" else "pulled" end)
           else "reserve" end) as $state
        | (has("survivor") and $shold != "") as $sheld
        | (.id as $i | $state == "reserve" and ($ok | index($i) != null) and ($i == $next or ($hold == "" and ($sheld | not)))) as $cand
        | ($t + $est + $gate + $buf < $stop) as $fits
        | {rank: $rank, id, state: $state, est: $est, plan: $plan, fits: $fits, cand: $cand, title: (.title // .id),
           order: (if .id == $next and $state == "reserve" then 0 else $rank end),
           reason: (if $sheld and $state == "reserve" then "held by hold survivors at T+\($shold)" else (.metadata.reserve_skip // "") end)}]
       | sort_by(.order, .rank)[]
       | [.rank, .id, .state, .est, .plan, (if .fits then 1 else 0 end), (if .cand then 1 else 0 end), .title, .reason] | @tsv)'
}

# The first reserve bead dispatch would pull now, or nothing.
reserve_fits() {
  load_env
  [[ -n $BUILD_START && -n $PLAN_GO ]] || return 0
  reserve_rows | awk -F'\t' '$1 != "#" && $6 == 1 && $7 == 1 { print $2; exit }'
}

reserve_left() {
  bd count --status open --label reserve </dev/null 2>/dev/null || echo 0
}

reserve_summary() {
  local n
  load_env
  n=$(reserve_left)
  (( n > 0 )) || return 0
  if [[ -n $RESERVE_HOLD ]]; then printf ', reserve %s left, held' "$n"
  else printf ', reserve %s left%s' "$n" "${SURVIVOR_HOLD:+, survivors held}"; fi
}

# A held run with a planned reserve bead that would fit keeps building, so
# a hold never ends the build early (testFramer-own.145). Survivor beads
# aren't planned work, so they don't count.
held_work() {
  [[ -n $RESERVE_HOLD && -n $BUILD_START && -n $PLAN_GO ]] || return 1
  local RESERVE_HOLD='' SURVIVOR_HOLD=held
  [[ -n $(reserve_rows | awk -F'\t' '$1 != "#" && $6 == 1 && $7 == 1 { print $2; exit }') ]]
}

# Pull the first reserve bead that fits, log it and print its id. Record why
# each candidate passed over didn't fit. Exit 1 when nothing was pulled.
pull_reserve() {
  local t=$1 rows rank id state est plan fits cand title reason left msg need
  rows=$(reserve_rows)
  while IFS=$'\t' read -r rank id state est plan fits cand title reason; do
    [[ $rank != "#" && $cand == 1 ]] || continue
    if [[ $fits == 1 ]]; then
      bd update "$id" --claim --remove-label reserve --add-label test --add-label pulled \
        --set-metadata claimed_minute="$t" </dev/null >/dev/null
      [[ $id != "$PULL_NEXT" ]] || echo "PULL_NEXT=" >> "$FR/run.env"
      left=$(reserve_left)
      msg="pulled in $title at T+$t, estimate $est min, $left left"
      printf '%s\n' "$msg" >> "$FR/reserve.log"
      cmd_status "$msg" >&2
      echo "$id"
      return 0
    fi
    need=$(( est + GATE_MINUTES + WRAP_BUFFER ))
    bd update "$id" --set-metadata reserve_skip="at T+$t it needed $est + $GATE_MINUTES gate + $WRAP_BUFFER buffer = $need min, $(( CHECK_STOP - t )) left before the build's stop" </dev/null >/dev/null
  done <<<"$rows"
  return 1
}

cmd_reserve() {
  load_env
  local rows head med n left word line rank id state est plan fits cand title reason
  rows=$(reserve_rows)
  IFS=$'\t' read -r _ med n <<<"$(head -n 1 <<<"$rows")"
  if [[ $med == - ]]; then
    head="Estimates are the planner's guess until 2 test beads merge."
  else
    head="Estimates are half the planner's guess and half this run's median, $med min per merged test bead over $n."
  fi
  left=$(reserve_left)
  word=pulling
  [[ -z $SURVIVOR_HOLD ]] || word="pulling, survivors held at T+$SURVIVOR_HOLD"
  [[ -z $RESERVE_HOLD ]] || word="held at T+$RESERVE_HOLD"
  echo "reserve: $left left, $word. $head"
  {
    printf '# %s\n' "$head"
    printf 'rank\tid\tstate\testimate\ttitle\treason\n'
  } > "$FR/reserve.tsv.tmp"
  while IFS=$'\t' read -r rank id state est plan fits cand title reason; do
    [[ $rank != "#" ]] || continue
    case $state in
      reserve) line="in reserve" ;;
      pulled) line="pulled, in progress" ;;
      merged) line="merged" ;;
      started) line="started, not finished" ;;
    esac
    line="$rank $id $line, estimate $est min"
    [[ $med == - ]] || line+=" (planner $plan)"
    if [[ $state == reserve ]]; then
      if [[ -n $RESERVE_HOLD && $id != "$PULL_NEXT" ]]; then reason="held by Frank at T+$RESERVE_HOLD"; fi
      [[ -n $reason ]] || reason="not reached, no worker slot was free with nothing else ready"
      line+=", $reason"
    else
      reason=''
    fi
    echo "$line"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$rank" "$id" "$state" "$est" "$title" "$reason" >> "$FR/reserve.tsv.tmp"
  done <<<"$rows"
  mv "$FR/reserve.tsv.tmp" "$FR/reserve.tsv"
}

# Frank's "hold". It holds from now on. A named pull still goes. "hold
# survivors" holds only survivor beads, so planned reserve beads still go.
cmd_hold() {
  [[ $# -le 1 ]] || usage
  load_env
  local t
  t=$(minutes_since "${BUILD_START:-$(date +%s)}")
  case ${1:-} in
    '')
      [[ -n $RESERVE_HOLD ]] || echo "RESERVE_HOLD=$t" >> "$FR/run.env"
      echo "hold: no reserve bead is pulled from T+$t on. pull <bead-id> still pulls the one named." ;;
    survivors)
      [[ -n $SURVIVOR_HOLD ]] || echo "SURVIVOR_HOLD=$t" >> "$FR/run.env"
      echo "hold survivors: no survivor bead is made or pulled from T+$t on. Planned reserve beads still go." ;;
    *) usage ;;
  esac
}

# Frank's "resume" undoes either hold. The last value of a key wins.
cmd_unhold() {
  load_env
  local t
  t=$(minutes_since "${BUILD_START:-$(date +%s)}")
  printf 'RESERVE_HOLD=\nSURVIVOR_HOLD=\n' >> "$FR/run.env"
  echo "resume: reserve pulls and survivor refills go again from T+$t."
}

# Frank's "pull <bead-id>": that reserve bead is the next pull.
cmd_pull() {
  [[ $# -eq 1 ]] || usage
  local id=$1 st
  st=$(bd show "$id" --json </dev/null 2>/dev/null | jq -r '.[0] | select((.labels // []) | index("reserve")) | .status' || true)
  if [[ $st != open ]]; then
    echo "framer.sh: $id isn't in reserve. framer.sh reserve lists the queue." >&2
    exit 1
  fi
  echo "PULL_NEXT=$id" >> "$FR/run.env"
  echo "next pull: $id, at the next free worker slot if it fits before CHECK_STOP"
}

# Frank's "stop at T+N" (testFramer-vs7). In demo-qs-2 hold stopped only
# reserve pulls, 60+ planned beads kept going, and the one page word that
# wrapped, clock started, moved BUILD_START and made every T+ figure false.
# WORKER_CAP=0 stops dispatch now. CHECK_STOP=N lets beads already started
# reach the gate and merge until T+N. Then merge refuses and the stage turns
# to wrap, which parks. A stop later than the current one changes nothing.
cmd_stop_at() {
  [[ $# -eq 1 && $1 =~ ^(now|[0-9]{1,4})$ ]] || usage
  load_env
  local t n=$1 past=''
  if [[ -z $BUILD_START ]]; then
    echo "framer.sh: the build hasn't started, so there's no build to stop" >&2
    exit 1
  fi
  t=$(minutes_since "$BUILD_START")
  [[ $n != now ]] || n=$t
  n=$(( 10#$n ))
  if (( n < t )); then past="T+$n has passed, so "; n=$t; fi
  if (( n > CHECK_STOP )); then
    echo "stop: the build already stops at T+$CHECK_STOP, before T+$n. Nothing changed. extend <minutes> moves the stop later."
    return 0
  fi
  # A later stop only moves CHECK_STOP, so the build keeps taking work until
  # then. In smoke run cc-smoke-1 a stop at T+50 sent at T+14 also set
  # WORKER_CAP=0, and the build would have sat idle for 35 minutes.
  if (( n == t )); then
    printf '# stop now at T+%s (framer.sh stop-at)\nWORKER_CAP=0\nCHECK_STOP=%s\n' "$t" "$n" >> "$FR/run.env"
    echo "stop: ${past}the build stops now, at T+$t. Nothing new starts, and nothing more merges."
  else
    printf '# stop at T+%s, asked at T+%s (framer.sh stop-at)\nCHECK_STOP=%s\n' "$n" "$t" "$n" >> "$FR/run.env"
    echo "stop: the build takes new work until T+$n, then the run wraps. A bead still being written then doesn't merge."
  fi
}

# --- Survivor beads (testFramer-own.122) ---
# When no reserve bead fits and a survivor bead would, refill turns the top
# surviving mutants into reserve beads, SURVIVOR_BATCH at a time (default 2),
# and dispatch pulls them like any other. survivors.py picks and drafts
# them, fixture gaps from starved.py first (testFramer-28x).
# A survivor bead's estimate is SURVIVOR_ESTIMATE (default 10),
# calibrated like a planner's. Each draft passes check-plan before bd sees
# it. The gate's kill check runs the bead's mutant against its branch with
# trace.sh kills and logs each result to gain/survivor-kills.tsv.

SURV_PY=$(dirname "${BASH_SOURCE[0]}")/survivors.py
CHECK_PLAN_SH=$(dirname "${BASH_SOURCE[0]}")/../framer-plan/check-plan.sh

has_survivors() { [[ -f $FR/gain/survivors-after.tsv || -f $FR/gain/survivors-before.tsv ]]; }

survivor_estimate() {
  local plan=${SURVIVOR_ESTIMATE:-10} med
  med=$(reserve_rows | awk -F'\t' '$1 == "#" { print $2; exit }')
  if [[ -z $med || $med == - ]]; then echo "$plan"; else echo $(( (plan + med + 1) / 2 )); fi
}

all_beads_json() { bd list --all --limit 0 --json </dev/null; }

# The reserve is dry when no reserve bead is open, ready or not. A survivor
# bead waits on framer-cap-entry like any, so one not ready yet still counts.
reserve_dry() { (( $(reserve_left) == 0 )); }

# True when the reserve is dry and a survivor bead would fit.
survivor_fits() {
  [[ -n $BUILD_START && -n $PLAN_GO && -z $RESERVE_HOLD && -z $SURVIVOR_HOLD ]] && has_survivors && reserve_dry || return 1
  local t est
  t=$(minutes_since "$BUILD_START")
  est=$(survivor_estimate)
  (( t + est + GATE_MINUTES + WRAP_BUFFER < CHECK_STOP )) || return 1
  (( $(survivor_room "$t" "$est" <(all_beads_json)) > 0 )) || return 1
  [[ -n $(python3 "$SURV_PY" next "$ROOT" <(all_beads_json) 1) ]]
}

# How many more survivor beads a refill may make at T $1 with estimate $2,
# from the beads JSON in $3. In run 9, 18 survivor beads waited for a read
# at once and all 3 workers sat idle (testFramer-own.162). At most
# SURVIVOR_QUEUE (default 3) survivor beads are open, in progress or
# blocked and not yet awaiting read, and no more than the time left before
# CHECK_STOP, less GATE_MINUTES and WRAP_BUFFER, can finish one after
# another. Beads awaiting read count against the queue only past
# SURVIVOR_READS (default 3). In run 10, 3 awaiting read held the queue
# full, and workers averaged 0.4 of 3 from T+29 to T+60 (testFramer-own.185).
survivor_room() {
  local t=$1 est=$2 writing reading fit room
  writing=$(jq '[.[] | select(((.labels // []) | index("survivor")) and .status != "closed" and .status != "deferred" and (((.labels // []) | index("awaiting-read")) | not))] | length' "$3")
  reading=$(jq '[.[] | select(((.labels // []) | index("survivor")) and .status != "closed" and .status != "deferred" and ((.labels // []) | index("awaiting-read")))] | length' "$3")
  fit=$(( (CHECK_STOP - GATE_MINUTES - WRAP_BUFFER - t) / (est > 0 ? est : 1) ))
  (( fit < ${SURVIVOR_QUEUE:-3} )) || fit=${SURVIVOR_QUEUE:-3}
  room=$(( fit - writing ))
  (( reading <= ${SURVIVOR_READS:-3} )) || room=$(( room - reading + ${SURVIVOR_READS:-3} ))
  echo $(( room > 0 ? room : 0 ))
}

refill() {
  local t=$1 est dir n line room
  has_survivors && reserve_dry || return 1
  est=$(survivor_estimate)
  (( t + est + GATE_MINUTES + WRAP_BUFFER < CHECK_STOP )) || return 1
  dir=$FR/beads/survivors/T$t
  n=1
  while [[ -e $dir ]]; do n=$((n + 1)); dir=$FR/beads/survivors/T$t-$n; done
  mkdir -p "$dir"
  all_beads_json > "$dir/beads.json"
  room=$(survivor_room "$t" "$est" "$dir/beads.json")
  (( room < ${SURVIVOR_BATCH:-2} )) || room=${SURVIVOR_BATCH:-2}
  if (( room < 1 )); then rm -f "$dir/beads.json"; rmdir "$dir"; return 1; fi
  n=$(python3 "$SURV_PY" pick "$ROOT" "$dir/beads.json" "$room" "$est" "$t" "$dir") || return 1
  (( n > 0 )) || return 1
  cat "$FR/expectations.md" "$dir/entries.md" > "$dir/expectations.md" 2>/dev/null
  if ! bash "$CHECK_PLAN_SH" "$dir/graph.json" "$dir/expectations.md" > "$dir/check.txt" 2>&1; then
    cmd_status "survivor beads failed check-plan, see ${dir#"$ROOT"/}/check.txt"
    return 1
  fi
  bd create --graph "$dir/graph.json" </dev/null >/dev/null || return 1
  cat "$dir/entries.md" >> "$FR/expectations.md"
  [[ ! -s $dir/picks.md ]] || cat "$dir/picks.md" >> "$FR/picks.md"
  while IFS= read -r line; do
    printf '%s\n' "$line" >> "$FR/reserve.log"
    cmd_status "$line" >/dev/null
    echo "$line"
  done < "$dir/log.txt"
}

cmd_refill() {
  load_env
  [[ -n $BUILD_START && -n $PLAN_GO ]] || return 1
  refill "$(minutes_since "$BUILD_START")"
}

# --- Checked-decision beads (testFramer-6ew.2) ---
# writer-refill drafts test beads from checked.py's results: one function's
# unchecked and unreached probes, and its live survivors, per bead, each
# with the guards that reach it and the doc passage that covers it
# (writer.py pick). Each draft passes check-plan before bd sees it, as a
# survivor refill does. The beads carry test, so dispatch takes them as
# workers free up, and the gate's kill check holds each to writer.py check.
# --measure reruns checked.py first, so probes merged beads now check drop
# out. Without it, a probe a merged bead caught at the gate drops out too.
WRITER_PY=$(dirname "${BASH_SOURCE[0]}")/writer.py

cmd_writer_refill() {
  load_env
  local cap=${PLAN_MAX_BEADS:-20} measure='' n t dir k got rc=0
  n=${WRITER_BATCH:-$cap}
  while (( $# )); do
    case $1 in
      --measure) measure=1 ;;
      [0-9]*) n=$1 ;;
      *) usage ;;
    esac
    shift
  done
  (( n <= cap )) || n=$cap
  [[ -n $PLAN_GO ]] || { echo "writer-refill: the plan isn't approved yet, so no bead can join it"; return 1; }
  if [[ -n $measure ]]; then
    python3 "$(dirname "${BASH_SOURCE[0]}")/checked.py" run "$ROOT" >&2 || rc=$?
    if (( rc > 1 )); then echo "writer-refill: checked.py run exited $rc, see .framer/checked/checked.json"; return 1; fi
  fi
  [[ -s $FR/checked/results.json ]] || { echo "writer-refill: no .framer/checked/results.json. Run it with --measure, or checked.py run"; return 1; }
  t=$(minutes_since "${BUILD_START:-$(date +%s)}")
  dir=$FR/beads/writer/T$t k=1
  while [[ -e $dir ]]; do k=$((k + 1)); dir=$FR/beads/writer/T$t-$k; done
  mkdir -p "$dir"
  all_beads_json > "$dir/beads.json"
  got=$(python3 "$WRITER_PY" pick "$ROOT" "$dir/beads.json" "$n" "$t" "$dir") || { echo "writer-refill: writer.py pick failed"; return 1; }
  if (( got == 0 )); then
    echo "writer-refill: nothing to draft. $(grep -vc '^#' "$dir/skipped.tsv" || true) groups or probes left, see ${dir#"$ROOT"/}/skipped.tsv"
    return 0
  fi
  cat "$FR/expectations.md" "$dir/entries.md" > "$dir/expectations.md" 2>/dev/null
  if ! bash "$CHECK_PLAN_SH" "$dir/graph.json" "$dir/expectations.md" > "$dir/check.txt" 2>&1; then
    cmd_status "checked-decision beads failed check-plan, see ${dir#"$ROOT"/}/check.txt" >/dev/null
    echo "writer-refill: the drafts failed check-plan, see ${dir#"$ROOT"/}/check.txt"
    return 1
  fi
  bd create --graph "$dir/graph.json" </dev/null >/dev/null || { echo "writer-refill: bd create --graph failed"; return 1; }
  cat "$dir/entries.md" >> "$FR/expectations.md"
  cat "$dir/log.txt"
  # One status line for the pass. A status call per bead reads the stage
  # from bd each time, which took seconds a bead in the VM.
  cmd_status "writer-refill: $got checked-decision beads drafted" >/dev/null
  echo "writer-refill: $got beads drafted, check-plan $(cat "$dir/check.txt")"
}

# --- Targets another merge closed (testFramer-6ew.5) ---
# writer.py vet reads the closed targets the way survivors.py reads kills,
# for probes and survivors alike. Every target closed: the bead closes as
# superseded, naming what closed them, and .framer/superseded.tsv logs it.
# Some closed: its Driver and probe lines narrow to the open ones. Returns
# 1 when the bead was superseded.
vet_bead() {
  local id=$1 b out v
  b=$(mktemp) out=$(mktemp)
  all_beads_json > "$b"
  v=$(python3 "$WRITER_PY" vet "$ROOT" "$b" "$id" "$out") || v=go
  case $v in
    supersede:*)
      bd close "$id" --force --reason "superseded: ${v#supersede: }" </dev/null >/dev/null
      bd update "$id" --add-label superseded </dev/null >/dev/null
      [[ -f $FR/superseded.tsv ]] || printf '# bead\tclosed by\tminute\n' > "$FR/superseded.tsv"
      printf '%s\t%s\t%s\n' "$id" "${v#supersede: }" "$(minutes_since "${BUILD_START:-$(date +%s)}")" >> "$FR/superseded.tsv"
      echo "superseded $id: ${v#supersede: }" >&2
      rm -f "$b" "$out"
      return 1 ;;
    narrow:*)
      bd update "$id" -d "$(cat "$out")" --append-notes "[claude] narrowed at dispatch, closed already: ${v#narrow: }" </dev/null >/dev/null
      echo "narrowed $id: ${v#narrow: }" >&2 ;;
  esac
  rm -f "$b" "$out"
  return 0
}

# --- The full stop (testFramer-6ew.5) ---
# A run with no mutation score or no checked decisions has no measure of
# what its tests check, so it stops loudly until both have values. Prints
# one reason a line and returns 0 when the run must stop.
# True while recon's mutation run is still going and has scored nothing
# yet: its lane file says running and changed within FRAMER_MUTATION_STALE
# seconds (1200). In smoke run cc-smoke-1 the plan checked the measures
# while Stryker ran, and the page called it a stop.
mutation_going() {
  local m=$FR/recon/mutation.md age
  [[ -f $m ]] && head -n 1 "$m" | grep -q '^STATUS: running' || return 1
  age=$(( $(date +%s) - $(date -r "$m" +%s) ))
  (( age < ${FRAMER_MUTATION_STALE:-1200} )) || return 1
  ! awk -F'\t' '!/^#/ && ($4 == "killed" || $4 == "survived" || $4 == "timeout" || $4 == "suspicious") { found = 1 } END { exit !found }' \
    "$FR/gain/mutants-before.tsv" 2>/dev/null
}

# True when the user skipped the measures block of SOURCE on the page. The
# run then goes on without that measure, and the reports carry its reason
# from the lane's line or checked.json. In smoke run py-smoke-1 (humanize)
# mutmut's clean run failed, and skip hid the block while the stop held,
# so the run could never plan. The stop still holds until the user skips
# (testFramer-2fw, [claude] 2026-12-11).
measure_waived() {
  awk -F'\t' -v s="$1" '$3 == s && $4 == "measures" && $5 == "skipped" { f = 1 } END { exit !f }' "$FR/blocks.tsv" 2>/dev/null
}

measures_stop() {
  local f=$FR/gain/mutants-before.tsv c=$FR/checked/checked.json n out=''
  n=$(awk -F'\t' '!/^#/ && ($4 == "killed" || $4 == "survived" || $4 == "timeout" || $4 == "suspicious")' "$f" 2>/dev/null | wc -l | tr -d ' ')
  if mutation_going || measure_waived measures-mutation; then :
  elif [[ ! -s $f ]]; then out+="recon's mutation run scored no mutant: no .framer/gain/mutants-before.tsv"$'\n'
  elif (( n == 0 )); then out+="recon's mutation run scored no mutant: .framer/gain/mutants-before.tsv holds none killed or survived"$'\n'
  fi
  if measure_waived measures-checked; then :
  elif [[ ! -s $c ]]; then out+="checked decisions measured no probe: no .framer/checked/checked.json. Run framer.sh measures --run"$'\n'
  elif jq -e 'has("not_available")' "$c" >/dev/null 2>&1; then :
  elif jq -e 'has("not_measured")' "$c" >/dev/null 2>&1; then out+="checked decisions measured no probe: $(jq -r '.not_measured' "$c")"$'\n'
  elif ! jq -e '((.totals.after.all.checked // 0) + (.totals.after.all.unchecked // 0)) > 0' "$c" >/dev/null 2>&1; then
    out+="checked decisions measured no probe: .framer/checked/checked.json reached none"$'\n'
  fi
  [[ -n $out ]] || return 1
  printf '%s' "$out"
}

# A block for each measure the full stop names (testFramer-6w8.5), cleared
# once it has a value. The checked decisions one retries measures --run,
# unless that run is going, or died with no result, which health.py raises
# as a dead job. Recon's mutation score has no script to rerun, so its
# block has no retry.
measures_blocks() {
  local line
  line=$(grep -m 1 "^recon's mutation run" <<<"$1" || true)
  # A skipped block stays skipped, or the next stop would raise it again.
  if [[ -n $line ]]; then block_raise measures "The run can't plan or wrap: $line" --source measures-mutation
  elif ! measure_waived measures-mutation; then block_clear measures measures-mutation; fi
  line=$(grep -m 1 '^checked decisions' <<<"$1" || true)
  if [[ -z $line ]]; then
    measure_waived measures-checked || block_clear measures measures-checked
  elif ! checked_busy; then
    block_raise measures "The run can't plan or wrap: $line" --source measures-checked \
      --retry "$(printf '%q ' bash "$HERE/framer.sh" measures --run)"
  fi
}

# True while measures --run's checked decisions run goes, or once it died
# with no result newer than its start.
checked_busy() {
  local pid c=$FR/checked/checked.json
  pid=$(cat "$FR/checked/run.pid" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null && return 0
  [[ ! -f $c || $c -ot $FR/checked/run.started ]]
}

cmd_measures() {
  local why pidf=$FR/checked/run.pid pid started
  # The checked decisions baseline runs detached, never inside a Claude
  # call: Claude Code stops a background task after about 32 minutes, and
  # demo-qs-2's 1,352 probes needed about 36, so the planner's measure was
  # killed and the plan stopped (2026-12-09). --run starts it once, and each
  # later call says it's still running until checked.json lands.
  if [[ ${1:-} == --run ]] && measures_stop | grep -q '^checked decisions'; then
    pid=$(cat "$pidf" 2>/dev/null || true)
    if [[ -z $pid ]] || ! kill -0 "$pid" 2>/dev/null; then
      mkdir -p "$FR/checked" "$FR/logs/checked"
      bg checked/run.log python3 "$HERE/checked.py" run "$ROOT"
      echo $! > "$pidf"
      date +%s > "$FR/checked/run.started"
    fi
    # It runs now, so a block that asked for this run has its answer.
    block_clear measures measures-checked
    started=$(cat "$FR/checked/run.started" 2>/dev/null || date +%s)
    echo "WAIT: checked decisions running in the background, pid $(cat "$pidf"), $(( ($(date +%s) - started) / 60 )) min so far, log .framer/logs/checked/run.log. Run framer.sh measures --run again in a few minutes."
    return 3
  fi
  if why=$(measures_stop); then
    awk '{ print "STOP: " $0 }' <<<"$why"
    measures_blocks "$why"
    cmd_status >/dev/null 2>&1 || true
    return 1
  fi
  measures_blocks ''
  if mutation_going; then
    echo "WAIT: recon's mutation run is still going (.framer/recon/mutation.md). Run framer.sh measures again in a few minutes."
    return 3
  fi
  local mut chk
  if measure_waived measures-mutation; then
    mut="mutation not measured, skipped by the user"
  else
    mut="$(awk -F'\t' '!/^#/ && ($4 == "killed" || $4 == "survived" || $4 == "timeout" || $4 == "suspicious")' "$FR/gain/mutants-before.tsv" | wc -l | tr -d ' ') mutants scored"
  fi
  if measure_waived measures-checked; then
    chk="checked decisions not measured, skipped by the user"
  elif jq -e 'has("not_available")' "$FR/checked/checked.json" >/dev/null 2>&1; then
    chk="checked decisions not available: $(jq -r '.not_measured' "$FR/checked/checked.json")"
  else
    chk="$(jq -r '(.totals.after.all.checked // 0) + (.totals.after.all.unchecked // 0)' "$FR/checked/checked.json") probes reached and measured"
  fi
  echo "measures: ok, $mut, $chk"
}

# Checked-decision beads not yet awaiting read, from the beads JSON in $1.
writer_writing() {
  jq '[.[] | select(((.labels // []) | index("writer")) and .status != "closed" and .status != "deferred" and (((.labels // []) | index("awaiting-read")) | not))] | length' "$1"
}

# True when dispatch should draft more checked-decision beads: the checked
# share is under CHECKED_TARGET (default 80), fewer than WRITER_QUEUE
# (default 3) are being written, and one fits before CHECK_STOP.
writer_fits() {
  [[ -n $BUILD_START && -n $PLAN_GO && -z $RESERVE_HOLD && -s $FR/checked/results.json ]] || return 1
  local t est b
  t=$(minutes_since "$BUILD_START")
  est=${SURVIVOR_ESTIMATE:-10}
  (( t + est + GATE_MINUTES + WRAP_BUFFER < CHECK_STOP )) || return 1
  b=$(mktemp)
  all_beads_json > "$b"
  # Natural stops: the checked target met, no open target with an oracle
  # left, or the last merged beads caught few probes each (writer.py next).
  if (( $(writer_writing "$b") >= ${WRITER_QUEUE:-3} )) || python3 "$WRITER_PY" met "$ROOT" "$b" "${CHECKED_TARGET:-80}" >/dev/null ||
    ! python3 "$WRITER_PY" next "$ROOT" "$b" >/dev/null; then
    rm -f "$b"; return 1
  fi
  rm -f "$b"
}

# Draft up to WRITER_QUEUE checked-decision beads less those being written.
writer_more() {
  local b n
  b=$(mktemp)
  all_beads_json > "$b"
  n=$(( ${WRITER_QUEUE:-3} - $(writer_writing "$b") ))
  rm -f "$b"
  (( n > 0 )) || return 1
  cmd_writer_refill "$n" | grep -q '^writer-refill: [1-9][0-9]* beads drafted'
}

cmd_survivors() {
  local out head
  has_survivors || { echo "survivors: no survivors file yet"; return 0; }
  out=$(python3 "$SURV_PY" report "$ROOT" <(all_beads_json))
  printf '%s\n' "$out" > "$FR/survivors.tsv"
  head=$(head -n 1 <<<"$out")
  echo "survivors: ${head#\# }"
  tail -n +3 <<<"$out" | awk -F'\t' '{
    s = $6; sub(/^test-/, "test, ", s); sub(/survived$/, "survived the kill check", s)
    printf "%s %s: %s%s\n", $1, s, $8, ($7 == "" ? "" : " (" $7 ")") }'
}

# The apply for a StrykerJS lane, which leaves mte reports under
# logs/mutation. In smoke run cc-smoke-1 it left no kill-apply, and every
# test bead waited on a live read (testFramer-6w8.21). stryker.py expands
# the quoted globs and finds each mutant by its stable id. trace.sh kills
# sets STRYKERPY. trace.sh keeps the same MTE_APPLY and mte_reports.
# shellcheck disable=SC2016 # expanded by trace.sh kills, not here
MTE_APPLY='python3 "$STRYKERPY" apply "$ROOT/.framer/logs/mutation/m-*.json" "$ROOT/.framer/logs/mutation/work/reports/**/*.json" "$ROOT/.framer/logs/mutation/inc/**/reports/*.json" "$MUTANT" "$TREE/$MUTANT_FILE"'

# Whether the mutation lane under ROOT left a report MTE_APPLY reads.
mte_reports() {
  local M=$1/.framer/logs/mutation
  local -a reps
  (shopt -s globstar nullglob; reps=("$M"/m-*.json "$M"/work/reports/**/*.json "$M"/inc/**/reports/*.json); ((${#reps[@]})))
}

# The apply and restore commands put one mutant in $TREE/$MUTANT_FILE and
# undo it, as trace.sh kills says. .framer/kill-apply and kill-restore hold
# them. Without those files, a mutmut copy at logs/mutation/work gets the
# trace-kills commands from framer-run's SKILL.md, and a StrykerJS lane's
# reports get MTE_APPLY. Last, a lane that wrote apply-mutant missing and
# mutate present, as for PIT, runs each mutant through mutate against the
# bead's new tests (verbs.sh kill-mode, testFramer-2fw.14).
#
# A checked-decision bead (writer.py, testFramer-6ew.2) names probes as
# "probe <id>" on its Driver. writer.py check turns each one on in a copy of
# sut/ and runs the branch's new tests: each probe must fail one by an
# assert, and each must pass or strict-xfail on main. Its survived and not
# kept lines rework the bead like a survivor that lived. The mutant check
# below runs after it either way.
# A per-test coverage command: the cover-test verb, or .framer/cover-run
# (testFramer-2fw.6).
has_cover_run() { bash "$HERE/../framer-verbs/verbs.sh" cmd "$ROOT" cover-run > /dev/null 2>&1; }

cmd_kill_check() {
  [[ $# -eq 1 ]] || usage
  load_env
  local id=$1 desc driver prc=0 mrc=0
  desc=$(bd show "$id" --json </dev/null | jq -r '.[0].description // ""')
  driver=$(sed -n 's/^Driver:[[:space:]]*//p' <<<"$desc" | head -n 1)
  if grep -qE '(^|,)[[:space:]]*probe [^[:space:],]' <<<"$driver"; then
    # The beads let the check skip probes another merge closed (testFramer-6ew.5).
    mkdir -p "$FR/logs/kill"
    all_beads_json > "$FR/logs/kill/$id.beads.json"
    python3 "$(dirname "${BASH_SOURCE[0]}")/writer.py" check "$ROOT" "$id" --driver "$driver" --beads "$FR/logs/kill/$id.beads.json" || prc=$?
  fi
  kill_check_mutants "$id" "$desc" "$driver" || mrc=$?
  if (( prc == 1 || mrc == 1 )); then return 1; fi
  if (( prc == 2 || mrc == 2 )); then return 2; fi
  return 0
}

kill_check_mutants() {
  local id=$1 desc=$2 probes='' ref mids='' mid apply restore L t rc killer old more file stems cited='' cites='' got lost=0 notrun mcopy='' kargs=()
  ! grep -qE '(^|,)[[:space:]]*probe [^[:space:],]' <<<"$3" || probes=1
  # A grouped survivor bead names several mutants (testFramer-own.162). The
  # check runs every one and names each that survives.
  # A planner's Driver can cite a survivor by file:line. Passed on as a
  # mutant id, it stalled the gate (testFramer-own.156). It runs the
  # mutants on that line first, as a planned bead, so it never fails.
  while IFS= read -r ref; do
    [[ -n $ref ]] || continue
    got=$(python3 "$SURV_PY" resolve "$ROOT" "$ref") || true
    if [[ $got == "$ref" ]]; then mids+="$ref"$'\n'; continue; fi
    if [[ -n $got ]]; then
      echo "kill-check: $id cites survivor $ref, mutant$( (( $(grep -c . <<<"$got") > 1 )) && echo s) $(paste -sd' ' <<<"$got")"
      cited+="$got"$'\n'
    else
      echo "kill-check: $id cites survivor $ref, which matches no mutant in the survivors files, so it's skipped"
    fi
    cites=1
  done < <(sed -n 's/^Driver:[[:space:]]*//p' <<<"$desc" | head -n 1 | tr ',' '\n' | sed -nE 's/^[[:space:]]*survivor ([^[:space:]]+)[[:space:]]*$/\1/p')
  mids=$(grep . <<<"$mids" || true) cited=$(grep . <<<"$cited" || true)
  # Any other bead never fails the check. Its branch runs the live mutants
  # on the lines its new tests reach (below), else the top survivor
  # candidates, so its merge's kills count.
  if [[ -z $mids ]]; then
    [[ -n $cites || -n $probes ]] || echo "kill-check: $id is not a survivor bead, nothing to check"
    git -C "$ROOT" rev-parse -q --verify "bead/$id" >/dev/null || return 0
    has_survivors || { has_cover_run && [[ -d $FR/wt/$id && -s $FR/gain/mutants-before.tsv ]]; } || return 0
  elif ! git -C "$ROOT" rev-parse -q --verify "bead/$id" >/dev/null; then
    echo "kill-check: no branch bead/$id"; return 2
  fi
  # shellcheck disable=SC2016 # expanded by trace.sh, not here
  if apply=$(bash "$HERE/../framer-verbs/verbs.sh" cmd "$ROOT" kill-apply 2>/dev/null); then
    restore=$(bash "$HERE/../framer-verbs/verbs.sh" cmd "$ROOT" kill-restore 2>/dev/null || echo true)
  elif [[ -d $FR/logs/mutation/work/mutants ]]; then
    # trace.sh sets MUTAPPLY. mutmut apply picks the first method with the
    # name in any class, so it broke run 11's data_model (testFramer-own.209).
    apply='cd "$ROOT/.framer/logs/mutation/work" && python3 "$MUTAPPLY" apply "mutants/${MUTANT_FILE#sut/}" "$TREE/$MUTANT_FILE" "$MUTANT"'
    restore='true'
    if command -v devbox >/dev/null && [[ -f $ROOT/devbox.json ]]; then eval "$(devbox shellenv -c "$ROOT")"; fi
  elif mte_reports "$ROOT"; then
    apply=$MTE_APPLY restore='true'
  elif [[ $(bash "$HERE/../framer-verbs/verbs.sh" kill-mode "$ROOT" 2>/dev/null) == mutate ]]; then
    # PIT mutates bytecode, so its lane writes apply-mutant missing, and
    # java-smoke-1 read every check not measured. mutate runs each mutant
    # against the bead's new tests in a copy of the per-merge copy, with
    # the branch's harness in it (trace.sh kills --mutate, testFramer-2fw.14).
    mcopy=$FR/logs/mutation/inc/work
    [[ -d $mcopy ]] || mcopy=$FR/logs/mutation/work
    if [[ ! -d $mcopy || ! -d $FR/wt/$id ]]; then
      echo "kill-check: apply-mutant is missing, and mutate needs a copy in .framer/logs/mutation and the bead's worktree to run in"
      [[ -n $mids ]] && return 2
      return 0
    fi
  else
    echo "kill-check: no apply command. Write one to .framer/kill-apply, as trace.sh kills --apply takes it"
    [[ -n $mids ]] && return 2
    return 0
  fi
  L=$FR/logs/kill/$id
  mkdir -p "$L"
  if [[ -z $mcopy ]]; then
    kargs=(--apply "$apply" --restore "$restore")
  else
    # The bead's new tests as file::name lines, the ones dup-check judges.
    python3 "$HERE/trace.py" tests "$FR/wt/$id" 2>/dev/null |
      awk -F'\t' -v ch="$(git -C "$ROOT" diff --name-only "main...bead/$id")" 'BEGIN { n = split(ch, c, "\n"); for (i = 1; i <= n; i++) w[c[i]] = 1 } $1 in w { print $1 "::" $2 }' > "$L.tests"
    if [[ ! -s $L.tests ]]; then
      echo "kill-check: bead/$id adds no test for mutate to run its mutants against"
      [[ -n $mids ]] && return 2
      return 0
    fi
    kargs=(--mutate "$mcopy" --test-ids "$L.tests")
  fi
  t=$(minutes_since "${BUILD_START:-$(date +%s)}")
  # The bead's own mutants run first. Then the live mutants on the lines its
  # new tests run, best first, which dup-check needs to judge a test with no
  # new line (testFramer-own.193). Run 10's check ran 3 candidates with the
  # whole harness each, 1 of 1019 live mutants for device-checks' 14 test.
  # Only the new tests' layers run, and pytest only the new tests by name,
  # so a mutant costs seconds. KILL_CHECK_SECONDS defaults to half of
  # GATE_MINUTES. Without per-test coverage it falls back to the top
  # KILL_CHECK_MORE (3) survivor candidates.
  local reach='' gate lay=() names='' n_reach=0
  gate=$(dirname "${BASH_SOURCE[0]}")/../framer-gate
  if has_cover_run && [[ -d $FR/wt/$id && -s $FR/gain/mutants-before.tsv ]]; then
    bash "$gate/dup-check.sh" "$ROOT" "$id" --covers > "$L.covers" 2>&1
    if python3 "$gate/killpick.py" "$ROOT" "$id" "$FR/logs/dup/$id" <(all_beads_json) > "$L.reach" 2> "$L.reach.log"; then
      reach=1 n_reach=$(grep -c . "$L.reach" || true)
      read -ra lay <<< "$(awk -F'\t' '{ split($1, p, "/"); if (p[1] == "harness" && p[3] != "") print p[2] }' "$FR/logs/dup/$id/new.tsv" | sort -u | paste -sd' ')"
      names=$(awk -F'\t' '{ n = $2; sub(/^.*::/, "", n); sub(/\[.*$/, "", n); if (n ~ /^[A-Za-z_][A-Za-z0-9_]*$/) print n }' "$FR/logs/dup/$id/new.tsv" | sort -u | awk 'NR <= 40' | paste -sd'|' | sed 's/|/ or /g')
    fi
  fi
  { [[ -z $mids ]] || echo "$mids"; [[ -z $cited ]] || echo "$cited"
    if [[ -n $reach ]]; then cat "$L.reach"
    else python3 "$SURV_PY" next "$ROOT" <(all_beads_json) "${KILL_CHECK_MORE:-3}" | cut -f1 | grep -v '^hole:'
    fi | grep -vxF -f <(printf '%s\n%s\n' "$mids" "$cited" | grep .) || true; } | awk 'NF && !seen[$0]++' > "$L.ids"
  if [[ ! -s $L.ids ]]; then return 0; fi
  PYTEST_ADDOPTS="${PYTEST_ADDOPTS:+$PYTEST_ADDOPTS }${names:+-k '$names'}" \
    bash "$(dirname "${BASH_SOURCE[0]}")/trace.sh" kills "$ROOT" --ref "bead/$id" --logs "$L" --ids "$L.ids" \
    "${kargs[@]}" --budget "${KILL_CHECK_SECONDS:-$(( GATE_MINUTES * 30 ))}" ${lay[@]:+--layers "${lay[*]}"} > "$L.log" 2>&1
  rc=$?
  if [[ $rc -ne 0 || ! -f $L/kills.tsv ]]; then
    echo "kill-check: trace.sh kills exited $rc, see ${L#"$ROOT"/}.log"
    [[ -n $mids ]] && return 2
    return 0
  fi
  [[ -f $FR/gain/survivor-kills.tsv ]] || printf '# mutant\tfile\tbead\ttest\tminute\tresult\n' > "$FR/gain/survivor-kills.tsv"
  # A new test is one in a file the branch changed. Its JUnit class or name
  # holds the file's stem, or its folder's name below the layer's folder.
  # node:test's JUnit names a case by its it() title alone, with classname
  # "test", so a JS test the branch adds counts by its title, as the name or
  # its end after a describe title, and the ledger names it stem::title
  # (testFramer-6w8.26). A title holds spaces, so each read splits on tabs.
  stems=$(git -C "$ROOT" diff --name-only "main...bead/$id" | awk -F/ '{ f = $NF; sub(/\.[^.]*$/, "", f); print f; if (NF > 3) print $(NF - 1) }' | sort -u)
  python3 "$gate/provenance.py" new --repo "$ROOT" --branch "bead/$id" > "$L.new" 2>/dev/null || : > "$L.new"
  awk -F'\t' -v OFS='\t' -v stems="$stems" '
    BEGIN { n = split(stems, s, "\n"); for (i = 1; i <= n; i++) if (s[i] != "") want[s[i]] = 1 }
    function fresh(cl, nm,   x, k, i) { k = split(cl "." nm, x, /[.:\/]/); for (i = 1; i <= k; i++) if (x[i] in want) return 1; return 0 }
    function ends(str, e) { return length(str) > length(e) && substr(str, length(str) - length(e) + 1) == e }
    function titled(nm,   e) { for (e in js) if (nm == e || ends(nm, " " e)) return e; return "" }
    FILENAME == ARGV[1] { if ($1 ~ /\.[cm]?[jt]sx?$/) { f = $1; sub(/^.*\//, "", f); sub(/\.[^.]*$/, "", f); js[$2] = f }; next }
    FNR > 1 && fresh($3, $4) { print "new", $1, $2, $3 "::" $4; next }
    FNR > 1 { e = titled($4); print (e != "" ? "new" : "old"), $1, $2, (e != "" ? js[e] "::" e : $3 "::" $4) }' "$L.new" "$L/kills.tsv" > "$L.kills"
  awk -F'\t' -v OFS='\t' -v ms="$mids" -v b="$id" -v t="$t" 'BEGIN { n = split(ms, m, "\n"); for (i = 1; i <= n; i++) own[m[i]] = 1 }
    !($2 in own) && !seen[$2]++ { print $2, $3, b, $4, t, "killed" }' "$L.kills" > "$L.more"
  more=$(grep -c . "$L.more" || true)
  cat "$L.more" >> "$FR/gain/survivor-kills.tsv"
  if [[ -n $reach ]]; then
    echo "kill-check: ran $(grep -c . "$L/kills-ran.txt" || true) of $(grep -c . "$L.ids" || true) mutants on bead/$id's new tests, $n_reach of them live on their lines. $(tail -n 1 "$L.log")"
  fi
  if [[ -z $mids ]]; then
    (( more == 0 )) || echo "kill-check: $more survivor$( (( more == 1 )) && echo " dies" || echo "s die") under bead/$id"
    return 0
  fi
  (( more == 0 )) || echo "kill-check: $more more survivor$( (( more == 1 )) && echo " dies" || echo "s die") under bead/$id"
  while IFS= read -r mid; do
    killer=$(awk -F'\t' -v m="$mid" '$1 == "new" && $2 == m { print $4; exit }' "$L.kills")
    old=$(awk -F'\t' -v m="$mid" '$1 == "old" && $2 == m { print $4; exit }' "$L.kills")
    # A missing mutants-harness.tsv makes awk exit 2, which under set -e
    # ended the check with no line (testFramer-own.156).
    file=$(awk -F'\t' -v m="$mid" '$1 == m { print $2; exit }' "$FR/gain/mutants-before.tsv" "$FR/gain/mutants-harness.tsv" 2>/dev/null) || true
    if [[ -n $killer ]]; then
      printf '%s\t%s\t%s\t%s\t%s\tkilled\n' "$mid" "$file" "$id" "$killer" "$t" >> "$FR/gain/survivor-kills.tsv"
      echo "killed $mid by $killer"
      continue
    fi
    # A mutant no test ran under measured nothing, so it isn't a survival
    # and doesn't rework the bead (testFramer-own.209).
    notrun=$(awk -F'\t' -v m="$mid" '$1 == m { print $2; exit }' "$L/kills-notrun.tsv" 2>/dev/null) || true
    if [[ -n $notrun ]]; then
      echo "not run $mid: $notrun, see ${L#"$ROOT"/}.log"
      continue
    fi
    lost=$((lost + 1))
    printf '%s\t%s\t%s\t-\t%s\tsurvived\n' "$mid" "$file" "$id" "$t" >> "$FR/gain/survivor-kills.tsv"
    if [[ -n $old ]]; then
      echo "survived $mid: only tests already on main kill it ($old), not the new test, see ${L#"$ROOT"/}.log"
    else
      echo "survived $mid: no test failed with it applied, see ${L#"$ROOT"/}.log"
    fi
  done <<<"$mids"
  (( lost == 0 )) || return 1
  return 0
}

# Wrap's first step. It marks the stop under the merge lock, so a merge the
# gate starts after it is refused (testFramer-own.167). A pulled bead that
# hasn't merged never merges half-done. It's deferred, its worktree and
# branch kept. A bead awaiting read stays out of main too. In run 9 the gate
# merged one after wrap had deferred it, and main and the deferred list
# disagreed.
cmd_park() {
  load_env
  local t id
  t=$(minutes_since "$BUILD_START")
  mkdir -p "$FR/logs"
  exec 8> "$FR/logs/merge.lock"
  flock -w 120 8 || true
  if [[ ! -f $FR/logs/wrap.started ]]; then
    echo "$(date +%s) T+$t" > "$FR/logs/wrap.started"
    # The first park is the pre-wrap checkpoint.
    bg checkpoint.out bash "$HERE/framer.sh" checkpoint pre-wrap
  fi
  for id in $(bd list --status open,in_progress,blocked --label pulled --limit 0 --json </dev/null | jq -r '.[].id'); do
    bd update "$id" --status deferred --remove-label awaiting-read --append-notes "[claude] pulled from reserve, started, not finished by the build's stop at T+$t. Its worktree stays, unmerged." </dev/null >/dev/null
    echo "$id"
  done
  for id in $(bd list --status in_progress --label awaiting-read --limit 0 --json </dev/null | jq -r '.[].id'); do
    bd update "$id" --status deferred --remove-label awaiting-read --append-notes "[claude] not merged, stop reached at T+$t. Its worktree stays, unmerged." </dev/null >/dev/null
    echo "$id"
  done
  exec 8>&-
}

# The gate's merge into main. It refuses at CHECK_STOP, or once park marked
# the stop, under the same lock, so main and the deferred list agree.
cmd_merge() {
  [[ $# -eq 2 ]] || usage
  load_env
  local id=$1 br=$2 t title
  t=$(minutes_since "$BUILD_START")
  mkdir -p "$FR/logs"
  exec 8> "$FR/logs/merge.lock"
  flock -w 120 8 || true
  if [[ -n $BUILD_START ]] && { (( t >= CHECK_STOP )) || [[ -f $FR/logs/wrap.started ]]; }; then
    bd update "$id" --status deferred --remove-label awaiting-read --append-notes "[claude] not merged, stop reached at T+$t. Its worktree stays, unmerged." </dev/null >/dev/null
    echo "not merged, stop reached at T+$t, CHECK_STOP T+$CHECK_STOP. $id is deferred, its worktree kept."
    return 3
  fi
  # A batch may have merged it already (testFramer-0sf). A second merge
  # commit would count the bead twice.
  if [[ -n $(git -C "$ROOT" log main --merges -F --grep="Merge $id: " --format=%h -1) ]]; then
    echo "already merged: main has a Merge $id commit"
    return 4
  fi
  title=$(bd show "$id" --json </dev/null | jq -r '.[0].title')
  git -C "$ROOT" merge --no-ff -m "Merge $id: $title" "$br"
}

# The gate's batch merge (precheck.sh batch, testFramer-0sf). BASE is main
# when the batch began, TIP the batch's tested commit, one merge commit per
# bead on top of BASE. It refuses at the stop as merge does, defers each
# bead and exits 3. It exits 4 when main moved since BASE, so the batch
# runs again on the new main. Otherwise main moves to TIP.
cmd_merge_batch() {
  [[ $# -ge 3 ]] || usage
  load_env
  local base=$1 tip=$2 t id
  shift 2
  t=$(minutes_since "$BUILD_START")
  mkdir -p "$FR/logs"
  exec 8> "$FR/logs/merge.lock"
  flock -w 120 8 || true
  if [[ -n $BUILD_START ]] && { (( t >= CHECK_STOP )) || [[ -f $FR/logs/wrap.started ]]; }; then
    for id in "$@"; do
      bd update "$id" --status deferred --remove-label awaiting-read --append-notes "[claude] not merged, stop reached at T+$t. Its worktree stays, unmerged." </dev/null >/dev/null
    done
    echo "not merged, stop reached at T+$t, CHECK_STOP T+$CHECK_STOP. $* deferred, their worktrees kept."
    return 3
  fi
  if [[ $(git -C "$ROOT" rev-parse main) != "$base" ]]; then
    echo "main moved since the batch began, so it runs again"
    return 4
  fi
  git -C "$ROOT" merge -q --ff-only "$tip"
}

cmd_resume() {
  bd list --status in_progress --label-any capability,test --limit 0 --json </dev/null |
    jq -r '.[] | select((.labels // []) | index("awaiting-read") | not) | .id'
}

cmd_blocked() {
  bd list --status blocked --label-any capability,test --limit 0 --json </dev/null |
    jq -r '.[] | "\(.id) \((.labels // []) | map(select(startswith("needs-"))) | join(","))"'
}

cmd_defer_rest() {
  load_env
  local t id
  t=$(minutes_since "$BUILD_START")
  # An awaiting-read bead is finished but unread. It stays in_progress and out of main.
  # A deferred bead isn't worked again, so it asks the user nothing. In smoke
  # run cc-smoke-1 a needs-frank label left on put this note on the page as a
  # question (testFramer-6w8.23).
  for id in $(bd list --status open,in_progress,blocked --label-any capability,test --limit 0 --json </dev/null |
      jq -r '.[] | select((.labels // []) | index("awaiting-read") | not) | .id'); do
    bd update "$id" --status deferred --remove-label needs-frank --append-notes "[claude] not reached before writing stopped at T+$t" </dev/null >/dev/null
    echo "$id"
  done
}

# One alarm per run. Its pid lives in logs/, which git ignores. A pid file
# whose process isn't a framer.sh alarm is stale and never killed.
ALARM_PID=$FR/logs/alarm.pid

alarm_pid() {
  local pid
  pid=$(cat "$ALARM_PID" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ && $pid != "$$" ]] || return 1
  ps -o args= -p "$pid" 2>/dev/null | grep -qE 'framer\.sh alarm$' || return 1
  echo "$pid"
}

cmd_alarm_stop() {
  local pid
  if ! pid=$(alarm_pid); then
    rm -f "$ALARM_PID"
    echo "no alarm running"
    return 0
  fi
  kill "$pid" 2>/dev/null || true
  for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  rm -f "$ALARM_PID"
  echo "alarm $pid stopped"
}

# A background alarm keeps a headless claude -p turn alive until it exits
# (testFramer-own.117). So it runs only while the stage is build or wrap,
# where no turn waits on Frank's plan or picks, and it ends at done.
cmd_alarm() {
  local poll=${FRAMER_ALARM_POLL:-30} t t0='' key m best bestm stage nap='' new
  cmd_alarm_stop >/dev/null
  mkdir -p "$FR/logs"
  echo "$$" > "$ALARM_PID"
  # The sleep is a child, so a stop ends it too and leaves nothing behind.
  trap '[[ -z $nap ]] || kill "$nap" 2>/dev/null; echo "alarm stopped"; exit 0' TERM
  trap '[[ $(cat "$ALARM_PID" 2>/dev/null) != "$$" ]] || rm -f "$ALARM_PID"' EXIT
  while :; do
    load_env
    t=0
    if [[ -n $BUILD_START ]]; then
      t=$(minutes_since "$BUILD_START")
      [[ -n $t0 ]] || t0=$t
      best='' bestm=''
      for key in $CHECKPOINTS; do
        m=${!key}
        if [[ -z $m ]] || (( m <= t0 )); then continue; fi
        if [[ -z $bestm ]] || (( m < bestm )); then best=$key bestm=$m; fi
      done
      if [[ -z $best ]]; then echo "T+$t no checkpoints left"; return 0; fi
      if (( t >= bestm )); then
        echo "T+$t checkpoint $(tr '[:upper:]' '[:lower:]' <<<"${best#CHECK_}") (guess T+$bestm)"
        return 0
      fi
    fi
    # A failed read, as when the system is out of open files, waits a poll.
    stage=$(cmd_stage 2>/dev/null) || stage=unknown
    case $stage in
      build|wrap|unknown) ;;
      *) echo "T+$t stage $stage, alarm off"; return 0 ;;
    esac
    # The desk reads the page (testFramer-6w8.1). One that ran, as its log
    # shows, and died starts again here.
    if [[ -f $HERE/desk.py && -f $FR/logs/desk.log ]] && ! desk_pid >/dev/null; then desk_start >/dev/null 2>&1 || true; fi
    # With no desk and no watcher the page is deaf. The alarm takes its lines
    # and wakes the session, which starts a new watcher (testFramer-own.138).
    if ! inbox_pid >/dev/null && ! desk_pid >/dev/null && new=$(inbox_lines none 2>/dev/null) && [[ -n $new ]] && inbox_take "$new"; then
      echo "page deaf: no inbox watcher was running. Start framer.sh inbox wait."
      return 0
    fi
    sleep "$poll" &
    nap=$!
    wait "$nap" || true
    nap=''
  done
}

# Commands from the viewer page (testFramer-own.128). viewer-serve.py
# appends each to inbox.tsv as "id TAB time TAB target TAB command". This
# script and desk.py write inbox-state.tsv, "id TAB state TAB time TAB
# reply", append only. The last state of an id wins: seen (a watcher
# printed it), apply, steward or queued (the desk routed it), done. A line
# is taken once, under logs/inbox.lock, which both hold. One watcher per
# run, its pid in logs/, like the alarm's. A background task that exits
# wakes the session, so the watcher exits as soon as a line arrives and the
# orchestrator starts another.
INBOX=$FR/inbox.tsv
INBOX_STATE=$FR/inbox-state.tsv
INBOX_PID=$FR/logs/inbox.pid

inbox_pid() {
  local pid
  pid=$(cat "$INBOX_PID" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ && $pid != "$$" ]] || return 1
  ps -o args= -p "$pid" 2>/dev/null | grep -qE 'framer\.sh inbox wait$' || return 1
  echo "$pid"
}

cmd_inbox_stop() {
  local pid
  if ! pid=$(inbox_pid); then
    rm -f "$INBOX_PID"
    echo "no inbox watcher running"
    return 0
  fi
  kill "$pid" 2>/dev/null || true
  for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  rm -f "$INBOX_PID"
  echo "inbox watcher $pid stopped"
}

# Inbox lines whose id has state $1 in inbox-state.tsv (none: no state yet),
# printed as "inbox ID TARGET COMMAND". It opens two plain files and no
# pipe, so a poll holds nothing open after it ends.
inbox_lines() {
  [[ -f $INBOX ]] || return 0
  local st=$INBOX_STATE
  [[ -f $st ]] || st=/dev/null
  awk -F'\t' -v want="$1" '
    FILENAME != ARGV[ARGC - 1] { st[$1] = $2; next }
    $1 != "" && (want == "none" ? !($1 in st) : st[$1] == want) { print "inbox " $1 " " $3 " " $4 }' \
    "$st" "$INBOX"
}

# Mark each "inbox ID ..." line in $1 seen with one append, then print them.
# A failed append prints nothing, so the next poll takes the same lines.
# Under the inbox lock, a line the desk took since $1 was read is dropped,
# and with none left it returns 1.
inbox_take() {
  local now out
  now=$(date +%H:%M:%S) || return 1
  mkdir -p "$FR/logs"
  out=$(
    {
      flock -w 10 9 || exit 1
      fresh=$(inbox_lines none | grep -xF -f <(printf '%s\n' "$1")) || exit 0
      rows=''
      while IFS= read -r l; do
        id=${l#inbox }
        rows+="${id%% *}"$'\t'"seen"$'\t'"$now"$'\t'$'\n'
      done <<<"$fresh"
      printf '%s' "$rows" >> "$INBOX_STATE" || exit 1
      printf '%s\n' "$fresh"
    } 9>> "$FR/logs/inbox.lock"
  ) || return 1
  [[ -n $out ]] || return 1
  printf '%s\n' "$out"
}

# In an early run, Frank's first message starts the build clock, and a page
# command is his message (testFramer-own.137). The orchestrator's own
# first-reply line does the same, so whichever runs first wins.
clock_from_page() {
  (
    load_env
    [[ $MODE == early && -z $BUILD_START ]] || exit 0
    grep -q '^BUILD_START=' "$FR/run.env" && exit 0
    echo "BUILD_START=$(date +%s)" >> "$FR/run.env"
    echo "clock started at T+0 by page command $1"
  ) 2>/dev/null || true
}

# Unseen page commands while no desk or watcher runs: the count, or nothing.
page_deaf() {
  local n
  inbox_pid >/dev/null && return 0
  desk_pid >/dev/null && return 0
  n=$(inbox_lines none 2>/dev/null | grep -c .) || true
  (( ${n:-0} == 0 )) || echo "$n"
}

# One watcher per run. A new one stops the old one, and two started at once
# settle on the last to write the pid file, since each checks it after a
# short wait and on every poll. A poll that fails, as when the system runs
# out of open files (run 8 lost its watcher twice that way), is logged to
# logs/inbox.err and tried again, never fatal.
cmd_inbox_wait() {
  local poll=${FRAMER_INBOX_POLL:-2} cap=${FRAMER_INBOX_WAIT:-3600} n=0 new nap='' err=$FR/logs/inbox.err out
  cmd_inbox_stop >/dev/null
  mkdir -p "$FR/logs"
  echo "$$" > "$INBOX_PID"
  trap '[[ -z $nap ]] || kill "$nap" 2>/dev/null; echo "inbox stopped"; exit 0' TERM
  trap '[[ $(cat "$INBOX_PID" 2>/dev/null) != "$$" ]] || rm -f "$INBOX_PID"' EXIT
  sleep 0.3
  SECONDS=0
  while :; do
    if [[ $(cat "$INBOX_PID" 2>/dev/null) != "$$" ]] && [[ -f $INBOX_PID ]]; then echo "inbox stopped"; return 0; fi
    if new=$(inbox_lines none 2>>"$err"); then
      if [[ -n $new ]] && out=$(inbox_take "$new" 2>>"$err"); then
        printf '%s\n' "$out"
        clock_from_page "$(head -n 1 <<<"$out" | cut -d' ' -f2)"
        return 0
      fi
    else
      echo "$(date +%H:%M:%S) framer.sh inbox: poll failed, trying again" >> "$err" 2>/dev/null || true
    fi
    # The stage costs a few bd calls, so it's read every 15th poll.
    if (( n % 15 == 0 )) && [[ $(cmd_stage 2>/dev/null) == "done" ]]; then echo "inbox off, stage done"; return 0; fi
    if (( SECONDS >= cap )); then echo "inbox idle for $cap s, start another"; return 0; fi
    n=$((n + 1))
    sleep "$poll" &
    nap=$!
    wait "$nap" || true
    nap=''
  done
}

cmd_inbox_done() {
  [[ $# -ge 1 ]] || usage
  local id=$1 reply
  shift
  if [[ $# -gt 0 ]]; then reply="$*"; else reply=$(head -n 1); fi
  if ! cut -f1 "$INBOX" 2>/dev/null | grep -qxF -- "$id"; then
    echo "framer.sh: no command $id in $INBOX" >&2
    return 1
  fi
  reply=$(printf '%s' "$reply" | head -n 1 | tr '\t\r' '  ' | cut -c1-300)
  printf '%s\tdone\t%s\t%s\n' "$id" "$(date +%H:%M:%S)" "$reply" >> "$INBOX_STATE"
  echo "inbox $id done"
}

# Detached jobs (testFramer-6w8.8, own.256). Claude Code stops a background
# task after about 32 minutes, so a long step runs as its own session with
# its files under logs/jobs/: NAME.pid while it runs, NAME.rc when it ends,
# NAME.log its output, NAME.cmd its command, one arg a line. The wrapper's
# $0 is rig-job:NAME, so a reused pid never reads as the job.
job_check_name() {
  [[ ${1:-} =~ ^[A-Za-z0-9_.-]{1,60}$ ]] || { echo "framer.sh: job name '${1:-}' must be letters, digits, dot, dash or underscore" >&2; exit 2; }
}

# The job's pid when its wrapper is alive, else nothing and status 1.
job_pid() {
  local f=$FR/logs/jobs/$1.pid pid
  [[ -f $f ]] || return 1
  pid=$(<"$f")
  [[ $pid =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null || return 1
  tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null | grep -qx "rig-job:$1" || return 1
  echo "$pid"
}

cmd_job_status() {
  local d=$FR/logs/jobs pid since
  if pid=$(job_pid "$1"); then
    since=$(( $(date +%s) - $(date -r "$d/$1.pid" +%s) ))
    echo "job $1 running, pid $pid, for $((since / 60)) min"
  elif [[ -f $d/$1.rc ]]; then
    echo "job $1 done, exit $(<"$d/$1.rc")"
  elif [[ -f $d/$1.stopped ]]; then
    echo "job $1 stopped at $(<"$d/$1.stopped")"
  elif [[ -f $d/$1.pid ]]; then
    echo "job $1 dead, no exit code, pid $(<"$d/$1.pid") gone"
    return 4
  else
    echo "job $1 never started"
    return 4
  fi
}

cmd_job_start() {
  local name=$1 d=$FR/logs/jobs pid i
  shift
  local -a argv=()
  if [[ ${1:-} == --again && $# -eq 1 ]]; then
    [[ -s $d/$name.cmd ]] || { echo "framer.sh: job $name has no stored command" >&2; exit 2; }
    mapfile -t argv < "$d/$name.cmd"
  elif [[ ${1:-} == -- && $# -ge 2 ]]; then
    shift
    argv=("$@")
  else
    echo "usage: framer.sh job start NAME -- COMMAND... | job start NAME --again" >&2
    exit 2
  fi
  if pid=$(job_pid "$name"); then
    echo "job $name running, pid $pid"
    return 1
  fi
  mkdir -p "$d"
  rm -f "$d/$name.rc" "$d/$name.pid" "$d/$name.stopped"
  printf '%s\n' "${argv[@]}" > "$d/$name.cmd"
  # shellcheck disable=SC2016 # expanded by the job's own bash
  setsid nohup bash -c 'd=$1; n=$2; shift 2; echo $$ > "$d/$n.pid"; "$@"; rc=$?; echo "$rc" > "$d/$n.rc"; rm -f "$d/$n.pid"' \
    "rig-job:$name" "$d" "$name" "${argv[@]}" >> "$d/$name.log" 2>&1 < /dev/null &
  for ((i = 0; i < 50; i++)); do
    [[ -s $d/$name.pid || -f $d/$name.rc ]] && break
    sleep 0.1
  done
  echo "job $name started, pid $(cat "$d/$name.pid" 2>/dev/null || echo "$!")"
}

# Wait up to S seconds (default 540, under the Bash tool's 10 minutes).
# Exit 0 when the job ended, 3 while it still runs, 4 when it died or never ran.
cmd_job_wait() {
  local name=$1 secs=${2:-540} end
  [[ $secs =~ ^[0-9]+$ ]] || { echo "framer.sh: job wait takes seconds, not '$secs'" >&2; exit 2; }
  end=$(( $(date +%s) + secs ))
  while job_pid "$name" >/dev/null && (( $(date +%s) < end )); do sleep 1; done
  if job_pid "$name" >/dev/null; then
    cmd_job_status "$name"
    return 3
  fi
  cmd_job_status "$name" || return 4
  [[ -f $FR/logs/jobs/$name.rc ]] || return 4
}

cmd_job_stop() {
  local name=$1 d=$FR/logs/jobs pid
  if ! pid=$(job_pid "$name"); then
    echo "job $name isn't running"
    return 0
  fi
  kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true
  date '+%H:%M:%S' > "$d/$name.stopped"
  rm -f "$d/$name.pid"
  echo "job $name stopped, pid $pid"
}

cmd_job() {
  local sub=${1:-}
  shift || true
  job_check_name "${1:-}"
  case $sub in
    start) cmd_job_start "$@" ;;
    status) [[ $# -eq 1 ]] || usage; cmd_job_status "$1" ;;
    wait) [[ $# -le 2 ]] || usage; cmd_job_wait "$@" ;;
    stop) [[ $# -eq 1 ]] || usage; cmd_job_stop "$1" ;;
    *) usage ;;
  esac
}

cmd_inbox() {
  case ${1:-} in
    wait) [[ $# -eq 1 ]] || usage; cmd_inbox_wait ;;
    open) [[ $# -eq 1 ]] || usage; inbox_lines seen ;;
    done) shift; cmd_inbox_done "$@" ;;
    stop) [[ $# -eq 1 ]] || usage; cmd_inbox_stop ;;
    *) usage ;;
  esac
}

# --- The desk (testFramer-6w8.1) ---
# desk.py is a plain process, so page commands get handled while the
# orchestrator is busy. In demo-qs-2 4 picks sat seen and unrecorded for 20
# minutes while a planner subagent held the foreground (testFramer-own.255).
# One desk per run, its pid in logs/desk.pid. setsid and nohup, with every
# fd closed or redirected, let it outlive the session that started it.
# viewer starts it, and the alarm starts it again when it's dead.
DESK_PID=$FR/logs/desk.pid

desk_pid() {
  local pid
  pid=$(cat "$DESK_PID" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ ]] || return 1
  ps -o args= -p "$pid" 2>/dev/null | grep -qE 'desk\.py run ' || return 1
  echo "$pid"
}

# A lock keeps two starts at once to one desk.
desk_start() {
  [[ -f $HERE/desk.py ]] || { echo "framer.sh: no $HERE/desk.py, so no desk" >&2; return 1; }
  mkdir -p "$FR/logs"
  (
    flock -w 10 9 || exit 1
    if pid=$(desk_pid); then echo "desk $pid running"; exit 0; fi
    cd "$ROOT"
    setsid nohup python3 "$HERE/desk.py" run "$ROOT" >> "$FR/logs/desk.log" 2>&1 < /dev/null 3>&- 9>&- &
    echo $! > "$DESK_PID"
    echo "desk $! started, log .framer/logs/desk.log"
  ) 9>> "$FR/logs/desk.lock"
}

cmd_desk_stop() {
  local pid
  if ! pid=$(desk_pid); then
    rm -f "$DESK_PID"
    echo "no desk running"
    return 0
  fi
  kill "$pid" 2>/dev/null || true
  # The desk finishes the command in hand first, so give it 10 s.
  for _ in $(seq 100); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  kill -0 "$pid" 2>/dev/null && { kill -9 "$pid" 2>/dev/null || true; }
  rm -f "$DESK_PID"
  echo "desk $pid stopped"
}

cmd_desk() {
  local pid beat
  case ${1:-} in
    start) [[ $# -eq 1 ]] || usage; desk_start ;;
    stop) [[ $# -eq 1 ]] || usage; cmd_desk_stop ;;
    status)
      [[ $# -eq 1 ]] || usage
      if ! pid=$(desk_pid); then echo "desk not running"; return 1; fi
      beat=$(stat -c %Y "$FR/logs/desk.beat" 2>/dev/null || date +%s)
      echo "desk $pid running, last poll $(( $(date +%s) - beat )) s ago, $(cat "$FR/logs/desk.offset" 2>/dev/null || echo 0) page commands read" ;;
    # desk.py's call for each line it takes: an early run's clock starts
    # on the first page command, as inbox wait does (testFramer-own.137).
    clock) [[ $# -eq 2 ]] || usage; clock_from_page "$2" ;;
    *) usage ;;
  esac
}

# --- Events (testFramer-6w8.3) ---
# events.tsv logs each action the desk, the steward or a health check took,
# "epoch TAB id TAB kind TAB text", append only, ids e1, e2 and on. The
# orchestrator's watcher waits on it in place of the inbox. A queued event's
# text is the page command as "inbox ID TARGET COMMAND", so the session
# takes it as it took an inbox line. Every other kind is for awareness.
EVENTS=$FR/events.tsv
EVENTS_SEEN=$FR/logs/events.seen
EVENTS_PID=$FR/logs/events.pid

cmd_event() {
  [[ $# -ge 2 && $1 =~ ^[a-z][a-z-]{0,29}$ ]] || usage
  local kind=$1 text
  shift
  text=$(printf '%s' "$*" | tr '\t\r\n' '   ' | cut -c1-500)
  mkdir -p "$FR/logs"
  (
    flock -w 10 9 || exit 1
    n=0
    [[ ! -f $EVENTS ]] || n=$(wc -l < "$EVENTS")
    printf '%s\te%s\t%s\t%s\n' "$(date +%s)" "$(( n + 1 ))" "$kind" "$text" >> "$EVENTS"
    echo "event e$(( n + 1 ))"
  ) 9>> "$FR/logs/events.lock"
}

events_pid() {
  local pid
  pid=$(cat "$EVENTS_PID" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ && $pid != "$$" ]] || return 1
  ps -o args= -p "$pid" 2>/dev/null | grep -qE 'framer\.sh events wait$' || return 1
  echo "$pid"
}

cmd_events_stop() {
  local pid
  if ! pid=$(events_pid); then
    rm -f "$EVENTS_PID"
    echo "no events watcher running"
    return 0
  fi
  kill "$pid" 2>/dev/null || true
  for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  rm -f "$EVENTS_PID"
  echo "events watcher $pid stopped"
}

# Events past line $1 as "event ID KIND TEXT", then "seen N" for the lines read.
events_after() {
  [[ -f $EVENTS ]] || { echo "seen $1"; return 0; }
  awk -F'\t' -v n="$1" 'NR > n && $2 != "" { print "event " $2 " " $3 " " $4 } END { print "seen " (NR > n ? NR : n) }' "$EVENTS"
}

# The desk starts with the watcher, and again each 15th poll when it's down.
desk_keep() {
  [[ ${FRAMER_DESK_AUTOSTART:-1} != 0 && -f $HERE/desk.py ]] || return 0
  desk_pid >/dev/null || desk_start >/dev/null 2>&1 || true
}

# One watcher per run, like inbox wait: it prints each event past
# logs/events.seen, moves the mark, and exits, so the session wakes.
cmd_events_wait() {
  local poll=${FRAMER_EVENTS_POLL:-2} cap=${FRAMER_EVENTS_WAIT:-3600} n=0 seen out last nap='' err=$FR/logs/events.err
  cmd_events_stop >/dev/null
  mkdir -p "$FR/logs"
  echo "$$" > "$EVENTS_PID"
  trap '[[ -z $nap ]] || kill "$nap" 2>/dev/null; echo "events stopped"; exit 0' TERM
  trap '[[ $(cat "$EVENTS_PID" 2>/dev/null) != "$$" ]] || rm -f "$EVENTS_PID"' EXIT
  sleep 0.3
  SECONDS=0
  while :; do
    if [[ $(cat "$EVENTS_PID" 2>/dev/null) != "$$" ]] && [[ -f $EVENTS_PID ]]; then echo "events stopped"; return 0; fi
    seen=$(cat "$EVENTS_SEEN" 2>/dev/null) || seen=0
    [[ $seen =~ ^[0-9]+$ ]] || seen=0
    if out=$(events_after "$seen" 2>>"$err"); then
      last=$(tail -n 1 <<<"$out")
      if grep -q '^event ' <<<"$out" && printf '%s\n' "${last#seen }" > "$EVENTS_SEEN.tmp" 2>>"$err" && mv "$EVENTS_SEEN.tmp" "$EVENTS_SEEN" 2>>"$err"; then
        grep '^event ' <<<"$out"
        return 0
      fi
    else
      echo "$(date +%H:%M:%S) framer.sh events: poll failed, trying again" >> "$err" 2>/dev/null || true
    fi
    if (( n % 15 == 0 )); then
      if [[ $(cmd_stage 2>/dev/null) == "done" ]]; then echo "events off, stage done"; return 0; fi
      desk_keep
    fi
    if (( SECONDS >= cap )); then echo "events idle for $cap s, start another"; return 0; fi
    n=$((n + 1))
    sleep "$poll" &
    nap=$!
    wait "$nap" || true
    nap=''
  done
}

# Each queued event whose page command has no reply yet, as events wait
# prints it. The session takes these once a session, as inbox open was.
cmd_events_open() {
  [[ -f $EVENTS ]] || return 0
  local st=$INBOX_STATE
  [[ -f $st ]] || st=/dev/null
  awk -F'\t' 'FILENAME != ARGV[ARGC - 1] { st[$1] = $2; next }
    $3 == "queued" { split($4, w, " "); if (st[w[2]] != "done") print "event " $2 " " $3 " " $4 }' "$st" "$EVENTS"
}

cmd_events() {
  case ${1:-} in
    wait) [[ $# -eq 1 ]] || usage; cmd_events_wait ;;
    open) [[ $# -eq 1 ]] || usage; cmd_events_open ;;
    stop) [[ $# -eq 1 ]] || usage; cmd_events_stop ;;
    *) usage ;;
  esac
}

# The pulse keeps the status line fresh through a long wrap step, such as
# the mutation after-run, which left it 16 minutes stale in run 8 (F9). It
# repeats the last event with the minutes since, plus the after-run's count
# while one runs. One pulse per run, its pid in logs/, like the alarm's.
PULSE_PID=$FR/logs/pulse.pid

pulse_pid() {
  local pid
  pid=$(cat "$PULSE_PID" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ && $pid != "$$" ]] || return 1
  ps -o args= -p "$pid" 2>/dev/null | grep -qE 'framer\.sh pulse$' || return 1
  echo "$pid"
}

cmd_pulse_stop() {
  local pid
  if ! pid=$(pulse_pid); then
    rm -f "$PULSE_PID"
    echo "no pulse running"
    return 0
  fi
  kill "$pid" 2>/dev/null || true
  for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  rm -f "$PULSE_PID"
  echo "pulse $pid stopped"
}

# The after-run's progress, as ", mutation after <ran>/<queue> run", or nothing.
mutation_after() {
  local L=$FR/logs/mutation ran total
  [[ -f $L/after/ran.txt && -f $L/queue-after.txt ]] || return 0
  ran=$(grep -c . "$L/after/ran.txt" || true)
  total=$(grep -c . "$L/queue-after.txt" || true)
  printf ', mutation after %s/%s run' "${ran:-0}" "${total:-0}"
}

cmd_pulse() {
  local every=${FRAMER_PULSE_SECONDS:-60} cap nap='' ev since stage
  # An unclocked wrap runs hours, so run.env can raise the cap (testFramer-1mq.2).
  # The environment still wins, as the tests set it.
  cap=${FRAMER_PULSE_CAP:-$(sed -n 's/^FRAMER_PULSE_CAP=\([0-9][0-9]*\)$/\1/p' "$FR/run.env" 2>/dev/null | tail -n 1)}
  cap=${cap:-3600}
  cmd_pulse_stop >/dev/null
  mkdir -p "$FR/logs"
  echo "$$" > "$PULSE_PID"
  trap '[[ -z $nap ]] || kill "$nap" 2>/dev/null; echo "pulse stopped"; exit 0' TERM
  trap '[[ $(cat "$PULSE_PID" 2>/dev/null) != "$$" ]] || rm -f "$PULSE_PID"' EXIT
  SECONDS=0
  while :; do
    stage=$(cmd_stage 2>/dev/null) || stage=unknown
    if [[ $stage == "done" ]]; then echo "pulse off, stage done"; return 0; fi
    if (( SECONDS >= cap )); then echo "pulse stopped after $cap s"; return 0; fi
    ev=$(cat "$FR/logs/status.event" 2>/dev/null) || ev=''
    since=$(( ($(date +%s) - $(stat -c %Y "$FR/logs/status.event" 2>/dev/null || date +%s)) / 60 ))
    FRAMER_PULSING=1 cmd_status "${ev:-wrap}, still going, $since min since$(mutation_after)" >/dev/null 2>&1 || true
    sleep "$every" &
    nap=$!
    wait "$nap" || true
    nap=''
  done
}

cmd_record() {
  [[ $# -eq 1 ]] || usage
  local why
  if [[ $1 == wrap ]] && why=$(measures_stop); then
    awk '{ print "STOP: " $0 }' <<<"$why"
    echo "framer.sh: wrap can't finish until both measures have values. Fix them and run record wrap again." >&2
    cmd_status >/dev/null
    return 1
  fi
  local g=(git -C "$ROOT")
  # A fresh VM has no git identity.
  git -C "$ROOT" config user.email >/dev/null || g=(git -c user.name=testFramer -c user.email=framer@localhost -C "$ROOT")
  # Each stage's record carries RECON.md as rendered from that stage's files.
  render_recon
  # Setup ignores worktrees and logs. An exclude pathspec naming them makes
  # git add fail with "paths are ignored", so unstage them afterwards instead,
  # in case the ignore ever slips and a worktree goes in as a nested repo.
  "${g[@]}" add -- .framer
  "${g[@]}" reset -q -- .framer/wt .framer/logs >/dev/null 2>&1 || true
  if ! "${g[@]}" diff --cached --quiet -- .framer; then
    "${g[@]}" commit -q -m "framer: record $1" -- .framer
  fi
  # The ends of recon, picks, approval and wrap are checkpoints.
  case $1 in
    recon|picks|approve|wrap) mkdir -p "$FR/logs"; bg checkpoint.out bash "$HERE/framer.sh" checkpoint "after-$1" ;;
  esac
  # The run is over at wrap, so the service containers it started go too.
  # In auto-scala-1 recon's PostGIS was still up after done (testFramer-own.238).
  [[ $1 != wrap ]] || cmd_services stop
  return 0
}

# --- Service containers (testFramer-own.238) ---
# The profiles start a SUT's services (a database, a broker) with docker run,
# each tagged with the docker label framer.root set to the run's root. These
# list or remove every container with this run's tag, running or stopped.
cmd_services() {
  local ids
  command -v docker >/dev/null 2>&1 || { echo "services: no docker here"; return 0; }
  ids=$(docker ps -aq --filter "label=framer.root=$ROOT" 2>/dev/null) || ids=''
  case ${1:-list} in
    list)
      [[ -n $ids ]] || { echo "services: none running for this run"; return 0; }
      docker ps -a --filter "label=framer.root=$ROOT" --format '{{.Names}}\t{{.Image}}\t{{.Status}}' ;;
    stop)
      [[ -n $ids ]] || { echo "services: none to stop"; return 0; }
      # shellcheck disable=SC2086 # one container id per word
      docker rm -f $ids >/dev/null 2>&1 || true
      echo "services: removed $(wc -w <<< "$ids") container(s) labelled for this run" ;;
    *) usage ;;
  esac
}

cmd_docs_stale() {
  local id bad=0 state row lag=0
  if [[ ${1:-} == --lag ]]; then [[ ${2:-} =~ ^[0-9]+$ ]] || usage; lag=$2; fi
  if [[ ${1:-} == --prose ]]; then docs_prose_stale; return; fi
  # With --lag, a bead merged under that many seconds ago is the docs
  # agent's to catch up, so it doesn't stop the gate (testFramer-own.150).
  # The read queue's lines count from gate-log.md's last write.
  if (( lag > 0 )); then
    local now recent out
    now=$(date +%s)
    recent=$(git -C "$ROOT" log main --merges --since="@$(( now - lag ))" --format=%s 2>/dev/null | sed -nE 's/^Merge ([^ :]+): .*/\1/p')
    out=$(cmd_docs_stale || true)
    [[ -z $recent ]] || out=$(grep -vwF -f <(printf '%s\n' "$recent") <<<"$out" || true)
    (( now - $(stat -c %Y "$FR/gate-log.md" 2>/dev/null || echo 0) >= lag )) || out=$(grep -v '^BUILD.md read queue' <<<"$out" || true)
    [[ -n $out ]] || return 0
    printf '%s\n' "$out"
    return 1
  fi
  for id in $(bd list --status closed --label-any capability,test --limit 0 --json </dev/null | jq -r '.[].id'); do
    for f in guide.md questions.md; do
      if ! grep -qwF -- "$id" "$FR/$f" 2>/dev/null; then
        echo "$f lacks $id"
        bad=1
      fi
    done
    # BUILD.md names a bead as "plain name (id)", with or without framer-.
    # It lists every planned bead from go on, so a merged one must also have
    # left Planned and Pending.
    if [[ -f $FR/BUILD.md ]]; then
      if ! grep -qF -e "($id)" -e "(${id#framer-})" "$FR/BUILD.md"; then
        echo "BUILD.md lacks $id"
        bad=1
      elif grep -F -e "($id)" -e "(${id#framer-})" "$FR/BUILD.md" | grep -qE '^\| \*\*(Planned|Pending)\*\*'; then
        echo "BUILD.md still shows $id as planned"
        bad=1
      fi
    fi
  done
  # Each auto merge has a row in BUILD.md's read queue, Unread or Read as
  # gate-log.md says (testFramer-own.120).
  if [[ -f $FR/BUILD.md ]]; then
    while IFS=$'\t' read -r _ id _ state _; do
      [[ -n ${id:-} ]] || continue
      row=$(grep -E '^\| \*\*(Unread|Read)\*\* \|' "$FR/BUILD.md" | grep -F -e "($id)" -e "(${id#framer-})" | head -1 || true)
      if [[ -z $row ]]; then
        echo "BUILD.md read queue lacks $id"
        bad=1
      elif [[ $row != "| **${state^}** |"* ]]; then
        echo "BUILD.md read queue shows $id as $([[ $state == read ]] && echo unread || echo read), gate-log.md says $state"
        bad=1
      fi
    done < <(read_queue)
  fi
  return "$bad"
}

# Merges the framer-build-docs agent's prose hasn't covered: closed beads
# its last docs.log line doesn't name. The scripted rows cover them already.
docs_prose_stale() {
  local last id bad=0
  last=$(grep ' docs current: ' "$FR/logs/docs.log" 2>/dev/null | tail -n 1 || true)
  for id in $(bd list --status closed --label-any capability,test --limit 0 --json </dev/null | jq -r '.[].id'); do
    if ! grep -qwF -- "$id" <<<"${last#* docs current: }"; then echo "prose lacks $id"; bad=1; fi
  done
  return "$bad"
}

# The scripted docs rows, coalesced (testFramer-own.150). Each call bumps a
# want stamp. One renderer at a time holds the lock and renders until the
# done stamp catches up, so calls that land during a render fold into one
# more render, which reads the latest state. A render takes about a second,
# so the docs stay within seconds of a merge at any merge rate.
cmd_docs_render() {
  local want have
  mkdir -p "$FR/logs"
  date +%s%N > "$FR/logs/docs.want"
  for _ in 1 2 3; do
    (
      flock -n 9 || exit 0
      for _ in 1 2 3 4 5 6; do
        want=$(cat "$FR/logs/docs.want" 2>/dev/null || true)
        have=$(cat "$FR/logs/docs.done" 2>/dev/null || true)
        [[ $want != "$have" ]] || exit 0
        [[ -z ${FRAMER_RENDER_DELAY:-} ]] || sleep "$FRAMER_RENDER_DELAY"
        python3 "$HERE/docs-render.py" "$ROOT" merged
        echo "$want" > "$FR/logs/docs.done"
        echo "$(date +%s) render $want" >> "$FR/logs/docs-render.log"
      done
    ) 9> "$FR/logs/docs-render.lock"
    # A call that missed the lock just as the holder let go left its stamp. Take it here.
    want=$(cat "$FR/logs/docs.want" 2>/dev/null || true)
    have=$(cat "$FR/logs/docs.done" 2>/dev/null || true)
    [[ $want != "$have" ]] || return 0
    flock -w 30 "$FR/logs/docs-render.lock" true
  done
}

# Wrap's docs, from the final state, once. The scripted tables take seconds.
# The docs agent then writes only the prose under WRAP_DOCS_SECONDS, and
# --close marks what it didn't reach. In run 9 a model rewrote BUILD.md and
# PRESENT.md whole, 582 and 3188 lines, and wrap's docs took 10 minutes.
cmd_docs_final() {
  load_env
  mkdir -p "$FR/logs"
  if [[ ${1:-} == --close ]]; then
    python3 "$HERE/docs-render.py" "$ROOT" close
    echo "docs-final: sections the docs pass didn't reach say so"
    return 0
  fi
  if [[ -z ${FRAMER_RENDER_NO_REFRESH:-} ]]; then
    cmd_reserve >/dev/null 2>&1 || true
    cmd_survivors >/dev/null 2>&1 || true
  fi
  exec 9> "$FR/logs/docs-render.lock"
  flock -w 60 9 || true
  python3 "$HERE/docs-render.py" "$ROOT" final
  exec 9>&-
  echo "docs-final: BUILD and PRESENT tables rendered. The docs pass writes the prose, budget ${WRAP_DOCS_SECONDS}s"
}

# Seconds before the wrap deadline, CHECK_STOP plus WRAP_MINUTES.
wrap_left_s() {
  echo $(( BUILD_START + (CHECK_STOP + WRAP_MINUTES) * 60 - $(date +%s) ))
}

# An unclocked run (testFramer-1mq.2). unclocked.env holds every time-shaped
# key in one place. This appends its key lines to run.env, where the last
# value wins, so a later line still changes one. It runs once, and setup's
# --unclocked calls it too. Gates and value bars aren't in the file.
cmd_unclock() {
  local src=$HERE/unclocked.env t=''
  [[ -f $src ]] || { echo "framer.sh: no $src" >&2; exit 1; }
  [[ -f $FR/run.env ]] || { echo "framer.sh: no $FR/run.env. Copy templates/framer/run.env there." >&2; exit 1; }
  if [[ $(sed -n 's/^CLOCK=//p' "$FR/run.env" | tail -n 1) == unclocked ]]; then
    echo "unclock: already unclocked, CHECK_STOP T+$(sed -n 's/^CHECK_STOP=//p' "$FR/run.env" | tail -n 1)"
    return 0
  fi
  [[ -z $(sed -n 's/^BUILD_START=//p' "$FR/run.env" | tail -n 1) ]] || t=" at T+$(minutes_since "$(sed -n 's/^BUILD_START=//p' "$FR/run.env" | tail -n 1)")"
  { printf '# unclocked%s from skills/framer-run/unclocked.env\n' "$t"
    grep -E '^[A-Z_][A-Z0-9_]*=' "$src"; } >> "$FR/run.env"
  load_env
  echo "unclock: unclocked$t. CHECK_STOP T+$CHECK_STOP, wrap done by T+$(( CHECK_STOP + WRAP_MINUTES )), mutation budget ${MUTATION_BUDGET:-?} min, scope ${MUTATION_SCOPE:-risk}"
}

cmd_wrap_left() {
  load_env
  local s
  s=$(wrap_left_s)
  (( s > 0 )) || s=0
  echo "wrap: $s s left, done by T+$(( CHECK_STOP + WRAP_MINUTES ))"
}

wrap_done_count() { cat "$FR/logs/docs.log" 2>/dev/null | grep -c ' wrap docs done' || true; }

# Wait for the wrap docs pass, at most S seconds and never past a minute
# before the wrap deadline. Run with run_in_background. It waits on a file.
cmd_docs_wait() {
  [[ ${1:-} =~ ^[0-9]+$ ]] || usage
  load_env
  local cap=$1 left n0 end
  left=$(( $(wrap_left_s) - 60 ))
  (( left >= cap )) || cap=$(( left > 0 ? left : 0 ))
  n0=$(wrap_done_count)
  end=$(( $(date +%s) + cap ))
  while (( $(date +%s) < end )); do
    if (( $(wrap_done_count) > n0 )); then
      echo "docs-wait: wrap docs done"
      return 0
    fi
    sleep 1
  done
  echo "docs-wait: budget of $cap s reached"
  return 1
}

cmd_docs_check() {
  [[ $# -ge 1 ]] || usage
  python3 "$(dirname "${BASH_SOURCE[0]}")/docs-check.py" "$FR" "$@"
}

# --- After a merge (testFramer-own.150, .149) ---
# In run 8 each merge's docs, Explore refresh and gate checks ran one after
# another before the next dispatch and read. These start the scripted ones
# in the background and return at once. Each logs under .framer/logs/.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

bg() { local out=$1; shift; setsid nohup "$@" >> "$FR/logs/$out" 2>&1 < /dev/null & }

# --- Blocks (testFramer-6w8.5) ---
# blocks.py writes .framer/blocks.tsv, the one list of what's stuck, which
# the page shows on every tab with a button per answer. These raise a block
# where the run already says FAILED or STOPPED, and clear it once the cause
# is gone. A raise never fails its caller.
block_raise() { python3 "$HERE/blocks.py" raise "$ROOT" "$@" >/dev/null 2>&1 || true; }

# Clear kind $1 from source $2. It calls blocks.py only when a row names
# them and isn't cleared, so a status line costs nothing while all is well.
block_clear() {
  [[ -f $FR/blocks.tsv ]] || return 0
  awk -F'\t' -v k="$1" -v s="$2" '$4 == k && $3 == s && $5 != "cleared" { f = 1 } END { exit !f }' "$FR/blocks.tsv" || return 0
  python3 "$HERE/blocks.py" clear "$ROOT" --kind "$1" --source "$2" >/dev/null 2>&1 || true
}

# Blocks for what the status line and the page call failed: the per-merge
# mutation run (mutinc.sh), and recon's mutation and slow runs. Those two
# are agents, so their retry asks the supervised session to start one again.
status_blocks() {
  local msg=''
  [[ ! -f $FR/logs/mutation/inc/broken ]] || msg=$(sed -n 's/^[0-9]* mutation: //p' "$FR/logs/mutation/inc/broken" | tail -n 1)
  # A failed preflight is the measure watch's (watch.py, testFramer-6w8.24).
  # It tries its repair first and raises its own block, so one cause shows
  # one block.
  if [[ -f $FR/logs/mutation/inc/broken && $msg != "preflight: "* ]]; then
    block_raise mutation "The per-merge mutation run failed: ${msg:-see .framer/logs/mutation/inc/broken}" --source mutinc \
      --retry "$(printf '%q ' bash "$HERE/../framer-recon/mutinc.sh" merge "$ROOT")"
  else
    block_clear mutation mutinc
  fi
  recon_block mutation-run recon-mutation mutation "The mutation run" framer-recon-mutation
  recon_block slow-run recon-slow slow "The slow run" framer-recon-slow
}

# recon_block KIND SOURCE LANE NAME AGENT: a block while recon/LANE.md says failed.
recon_block() {
  local why
  why=$(head -n 1 "$FR/recon/$3.md" 2>/dev/null || true)
  if [[ $why == "STATUS: failed"* ]]; then
    why=${why#STATUS: failed}
    why=${why# }
    block_raise "$1" "$4 failed: ${why:-no reason given}" --source "$2" \
      --retry "$(printf '%q ' bash "$HERE/framer.sh" session send "$4 failed. Start $5 again with ROOT=$ROOT and PHASE=before.")"
  else
    block_clear "$1" "$2"
  fi
}

cmd_block() {
  case ${1:-} in
    raise|clear|list) python3 "$HERE/blocks.py" "$1" "$ROOT" "${@:2}" ;;
    *) usage ;;
  esac
}

# --- The hand-back (testFramer-6w8.16) ---
# handback.sh runs their full suite in a fresh clone, which takes minutes,
# so the page's word and the steward start it as a job.
cmd_handback() {
  local d=$FR/handback
  case ${1:-run} in
    run) [[ $# -le 1 ]] || usage; bash "$HERE/handback.sh" "$ROOT" ;;
    start) [[ $# -eq 1 ]] || usage; cmd_job_start handback -- bash "$HERE/handback.sh" "$ROOT" ;;
    status)
      [[ $# -eq 1 ]] || usage
      if job_pid handback > /dev/null; then echo "handback: running, see .framer/logs/jobs/handback.log"
      elif [[ -s $d/result ]]; then echo "handback: $(head -n 1 "$d/result"), .framer/handback/SUMMARY.md"
      else echo "handback: never run"; fi ;;
    *) usage ;;
  esac
}

cmd_precheck() {
  mkdir -p "$FR/logs"
  bg precheck.log bash "$HERE/../framer-gate/precheck.sh" next "$ROOT"
  echo "precheck: started, log .framer/logs/precheck.log"
}

# Save this working repo as a checkpoint at a stage boundary (handoff
# 2026-12-06, section 9), so a later fix replays on this run's real state.
# It logs to .framer/logs/checkpoint.log and never fails the caller. The
# env is CHECKPOINT_ENV, default the working repo's name.
cmd_checkpoint() {
  [[ $# -eq 1 ]] || usage
  load_env
  local point=$1 env name t free d log=$FR/logs/checkpoint.log
  mkdir -p "$FR/logs"
  [[ ${CHECKPOINT_SAVE:-1} != 0 ]] || return 0
  env=${CHECKPOINT_ENV:-$(basename "$ROOT")}
  t=0
  [[ -z $BUILD_START ]] || t=$(minutes_since "$BUILD_START")
  ((t >= 0)) || t=0
  d=${CK_HOME:-$HOME/checkpoints}
  while [[ ! -d $d ]]; do d=$(dirname "$d"); done
  free=$(df -Pk "$d" 2>/dev/null | awk 'NR == 2 { print int($4 / 1048576) }') || true
  if (( ${free:-0} < ${CHECKPOINT_MIN_FREE_GB:-15} )); then
    echo "$(date +%T) checkpoint $point skipped: ${free:-unknown} GB free, under ${CHECKPOINT_MIN_FREE_GB:-15}" >> "$log"
    return 0
  fi
  name=$point
  [[ ! -e ${CK_HOME:-$HOME/checkpoints}/$env/$name ]] || name=$point-$(date +%H%M%S)
  echo "$(date +%T) checkpoint $point at T+$t" >> "$log"
  bash "$HERE/checkpoint.sh" save "$env" "$name" "$ROOT" --point "$point" --t "$t" \
    --note "saved live by the run in $(basename "$ROOT")" >> "$log" 2>&1 ||
    echo "$(date +%T) checkpoint $point failed, see above" >> "$log"
  return 0
}

# A batch (testFramer-0sf) passes all its beads at once, so its merges start
# one of each job, not one per bead. Eight Explore refreshes and remeasures
# at once would crowd the gate's kill checks out of memory.
cmd_post_merge() {
  [[ $# -ge 1 ]] || usage
  local id="$*" inc=$FR/logs/mutation/inc b
  mkdir -p "$FR/logs"
  for b in "$@"; do echo "$(date +%s) $b" >> "$FR/logs/post-merge.log"; done
  bg docs-render.out bash "$HERE/framer.sh" docs-render
  bg explore.log python3 "$HERE/explore.py" "$ROOT"
  # Every CHECKPOINT_EVERY merges, save merge-K-pending before that merge's
  # mutation job starts, in the same background chain.
  local k every
  load_env
  k=$(git -C "$ROOT" log main --first-parent --merges --format=%h 2>/dev/null | grep -c .)
  every=${CHECKPOINT_EVERY:-6}
  # A batch can step over a multiple of CHECKPOINT_EVERY, so it counts.
  if [[ $every =~ ^[1-9][0-9]*$ ]] && (( k > 0 && k / every > (k - $#) / every )); then
    k=$(( k / every * every ))
    # shellcheck disable=SC2016 # expanded by the inner bash
    bg mutinc.log bash -c 'bash "$1" checkpoint "merge-$2-pending"; exec bash "$3" merge "$4"' _ \
      "$HERE/framer.sh" "$k" "$HERE/../framer-recon/mutinc.sh" "$ROOT"
  else
    bg mutinc.log bash "$HERE/../framer-recon/mutinc.sh" merge "$ROOT"
  fi
  cmd_precheck >/dev/null
  # The measure watch (testFramer-6w8.24): seconds of git and file reads,
  # with each repair it starts a job of its own.
  bg watch.log python3 "$HERE/watch.py" check "$ROOT"
  echo "post-merge $id: the docs render, Explore refresh, mutinc.sh merge, the pre-check and the measure watch started in the background"
  # Re-probe the open probes the merged tests reach, so one bead can close
  # another's targets before wrap (testFramer-6ew.5).
  if [[ -s $FR/checked/results.json ]]; then
    if (( $# == 1 )); then
      bg writer-remeasure.log python3 "$HERE/writer.py" remeasure "$ROOT" "$id"
    else
      # shellcheck disable=SC2016 # expanded by the inner bash
      bg writer-remeasure.log bash -c 'w=$1 r=$2; shift 2; for b in "$@"; do python3 "$w" remeasure "$r" "$b"; done' _ "$HERE/writer.py" "$ROOT" "$@"
    fi
    echo "post-merge $id: writer.py remeasure started in the background"
  fi
  # The inc copy is built by framer-recon-mutation's PHASE inc-setup, once,
  # and again when mutinc.sh writes inc/broken after the setup started.
  if [[ $(head -n 1 "$FR/recon/mutation.md" 2>/dev/null) == "STATUS: done"* ]] &&
    { { [[ ! -f $inc/tool.env && ! -f $inc/setup.started ]]; } || [[ -f $inc/broken && $inc/broken -nt $inc/setup.started ]]; }; then
    mkdir -p "$inc"
    date +%s > "$inc/setup.started"
    echo "inc-setup: start framer-recon-mutation with ROOT=$ROOT and PHASE=inc-setup, in the background"
  fi
}

[[ $# -ge 1 ]] || usage
cmd=$1
shift
case $cmd in
  stage) cmd_stage ;;
  clock) cmd_clock ;;
  status) cmd_status "$@" ;;
  picks) cmd_picks ;;
  pick) cmd_pick "$@" ;;
  url) cmd_url ;;
  go) cmd_go ;;
  measures) cmd_measures "$@" ;;
  unplan) cmd_unplan ;;
  dispatch) cmd_dispatch ;;
  reserve) cmd_reserve ;;
  hold) cmd_hold "$@" ;;
  unhold) cmd_unhold ;;
  pull) cmd_pull "$@" ;;
  stop-at) cmd_stop_at "$@" ;;
  park) cmd_park ;;
  merge) cmd_merge "$@" ;;
  merge-batch) cmd_merge_batch "$@" ;;
  resume) cmd_resume ;;
  blocked) cmd_blocked ;;
  defer-rest) cmd_defer_rest ;;
  alarm)
    if [[ ${1:-} == stop ]]; then cmd_alarm_stop
    elif [[ $# -eq 0 ]]; then cmd_alarm
    else usage; fi ;;
  inbox) cmd_inbox "$@" ;;
  job) cmd_job "$@" ;;
  block) cmd_block "$@" ;;
  watch)
    case ${1:-check} in
      check|repair-all|list) [[ $# -le 1 || "$1 $2 $#" == "check --wrap 2" ]] || usage; python3 "$HERE/watch.py" "${1:-check}" "$ROOT" "${@:2}" ;;
      repair) [[ $# -eq 2 ]] || usage; python3 "$HERE/watch.py" repair "$ROOT" "$2" ;;
      *) usage ;;
    esac ;;
  session) bash "$HERE/session.sh" "$ROOT" "$@" ;;
  desk) cmd_desk "$@" ;;
  event) cmd_event "$@" ;;
  events) cmd_events "$@" ;;
  answer-check) cmd_answer_check "$@" ;;
  pulse)
    if [[ ${1:-} == stop ]]; then cmd_pulse_stop
    elif [[ $# -eq 0 ]]; then cmd_pulse
    else usage; fi ;;
  record) cmd_record "$@" ;;
  services) cmd_services "$@" ;;
  checkpoint) cmd_checkpoint "$@" ;;
  docs-stale) cmd_docs_stale "$@" ;;
  post-merge) cmd_post_merge "$@" ;;
  handback) cmd_handback "$@" ;;
  precheck) cmd_precheck ;;
  gate-wait) bash "$HERE/../framer-gate/precheck.sh" wait "$ROOT" "${1:-300}" ;;
  docs-check) cmd_docs_check "$@" ;;
  docs-render)
    if [[ ${1:-} == recon ]]; then
      [[ -f $FR/RECON.md ]] || grep -q '^STATUS: final' "$FR/report.md" 2>/dev/null ||
        { echo "framer.sh: report.md isn't final, so RECON.md waits" >&2; exit 1; }
      mkdir -p "$FR/logs"
      PYTHONDONTWRITEBYTECODE=1 flock -w 30 "$FR/logs/docs-render.lock" python3 "$HERE/docs-render.py" "$ROOT" recon
      echo "docs-render: RECON.md rendered. framer.sh prose todo RECON lists what's left"
    else cmd_docs_render; fi ;;
  docs-final) cmd_docs_final "$@" ;;
  docs-wait) cmd_docs_wait "$@" ;;
  facts) python3 "$HERE/facts.py" "$ROOT" "$@" ;;
  prose)
    (( $# >= 2 )) || usage
    sub=$1; shift
    python3 "$HERE/prose.py" "$sub" "$ROOT" "$@" ;;
  wrap-left) cmd_wrap_left ;;
  unclock) cmd_unclock ;;
  refill) cmd_refill ;;
  writer-refill) cmd_writer_refill "$@" ;;
  survivors) cmd_survivors ;;
  kill-check) cmd_kill_check "$@" ;;
  # The desk first, so the viewer's exit status is the command's.
  viewer) desk_pid >/dev/null || desk_start >/dev/null 2>&1 || true; bash "$(dirname "${BASH_SOURCE[0]}")/viewer.sh" start ;;
  export) (( $# == 1 || $# == 2 )) || usage; python3 "$HERE/export.py" export "$ROOT" "$1" ${2:+--repo "$2"} ;;
  propose)
    # No arguments reads the words from stdin, so an apostrophe in the why
    # needs no quoting.
    if (( $# == 0 )); then read -r -a words; set -- "${words[@]}"; fi
    (( $# >= 3 )) || usage
    python3 "$HERE/ask.py" file "$ROOT" "$@" ;;
  *) usage ;;
esac
