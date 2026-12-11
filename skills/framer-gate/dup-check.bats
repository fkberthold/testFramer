#!/usr/bin/env bats
# Tests for dup-check.sh, the gate's duplicate check (testFramer-own.174,
# .134). A bead's new test must add a unique kill, or a line or branch no
# test on main runs. Run 9's kill matrix found 8 of 40 tests adding neither.
# A test is redundant only when measured (.184): its kills count as known
# once the kill check ran every mutant on its lines that main doesn't kill.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  DC="$BATS_TEST_DIRNAME/dup-check.sh"
  TS="$BATS_TEST_DIRNAME/../framer-run/trace.sh"
  R="$BATS_TEST_TMPDIR/root"
  ID=framer-unit-more
  git init -q -b main "$R"
  mkdir -p "$R/harness/unit" "$R/sut/pkg" "$R/.framer/logs"
  printf '.framer/\n' > "$R/.gitignore"
  printf 'def f(x):\n    if x > 0:\n        return 1\n    return 2\n' > "$R/sut/pkg/m.py"
  printf 'def test_pos():\n    assert 1\n\n\ndef test_neg():\n    assert 1\n' > "$R/harness/unit/test_m.py"
  git -C "$R" add -A && git -C "$R" commit -qm base
  # A stand-in coverage run: each test's lines and branches by name.
  cat > "$R/.framer/cover-run" <<'SH'
case $TEST_NAME in
  test_pos|test_pos_again) l='[1, 2, 3, 7]' b='[[2, 3]]' m='[4, 5, 9]' ;;
  test_neg) l='[1, 2, 4]' b='[[2, 4]]' m='[3, 5, 7, 9]' ;;
  test_zero) l='[1, 2, 4, 5]' b='[[2, 4]]' m='[3, 7, 9]' ;;
  *) l='[]' b='[]' m='[]' ;;
esac
printf '{"files": {"%s/sut/pkg/m.py": {"executed_lines": %s, "missing_lines": %s, "executed_branches": %s}}}' "$ROOT" "$l" "$m" "$b" > "$OUT"
SH
  # Main's per-merge reports, as mutinc.sh leaves them.
  bash "$TS" covers "$R" --run "$(cat "$R/.framer/cover-run")" --logs "$R/.framer/logs/mutation/inc/covers/framer-unit-m" >/dev/null
}

# branch <test names...>: the bead adds a file with those tests.
branch() {
  git -C "$R" checkout -q -b "bead/$ID"
  : > "$R/harness/unit/test_more.py"
  for t in "$@"; do printf 'def %s():\n    assert 1\n\n\n' "$t" >> "$R/harness/unit/test_more.py"; done
  git -C "$R" add -A && git -C "$R" commit -qm more
  git -C "$R" checkout -q main
  git -C "$R" worktree add -q "$R/.framer/wt/$ID" "bead/$ID"
}

# mutants <id line status>...: the before run's rows for sut/pkg/m.py.
mutants() {
  mkdir -p "$R/.framer/gain"
  : > "$R/.framer/gain/mutants-before.tsv"
  while [[ $# -ge 3 ]]; do
    printf '%s\tsut/pkg/m.py\t%s\t%s\tx -> y\tother\n' "$1" "$2" "$3" >> "$R/.framer/gain/mutants-before.tsv"
    shift 3
  done
}

# ran <id>...: the kill check ran these mutants against the branch.
ran() {
  mkdir -p "$R/.framer/logs/kill/$ID"
  printf '%s\n' "$@" > "$R/.framer/logs/kill/$ID/kills-ran.txt"
  : > "$R/.framer/logs/kill/$ID.kills"
}

@test "a new test that runs only what main's tests run, and kills nothing new, is sent back as redundant" {
  branch test_pos_again
  # Main kills m_1. The kill check ran m_2, and the new test didn't kill it.
  mutants m.x_f__mutmut_1 3 killed m.x_f__mutmut_2 2 survived m.x_f__mutmut_9 4 survived
  ran m.x_f__mutmut_2
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 1 ]
  [[ $output == *"redundant: harness/unit/test_more.py::test_pos_again adds no unique kill and no line or branch main's 2 tests don't run"* ]]
}

# testFramer-own.184, run 10: device-checks' --time-offset 15 test ran no
# line main's tests didn't, and was the only killer of mutmut_697 on that
# line. The kill check never ran 697, so the test's kills weren't measured.
@test "a test with no new line whose live mutants the kill check never ran isn't measured, so it passes with a note" {
  branch test_pos_again
  mutants m.x_f__mutmut_1 3 killed m.x_f__mutmut_2 2 survived m.x_f__mutmut_3 3 no-tests
  ran m.x_f__mutmut_2
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"unmeasured: harness/unit/test_more.py::test_pos_again adds no line or branch over main, and the kill check ran 1 of the 2 live mutants on its lines, so it can't be judged"* ]]
  [[ $output != *"redundant:"* ]]
}

