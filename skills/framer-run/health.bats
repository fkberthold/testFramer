#!/usr/bin/env bats
# health.py check (testFramer-6w8.6): the desk runs it every 30 s, and each
# check raises its own kind of block while its cause holds and clears it
# once the cause is gone. Pids, logs, beads and the disk are faked here.

bats_require_minimum_version 1.5.0

setup() {
  SK="$BATS_TEST_DIRNAME"
  R="$BATS_TEST_TMPDIR/repo"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  git init -q -b main "$R"
  git -C "$R" commit -q --allow-empty -m first
  FRD="$R/.framer"
  L="$FRD/logs"
  mkdir -p "$L/jobs" "$R/.beads"
  B="$FRD/blocks.tsv"
  # A stand-in bd: needs-frank.json and claimed.json answer the two lists,
  # and a file named fail makes every call fail.
  export STUB_BD="$BATS_TEST_TMPDIR/bd"
  mkdir -p "$STUB_BD/bin"
  cat > "$STUB_BD/bin/bd" <<'EOF'
#!/usr/bin/env bash
[[ -f $STUB_BD/fail ]] && exit 1
case " $* " in
  *needs-frank*) cat "$STUB_BD/needs-frank.json" 2>/dev/null || echo '[]' ;;
  *" in_progress "*) cat "$STUB_BD/claimed.json" 2>/dev/null || echo '[]' ;;
  *) echo '[]' ;;
esac
EOF
  chmod +x "$STUB_BD/bin/bd"
  PATH="$STUB_BD/bin:$PATH"
  # The disk check stays quiet unless a test asks for it.
  export FRAMER_HEALTH_DISK_PCT=100
  PIDS=()
  cd "$R" || return 1
}

teardown() {
  local p
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
}

hc() { python3 "$SK/health.py" check "$R"; }
open_rows() { awk -F'\t' '$5 == "open" { print $4 " " $3 " " $6 " " $7 }' "$B" 2>/dev/null; }
state_of() { awk -F'\t' -v k="$1" -v s="$2" '$4 == k && $3 == s { st = $5 } END { print st }' "$B"; }

# A pid that has ended.
dead_pid() { bash -c 'echo $$'; }

# A live process with the arguments given on its command line.
live() {
  python3 -c 'import time; time.sleep(300)' "$@" 3>&- &
  PIDS+=($!)
  echo $!
}

@test "check: with nothing wrong it raises nothing and prints nothing" {
  run hc
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -z "$(open_rows)" ]
}

@test "session: a dead session pid raises a restart block, a live one clears it, and no pid file raises none" {
  dead_pid > "$L/session.pid"
  run hc
  [ "$status" -eq 0 ]
  [[ $output == "raised b1 session" ]]
  [[ "$(open_rows)" == "session session restart,skip The run's session stopped (pid "*"). Restart brings it back at the stage it reached." ]]
  # A second check changes nothing and says nothing.
  run hc
  [ -z "$output" ]
  live -p --input-format stream-json > "$L/session.pid"
  run hc
  [ "$output" = "cleared b1" ]
  [ "$(state_of session session)" = cleared ]
  rm "$L/session.pid"
  run hc
  [ -z "$output" ]
}

@test "session: a live pid that isn't a stream-json session counts as stopped, once it's past starting" {
  live -p --input-format text > "$L/session.pid"
  # For 15 s it may be session.sh's shell on its way to claude.
  run hc
  [ -z "$output" ]
  touch -d '-1 min' "$L/session.pid"
  hc >/dev/null
  [ "$(state_of session session)" = open ]
}

