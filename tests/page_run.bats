#!/usr/bin/env bats
# Frank's page runs the run alone (rehearsal 1 run 8, F1, F2, F5, F9 and
# D2). A page answer starts the build clock as a typed one does, the inbox
# watcher survives a bad poll and never runs twice, a dead watcher is
# noticed, every needs-frank question reaches the page, the status line
# stays fresh through long wrap steps, and hold has a release.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  mkdir -p "$base/.claude/skills"
  cp -R "$root/skills/framer-run" "$root/skills/framer-gate" "$root/skills/framer-start-early" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$root/templates/framer/stakes.md" "$base/.framer/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  git -C "$base" add .claude .framer
  git -C "$base" commit -qm "install rig"
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base SKILLS="$root/skills"
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

# Every background helper a test starts stops here, on every path.
teardown() {
  local f
  for f in inbox alarm pulse desk; do
    [[ -f $W/.framer/logs/$f.pid ]] || continue
    kill "$(cat "$W/.framer/logs/$f.pid")" 2>/dev/null || true
  done
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }
ago() { echo $(( $(date +%s) - $1 * 60 - 20 )); }
envset() { echo "$1=$2" >> .framer/run.env; }
inline() { printf '%s\t2026-12-04T14:05:00\t%s\t%s\n' "$1" "$2" "$3" >> .framer/inbox.tsv; }

# Wait up to $2 tenths of a second for a file to hold a line matching $1's pattern.
wait_for() {
  local _
  for _ in $(seq "${3:-100}"); do
    grep -qE "$2" "$1" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

# Recon final with one open pick, in an early run whose clock hasn't started.
early_picks() {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e, e2e+api\nRec: e2e+api [claude]\nPick:\n' > .framer/picks.md
  envset MODE early
  envset RUN_START "$(ago 12)"
}

plan() {
  cat > .framer/plan.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: entry", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/run"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E", "labels": ["test", "layer:e2e"], "priority": 1, "description": "x\n\nFiles: harness/e2e/t.py"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"}]}
EOF
  bd create --graph .framer/plan.json >/dev/null </dev/null
}

# The build at T+$1, with Frank's go.
built() {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n' > .framer/picks.md
  envset BUILD_START "$(ago "$1")"
  plan
  envset PLAN_GO "$(date +%s)"
}

reserve_bead() {
  mkdir -p .framer/beads
  cat > .framer/beads/reserve.json <<'JSON'
{"nodes": [
 {"key": "r1", "id": "framer-api-refunds", "title": "API: refunds", "labels": ["reserve", "layer:api"], "priority": 2,
  "description": "x\n\nFiles: harness/api/r.py\nReserve: rank 1, estimate 10 min"}],
 "edges": [
  {"from_key": "r1", "to_id": "framer-run", "type": "parent-child"},
  {"from_key": "r1", "to_id": "framer-cap-entry", "type": "blocks"}]}
JSON
  bd create --graph .framer/beads/reserve.json >/dev/null </dev/null
}

# --- .137: a page answer starts the build clock ---

@test "clock: in an early run, the first page command starts the build clock once" {
  early_picks
  [ "$(fr stage)" = picks ]
  inline c1 pick:cut ok
  run timeout 20 env FRAMER_INBOX_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "inbox c1 pick:cut ok" ]
  [[ ${lines[1]} == "clock started at T+0 by page command c1" ]]
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 1 ]
  inline c2 - "cap 3"
  run timeout 20 env FRAMER_INBOX_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$output" = "inbox c2 - cap 3" ]
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 1 ]
}

@test "clock: a page command in a late run, or after the clock started, leaves BUILD_START alone" {
  early_picks
  envset BUILD_START "$(ago 3)"
  before=$(grep -c '^BUILD_START=' .framer/run.env)
  inline c1 pick:cut ok
  run timeout 20 env FRAMER_INBOX_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$output" = "inbox c1 pick:cut ok" ]
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq "$before" ]
  sed -i '/^MODE=/d; /^BUILD_START=/d' .framer/run.env
  envset MODE late
  inline c2 pick:cut ok
  run timeout 20 env FRAMER_INBOX_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$output" = "inbox c2 pick:cut ok" ]
  ! grep -q '^BUILD_START=' .framer/run.env
}

@test "clock: framer-run's page section and the early skill say a page command starts the clock" {
  grep -q 'In an early run the desk starts the build clock' "$SKILLS/framer-run/SKILL.md"
  grep -q 'the page counts as his first message' "$SKILLS/framer-start-early/SKILL.md"
  ! grep -rq 'Answering from the page does not start' "$SKILLS"
}

# --- .138: the watcher never goes deaf ---

