#!/usr/bin/env bats
# Tests for check-plan.sh, the bead graph checker framer-plan runs before
# bd create --graph. Each failing case breaks one rule in a valid plan.

setup() {
  CHECK="$BATS_TEST_DIRNAME/check-plan.sh"
  EXP="$BATS_TEST_TMPDIR/expectations.md"
  PLAN="$BATS_TEST_TMPDIR/plan.json"
  cat > "$EXP" <<'EOF'
### dict-1 (rank 1) [agreed]
Claim: Step 1. Create an order for 2 widgets. The page shows a total of $30.00.
Source: walkthrough 14:12, /orders/new
Layer: e2e

### doc-1 (rank 2) [claude]
Claim: POST /orders returns 201 and the new order's id.
Source: sut/docs/api.md:3
Layer: api

### doc-2 (rank 2) [claude]
Claim: GET /orders returns every order.
Source: sut/docs/api.md:4
Open: does "every" mean across users? [claude]

### doc-3 (rank 2) [claude]
Claim: GET /orders returns at most 100 orders.
Source: sut/docs/api.md:5

### doc-4 (rank 2) [claude]
Claim: GET /orders returns at most 50 orders.
Source: sut/docs/api.md:5
Supersedes: doc-3

### char-1 (rank 4) [claude]
Claim: GET /orders sorts by id.
Source: sut/app/orders.py:20
Confidence: none, no doc, help text, message, commit or test states it
EOF
  cat > "$PLAN" <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run: orders API harness", "type": "epic", "priority": 2,
   "description": "Harness for the orders API. Frank cut at the API layer with one dictated E2E test, on one shared SUT."},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: harness entry point", "labels": ["capability"], "priority": 1,
   "description": "Copies the harness template and makes harness/run work, so every test is found by path and run the same way.\n\nProvides: harness/run [layer ...], exit 0 only when all pass\nFiles: harness/run, harness/README.md, harness/.gitignore\nVerify: none exists"},
  {"key": "seed", "id": "framer-cap-seed", "title": "Capability: seed orders", "labels": ["capability"], "priority": 1,
   "description": "Creates known orders before a test and removes them after, so no test writes its own setup.\n\nProvides: seed_orders(n) returns ids\nFiles: harness/support/seed/\nVerify: row count in the orders table"},
  {"key": "e2e", "id": "framer-e2e", "title": "E2E: dictated order path", "labels": ["test", "layer:e2e"], "priority": 0,
   "description": "The one end-to-end test, as Frank dictated it while walking the running app. It covers the order path he named as the top stake.\n\nDriver: dict-1\nOracle: dict-1\nKind: spec\nFiles: harness/e2e/\nProof: change the expected total, watch it fail on dict-1, revert"},
  {"key": "create", "id": "framer-api-create-order", "title": "API: create order", "labels": ["test", "layer:api"], "priority": 2,
   "description": "Proves POST /orders stores what it returns. The seed capability uses the same call, so a fault here also breaks every seeded test.\n\nDriver: doc-1\nOracle: doc-1, doc-4\nKind: spec\nFiles: harness/api/test_create_order.py\nVerify: orders table, not GET /orders\nProof: drop the quantity field in the handler, watch the row check fail, revert"},
  {"key": "skip", "id": "framer-component-billing", "title": "Component: billing (skipped)", "labels": ["test", "layer:component"], "priority": 3, "status": "deferred",
   "description": "Skipped. Component tests on the billing module. The API tests already traverse these paths, and the residual risk is allocation arithmetic.\n\nFiles: harness/api/"}
 ],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "seed", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "create", "to_key": "run", "type": "parent-child"},
  {"from_key": "skip", "to_key": "run", "type": "parent-child"},
  {"from_key": "seed", "to_key": "entry", "type": "blocks"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"},
  {"from_key": "create", "to_key": "entry", "type": "blocks"},
  {"from_key": "create", "to_key": "seed", "type": "blocks"}
 ]}
