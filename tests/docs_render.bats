#!/usr/bin/env bats
# Docs that keep up with the merges, a wrap that never waits on a docs
# backlog, and no merge after the stop (testFramer-own.150, .167). In run 9
# the docs agent ran one pass per merge, the docs lagged about a minute a
# merge, wrap's docs ran 10 minutes past CHECK_STOP, and the gate merged a
# bead after wrap had deferred it.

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
  cp -R "$root/skills/framer-run" "$root/skills/framer-gate" "$root/skills/framer-work" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$base/.framer/"
  mkdir -p "$base/.framer/templates"
  cp "$root/templates/framer/templates/"*.md "$base/.framer/templates/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  git -C "$base" add .claude .framer
  git -C "$base" commit -qm "install rig"
  cat > "$BATS_FILE_TMPDIR/plan.json" <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "a", "id": "framer-unit-a", "title": "Unit a", "labels": ["test", "layer:unit"], "priority": 2, "description": "x\n\nFiles: harness/unit/test_a.py"},
  {"key": "b", "id": "framer-unit-b", "title": "Unit b", "labels": ["test", "layer:unit"], "priority": 2, "description": "x\n\nFiles: harness/unit/test_b.py"},
  {"key": "c", "id": "framer-unit-c", "title": "Unit c", "labels": ["test", "layer:unit"], "priority": 2, "description": "x\n\nFiles: harness/unit/test_c.py"}],
 "edges": [
  {"from_key": "a", "to_key": "run", "type": "parent-child"},
  {"from_key": "b", "to_key": "run", "type": "parent-child"},
  {"from_key": "c", "to_key": "run", "type": "parent-child"}]}
EOF
  (cd "$base" && bd create --graph "$BATS_FILE_TMPDIR/plan.json" >/dev/null </dev/null)
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base SKILLS="$root/skills"
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }
envset() { echo "$1=$2" >> .framer/run.env; }
ago() { echo $(( $(date +%s) - $1 * 60 - 20 )); }
status_of() { bd show "$1" --json </dev/null | jq -r '.[0].status'; }

