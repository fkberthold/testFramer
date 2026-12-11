#!/usr/bin/env bats
# The desk (testFramer-6w8.1): a plain process that reads the page's
# commands from inbox.tsv and routes each one, so they're handled while the
# orchestrator is busy (testFramer-own.255). One desk per run. It takes each
# line once, across restarts, and the old inbox watcher never takes one it
# routed.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  load "$BATS_TEST_DIRNAME/../../tests/helpers"
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  mkdir -p "$base/.claude/skills"
  cp -R "$root/skills/framer-run" "$root/skills/framer-gate" "$root/skills/framer-plan" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$root/templates/framer/stakes.md" "$base/.framer/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  # Both measures have values, so the full stop (testFramer-6ew.5) stays off.
  mkdir -p "$base/.framer/gain" "$base/.framer/checked"
  printf '#id\tfile\tline\tstatus\tmutation\nm.x_f__mutmut_1\tsut/m.py\t2\tkilled\tx\n' > "$base/.framer/gain/mutants-before.tsv"
  printf '{"totals": {"after": {"all": {"checked": 3, "unchecked": 1}}}}\n' > "$base/.framer/checked/checked.json"
  git -C "$base" add .claude .framer
  git -C "$base" commit -qm "install rig"
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
  D="$W/.claude/skills/framer-run"
  export FRAMER_DESK_POLL=0.2
}