EOF
}

# Apply a jq filter to the valid plan, in place.
mutate() {
  jq "$1" "$PLAN" > "$PLAN.new" && mv "$PLAN.new" "$PLAN"
}

# Set one node's description, found by key.
describe() {
  mutate "(.nodes[] | select(.key == \"$1\") | .description) = \"$2\""
}

@test "a valid plan passes and prints its counts" {
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 6 nodes, 2 capability, 2 test, 1 deferred. first test framer-e2e after 1 merge: framer-cap-entry" ]]
}

# Add a capability that depends on framer-cap-entry, plus any extra lines
# for its description, such as a Calls: line.
add_cap() {
  local key=$1 name=$2 extra=${3:-}
  mutate ".nodes += [{key: \"$key\", id: \"framer-cap-$name\", title: \"Capability: $name\", labels: [\"capability\"], priority: 1,
    description: \"Shared $name setup for every test that needs it, so no test bead writes its own.\n\nProvides: $name()\n${extra}Files: harness/support/$name/\nVerify: none exists\"}]
    | .edges += [{from_key: \"$key\", to_key: \"run\", type: \"parent-child\"}, {from_key: \"$key\", to_key: \"entry\", type: \"blocks\"}]"
}

# Make the bead with key $1 depend on the bead with key $2.
dep() {
  mutate ".edges += [{from_key: \"$1\", to_key: \"$2\", type: \"blocks\"}]"
}

# Set the priority of the bead with key $1.
prio() {
  mutate "(.nodes[] | select(.key == \"$1\") | .priority) = $2"
}

@test "the first test is the one with the fewest merges before it" {
  add_cap life lifecycle
  prio life 0
  dep e2e life
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == *"first test framer-e2e after 2 merges: framer-cap-entry, framer-cap-lifecycle" ]]
  dep e2e seed
  prio seed 0
  prio life 1
  prio e2e 1
  prio create 0
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == *"first test framer-api-create-order after 2 merges: framer-cap-entry, framer-cap-seed" ]]
}

@test "between tests with equal chains, the one at priority 0 is first" {
  dep create seed
  dep e2e seed
  prio seed 0
  prio e2e 1
  prio create 0
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == *"first test framer-api-create-order after 2 merges: framer-cap-entry, framer-cap-seed" ]]
}

@test "a first test without priority 0 fails" {
  prio e2e 1
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-e2e: the first test, so give it priority 0. bd ready breaks a priority tie by ID, so dispatch would take a priority 1 capability first"* ]]
}

@test "priority 0 off the first test's chain fails" {
  prio seed 0
  prio create 0
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-seed: priority 0 marks the first test, framer-e2e, and the capabilities it waits on. The gate holds other reads for a priority 0 capability, so give this one its usual priority"* ]]
  [[ $output == *"framer-api-create-order: priority 0 marks the first test, framer-e2e, and the capabilities it waits on"* ]]
}

@test "a deferred bead at priority 0 doesn't count" {
  prio skip 0
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "a capability the first test waits on without priority 0 fails" {
  add_cap life lifecycle
  dep e2e life
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-lifecycle: the first test, framer-e2e, waits on it, so give it priority 0. bd ready breaks a priority tie by ID, so dispatch would take another capability first"* ]]
}

@test "a first test after 3 merges passes" {
  add_cap life lifecycle
  prio life 0
  prio seed 0
  dep e2e life
  dep e2e seed
  dep create life
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == *"first test framer-e2e after 3 merges: framer-cap-entry, framer-cap-seed, framer-cap-lifecycle" ]]
}

@test "a first test after more than 3 merges fails and names the chain" {
  # The smoke-3 shape: entry, deps, lifecycle, client, then every test.
  add_cap deps deps
  add_cap life lifecycle 'Calls: framer-cap-deps check_lock()\n'
  add_cap client client 'Calls: framer-cap-lifecycle sut_url()\n'
  dep life deps
  dep client life
  dep e2e life
  dep e2e client
  dep create client
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"first test framer-e2e starts after 4 merges: framer-cap-entry, framer-cap-deps, framer-cap-lifecycle, framer-cap-client. Limit 3. Depend each capability on framer-cap-entry alone unless it calls another capability's code"* ]]
}