# branch <bead>: a bead branch with one test file, two test functions.
branch() {
  local f=harness/unit/test_${1##*-}.py
  git checkout -qb "bead/$1"
  mkdir -p harness/unit
  printf 'def test_one():\n    assert 1\n\ndef test_two():\n    assert 2\n' > "$f"
  git add "$f" && git commit -qm "$1"
  git checkout -q main
}

# merged <bead> <minute> [auto|live]: the bead merged at T+minute, closed,
# and its gate event logged, the way framer-gate's close step leaves it.
merged() {
  local sha ev=${3:-auto}
  branch "$1"
  git merge -q --no-ff -m "Merge $1: Unit ${1##*-}" "bead/$1"
  sha=$(git rev-parse --short HEAD)
  bd update "$1" --set-metadata merged_minute="$2" --set-metadata claimed_minute=$(( $2 - 4 )) >/dev/null </dev/null
  bd close "$1" --reason "merged $sha" >/dev/null </dev/null
  mkdir -p .framer/briefs
  printf '# Brief: %s\nProves: unit %s adds up, per doc-1\nOracle: doc-1\nBreak: sut/a.py:3 drop the add\nFails: test_one\nMessage: expected 2\nGuesses:\n- none\n' "$1" "${1##*-}" > ".framer/briefs/$1.md"
  bash .claude/skills/framer-gate/gate-log.sh "$ev" --framer "$W/.framer" --id "$1" --t "$2" --sha "$sha" --title "Unit ${1##*-}" --suite none --depth "$ev" >/dev/null
}

# The docs at go: the plan BUILD renders from, and the guide and questions
# the docs agent edits. BUILD.md itself is only rendered (testFramer-y7n.4).
build_md() {
  cp "$BATS_FILE_TMPDIR/plan.json" .framer/plan.json
  cp "$SKILLS/../templates/framer/guide.md" .framer/guide.md
  cp "$SKILLS/../templates/framer/questions.md" .framer/questions.md
}

# --- docs-render: BUILD whole from facts at each merge ---

@test "docs-render: after three merges the docs name each one, BUILD rows show it merged, and docs-stale prints nothing" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  merged framer-unit-b 8 live
  merged framer-unit-c 12
  run fr docs-stale
  [ "$status" -eq 1 ]
  run fr docs-render
  [ "$status" -eq 0 ]
  run fr docs-stale
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -qF '| **Done** | Unit a (framer-unit-a) |' .framer/BUILD.md
  # A bead with no planned row gets a Done row with its brief's Proves and Checks, and a note.
  grep -qE '^\| \*\*Done\*\* \| Unit c \(framer-unit-c\) \| unit c adds up, per doc-1 \| doc-1 \| 2 \|' .framer/BUILD.md
  grep -qF -- '- **Unit c (framer-unit-c):**' .framer/BUILD.md
  # The read queue holds the two auto merges in order, and its sentence counts them.
  grep -qF '| **Unread** | Unit a (framer-unit-a) | 5 |' .framer/BUILD.md
  grep -qF '| **Unread** | Unit c (framer-unit-c) | 12 |' .framer/BUILD.md
  ! grep -qF '| **Unread** | Unit b (framer-unit-b)' .framer/BUILD.md
  grep -q '^Of the merged beads, 2 went in on their checks alone, without waiting for the user, and the user has read 0 of them since' .framer/BUILD.md
  # The merge timeline has a row with each merge commit and a Gantt bar.
  for b in a b c; do
    sha=$(git log main --merges -F --grep="Merge framer-unit-$b: " --format=%h -1)
    grep -qF "\`$sha\`" .framer/BUILD.md
    grep -qE "^  framer-unit-$b :[0-9]+, [0-9]+$" .framer/BUILD.md
  done
  grep -q '^Updated: T+[0-9]* after framer-unit-c, 3 of 3 beads merged' .framer/guide.md
  grep -q '^Updated: T+[0-9]* after framer-unit-c. Merged: framer-unit-a framer-unit-b framer-unit-c' .framer/questions.md
  # BUILD.md passes the queue and status checks the docs agent used to fix by hand.
  run fr docs-check BUILD
  [[ $output != *"Read queue"* ]]
  [[ $output != *"status word"* ]]
}

@test "docs-render: a read event flips the queue row to Read, and a rerun changes nothing" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  fr docs-render >/dev/null
  bash .claude/skills/framer-gate/gate-log.sh read --framer "$W/.framer" --id framer-unit-a --t 9 >/dev/null
  fr docs-render >/dev/null
  grep -qF '| **Read** | Unit a (framer-unit-a) | 5 |' .framer/BUILD.md
  grep -q '^Of the merged beads, 1 went in on its checks alone, without waiting for the user, and the user has read it since' .framer/BUILD.md
  cp .framer/BUILD.md before.md
  fr docs-render >/dev/null
  cmp before.md .framer/BUILD.md
}

