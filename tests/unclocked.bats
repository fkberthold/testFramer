#!/usr/bin/env bats
# The unclocked run (testFramer-1mq.2). setup_framer.sh --unclocked, or
# framer.sh unclock mid-run, appends skills/framer-run/unclocked.env to
# run.env. Every time-shaped key comes from that one file. No gate or value
# bar is in it. These tests check the switch, each value it sets, and the
# rig's clock logic at T+300.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" --unclocked > "$BATS_FILE_TMPDIR/setup.out" 2>&1
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base RIG=$root
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
  U="$RIG/skills/framer-run/unclocked.env"
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }
ago() { echo $(( $(date +%s) - $1 * 60 - 20 )); }
envset() { echo "$1=$2" >> .framer/run.env; }
# The value run.env gives a key, read the way every script reads it.
val() { bash -c '. .framer/run.env; printf "%s" "${!1}"' _ "$1"; }
# The value unclocked.env gives a key.
uval() { sed -n "s/^$1=//p" "$U" | tail -n 1; }

report() { printf 'STATUS: %s\nSTAND UP:     ok\n' "$1" > .framer/report.md; }
picks() { printf '## cut\nQ: which layers?\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n' > .framer/picks.md; }

# Recon final, picks made, the run epic and one test bead, and Frank's go.
built() {
  report "final 9/9 lanes 14:12"
  picks
  cat > .framer/plan.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E", "labels": ["test", "layer:e2e"], "priority": 1, "description": "x\n\nFiles: harness/e2e/t.py"},
  {"key": "r1", "id": "framer-api-refunds", "title": "API: refunds", "labels": ["reserve", "layer:api"], "priority": 2,
   "description": "x\n\nFiles: harness/api/r.py\nReserve: rank 1, estimate 60 min"}],
 "edges": [
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "r1", "to_key": "run", "type": "parent-child"}]}
EOF
  bd create --graph .framer/plan.json >/dev/null </dev/null
  envset BUILD_START "$(ago "$1")"
  envset PLAN_GO "$(date +%s)"
}

# --- the switch ---

@test "setup --unclocked: run.env ends with every key of unclocked.env, and the run says so" {
  grep -q '^unclock: unclocked\. CHECK_STOP T+360' "$BATS_FILE_TMPDIR/setup.out"
  [ "$(val CLOCK)" = unclocked ]
  grep -q '^# unclocked from skills/framer-run/unclocked.env$' .framer/run.env
  # run.env is run state, so the install's commit holds the clocked template.
  git diff --quiet HEAD -- .framer
  ! git show HEAD:.framer/run.env 2>/dev/null | grep -q '^CLOCK='
}

@test "setup without --unclocked keeps the 90-minute clock" {
  bash -c '. "$1"; [ -z "${CLOCK:-}" ] && [ "$CHECK_STOP" = 75 ] && [ "$MUTATION_BUDGET" = 10 ]' _ "$RIG/templates/framer/run.env"
}

@test "setup --unclocked: the option goes before, between or after the paths" {
  source "$RIG/lib/args.sh"
  parse_setup_args --unclocked w s
  [ "$UNCLOCKED" = 1 ] && [ "${SETUP_PATHS[*]}" = "w s" ]
  parse_setup_args w --unclocked s --go early
  [ "$UNCLOCKED" = 1 ] && [ "$GO_MODE" = early ]
  parse_setup_args w s
  [ -z "$UNCLOCKED" ]
  run bash "$RIG/setup_framer.sh" --help
  [[ $output == *"--unclocked"* ]]
}

@test "unclock: each key of unclocked.env is the value run.env gives" {
  local k n=0
  while IFS='=' read -r k _; do
    [ "$(val "$k")" = "$(uval "$k")" ] || { echo "$k: run.env $(val "$k"), unclocked.env $(uval "$k")"; return 1; }
    n=$((n + 1))
  done < <(grep -E '^[A-Z_][A-Z0-9_]*=' "$U")
  [ "$n" -ge 20 ]
}

@test "unclock: runs once, and a line appended after it still wins" {
  local before
  before=$(wc -l < .framer/run.env)
  run fr unclock
  [ "$status" -eq 0 ]
  [ "$output" = "unclock: already unclocked, CHECK_STOP T+360" ]
  [ "$(wc -l < .framer/run.env)" -eq "$before" ]
  envset CHECK_STOP 420
  [ "$(val CHECK_STOP)" = 420 ]
}