@test "a capability that depends on another without a Calls line fails" {
  add_cap life lifecycle
  add_cap client client
  dep client life
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-client: depends on framer-cap-lifecycle, so it needs a Calls: line naming framer-cap-lifecycle and the code it uses"* ]]
}

@test "a Calls line that names a different capability fails" {
  add_cap life lifecycle
  add_cap client client 'Calls: framer-cap-seed seed_orders()\n'
  dep client life
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-client: depends on framer-cap-lifecycle, so it needs a Calls: line"* ]]
}

@test "a capability with a Calls line naming its dependency passes" {
  add_cap life lifecycle
  add_cap client client 'Calls: framer-cap-lifecycle sut_url()\n'
  dep client life
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "a Calls line naming a capability with no edge to it fails" {
  add_cap life lifecycle
  add_cap runner api-runner 'Calls: framer-cap-lifecycle sut fixture\n'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-api-runner: its Calls: line names framer-cap-lifecycle, so it needs to depend on framer-cap-lifecycle"* ]]
}

@test "a runner that loads the lifecycle fixture leaves the first test at 2 merges" {
  # The par-1 shape from smoke 8. The runner waits on the lifecycle, so the
  # API tests wait on 4 merges, and framer-e2e still starts after 2.
  add_cap life lifecycle
  prio life 0
  dep e2e life
  add_cap runner api-runner 'Calls: framer-cap-lifecycle sut fixture\n'
  dep runner life
  dep create runner
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == *"first test framer-e2e after 2 merges: framer-cap-entry, framer-cap-lifecycle" ]]
}

@test "a Calls line isn't counted as prose" {
  describe seed 'Creates known orders.\n\nCalls: framer-cap-entry harness/run, which sources this capability before any layer runs\nProvides: seed_orders(n) returns ids\nFiles: harness/support/seed/\nVerify: row count in the orders table'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-seed: description too short for an interviewer"* ]]
}

@test "a single-node file with edges to existing beads passes" {
  cat > "$PLAN" <<'EOF'
{"nodes": [
  {"key": "e2e", "id": "framer-e2e", "title": "E2E: dictated order path", "labels": ["test", "layer:e2e"], "priority": 1,
   "description": "The one end-to-end test, as Frank dictated it while walking the running app. It follows an order from the form to the confirmation page.\n\nDriver: dict-1\nOracle: dict-1\nKind: spec\nFiles: harness/e2e/\nProof: change the expected total, watch it fail, revert"}],
 "edges": [
  {"from_key": "e2e", "to_id": "framer-run", "type": "parent-child"},
  {"from_key": "e2e", "to_id": "framer-cap-entry", "type": "blocks"}]}
EOF
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 1 nodes, 0 capability, 1 test, 0 deferred" ]]
}

@test "more than 20 nodes fails" {
  mutate '.nodes += [range(15) as $i | {key: "k\($i)", id: "framer-unit-pad\($i)", title: "pad", labels: ["test","layer:unit"], status: "deferred", description: "Skipped. Padding to push the graph over twenty beads, which the contract forbids."}]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"21 nodes, limit 20"* ]]
}

@test "an id with a short slug fails" {
  mutate '(.nodes[] | select(.key == "create") | .id) = "framer-api-ord"'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-ord: id must be"* ]]
}

@test "a test without its layer label fails" {
  mutate '(.nodes[] | select(.key == "create") | .labels) = ["test"]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: labels must include test and layer:api"* ]]
}

@test "a capability without its label fails" {
  mutate '(.nodes[] | select(.key == "seed") | .labels) = []'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-seed: labels must include capability"* ]]
}