# testFramer-own.170: an auto-merged capability goes first in the queue,
# marked as one, with its cached "explain this capability" summary.
@test "docs-render: an auto-merged capability queues first, marked, with its summary once it's cached" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  bd create --id framer-cap-auth --title "Capability: auth" -l capability -d "x" >/dev/null </dev/null
  git checkout -qb bead/framer-cap-auth && mkdir -p harness/support && echo x > harness/support/auth.sh
  git add harness && git commit -qm auth && git checkout -q main
  git merge -q --no-ff -m "Merge framer-cap-auth: Capability: auth" bead/framer-cap-auth
  bd close framer-cap-auth --reason merged >/dev/null </dev/null
  printf 'Proves: login gives each bead a token\nBreak: harness/support/auth.sh:1\n' > .framer/briefs/framer-cap-auth.md
  bash .claude/skills/framer-gate/gate-log.sh auto --framer "$W/.framer" --id framer-cap-auth --t 9 --sha x --title auth --suite none --kind capability >/dev/null
  fr docs-render >/dev/null
  run grep -E '^\| \*\*(Unread|Read)\*\* \|' .framer/BUILD.md
  echo "$output"
  [[ ${lines[0]} == '| **Unread** | Capability: auth (framer-cap-auth) | 9 | Summary pending [claude] |'* ]]
  [[ ${lines[1]} == '| **Unread** | Unit a (framer-unit-a) | 5 |'* ]]
  mkdir -p .framer/explain
  printf 'auth gives every test a token named for its bead. It logs in once per bead.\n' > .framer/explain/framer-cap-auth.md
  fr docs-render >/dev/null
  grep -qF '| **Unread** | Capability: auth (framer-cap-auth) | 9 | auth gives every test a token named for its bead. |' .framer/BUILD.md
  grep -qF -- '- **Capability: auth (framer-cap-auth):** Summary: auth gives every test a token named for its bead. It logs in once per bead.' .framer/BUILD.md
  run fr docs-check BUILD
  [[ $output != *"Read queue"* ]]
  [[ $output != *"Capability:"* ]]
}

@test "docs-render: copies each reserve.log line into the Reserve section's pulls block" {
  envset BUILD_START "$(ago 20)"
  build_md
  printf 'pulled in Unit c at T+9, estimate 6 min, 0 left\nfrom survivor m1: x\n' > .framer/reserve.log
  fr docs-render >/dev/null
  run fr docs-check BUILD
  [[ $output != *"reserve pull"* ]]
  grep -qx 'pulled in Unit c at T+9, estimate 6 min, 0 left' .framer/BUILD.md
}

# testFramer-y7n.4: BUILD.md is rendered whole from facts and prose records.
# Run 12's BUILD said "0 merged so far" beside 10 Done rows, since the docs
# agent typed the glance row and no render ever moved it.
@test "docs-render: BUILD is rendered whole, so a hand edit is gone and a prose record stays" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  fr docs-render >/dev/null
  grep -qF '| **Done** | Merges | 1 merged: capability 0, test 1 |' .framer/BUILD.md
  grep -qF '| **Planned** | Unit b (framer-unit-b) |' .framer/BUILD.md
  run fr prose write BUILD --id layers --slot "Harness layers/lead" --text "harness/run starts each layer from one command."
  [ "$status" -eq 0 ]
  echo "hand edit" >> .framer/BUILD.md
  sed -i 's/^| \*\*Done\*\* | Merges | 1 merged/| **Pending** | Merges | 0 merged/' .framer/BUILD.md
  merged framer-unit-b 8
  fr docs-render >/dev/null
  grep -qF 'harness/run starts each layer from one command.' .framer/BUILD.md
  ! grep -qF 'hand edit' .framer/BUILD.md
  grep -qF '| **Done** | Merges | 2 merged: capability 0, test 2 |' .framer/BUILD.md
  grep -qF '| **Done** | Unit b (framer-unit-b) |' .framer/BUILD.md
  # todo lists what the docs agent has left, never the slot it filled.
  run fr prose todo BUILD
  [ "$status" -eq 1 ]
  [[ $output == *"BUILD slot '/one-line': no record"* ]]
  [[ $output != *"Harness layers/lead"* ]]
}