@test "unclock mid-run: a clocked run at T+40 turns unclocked from then on" {
  cp "$RIG/templates/framer/run.env" .framer/run.env
  envset BUILD_START "$(ago 40)"
  run fr unclock
  [ "$status" -eq 0 ]
  [[ $output =~ ^unclock:\ unclocked\ at\ T\+4[01]\.\ CHECK_STOP\ T\+360,\ wrap\ done\ by\ T\+600,\ mutation\ budget\ 240\ min,\ scope\ all$ ]]
  grep -qE '^# unclocked at T\+4[01] from' .framer/run.env
  [ "$(val MUTATION_AFTER_BUDGET)" = 120 ]
}

# Each value fits the others: the stops nest, and nothing cuts a step the
# step after it needs.
@test "unclocked.env: the values agree with each other" {
  bash -c '
    . "$1"
    (( CHECK_STANDUP < CHECK_FIXTURES && CHECK_FIXTURES < CHECK_E2E && CHECK_E2E < CHECK_API && CHECK_API < CHECK_STOP ))
    # The build and wrap fit in BUILD_MINUTES, which the slow rerun and the after phase read.
    (( BUILD_MINUTES >= CHECK_STOP + WRAP_MINUTES ))
    # Wrap holds the after run with its lock waits, the trace floor and the docs pass.
    (( MUTATION_AFTER_BUDGET * 60 + 2 * MUTATION_WRAP_LOCK_WAIT + WRAP_DOCS_SECONDS + 60 + 3 * 30 <= WRAP_MINUTES * 60 ))
    # The pulse outlasts wrap.
    (( FRAMER_PULSE_CAP >= WRAP_MINUTES * 60 ))
    # The gate runs kill-check in a Bash call, which stops at 600 s.
    (( KILL_CHECK_SECONDS < 600 ))
    (( MUTATION_BUDGET <= MUTATION_MINUTES ))
    [[ $MUTATION_SCOPE == all ]]
  ' _ "$U"
}

@test "unclocked.env: no gate or value bar, so only time changes" {
  local k
  for k in UNREAD_CAP WORKER_CAP LINE_BUDGET MATURE_LINE MATURE_RISK SLOW_TEST_SECONDS ISSUE_CALLS GATE_MINUTES WRAP_BUFFER \
    CHECKPOINT_EVERY CHECKPOINT_MIN_FREE_GB TRACE_KILL_MIN TRACE_RERUNS TRACE_MUTANT_SECONDS SURVIVOR_QUEUE SURVIVOR_READS; do
    ! grep -q "^$k=" "$U" || { echo "$k is in unclocked.env"; return 1; }
  done
}

# --- the clock at large values ---

@test "T+300 of 360: stage is build, dispatch claims, merge goes through" {
  built 300
  [ "$(fr stage)" = build ]
  run fr dispatch
  [ "$output" = framer-e2e ]
  run fr clock
  [[ $output =~ ^T\+30[01]\ unread ]]
  # The status page shows the stop at 360.
  fr status x >/dev/null
  [ "$(jq .stop .framer/progress.json)" = 360 ]
}

@test "T+300 of 360: a 60-minute reserve bead doesn't fit, and its reason gives the minutes left" {
  built 300
  bd close framer-e2e --force --reason x >/dev/null </dev/null
  run fr reserve
  [[ $output == *"1 framer-api-refunds in reserve, estimate 60 min"* ]]
  fr dispatch >/dev/null
  [ "$(bd show framer-api-refunds --json </dev/null | jq -r '.[0].status')" = open ]
  bd show framer-api-refunds --json </dev/null | jq -r '.[0].metadata.reserve_skip' | grep -qE '^at T\+30[01] it needed 60 \+ 5 gate \+ 3 buffer = 68 min, (59|60) left before the build.s stop$'
}

@test "T+200 of 360: the same reserve bead is pulled" {
  built 200
  bd close framer-e2e --force --reason x >/dev/null </dev/null
  [ "$(fr dispatch 2>/dev/null)" = framer-api-refunds ]
}

@test "merge at T+360 refuses, as at the 75-minute stop" {
  built 361
  run fr merge framer-e2e bead/framer-e2e
  [ "$status" -eq 3 ]
  [[ $output == "not merged, stop reached at T+36"[12]", CHECK_STOP T+360. framer-e2e is deferred, its worktree kept." ]]
}