@test "a node that isn't a child of framer-run fails" {
  mutate 'del(.edges[] | select(.from_key == "seed" and .type == "parent-child"))'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-seed: not a child of framer-run"* ]]
}

@test "framer-cap-entry without every template file on Files fails" {
  describe entry 'Copies the harness template and makes harness/run work, so every test is found by path and run the same way.\n\nProvides: harness/run\nFiles: harness/run, harness/README.md\nVerify: none exists'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-entry: Files must list harness/.gitignore, a file the harness template holds"* ]]
}

@test "framer-cap-entry owning harness/ whole meets the template rule" {
  describe entry 'Copies the harness template and makes harness/run work, so every test is found by path and run the same way.\n\nProvides: harness/run\nFiles: harness/\nVerify: none exists'
  run bash "$CHECK" "$PLAN" "$EXP"
  [[ $output != *"Files must list"* ]]
}

@test "a node that doesn't depend on framer-cap-entry fails" {
  mutate 'del(.edges[] | select(.from_key == "e2e" and .type == "blocks"))'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-e2e: doesn't depend on framer-cap-entry"* ]]
}

@test "a test that depends on another test fails" {
  mutate '.edges += [{"from_key": "create", "to_key": "e2e", "type": "blocks"}]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: depends on framer-e2e, which isn't a capability"* ]]
}

@test "a test without an Oracle line fails" {
  describe create 'Proves POST /orders stores what it returns, checked through the orders table.\n\nFiles: harness/api/test_create_order.py\nProof: drop a field, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: no Oracle line"* ]]
}

@test "an Oracle citing an unknown entry fails" {
  describe create 'Proves POST /orders stores what it returns, checked through the orders table.\n\nDriver: doc-1\nOracle: doc-1, doc-99\nKind: spec\nFiles: harness/api/test_create_order.py\nProof: drop a field, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: doc-99 isn't in expectations"* ]]
}

@test "an Oracle citing an Open entry fails" {
  describe create 'Proves POST /orders stores what it returns, checked through the orders table.\n\nDriver: doc-2\nOracle: doc-2\nKind: spec\nFiles: harness/api/test_create_order.py\nProof: drop a field, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: doc-2 is Open"* ]]
}

@test "an Oracle citing a superseded entry fails" {
  describe create 'Proves POST /orders stores what it returns, checked through the orders table.\n\nDriver: doc-3\nOracle: doc-3\nKind: spec\nFiles: harness/api/test_create_order.py\nProof: drop a field, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: doc-3 is superseded"* ]]
}

@test "a test without a Proof line fails" {
  describe create 'Proves POST /orders stores what it returns, checked through the orders table.\n\nDriver: doc-1\nOracle: doc-1\nKind: spec\nFiles: harness/api/test_create_order.py'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: no Proof line"* ]]
}

@test "a capability without a Verify line fails" {
  describe seed 'Creates known orders before a test and removes them after, so no test writes its own setup.\n\nProvides: seed_orders(n)\nFiles: harness/support/seed/'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-cap-seed: no Verify line"* ]]
}

@test "two open beads listing the same file fails" {
  describe e2e 'The one end-to-end test, as Frank dictated it while walking the running app.\n\nDriver: dict-1\nOracle: dict-1\nKind: spec\nFiles: harness/api/test_create_order.py\nProof: change the expected total, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"harness/api/test_create_order.py is owned by both"* ]]
}

@test "a directory that contains another bead's file fails" {
  describe e2e 'The one end-to-end test, as Frank dictated it while walking the running app.\n\nDriver: dict-1\nOracle: dict-1\nKind: spec\nFiles: harness/support/\nProof: change the expected total, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"harness/support/seed/ is owned by both"* ]]
}

