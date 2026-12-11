#!/usr/bin/env bats
# testFramer-own.111: a test over the slow-test cap stays out of the fast
# loops but runs once in the background, under coverage and with its own fix
# rounds. In rehearsal 1 run 6 a deselected 158 s test dropped out of the
# coverage baseline, and its libz failure was never fixed.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  A="$ROOT/agents/framer-recon-slow.md"
}

@test "framer-recon-slow: a background agent that writes recon/slow.md" {
  [ -f "$A" ]
  sed -n '/^---$/,/^---$/p' "$A" | grep -qx 'background: true'
  grep -q 'recon/slow.md' "$A"
  grep -q '^LINE: SLOW RUN: pending' "$A"
  grep -q '^RESULT: <test id> | <passed, failed or fixed> | <seconds>s' "$A"
}

@test "framer-recon-slow: runs the slow ids under the suite lock, after mutation" {
  grep -q 'suite-lock.sh "$ROOT" slow' "$A"
  grep -q 'sut-env.sh "$ROOT" --slow' "$A"
  grep -q 'recon/mutation.md' "$A"
  grep -q 'slow-run.sh" merge "$ROOT/.framer/gain/before.tsv"' "$A"
}

@test "framer-recon-slow: fix rounds use the tests lane's classes and land before the build" {
  grep -q '| rig |' "$A"
  grep -q 'sut-config' "$A"
  grep -q 'framer: add <package> for the SUT' "$A"
  grep -q 'Stop after three rounds' "$A"
}

@test "framer-recon-slow: wrap reruns once if the budget allows, else not run at wrap" {
  grep -q 'PHASE=wrap\|PHASE `wrap`' "$A"
  grep -q 'slow-run.sh" budget "$ROOT"' "$A"
  grep -q '^WRAP: not run at wrap' "$A"
}

@test "framer-recon starts the slow run with the lanes, and goes final without it" {
  S="$ROOT/skills/framer-recon/SKILL.md"
  grep -q 'framer-recon-slow' "$S"
  grep -q 'PHASE=before' "$S"
  grep -q 'shape map standup tests surface tools coverage stakes docs history mutation slow' "$S"
  grep -q 'goes final without waiting for it' "$S"
}

@test "the tests lane leaves a failing slow test to the slow run" {
  grep -q 'framer-recon-slow' "$ROOT/agents/framer-recon-tests.md"
  ! grep -q 'later runs leave it out' "$ROOT/agents/framer-recon-tests.md"
  grep -q 'A slow test that fails gets no fix round here, and no fix' "$ROOT/agents/framer-recon-tests.md"
}

@test "mutation names the slow cap as the reason, never a missing install" {
  M="$ROOT/agents/framer-recon-mutation.md"
  grep -q '<x> slow test excluded from mutation' "$M"
  grep -q 'never call it not installed' "$M"
}

@test "report.md: EXISTING shows the slow run pending, then its result" {
  grep -q 'slow run pending' "$ROOT/skills/framer-recon/report.md"
  grep -q 'recon/slow.md' "$ROOT/skills/framer-recon/report.md"
}

@test "framer-run: one waiter covers mutation and the slow run, and wrap reruns slow tests" {
  R="$ROOT/skills/framer-run/SKILL.md"
  grep -q 'recon/mutation.md" "$ROOT/.framer/recon/slow.md"' "$R"
  grep -q 'framer-recon-slow.*PHASE=wrap\|PHASE=wrap.*framer-recon-slow' "$R"
  grep -q 'not run at wrap' "$R"
}

@test "workers and the gate skip slow tests through harness/run" {
  grep -q 'slow.txt' "$ROOT/skills/framer-work/SKILL.md"
  grep -q 'slow.txt' "$ROOT/skills/framer-gate/SKILL.md"
  grep -q 'slow.txt' "$ROOT/templates/harness/run"
  grep -q 'slow.txt' "$ROOT/templates/harness/README.md"
}

@test "the viewer shows the slow run in the draft and the bar" {
  J="$ROOT/templates/framer/viewer/viewer.js"
  grep -q '"mutation", "slow"' "$J"
  grep -q 'p.slow' "$J"
}

@test "the contract and the manual describe the slow run" {
  grep -q 'framer-recon-slow' "$ROOT/docs/design/skills.md"
  grep -q 'recon/slow.md' "$ROOT/docs/design/skills.md"
  grep -q 'recon/slow.md' "$ROOT/docs/manual.md"
}
