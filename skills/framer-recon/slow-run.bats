#!/usr/bin/env bats
# slow-run.sh backs framer-recon-slow, which runs each test over the
# slow-test cap once in the background (testFramer-own.111). In rehearsal 1
# run 6 a deselected 158 s test dropped out of the coverage baseline, and its
# libz failure was never fixed.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SR="$REPO/skills/framer-recon/slow-run.sh"
  W="$BATS_TEST_TMPDIR/work"
  mkdir -p "$W/.framer/gain" "$W/.framer/recon" "$W/.framer/logs/slow"
  B="$W/.framer/gain/before.tsv"
  S="$W/.framer/logs/slow/slow.tsv"
  printf 'sut/tally/__main__.py\t3\t30\t4-30\nsut/tally/count.py\t10\t10\t\nsut/tally/sign.py\t2\t8\t3-8\n' > "$B"
  printf 'sut/tally/__main__.py\t20\t30\t1-3,12-18\nsut/tally/corpus.py\t5\t6\t9\n' > "$S"
}

@test "no argument prints usage and exits 2" {
  run bash "$SR"
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
}

@test "merge: a line counts as covered when either run covered it" {
  run bash "$SR" merge "$B" "$S"
  [ "$status" -eq 0 ]
  # __main__: missed 4-30 before, 1-3 and 12-18 in the slow run. Both missed 12-18.
  [ "$(sed -n 1p "$B")" = $'sut/tally/__main__.py\t23\t30\t12-18' ]
  grep -qx $'sut/tally/count.py\t10\t10\t' "$B"
}

@test "merge: a file only the slow run measured is added, in path order" {
  bash "$SR" merge "$B" "$S"
  [ "$(cut -f1 "$B" | paste -sd' ')" = "sut/tally/__main__.py sut/tally/corpus.py sut/tally/count.py sut/tally/sign.py" ]
  grep -qx $'sut/tally/corpus.py\t5\t6\t9' "$B"
}

@test "merge: prints what the slow run added" {
  run bash "$SR" merge "$B" "$S"
  [ "$output" = "MERGED: +25 lines in 2 files, 40 of 54 covered, was 15 of 48" ]
}

@test "merge: running it twice changes nothing more" {
  bash "$SR" merge "$B" "$S"
  cp "$B" "$BATS_TEST_TMPDIR/once"
  run bash "$SR" merge "$B" "$S"
  cmp "$B" "$BATS_TEST_TMPDIR/once"
  [[ $output == "MERGED: +0 lines in 0 files"* ]]
}

@test "merge: a branch counts as covered when either run covered it" {
  printf 'sut/a.py\t5\t10\t6-10\t1\t4\t2>3,4>5,6>8\n' > "$B"
  printf 'sut/a.py\t8\t10\t1-2\t2\t4\t2>3,7>9\n' > "$S"
  bash "$SR" merge "$B" "$S"
  [ "$(cat "$B")" = $'sut/a.py\t10\t10\t\t3\t4\t2>3' ]
}

@test "merge: no before.tsv means the slow run's rows are the baseline" {
  rm "$B"
  run bash "$SR" merge "$B" "$S"
  [ "$status" -eq 0 ]
  cmp "$B" <(LC_ALL=C sort "$S")
}

@test "merge: a missing slow report exits 1 and leaves before.tsv alone" {
  cp "$B" "$BATS_TEST_TMPDIR/orig"
  run bash "$SR" merge "$B" "$W/nope.tsv"
  [ "$status" -eq 1 ]
  cmp "$B" "$BATS_TEST_TMPDIR/orig"
}

# budget reads the slow run's times and the build clock.
budget_env() {
  printf 'BUILD_MINUTES=90\nBUILD_START=%s\n' "$1" > "$W/.framer/run.env"
}

@test "budget: room for the slow tests plus 3 minutes of wrap runs them" {
  budget_env $(( $(date +%s) - 80 * 60 ))
  printf 'STATUS: done\nRESULT: tests/test_nuitka.py::test_build | fixed | 158s | devbox add zlib | .framer/logs/slow-run-2.log\n---\n' > "$W/.framer/recon/slow.md"
  run bash "$SR" budget "$W"
  [ "$status" -eq 0 ]
  [[ $output == "RUN: 1 slow test, about 158s, "*"s left" ]]
}

@test "budget: too little time left says not run at wrap" {
  budget_env $(( $(date +%s) - 87 * 60 ))
  printf 'STATUS: done\nRESULT: tests/test_nuitka.py::test_build | passed | 158s | none | x.log\n---\n' > "$W/.framer/recon/slow.md"
  run bash "$SR" budget "$W"
  [ "$status" -eq 1 ]
  [[ $output == "NOT RUN: not run at wrap, 338s needed, "*"s left" ]]
}

@test "budget: with no slow run result it takes the tests lane's SLOW times" {
  budget_env $(( $(date +%s) - 10 * 60 ))
  printf 'STATUS: done\nSLOW: tests/a.py::test_x | 61.9s | over the 60 s cap, failed, left out of fast runs\nSLOW: tests/b.py::test_y | 70.2s | over the 60 s cap, passed, left out of fast runs\n---\n' > "$W/.framer/recon/tests.md"
  run bash "$SR" budget "$W"
  [ "$status" -eq 0 ]
  [[ $output == "RUN: 2 slow tests, about 133s, "* ]]
}

@test "budget: with no build clock it says not run at wrap" {
  printf 'BUILD_MINUTES=90\n' > "$W/.framer/run.env"
  printf 'STATUS: done\nRESULT: tests/a.py::test_x | passed | 5s | none | x.log\n---\n' > "$W/.framer/recon/slow.md"
  run bash "$SR" budget "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "NOT RUN: not run at wrap, no BUILD_START in run.env" ]
}

@test "budget: no slow test exits 2" {
  budget_env "$(date +%s)"
  run bash "$SR" budget "$W"
  [ "$status" -eq 2 ]
  [ "$output" = "NONE: no slow test" ]
}