@test "api: a rate limit, overload or auth error in the session log raises a block, and a later good turn clears it" {
  printf '%s\n' '{"type":"system","subtype":"init"}' \
    '{"type":"user","message":{"content":[{"type":"tool_result","content":"429 rate limit in the SUT log"}]}}' \
    '{"type":"result","subtype":"success","is_error":false,"result":"turn one"}' > "$L/session.jsonl"
  run hc
  [ -z "$output" ]
  echo '{"type":"result","subtype":"success","is_error":true,"result":"API Error: 429 {\"type\":\"error\",\"error\":{\"type\":\"rate_limit_error\"}}"}' >> "$L/session.jsonl"
  hc >/dev/null
  [[ "$(open_rows)" == "api-error session-log restart,skip The run's session hit a rate limit: API Error: 429"* ]]
  echo '{"type":"result","subtype":"success","is_error":false,"result":"back"}' >> "$L/session.jsonl"
  hc >/dev/null
  [ "$(state_of api-error session-log)" = cleared ]
  echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Invalid API key. Please run /login"}]},"error":"authentication_failed"}' >> "$L/session.jsonl"
  hc >/dev/null
  [[ "$(open_rows)" == "api-error session-log restart,skip The run's session hit an auth error: "* ]]
  echo '{"type":"result","is_error":true,"result":"API Error: 529 {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\",\"message\":\"Overloaded\"}}"}' >> "$L/session.jsonl"
  hc >/dev/null
  [[ "$(open_rows)" == "api-error session-log restart,skip The run's session hit an overload: "* ]]
  # A new session starts its own part of the log, so the old error clears.
  echo '{"type":"framer","subtype":"session-start","pid":1}' >> "$L/session.jsonl"
  hc >/dev/null
  [ -z "$(open_rows)" ]
}

@test "stale: no status for 10 min in the build raises a block, and a fresh one or another stage clears it" {
  printf '{"step": "build", "updated": %d}\n' "$(( $(date +%s) - 11 * 60 ))" > "$FRD/progress.json"
  hc >/dev/null
  [ "$(open_rows)" = "stale-status status restart,skip No status update for 11 min during the build. The session may be stuck. Restart resumes it." ]
  printf '{"step": "build", "updated": %d}\n' "$(date +%s)" > "$FRD/progress.json"
  hc >/dev/null
  [ "$(state_of stale-status status)" = cleared ]
  printf '{"step": "wrap", "updated": %d}\n' "$(( $(date +%s) - 40 * 60 ))" > "$FRD/progress.json"
  run hc
  [ -z "$output" ]
  # The threshold comes from the environment.
  printf '{"step": "build", "updated": %d}\n' "$(( $(date +%s) - 3 * 60 ))" > "$FRD/progress.json"
  FRAMER_HEALTH_STALE_MIN=2 hc >/dev/null
  [ "$(state_of stale-status status)" = open ]
}

@test "jobs: a job pid that's dead with no exit code raises a retry block, and an exit code, a stop or a live job doesn't" {
  dead_pid > "$L/jobs/mutwrap.pid"
  run hc
  [ "$output" = "raised b1 dead-job" ]
  [ "$(open_rows)" = "dead-job job:mutwrap retry,skip The background job mutwrap stopped with no result. Retry runs it again." ]
  grep -q 'framer.sh job start mutwrap --again' "$L/blocks/b1.retry"
  echo 0 > "$L/jobs/mutwrap.rc"
  hc >/dev/null
  [ "$(state_of dead-job job:mutwrap)" = cleared ]
  # Stopped on purpose by the user.
  dead_pid > "$L/jobs/trace.pid"
  : > "$L/jobs/trace.stopped"
  # Alive, with the wrapper's exact rig-job field on its command line.
  bash -c 'sleep 300; :' rig-job:slow 3>&- &
  PIDS+=($!)
  echo $! > "$L/jobs/slow.pid"
  run hc
  [ -z "$output" ]
  # Alive without the exact field: the pid was reused, so the job is dead.
  bash -c 'sleep 300; :' rig-job:reused-not 3>&- &
  PIDS+=($!)
  echo $! > "$L/jobs/reused.pid"
  hc >/dev/null
  [ "$(state_of dead-job job:reused)" = open ]
  # A job whose files went away clears too.
  rm "$L/jobs/reused.pid"
  hc >/dev/null
  [ "$(state_of dead-job job:reused)" = cleared ]
}

@test "jobs: measures --run's checked decisions run that died with no new result raises a block that retries it" {
  mkdir -p "$FRD/checked"
  dead_pid > "$FRD/checked/run.pid"
  date +%s > "$FRD/checked/run.started"
  hc >/dev/null
  [ "$(open_rows)" = "dead-job measures-run retry,skip The checked decisions run stopped with no result. Retry runs it again." ]
  grep -q 'framer.sh measures --run' "$L/blocks/b1.retry"
  sleep 1
  echo '{}' > "$FRD/checked/checked.json"
  hc >/dev/null
  [ "$(state_of dead-job measures-run)" = cleared ]
}