# Run 10's 697 sat on line 203 of an add_argument call that starts on 202.
# Coverage names a statement by its first line, mutmut by the mutated one.
@test "a live mutant on a later line of a statement the test runs counts as on its lines" {
  branch test_pos_again
  mutants m.x_f__mutmut_1 3 killed m.x_f__mutmut_8 8 survived
  ran m.x_f__mutmut_5
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"unmeasured: harness/unit/test_more.py::test_pos_again adds no line or branch over main, and the kill check ran 0 of the 1 live mutants on its lines"* ]]
}

@test "with no mutation data at all, a test with no new line isn't measured" {
  branch test_pos_again
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"unmeasured: harness/unit/test_more.py::test_pos_again adds no line or branch over main, and there's no mutation data for its lines, so it can't be judged"* ]]
}

@test "a mutant main kills, by the before run or by the kill check's old rows, needs no run" {
  branch test_pos_again
  mutants m.x_f__mutmut_1 3 killed m.x_f__mutmut_2 2 survived
  ran m.x_f__mutmut_5
  printf 'old\tm.x_f__mutmut_2\tsut/pkg/m.py\tharness.unit.test_m::test_pos\n' > "$R/.framer/logs/kill/$ID.kills"
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 1 ]
  [[ $output == *"redundant: harness/unit/test_more.py::test_pos_again"* ]]
}

@test "a strict expected failure is never redundant, since it pins a bug" {
  branch test_pos_again
  mutants m.x_f__mutmut_1 3 killed
  printf 'xfail: harness/unit/test_more.py:1 test_pos_again: strict expected failure, pins a real bug\nok: 1 new tests carry provenance and an assertion\n' > "$R/.framer/logs/gate-$ID.tests"
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: harness/unit/test_more.py::test_pos_again is a strict expected failure, which pins a bug, so it isn't judged redundant"* ]]
}

# testFramer-6ew.2: a checked-decision test covers lines main already runs.
# What it adds is the probe it catches by an assert, which writer.py check logs.
@test "a new test that catches a probe of checked decisions by an assert isn't redundant" {
  branch test_pos_again
  mutants m.x_f__mutmut_1 3 killed m.x_f__mutmut_2 2 survived
  ran m.x_f__mutmut_2
  printf 'caught\tsut/pkg/m.py:f:2:5:arm:T\tharness/unit/test_more.py::test_pos_again\tassert\nincidental\tsut/pkg/m.py:f:1:1:fn:zero\tharness/unit/test_more.py::test_pos_again\tcrash:TypeError\n' > "$R/.framer/logs/kill/$ID.probes"
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: harness/unit/test_more.py::test_pos_again catches 1 probe by an assert that no test on main checks"* ]]
}

@test "a new test with a line main doesn't run passes" {
  branch test_zero
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: harness/unit/test_more.py::test_zero adds 1 lines, 0 branches and 0 kills over main"* ]]
}

@test "a new test that kills a mutant no test on main kills passes, whatever it runs" {
  branch test_pos_again
  mkdir -p "$R/.framer/logs/kill"
  # kill-check's rows: a mutant only the new test kills, and one main kills too.
  printf 'new\tm.x_f__mutmut_3\tsut/pkg/m.py\tharness.unit.test_more::test_pos_again\nold\tm.x_f__mutmut_1\tsut/pkg/m.py\tharness.unit.test_m::test_pos\nnew\tm.x_f__mutmut_1\tsut/pkg/m.py\tharness.unit.test_more::test_pos_again\n' > "$R/.framer/logs/kill/$ID.kills"
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"ok: harness/unit/test_more.py::test_pos_again adds 0 lines, 0 branches and 1 kills over main"* ]]
}

@test "a new test with no footprint can't be judged, so the check exits 2 and names the reason" {
  branch test_nothing
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 2 ]
  [[ $output == *"dup-check: couldn't measure harness/unit/test_more.py::test_nothing: error: empty footprint"* ]]
}

@test "with no cover-run, or no new test, the check passes and says why" {
  branch test_pos_again
  mv "$R/.framer/cover-run" "$BATS_TEST_TMPDIR/cover-run"
  run bash "$DC" "$R" "$ID"
  [ "$status" -eq 0 ]
  [[ $output == *"dup-check: no cover-test verb or .framer/cover-run"* ]]
  mv "$BATS_TEST_TMPDIR/cover-run" "$R/.framer/cover-run"
  run bash "$DC" "$R" framer-unit-none
  [ "$status" -eq 0 ]
  [[ $output == *"dup-check: framer-unit-none adds no test"* ]]
}