@test "a deferred bead's Files don't count as ownership" {
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "a deferred bead that doesn't open with Skipped fails" {
  describe skip 'Component tests on the billing module were left out because the API tests already cover those paths.'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-component-billing: deferred, but doesn't open with \"Skipped.\""* ]]
}

@test "a description too short for an interviewer fails" {
  describe skip 'Skipped. billing tests'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-component-billing: description too short for an interviewer"* ]]
}

@test "duplicate ids fail" {
  mutate '(.nodes[] | select(.key == "create") | .id) = "framer-e2e"'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-e2e: id used twice"* ]]
}

@test "a missing file argument prints usage" {
  run bash "$CHECK" "$PLAN"
  [ "$status" -eq 2 ]
  [[ $output == *"usage: check-plan.sh"* ]]
}

@test "the ok line totals the line budget, a Budget line overriding LINE_BUDGET" {
  describe create 'Proves POST /orders stores what it returns. The seed capability uses the same call, so a fault here also breaks every seeded test.\n\nDriver: doc-1\nOracle: doc-1, doc-4\nKind: spec\nFiles: harness/api/test_create_order.py\nVerify: orders table, not GET /orders\nProof: drop the quantity field, watch the row check fail, revert\nBudget: 250'
  LINE_BUDGET=100 run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 6 nodes, 2 capability, 2 test, 1 deferred, budget 550 lines. first test framer-e2e after 1 merge: framer-cap-entry" ]]
}

@test "LINE_BUDGET comes from run.env beside the plan when the environment lacks it" {
  printf 'UNREAD_CAP=2\nLINE_BUDGET=80\n' > "$BATS_TEST_TMPDIR/run.env"
  run env -u LINE_BUDGET bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == *", budget 320 lines."* ]]
}

@test "a Budget that isn't a whole number of lines fails" {
  describe create 'Proves POST /orders stores what it returns. The seed capability uses the same call, so a fault here also breaks every seeded test.\n\nDriver: doc-1\nOracle: doc-1, doc-4\nKind: spec\nFiles: harness/api/test_create_order.py\nProof: drop the quantity field, watch the row check fail, revert\nBudget: about 200'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Budget must be a whole number of lines, not \"about 200\""* ]]
}

@test "a Budget line isn't counted as prose" {
  describe create 'Proves POST /orders.\nBudget: 4000000000000000000000000000000000000000000000000000000000000000000000000000000000\nDriver: doc-1\nOracle: doc-1\nKind: spec\nFiles: harness/api/test_create_order.py\nProof: drop a field, watch it fail, revert'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: description too short for an interviewer"* ]]
}

# Gap targets (testFramer-own.91). gaps.sh writes gaps.tsv beside the plan,
# and the strategy pick sits in picks.md beside it.
gaps_tsv() {
  printf '# rank\ttarget\tkind\tdetail\n1\tsut/app/orders.py:96\tsurvived\tquantity -> None\n2\tsut/app/orders.py:130-133\tuncovered\t4 lines\n3\tsut/app/pay/\tuntested\tno coverage or mutation data\n' > "$BATS_TEST_TMPDIR/gaps.tsv"
}
strategy() {
  printf '## strategy\nQ: Plan from risk, or from the gaps in the suite?\nOptions: risk, gaps\nRec: gaps [claude]\nPick: %s\n' "$1" > "$BATS_TEST_TMPDIR/picks.md"
}
target() {
  describe create "Proves POST /orders keeps the quantity the client sent. The suite runs line 96 but no test notices when the quantity is dropped.\n\nDriver: doc-1\nOracle: doc-1\nKind: spec\nFiles: harness/api/test_create_order.py\nTarget: $1\nProof: apply the surviving mutant, watch the quantity check fail, revert"
}

