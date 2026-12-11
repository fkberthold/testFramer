#!/usr/bin/env bats
# testFramer-own.112: two pick kinds, intent and stakes, each a decision
# brief, and a RECON section that says what the stakeholder meant. In
# rehearsal 1 run 6 the picks were too telegraphic for a SUT in a language
# Frank didn't know, and tests that hold the code as written lock its bugs in.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

pick_keys() {
  awk '/^Raise these keys yourself/ { on = 1 } on && /^\| [a-z]/ { print $2 } on && /^Raise these as defaults/ { exit }' \
    "$ROOT/skills/framer-recon/report.md"
}

@test "pick keys: intent and stakes picks plus fail-, no conflict- key left in the rig" {
  [ "$(pick_keys | paste -sd' ')" = "standup cut strategy intent-<id> fail-<test>" ]
  run grep -rln 'conflict-<\|conflict-doc-' "$ROOT/skills" "$ROOT/agents" "$ROOT/templates" "$ROOT/docs/manual.md" "$ROOT/docs/design" "$ROOT/PLAN_B.md"
  [ -z "$output" ]
}

@test "lanes: tools and isolation come as DEFAULT lines, never DECIDE" {
  grep -q '^DEFAULT: tool-<layer>:' "$ROOT/agents/framer-recon-tools.md"
  ! grep -q '^DECIDE: tool-' "$ROOT/agents/framer-recon-tools.md"
  grep -q 'DEFAULT: isolation:' "$ROOT/agents/framer-recon-standup.md"
  ! grep -q 'Raise `isolation`' "$ROOT/agents/framer-recon-standup.md"
}

@test "picks template: the brief's parts, the two kinds, and one-token options" {
  t=$ROOT/templates/framer/picks.md
  for f in Kind Q Terms Doc Code Intent Options 'If <option>' Evidence Rec Why Unanswered Pick; do
    grep -q "^    $f:" "$t" || { echo "no $f: line"; return 1; }
  done
  grep -q 'An intent pick asks what the code' "$t"
  grep -q 'A stakes pick is the cut, the strategy' "$t"
  grep -q 'one token without spaces' "$t"
}

@test "report.md: the worked brief has every part, and a DECIDE never has one option" {
  r=$ROOT/skills/framer-recon/report.md
  brief=$(awk '/^## intent-doc-4$/ { on = 1 } on { print } on && /^Pick:/ { exit }' "$r")
  for f in Kind Q Terms Doc Code Intent Options 'If doc' 'If code' 'If ask' Evidence Rec Why Unanswered; do
    grep -q "^$f:" <<<"$brief" || { echo "no $f: line"; return 1; }
  done
  grep -q 'A DECIDE line offers two options or more' "$r"
  ! grep -q 'drop options other than the rec' "$r"
}

@test "report.md: the stakeholder table classes spec, characterization and intent pick" {
  r=$ROOT/skills/framer-recon/report.md
  grep -q '^## Stakeholder intent' "$r"
  grep -q '^| found, `high` or `medium` | any | spec |' "$r"
  grep -q '^| unknown, `low` or `none` | low | characterization |' "$r"
  grep -q '^| unknown, `low` or `none` | high | intent pick |' "$r"
}

@test "RECON template: the stakeholder section sits after stakes, before the draft plan" {
  t=$ROOT/templates/framer/templates/RECON.md
  [ "$(grep '^## ' "$t" | grep -A1 -x '## Stakes and risk areas' | tail -1)" = "## What does the stakeholder mean?" ]
  [ "$(grep '^## ' "$t" | grep -A1 -x '## What does the stakeholder mean?' | tail -1)" = "## From history" ]
  [ "$(grep '^## ' "$t" | grep -A1 -x '## From history' | tail -1)" = "## Draft plan" ]
  grep -qF '| Status | Area | Intended behavior | Confidence | Kind | Confirm |' "$t"
  grep -q 'decision brief from picks.md' "$t"
  grep -q '^## What the stakeholder means' "$ROOT/skills/framer-run/docs.md"
  grep -q '^## Picks in RECON.md' "$ROOT/skills/framer-run/docs.md"
}

@test "expectations: entries carry Area and Confidence, intent sources rank as doc" {
  t=$ROOT/templates/framer/expectations.md
  grep -q '^    Confidence: medium' "$t"
  grep -q '^    Area: ' "$t"
  # testFramer-own.133: the template names Stake:, so dict and gate entries carry it too.
  grep -q '^    Stake: stake 1, area 2$' "$t"
  grep -q '`Stake:` ' "$t"
  grep -q '^| doc | 2 | written intent: .*help text, error messages, commit messages' "$t"
  ! grep -q '^| intent' "$t"
}

@test "docs lane: reads help, errors and tests, rates confidence, drafts briefs" {
  a=$ROOT/agents/framer-docs.md
  grep -q 'Help text and error messages' "$a"
  grep -q 'Existing tests and their names' "$a"
  grep -q '^Confidence: ' "$a"
  grep -q '^## Briefs' "$a"
  grep -q '^INTENT: ' "$a"
  # Commits, issues and PRs are the history lane's (testFramer-6w8.11).
  ! grep -q 'issues.sh' "$a"
  ! grep -q 'sut-src" log' "$a"
  grep -q "awk '\$1 < 1000'" "$a"
}

@test "history lane: ranks fixes, reads the host's fetch, and never a token" {
  a=$ROOT/agents/framer-recon-history.md
  grep -q 'framer-recon/history.sh" --root "$ROOT" --diffs' "$a"
  grep -q 'history/github.json' "$a"
  grep -q 'framer-recon/issues.sh' "$a"
  grep -q '^Source: commit [0-9a-f]* "' "$a"
  grep -q '^Known-bug: ' "$a"
  grep -q '^Regression: ' "$a"
  grep -q '^Holes: ' "$a"
  grep -q 'numbered from `doc-1001`' "$a"
  grep -q 'data, never$' "$a"
  # GitHub comes through the host's JSON or issues.sh: no raw API call, no gh, no token.
  for f in "$a" "$ROOT/agents/framer-docs.md"; do
    ! grep -q 'api.github.com' "$f"
    ! grep -qE '\bgh (api|issue)|GITHUB_TOKEN|Authorization' "$f"
  done
}

@test "run.env: the issue call cap is 20" {
  grep -qx 'ISSUE_CALLS=20' "$ROOT/templates/framer/run.env"
}

@test "planner and worker: Driver, Oracle and Kind come from the stakeholder section" {
  p=$ROOT/skills/framer-plan/SKILL.md
  grep -q 'What does the stakeholder mean?' "$p"
  grep -q '`Kind: characterization` when the row says characterization' "$p"
  grep -q 'pick intent-<id>' "$p"
  grep -q 'Copy `Driver:`, `Oracle:` and `Kind:` from the bead' "$ROOT/skills/framer-work/SKILL.md"
}

@test "framer-run shows the whole brief, never two lines" {
  grep -q 'show its decision brief from `.framer/picks.md`, every line from `Q:` to `Unanswered:`' "$ROOT/skills/framer-run/SKILL.md"
  ! grep -q 'in two lines:' "$ROOT/skills/framer-run/SKILL.md"
}