@test "docs-final: BUILD passes docs-check's structure checks, leaving only the prose the agent owes" {
  envset BUILD_START "$(ago 80)"
  envset CHECK_STOP 75
  build_md
  merged framer-unit-a 5
  merged framer-unit-b 8 live
  wrap_files
  printf 'pulled in Unit c at T+9, estimate 6 min, 0 left\n' > .framer/reserve.log
  mkdir -p harness/support/auth harness/unit harness/results
  printf '"""Log in once per bead and hand each test a token."""\n\n\ndef token(bead):\n    return bead\n' > harness/support/auth/auth.py
  printf '#!/usr/bin/env bash\n# Tool: pytest\nexec pytest "$@"\n' > harness/unit/run
  printf '{"result": "pass", "layers": [{"layer": "unit", "result": "pass", "tests": 4, "skipped": 0, "seconds": 1}]}\n' > harness/results/summary.json
  export FRAMER_RENDER_NO_REFRESH=1
  run fr docs-final
  [ "$status" -eq 0 ]
  B=.framer/BUILD.md
  grep -qF '| **Done** | unit | pytest | 4 test runs |' "$B"
  grep -qF '| **Done** | harness/support/auth | `token` | [auth.py:4](../harness/support/auth/auth.py#L4) |' "$B"
  grep -qF -- '- **harness/support/auth:** Log in once per bead and hand each test a token.' "$B"
  grep -qF '| **Red** | Unit a (framer-unit-a) | sut/a.py:3 drop the add | `expected 2` | [brief](briefs/framer-unit-a.md) |' "$B"
  grep -qF '| **Found** | Gain | +15 lines | +15.0 points | [gain.md](gain.md) |' "$B"
  grep -q '^### Per risk module$' "$B"
  grep -qF 'Minutes count from the start of the build. The first merge landed at minute 5 and the last at minute 8. New work stopped at minute 75. 2 merged.' "$B"
  run fr docs-check BUILD
  echo "$output"
  [ "$status" -eq 1 ]
  [ -z "$(grep -v '^docs/prose/BUILD.json: slot ' <<<"$output")" ]
}

@test "docs-render: calls that land while a render runs fold into one more render, and the last state wins" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  export FRAMER_RENDER_DELAY=1
  pids=()
  for _ in 1 2 3 4 5 6; do fr docs-render >/dev/null & pids+=($!); done
  merged framer-unit-b 7
  fr docs-render >/dev/null & pids+=($!)
  for p in "${pids[@]}"; do wait "$p"; done
  n=$(grep -c ' render ' .framer/logs/docs-render.log)
  [ "$n" -ge 1 ]
  [ "$n" -le 3 ]
  run fr docs-stale
  [ "$status" -eq 0 ]
}

@test "post-merge: starts the docs render, and the docs show the merge within 30 s" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  t0=$(date +%s)
  fr post-merge framer-unit-a >/dev/null
  until fr docs-stale >/dev/null 2>&1 || [ $(( $(date +%s) - t0 )) -ge 30 ]; do sleep 0.5; done
  run fr docs-stale
  [ "$status" -eq 0 ]
  # Let the other background jobs let go of their locks before the test ends.
  flock -w 60 .framer/logs/precheck.lock true
  flock -w 60 .framer/logs/docs-render.lock true
  mkdir -p .framer/logs/mutation/inc
  flock -w 60 .framer/logs/mutation/inc/lock true
}

@test "docs-stale --prose: names merges the docs agent's last line doesn't cover" {
  envset BUILD_START "$(ago 20)"
  build_md
  merged framer-unit-a 5
  merged framer-unit-b 8
  # Before the agent's first line, every merge is stale.
  run fr docs-stale --prose
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf 'prose lacks framer-unit-a\nprose lacks framer-unit-b')" ]
  mkdir -p .framer/logs
  echo "$(date +%s) docs current: framer-unit-a" >> .framer/logs/docs.log
  run fr docs-stale --prose
  [ "$status" -eq 1 ]
  [ "$output" = "prose lacks framer-unit-b" ]
  echo "$(date +%s) docs current: framer-unit-a framer-unit-b" >> .framer/logs/docs.log
  run fr docs-stale --prose
  [ "$status" -eq 0 ]
}

# --- wrap: one final pass from the final state, under a budget ---

