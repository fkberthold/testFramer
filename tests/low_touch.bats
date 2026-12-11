#!/usr/bin/env bats
# testFramer-own.104: a pick is only for intent or stakes. Mechanics are
# defaults, subprocess coverage needs no pick, and slow tests leave later
# runs without one. In rehearsal 1, 3 of 7 picks were mechanics.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

# The raise-as-pick table in report.md, one key a line.
pick_keys() {
  awk '/^Raise these keys yourself/ { on = 1 } on && /^\| [a-z]/ { print $2 } on && /^Raise these as defaults/ { exit }' \
    "$ROOT/skills/framer-recon/report.md"
}
default_keys() {
  awk '/^Raise these as defaults/ { on = 1 } on && /^\| [a-z]/ { print $2 } on && /^Add a key/ { exit }' \
    "$ROOT/skills/framer-recon/report.md"
}

@test "report.md: coverage, cleanup and tool-property are defaults, not picks" {
  [ "$(default_keys | paste -sd" ")" = "coverage strategy cleanup tool-property tool-<layer> isolation home-<layer>," ]
  run pick_keys
  [[ " ${lines[*]} " != *" coverage "* ]]
  [[ " ${lines[*]} " != *" cleanup "* ]]
  [[ " ${lines[*]} " == *" cut "* ]]
  [[ " ${lines[*]} " == *" intent-<id> "* ]]
  grep -q '`Pick: <rec> \[default\]`' "$ROOT/skills/framer-recon/report.md"
}

@test "report.md: DECIDE order names no default, and DEFAULT lines have a rule" {
  order=$(grep -A1 '^- Order them' "$ROOT/skills/framer-recon/report.md")
  [[ $order != *coverage* && $order != *cleanup* ]]
  grep -q '^## DEFAULT lines' "$ROOT/skills/framer-recon/report.md"
  ! grep -q '^DECIDE:.*cleanup' "$ROOT/skills/framer-recon/report.md"
}

@test "the coverage lane writes a DEFAULT line for coverage, never a DECIDE line" {
  grep -q '^DEFAULT: coverage:' "$ROOT/agents/framer-recon-coverage.md"
  ! grep -q '^DECIDE: coverage:' "$ROOT/agents/framer-recon-coverage.md"
  grep -q 'subcov.sh" detect' "$ROOT/agents/framer-recon-coverage.md"
  grep -q 'subcov.sh'"'"' config' "$ROOT/agents/framer-recon-coverage.md"
  grep -q '^SUBPROCESS: coverage includes CLI subprocesses' "$ROOT/agents/framer-recon-coverage.md"
}

@test "the picks template lists the defaults apart from the picks" {
  grep -q 'Defaults: coverage, cleanup' "$ROOT/templates/framer/picks.md"
  ! grep -q 'Keys:.*coverage' "$ROOT/templates/framer/picks.md"
}

@test "framer.sh picks skips a default, and pick replaces it with Frank's word" {
  load helpers
  W="$BATS_TEST_TMPDIR/w"
  mkdir -p "$W/.framer"
  git -C "$W" init -q
  printf '## coverage\nQ: q\nRec: pytest-cov [claude]\nWhy: no SUT edit\nPick: pytest-cov [default]\n\n## cut\nQ: q\nRec: e2e [claude]\nPick:\n' > "$W/.framer/picks.md"
  cd "$W"
  run bash "$ROOT/skills/framer-run/framer.sh" picks
  [ "$output" = cut ]
  bash "$ROOT/skills/framer-run/framer.sh" pick coverage coverage-run
  grep -qx 'Pick: coverage-run \[frank\]' "$W/.framer/picks.md"
}

@test "the tests lane runs slow-tests.sh after run 1, and a slow test gets no FAILED line" {
  grep -q 'slow-tests.sh" "$ROOT" "$ROOT/.framer/logs/tests-run-1.log"\|slow-tests.sh "$ROOT" "$ROOT/.framer/logs/tests-run-1.log"' "$ROOT/agents/framer-recon-tests.md"
  grep -q '^SLOW: <test id>' "$ROOT/agents/framer-recon-tests.md"
  grep -q 'A slow test that fails gets no fix round' "$ROOT/agents/framer-recon-tests.md"
}

@test "run.env: the slow-test cap is 60 s" {
  grep -qx 'SLOW_TEST_SECONDS=60' "$ROOT/templates/framer/run.env"
}

@test "wrap reports a slow test as not run, and measures with the subprocess config" {
  grep -q 'slow.txt.*not run' "$ROOT/skills/framer-run/SKILL.md"
  grep -q 'SUBPROCESS: coverage includes' "$ROOT/skills/framer-run/SKILL.md"
}
