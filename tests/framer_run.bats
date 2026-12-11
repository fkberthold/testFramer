#!/usr/bin/env bats
# framer-run's helper script and the shell snippets in the framer-run and
# entry skills, run against a working repo built by setup_framer.sh. Stage
# tests build each state from real files and beads, the way a killed session
# leaves them, and check that the sequencer resumes at the right stage.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  # Stand in for setup's install step (bead .7) until it lands.
  mkdir -p "$base/.claude/skills"
  cp -R "$root/skills/framer-run" "$root/skills/framer-gate" "$root/skills/framer-start-early" "$root/skills/framer-start-late" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$root/templates/framer/stakes.md" "$base/.framer/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  # Both measures have values, so the full stop (testFramer-6ew.5) stays off.
  mkdir -p "$base/.framer/gain" "$base/.framer/checked"
  printf '#id\tfile\tline\tstatus\tmutation\nm.x_f__mutmut_1\tsut/m.py\t2\tkilled\tx\n' > "$base/.framer/gain/mutants-before.tsv"
  printf '{"totals": {"after": {"all": {"checked": 3, "unchecked": 1}}}}\n' > "$base/.framer/checked/checked.json"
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

# A watcher a test starts stops here, on every path. One left by a failed
# "second watcher replaces the first" ran on after the suite, since it has
# no timeout and polls for an hour (testFramer-own.156).
teardown() {
  local d root args
  root=$(realpath "$BATS_TEST_TMPDIR")
  for d in /proc/[0-9]*; do
    { args=$(tr '\0' ' ' < "$d/cmdline"); } 2>/dev/null || continue
    [[ $args == *'framer.sh inbox wait'* ]] || continue
    if [[ $(readlink "$d/cwd" 2>/dev/null) == "$root"/* || $args == *"$root/"* ]]; then
      kill "${d#/proc/}" 2>/dev/null || true
    fi
  done
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }

# Epoch for a BUILD_START or RUN_START that puts T at n minutes now.
ago() { echo $(( $(date +%s) - $1 * 60 - 20 )); }

envset() { echo "$1=$2" >> .framer/run.env; }

# at <n>: puts T at n minutes again, right before the command a test times.
# Setup's bd calls can take over 40 s on a loaded machine and cross into the
# next minute (testFramer-own.176). The last BUILD_START in run.env wins.
at() { envset BUILD_START "$(ago "$1")"; }

# nap_of <pid>: the sleep the alarm or watcher with that pid waits on.
# A loaded machine can spend seconds in the alarm's first stage check, so a
# test waits for this state, never a fixed time (testFramer-own.176).
nap_of() {
  local n
  for _ in $(seq 300); do
    n=$(pgrep -P "$1" -x sleep) && { echo "$n"; return 0; }
    kill -0 "$1" 2>/dev/null || return 1
    sleep 0.1
  done
  return 1
}

# pid_file <file>: waits up to 30 s for a pid file that names a live process.
pid_file() {
  local p
  for _ in $(seq 300); do
    p=$(cat "$1" 2>/dev/null) && [[ -n $p ]] && kill -0 "$p" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

# gone <pid>: waits up to 10 s for the process to end.
gone() {
  for _ in $(seq 100); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done
  return 1
}

# The T park logged, from logs/wrap.started. A loaded run can cross a minute
# between setting BUILD_START and the park, so a test reads the T used.
park_t() { cut -d' ' -f2 .framer/logs/wrap.started; }

report() { printf 'STATUS: %s\nSTAND UP:     ok\n' "$1" > .framer/report.md; }

picks() {
  printf '## isolation\nQ: shared or per-worktree?\nOptions: shared, per-worktree\nRec: shared [claude]\nPick: %s\n\n## cut\nQ: which layers?\nOptions: e2e, e2e+api\nRec: e2e+api [claude]\nPick: %s\n' "$1" "$2" > .framer/picks.md
}

# The plan stage done: the run epic, two capabilities, two tests.
plan() {
  cat > .framer/plan.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: entry", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/run"},
  {"key": "auth", "id": "framer-cap-auth", "title": "Capability: auth", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/support/auth/"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E", "labels": ["test", "layer:e2e"], "priority": 1, "description": "x\n\nFiles: harness/e2e/t.py"},
  {"key": "api", "id": "framer-api-orders", "title": "API orders", "labels": ["test", "layer:api"], "priority": 2, "description": "x\n\nFiles: harness/api/t.py"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "auth", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "api", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"},
  {"from_key": "api", "to_key": "auth", "type": "blocks"}]}
EOF
  bd create --graph .framer/plan.json >/dev/null </dev/null
}

# Recon final, picks made, clock at T+$1, plan created, not yet approved.
planned() {
  report "final 9/9 lanes 14:12"
  picks "shared [frank]" "e2e+api [frank]"
  envset BUILD_START "$(ago "$1")"
  plan
}

# The same, with Frank's go.
built() {
  planned "$1"
  envset PLAN_GO "$(date +%s)"
}

status_of() { bd show "$1" --json </dev/null | jq -r '.[0].status'; }

# Print the fenced block in a SKILL.md whose opening fence is "```bash <name>",
# with the list indent removed.
snippet() {
  NAME=$2 awk '
    !on && $0 ~ /^ *```bash / { t = $0; sub(/^ */, "", t); if (t == "```bash " ENVIRON["NAME"]) { on = 1; ind = length($0) - length(t); next } }
    on && $0 ~ /^ *```$/ { exit }
    on { print substr($0, ind + 1) }' "$SKILLS/$1/SKILL.md"
}

# Run a snippet in bash, then in zsh when it's installed.
in_both_shells() {
  local code=$1
  bash -c "$code"
  if command -v zsh >/dev/null; then zsh -c "$code"; fi
}

# --- stage detection, one test per state ---

@test "stage: setup when .framer/sut.env is missing" {
  rm .framer/sut.env
  [ "$(fr stage)" = setup ]
}

@test "stage: setup when .beads is missing" {
  mv .beads "$BATS_TEST_TMPDIR/beads.moved"
  [ "$(fr stage)" = setup ]
}

@test "stage: recon when report.md is missing" {
  [ "$(fr stage)" = recon ]
}

@test "stage: recon while line 1 of the report isn't final" {
  report "partial 5/9 lanes 14:07"
  echo "STATUS: final" >> .framer/report.md
  [ "$(fr stage)" = recon ]
}

@test "stage: picks after a final report until BUILD_START is set" {
  report "final 9/9 lanes 14:12"
  picks "shared [frank]" "e2e+api [frank]"
  envset MODE early
  [ "$(fr stage)" = picks ]
}

@test "stage: picks while any Pick line is empty or blank" {
  report "final 9/9 lanes 14:12"
  envset BUILD_START "$(ago 3)"
  picks "shared [frank]" ""
  [ "$(fr stage)" = picks ]
  picks "shared [frank]" "   "
  [ "$(fr stage)" = picks ]
}

@test "stage: plan once BUILD_START is set and every pick is filled" {
  report "final 9/9 lanes 14:12"
  envset BUILD_START "$(ago 3)"
  picks "shared [frank]" "e2e+api [frank]"
  [ "$(fr stage)" = plan ]
}

@test "stage: plan when recon wrote no picks file" {
  report "final 9/9 lanes 14:12"
  envset BUILD_START "$(ago 3)"
  rm -f .framer/picks.md
  [ "$(fr stage)" = plan ]
}

@test "stage: approve once the plan exists, until Frank says go" {
  planned 10
  [ "$(fr stage)" = approve ]
  fr go
  [ "$(fr stage)" = build ]
}

@test "stage: build while a capability or test bead is open" {
  built 10
  [ "$(fr stage)" = build ]
}

@test "stage: build while the only active bead is in_progress or blocked" {
  built 10
  for id in framer-cap-auth framer-e2e framer-api-orders; do bd close "$id" --force --reason x >/dev/null </dev/null; done
  bd update framer-cap-entry --claim >/dev/null </dev/null
  [ "$(fr stage)" = build ]
  bd update framer-cap-entry --status blocked --add-label needs-frank >/dev/null </dev/null
  [ "$(fr stage)" = build ]
}

@test "stage: wrap at CHECK_STOP with beads still open" {
  built 76
  [ "$(fr stage)" = wrap ]
}

@test "stage: an appended CHECK_STOP puts the run back in build" {
  built 76
  envset CHECK_STOP 85
  [ "$(fr stage)" = build ]
}

@test "stage: wrap before CHECK_STOP once no capability or test bead is active" {
  built 20
  bd close framer-cap-entry framer-cap-auth framer-e2e --reason x >/dev/null </dev/null
  bd update framer-api-orders --status deferred >/dev/null </dev/null
  [ "$(fr stage)" = wrap ]
}

@test "stage: done once framer-run is closed" {
  built 80
  bd close framer-run --force --reason x >/dev/null </dev/null
  [ "$(fr stage)" = "done" ]
}

@test "stage: works from sut/ and from a worktree" {
  built 10
  (cd sut && [ "$(fr stage)" = build ])
  git worktree add -q -b bead/probe .framer/wt/probe main
  [ "$(cd .framer/wt/probe && bash .claude/skills/framer-run/framer.sh stage)" = build ]
}

# --- clock and status ---

@test "clock: pre+mm from RUN_START before the build starts" {
  envset RUN_START "$(ago 6)"
  [ "$(fr clock)" = pre+6 ]
}

@test "clock: T+mm from the last BUILD_START" {
  envset RUN_START "$(ago 20)"
  envset BUILD_START "$(ago 2)"
  envset BUILD_START "$(ago 12)"
  [ "$(fr clock)" = T+12 ]
}

@test "clock: adds unread n/cap once the run bead exists" {
  built 30
  envset UNREAD_CAP 3
  bd update framer-cap-entry --claim >/dev/null </dev/null
  [ "$(fr clock)" = "T+30 unread 1/3 workers 1/3" ]
}

@test "clock: fails loud when run.env has no defaults" {
  : > .framer/run.env
  run fr clock
  [ "$status" -eq 1 ]
  [[ "$output" == *"templates/framer/run.env"* ]]
}

@test "status: rewrites .framer/status with time, clock, stage and lanes" {
  envset RUN_START "$(ago 6)"
  report "partial 5/9 lanes 14:07"
  mkdir -p .framer/recon
  printf 'STATUS: failed port 5432 busy\nUPDATED: 14:06\n---\n' > .framer/recon/standup.md
  printf 'STATUS: done\nUPDATED: 14:05\n---\n' > .framer/recon/map.md
  fr status "dispatched lanes"
  run cat .framer/status
  [[ "$output" =~ ^[0-9]{2}:[0-9]{2}\ pre\+6\ recon\ 5/9\ lanes,\ standup\ failed:\ port\ 5432\ busy,\ dispatched\ lanes$ ]]
  [ "$(wc -l < .framer/status)" -eq 1 ]
}

@test "status: shows the build's closed count and unread" {
  built 31
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  run fr status
  [[ "$output" == *" T+31 unread 0/2 workers 0/3 build 1/4 closed" ]]
}

# testFramer-own.120: the unread cap counts only capabilities, since tests
# merge on their own. WORKER_CAP bounds the beads being written.
@test "clock: unread counts capabilities only, workers count beads being written" {
  built 30
  bd update framer-cap-entry --claim --add-label awaiting-read >/dev/null </dev/null
  bd update framer-e2e --claim >/dev/null </dev/null
  bd update framer-api-orders --claim --add-label awaiting-read >/dev/null </dev/null
  [ "$(fr clock)" = "T+30 unread 1/2 workers 1/3" ]
}

@test "status: names the read queue's unread count from gate-log.md" {
  built 31
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  printf '# Gate log\n\n## T+20 auto framer-e2e\n\n## T+24 auto framer-api-orders\n\n## T+30 read framer-e2e\n' > .framer/gate-log.md
  run fr status
  [[ "$output" == *" build 1/4 closed, queue 1 unread" ]]
}

# --- progress.json, the viewer's bar ---

@test "progress: status writes progress.json with recon lanes and the status line" {
  envset RUN_START "$(ago 6)"
  report "partial 2/9 lanes 14:07"
  mkdir -p .framer/recon
  printf 'STATUS: failed port 5432 busy\nUPDATED: 14:06\n---\n' > .framer/recon/standup.md
  printf 'STATUS: done\nUPDATED: 14:05\n---\n' > .framer/recon/map.md
  printf 'STATUS: running\nUPDATED: 14:05\n---\n' > .framer/recon/tests.md
  fr status "map done" >/dev/null
  run jq -c '[.stage, .lanes_done, .lanes_total, .mutation, (.updated | type)]' .framer/progress.json
  [ "$output" = '["recon",2,10,"pending","number"]' ]
  [ "$(jq -r .status .framer/progress.json)" = "$(cat .framer/status)" ]
}

@test "progress: mutation state comes from its lane file" {
  report "partial 9/9 lanes 14:07"
  mkdir -p .framer/recon
  printf 'STATUS: running\nUPDATED: 14:05\n---\n' > .framer/recon/mutation.md
  fr status >/dev/null
  [ "$(jq -r .mutation .framer/progress.json)" = running ]
  printf 'STATUS: done\nUPDATED: 14:09\n---\n' > .framer/recon/mutation.md
  fr status >/dev/null
  [ "$(jq -r .mutation .framer/progress.json)" = "done" ]
}

# testFramer-own.111: the background slow run shows in the bar like mutation.
@test "progress: the slow run's state comes from recon/slow.md, absent with no file" {
  report "final 9/9 lanes 14:07"
  mkdir -p .framer/recon
  fr status >/dev/null
  [ "$(jq -r 'has("slow")' .framer/progress.json)" = false ]
  printf 'STATUS: running\nUPDATED: 14:05\n---\n' > .framer/recon/slow.md
  fr status >/dev/null
  [ "$(jq -r .slow .framer/progress.json)" = running ]
  printf 'STATUS: done\nUPDATED: 14:09\n---\n' > .framer/recon/slow.md
  fr status >/dev/null
  [ "$(jq -r .slow .framer/progress.json)" = "done" ]
}

@test "progress: build carries merged and planned beads, T+ and the stop minute" {
  built 31
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  fr status >/dev/null
  run jq -c '[.stage, .merged, .planned, .t, .stop]' .framer/progress.json
  [ "$output" = '["build",1,4,31,75]' ]
}

@test "progress: approve reads as plan, and setup leaves out what it lacks" {
  planned 5
  fr status >/dev/null
  [ "$(jq -r .stage .framer/progress.json)" = plan ]
  rm .framer/sut.env
  fr status >/dev/null
  run jq -c 'keys' .framer/progress.json
  [ "$output" = '["stage","status","updated"]' ]
  [ "$(jq -r .stage .framer/progress.json)" = setup ]
}

@test "progress: written through a temp file that doesn't linger" {
  fr status "x" >/dev/null
  jq -e . .framer/progress.json >/dev/null
  run ls .framer
  [[ "$output" != *progress.json.* ]]
  grep -q 'progress.json.tmp' "$SKILLS/framer-run/framer.sh"
  grep -qE 'mv .*progress.json.tmp.*progress.json' "$SKILLS/framer-run/framer.sh"
}

@test "progress: status text with quotes and backslashes stays valid JSON" {
  fr status 'said "hi" \n done' >/dev/null
  [[ "$(jq -r .status .framer/progress.json)" == *'said "hi" \n done' ]]
}

# --- picks ---

@test "picks: lists each open key" {
  picks "" "  "
  run fr picks
  [ "$output" = "$(printf 'isolation\ncut')" ]
  picks "shared [frank]" ""
  [ "$(fr picks)" = cut ]
}

@test "pick: fills one key's line and leaves the rest" {
  picks "" ""
  fr pick cut "e2e+api, but skip the admin pages"
  grep -qx 'Pick: e2e+api, but skip the admin pages \[frank\]' .framer/picks.md
  [ "$(grep -c '^Pick:[[:space:]]*$' .framer/picks.md)" -eq 1 ]
  [ "$(fr picks)" = isolation ]
}

@test "pick: replaces an earlier pick and keeps backslashes" {
  picks "shared [frank]" ""
  fr pick isolation 'per-worktree \n'
  grep -qx 'Pick: per-worktree \\n \[frank\]' .framer/picks.md
}

@test "pick snippet: an answer on stdin keeps quotes, in bash and zsh" {
  picks "" ""
  in_both_shells "$(snippet framer-run pick)"
  grep -qx "Pick: e2e and api, but leave out the admin pages we don't own \[frank\]" .framer/picks.md
  [ "$(fr picks)" = isolation ]
}

# testFramer-d72: a failure left after recon's fix rounds is a fail- pick.
# deselect puts its test id in .framer/deselect.txt, which sut-env.sh hands
# to every later suite run.
fail_pick() {
  cat >> .framer/picks.md <<'EOF'

## fail-test_token
Q: tests/test_remote.py::test_token fails: CI sets TALLY_TOKEN from a secret. Deselect it, keep it as a known failure, or fix it?
Options: deselect, keep
Test: tests/test_remote.py::test_token
Evidence: sut-config, .github/workflows/ci.yml:20 sets it from a secret (recon/tests.md)
Rec: deselect [claude]
Pick:
EOF
}

@test "pick: deselect on a fail- key adds its test id to deselect.txt, once" {
  picks "" ""
  fail_pick
  fr pick fail-test_token deselect
  grep -qx 'Pick: deselect \[frank\]' .framer/picks.md
  [ "$(cat .framer/deselect.txt)" = tests/test_remote.py::test_token ]
  fr pick fail-test_token deselect
  [ "$(wc -l < .framer/deselect.txt)" -eq 1 ]
}

@test "pick: deselect with a capital or a trailing period still deselects" {
  picks "" ""
  fail_pick
  fr pick fail-test_token Deselect.
  [ "$(cat .framer/deselect.txt)" = tests/test_remote.py::test_token ]
}

@test "pick: deselect on a doctest's fail- key lists its doctest id (testFramer-qkr)" {
  picks "" ""
  cat >> .framer/picks.md <<'EOF'

## fail-bond_price
Q: bond_pricing/simple_bonds.py::bond_pricing.simple_bonds.bond_price fails: it needs isda_daycounters. Deselect it or keep it?
Options: deselect, keep
Test: bond_pricing/simple_bonds.py::bond_pricing.simple_bonds.bond_price
Rec: deselect [claude]
Pick:
EOF
  fr pick fail-bond_price deselect
  [ "$(cat .framer/deselect.txt)" = bond_pricing/simple_bonds.py::bond_pricing.simple_bonds.bond_price ]
}

@test "pick: keep on a fail- key deselects nothing, and other keys never do" {
  picks "" ""
  fail_pick
  fr pick fail-test_token keep
  fr pick isolation deselect
  [ ! -s .framer/deselect.txt ]
}

@test "pick: a later keep takes a fail- key's test back out of deselect.txt" {
  picks "" ""
  fail_pick
  echo tests/other.py::test_x > .framer/deselect.txt
  fr pick fail-test_token deselect
  fr pick fail-test_token keep
  [ "$(cat .framer/deselect.txt)" = tests/other.py::test_x ]
}

@test "pick: an unknown key fails and leaves the file alone" {
  picks "" ""
  before=$(cat .framer/picks.md)
  run fr pick nosuch shared
  [ "$status" -eq 1 ]
  [ "$(cat .framer/picks.md)" = "$before" ]
}

# --- stand-up URL ---

@test "url: adds FRAMER_PORT_OFFSET to the port" {
  mkdir -p .framer/recon
  printf 'STATUS: done\nURL: http://localhost:8000/docs \nSTOP: docker compose down\n---\nURL: http://ignored:1/\n' > .framer/recon/standup.md
  [ "$(fr url)" = http://localhost:8000/docs ]
  [ "$(FRAMER_PORT_OFFSET=10000 fr url)" = http://localhost:18000/docs ]
}

@test "url: a URL with no port gets the scheme's port plus the offset" {
  mkdir -p .framer/recon
  printf 'STATUS: done\nURL: https://localhost/app\n---\n' > .framer/recon/standup.md
  [ "$(fr url)" = https://localhost/app ]
  [ "$(FRAMER_PORT_OFFSET=10000 fr url)" = https://localhost:10443/app ]
}

@test "url: exits 1 before the standup lane writes a URL" {
  run fr url
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "url: exits 1 when the URL line holds no scheme, such as 'none'" {
  mkdir -p .framer/recon
  local v
  for v in none 'localhost:8000' 'n/a, stand-up failed'; do
    printf 'STATUS: done\nURL: %s\n---\n' "$v" > .framer/recon/standup.md
    run fr url
    [ "$status" -eq 1 ]
    [ -z "$output" ]
  done
}

# --- build: dispatch, resume, blocked ---

@test "dispatch: claims nothing before go, so no worker starts" {
  planned 10
  run fr dispatch
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(status_of framer-cap-entry)" = open ]
  fr go
  [[ "$(fr dispatch)" == *framer-cap-entry* ]]
}

@test "go: appends PLAN_GO once, and a second go keeps the first" {
  planned 10
  fr go
  first=$(grep -c '^PLAN_GO=' .framer/run.env)
  [ "$first" = 1 ]
  fr go
  [ "$(grep -c '^PLAN_GO=' .framer/run.env)" = 1 ]
}

@test "go: refuses before the plan exists" {
  report "final 9/9 lanes 14:12"
  picks "shared [frank]" "e2e+api [frank]"
  envset BUILD_START "$(ago 5)"
  run fr go
  [ "$status" -eq 1 ]
  [[ "$output" == *"no plan"* ]]
  ! grep -q '^PLAN_GO=' .framer/run.env
}

@test "unplan: deletes the run and its children before go, so the planner can recreate them" {
  planned 10
  run fr unplan
  [ "$status" -eq 0 ]
  [[ "$output" == *"5 beads"* ]]
  run bd show framer-run </dev/null
  [ "$status" -ne 0 ]
  run bd show framer-cap-entry </dev/null
  [ "$status" -ne 0 ]
  [ "$(fr stage)" = plan ]
  bd create --graph .framer/plan.json >/dev/null </dev/null
  [ "$(fr stage)" = approve ]
}

@test "unplan: refuses after go, and when a bead has started" {
  planned 10
  bd update framer-cap-entry --claim >/dev/null </dev/null
  run fr unplan
  [ "$status" -eq 1 ]
  [[ "$output" == *"framer-cap-entry"* ]]
  bd show framer-run >/dev/null </dev/null
  bd update framer-cap-entry --status open >/dev/null </dev/null
  fr go
  run fr unplan
  [ "$status" -eq 1 ]
  [[ "$output" == *"go"* ]]
  bd show framer-run >/dev/null </dev/null
}

@test "edit snippet: appends Frank's words verbatim to plan-edits.md, in bash and zsh" {
  code=$(snippet framer-run edit | sed 's/<words>/drop the "admin" tests, $5 is fine/')
  in_both_shells "$code"
  [ "$(grep -c '^\[frank\] drop the "admin" tests, \$5 is fine$' .framer/plan-edits.md)" -ge 1 ]
}

@test "docs-stale: names each merged bead the guide leaves out" {
  built 20
  printf '# Harness guide\n' > .framer/guide.md
  [ -z "$(fr docs-stale)" ]
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  printf 'Updated: T+20 after framer-cap-entry\n' > .framer/questions.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [ "$output" = "guide.md lacks framer-cap-entry" ]
  printf 'framer-cap-entry copies the template.\n' >> .framer/guide.md
  run fr docs-stale
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "docs-stale: names each merged bead questions.md leaves out, and a missing file" {
  built 20
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  printf 'framer-cap-entry is merged.\n' > .framer/guide.md
  rm -f .framer/questions.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [ "$output" = "questions.md lacks framer-cap-entry" ]
  printf '# Likely questions\n\nUpdated: T+20 after framer-cap-auth\n' > .framer/questions.md
  run fr docs-stale
  [ "$output" = "questions.md lacks framer-cap-entry" ]
  printf 'Updated: T+20 after framer-cap-entry\n' >> .framer/questions.md
  run fr docs-stale
  [ "$status" -eq 0 ]
}

@test "docs-stale: names each merged bead BUILD.md leaves out, by full or short id in parentheses" {
  built 20
  printf 'framer-cap-entry is merged.\n' | tee .framer/questions.md > .framer/guide.md
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  printf '| **Planned** | One-command runner | cap-entry |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [ "$output" = "BUILD.md lacks framer-cap-entry" ]
  printf '| **Passed** | One-command runner (cap-entry) |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 0 ]
  printf '| **Passed** | One-command runner (framer-cap-entry) |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 0 ]
}

@test "docs-stale: a merged bead BUILD.md still shows as Planned or Pending is stale" {
  built 20
  printf 'framer-cap-entry is merged.\n' | tee .framer/questions.md > .framer/guide.md
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  printf '| **Planned** | One-command runner (cap-entry) | harness/run |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [ "$output" = "BUILD.md still shows framer-cap-entry as planned" ]
  printf '| **Pending** | One-command runner (framer-cap-entry) |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  printf '| **Passed** | One-command runner (cap-entry) |\n- **One-command runner (cap-entry):** planned at go\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 0 ]
}

@test "docs-stale: an auto merge BUILD.md's read queue lacks, or shows in the wrong state, is stale" {
  built 20
  printf 'framer-e2e and framer-cap-entry are merged.\n' | tee .framer/questions.md > .framer/guide.md
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  bd close framer-e2e --reason "merged abc" >/dev/null </dev/null
  printf '# Gate log\n\n## T+20 auto framer-e2e\n' > .framer/gate-log.md
  printf '| **Passed** | Happy path (e2e) |\n| **Passed** | Runner (cap-entry) |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [ "$output" = "BUILD.md read queue lacks framer-e2e" ] || { echo "got: $output"; false; }
  printf '| **Passed** | Happy path (e2e) |\n| **Passed** | Runner (cap-entry) |\n| **Unread** | Happy path (e2e) | 20 |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 0 ]
  printf '\n## T+31 read framer-e2e\n' >> .framer/gate-log.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [ "$output" = "BUILD.md read queue shows framer-e2e as unread, gate-log.md says read" ]
  printf '| **Passed** | Happy path (e2e) |\n| **Passed** | Runner (cap-entry) |\n| **Read** | Happy path (e2e) | 20 |\n' > .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 0 ]
}

@test "docs-stale: no BUILD.md yet asks only for the guide and questions" {
  built 20
  printf 'framer-cap-entry is merged.\n' | tee .framer/questions.md > .framer/guide.md
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  rm -f .framer/BUILD.md
  run fr docs-stale
  [ "$status" -eq 0 ]
}

@test "docs-check: runs docs-check.py on the root's .framer, with setup's templates" {
  [ -f .framer/templates/RECON.md ]
  run fr docs-check RECON
  [ "$status" -eq 1 ]
  [ "$output" = "RECON.md:1: not written yet" ]
  run fr docs-check
  [ "$status" -eq 2 ]
}

@test "docs-stale: a missing guide counts as stale" {
  built 20
  bd close framer-cap-entry --reason "merged abc" >/dev/null </dev/null
  rm -f .framer/guide.md
  run fr docs-stale
  [ "$status" -eq 1 ]
  [[ "$output" == *"guide.md lacks framer-cap-entry"* ]]
}

@test "dispatch: claims ready beads up to the cap and prints them" {
  built 10
  run fr dispatch
  [ "$(sort <<<"$output")" = "$(printf 'framer-cap-auth\nframer-cap-entry')" ]
  [ "$(status_of framer-cap-entry)" = in_progress ]
  [ "$(status_of framer-cap-auth)" = in_progress ]
  [ -z "$(fr dispatch)" ]
}

# testFramer-own.170: capabilities auto-merge on their checks, so the unread
# cap no longer holds their dispatch. WORKER_CAP still bounds parallel work.
@test "dispatch: UNREAD_CAP doesn't hold a capability (testFramer-own.170)" {
  built 10
  envset UNREAD_CAP 1
  bd update framer-cap-entry --claim --add-label awaiting-read >/dev/null </dev/null
  [ "$(fr dispatch)" = framer-cap-auth ]
}

@test "dispatch: WORKER_CAP bounds beads being written, and an awaiting bead isn't one" {
  built 10
  envset WORKER_CAP 1
  first=$(fr dispatch)
  [ "$(wc -l <<<"$first")" -eq 1 ]
  [ -z "$(fr dispatch)" ]
  bd update "$first" --add-label awaiting-read >/dev/null </dev/null
  second=$(fr dispatch)
  [ -n "$second" ]
  [ "$second" != "$first" ]
}

# testFramer-own.210: run 11's session ran gate checks in its own turn, and
# workers sat at 0 of 3 for 8 minutes. The checks run in the background, so
# dispatch goes on while one is in flight, and the gate takes no bead until
# its checks land. A held kill.lock keeps the check in flight.
@test "dispatch: runs while a gate check is in flight, and the gate's ready takes the bead once it lands (testFramer-own.210)" {
  built 10
  local L=.framer/logs rel="$BATS_TEST_TMPDIR/release" code holder
  bd update framer-cap-entry --claim --add-label awaiting-read >/dev/null </dev/null
  git worktree add -q -b bead/framer-cap-entry .framer/wt/framer-cap-entry main
  echo x > .framer/wt/framer-cap-entry/entry.txt
  git -C .framer/wt/framer-cap-entry add entry.txt && git -C .framer/wt/framer-cap-entry commit -qm entry
  mkdir -p "$L" && : > "$L/kill.lock"
  flock "$L/kill.lock" bash -c 'n=0; until [ -e "$0" ] || [ $n -ge 600 ]; do sleep 0.1; n=$((n+1)); done' "$rel" &
  holder=$!
  t0=$(date +%s)
  run fr precheck
  [ "$status" -eq 0 ]
  [ $(( $(date +%s) - t0 )) -lt 5 ]
  for _ in $(seq 300); do [ -e "$L/gate-framer-cap-entry.pre.check-brief" ] && break; sleep 0.1; done
  [ -e "$L/gate-framer-cap-entry.pre.check-brief" ]
  [ ! -e "$L/gate-framer-cap-entry.pre" ]
  run fr dispatch
  [ "$output" = framer-cap-auth ]
  code=$(snippet framer-gate ready)
  run env ROOT="$W" ID=framer-cap-entry bash -c "$code"
  [ "$status" -eq 3 ]
  [ "$output" = "running framer-cap-entry" ]
  touch "$rel"
  wait "$holder"
  for _ in $(seq 600); do [ -e "$L/gate-framer-cap-entry.pre" ] && flock -n "$L/precheck.lock" true && break; sleep 0.1; done
  flock -n "$L/precheck.lock" true
  run env ROOT="$W" ID=framer-cap-entry bash -c "$code"
  [ "$status" -eq 0 ]
  [ "$output" = framer-cap-entry ]
}

@test "gate-wait: returns at its cap with nothing new" {
  mkdir -p .framer/logs
  run timeout 10 bash "$W/.claude/skills/framer-run/framer.sh" gate-wait 1
  [ "$status" -eq 0 ]
  [ "$output" = "precheck: nothing new in 1 s" ]
}

@test "dispatch: starts nothing at or past CHECK_STOP" {
  built 75
  [ -z "$(fr dispatch)" ]
  [ "$(status_of framer-cap-entry)" = open ]
}

@test "resume: lists in_progress beads with no awaiting-read label" {
  built 10
  bd update framer-cap-entry --claim >/dev/null </dev/null
  bd update framer-cap-auth --claim --add-label awaiting-read >/dev/null </dev/null
  [ "$(fr resume)" = framer-cap-entry ]
}

@test "blocked: lists each blocked bead with its needs label" {
  built 10
  bd update framer-e2e --status blocked --add-label needs-capability >/dev/null </dev/null
  bd update framer-api-orders --status blocked --add-label needs-frank >/dev/null </dev/null
  run fr blocked
  [[ "$output" == *"framer-e2e needs-capability"* ]]
  [[ "$output" == *"framer-api-orders needs-frank"* ]]
  [ "${#lines[@]}" -eq 2 ]
}

# --- wrap ---

@test "defer-rest: defers unfinished beads and leaves awaiting-read alone" {
  built 76
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  bd update framer-cap-auth --claim --add-label awaiting-read >/dev/null </dev/null
  bd update framer-e2e --claim >/dev/null </dev/null
  bd update framer-api-orders --status blocked --add-label needs-frank >/dev/null </dev/null
  run fr defer-rest
  [ "$output" = "$(printf 'framer-e2e\nframer-api-orders')" ] || [ "$output" = "$(printf 'framer-api-orders\nframer-e2e')" ]
  [ "$(status_of framer-e2e)" = deferred ]
  [ "$(status_of framer-api-orders)" = deferred ]
  [ "$(status_of framer-cap-auth)" = in_progress ]
  [ "$(status_of framer-cap-entry)" = closed ]
  bd show framer-e2e </dev/null | grep -q 'not reached before writing stopped at T+76'
}

# Smoke run cc-smoke-1 asked the user "not reached before writing stopped at
# T+50" as a question, for a bead wrap had deferred (testFramer-6w8.23). A
# deferred bead isn't worked again, so it asks nothing.
@test "defer-rest: a deferred bead keeps no needs-frank label, and one no one started gets only the note" {
  built 50
  bd update framer-api-orders --status blocked --add-label needs-frank --append-notes "[claude] question: gross or net?" >/dev/null </dev/null
  run fr defer-rest
  [[ $output == *framer-api-orders* && $output == *framer-cap-auth* ]]
  [ "$(status_of framer-api-orders)" = deferred ]
  [[ ,$(labels_of framer-api-orders), != *,needs-frank,* ]]
  [ "$(status_of framer-cap-auth)" = deferred ]
  [[ ,$(labels_of framer-cap-auth), != *,needs-* ]]
  bd show framer-cap-auth </dev/null | grep -q 'not reached before writing stopped at T+50'
  [ -z "$(bd list --label needs-frank --json </dev/null | jq -r '.[].id')" ]
}

@test "wrap: framer-run closes with deferred children only with --force" {
  built 76
  bd close framer-cap-entry framer-cap-auth framer-e2e --reason x >/dev/null </dev/null
  fr defer-rest >/dev/null
  run bd close framer-run --reason x </dev/null
  [ "$status" -ne 0 ]
  bd close framer-run --force --reason "harness/run on main: exit 0" >/dev/null </dev/null
  [ "$(fr stage)" = "done" ]
}

# --- alarm ---

@test "alarm: wakes at the next checkpoint" {
  report "final 9/9 lanes 14:12"
  picks "shared [frank]" "e2e+api [frank]"
  plan
  envset PLAN_GO "$(date +%s)"
  # Set after plan, which takes seconds under load. The alarm skips a
  # checkpoint T has already reached when it starts.
  envset BUILD_START $(( $(date +%s) - 15 * 60 + 5 ))
  run timeout 120 env FRAMER_ALARM_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" alarm
  [ "$status" -eq 0 ]
  [ "$output" = "T+15 checkpoint standup (guess T+15)" ]
}

# testFramer-own.117: a background alarm keeps a headless claude -p turn
# alive. It runs only while the stage is build or wrap.
@test "alarm: turns itself off at approve, where Frank answers" {
  planned 5
  run timeout 120 env FRAMER_ALARM_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" alarm
  [ "$status" -eq 0 ]
  [ "$output" = "T+5 stage approve, alarm off" ]
}

@test "alarm: turns itself off within a poll once the stage is done" {
  built 31
  timeout 120 env FRAMER_ALARM_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" alarm > "$BATS_TEST_TMPDIR/alarm.out" &
  local pid=$! out
  pid_file .framer/logs/alarm.pid
  kill -0 "$pid"
  bd close framer-cap-entry framer-cap-auth framer-e2e framer-api-orders --reason x >/dev/null </dev/null
  bd close framer-run --reason x >/dev/null </dev/null
  wait "$pid"
  out=$(cat "$BATS_TEST_TMPDIR/alarm.out")
  [[ $out =~ ^T\+([0-9]+)\ stage\ done,\ alarm\ off$ ]]
  (( BASH_REMATCH[1] >= 31 ))
  [ ! -e .framer/logs/alarm.pid ]
}

@test "alarm: a second alarm replaces the first, so one runs" {
  built 31
  FRAMER_ALARM_POLL=41 bash "$W/.claude/skills/framer-run/framer.sh" alarm > "$BATS_TEST_TMPDIR/a1.out" &
  local a1=$!
  nap_of "$a1" >/dev/null
  FRAMER_ALARM_POLL=41 bash "$W/.claude/skills/framer-run/framer.sh" alarm > "$BATS_TEST_TMPDIR/a2.out" &
  local a2=$!
  nap_of "$a2" >/dev/null
  gone "$a1"
  kill -0 "$a2"
  [ "$(cat .framer/logs/alarm.pid)" = "$a2" ]
  [ "$(cat "$BATS_TEST_TMPDIR/a1.out")" = "alarm stopped" ]
  fr alarm stop
  wait "$a2" || true
}

@test "alarm stop: ends the alarm and its sleep, and says when none runs" {
  built 31
  FRAMER_ALARM_POLL=43 bash "$W/.claude/skills/framer-run/framer.sh" alarm > "$BATS_TEST_TMPDIR/a.out" &
  local pid=$! nap
  nap=$(nap_of "$pid")
  [ "$(ps -o args= -p "$nap")" = "sleep 43" ]
  run fr alarm stop
  [ "$output" = "alarm $pid stopped" ]
  run kill -0 "$pid"
  [ "$status" -ne 0 ]
  gone "$nap"
  [ ! -e .framer/logs/alarm.pid ]
  run fr alarm stop
  [ "$status" -eq 0 ]
  [ "$output" = "no alarm running" ]
}

@test "alarm stop: leaves a pid file that names some other process alone" {
  mkdir -p .framer/logs
  sleep 47 &
  local other=$!
  echo "$other" > .framer/logs/alarm.pid
  run fr alarm stop
  [ "$output" = "no alarm running" ]
  kill -0 "$other"
  kill "$other"
}

@test "alarm: framer-run starts it only in build or wrap and stops it when done" {
  grep -q 'While the stage is build or wrap, keep one alarm running' "$SKILLS/framer-run/SKILL.md"
  awk '/^### done/ {on = 1} on && /^## / {exit} on' "$SKILLS/framer-run/SKILL.md" | grep -q 'framer.sh alarm stop'
}

@test "alarm: reports when no checkpoint is left" {
  envset BUILD_START "$(ago 80)"
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" alarm
  [ "$status" -eq 0 ]
  [ "$output" = "T+80 no checkpoints left" ]
}

# testFramer-own.115: the long stages write status themselves, so the status
# line and the viewer move while they run.
@test "background-wait: writes status as the mutation and slow runs and the scripts step finish, in bash and zsh" {
  report "final 9/9 lanes 14:12"
  mkdir -p .framer/recon
  printf 'STATUS: done\nUPDATED: 14:05\n---\n' > .framer/recon/mutation.md
  printf 'STATUS: failed timeout\nUPDATED: 14:06\n---\n' > .framer/recon/slow.md
  printf 'STATUS: done\nUPDATED: 14:07\n---\n' > .framer/recon/scripts.md
  run in_both_shells "$(snippet framer-run background-wait)"
  [ "$status" -eq 0 ]
  [[ "$(cat .framer/status)" == *", background runs 3/3 finished" ]]
  run jq -c '[.mutation, .slow]' .framer/progress.json
  [ "$output" = '["done","failed"]' ]
}

@test "background-wait: exits at its cap with a run unfinished, so no background task outlives 32 minutes" {
  report "final 9/9 lanes 14:12"
  mkdir -p .framer/recon
  printf 'STATUS: done\nUPDATED: 14:05\n---\n' > .framer/recon/mutation.md
  printf 'STATUS: running\nUPDATED: 14:06\n---\n' > .framer/recon/slow.md
  printf 'STATUS: done\nUPDATED: 14:07\n---\n' > .framer/recon/scripts.md
  FRAMER_WAIT_CAP=1 run timeout 60 bash -c "$(snippet framer-run background-wait)"
  [ "$status" -eq 0 ]
  [[ "$(cat .framer/status)" == *", background runs 2/3 finished" ]]
}

@test "wrap suite: writes its result to the status line" {
  built 76
  rm -f harness/run
  run bash -c "$(snippet framer-run suite)"
  [[ "$output" == *"harness/run missing"* ]]
  [[ "$(cat .framer/status)" == *", wrap suite: harness/run missing" ]]
}

# --- record ---

@test "record: commits tracked .framer files and nothing else" {
  report "final 9/9 lanes 14:12"
  mkdir -p .framer/recon
  echo "STATUS: done" > .framer/recon/map.md
  echo "MODE=late" >> .framer/run.env
  echo "x" > outside.txt
  fr record recon
  [ "$(git log -1 --format=%s)" = "framer: record recon" ]
  git ls-files --error-unmatch .framer/report.md .framer/recon/map.md
  run git ls-files --error-unmatch .framer/run.env
  [ "$status" -ne 0 ]
  [ "$(git status --porcelain)" = "?? outside.txt" ]
}

@test "record: commits while logs and worktrees exist, and tracks neither" {
  report "final 9/9 lanes 14:12"
  mkdir -p .framer/logs .framer/wt/framer-cap-entry
  echo "server up" > .framer/logs/standup-kiosk.log
  git -C .framer/wt/framer-cap-entry init -q
  echo x > .framer/wt/framer-cap-entry/f
  run fr record recon
  [ "$status" -eq 0 ]
  [ "$(git log -1 --format=%s)" = "framer: record recon" ]
  [ -z "$(git ls-files .framer/logs .framer/wt)" ]
}

@test "record: does nothing when .framer is clean" {
  before=$(git rev-parse HEAD)
  fr record picks
  [ "$(git rev-parse HEAD)" = "$before" ]
}

# testFramer-own.238: in auto-scala-1 recon's PostGIS was still up after
# done. Wrap removes every container labelled for this run, and only those.
@test "record wrap: removes the service containers labelled for this run, and only at wrap" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/docker" <<'EOF2'
#!/usr/bin/env bash
echo "$*" >> "$DOCKER_LOG"
case "$1 $2" in
  "ps -aq") [[ "$*" == *"label=framer.root=$WANT_ROOT"* ]] && printf 'c1\nc2\n' ;;
esac
exit 0
EOF2
  chmod +x "$BATS_TEST_TMPDIR/bin/docker"
  export DOCKER_LOG="$BATS_TEST_TMPDIR/docker.log" WANT_ROOT="$W" PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  fr record picks
  ! grep -q "^rm " "$DOCKER_LOG" 2>/dev/null
  run fr record wrap
  [ "$status" -eq 0 ]
  grep -qx "rm -f c1 c2" "$DOCKER_LOG"
  run fr services
  [[ $output != *"none running"* ]]
}

# --- snippets copied from the skills ---

# testFramer-own.130: a worker started by hand checks the counts framer.sh
# dispatch uses. The unread cap counts capabilities only, WORKER_CAP counts
# beads being written, and the snippet matches docs/design/skills.md section 8.
@test "framer-work cap-check snippet: shows the unread count, and stops only at WORKER_CAP or CHECK_STOP" {
  local code n w
  code=$(snippet framer-work cap-check)
  n=$(sed -n '/^## 8\./,/^## 9\./p' "$SKILLS/../docs/design/skills.md" | grep '^n=')
  w=$(sed -n '/^## 8\./,/^## 9\./p' "$SKILLS/../docs/design/skills.md" | grep '^w=')
  [[ $code == *"$n"* ]]
  [[ $code == *"$w"* ]]
  built 10
  envset UNREAD_CAP 1
  envset WORKER_CAP 2
  bd update framer-cap-entry --claim >/dev/null </dev/null
  bd update framer-cap-auth --claim --add-label awaiting-read >/dev/null </dev/null
  run env ROOT="$W" bash -c "$code"
  [ "$output" = "unread 2/1 workers 1/2 T+10 stop 75" ]
  bd update framer-e2e --claim >/dev/null </dev/null
  run env ROOT="$W" bash -c "$code"
  [[ $output == "unread 2/1 workers 2/2 T+10 stop "* ]]
  ! grep -q 'a capability and `n` is at or above `UNREAD_CAP`' "$SKILLS/framer-work/SKILL.md"
  grep -q '`w` is at or above `WORKER_CAP`' "$SKILLS/framer-work/SKILL.md"
}


@test "start-early snippet: appends MODE each run and RUN_START once, in bash and zsh" {
  code=$(snippet framer-start-early start)
  [ -n "$code" ]
  in_both_shells "$code" >/dev/null
  (cd sut && bash -c "$code" >/dev/null)
  [ "$(grep -c '^MODE=early$' .framer/run.env)" -ge 2 ]
  [ "$(grep -c '^RUN_START=' .framer/run.env)" -eq 1 ]
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 0 ]
  [[ "$(cat .framer/status)" == *"pre+0"* ]]
}

@test "start-late snippet: appends MODE each run, RUN_START and BUILD_START once" {
  code=$(snippet framer-start-late start)
  [ -n "$code" ]
  in_both_shells "$code" >/dev/null
  [ "$(grep -c '^MODE=late$' .framer/run.env)" -ge 1 ]
  [ "$(grep -c '^RUN_START=' .framer/run.env)" -eq 1 ]
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 1 ]
  [[ "$(cat .framer/status)" == *"T+0"* ]]
}

@test "start-late snippet: resuming an early run before the build keeps early and leaves the clock alone" {
  bash -c "$(snippet framer-start-early start)" >/dev/null
  first=$(grep '^RUN_START=' .framer/run.env)
  code=$(snippet framer-start-late start)
  out=$(bash -c "$code")
  (cd sut && in_both_shells "$code" >/dev/null)
  [ "$(grep '^RUN_START=' .framer/run.env)" = "$first" ]
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 0 ]
  [ "$(grep -c '^MODE=late$' .framer/run.env)" -eq 0 ]
  . .framer/run.env
  [ "$MODE" = early ]
  [[ "$out" == *"KEPT EARLY"* ]]
  [[ "$(cat .framer/status)" == *"pre+"* ]]
}

@test "start-late snippet: resuming an early run after the build started goes late and keeps BUILD_START" {
  bash -c "$(snippet framer-start-early start)" >/dev/null
  bash -c "$(snippet framer-start-early first-reply)"
  bs=$(grep '^BUILD_START=' .framer/run.env)
  out=$(bash -c "$(snippet framer-start-late start)")
  [ "$(grep '^BUILD_START=' .framer/run.env)" = "$bs" ]
  . .framer/run.env
  [ "$MODE" = late ]
  [[ "$out" != *"KEPT EARLY"* ]]
}

@test "start-late snippet: resuming a late run stays late" {
  bash -c "$(snippet framer-start-late start)" >/dev/null
  bs=$(grep '^BUILD_START=' .framer/run.env)
  out=$(bash -c "$(snippet framer-start-late start)")
  [ "$(grep '^BUILD_START=' .framer/run.env)" = "$bs" ]
  . .framer/run.env
  [ "$MODE" = late ]
  [[ "$out" != *"KEPT EARLY"* ]]
}

@test "first-reply snippet: sets BUILD_START once, in bash and zsh" {
  code=$(snippet framer-start-early first-reply)
  [ -n "$code" ]
  in_both_shells "$code"
  [ "$(grep -c '^BUILD_START=' .framer/run.env)" -eq 1 ]
}

# testFramer-own.120: "unattended" on either entry skill appends UNATTENDED=1
# once, and the gate then merges capabilities on their own too.
@test "unattended snippet: both entry skills append UNATTENDED=1 once, in bash and zsh" {
  for sk in framer-start-early framer-start-late; do
    code=$(snippet "$sk" unattended)
    [ -n "$code" ]
    in_both_shells "$code"
  done
  [ "$(grep -c '^UNATTENDED=1$' .framer/run.env)" -eq 1 ]
  . .framer/run.env
  [ "$UNATTENDED" = 1 ]
}

@test "stakes snippet: fails on the template, passes once Frank types a line" {
  code=$(snippet framer-start-late stakes)
  [ -n "$code" ]
  run bash -c "$code"
  [ "$status" -ne 0 ]
  echo "payments must never double charge" >> .framer/stakes.md
  in_both_shells "$code"
}

@test "stakes-add snippet: appends Frank's lines verbatim, quotes and dollars included" {
  code=$(snippet framer-start-late stakes-add | sed "s/<his lines, one per line>/it's \"orders\" that cost \$5 each/")
  in_both_shells "$code"
  [ "$(grep -c "^it's \"orders\" that cost \$5 each$" .framer/stakes.md)" -eq 2 ]
  bash -c "$(snippet framer-start-late stakes)"
}

@test "stakes-changed snippet: prints Frank's lines only until they're recorded" {
  code=$(snippet framer-run stakes-changed)
  [ -n "$code" ]
  [ -z "$(bash -c "$code")" ]
  echo "a lost order is the worst case" >> .framer/stakes.md
  [ "$(bash -c "$code")" = "a lost order is the worst case" ]
  if command -v zsh >/dev/null; then [ "$(zsh -c "$code")" = "a lost order is the worst case" ]; fi
  fr record stakes
  [ "$(git log -1 --format=%s)" = "framer: record stakes" ]
  [ -z "$(bash -c "$code")" ]
}

@test "adjust snippets: cap, clock and extend append the right lines" {
  envset BUILD_START "$(ago 5)"
  in_both_shells "$(snippet framer-run cap)"
  . .framer/run.env
  [ "$UNREAD_CAP" = 3 ]
  in_both_shells "$(snippet framer-run clock-started)"
  . .framer/run.env
  [ "$BUILD_START" = "$(date -d 14:05 +%s)" ]
  in_both_shells "$(snippet framer-run extend)"
  . .framer/run.env
  if command -v zsh >/dev/null; then [ "$CHECK_STOP" = 95 ]; else [ "$CHECK_STOP" = 85 ]; fi
}

@test "gate pick snippet: shows no bead while a merged bead's docs are stale" {
  built 10
  code=$(snippet framer-gate pick)
  bd update framer-cap-entry --claim --add-label awaiting-read >/dev/null </dev/null
  [ "$(bash -c "$code")" = framer-cap-entry ]
  bd close framer-cap-auth --reason "merged abc" >/dev/null </dev/null
  printf '| **Planned** | Auth (cap-auth) |\n' > .framer/BUILD.md
  run bash -c "$code"
  [ "${lines[0]}" = docs ]
  [[ "$output" == *"guide.md lacks framer-cap-auth"* ]]
  [[ "$output" == *"questions.md lacks framer-cap-auth"* ]]
  [[ "$output" == *"BUILD.md still shows framer-cap-auth as planned"* ]]
  [[ "$output" != *framer-cap-entry* ]]
  printf 'framer-cap-auth is merged.\n' | tee .framer/questions.md > .framer/guide.md
  printf '| **Done** | Auth (cap-auth) |\n' > .framer/BUILD.md
  [ "$(bash -c "$code")" = framer-cap-entry ]
  if command -v zsh >/dev/null; then [ "$(zsh -c "$code")" = framer-cap-entry ]; fi
}

@test "awaiting snippet: counts beads waiting for the gate" {
  built 10
  code=$(snippet framer-run awaiting)
  [ "$(bash -c "$code")" = 0 ]
  bd update framer-cap-entry --claim --add-label awaiting-read >/dev/null </dev/null
  [ "$(bash -c "$code")" = 1 ]
  if command -v zsh >/dev/null; then [ "$(zsh -c "$code")" = 1 ]; fi
}

@test "capability snippet: creates a capability under the run, after entry" {
  built 40
  code=$(snippet framer-run capability | sed -e 's/<name>/seed/g' -e 's/<[^>]*>/filled/g')
  bash -c "$code" >/dev/null
  bd show framer-cap-seed --json </dev/null | jq -e '.[0].labels == ["capability"] and .[0].priority == 1'
  bd show framer-cap-seed --json </dev/null | jq -e '.[0].parent == "framer-run"'
  bd dep list framer-cap-seed </dev/null | grep -q framer-cap-entry
  run bash -c "$code"
  [ "$status" -ne 0 ]
}

@test "unblock snippets: needs-capability and needs-frank beads become ready again" {
  built 40
  bd close framer-cap-entry framer-cap-auth --reason x >/dev/null </dev/null
  bd update framer-e2e --status blocked --add-label needs-capability >/dev/null </dev/null
  bd update framer-api-orders --status blocked --add-label needs-frank >/dev/null </dev/null
  code=$(snippet framer-run unblock-capability | sed -e 's/<id>/framer-e2e/g' -e 's/<cap>/framer-cap-auth/g')
  if command -v zsh >/dev/null; then zsh -c "$code" >/dev/null; else bash -c "$code" >/dev/null; fi
  code=$(snippet framer-run unblock-frank | sed -e 's/<id>/framer-api-orders/g' -e 's/<answer>/use the "total" field, not $5 flat/g')
  if command -v zsh >/dev/null; then zsh -c "$code" >/dev/null; else bash -c "$code" >/dev/null; fi
  run bd ready --label-any capability,test --json </dev/null
  [[ "$output" == *framer-e2e* ]]
  [[ "$output" == *framer-api-orders* ]]
  bd show framer-api-orders --json </dev/null | jq -e '.[0].notes | contains("[frank] use the \"total\" field, not $5 flat")'
  [ "$(bd show framer-e2e --json </dev/null | jq '.[0].labels | index("needs-capability")')" = null ]
}

@test "wrap snippet: runs the suite on main and reports a missing harness" {
  code=$(snippet framer-run suite)
  run bash -c "$code"
  [[ "$output" == *"harness/run missing"* ]]
  mkdir -p harness
  printf '#!/usr/bin/env bash\necho "bead=$FRAMER_BEAD"\nexit 3\n' > harness/run
  chmod +x harness/run
  run bash -c "$code"
  [[ "$output" == *"bead=main"* ]]
  [[ "$output" == *"exit=3"* ]]
}

# --- reserve beads (testFramer-own.84) ---
# CHECK_STOP is 75, GATE_MINUTES 5 and WRAP_BUFFER 3, so a reserve bead
# fits at T+t when t + estimate + 8 < 75.

# Two reserve beads on top of plan(), each waiting on framer-cap-entry.
# Rank 1 is refunds, estimate $1 (default 10). Rank 2 is paging, $2 (20).
reserve_beads() {
  mkdir -p .framer/beads
  cat > .framer/beads/reserve.json <<JSON
{"nodes": [
 {"key": "r1", "id": "framer-api-refunds", "title": "API: refunds", "labels": ["reserve", "layer:api"], "priority": 2,
  "description": "x\n\nFiles: harness/api/r.py\nReserve: rank 1, estimate ${1:-10} min"},
 {"key": "r2", "id": "framer-api-paging", "title": "API: paging", "labels": ["reserve", "layer:api"], "priority": 2,
  "description": "x\n\nFiles: harness/api/p.py\nReserve: rank 2, estimate ${2:-20} min"}],
 "edges": [
  {"from_key": "r1", "to_id": "framer-run", "type": "parent-child"},
  {"from_key": "r2", "to_id": "framer-run", "type": "parent-child"},
  {"from_key": "r1", "to_id": "framer-cap-entry", "type": "blocks"},
  {"from_key": "r2", "to_id": "framer-cap-entry", "type": "blocks"}]}
JSON
  bd create --graph .framer/beads/reserve.json >/dev/null </dev/null
}

# Every planned bead merged, so only the reserve is left.
all_merged() {
  bd close framer-cap-entry framer-cap-auth framer-e2e framer-api-orders --force --reason x >/dev/null </dev/null
}

labels_of() { bd show "$1" --json </dev/null | jq -r '.[0].labels | sort | join(",")'; }
meta_of() { bd show "$1" --json </dev/null | jq -r ".[0].metadata.$2 // empty"; }

@test "reserve dispatch: planned beads go first, and no reserve bead is pulled while one is ready" {
  built 10
  reserve_beads
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output" | sort)" = "$(printf 'framer-cap-auth\nframer-cap-entry')" ]
  [ "$(status_of framer-api-refunds)" = open ]
  [ ! -s .framer/reserve.log ]
}

@test "reserve dispatch: with a free slot and nothing ready, pulls in rank order and logs each pull" {
  built 10
  reserve_beads
  all_merged
  at 10
  run fr dispatch
  [ "$status" -eq 0 ]
  [ "$(grep '^framer-' <<<"$output")" = "$(printf 'framer-api-refunds\nframer-api-paging')" ]
  [ "$(status_of framer-api-refunds)" = in_progress ]
  [ "$(labels_of framer-api-refunds)" = "layer:api,pulled,test" ]
  # Dispatch reads T again for each pull, and on a loaded machine one
  # dispatch can cross a minute (testFramer-own.176). Each pull logs the T
  # it used, from 10 on, and claimed_minute matches it.
  local t1 t2
  run cat .framer/reserve.log
  [[ ${lines[0]} =~ ^pulled\ in\ API:\ refunds\ at\ T\+([0-9]+),\ estimate\ 10\ min,\ 1\ left$ ]]
  t1=${BASH_REMATCH[1]}
  [[ ${lines[1]} =~ ^pulled\ in\ API:\ paging\ at\ T\+([0-9]+),\ estimate\ 20\ min,\ 0\ left$ ]]
  t2=${BASH_REMATCH[1]}
  (( t1 >= 10 && t2 >= t1 ))
  [ "$(meta_of framer-api-refunds claimed_minute)" = "$t1" ]
  grep -q "pulled in API: paging at T+$t2, estimate 20 min, 0 left" .framer/status
}

@test "reserve dispatch: a bead that won't finish before CHECK_STOP stays in reserve with its reason" {
  built 50
  reserve_beads
  all_merged
  at 50
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-api-refunds ]
  [ "$(status_of framer-api-paging)" = open ]
  # The skip names the T dispatch used, from 50 on (testFramer-own.176).
  local skip
  skip=$(meta_of framer-api-paging reserve_skip)
  [[ $skip =~ ^at\ T\+([0-9]+)\ it\ needed\ 20\ \+\ 5\ gate\ \+\ 3\ buffer\ =\ 28\ min,\ ([0-9]+)\ left\ before\ the\ build.s\ stop$ ]]
  (( BASH_REMATCH[1] >= 50 && BASH_REMATCH[1] + BASH_REMATCH[2] == 75 ))
  run fr reserve
  [[ $output == *"2 framer-api-paging in reserve, estimate 20 min, $skip"* ]]
  [ "$(awk -F'\t' '$2 == "framer-api-paging" { print $3 }' .framer/reserve.tsv)" = reserve ]
  [ "$(awk -F'\t' '$2 == "framer-api-refunds" { print $3 }' .framer/reserve.tsv)" = pulled ]
}

@test "reserve dispatch: when the top bead won't fit, a lower one that fits goes" {
  built 50
  reserve_beads 30 5
  all_merged
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-api-paging ]
  [ "$(status_of framer-api-refunds)" = open ]
}

@test "reserve stage: build while a reserve bead fits, wrap once none does" {
  built 10
  reserve_beads
  all_merged
  [ "$(fr stage)" = build ]
  envset BUILD_START "$(ago 60)"
  [ "$(fr stage)" = wrap ]
}

@test "reserve hold: hold stops pulls, and pull <id> names the next one even under hold" {
  built 10
  reserve_beads
  all_merged
  run fr hold
  [ "$status" -eq 0 ]
  grep -q '^RESERVE_HOLD=10$' .framer/run.env
  [ -z "$(fr dispatch | grep '^framer-')" ]
  # A hold never ends the build while a planned reserve bead would fit (testFramer-own.145).
  [ "$(fr stage)" = build ]
  run fr pull framer-e2e
  [ "$status" -eq 1 ]
  [[ $output == *"framer-e2e isn't in reserve"* ]]
  run fr pull framer-api-paging
  [ "$status" -eq 0 ]
  grep -q '^PULL_NEXT=framer-api-paging$' .framer/run.env
  [ "$(fr stage)" = build ]
  [ "$(fr dispatch | grep '^framer-')" = framer-api-paging ]
  [ "$(status_of framer-api-refunds)" = open ]
  [ "$(fr stage)" = build ]
}

@test "reserve pull: a named bead goes ahead of rank 1 without hold" {
  built 10
  reserve_beads
  all_merged
  envset WORKER_CAP 1
  fr pull framer-api-paging >/dev/null
  [ "$(fr dispatch | grep '^framer-')" = framer-api-paging ]
}

@test "reserve estimates: the planner's guess until 2 test beads merge, then half that and half the median" {
  built 40
  reserve_beads
  run fr reserve
  [[ ${lines[0]} == *"Estimates are the planner's guess until 2 test beads merge."* ]]
  [[ $output == *"1 framer-api-refunds in reserve, estimate 10 min"* ]]
  # e2e took 12 minutes less a 2 minute read, api 8. A capability never counts.
  bd update framer-e2e --set-metadata claimed_minute=10 --set-metadata merged_minute=22 --set-metadata read_seconds=120 >/dev/null </dev/null
  bd update framer-api-orders --set-metadata claimed_minute=12 --set-metadata merged_minute=20 >/dev/null </dev/null
  bd update framer-cap-auth --set-metadata claimed_minute=1 --set-metadata merged_minute=40 >/dev/null </dev/null
  all_merged
  run fr reserve
  [[ ${lines[0]} == *"Estimates are half the planner's guess and half this run's median, 9 min per merged test bead over 2."* ]]
  [[ $output == *"1 framer-api-refunds in reserve, estimate 10 min (planner 10)"* ]]
  [[ $output == *"2 framer-api-paging in reserve, estimate 15 min (planner 20)"* ]]
  grep -q "^# Estimates are half the planner's guess" .framer/reserve.tsv
}

@test "reserve park: a pulled bead not merged by CHECK_STOP is deferred unmerged, its worktree kept" {
  built 10
  reserve_beads
  all_merged
  fr dispatch >/dev/null 2>&1
  bd update framer-api-refunds --add-label awaiting-read >/dev/null </dev/null
  mkdir -p .framer/wt/framer-api-refunds
  envset CHECK_STOP 10
  [ "$(fr stage)" = wrap ]
  run fr park
  [ "$(sort <<<"$output")" = "$(printf 'framer-api-paging\nframer-api-refunds')" ]
  [ "$(status_of framer-api-refunds)" = deferred ]
  [ "$(status_of framer-api-paging)" = deferred ]
  [ -d .framer/wt/framer-api-refunds ]
  local t
  t=$(park_t)
  (( ${t#T+} >= 10 ))
  bd show framer-api-refunds --json </dev/null | jq -r '.[0].notes' | grep -q "started, not finished by the build's stop at $t\."
  run fr reserve
  [[ $output == *"1 framer-api-refunds started, not finished"* ]]
}

@test "reserve park: a planned bead awaiting read at the stop is deferred, never merged (testFramer-own.167)" {
  built 76
  bd update framer-e2e --claim --add-label awaiting-read >/dev/null </dev/null
  [ "$(fr park)" = framer-e2e ]
  [ "$(status_of framer-e2e)" = deferred ]
  local t
  t=$(park_t)
  (( ${t#T+} >= 76 ))
  bd show framer-e2e </dev/null | grep -q "not merged, stop reached at $t\."
}

@test "reserve defer-rest: reserve beads stay in reserve at wrap" {
  built 76
  reserve_beads
  fr defer-rest >/dev/null
  [ "$(status_of framer-api-refunds)" = open ]
  [ "$(labels_of framer-api-refunds)" = "layer:api,reserve" ]
}

@test "reserve dispatch: claimed_minute is set once and kept through rework" {
  built 10
  fr dispatch >/dev/null
  [ "$(meta_of framer-cap-entry claimed_minute)" = 10 ]
  bd update framer-cap-entry --status open --add-label rework >/dev/null </dev/null
  envset BUILD_START "$(ago 20)"
  fr dispatch >/dev/null
  [ "$(status_of framer-cap-entry)" = in_progress ]
  [ "$(meta_of framer-cap-entry claimed_minute)" = 10 ]
}

@test "reserve status: the status line and progress.json count reserve beads left" {
  built 10
  reserve_beads
  run fr status
  [[ $output == *"build 0/4 closed, reserve 2 left" ]]
  [ "$(jq -r .reserve .framer/progress.json)" = 2 ]
  fr hold >/dev/null
  run fr status
  [[ $output == *"build 0/4 closed, reserve 2 left, held" ]]
}

# --- inbox: commands from the viewer page (testFramer-own.128) ---

inline() { printf '%s\t2026-12-04T14:05:00\t%s\t%s\n' "$1" "$2" "$3" >> .framer/inbox.tsv; }

@test "inbox wait: prints each new page command, marks it seen and exits" {
  planned 5
  inline c1 - go
  inline c2 pick:cut ok
  run timeout 120 env FRAMER_INBOX_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "inbox c1 - go" ]
  [ "${lines[1]}" = "inbox c2 pick:cut ok" ]
  [ "$(cut -f1,2 .framer/inbox-state.tsv | paste -sd' ')" = "$(printf 'c1\tseen c2\tseen')" ]
  [ ! -e .framer/logs/inbox.pid ]
}

@test "inbox wait: waits for a line that arrives later, and never prints one twice" {
  planned 5
  inline c1 - go
  fr inbox wait >/dev/null
  FRAMER_INBOX_POLL=1 timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/w.out" &
  local pid=$!
  pid_file .framer/logs/inbox.pid
  kill -0 "$pid"
  kill -0 "$(cat .framer/logs/inbox.pid)"
  inline c2 bead:framer-e2e accept
  wait "$pid"
  [ "$(cat "$BATS_TEST_TMPDIR/w.out")" = "inbox c2 bead:framer-e2e accept" ]
}

@test "inbox wait: stops after FRAMER_INBOX_WAIT seconds with no line" {
  planned 5
  run timeout 120 env FRAMER_INBOX_POLL=1 FRAMER_INBOX_WAIT=2 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$status" -eq 0 ]
  [ "$output" = "inbox idle for 2 s, start another" ]
}

@test "inbox wait: turns itself off once the stage is done" {
  built 31
  bd close framer-cap-entry framer-cap-auth framer-e2e framer-api-orders --reason x >/dev/null </dev/null
  bd close framer-run --reason x >/dev/null </dev/null
  run timeout 120 env FRAMER_INBOX_POLL=1 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait
  [ "$output" = "inbox off, stage done" ]
  [ ! -e .framer/logs/inbox.pid ]
}

@test "inbox wait: a second watcher replaces the first, and inbox stop ends it" {
  planned 5
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/a1.out" &
  local a1=$! _
  # Under a parallel suite a watcher can take over 2 s to write its pid.
  # The second must start after the first has, or each stops the other.
  for _ in $(seq 200); do [ "$(cat .framer/logs/inbox.pid 2>/dev/null)" = "$a1" ] && break; sleep 0.1; done
  FRAMER_INBOX_POLL=37 bash "$W/.claude/skills/framer-run/framer.sh" inbox wait > "$BATS_TEST_TMPDIR/a2.out" &
  local a2=$!
  for _ in $(seq 200); do kill -0 "$a1" 2>/dev/null || break; sleep 0.1; done
  for _ in $(seq 200); do [ -s "$BATS_TEST_TMPDIR/a1.out" ] && [ "$(cat .framer/logs/inbox.pid 2>/dev/null)" = "$a2" ] && break; sleep 0.1; done
  run kill -0 "$a1"
  [ "$status" -ne 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/a1.out")" = "inbox stopped" ]
  [ "$(cat .framer/logs/inbox.pid)" = "$a2" ]
  local nap
  nap=$(nap_of "$a2")
  run fr inbox stop
  [ "$output" = "inbox watcher $a2 stopped" ]
  gone "$nap"
  [ ! -e .framer/logs/inbox.pid ]
  run fr inbox stop
  [ "$output" = "no inbox watcher running" ]
}

@test "suite: teardown_suite stops and names a framer.sh inbox wait a test left running" {
  local d=$BATS_TEST_TMPDIR/suite
  mkdir -p "$d"
  cp "$BATS_TEST_DIRNAME/setup_suite.bash" "$d/"
  printf 'for _ in $(seq 120); do sleep 1; done\n' > "$d/framer.sh"
  cat > "$d/leak.bats" <<'BATS'
@test "leaks a watcher" {
  cd "$BATS_TEST_TMPDIR"
  setsid bash "$BATS_TEST_DIRNAME/framer.sh" inbox wait > /dev/null 2>&1 < /dev/null &
  echo $! > "$BATS_TEST_DIRNAME/leak.pid"
}
BATS
  run bats "$d/leak.bats"
  echo "$output"
  [[ $output == *"not ok 2 teardown_suite"* ]]
  [[ $output == *"teardown_suite: a test left framer.sh inbox wait"* ]]
  pid=$(cat "$d/leak.pid")
  for _ in $(seq 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  ! kill -0 "$pid" 2>/dev/null
}

@test "inbox done: records the reply as one line, and open lists what's seen but not done" {
  planned 5
  inline c1 - go
  inline c2 pick:cut ok
  fr inbox wait >/dev/null
  run fr inbox open
  [ "$output" = "$(printf 'inbox c1 - go\ninbox c2 pick:cut ok')" ]
  printf 'Plan approved.\tThe build starts.\nsecond line\n' | fr inbox done c1
  run fr inbox open
  [ "$output" = "inbox c2 pick:cut ok" ]
  [ "$(grep -P '^c1\tdone\t' .framer/inbox-state.tsv | cut -f4)" = "Plan approved. The build starts." ]
  fr inbox done c2 cut set to e2e+api
  [ "$(grep -P '^c2\tdone\t' .framer/inbox-state.tsv | cut -f4)" = "cut set to e2e+api" ]
  run fr inbox done c9 nope
  [ "$status" -eq 1 ]
  [[ $output == *"no command c9"* ]]
}

@test "progress: carries the raw step, the beads awaiting read and the one Frank is reading live" {
  built 31
  bd update framer-cap-entry --status in_progress --add-label awaiting-read >/dev/null </dev/null
  bd update framer-e2e --status in_progress --add-label awaiting-read >/dev/null </dev/null
  mkdir -p .framer/logs
  date +%s > .framer/logs/gate-framer-cap-entry.start
  fr status >/dev/null
  run jq -c '[.step, .awaiting, .live]' .framer/progress.json
  [ "$output" = '["build",["framer-cap-entry","framer-e2e"],"framer-cap-entry"]' ]
}