wrap_files() {
  cat > .framer/gain.md <<'EOF'
# Coverage gain

The harness adds 15 lines, +15.0 points: 30.0% before, 45.0% after.

| Run | Lines | Percent |
|---|---|---|
| Before: the SUT's own tests | 30 of 100 | 30.0% |
| Harness alone | 40 of 100 | 40.0% |
| After: both | 45 of 100 | 45.0% |
| Gain | +15 lines | +15.0 points |

## Branches

Branches: 10.0% before, 20.0% after, +10.0 points.
EOF
  printf '# 1 in all, 1 turned into tests (1 killed, 0 survived the kill check), 0 accepted, 0 killed by other tests, 0 left\nid\tfile\tline\tchange\tclass\tstate\tbead\twhy\nm.x__mutmut_1\tsut/a.py\t3\t+ -> -\tbehavior\ttest-killed\tframer-unit-a\tkilled by test_one\n' > .framer/survivors.tsv
  printf '# Estimates are the planner'"'"'s guess until 2 test beads merge.\nrank\tid\tstate\testimate\ttitle\treason\n1\tframer-unit-c\tmerged\t6\tUnit c\t\n' > .framer/reserve.tsv
}

@test "docs-final: renders BUILD's tables and PRESENT whole from the final state in seconds, prose slots left marked" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  merged framer-unit-b 8 live
  wrap_files
  # framer.sh reserve and survivors would rewrite the fixtures from beads.
  export FRAMER_RENDER_NO_REFRESH=1
  t0=$(date +%s)
  run fr docs-final
  [ "$status" -eq 0 ]
  [ $(( $(date +%s) - t0 )) -lt 20 ]
  [[ $output == *"docs-final: BUILD and PRESENT tables rendered"* ]]
  [ -f .framer/PRESENT.md ]
  grep -qF '1 merged on their checks alone, 1 read by the user before merging, 0 of 1 read since' .framer/PRESENT.md
  grep -qF '`m.x__mutmut_1`' .framer/PRESENT.md
  grep -qF '| **Done** | Unit c (framer-unit-c) |' .framer/PRESENT.md
  grep -qF '| **Done** | Harness alone | 40 of 100 | 40.0% | [gain.md](gain.md) |' .framer/BUILD.md
  grep -qF '_Not written yet. The docs agent writes this at the end of the run._' .framer/PRESENT.md
  run fr docs-check BUILD PRESENT
  [[ $output != *"Survivors table"* ]]
  [[ $output != *"gate counts"* ]]
  [[ $output != *"reserve.tsv has no row"* ]]
  [[ $output != *"from gain.md isn't shown"* ]]
  # The docs pass writes records, never the markdown, and a second run
  # renders them again (testFramer-y7n).
  run fr prose write PRESENT --id start --slot "Start it/lead" --text "Nothing needs to be up first."
  [ "$status" -eq 0 ]
  grep -qF 'Nothing needs to be up first.' .framer/PRESENT.md
  echo "hand edit" >> .framer/PRESENT.md
  fr docs-final >/dev/null
  grep -qF 'Nothing needs to be up first.' .framer/PRESENT.md
  ! grep -qF 'hand edit' .framer/PRESENT.md
}

@test "docs-final --close: a section the budget cut says so in one line, and no marker is left" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  wrap_files
  export FRAMER_RENDER_NO_REFRESH=1
  fr docs-final >/dev/null
  run fr docs-final --close
  [ "$status" -eq 0 ]
  ! grep -qF '_Not written yet. The docs agent writes this at the end of the run._' .framer/PRESENT.md
  grep -qF 'Not written: the docs agent ran out of its time budget [claude].' .framer/PRESENT.md
}

@test "docs-final --close in a replay says the replay doesn't write the section, not that the budget cut it" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  wrap_files
  export FRAMER_RENDER_NO_REFRESH=1
  printf 'REPLAY_FROM=test-wce-12/after-approve\n' > .framer/replay.env
  fr docs-final >/dev/null
  run fr docs-final --close
  [ "$status" -eq 0 ]
  ! grep -qF '_Not written yet. The docs agent writes this at the end of the run._' .framer/PRESENT.md
  grep -qF "Not written in this replay. A replay reruns the run's scripted steps, not the docs agent." .framer/PRESENT.md
  ! grep -qF 'ran out of its time budget' .framer/PRESENT.md
}

