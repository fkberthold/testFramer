#!/usr/bin/env bats
# framer.sh session (testFramer-6w8.7): the orchestrator runs as a
# supervised claude -p stream-json session over a FIFO, so the page can
# restart it. A stand-in claude (tests/ask/stub-claude.py) records its
# arguments and each message, and answers each with a result line.

bats_require_minimum_version 1.5.0

setup() {
  SK="$BATS_TEST_DIRNAME"
  R="$BATS_TEST_TMPDIR/repo"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  git init -q -b main "$R"
  git -C "$R" commit -q --allow-empty -m first
  FRD="$R/.framer"
  L="$FRD/logs"
  mkdir -p "$L" "$R/sub"
  printf 'CHECK_STOP=75\nUNREAD_CAP=2\n' > "$FRD/run.env"
  export STUB_DIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB_DIR"
  export FRAMER_SESSION_CLAUDE="$SK/../../tests/ask/stub-claude.py"
  # The disk check stays quiet.
  export FRAMER_HEALTH_DISK_PCT=100
  PIDS=()
  cd "$R/sub" || return 1
}

teardown() {
  local p
  bash "$SK/framer.sh" session stop >/dev/null 2>&1 || true
  for p in "${PIDS[@]}" $(cat "$STUB_DIR/pid" 2>/dev/null); do kill "$p" 2>/dev/null || true; done
}

fr() { bash "$SK/framer.sh" "$@"; }

# Start a session and show why when it fails.
start_ok() {
  local out
  out=$(bash "$SK/framer.sh" session start "$@" 2>&1) || { echo "start failed: $out" >&2; return 1; }
}