@test "watcher: a failed poll doesn't kill it, and it sees the next line" {
  built 5
  inline c1 - go
  fr inbox wait >/dev/null
  chmod 000 .framer/inbox.tsv
  FRAMER_INBOX_POLL=0.2 timeout 30 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  local pid=$!
  sleep 1.5
  kill -0 "$pid"
  grep -q 'framer.sh inbox: poll failed' .framer/logs/inbox.err
  chmod 644 .framer/inbox.tsv
  inline c2 - "cap 3"
  wait "$pid"
  grep -qx 'inbox c2 - cap 3' "$BATS_TEST_TMPDIR/w.out"
}

@test "watcher: its open files and children stay flat over many polls" {
  built 5
  FRAMER_INBOX_POLL=0.05 timeout 60 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  local pid=$! first now kids i
  wait_for .framer/logs/inbox.pid . 50
  sleep 1
  first=$(ls "/proc/$pid/fd" | wc -l)
  for i in 1 2 3 4 5 6; do
    sleep 1
    now=$(ls "/proc/$pid/fd" | wc -l)
    kids=$(pgrep -P "$pid" | wc -l)
    echo "poll $i: fds $now (first $first), children $kids"
    [ "$now" -le "$first" ]
    [ "$kids" -le 2 ]
  done
  fr inbox stop >/dev/null
}

@test "watcher: two started at once leave one running, and a restart is idempotent" {
  built 5
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/a1.out" 2>&1 &
  local a1=$!
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/a2.out" 2>&1 &
  local a2=$!
  wait_for .framer/logs/inbox.pid . 50
  sleep 2
  alive=0
  for p in "$a1" "$a2"; do if kill -0 "$p" 2>/dev/null; then alive=$((alive + 1)); fi; done
  [ "$alive" -eq 1 ]
  kill -0 "$(cat .framer/logs/inbox.pid)"
  fr inbox stop >/dev/null
  wait "$a1" "$a2" || true
}

@test "watcher: with no desk or watcher running, the alarm prints an unseen page command within one poll" {
  built 5
  envset CHECK_STANDUP 50
  inline c1 - "cap 3"
  run timeout 20 env FRAMER_ALARM_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" alarm
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "inbox c1 - cap 3" ]
  [ "${lines[1]}" = "page deaf: no inbox watcher was running. Start framer.sh inbox wait." ]
  grep -qP '^c1\tseen\t' .framer/inbox-state.tsv
}

@test "watcher: the alarm leaves page commands to a running watcher" {
  built 5
  envset CHECK_STANDUP 50
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  wait_for .framer/logs/inbox.pid . 50
  sleep 0.5
  inline c1 - "cap 3"
  run timeout 4 env FRAMER_ALARM_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" alarm
  [ "$status" -eq 124 ]
  [[ $output != *"inbox c1"* ]]
  fr inbox stop >/dev/null
}

@test "watcher: status says page deaf when a page command waits with no watcher, and progress.json says so" {
  built 5
  fr status >/dev/null
  [ "$(jq -r .watcher .framer/progress.json)" = false ]
  inline c1 - "cap 3"
  run --separate-stderr fr status
  [[ $output == *", page deaf, 1 unseen" ]]
  [[ $stderr == *"no desk is running"* ]]
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  wait_for .framer/logs/inbox.pid . 50
  sleep 0.5
  fr inbox stop >/dev/null
  printf 'c1\tseen\t14:06:00\t\n' >> .framer/inbox-state.tsv
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/w.out" 2>&1 &
  wait_for .framer/logs/inbox.pid . 50
  sleep 0.5
  run --separate-stderr fr status
  [[ $output != *"page deaf"* ]]
  [ -z "$stderr" ]
  [ "$(jq -r .watcher .framer/progress.json)" = true ]
  fr inbox stop >/dev/null
}

# --- .141: every needs-frank question reaches the page ---

@test "questions: progress.json carries each needs-frank bead with its latest question" {
  built 20
  bd update framer-e2e --status blocked --add-label needs-frank \
    --append-notes "[claude] Which output is the oracle for media-move, the moved file or the log line?" >/dev/null </dev/null
  fr status >/dev/null
  run jq -c '.questions' .framer/progress.json
  [ "$output" = '[{"id":"framer-e2e","q":"[claude] Which output is the oracle for media-move, the moved file or the log line?"}]' ]
  bd update framer-e2e --status open --remove-label needs-frank >/dev/null </dev/null
  fr status >/dev/null
  [ "$(jq -c '.questions' .framer/progress.json)" = '[]' ]
}

@test "questions: framer-run answers a page answer or drop on a needs-frank bead" {
  sec=$(awk '/^## Frank.s page/ {on = 1; next} on && /^## / {exit} on' "$SKILLS/framer-run/SKILL.md")
  grep -q '`answer <words>`' <<<"$sec"
  grep -q 'unblock-frank' <<<"$sec"
  grep -q 'Offer one bead at a time' "$SKILLS/framer-gate/SKILL.md"
}

# --- .144: the status line stays fresh through long wrap steps ---

