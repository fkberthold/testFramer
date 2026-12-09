#!/usr/bin/env bats
# slow-tests.sh reads per-test times from a suite log and deselects each test
# over the cap from later runs. In rehearsal 1 a 170 s test that compiles a
# binary ran 3 times, held the suite lock and left the mutation run 2
# minutes (testFramer-own.104).

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SLOW="$REPO/skills/framer-recon/slow-tests.sh"
  W="$BATS_TEST_TMPDIR/work"
  mkdir -p "$W/.framer/logs"
  LOG="$W/.framer/logs/tests-run-1.log"
  cat > "$LOG" <<'EOF'
........F.                                                    [100%]
============================= slowest durations =============================
170.02s call     tests/test_nuitka_binary.py::test_build
2.10s setup    tests/test_nuitka_binary.py::test_build
61.50s call     tests/test_big.py::test_corpus[large]
0.40s teardown tests/test_big.py::test_corpus[large]
59.90s call     tests/test_net.py::test_fetch
=========================== short test summary info ===========================
FAILED tests/test_big.py::test_corpus[large] - AssertionError
1 failed, 9 passed in 300.12s
EOF
}

@test "no argument prints usage and exits 2" {
  run bash "$SLOW"
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
}

@test "each test over the cap gets a SLOW line with its time, phases added" {
  run bash "$SLOW" "$W" "$LOG" 60
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "SLOW: tests/test_nuitka_binary.py::test_build | 172.1s | over the 60 s cap, passed, left out of fast runs, runs once in the background" ]
  [ "${lines[1]}" = "SLOW: tests/test_big.py::test_corpus[large] | 61.9s | over the 60 s cap, failed, left out of fast runs, runs once in the background" ]
}

@test "the ids land in slow.txt once, whatever the reruns" {
  bash "$SLOW" "$W" "$LOG" 60
  bash "$SLOW" "$W" "$LOG" 60
  [ "$(cat "$W/.framer/slow.txt")" = $'tests/test_nuitka_binary.py::test_build\ntests/test_big.py::test_corpus[large]' ]
}

@test "the cap comes from run.env's last SLOW_TEST_SECONDS" {
  printf 'SLOW_TEST_SECONDS=60\nSLOW_TEST_SECONDS=59\n' > "$W/.framer/run.env"
  run bash "$SLOW" "$W" "$LOG"
  [ "${#lines[@]}" -eq 3 ]
  [[ ${lines[2]} == "SLOW: tests/test_net.py::test_fetch | 59.9s | over the 59 s cap"* ]]
}

@test "with no setting the cap is 60 s" {
  run bash "$SLOW" "$W" "$LOG"
  [ "${#lines[@]}" -eq 2 ]
}

@test "go test -v times count too" {
  printf -- '--- PASS: TestQuick (0.01s)\n--- FAIL: TestBuildBinary (95.30s)\n' > "$LOG"
  run bash "$SLOW" "$W" "$LOG" 60
  [ "$output" = "SLOW: TestBuildBinary | 95.3s | over the 60 s cap, failed, left out of fast runs, runs once in the background" ]
}

@test "nothing over the cap prints nothing and writes no list" {
  run bash "$SLOW" "$W" "$LOG" 500
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$W/.framer/slow.txt" ]
}

@test "a missing log exits 1" {
  run bash "$SLOW" "$W" "$W/nope.log" 60
  [ "$status" -eq 1 ]
}