@test "workers: a claimed bead whose worktree hasn't changed in 20 min raises a block, and a new file clears it" {
  W="$FRD/wt/framer-api-orders"
  git init -q -b main "$W"
  echo x > "$W/a.txt"
  git -C "$W" add a.txt
  GIT_COMMITTER_DATE="$(date -d '-30 min' -R)" git -C "$W" commit -q -m old
  touch -d '-30 min' "$W" "$W/a.txt"
  echo '[{"id": "framer-api-orders", "status": "in_progress", "labels": ["test"]}, {"id": "framer-unit-total", "status": "in_progress", "labels": ["test", "awaiting-read"]}]' > "$STUB_BD/claimed.json"
  hc >/dev/null
  [[ "$(open_rows)" == "silent-worker worker:framer-api-orders skip The worker on framer-api-orders hasn't changed a file in 3"?" min." ]]
  echo y > "$W/new_test.py"
  hc >/dev/null
  [ "$(state_of silent-worker worker:framer-api-orders)" = cleared ]
  # Unclaimed, it clears too.
  touch -d '-30 min' "$W" "$W/new_test.py"
  hc >/dev/null
  [ "$(state_of silent-worker worker:framer-api-orders)" = open ]
  echo '[]' > "$STUB_BD/claimed.json"
  hc >/dev/null
  [ "$(state_of silent-worker worker:framer-api-orders)" = cleared ]
}

@test "disk: over the threshold raises a block, under it clears" {
  FRAMER_HEALTH_DISK_PCT=0 hc >/dev/null
  [[ "$(open_rows)" == "disk-full disk skip The disk holding the run is "*"% full, "*" GB free." ]]
  hc >/dev/null
  [ "$(state_of disk-full disk)" = cleared ]
}

@test "needs-frank: each needs-frank bead shows as a block with its question, answered by answer or drop, and clears when answered" {
  echo '[{"id": "framer-unit-total", "status": "blocked", "labels": ["needs-frank", "test"], "notes": "worker note\n\nWhich total is right, gross or net?\n"}, {"id": "framer-api-orders", "status": "closed", "labels": ["needs-frank"], "notes": "old"}]' > "$STUB_BD/needs-frank.json"
  hc >/dev/null
  [ "$(open_rows)" = "needs-frank bead:framer-unit-total answer,drop framer-unit-total asks: Which total is right, gross or net?" ]
  # bd failing says nothing about the beads, so the block stays.
  : > "$STUB_BD/fail"
  hc >/dev/null
  [ "$(state_of needs-frank bead:framer-unit-total)" = open ]
  rm "$STUB_BD/fail"
  echo '[]' > "$STUB_BD/needs-frank.json"
  hc >/dev/null
  [ "$(state_of needs-frank bead:framer-unit-total)" = cleared ]
}

# Smoke run cc-smoke-1 asked "not reached before writing stopped at T+50" as
# a question, from a bead wrap had deferred with its label left on
# (testFramer-6w8.23). The desk answers only a blocked bead's question.
@test "needs-frank: only a blocked bead asks, so a deferred one's block clears" {
  echo '[{"id": "framer-unit-total", "status": "blocked", "labels": ["needs-frank"], "notes": "Which total?"}]' > "$STUB_BD/needs-frank.json"
  hc >/dev/null
  [ "$(state_of needs-frank bead:framer-unit-total)" = open ]
  echo '[{"id": "framer-unit-total", "status": "deferred", "labels": ["needs-frank"], "notes": "Which total?\n[claude] not reached before writing stopped at T+50"},
    {"id": "framer-cap-runner", "status": "open", "labels": ["needs-frank", "capability"], "notes": "[claude] not reached before writing stopped at T+50"}]' > "$STUB_BD/needs-frank.json"
  run hc
  [ "$output" = "cleared b1" ]
  [ -z "$(open_rows)" ]
}

@test "check: with no beads database the bead checks are skipped, and the rest still run" {
  rmdir "$R/.beads"
  : > "$STUB_BD/fail"
  dead_pid > "$L/session.pid"
  run hc
  [ "$status" -eq 0 ]
  [ "$output" = "raised b1 session" ]
}
