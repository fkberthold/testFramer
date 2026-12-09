#!/usr/bin/env bats
# testFramer-own.147, decided by Frank: strategy is a DEFAULT, risk, for a
# none, thin or unknown suite, with the class and its numbers as the reason.
# A mature suite still gets a strategy pick with a full brief. Run 8 asked
# the strategy at 30.8% line coverage, where the answer was already known.

setup() {
  load helpers
  isolate_home
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  W="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$W"
  cp -R "$BATS_TEST_DIRNAME/docs/framer" "$W/.framer"
  cp -R "$BATS_TEST_DIRNAME/docs/sut" "$W/sut"
  mkdir -p "$W/.framer/templates"
  cp "$ROOT"/templates/framer/templates/*.md "$W/.framer/templates/"
  F=$W/.framer
  R=$ROOT/skills/framer-recon/report.md
}

check() { python3 "$ROOT/skills/framer-run/docs-check.py" "$F" "$@"; }

strategy_open() {
  printf '\n## strategy\nKind: stakes\nQ: Plan top-down from risk, or from the gaps the suite leaves in the risk modules?\nTerms: line coverage is the share of lines a test ran.\nOptions: risk, gaps\nIf risk: the plan builds top down. Risk: known gaps wait.\nIf gaps: the plan builds gap tests first. Risk: the top layer waits.\nEvidence: MATURITY line (recon/coverage.md)\nRec: risk [claude]\nWhy: The suite is thin. Gap tests need a suite to fill.\nUnanswered: the plan takes the rec.\nPick:\n' >> "$F/picks.md"
}

maturity() { sed -i "s/^MATURITY: .*/MATURITY: $1/" "$F/recon/coverage.md"; }

@test "report.md: strategy is a default for none, thin and unknown, and a pick only when mature" {
  defaults=$(awk '/^Raise these as defaults/ { on = 1 } on && /^\| strategy \|/ { print; exit }' "$R")
  [[ $defaults == *'`DEFAULT: strategy:`'* ]]
  [[ $defaults == *'none, thin or unknown'* ]]
  raise=$(awk '/^Raise these keys yourself/ { on = 1 } on && /^\| strategy \|/ { print; exit }' "$R")
  [[ $raise == *'mature'* ]]
  grep -q 'strategy gaps' "$R"
  # The example report is thin, so its strategy is a DEFAULT line.
  grep -q '^DEFAULT:      strategy  risk   (thin' "$R"
  ! grep -q '^DECIDE:       strategy' "$R"
}

@test "report.md: the unknown class keeps its NOTE line" {
  grep -q 'unknown, degraded run' "$R"
  grep -q 'and add a NOTE' "$R"
}

@test "picks template: strategy listed with the defaults when the suite isn't mature" {
  t=$ROOT/templates/framer/picks.md
  grep -q 'The strategy is a default, risk, unless the suite is mature' "$t"
  grep -q 'strategy (none, thin or unknown suite)' "$t"
}

@test "the coverage lane writes the line maturity.sh prints, DEFAULT or DECIDE" {
  a=$ROOT/agents/framer-recon-coverage.md
  grep -q '^DEFAULT: strategy: risk (<class and numbers>) recon/coverage.md$' "$a"
  grep -q '^  or  DECIDE: strategy: risk, gaps (rec gaps) recon/coverage.md$' "$a"
}

@test "RECON rules: the strategy default is a Default row naming the class and strategy gaps" {
  d=$ROOT/skills/framer-run/docs.md
  grep -q 'The strategy is a Default row too' "$d"
  grep -q '`strategy gaps`' "$d"
}

@test "manual 4.2: the class table says where strategy is a default and where it's a pick" {
  m=$ROOT/docs/manual.md
  grep -qF '| Class | Means | Strategy |' "$m"
  grep -qF '| thin | under 80% line overall, or under 70% on the risk modules | default `risk` |' "$m"
  grep -qF '| mature | at or over both (`MATURE_LINE`, `MATURE_RISK`) | pick, rec `gaps` |' "$m"
  grep -q 'say `strategy gaps`' "$m"
}

@test "planner: a default strategy reads the same as a pick" {
  grep -q 'A `\[default\]` strategy counts the same' "$ROOT/skills/framer-plan/SKILL.md"
}

@test "docs-check: an open strategy pick on a thin suite fails, a default passes" {
  strategy_open
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"picks.md:"*"strategy is open on a thin suite. Make it a default, Pick: risk [default], with the class and its numbers on Why"* ]]
}

@test "docs-check: an open strategy pick on a mature suite is a pick like any other" {
  maturity 'mature, 412 tests ran, 89.0% line (178\/200), risk modules 97.5% (78\/80), mature at 80\/70'
  strategy_open
  run check RECON
  [[ $output != *"strategy is open"* ]]
}

@test "docs-check: a strategy default on a thin suite needs no brief" {
  printf '\n## strategy\nKind: stakes\nQ: q\nRec: risk [claude]\nWhy: thin, 18 tests ran, 70.0%% line, risk modules 50.0%%\nPick: risk [default]\n' >> "$F/picks.md"
  run check RECON
  [[ $output != *"strategy"* ]]
}