# Every desk, watcher and alarm a test starts stops here, on every path.
teardown() {
  local d root args
  root=$(realpath "$BATS_TEST_TMPDIR")
  for d in /proc/[0-9]*; do
    { args=$(tr '\0' ' ' < "$d/cmdline"); } 2>/dev/null || continue
    case $args in
      *'desk.py run'*|*'framer.sh inbox wait'*|*'framer.sh events wait'*|*'framer.sh alarm'*) ;;
      *) continue ;;
    esac
    if [[ $(readlink "$d/cwd" 2>/dev/null) == "$root"/* || $args == *"$root/"* ]]; then
      kill "${d#/proc/}" 2>/dev/null || true
    fi
  done
}

fr() { bash "$D/framer.sh" "$@"; }
ago() { echo $(( $(date +%s) - $1 * 60 - 20 )); }
envset() { echo "$1=$2" >> .framer/run.env; }
# at <n>: T at n minutes again, right before the step a test times, since
# bd calls on a loaded machine can cross a minute (testFramer-own.176).
at() { envset BUILD_START "$(ago "$1")"; }
inline() { printf '%s\t2026-12-12T13:05:00\t%s\t%s\n' "$1" "$2" "$3" >> .framer/inbox.tsv; }

# The last state inbox-state.tsv holds for an id, or nothing.
state_of() { awk -F'\t' -v id="$1" '$1 == id { s = $2 } END { print s }' .framer/inbox-state.tsv 2>/dev/null; }
reply_of() { awk -F'\t' -v id="$1" '$1 == id && $2 == "done" { r = $4 } END { print r }' .framer/inbox-state.tsv 2>/dev/null; }
states_of() { awk -F'\t' -v id="$1" '$1 == id { print $2 }' .framer/inbox-state.tsv 2>/dev/null | paste -sd' '; }

# wait_state <id> <regex> [tenths]: wait for the id's last state to match.
wait_state() {
  local _
  for _ in $(seq "${3:-150}"); do
    [[ $(state_of "$1") =~ ^($2)$ ]] && return 0
    sleep 0.1
  done
  echo "state of $1 is '$(state_of "$1")', wanted $2" >&2
  return 1
}

# wait_for <file> <regex> [tenths]
wait_for() {
  local _
  for _ in $(seq "${3:-150}"); do
    grep -qE "$2" "$1" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

# pid_file <file>: waits up to 15 s for a pid file that names a live process.
pid_file() {
  local p _
  for _ in $(seq 150); do
    p=$(cat "$1" 2>/dev/null) && [[ -n $p ]] && kill -0 "$p" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

gone() { local _; for _ in $(seq 100); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done; return 1; }

desk_count() {
  local d n=0 root
  root=$(realpath "$W")
  for d in /proc/[0-9]*; do
    tr '\0' ' ' < "$d/cmdline" 2>/dev/null | grep -qF "desk.py run $root" && n=$((n + 1))
  done
  echo "$n"
}

route() { python3 "$D/desk.py" route "$W" "$@"; }

# Recon final with one open pick, the build not started.
picks_open() {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e, e2e+api\nRec: e2e+api [claude]\nPick:\n\n## isolation\nQ: shared?\nOptions: shared, per-worktree\nRec: shared [claude]\nPick:\n' > .framer/picks.md
  envset MODE late
}

plan() {
  cat > .framer/plan.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: entry", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/run"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E", "labels": ["test", "layer:e2e"], "priority": 1, "description": "x\n\nFiles: harness/e2e/t.py"},
  {"key": "api", "id": "framer-api-orders", "title": "API orders", "labels": ["test", "layer:api"], "priority": 2, "description": "x\n\nFiles: harness/api/t.py"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "api", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"}]}
EOF
  bd create --graph .framer/plan.json >/dev/null </dev/null
}

# The build at T+$1, with the user's go.
built() {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n' > .framer/picks.md
  envset BUILD_START "$(ago "$1")"
  plan
  envset PLAN_GO "$(date +%s)"
}

# A stub for a file the desk shells out to: it logs its arguments to
# logs/<name>.args and prints $2.
stub() {
  cat > "$D/$1" <<EOF
import os, sys
with open(os.path.join(sys.argv[2], ".framer", "logs", "$1.args"), "a") as f:
    f.write(" ".join(sys.argv[1:]) + "\n")
print("$2")
EOF
}

# --- the process ---

@test "desk start: one detached desk per run, start again keeps it, status names it, stop ends it" {
  run fr desk status
  [ "$status" -eq 1 ]
  [ "$output" = "desk not running" ]
  run fr desk start
  [ "$status" -eq 0 ]
  [[ $output == "desk "*" started, log .framer/logs/desk.log" ]]
  pid_file .framer/logs/desk.pid
  pid=$(cat .framer/logs/desk.pid)
  # Its own session, so it outlives the shell and the agent that started it.
  [ "$(ps -o sid= -p "$pid" | tr -d ' ')" = "$pid" ]
  run fr desk start
  [ "$output" = "desk $pid running" ]
  [ "$(desk_count)" -eq 1 ]
  wait_for .framer/logs/desk.beat . 50 || [ -f .framer/logs/desk.beat ]
  run fr desk status
  [ "$status" -eq 0 ]
  [[ $output == "desk $pid running, last poll "*" s ago, 0 page commands read" ]]
  run fr desk stop
  [ "$output" = "desk $pid stopped" ]
  gone "$pid"
  [ ! -e .framer/logs/desk.pid ]
  run fr desk stop
  [ "$output" = "no desk running" ]
}

@test "desk start: two at once leave one desk" {
  fr desk start > "$BATS_TEST_TMPDIR/a.out" &
  fr desk start > "$BATS_TEST_TMPDIR/b.out" &
  wait
  pid_file .framer/logs/desk.pid
  sleep 0.5
  [ "$(desk_count)" -eq 1 ]
  cat "$BATS_TEST_TMPDIR/a.out" "$BATS_TEST_TMPDIR/b.out" | grep -c started | grep -qx 1
}

@test "desk: a desk whose pid file names another process ends, and so does one whose run is gone" {
  fr desk start >/dev/null
  pid_file .framer/logs/desk.pid
  pid=$(cat .framer/logs/desk.pid)
  # Even when the change lands before the desk's first poll.
  echo 1 > .framer/logs/desk.pid
  gone "$pid"
  # One started by hand over a dead pid writes its own.
  echo 999999 > .framer/logs/desk.pid
  setsid python3 "$D/desk.py" run "$W" >/dev/null 2>&1 < /dev/null 3>&- &
  pid=$!
  wait_for .framer/logs/desk.pid "^$pid\$" 50
  kill "$pid"
  gone "$pid"
  rm .framer/logs/desk.pid
  fr desk start >/dev/null
  pid_file .framer/logs/desk.pid
  pid=$(cat .framer/logs/desk.pid)
  mv .framer .framer-gone
  gone "$pid"
  [ ! -e .framer ]
}

@test "desk: a pick written while no agent runs is routed within 3 s at the default poll, and taken once" {
  picks_open
  unset FRAMER_DESK_POLL
  fr desk start >/dev/null
  pid_file .framer/logs/desk.pid
  wait_for .framer/logs/desk.beat . 50
  inline c1 pick:cut e2e
  wait_state c1 'apply|done' 30
  wait_state c1 done
  grep -qx 'Pick: e2e \[frank\]' .framer/picks.md
  [ "$(reply_of c1)" = "Recorded e2e for cut." ]
  [ "$(states_of c1)" = "apply done" ]
}

@test "desk: ok and rec record the pick's Rec option" {
  picks_open
  fr desk start >/dev/null
  inline c1 pick:cut ok
  inline c2 pick:isolation rec
  wait_state c2 done
  [ "$(state_of c1)" = done ]
  grep -qx 'Pick: e2e+api \[frank\]' .framer/picks.md
  grep -qx 'Pick: shared \[frank\]' .framer/picks.md
  [ "$(reply_of c1)" = "Recorded e2e+api for cut." ]
}

@test "desk: a pick with no open block gets a reply that says so, and nothing else changes" {
  picks_open
  cp .framer/picks.md "$BATS_TEST_TMPDIR/picks.before"
  fr desk start >/dev/null
  inline c1 pick:nosuch e2e
  wait_state c1 done
  [[ $(reply_of c1) == "Not recorded: "*"no pick named nosuch"* ]]
  cmp .framer/picks.md "$BATS_TEST_TMPDIR/picks.before"
}

@test "desk: a restart takes no line twice, and reads on from where it stopped" {
  picks_open
  fr desk start >/dev/null
  inline c1 pick:cut e2e
  wait_state c1 done
  fr desk stop >/dev/null
  [ "$(cat .framer/logs/desk.offset)" = 1 ]
  # The pick's line changed by hand: a second take would write it back.
  sed -i 's/^Pick: e2e \[frank\]$/Pick: by hand/' .framer/picks.md
  inline c2 pick:isolation shared
  fr desk start >/dev/null
  wait_state c2 done
  [ "$(states_of c1)" = "apply done" ]
  grep -qx 'Pick: by hand' .framer/picks.md
  grep -qx 'Pick: shared \[frank\]' .framer/picks.md
  # With the offset lost, the states still keep each line to one take.
  fr desk stop >/dev/null
  rm .framer/logs/desk.offset
  inline c3 - "cap 3"
  fr desk start >/dev/null
  wait_state c3 'queued|apply|done'
  [ "$(states_of c1)" = "apply done" ]
  [ "$(states_of c2)" = "apply done" ]
}

@test "desk: a line it was applying when it died gets a reply that says so, never a second apply" {
  picks_open
  inline c1 pick:cut e2e
  printf 'c1\tapply\t13:05:01\t\n' >> .framer/inbox-state.tsv
  fr desk start >/dev/null
  wait_state c1 done
  [[ $(reply_of c1) == *"may not have taken effect"* ]]
  grep -qx 'Pick:' .framer/picks.md
}

@test "desk: a line the old watcher took is left to it, and inbox open never offers a line the desk routed" {
  built 5
  inline c1 - "cap 3"
  printf 'c1\tseen\t13:05:01\t\n' >> .framer/inbox-state.tsv
  inline c2 - "read framer-e2e"
  fr desk start >/dev/null
  wait_state c2 queued
  [ "$(states_of c1)" = seen ]
  run fr inbox open
  [ "$output" = "inbox c1 - cap 3" ]
}

@test "inbox wait: a line the desk took first is never printed" {
  built 5
  inline c1 - "read framer-e2e"
  printf 'c1\tqueued\t13:05:01\t\n' >> .framer/inbox-state.tsv
  run timeout 3 env FRAMER_INBOX_POLL=0.2 bash "$D/framer.sh" inbox wait
  [ "$status" -eq 124 ]
  [[ $output != *"inbox c1"* ]]
}

# --- routes ---

@test "route: picks, the mechanical words and refusals apply, judgment goes to the steward or the orchestrator" {
  built 5
  bd update framer-api-orders --status blocked --add-label needs-frank --append-notes "[claude] which oracle?" >/dev/null </dev/null
  bd close framer-cap-entry --force --reason x >/dev/null </dev/null
  bd update framer-e2e --status in_progress --add-label awaiting-read >/dev/null </dev/null
  mkdir -p .framer/logs
  date +%s > .framer/logs/gate-framer-e2e.start
  [ "$(route pick:cut e2e)" = "apply pick" ]
  [ "$(route pick:fail-test_x deselect)" = "apply pick" ]
  [ "$(route pick:fail-test_x fix)" = queued ]
  [ "$(route bead:framer-api-orders answer the log line)" = "apply answer" ]
  [ "$(route bead:framer-api-orders drop no oracle)" = "apply drop-blocked" ]
  [ "$(route bead:framer-e2e answer the log line)" = "apply noquestion" ]
  for w in go hold "hold survivors" resume "cap 3" "extend 10" "propose test m.x_f__mutmut_1 why" "stop at T+40" handback; do
    [ "$(route - "$w")" = "apply ${w%% *}" ]
  done
  # Gate words on the bead under read go to the orchestrator. On any other
  # bead, or none, the refusal is the reply.
  [ "$(route bead:framer-e2e accept)" = queued ]
  [ "$(route bead:framer-e2e rework flaky)" = queued ]
  [ "$(route bead:framer-e2e drop out of scope)" = queued ]
  [ "$(route bead:framer-api-orders accept)" = "apply say-back" ]
  [ "$(route - accept)" = "apply say-back" ]
  for w in "read framer-e2e" done "clock started 13:05" "pull framer-cap-x" dictate ok; do
    [ "$(route - "$w")" = queued ]
  done
  # With no steward installed, edit and a merged bead's rework stay the
  # orchestrator's, as they were, and say has no one to take it. The rig
  # ships both files now, so take them out of this copy first.
  rm -f "$D/steward.py" "$D/blocks.py"
  [ "$(route - "edit fewer e2e")" = queued ]
  [ "$(route bead:framer-cap-entry rework framer-cap-entry flaky)" = queued ]
  [ "$(route - "say hand it back")" = "apply missing" ]
  [ "$(route - "block b1 retry")" = "apply missing" ]
  stub steward.py ok
  stub blocks.py ok
  [ "$(route - "edit fewer e2e")" = steward ]
  [ "$(route bead:framer-cap-entry rework framer-cap-entry flaky)" = steward ]
  [ "$(route - "say hand it back")" = steward ]
  [ "$(route - "block b1 retry")" = "apply block" ]
}

@test "desk: say goes to steward.py submit with the inbox id, target and words, and its state says so" {
  built 5
  stub steward.py "taken"
  fr desk start >/dev/null
  inline c1 - "say hand the tests back as a branch"
  wait_state c1 steward
  wait_for .framer/logs/steward.py.args 'submit'
  [ "$(cat .framer/logs/steward.py.args)" = "submit $W c1 - say hand the tests back as a branch" ]
}

@test "desk: without a steward, say gets a reply that it isn't installed" {
  built 5
  rm -f "$D/steward.py"
  fr desk start >/dev/null
  inline c1 - "say hand the tests back"
  wait_state c1 done
  [ "$(reply_of c1)" = "Nothing done: the steward isn't installed in this run, so no one takes typed words." ]
}

@test "desk: health.py check runs every FRAMER_DESK_HEALTH seconds when it exists" {
  built 5
  stub health.py ok
  FRAMER_DESK_HEALTH=1 fr desk start >/dev/null
  wait_for .framer/logs/health.py.args "check $W" 100
  for _ in $(seq 100); do (( $(grep -c . .framer/logs/health.py.args) >= 2 )) && break; sleep 0.1; done
  (( $(grep -c . .framer/logs/health.py.args) >= 2 ))
}

# --- who starts it ---

@test "viewer: framer.sh viewer starts the desk when it's down" {
  FRAMER_DOCS_PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  export FRAMER_DOCS_PORT
  run fr viewer
  bash "$D/viewer.sh" stop
  [ "$status" -eq 0 ]
  [[ $output == "http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/" ]]
  pid_file .framer/logs/desk.pid
}

@test "alarm: a dead desk starts again within one poll, and a run that never had one gets none" {
  built 5
  envset CHECK_STANDUP 50
  run timeout 4 env FRAMER_ALARM_POLL=1 bash "$D/framer.sh" alarm
  [ "$status" -eq 124 ]
  [ ! -e .framer/logs/desk.pid ]
  fr desk start >/dev/null
  pid_file .framer/logs/desk.pid
  pid=$(cat .framer/logs/desk.pid)
  kill "$pid"
  gone "$pid"
  FRAMER_ALARM_POLL=1 timeout 30 bash "$D/framer.sh" alarm > "$BATS_TEST_TMPDIR/alarm.out" 2>&1 &
  local a=$!
  for _ in $(seq 100); do
    p=$(cat .framer/logs/desk.pid 2>/dev/null) && [[ $p != "$pid" ]] && kill -0 "$p" 2>/dev/null && break
    sleep 0.1
  done
  [[ $p != "$pid" ]]
  kill -0 "$p"
  kill "$a"
}

@test "status: a page command with no desk or watcher says page deaf, and a running desk counts as the watcher" {
  built 5
  fr status >/dev/null
  [ "$(jq -r .watcher .framer/progress.json)" = false ]
  inline c1 - "read framer-e2e"
  run --separate-stderr fr status
  [[ $output == *", page deaf, 1 unseen" ]]
  [[ $stderr == *"no desk is running"*"framer.sh desk start"* ]]
  fr desk start >/dev/null
  wait_state c1 queued
  run --separate-stderr fr status
  [[ $output != *"page deaf"* ]]
  [ -z "$stderr" ]
  [ "$(jq -r .watcher .framer/progress.json)" = true ]
}

# --- the mechanical words (testFramer-6w8.2) ---

@test "desk: answer on a needs-frank bead unblocks it with the user's words, and drop defers it" {
  built 20
  bd update framer-api-orders --status blocked --add-label needs-frank --append-notes "[claude] which oracle?" >/dev/null </dev/null
  bd update framer-e2e --status blocked --add-label needs-frank --append-notes "[claude] which page?" >/dev/null </dev/null
  fr desk start >/dev/null
  inline c1 bead:framer-api-orders "answer the log line, it's what users read"
  inline c2 bead:framer-e2e "drop out of scope"
  wait_state c2 done
  [ "$(state_of c1)" = done ]
  run bd show framer-api-orders --json
  [ "$(jq -r '.[0].status' <<<"$output")" = open ]
  [ "$(jq -r '.[0].labels // [] | index("needs-frank")' <<<"$output")" = null ]
  [[ $(jq -r '.[0].notes' <<<"$output") == *"[frank] the log line, it's what users read"* ]]
  run bd show framer-e2e --json
  [ "$(jq -r '.[0].status' <<<"$output")" = deferred ]
  [[ $(jq -r '.[0].notes' <<<"$output") == *"[frank] dropped: out of scope"* ]]
  [ "$(reply_of c1)" = "Answered framer-api-orders. It goes back into the build." ]
  [ "$(reply_of c2)" = "Dropped framer-e2e. It won't run, and its work so far is kept." ]
}

@test "desk: answer on a bead with no open question changes nothing and says so" {
  built 20
  fr desk start >/dev/null
  inline c1 bead:framer-e2e "answer the log line"
  wait_state c1 done
  [ "$(reply_of c1)" = "Nothing done: framer-e2e has no open question now. It's open." ]
  [[ $(bd show framer-e2e --json </dev/null | jq -r '.[0].notes // ""') != *"log line"* ]]
}

@test "desk: go approves the plan and records it, and a second go changes nothing" {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n' > .framer/picks.md
  envset BUILD_START "$(ago 3)"
  plan
  [ "$(fr stage)" = approve ]
  fr desk start >/dev/null
  inline c1 - go
  wait_state c1 done
  [ "$(grep -c '^PLAN_GO=' .framer/run.env)" -eq 1 ]
  [ "$(git -C "$W" log -1 --format=%s)" = "framer: record approve" ]
  [ "$(reply_of c1)" = "Plan approved. Workers start at the run's next step." ]
  # The desk refreshed the status, so the page's bar shows the build.
  wait_for .framer/progress.json '"stage":"build"' 100
  inline c2 - go
  wait_state c2 done
  [ "$(grep -c '^PLAN_GO=' .framer/run.env)" -eq 1 ]
  [ "$(reply_of c2)" = "The plan was approved already. Nothing changed." ]
}

@test "desk: go is refused while the measures stop the run, and the reply says why" {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n' > .framer/picks.md
  envset BUILD_START "$(ago 3)"
  plan
  rm .framer/checked/checked.json
  fr desk start >/dev/null
  inline c1 - go
  wait_state c1 done
  ! grep -q '^PLAN_GO=' .framer/run.env
  [[ $(reply_of c1) == "Not approved: STOP: checked decisions measured no probe"* ]]
}

@test "desk: hold, hold survivors and resume append their keys and say what they did" {
  built 10
  at 10
  fr desk start >/dev/null
  inline c1 - hold
  inline c2 - "hold survivors"
  inline c3 - resume
  wait_state c3 done
  run grep -E '^(RESERVE|SURVIVOR)_HOLD=' .framer/run.env
  [ "${lines[0]}" = RESERVE_HOLD=10 ]
  [ "${lines[1]}" = SURVIVOR_HOLD=10 ]
  [ "${lines[2]}" = RESERVE_HOLD= ]
  [ "${lines[3]}" = SURVIVOR_HOLD= ]
  [ "$(reply_of c1)" = "No reserve bead is pulled from T+10 on. pull <bead-id> still pulls the one named." ]
  [ "$(reply_of c3)" = "Reserve pulls and survivor refills go again from T+10." ]
}

@test "desk: cap and extend append one line each to run.env" {
  built 10
  fr desk start >/dev/null
  inline c1 - "cap 4"
  inline c2 - "extend 15"
  wait_state c2 done
  [ "$(tail -n 2 .framer/run.env)" = "$(printf 'UNREAD_CAP=4\nCHECK_STOP=90')" ]
  [ "$(reply_of c1)" = "The unread cap is 4 now." ]
  [ "$(reply_of c2)" = "The build's stop moved 15 minutes later, to T+90." ]
}

@test "desk: propose files through framer.sh propose, and its line is the reply" {
  built 10
  cat > "$D/ask.py" <<'EOF'
import sys
print("filed framer-cap-ask for " + " ".join(sys.argv[3:]))
EOF
  fr desk start >/dev/null
  inline c1 - "propose drop tests/test_x.py::test_y it's a duplicate"
  wait_state c1 done
  [ "$(reply_of c1)" = "filed framer-cap-ask for drop tests/test_x.py::test_y it's a duplicate" ]
}

@test "desk: a gate word on a bead that isn't under read, or on none, gets the refusal as its reply" {
  built 10
  bd update framer-e2e --status in_progress --add-label awaiting-read >/dev/null </dev/null
  mkdir -p .framer/logs
  date +%s > .framer/logs/gate-framer-e2e.start
  fr desk start >/dev/null
  inline c1 bead:framer-api-orders accept
  inline c2 - accept
  inline c3 bead:framer-e2e accept
  wait_state c3 queued
  wait_state c2 done
  [ "$(reply_of c1)" = "refused: framer-api-orders isn't under read, framer-e2e is. Nothing done. Read framer-e2e and answer again." ]
  [[ $(reply_of c2) == "refused: the answer names no bead. framer-e2e is under read."* ]]
}

@test "desk: block goes to blocks.py answer with the block id, the command id and words, and its line is the reply" {
  built 10
  stub blocks.py "Retrying the mutation run."
  fr desk start >/dev/null
  inline c1 - "block b3 retry"
  wait_state c1 done
  [ "$(cat .framer/logs/blocks.py.args)" = "answer $W b3 --inbox c1 retry" ]
  [ "$(reply_of c1)" = "Retrying the mutation run." ]
}

@test "desk: without blocks.py, a block answer gets a reply that it isn't installed" {
  built 10
  rm -f "$D/blocks.py"
  fr desk start >/dev/null
  inline c1 - "block b3 retry"
  wait_state c1 done
  [ "$(reply_of c1)" = "Nothing done: answering blocks isn't installed in this run." ]
}

# --- stop at T+N (testFramer-vs7) ---

@test "stop-at: a later stop keeps the build taking work until T+N, then merge refuses, and BUILD_START never moves" {
  built 10
  at 10
  starts=$(grep -c '^BUILD_START=' .framer/run.env)
  start=$(sed -n 's/^BUILD_START=//p' .framer/run.env | tail -n 1)
  run fr stop-at 40
  [ "$status" -eq 0 ]
  [ "$output" = "stop: the build takes new work until T+40, then the run wraps. A bead still being written then doesn't merge." ]
  [ "$(tail -n 1 .framer/run.env)" = CHECK_STOP=40 ]
  ! grep -q '^WORKER_CAP=0$' .framer/run.env
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq "$starts" ]
  [ "$(sed -n 's/^BUILD_START=//p' .framer/run.env | tail -n 1)" = "$start" ]
  [ "$(fr stage)" = build ]
  # Past T+40 the stage is wrap and a merge is refused.
  envset BUILD_START "$(ago 41)"
  [ "$(fr stage)" = wrap ]
  run fr merge framer-e2e bead/framer-e2e
  [ "$status" -eq 3 ]
  [[ $output == "not merged, stop reached at T+41, CHECK_STOP T+40."* ]]
}

@test "stop-at: now and a minute already past stop now, one past the stop changes nothing, and before the build it's refused" {
  built 10
  at 10
  run fr stop-at now
  [ "$output" = "stop: the build stops now, at T+10. Nothing new starts, and nothing more merges." ]
  [ "$(sed -n 's/^CHECK_STOP=//p' .framer/run.env | tail -n 1)" = 10 ]
  [ "$(fr stage)" = wrap ]
  run fr stop-at 5
  [ "$output" = "stop: T+5 has passed, so the build stops now, at T+10. Nothing new starts, and nothing more merges." ]
  envset CHECK_STOP 75
  before=$(wc -l < .framer/run.env)
  run fr stop-at 80
  [ "$status" -eq 0 ]
  [ "$output" = "stop: the build already stops at T+75, before T+80. Nothing changed. extend <minutes> moves the stop later." ]
  [ "$(wc -l < .framer/run.env)" -eq "$before" ]
  run fr stop-at soon
  [ "$status" -eq 2 ]
  sed -i '/^BUILD_START=/d' .framer/run.env
  run --separate-stderr fr stop-at 40
  [ "$status" -eq 1 ]
  [[ $stderr == *"the build hasn't started, so there's no build to stop"* ]]
}

@test "desk: stop at T+N from the page applies stop-at and replies" {
  built 10
  at 10
  fr desk start >/dev/null
  inline c1 - "stop at T+40"
  wait_state c1 done
  [ "$(tail -n 1 .framer/run.env)" = CHECK_STOP=40 ]
  [ "$(reply_of c1)" = "The build takes new work until T+40, then the run wraps. A bead still being written then doesn't merge." ]
}

@test "viewer-serve: takes stop now and stop at T+N, and refuses any other stop" {
  run python3 - "$D/viewer-serve.py" <<'PY'
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("vs", sys.argv[1])
vs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vs)
for cmd in ("stop now", "stop at T+40", "stop at T+195"):
    print(vs.check(json.dumps({"cmd": cmd})))
for cmd in ("stop", "stop at 40", "stop at T+40 now", "stop at T+4000", "stop later"):
    try:
        vs.check(json.dumps({"cmd": cmd}))
        print("took " + cmd)
    except ValueError as e:
        print("refused: " + str(e))
PY
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "('-', 'stop now')" ]
  [ "${lines[1]}" = "('-', 'stop at T+40')" ]
  [ "${lines[2]}" = "('-', 'stop at T+195')" ]
  for i in 3 4 5 6 7; do [ "${lines[$i]}" = "refused: stop takes other arguments" ]; done
}

# --- the hand-back (testFramer-6w8.16) ---

@test "desk: handback starts the hand-back job and replies, and a second while it runs says so" {
  # A stand-in handback.sh that runs until its stop file appears.
  printf '%s\n' 'while [ ! -f "$1/.framer/logs/hb.stop" ]; do sleep 0.1; done' > "$D/handback.sh"
  fr desk start >/dev/null
  inline c1 - handback
  wait_state c1 done
  [ "$(reply_of c1)" = "Hand-back started. The page shows it when it's done." ]
  grep -q '/framer-run/handback.sh$' .framer/logs/jobs/handback.cmd
  grep -qP '\tapplied\tc1 handback: Hand-back started' .framer/events.tsv
  inline c2 - handback
  wait_state c2 done
  [ "$(reply_of c2)" = "A hand-back is running already. The page shows it when it's done." ]
  touch .framer/logs/hb.stop
  fr job wait handback 30
}

# --- events (testFramer-6w8.3) ---

@test "event: appends the time, a fresh id, the kind and the text, one line each" {
  run fr event applied "c1 go: Plan approved."
  [ "$output" = "event e1" ]
  run fr event block-raised "$(printf 'mutation run\tdied\nat T+30')"
  [ "$output" = "event e2" ]
  run awk -F'\t' '{ print NF " " $2 " " $3 " " $4 }' .framer/events.tsv
  [ "${lines[0]}" = "4 e1 applied c1 go: Plan approved." ]
  [ "${lines[1]}" = "4 e2 block-raised mutation run died at T+30" ]
  cut -f1 .framer/events.tsv | grep -qxE '[0-9]{10}'
  run fr event Bad text
  [ "$status" -eq 2 ]
  run fr event applied
  [ "$status" -eq 2 ]
}

@test "events wait: prints each new event as event ID KIND TEXT, marks them seen, and the next wait sees only newer ones" {
  built 5
  fr event applied "c1 hold: held" >/dev/null
  fr event queued "inbox c2 - read framer-e2e" >/dev/null
  run timeout 20 env FRAMER_EVENTS_POLL=0.2 FRAMER_DESK_AUTOSTART=0 bash "$D/framer.sh" events wait
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "event e1 applied c1 hold: held" ]
  [ "${lines[1]}" = "event e2 queued inbox c2 - read framer-e2e" ]
  [ "${#lines[@]}" -eq 2 ]
  FRAMER_EVENTS_POLL=0.2 FRAMER_DESK_AUTOSTART=0 timeout 20 bash "$D/framer.sh" events wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  local w=$!
  pid_file .framer/logs/events.pid
  sleep 0.5
  kill -0 "$w"
  fr event steward "c3 say hi: with the steward" >/dev/null
  wait "$w"
  [ "$(cat "$BATS_TEST_TMPDIR/w.out")" = "event e3 steward c3 say hi: with the steward" ]
}

@test "events wait: a second watcher replaces the first, events stop ends it, and it's off at done" {
  built 5
  FRAMER_EVENTS_POLL=37 FRAMER_DESK_AUTOSTART=0 bash "$D/framer.sh" events wait > "$BATS_TEST_TMPDIR/a1.out" 2>&1 &
  local a1=$!
  pid_file .framer/logs/events.pid
  FRAMER_EVENTS_POLL=37 FRAMER_DESK_AUTOSTART=0 bash "$D/framer.sh" events wait > "$BATS_TEST_TMPDIR/a2.out" 2>&1 &
  local a2=$!
  wait_for .framer/logs/events.pid "^$a2\$" 100
  gone "$a1"
  run fr events stop
  [ "$output" = "events watcher $a2 stopped" ]
  gone "$a2"
  run fr events stop
  [ "$output" = "no events watcher running" ]
  bd close framer-cap-entry framer-e2e framer-api-orders --force --reason x >/dev/null </dev/null
  bd close framer-run --force --reason x >/dev/null </dev/null
  run timeout 20 env FRAMER_EVENTS_POLL=0.2 FRAMER_DESK_AUTOSTART=0 bash "$D/framer.sh" events wait
  [ "$output" = "events off, stage done" ]
}

@test "events wait: wakes on a go the desk applied while no agent ran" {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n' > .framer/picks.md
  envset BUILD_START "$(ago 3)"
  plan
  FRAMER_EVENTS_POLL=0.2 timeout 60 bash "$D/framer.sh" events wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  local w=$!
  # The watcher starts the desk when it's down.
  pid_file .framer/logs/desk.pid
  inline c1 - go
  wait "$w"
  [ "$(cat "$BATS_TEST_TMPDIR/w.out")" = "event e1 applied c1 go: Plan approved. Workers start at the run's next step." ]
  grep -q '^PLAN_GO=' .framer/run.env
}

@test "desk: a line for the orchestrator becomes a queued event carrying the inbox line, and events open lists it until it's done" {
  built 5
  fr desk start >/dev/null
  inline c1 - "read framer-e2e"
  inline c2 - hold
  # The reply goes first, so the page hears at once, then the event.
  wait_for .framer/events.tsv 'applied.c2 hold' 150
  [ "$(state_of c1)" = queued ]
  run awk -F'\t' '{ print $3 " " $4 }' .framer/events.tsv
  [ "${lines[0]}" = "queued inbox c1 - read framer-e2e" ]
  [[ ${lines[1]} == "applied c2 hold: No reserve bead is pulled from T+"* ]]
  run fr events open
  [ "$output" = "event e1 queued inbox c1 - read framer-e2e" ]
  fr inbox done c1 "Showed framer-e2e." >/dev/null
  run fr events open
  [ -z "$output" ]
}

@test "desk: say logs a steward event, and an early run's first page command starts the clock once, logged too" {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e, e2e+api\nRec: e2e+api [claude]\nPick:\n' > .framer/picks.md
  envset MODE early
  envset RUN_START "$(ago 12)"
  stub steward.py ok
  fr desk start >/dev/null
  inline c1 - "say what's the plan"
  wait_state c1 steward
  inline c2 pick:cut ok
  wait_for .framer/events.tsv 'applied.c2 pick' 150
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 1 ]
  run awk -F'\t' '{ print $3 " " $4 }' .framer/events.tsv
  [ "${lines[0]}" = "applied c1 clock started at T+0 by page command c1" ]
  [ "${lines[1]}" = "steward c1 say what's the plan: with the steward" ]
  [ "${lines[2]}" = "applied c2 pick:cut ok: Recorded e2e+api for cut." ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "desk: a queued line whose event the last desk never wrote gets one at restart, and one it wrote gets no second" {
  built 5
  inline c1 - "read framer-e2e"
  inline c2 - "read framer-api-orders"
  printf 'c1\tqueued\t13:05:01\t\nc2\tqueued\t13:05:02\t\n' >> .framer/inbox-state.tsv
  fr event queued "inbox c2 - read framer-api-orders" >/dev/null
  fr desk start >/dev/null
  wait_for .framer/events.tsv 'inbox c1 ' 100
  sleep 0.5
  run awk -F'\t' '{ print $3 " " $4 }' .framer/events.tsv
  [ "${lines[0]}" = "queued inbox c2 - read framer-api-orders" ]
  [ "${lines[1]}" = "queued inbox c1 - read framer-e2e" ]
  [ "${#lines[@]}" -eq 2 ]
}

# --- the page's reply states (testFramer-6w8.3, testFramer-own.255) ---

@test "commands.js: each command shows Done, With the steward since, or Saved with the run's step, and no page text names the terminal, an alarm or the inbox" {
  js=$BATS_TEST_DIRNAME/../../templates/framer/viewer/commands.js
  grep -q '"Done: "' "$js"
  grep -q '"With the steward since "' "$js"
  grep -q '"Saved. The run is busy with "' "$js"
  grep -q '", and takes this when that finishes."' "$js"
  # The step comes from progress.json, which the page already reads.
  grep -q 'str(prog.step, 20)' "$js"
  run python3 - "$js" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
# Code with its comments gone, then every string literal with a space in it:
# those are the sentences the page shows.
code = re.sub(r"(?m)^\s*//.*$", "", src)
for s in re.findall(r'"((?:[^"\\]|\\.)*)"', code):
    if " " in s and re.search(r"(?i)terminal|alarm|inbox|watching|watcher|session", s):
        print(s)
PY
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "commands.js: the Say bar offers stop at T+N and stop now" {
  js=$BATS_TEST_DIRNAME/../../templates/framer/viewer/commands.js
  grep -q '\["stop at", "T+minutes"\]' "$js"
  grep -q '\["stop now", ""\]' "$js"
}