@test "a Target line counts as a field, and a listed target passes" {
  gaps_tsv
  target 'sut/app/orders.py:96'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "a Target inside a listed range, or under a listed directory, passes" {
  gaps_tsv
  target 'sut/app/orders.py:131, sut/app/pay/card.py:4'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "a Target gaps.tsv doesn't list fails" {
  gaps_tsv
  target 'sut/app/orders.py:12'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Target sut/app/orders.py:12 isn't a target in gaps.tsv"* ]]
}

@test "a Target with no gaps.tsv beside the plan fails" {
  target 'sut/app/orders.py:96'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: has a Target: line, but there's no gaps.tsv beside the plan. Run gaps.sh first"* ]]
}

@test "under gaps, the top target needs a bead" {
  gaps_tsv
  strategy gaps
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"strategy gaps: no bead cites the top target, sut/app/orders.py:96. Plan a test for it, or defer one that says why"* ]]
}

@test "under gaps, a bead citing the top target passes, and the ok line counts targets" {
  gaps_tsv
  strategy gaps
  target 'sut/app/orders.py:96'
  prio create 1
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 6 nodes, 2 capability, 2 test, 1 deferred, strategy gaps, 1 of 3 targets cited."* ]]
}

@test "under gaps, a gap test behind general tests fails" {
  gaps_tsv
  strategy gaps
  target 'sut/app/orders.py:96'
  prio create 2
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: a gap test under strategy gaps, so give it priority 1 (or 0 as the first test), ahead of general tests at 2"* ]]
}

@test "under risk, gaps.tsv needs no bead and Target lines are optional" {
  gaps_tsv
  strategy risk
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 6 nodes, 2 capability, 2 test, 1 deferred, strategy risk."* ]]
}

# testFramer-own.147: a thin suite's strategy is a default, risk.
@test "a default strategy, risk [default], plans as risk" {
  gaps_tsv
  strategy 'risk [default]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 6 nodes, 2 capability, 2 test, 1 deferred, strategy risk."* ]]
}

@test "a draft takes the strategy from Rec when Pick is empty" {
  gaps_tsv
  strategy ''
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"strategy gaps: no bead cites the top target"* ]]
}