@test "alarm: wakes at the T+240 checkpoint" {
  built 1
  envset BUILD_START $(( $(date +%s) - 240 * 60 + 5 ))
  run timeout 120 env FRAMER_ALARM_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" alarm
  [ "$status" -eq 0 ]
  [ "$output" = "T+240 checkpoint api (guess T+240)" ]
}

@test "wrap-left at T+300: done by T+600, about 300 minutes left" {
  envset BUILD_START "$(ago 300)"
  run fr wrap-left
  [[ $output =~ ^wrap:\ ([0-9]+)\ s\ left,\ done\ by\ T\+600$ ]]
  (( BASH_REMATCH[1] > 17900 && BASH_REMATCH[1] <= 18000 ))
}

@test "docs-wait at T+300: the budget asked for holds, not the wrap deadline" {
  mkdir -p .framer/logs
  envset BUILD_START "$(ago 300)"
  run fr docs-wait 2
  [ "$output" = "docs-wait: budget of 2 s reached" ]
}

# The pulse stopped after an hour whatever run.env said, so an unclocked
# wrap's status line went stale (testFramer-1mq.2).
@test "pulse: run.env's FRAMER_PULSE_CAP sets its cap" {
  envset FRAMER_PULSE_CAP 1
  run timeout 60 env -u FRAMER_PULSE_CAP FRAMER_PULSE_SECONDS=1 bash "$W/.claude/skills/framer-run/framer.sh" pulse
  [ "$status" -eq 0 ]
  [ "$output" = "pulse stopped after 1 s" ]
}

@test "trace wrap at T+300: covers gets its unclocked cap, not 180 s" {
  envset BUILD_START "$(ago 300)"
  run bash "$W/.claude/skills/framer-run/trace.sh" wrap "$W"
  [[ $output == *"trace wrap: "*"s for trace, after 1860s kept for the docs pass"* ]]
  [[ $output == *"trace wrap: covers budget 3600s"* ]]
  run bash "$W/.claude/skills/framer-run/trace.sh" wrap "$W" --left 18000
  [[ $output == *"trace wrap: 16140s for trace, after 1860s kept for the docs pass"* ]]
  [[ $output == *"trace wrap: covers budget 3600s"* ]]
}

@test "slow rerun at wrap: fits under BUILD_MINUTES at T+300" {
  mkdir -p .framer/recon
  printf 'SLOW: tests/test_big.py::test_frontier | 900.0s | passed\n' > .framer/recon/tests.md
  envset BUILD_START "$(ago 300)"
  run bash "$W/.claude/skills/framer-recon/slow-run.sh" budget "$W"
  [ "$status" -eq 0 ]
  [[ $output == "RUN: 1 slow test, about 900s, "*"s left" ]]
}

# The mutation lane's STOP line, run as the agent runs it.
mutation_stop() {
  sed -n '/^stop=\$(( \${RUN_START:-\$S0}/p' "$RIG/agents/framer-recon-mutation.md" | head -n 1
}

@test "recon mutation STOP: 240 minutes before the build, capped at T+30 once it starts" {
  local line now
  line=$(mutation_stop)
  [ -n "$line" ]
  now=$(date +%s)
  envset RUN_START "$now"
  run bash -c ". .framer/run.env; S0=''; $line"
  [[ $output == "STOP=$(( now + 240 * 60 )) "* ]]
  envset BUILD_START "$now"
  run bash -c ". .framer/run.env; S0=''; $line"
  [[ $output == "STOP=$(( now + 30 * 60 )) "* ]]
}

@test "mutbatch: a 300-minute budget ends 300 minutes on, before a later stop" {
  local q=$BATS_TEST_TMPDIR/q d=$BATS_TEST_TMPDIR/mb t0 far want
  printf 'm%s\tsut/a.py\n' 1 2 3 > "$q"
  t0=$(date +%s)
  far=$(( t0 + 1000 * 60 ))
  run bash "$RIG/skills/framer-recon/mutbatch.sh" "$q" "$far" "$d" --budget 300 -- true
  [ "$status" -eq 0 ]
  [ "$(grep -c . "$d/ran.txt")" -eq 3 ]
  want=$(date -d "@$(( t0 + 300 * 60 ))" +%T)
  grep -q "ends $want\$" "$d/batches.txt" || grep -q "ends $(date -d "@$(( t0 + 300 * 60 + 1 ))" +%T)\$" "$d/batches.txt"
  grep -qE '^batch 1: 3 mutants in [0-9]+ s, .*, exit 0, 179[0-9]{2} s left' "$d/batches.txt"
}
