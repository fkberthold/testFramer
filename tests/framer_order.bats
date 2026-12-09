#!/usr/bin/env bats
# Dispatch order in framer-run's helper and the pick snippet in the
# framer-gate skill, run against beads in a working repo built by
# setup_framer.sh. Together they decide the merge order, and the merge order
# decides how soon the first test can start (testFramer-own.62).

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  # The fixture plan's shape: entry, the lifecycle the first test waits on,
  # an API runner off that chain, the first test and one API test.
  cat > "$BATS_FILE_TMPDIR/plan.json" <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: entry", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/run"},
  {"key": "arun", "id": "framer-cap-api-runner", "title": "Capability: API runner", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/api/run"},
  {"key": "life", "id": "framer-cap-lifecycle", "title": "Capability: lifecycle", "labels": ["capability"], "priority": 0, "description": "x\n\nFiles: harness/support/lifecycle/"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E", "labels": ["test", "layer:e2e"], "priority": 0, "description": "x\n\nFiles: harness/e2e/"},
  {"key": "api", "id": "framer-api-orders", "title": "API orders", "labels": ["test", "layer:api"], "priority": 2, "description": "x\n\nFiles: harness/api/test_orders.py"},
  {"key": "apib", "id": "framer-api-refunds", "title": "API refunds", "labels": ["test", "layer:api"], "priority": 2, "description": "x\n\nFiles: harness/api/test_refunds.py"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "arun", "to_key": "run", "type": "parent-child"},
  {"from_key": "life", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "api", "to_key": "run", "type": "parent-child"},
  {"from_key": "apib", "to_key": "run", "type": "parent-child"},
  {"from_key": "arun", "to_key": "entry", "type": "blocks"},
  {"from_key": "life", "to_key": "entry", "type": "blocks"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"},
  {"from_key": "e2e", "to_key": "life", "type": "blocks"},
  {"from_key": "api", "to_key": "entry", "type": "blocks"},
  {"from_key": "api", "to_key": "life", "type": "blocks"},
  {"from_key": "api", "to_key": "arun", "type": "blocks"},
  {"from_key": "apib", "to_key": "entry", "type": "blocks"},
  {"from_key": "apib", "to_key": "life", "type": "blocks"},
  {"from_key": "apib", "to_key": "arun", "type": "blocks"}]}
EOF
  (cd "$base" && bd create --graph "$BATS_FILE_TMPDIR/plan.json" >/dev/null </dev/null)
  export HOME XDG_CONFIG_HOME
  export BASE=$base SKILLS="$root/skills"
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

# Print the fenced block in a SKILL.md whose opening fence is "```bash <name>",
# with the list indent removed.
snippet() {
  NAME=$2 awk '
    !on && $0 ~ /^ *```bash / { t = $0; sub(/^ */, "", t); if (t == "```bash " ENVIRON["NAME"]) { on = 1; ind = length($0) - length(t); next } }
    on && $0 ~ /^ *```$/ { exit }
    on { print substr($0, ind + 1) }' "$SKILLS/$1/SKILL.md"
}

pick() { bash -c "$(snippet framer-gate pick)" </dev/null; }

fr() { bash "$SKILLS/framer-run/framer.sh" "$@"; }

envset() { echo "$1=$2" >> .framer/run.env; }

merged() { bd close "$1" --reason merged >/dev/null </dev/null; }

writing() { bd update "$1" --claim >/dev/null </dev/null; }
awaiting() { bd update "$1" --claim --add-label awaiting-read >/dev/null </dev/null; }

@test "dispatch: the first test's chain goes first, though another id sorts first" {
  envset BUILD_START "$(date +%s)"
  envset PLAN_GO "$(date +%s)"
  envset UNREAD_CAP 1
  envset WORKER_CAP 1
  [ "$(fr dispatch)" = framer-cap-entry ]
  merged framer-cap-entry
  # framer-cap-api-runner sorts before framer-cap-lifecycle by id.
  [ "$(fr dispatch)" = framer-cap-lifecycle ]
  merged framer-cap-lifecycle
  # framer-cap-api-runner sorts before framer-e2e too.
  [ "$(fr dispatch)" = framer-e2e ]
}

@test "dispatch at cap 2: the chain capability first, then the runner beside it" {
  envset BUILD_START "$(date +%s)"
  envset PLAN_GO "$(date +%s)"
  merged framer-cap-entry
  [ "$(fr dispatch | paste -sd ' ' -)" = "framer-cap-lifecycle framer-cap-api-runner" ]
}

@test "pick: a priority 0 capability comes before another capability" {
  awaiting framer-cap-api-runner
  awaiting framer-cap-lifecycle
  [ "$(pick)" = framer-cap-lifecycle ]
}

@test "pick: waits for a priority 0 capability still being written" {
  writing framer-cap-lifecycle
  awaiting framer-cap-api-runner
  [ "$(pick)" = "wait framer-cap-lifecycle framer-cap-api-runner" ]
}

@test "pick: a blocked priority 0 capability doesn't hold the gate" {
  bd update framer-cap-lifecycle --status blocked --add-label needs-capability >/dev/null </dev/null
  awaiting framer-cap-api-runner
  [ "$(pick)" = framer-cap-api-runner ]
}

@test "pick: the first test being written doesn't hold the gate" {
  writing framer-e2e
  awaiting framer-api-orders
  [ "$(pick)" = framer-api-orders ]
}

@test "pick: capabilities before tests, even a priority 0 test" {
  awaiting framer-e2e
  awaiting framer-cap-api-runner
  [ "$(pick)" = framer-cap-api-runner ]
}

@test "pick: the first test before other tests" {
  awaiting framer-api-orders
  awaiting framer-e2e
  [ "$(pick)" = framer-e2e ]
}

@test "pick: equal tests go by age, then id" {
  awaiting framer-api-refunds
  awaiting framer-api-orders
  [ "$(pick)" = framer-api-orders ]
}

@test "pick: prints nothing when nothing awaits read" {
  writing framer-cap-lifecycle
  writing framer-cap-api-runner
  [ -z "$(pick)" ]
}

@test "pick: runs the same in zsh" {
  command -v zsh >/dev/null || skip "zsh not installed"
  writing framer-cap-lifecycle
  awaiting framer-cap-api-runner
  [ "$(zsh -c "$(snippet framer-gate pick)" </dev/null)" = "wait framer-cap-lifecycle framer-cap-api-runner" ]
}

# A merged bead's worktree, with whatever the test adds to it before close.
merged_worktree() {
  ID=framer-cap-lifecycle WT="$W/.framer/wt/framer-cap-lifecycle" BR=bead/framer-cap-lifecycle
  git worktree add -q -b "$BR" "$WT" main
  mkdir -p "$WT/harness/support/lifecycle"
  echo 'x = 1' > "$WT/harness/support/lifecycle/fixture.py"
  git -C "$WT" add harness && git -C "$WT" commit -qm "$ID: lifecycle"
  git merge -q --no-ff -m "Merge $ID: lifecycle" "$BR"
  mkdir -p .framer/logs
  touch ".framer/logs/gate-$ID.start" ".framer/logs/gate-$ID.lines"
}

remove_worktree() {
  "$1" -c "ID=$ID; ROOT=$W; WT=$WT; BR=$BR; $(snippet framer-gate remove-worktree)" </dev/null
}

@test "remove-worktree: build output left in a merged worktree doesn't stop it, in bash and zsh" {
  local sh
  for sh in bash zsh; do
    command -v "$sh" >/dev/null || continue
    rm -rf "$W" && cp -a "$BASE" "$W" && cd "$W"
    merged_worktree
    mkdir -p "$WT/harness/support/lifecycle/__pycache__"
    touch "$WT/harness/support/lifecycle/__pycache__/fixture.cpython-313.pyc"
    run remove_worktree "$sh"
    [ "$status" -eq 0 ]
    [ ! -d "$WT" ]
    ! git show-ref -q --verify "refs/heads/$BR"
    [ -z "$(ls .framer/logs)" ]
  done
}

@test "remove-worktree: a second run, after the logs are gone, still exits 0 in zsh" {
  command -v zsh >/dev/null || skip "zsh not installed"
  merged_worktree
  remove_worktree zsh
  run remove_worktree zsh
  [[ $output != *"no matches found"* ]]
}

@test "remove-worktree: keeps a worktree whose tracked files changed after the commit" {
  merged_worktree
  echo 'x = 2' > "$WT/harness/support/lifecycle/fixture.py"
  run remove_worktree bash
  [ -d "$WT" ]
  [[ $output == *"changed tracked files"* ]]
}

# testFramer-own.115: each pass ends in the gate waiting on Frank, so the
# gate itself keeps .framer/status and progress.json current.
gate_snippet() {
  "$1" -c "ID=$ID; ROOT=$W; WT=$WT; BR=$BR; . \"$W/.framer/run.env\"; T=3; $(snippet framer-gate "$2" | sed 's/<depth>/full/g')" </dev/null
}

@test "gate status: showing a bead writes awaiting read to the status line" {
  ID=framer-cap-lifecycle WT="$W/.framer/wt/framer-cap-lifecycle" BR=bead/framer-cap-lifecycle
  git worktree add -q -b "$BR" "$WT" main
  mkdir -p .framer/logs
  run gate_snippet bash shown
  [ "$status" -eq 0 ]
  [[ "$(cat .framer/status)" == *", awaiting read framer-cap-lifecycle" ]]
  [ "$(jq -r .status .framer/progress.json)" = "$(cat .framer/status)" ]
  [ "$(cat .framer/logs/gate-$ID.depth)" = full ]
}

@test "gate status: each close writes merged and moves progress.json's count, in bash and zsh" {
  local sh n=0
  for sh in bash zsh; do
    command -v "$sh" >/dev/null || continue
    rm -rf "$W" && cp -a "$BASE" "$W" && cd "$W"
    merged_worktree
    bd close framer-cap-entry --reason x >/dev/null </dev/null
    bd update "$ID" --claim --add-label awaiting-read >/dev/null </dev/null
    run gate_snippet "$sh" close
    [ "$status" -eq 0 ]
    [[ "$(cat .framer/status)" == *", merged framer-cap-lifecycle" ]]
    [ "$(jq -r .merged .framer/progress.json)" = 2 ]
    [ "$(bd show "$ID" --json </dev/null | jq -r '.[0].status')" = closed ]
    n=$((n + 1))
  done
  [ "$n" -ge 1 ]
}

@test "check-tests: the gate hands provenance.py the bead's notes" {
  ID=framer-cap-lifecycle WT="$W/.framer/wt/framer-cap-lifecycle" BR=bead/framer-cap-lifecycle
  git worktree add -q -b "$BR" "$WT" main
  mkdir -p .framer/logs
  bd update "$ID" --append-notes "[frank] keep the lifecycle shared" >/dev/null </dev/null
  run gate_snippet bash check-tests
  [[ "$output" == *"tests=0"* ]]
  grep -qF '[frank] keep the lifecycle shared' ".framer/logs/gate-$ID.notes"
  [[ "$output" != *"no --notes"* ]]
  snippet framer-gate check-tests | grep -qF -- "--notes \"\$ROOT/.framer/logs/gate-\$ID.notes\""
}

# --- testFramer-own.120: auto merge, the read queue, rework after merge ---

# A bead's branch with one commit at $2, and the check logs a passing gate writes.
checked_branch() {
  ID=$1 WT="$W/.framer/wt/$1" BR=bead/$1
  git worktree add -q -b "$BR" "$WT" main
  mkdir -p "$WT/$(dirname "$2")" .framer/logs
  echo 'x = 1' > "$WT/$2"
  git -C "$WT" add "$2" && git -C "$WT" commit -qm "$ID: x"
  printf 'ok: 1 new tests carry provenance and an assertion\n' > ".framer/logs/gate-$ID.tests"
  printf 'lines: 1, budget 120\nok: brief matches the red run\n' > ".framer/logs/gate-$ID.brief"
}

route() { gate_snippet bash paths >/dev/null && gate_snippet bash route; }

@test "route: a checked test or capability merges on its own, attended or not (testFramer-own.170)" {
  checked_branch framer-api-orders harness/api/test_orders.py
  run route
  [[ $output == *"route: auto"* ]]
  [[ $output == *"route=0"* ]]
  [ "$(cat .framer/logs/gate-framer-api-orders.route)" = "route: auto" ]
  checked_branch framer-cap-api-runner harness/api/run
  run route
  [[ $output == *"route=0"* ]]
  [ "$(cat .framer/logs/gate-framer-cap-api-runner.route)" = "route: auto" ]
  echo UNATTENDED=1 >> .framer/run.env
  run route
  [[ $output == *"route=0"* ]]
}

@test "route: a path outside the Files line stops the bead, in zsh too" {
  checked_branch framer-api-orders harness/api/conftest.py
  run route
  [[ $output == *"stop: files outside the Files line: harness/api/conftest.py"* ]]
  [[ $output == *"route=1"* ]]
  command -v zsh >/dev/null || return 0
  run gate_snippet zsh route
  [[ $output == *"route=1"* ]]
}

@test "close: an auto merge logs the auto event, a live one the live event" {
  checked_branch framer-api-orders harness/api/test_orders.py
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  bd close framer-cap-lifecycle --reason x >/dev/null </dev/null
  bd close framer-cap-api-runner --reason x >/dev/null </dev/null
  bd update "$ID" --claim --add-label awaiting-read >/dev/null </dev/null
  printf 'route: auto\n' > ".framer/logs/gate-$ID.route"
  gate_snippet bash auto-read >/dev/null
  [ "$(bd show "$ID" --json </dev/null | jq -r '.[0].metadata.read_depth')" = auto ]
  git merge -q --no-ff -m "Merge $ID: API orders" "$BR"
  run gate_snippet bash close
  [ "$status" -eq 0 ]
  grep -q '^## T+3 auto framer-api-orders$' .framer/gate-log.md
  [ "$(bash .claude/skills/framer-gate/gate-log.sh queue --framer .framer)" = "$(printf '1\tframer-api-orders\t3\tunread\ttest')" ]
}

@test "close: an auto-merged capability is marked and queues ahead of tests (testFramer-own.170)" {
  checked_branch framer-e2e harness/e2e/test_flow.py
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  bd close framer-cap-lifecycle --reason x >/dev/null </dev/null
  bd update "$ID" --claim --add-label awaiting-read >/dev/null </dev/null
  printf 'route: auto\n' > ".framer/logs/gate-$ID.route"
  gate_snippet bash auto-read >/dev/null
  git merge -q --no-ff -m "Merge $ID: E2E" "$BR"
  gate_snippet bash close >/dev/null
  checked_branch framer-cap-api-runner harness/api/run
  bd update "$ID" --claim --add-label awaiting-read >/dev/null </dev/null
  gate_snippet bash paths >/dev/null
  run gate_snippet bash route
  [[ $output == *"route=0"* ]]
  gate_snippet bash auto-read >/dev/null
  git merge -q --no-ff -m "Merge $ID: Capability API runner" "$BR"
  run gate_snippet bash close
  [ "$status" -eq 0 ]
  grep -A4 '^## T+3 auto framer-cap-api-runner$' .framer/gate-log.md | grep -q '^Kind: capability$'
  [ "$(bash .claude/skills/framer-gate/gate-log.sh queue --framer .framer)" = "$(printf '1\tframer-cap-api-runner\t3\tunread\tcapability\n2\tframer-e2e\t3\tunread\ttest')" ]
}

@test "rework after merge: opens a linked fix bead, notes the original, logs it, leaves main alone" {
  bd close framer-cap-entry --reason x >/dev/null </dev/null
  bd close framer-cap-lifecycle --reason x >/dev/null </dev/null
  bd close framer-cap-api-runner --reason x >/dev/null </dev/null
  bd close framer-api-orders --reason merged >/dev/null </dev/null
  ID=framer-api-orders WT="$W/.framer/wt/framer-api-orders" BR=bead/framer-api-orders
  head=$(git rev-parse main)
  run bash -c "ID=$ID; ROOT=$W; T=9; $(snippet framer-gate rework-merged | sed 's/<why>/asserts too little/')" </dev/null
  [ "$status" -eq 0 ]
  fix=$(bd show framer-api-orders-fix --json </dev/null)
  [ "$(jq -r '.[0].status' <<<"$fix")" = open ]
  [ "$(jq -r '.[0].labels | sort | join(",")' <<<"$fix")" = "layer:api,test" ]
  [ "$(jq -r '.[0].metadata.rework_of' <<<"$fix")" = framer-api-orders ]
  [[ "$(jq -r '.[0].description' <<<"$fix")" == *"Files: harness/api/test_orders.py"* ]]
  [ "$(jq -r '.[0].dependencies[] | select(.id == "framer-api-orders") | .dependency_type' <<<"$fix")" = discovered-from ]
  [[ "$(bd show framer-api-orders --json </dev/null | jq -r '.[0].notes')" == *"[frank] rework after merge: asserts too little"* ]]
  grep -q '^## T+9 rework framer-api-orders$' .framer/gate-log.md
  [ "$(git rev-parse main)" = "$head" ]
  bd ready --json </dev/null | jq -e 'map(.id) | index("framer-api-orders-fix")' >/dev/null
  run bash -c "ID=$ID; ROOT=$W; T=12; $(snippet framer-gate rework-merged | sed 's/<why>/still too little/')" </dev/null
  bd show framer-api-orders-fix2 --json </dev/null | jq -e '.[0].metadata.rework_of == "framer-api-orders"' >/dev/null
}

# testFramer-own.230: a page answer names the bead the page showed, and the
# gate acts on it only when that bead is the one under read. Run auto-scala-1
# merged an unread rework on an accept Frank sent for another bead.
answer_check() {
  bash -c "ID=$ID; ROOT=$W; $(snippet framer-gate answer-check | sed "s/<target>/$1/")" </dev/null
}

# Frank read framer-api-refunds on the page a minute ago. Then
# framer-api-orders came back from rework and the gate showed it.
two_under_read() {
  envset BUILD_START "$(date +%s)"
  checked_branch framer-api-refunds harness/api/test_refunds.py
  awaiting framer-api-refunds
  echo $(( $(date +%s) - 60 )) > .framer/logs/gate-framer-api-refunds.start
  checked_branch framer-api-orders harness/api/test_orders.py
  awaiting framer-api-orders
  gate_snippet bash shown >/dev/null
}

@test "page answer: an accept naming a bead that isn't under read is refused, and nothing merges (testFramer-own.230)" {
  two_under_read
  head=$(git rev-parse main)
  run answer_check bead:framer-api-refunds
  [ "$status" -eq 1 ]
  [ "$output" = "refused: framer-api-refunds isn't under read, framer-api-orders is. Nothing done. Read framer-api-orders and answer again." ]
  [ "$(git rev-parse main)" = "$head" ]
  [ ! -e ".framer/logs/gate-$ID.accepted" ]
  # The page's gate panel shows the same bead as under read.
  [ "$(jq -r .live .framer/progress.json)" = framer-api-orders ]
}

@test "page answer: an accept with no bead is refused (testFramer-own.230)" {
  two_under_read
  run answer_check -
  [ "$status" -eq 1 ]
  [ "$output" = "refused: the answer names no bead. framer-api-orders is under read. Nothing done. Answer it from its gate panel." ]
}

@test "page answer: an accept naming the bead under read merges as before (testFramer-own.230)" {
  two_under_read
  run answer_check bead:framer-api-orders
  [ "$status" -eq 0 ]
  [ "$output" = "ok: framer-api-orders is under read" ]
  gate_snippet bash accepted
  [ -f ".framer/logs/gate-$ID.accepted" ]
  run gate_snippet bash merge
  [ "$status" -eq 0 ]
  git log main --merges --format=%s | grep -qx "Merge framer-api-orders: API orders"
}