@test "STRATEGY in the environment wins over picks.md" {
  gaps_tsv
  strategy gaps
  STRATEGY=risk run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

# testFramer-own.112: each test bead carries Driver and Kind from RECON's
# intent section, so the worker's provenance block traces to it. Intent
# found means spec. A char oracle alone means characterization, unless an
# answered intent pick drives it.
create() {
  describe create "Proves GET /orders returns orders in a stable order, which the paging client relies on.\n\n$1\nFiles: harness/api/test_create_order.py\nProof: reverse the sort, watch it fail, revert"
}

intent_pick() {
  printf '## intent-char-1\nKind: intent\nQ: q\nOptions: byid, bydate, ask\nRec: byid [claude]\nPick: %s\n' "$1" > "$BATS_TEST_TMPDIR/picks.md"
}

@test "intent: a test bead without Driver or Kind fails" {
  create 'Oracle: doc-1'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: no Driver line"* ]]
  [[ $output == *"framer-api-create-order: no Kind line, spec or characterization"* ]]
}

@test "intent: a Driver of no known form and a Kind of no known word fail" {
  create 'Driver: a hunch\nOracle: doc-1\nKind: vibes'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Driver 'a hunch' isn't a stake, entry, hole, survivor, probe, hotspot, dict or pick intent-<entry>"* ]]
  [[ $output == *"framer-api-create-order: Kind 'vibes' isn't spec or characterization"* ]]
}

@test "intent: spec needs a dict, doc or inv oracle, and found intent can't be characterization" {
  create 'Driver: stake 1\nOracle: char-1\nKind: spec'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Kind spec, but Oracle cites no dict, doc or inv entry and Driver names no intent pick"* ]]
  create 'Driver: doc-1\nOracle: doc-1\nKind: characterization'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Oracle cites doc-1, so intent is found and Kind is spec"* ]]
  create 'Driver: hotspot sut/app/orders.py\nOracle: char-1\nKind: characterization'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "intent: a pick intent driver needs the pick, and not answered ask" {
  create 'Driver: pick intent-char-1\nOracle: char-1\nKind: spec'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Driver names pick intent-char-1, which picks.md doesn't hold"* ]]
  intent_pick 'ask [frank]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Driver names pick intent-char-1, answered ask, so no test pins it"* ]]
  intent_pick 'byid [frank]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  # A draft plans from the Rec of an open pick.
  intent_pick ''
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "intent: a capability or a skipped bead needs no Driver or Kind" {
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  ! jq -r '.nodes[] | select(.key == "seed" or .key == "skip") | .description' "$PLAN" | grep -qE '^(Driver|Kind):'
}

# --- reserve beads (testFramer-own.84) ---

# Add a reserve test bead with key $1, slug $2 and rank line $3. It hangs
# off the seed capability and holds the same fields as a planned test.
add_reserve() {
  local key=$1 slug=$2 line=$3
  mutate ".nodes += [{key: \"$key\", id: \"framer-api-$slug\", title: \"API: $slug (reserve)\", labels: [\"reserve\", \"layer:api\"], priority: 2,
    description: \"Proves GET /orders caps the list at 50, as the API doc states. The cut left it out for time, and it needs only the seed capability.\n\nDriver: doc-4\nOracle: doc-4\nKind: spec\nFiles: harness/api/test_$slug.py\nProof: raise the cap to 60, watch the count check fail, revert\n$line\"}]
    | .edges += [{from_key: \"$key\", to_key: \"run\", type: \"parent-child\"}, {from_key: \"$key\", to_key: \"entry\", type: \"blocks\"}, {from_key: \"$key\", to_key: \"seed\", type: \"blocks\"}]"
}

@test "reserve: two ranked reserve beads pass, and the ok line counts them apart from tests" {
  add_reserve r1 list-cap 'Reserve: rank 1, estimate 10 min'
  add_reserve r2 list-page 'Reserve: rank 2, estimate 14 min'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == "ok: 8 nodes, 2 capability, 2 test, 2 reserve, 1 deferred. first test framer-e2e after 1 merge: framer-cap-entry" ]]
}

@test "reserve: a reserve bead needs a Reserve line with a rank and an estimate" {
  add_reserve r1 list-cap ''
  add_reserve r2 list-page 'Reserve: first, soon'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-list-cap: labelled reserve, so it needs a line such as Reserve: rank 1, estimate 12 min"* ]]
  [[ $output == *"framer-api-list-page: Reserve must read rank <n>, estimate <minutes> min, not \"first, soon\""* ]]
}

@test "reserve: ranks run 1 to n with no repeat" {
  add_reserve r1 list-cap 'Reserve: rank 1, estimate 10 min'
  add_reserve r2 list-page 'Reserve: rank 1, estimate 14 min'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"reserve ranks are 1, 1. Number them 1 to 2 in the order to pull them"* ]]
}

@test "reserve: a Reserve line on a planned test fails" {
  describe create "Proves POST /orders stores what it returns. The seed capability uses the same call, so a fault here also breaks every seeded test.\n\nDriver: doc-1\nOracle: doc-1\nKind: spec\nFiles: harness/api/test_create_order.py\nVerify: orders table, not GET /orders\nProof: drop the quantity, watch it fail, revert\nReserve: rank 1, estimate 10 min"
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: has a Reserve line, so label it reserve in place of test"* ]]
}

@test "reserve: a reserve bead labelled test, deferred or capability fails" {
  add_reserve r1 list-cap 'Reserve: rank 1, estimate 10 min'
  mutate '(.nodes[] | select(.key == "r1") | .labels) += ["test"]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-list-cap: a reserve bead can't carry test or capability, or dispatch takes it before the pull"* ]]
  mutate '(.nodes[] | select(.key == "r1") | .labels) = ["reserve", "layer:api"] | (.nodes[] | select(.key == "r1") | .status) = "deferred"'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-list-cap: a reserve bead stays open, ready to pull, never deferred"* ]]
}

@test "reserve: a reserve bead needs the same Driver, Oracle, Kind and Proof as a test" {
  add_reserve r1 list-cap 'Reserve: rank 1, estimate 10 min'
  mutate '(.nodes[] | select(.key == "r1") | .description) |= (split("\n") | map(select(test("^(Driver|Kind|Proof):") | not)) | join("\n"))'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-list-cap: no Driver line"* ]]
  [[ $output == *"framer-api-list-cap: no Kind line, spec or characterization"* ]]
  [[ $output == *"framer-api-list-cap: no Proof line"* ]]
  mutate '(.nodes[] | select(.key == "r1") | .description) |= sub("Oracle: doc-4"; "Oracle: doc-2")'
  run bash "$CHECK" "$PLAN" "$EXP"
  [[ $output == *"framer-api-list-cap: doc-2 is Open, settle it before a test cites it"* ]]
}

@test "reserve: a reserve bead can't wait on a skipped capability or take priority 0" {
  add_reserve r1 list-cap 'Reserve: rank 1, estimate 10 min'
  mutate '.nodes += [{key: "gone", id: "framer-cap-billing", title: "Capability: billing (skipped)", labels: ["capability"], priority: 3, status: "deferred",
    description: "Skipped. Billing fixtures for component tests, left out with the component layer. It would take one capability bead."}]
    | .edges += [{from_key: "gone", to_key: "run", type: "parent-child"}, {from_key: "r1", to_key: "gone", type: "blocks"}]'
  prio r1 0
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-list-cap: depends on framer-cap-billing, which is deferred, so the reserve bead could never start"* ]]
  [[ $output == *"framer-api-list-cap: priority 0 marks the first test"* ]]
}