@test "wrap-left: seconds left to CHECK_STOP plus WRAP_MINUTES" {
  envset BUILD_START "$(ago 76)"
  envset CHECK_STOP 75
  envset WRAP_MINUTES 10
  run fr wrap-left
  [ "$status" -eq 0 ]
  [[ $output =~ ^wrap:\ ([0-9]+)\ s\ left,\ done\ by\ T\+85$ ]]
  s=${BASH_REMATCH[1]}
  [ "$s" -gt 400 ]
  [ "$s" -le 540 ]
}

@test "docs-wait: returns when the docs agent logs its wrap line, or at the budget" {
  mkdir -p .framer/logs
  envset BUILD_START "$(ago 76)"
  t0=$(date +%s)
  run fr docs-wait 2
  [ "$output" = "docs-wait: budget of 2 s reached" ]
  [ $(( $(date +%s) - t0 )) -lt 6 ]
  ( sleep 1; echo "$(date +%s) wrap docs done: x" >> .framer/logs/docs.log ) &
  run fr docs-wait 30
  [ "$output" = "docs-wait: wrap docs done" ]
  wait
}

# --- no merge after the stop (testFramer-own.167) ---

@test "merge: before CHECK_STOP merges the branch into main" {
  envset BUILD_START "$(ago 20)"
  branch framer-unit-a
  run fr merge framer-unit-a bead/framer-unit-a
  [ "$status" -eq 0 ]
  git log main --merges -F --grep='Merge framer-unit-a: ' --format=%h -1 | grep -q .
}

@test "merge: at CHECK_STOP refuses, main unchanged, the bead deferred with not merged, stop reached" {
  envset BUILD_START "$(ago 76)"
  bd update framer-unit-a --claim --add-label awaiting-read >/dev/null </dev/null
  branch framer-unit-a
  head=$(git rev-parse main)
  run fr merge framer-unit-a bead/framer-unit-a
  [ "$status" -eq 3 ]
  [[ $output == "not merged, stop reached at T+76"* ]]
  [ "$(git rev-parse main)" = "$head" ]
  [ "$(status_of framer-unit-a)" = deferred ]
  bd show framer-unit-a </dev/null | grep -q 'not merged, stop reached at T+76'
}

@test "merge: wrap started between accept and merge leaves main unmerged (run 9 F13)" {
  envset BUILD_START "$(ago 74)"
  bd update framer-unit-a --claim --add-label awaiting-read >/dev/null </dev/null
  branch framer-unit-a
  head=$(git rev-parse main)
  # Wrap's first step marks the stop, then the gate tries the accepted merge.
  fr park >/dev/null
  run fr merge framer-unit-a bead/framer-unit-a
  [ "$status" -eq 3 ]
  [ "$(git rev-parse main)" = "$head" ]
  [ "$(status_of framer-unit-a)" = deferred ]
}

@test "park: a bead awaiting read at the stop is deferred, not merged, stop reached" {
  envset BUILD_START "$(ago 76)"
  bd update framer-unit-a --claim --add-label awaiting-read >/dev/null </dev/null
  run fr park
  [[ $output == *framer-unit-a* ]]
  [ "$(status_of framer-unit-a)" = deferred ]
  bd show framer-unit-a </dev/null | grep -q 'not merged, stop reached'
  [ -f .framer/logs/wrap.started ]
}

