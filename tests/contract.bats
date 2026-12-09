#!/usr/bin/env bats
# Agreement checks between docs/design/skills.md and the rest of the rig that
# skills_static.bats doesn't make: labels, statuses, metadata, run.env keys
# and values, bead fields, pick keys, framer-cap-entry's files, PLAN_B.md and
# the harness template's ignores. The checks live in contract_checks.sh. Each
# runs on the real files, then on a copy with a planted defect that it must
# name by file and line.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  CHECK="$BATS_TEST_DIRNAME/contract_checks.sh"
  C="$BATS_TEST_TMPDIR/rig"
  mkdir -p "$C/docs/design"
  cp -R "$REPO/skills" "$REPO/agents" "$REPO/templates" "$C/"
  cp "$REPO/docs/design/skills.md" "$C/docs/design/"
  cp "$REPO/PLAN_B.md" "$C/"
  cp "$REPO/docs/manual.md" "$C/docs/"
}

real() {
  run "$CHECK" "$1" "$REPO"
  [ "$status" -eq 0 ] || { echo "status $status: $output"; return 1; }
}

planted() {
  run "$CHECK" "$1" "$C"
  [ "$status" -eq 1 ] || { echo "status $status: $output"; return 1; }
  [[ $output == *"$2"* ]] || { echo "no \"$2\" in: $output"; return 1; }
}

# Replace the first line matching $2 in a file of the copy with $3.
swap() { sed -i "0,/$2/s//$3/" "$C/$1"; }

@test "harness ignore: results/ and __pycache__/ anywhere under harness/, tests kept" {
  real harness-ignore
}

@test "harness ignore: catches a template that tracks __pycache__/" {
  printf 'results/\n' > "$C/templates/harness/.gitignore"
  planted harness-ignore "harness/support/lifecycle/__pycache__/fixture.cpython-313.pyc isn't ignored"
}

@test "harness ignore: catches a template that hides test files" {
  printf 'results/\n__pycache__/\n*.py\n' > "$C/templates/harness/.gitignore"
  planted harness-ignore "harness/e2e/test_happy_path.py is ignored"
}

@test "labels: every label the rig sets or reads is in section 6" {
  real labels
}

@test "labels: catches a misspelled label in a skill" {
  swap skills/framer-work/SKILL.md '--add-label awaiting-read' '--add-label awaiting_read'
  planted labels "skills/framer-work/SKILL.md:"
  [[ $output == *"awaiting_read isn't a label in"* ]]
}

@test "statuses: every bd status the rig uses is in section 6" {
  real statuses
}

@test "statuses: catches a status bd beads don't take here" {
  swap skills/framer-gate/SKILL.md '--status deferred' '--status skipped'
  planted statuses "skills/framer-gate/SKILL.md:"
  [[ $output == *"skipped isn't a status in"* ]]
}

@test "metadata: every metadata key the rig writes or reads is in section 9" {
  real metadata
}

@test "metadata: catches a key the contract doesn't name" {
  swap skills/framer-gate/SKILL.md 'merged_minute=\$T' 'merge_minute=$T'
  planted metadata "merge_minute isn't a metadata key in"
}

@test "run.env: template, contract and PLAN_B.md agree on keys and values" {
  real run-env
}

@test "run.env: catches a template key the contract lacks" {
  printf 'SPARE_MINUTES=5\n' >> "$C/templates/framer/run.env"
  planted run-env "templates/framer/run.env:"
  [[ $output == *"SPARE_MINUTES isn't in"* ]]
}

@test "run.env: catches a default that differs from the template" {
  swap docs/design/skills.md '^UNREAD_CAP=2$' 'UNREAD_CAP=3'
  planted run-env "UNREAD_CAP is 3 in docs/design/skills.md, 2 in templates/framer/run.env"
}

@test "run.env: catches a PLAN_B.md clock row that differs from the template" {
  swap PLAN_B.md '^| CHECK_STOP | 75 |' '| CHECK_STOP | 80 |'
  planted run-env "PLAN_B.md:"
  [[ $output == *"CHECK_STOP is 80, templates/framer/run.env has 75"* ]]
}

@test "run.env: catches a skill appending a key nobody defines" {
  swap skills/framer-run/SKILL.md 'echo "UNREAD_CAP=3"' 'echo "CAP=3"'
  planted run-env "skills/framer-run/SKILL.md:"
  [[ $output == *"appends CAP, which isn't a default or run-time key"* ]]
}

@test "bead fields: contract, framer-plan and check-plan.sh list the same fields" {
  real bead-fields
}

@test "bead fields: catches a test template field the contract lacks" {
  sed -i '/^Oracle: dict-2, doc-12$/a Owner: <who>' "$C/skills/framer-plan/SKILL.md"
  planted bead-fields "skills/framer-plan/SKILL.md:"
  [[ $output == *"test template fields"* ]]
}

@test "bead fields: catches a field check-plan.sh doesn't treat as a field" {
  sed -i 's/Provides|Calls|Files|Verify|Proof/Provides|Files|Verify|Proof/' "$C/skills/framer-plan/check-plan.sh"
  planted bead-fields "Calls"
}

@test "pick keys: contract, report rules, picks template and PLAN_B.md raise the same keys" {
  real pick-keys
}

@test "pick keys: catches a key missing from the contract" {
  sed -i '/^| strategy | plan top-down/d' "$C/docs/design/skills.md"
  planted pick-keys "docs/design/skills.md:"
  [[ $output == *"lacks strategy"* ]]
}

@test "entry files: framer-cap-entry's Files match the harness template's top level" {
  real entry-files
}

@test "entry files: catches a template file no Files line lists" {
  touch "$C/templates/harness/Makefile"
  planted entry-files "skills/framer-plan/SKILL.md:"
  [[ $output == *"harness/Makefile"* ]]
}

@test "PLAN_B.md: report labels and lanes match the contract" {
  real plan-b
}

@test "PLAN_B.md: catches a renamed report label and a missing lane" {
  swap PLAN_B.md '^HOLES:        \.\.\.$' 'GAPS:         ...'
  swap PLAN_B.md '^\*\*docs\.\*\*' '**documents.**'
  planted plan-b "PLAN_B.md:"
  [[ $output == *"GAPS"* ]]
  [[ $output == *"lane docs"* ]]
}

@test "Frank's words: contract and manual list the same, and a skill defines each" {
  real franks-words
}

@test "Frank's words: catches a word the manual lacks and one no skill defines" {
  sed -i '/^| `hold` | stops pulling reserve beads |$/d' "$C/docs/manual.md"
  sed -i 's/^| `pull <bead-id>` | pulls that reserve bead next |$/&\n| `skip <bead-id>` | skips it |/' "$C/docs/design/skills.md"
  planted franks-words "docs/manual.md:"
  [[ $output == *"lacks hold, which docs/design/skills.md"* ]]
  [[ $output == *"Frank's word skip isn't defined in any skill"* ]]
}

@test "Frank's words: catches a skill that offers a batch word the table lacks" {
  sed -i 's/^Ask Frank: `accept, rework <why>, drop <why> or ask <question>?` Then wait.$/&\nSay "accept all five" to take them together./' "$C/skills/framer-gate/SKILL.md"
  planted franks-words 'skills/framer-gate/SKILL.md:'
  [[ $output == *'offers "accept all five", which no row of docs/design/skills.md'* ]]
}