# A plan question (testFramer-own.171): an intent pick the planner asks
# about a char entry it wrote, defaulted to char so the build goes on.
plan_question() {
  printf '## %s\nKind: intent\nQ: q\nLevel: %s\nOptions: current, char\nRec: char [claude]\nPick: %s\n' "$1" "$2" "$3" > "$BATS_TEST_TMPDIR/picks.md"
}

@test "plan question: a pick still on its char default backs no spec test" {
  plan_question intent-char-1 'api with a characterization oracle now, spec once you answer' 'char [default]'
  create 'Driver: pick intent-char-1\nOracle: char-1\nKind: spec'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"framer-api-create-order: Driver names pick intent-char-1, which Frank hasn't answered, so Kind stays characterization"* ]]
  plan_question intent-char-1 'api with a characterization oracle now, spec once you answer' 'current [frank]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "plan question: its entry exists and a planned or reserve test cites it, so the cut is kept" {
  plan_question intent-char-9 'api with a characterization oracle now, spec once you answer' 'char [default]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"picks.md asks intent-char-9, but expectations.md holds no char-9"* ]]
  plan_question intent-char-1 'api with a characterization oracle now, spec once you answer' 'char [default]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"picks.md asks intent-char-1 at level 'api with a characterization oracle now, spec once you answer', but no test or reserve bead cites char-1"* ]]
  create 'Driver: hotspot sut/app/orders.py\nOracle: char-1\nKind: characterization'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
  # A question with no entry yet, about work left in Skipped, names no entry.
  plan_question intent-gap-billing 'skipped now, component spec once you answer' 'char [default]'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 0 ]
}

@test "plan question: a Level line is required on a question the planner asks" {
  printf '## intent-char-1\nKind: intent\nAsked-by: framer-plan [claude]\nQ: q\nOptions: current, char\nRec: char [claude]\nPick: char [default]\n' > "$BATS_TEST_TMPDIR/picks.md"
  create 'Driver: hotspot sut/app/orders.py\nOracle: char-1\nKind: characterization'
  run bash "$CHECK" "$PLAN" "$EXP"
  [ "$status" -eq 1 ]
  [[ $output == *"picks.md asks intent-char-1 with no Level line. Say what the plan delivers now and after the answer"* ]]
}