snippet() {
  NAME=$2 awk '
    !on && $0 ~ /^ *```bash / { t = $0; sub(/^ */, "", t); if (t == "```bash " ENVIRON["NAME"]) { on = 1; ind = length($0) - length(t); next } }
    on && $0 ~ /^ *```$/ { exit }
    on { print substr($0, ind + 1) }' "$SKILLS/$1/SKILL.md"
}

@test "gate merge snippet: refuses after the stop in bash and zsh, merges before it" {
  envset BUILD_START "$(ago 76)"
  branch framer-unit-a
  head=$(git rev-parse main)
  for sh in bash zsh; do
    command -v "$sh" >/dev/null || continue
    run "$sh" -c "ID=framer-unit-a; BR=bead/framer-unit-a; ROOT=$W; $(snippet framer-gate merge)"
    [ "$status" -eq 3 ]
    [[ $output == "not merged, stop reached"* ]]
  done
  [ "$(git rev-parse main)" = "$head" ]
  envset BUILD_START "$(ago 10)"
  bash -c "ID=framer-unit-b; BR=bead/framer-unit-a; ROOT=$W; $(snippet framer-gate merge)" >/dev/null
  [ "$(git rev-parse main)" != "$head" ]
}

# Run 10's TRACE had no verdicts, yet PRESENT said "0 of 23 harness tests
# are redundant" (testFramer-own.183).
@test "docs-final: PRESENT says redundancy is not measured when TRACE has no verdict, never a count of 0" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  wrap_files
  export FRAMER_RENDER_NO_REFRESH=1
  h=$'file\ttest\tdriver\tproves\toracle\tkind\tlines\tbranches\tonly\treruns_passed\treruns_run\tkills\tkills_run\tkilled\tunique_kills\tonly_branches\tverdict\tflag'
  {
    echo "$h"
    printf 'harness/unit/test_a.py\ttest_one\tstake 1\tp\tdoc-1\tspec\t\t\t\t\t\t\t\t\t\t\tnot measured\t\n'
    printf 'harness/unit/test_a.py\ttest_two\tstake 1\tp\tdoc-1\tspec\t\t\t\t\t\t\t\t\t\t\tnot measured\t\n'
  } > harness/trace.tsv
  printf '# Why each test exists\n\n## Redundancy\n' > harness/TRACE.md
  run fr docs-final
  [ "$status" -eq 0 ]
  P=.framer/PRESENT.md
  grep -qF 'Not measured. None of the 2 harness tests has a redundancy verdict' "$P"
  ! grep -q 'of 2 harness tests .* redundant, with' "$P"
  # One measured, one not: the count covers the measured one and says so.
  sed -i '3s/\tnot measured\t$/\tkeep\t/' harness/trace.tsv
  rm "$P"
  run fr docs-final
  grep -qF '0 of the 1 measured harness tests are redundant, with no unique kill and no unique line or branch. Not measured for 1 of 2, since a TRACE measure is missing.' "$P"
  run fr docs-check PRESENT
  [[ $output != *"redundancy count"* ]]
}

# Run 10's PRESENT Lines row showed gain.md's branch counts, since the
# Branches table's rows matched last (testFramer-own.182).
@test "docs-final: PRESENT's Lines row reads gain.md's line table, not its branch table" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  wrap_files
  printf '\n| Run | Branches | Percent |\n|---|---|---|\n| Before: the SUT'"'"'s own tests | 10 of 50 | 20.0%% |\n| Harness alone | 12 of 50 | 24.0%% |\n| After: both | 20 of 50 | 40.0%% |\n' >> .framer/gain.md
  export FRAMER_RENDER_NO_REFRESH=1
  run fr docs-final
  [ "$status" -eq 0 ]
  grep -qF '| **Found** | Lines | 30 of 100, 30.0% | 40 of 100, 40.0% | 45 of 100, 45.0% | +15 |' .framer/PRESENT.md
}

@test "docs-final: PRESENT lists each redundant test, and each mutants can't distinguish, with an Explore link (testFramer-own.174)" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  merged framer-unit-b 8
  wrap_files
  export FRAMER_RENDER_NO_REFRESH=1
  h=$'file\ttest\tdriver\tproves\toracle\tkind\tlines\tbranches\tonly\treruns_passed\treruns_run\tkills\tkills_run\tkilled\tunique_kills\tonly_branches\tverdict\tflag'
  {
    echo "$h"
    printf 'harness/unit/test_a.py\ttest_one\tstake 1\tp\tdoc-1\tspec\t3\t1\t2\t3\t3\t4\t9\tm1,m2\t2\t1\tkeep\t\n'
    printf 'harness/unit/test_a.py\ttest_two\tstake 1\tp\tdoc-1\tspec\t3\t1\t0\t3\t3\t2\t9\tm1,m2\t0\t0\tredundant\t\n'
    printf "harness/unit/test_b.py\ttest_one\tstake 1\tp\tdoc-1\tspec\t3\t1\t1\t3\t3\t1\t9\tm1\t0\t0\tkeep\tmutants can't distinguish it from unit/test_a.py::test_one\n"
  } > harness/trace.tsv
  printf '# Why each test exists\n\n## Redundancy\n' > harness/TRACE.md
  run fr docs-final
  [ "$status" -eq 0 ]
  P=.framer/PRESENT.md
  grep -q '^## Redundant tests' "$P"
  grep -qF '1 of 3 harness tests is redundant' "$P"
  grep -qF '| **Found** | [`harness/unit/test_a.py::test_two`](viewer/index.html#explore/test/harness/unit/test_a.py::test_two) | 2 | 0 | 0, 0 | redundant | [TRACE.md](../harness/TRACE.md#redundancy) |' "$P"
  grep -qF '| **Open** | [`harness/unit/test_b.py::test_one`](viewer/index.html#explore/test/harness/unit/test_b.py::test_one) | 1 | 0 | 1, 0 | mutants can'"'"'t distinguish it from [`harness/unit/test_a.py::test_one`](viewer/index.html#explore/test/harness/unit/test_a.py::test_one) | [TRACE.md](../harness/TRACE.md#redundancy) |' "$P"
  ! grep -qF '| [`harness/unit/test_a.py::test_one`]' "$P"
  run fr docs-check PRESENT
  [[ $output != *"Redundant tests"* ]]
  [[ $output != *"test_two"* ]]
  [[ $output != *"test_b.py::test_one"* ]]
  [[ $output != *"#redundancy"* ]]
}

# A test a mutation run deselected lowers the after score, so PRESENT names
# it next to the measures, as gain.md does (testFramer-own.196).
@test "docs-final: PRESENT names each test the mutation runs left out, with its reason" {
  envset BUILD_START "$(ago 80)"
  build_md
  merged framer-unit-a 5
  wrap_files
  cat >> .framer/gain.md <<'GAIN'

## Mutation on the risk modules

Over all 100 meaningful mutants: before 5 killed, 5.0%. After 10 to 14 killed, 10.0% to 14.0%.

Where the harness runs: 10 of 40 killed, 25.0%, against 5 before, 12.5%. This is the harness's strength on the code it reaches, not the whole score.

### Tests the mutation runs left out

The mutation runs left out 1 harness test after it broke a run's clean baseline, so the after score ran without it and reads low.

| Test | Left out by | Reason |
|---|---|---|
| `harness/e2e/test_export.py::test_writes_json` | the job at merge 7 | assert ['null'] == ['1'] |
GAIN
  export FRAMER_RENDER_NO_REFRESH=1
  run fr docs-final
  [ "$status" -eq 0 ]
  P=.framer/PRESENT.md
  # testFramer-a8z: the whole score leads, the reached rate follows, labelled.
  grep -qF '| **Found** | Mutants killed | 5 of 100, 5.0% | see gain.md | 10 to 14 of 100, 10.0% to 14.0% | +5 to +9 |' "$P"
  grep -qF '| **Found** | Mutants killed where the harness runs | 5 of 40, 12.5% | see gain.md | 10 of 40, 25.0% | +5 |' "$P"
  grep -qF 'The mutation runs left out 1 harness test after it broke a run'"'"'s clean baseline, so the after score ran without it and reads low.' "$P"
  # testFramer-1mq.5: a sentence with the test linked, since a PRESENT table needs the template's columns.
  grep -qF 'Left out: [`test_writes_json`](viewer/index.html#explore/test/harness/e2e/test_export.py::test_writes_json), by the job at merge 7, failing with `assert ['"'"'null'"'"'] == ['"'"'1'"'"']`.' "$P"
  ! grep -qF '| Test | Left out by | Reason |' "$P"
  run fr docs-check PRESENT
  [[ $output != *"from gain.md isn't shown"* ]]
  [[ $output != *"gives no themes"* ]]
}