# Wait up to 10 s for file $1 to hold a line matching $2.
wait_for() {
  local _
  for _ in $(seq 100); do
    grep -qE "$2" "$1" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

# Wait up to 10 s for pid $1 to end.
wait_gone() {
  local _
  for _ in $(seq 100); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done
  return 1
}

prompts() { tr '\036' '\n' < "$STUB_DIR/prompts" | grep -v '^$'; }

@test "start: with no mode given and none in run.env it says how, and starts nothing" {
  run fr session start
  [ "$status" -eq 2 ]
  [[ $output == *"say start early or start late"* ]]
  [ ! -e "$L/session.pid" ]
}

@test "start: runs claude -p over a FIFO in its own session from the root, and sends the late start skill" {
  export CLAUDECODE=1
  run fr session start late
  echo "$output"
  [ "$status" -eq 0 ]
  pid=$(cat "$L/session.pid")
  [ "$output" = "session: started, pid $pid, sent /framer-start-late" ]
  kill -0 "$pid"
  [ "$(ps -o sid= -p "$pid" | tr -d ' ')" = "$pid" ]
  [ "$(readlink "/proc/$pid/cwd")" = "$R" ]
  [ -p "$L/session.in" ]
  wait_for "$STUB_DIR/prompts" 'framer-start-late'
  [ "$(prompts)" = "/framer-start-late" ]
  for a in -p --dangerously-skip-permissions --input-format stream-json --output-format --verbose; do
    grep -qxF -- "$a" "$STUB_DIR/argv"
  done
  # A parent Claude session's marker doesn't reach it.
  ! grep -qx CLAUDECODE "$STUB_DIR/env"
  wait_for "$L/session.jsonl" '"type": "result"'
  head -1 "$L/session.jsonl" | grep -q '"subtype":"session-start"'
  grep -qP '\tsession\tstarted, pid '"$pid"', sent /framer-start-late$' "$FRD/events.tsv"
  # A second start finds it running and starts nothing.
  run fr session start late
  [ "$output" = "session: running, pid $pid" ]
  [ "$(grep -c . "$STUB_DIR/pid")" -eq 1 ]
}

@test "start: takes the mode from run.env, and passes unattended to the start skill" {
  echo MODE=early >> "$FRD/run.env"
  start_ok
  wait_for "$STUB_DIR/prompts" 'framer-start-early'
  [ "$(prompts)" = "/framer-start-early" ]
  fr session stop >/dev/null
  start_ok late unattended
  wait_for "$STUB_DIR/prompts" 'unattended'
  [ "$(prompts | tail -1)" = "/framer-start-late unattended" ]
}

@test "status: running with its turns, stopped when its pid is gone, and not running with no pid file" {
  run fr session status
  [ "$status" -eq 1 ]
  [ "$output" = "session: not running" ]
  start_ok late
  pid=$(cat "$L/session.pid")
  wait_for "$L/session.jsonl" '"type": "result"'
  run fr session status
  [ "$status" -eq 0 ]
  [[ $output == "session: running, pid $pid since "[0-2][0-9]:[0-5][0-9]", 1 turns done" ]]
  kill "$pid"
  wait_gone "$pid"
  run fr session status
  [ "$status" -eq 1 ]
  [ "$output" = "session: stopped, pid $pid is gone. framer.sh session restart brings it back at the stage it reached." ]
}

@test "stop: closes the FIFO so the session ends, and removes its pid files" {
  start_ok late
  pid=$(cat "$L/session.pid")
  hold=$(cat "$L/session.hold.pid")
  run fr session stop
  [ "$status" -eq 0 ]
  [ "$output" = "session: stopped, pid $pid" ]
  wait_gone "$pid"
  wait_gone "$hold"
  [ ! -e "$L/session.pid" ] && [ ! -e "$L/session.hold.pid" ]
  run fr session stop
  [ "$output" = "session: not running" ]
}

@test "stop: never kills a process the rig didn't start, whatever its pid file says" {
  python3 -c 'import time; time.sleep(300)' 3>&- &
  other=$!
  PIDS+=("$other")
  echo "$other" > "$L/session.pid"
  echo "$other" > "$L/session.hold.pid"
  run fr session stop
  [[ $output == *"pid $other isn't a session the rig started, so it's left alone"* ]]
  kill -0 "$other"
  [ ! -e "$L/session.pid" ] && [ ! -e "$L/session.hold.pid" ]
}

@test "send: one message goes in as a stream-json user line, and with no session it says nothing was sent" {
  run fr session send "hello there"
  [ "$status" -eq 1 ]
  [ "$output" = "session: not running, so nothing was sent" ]
  start_ok late
  run fr session send "The slow run failed. Start it again."
  [ "$status" -eq 0 ]
  [ "$output" = "session: sent The slow run failed. Start it again." ]
  wait_for "$STUB_DIR/prompts" 'slow run failed'
  [ "$(prompts | tail -1)" = "The slow run failed. Start it again." ]
}

@test "start: a claude that isn't on PATH fails with the reason and leaves no pid file" {
  FRAMER_SESSION_CLAUDE=no-such-claude-here run bash "$SK/framer.sh" session start late
  [ "$status" -eq 1 ]
  [[ $output == *"can't start no-such-claude-here, it isn't on PATH"* ]]
  [ ! -e "$L/session.pid" ]
}

# The acceptance: killing the session raises a block, and restart from the
# page brings it back with the resume message.
@test "restart: a killed session raises a block, and the page's restart starts a new one that resumes the run" {
  start_ok late
  pid=$(cat "$L/session.pid")
  wait_for "$STUB_DIR/prompts" 'framer-start-late'
  kill -9 "$pid"
  wait_gone "$pid"
  run python3 "$SK/health.py" check "$R"
  [ "$output" = "raised b1 session" ]
  run python3 "$SK/blocks.py" answer "$R" b1 restart
  echo "$output"
  new=$(cat "$L/session.pid")
  [ "$output" = "Restarted the session: started, pid $new, sent Resume the run." ]
  [ "$new" != "$pid" ]
  kill -0 "$new"
  wait_for "$STUB_DIR/prompts" 'Resume the run'
  [ "$(prompts | tail -1)" = "Resume the run." ]
  python3 "$SK/health.py" check "$R" >/dev/null
  [ "$(awk -F'\t' '$1 == "b1" { print $5 }' "$FRD/blocks.tsv")" = cleared ]
}

@test "restart: a running session stops first, so only one runs" {
  start_ok late
  old=$(cat "$L/session.pid")
  run fr session restart
  [ "$status" -eq 0 ]
  new=$(cat "$L/session.pid")
  [ "$output" = "session: started, pid $new, sent Resume the run." ]
  wait_gone "$old"
  kill -0 "$new"
}