@test "pulse: rewrites the status line while it runs, keeps the last event, and stops on pulse stop" {
  built 80
  fr status "wrap: trace reruns done" >/dev/null
  FRAMER_PULSE_SECONDS=1 bash "$W/.claude/skills/framer-run/framer.sh" pulse > "$BATS_TEST_TMPDIR/p.out" 2>&1 &
  local pid=$! u1 u2
  wait_for .framer/logs/pulse.pid . 50
  u1=$(jq .updated .framer/progress.json)
  wait_for .framer/status 'still going' 50
  for _ in $(seq 100); do
    u2=$(jq .updated .framer/progress.json)
    (( u2 > u1 )) && break
    sleep 0.1
  done
  [ "$u2" -gt "$u1" ]
  grep -q 'wrap: trace reruns done, still going' .framer/status
  run fr pulse stop
  [[ $output == "pulse $pid stopped" ]]
  ! kill -0 "$pid" 2>/dev/null
  [ ! -e .framer/logs/pulse.pid ]
}

@test "pulse: names the mutation after-run's progress, and one pulse runs at a time" {
  built 80
  mkdir -p .framer/logs/mutation/after
  seq 10 | sed 's/^/m/' > .framer/logs/mutation/queue-after.txt
  seq 4 | sed 's/^/m/' > .framer/logs/mutation/after/ran.txt
  FRAMER_PULSE_SECONDS=1 bash "$W/.claude/skills/framer-run/framer.sh" pulse > "$BATS_TEST_TMPDIR/p1.out" 2>&1 &
  local p1=$!
  wait_for .framer/logs/pulse.pid . 50
  FRAMER_PULSE_SECONDS=1 bash "$W/.claude/skills/framer-run/framer.sh" pulse > "$BATS_TEST_TMPDIR/p2.out" 2>&1 &
  local p2=$!
  wait_for .framer/logs/pulse.pid "^$p2\$" 50
  wait_for .framer/status 'mutation after 4/10 run' 50
  sleep 0.5
  ! kill -0 "$p1" 2>/dev/null
  [ "$(cat .framer/logs/pulse.pid)" = "$p2" ]
  fr pulse stop >/dev/null
}

@test "pulse: ends itself once the stage is done" {
  built 80
  bd close framer-cap-entry framer-e2e --force --reason x >/dev/null </dev/null
  bd close framer-run --force --reason x >/dev/null </dev/null
  run timeout 20 env FRAMER_PULSE_SECONDS=1 bash "$W/.claude/skills/framer-run/framer.sh" pulse
  [ "$status" -eq 0 ]
  [ "$output" = "pulse off, stage done" ]
}

@test "pulse: framer-run's wrap starts it and done stops it" {
  wrap=$(awk '/^### wrap/ {on = 1; next} on && /^### / {exit} on' "$SKILLS/framer-run/SKILL.md")
  grep -q 'framer.sh pulse' <<<"$wrap"
  awk '/^### done/ {on = 1} on && /^## / {exit} on' "$SKILLS/framer-run/SKILL.md" | grep -q 'framer.sh pulse stop'
}

# --- .145: hold, hold survivors and resume ---

@test "hold: a held run with a reserve bead that fits stays in build, and resume pulls it" {
  built 10
  reserve_bead
  bd close framer-cap-entry framer-e2e --force --reason x >/dev/null </dev/null
  run fr hold
  [[ $output == "hold: no reserve bead is pulled from T+10 on."* ]]
  [ "$(fr stage)" = build ]
  [ -z "$(fr dispatch 2>/dev/null)" ]
  run fr status
  [[ $output == *"reserve 1 left, held" ]]
  run fr unhold
  [ "$output" = "resume: reserve pulls and survivor refills go again from T+10." ]
  [ "$(fr dispatch 2>/dev/null)" = framer-api-refunds ]
}

@test "hold: a held run goes to wrap once no reserve bead would fit" {
  built 10
  reserve_bead
  bd close framer-cap-entry framer-e2e --force --reason x >/dev/null </dev/null
  fr hold >/dev/null
  envset BUILD_START "$(ago 60)"
  [ "$(fr stage)" = wrap ]
}

@test "hold survivors: planned reserve beads still go, and the status says survivors held" {
  built 10
  reserve_bead
  bd close framer-cap-entry framer-e2e --force --reason x >/dev/null </dev/null
  run fr hold survivors
  [ "$output" = "hold survivors: no survivor bead is made or pulled from T+10 on. Planned reserve beads still go." ]
  grep -q '^SURVIVOR_HOLD=10$' .framer/run.env
  ! grep -q '^RESERVE_HOLD=' .framer/run.env
  run fr status
  [[ $output == *"reserve 1 left, survivors held" ]]
  [ "$(fr dispatch 2>/dev/null)" = framer-api-refunds ]
  run fr hold nonsense
  [ "$status" -eq 2 ]
}
