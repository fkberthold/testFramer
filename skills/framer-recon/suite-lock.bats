#!/usr/bin/env bats
# suite-lock.sh runs one suite at a time against the stand-up's services
# (testFramer-own.95). On one run an early mutation baseline and the tests
# lane ran at once on one Postgres. The SUT's tests use fixed database
# names, so each run dropped the other's, and 247 tests errored.

setup() {
  L="$BATS_TEST_DIRNAME/suite-lock.sh"
  R="$BATS_TEST_TMPDIR/root"
  mkdir -p "$R/.framer"
}

# Wait up to 10 s for a background suite to take the lock. Under a parallel
# bats run a fixed sleep can end before it does.
held() {
  local _
  for _ in $(seq 200); do
    [ -s "$R/.framer/logs/suite.holder" ] && return 0
    sleep 0.05
  done
  return 1
}

@test "runs the command and returns its exit status" {
  run bash "$L" "$R" tests -- sh -c 'echo ran; exit 3'
  [ "$status" -eq 3 ]
  [ "$output" = "ran" ]
}

@test "a second suite waits until the first one ends" {
  log="$BATS_TEST_TMPDIR/log"
  bash "$L" "$R" mutation -- sh -c "echo a-start >> '$log'; sleep 2; echo a-end >> '$log'" &
  held
  run bash "$L" "$R" tests -- sh -c "echo b-start >> '$log'"
  wait
  [ "$status" -eq 0 ]
  [ "$(cat "$log" | tr '\n' ' ')" = "a-start a-end b-start " ]
  [[ $output == *"waited"*"for mutation"* ]]
}

@test "a wait past --wait gives up with 75 and names the holder" {
  bash "$L" "$R" mutation -- sleep 3 &
  held
  run bash "$L" "$R" tests --wait 1 -- true
  wait
  [ "$status" -eq 75 ]
  [[ $output == *"suite busy, held by mutation"* ]]
}

@test "the lock is free again after a command fails" {
  bash "$L" "$R" tests -- false || true
  run bash "$L" "$R" coverage --wait 1 -- echo ok
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

@test "a call without -- and a command is a usage error" {
  run bash "$L" "$R" tests
  [ "$status" -eq 2 ]
  run bash "$L" "$R" tests --wait x -- true
  [ "$status" -eq 2 ]
}

# testFramer-lag: a gate suite outranks a mutation job waiting with --defer.
@test "--defer: a waiting gate suite goes before a deferring command, whichever takes the lock first" {
  log="$BATS_TEST_TMPDIR/log"
  bash "$L" "$R" mutation -- sh -c "echo a >> '$log'; sleep 2" &
  held
  # The gate suite, as precheck.sh waits: a want file named for its pid.
  bash -c 'exec 9>> "$0/.framer/logs/suite.lock"; : > "$0/.framer/logs/suite.want.$$"; flock 9; rm -f "$0/.framer/logs/suite.want.$$"; echo gate >> "$1"; sleep 1' "$R" "$log" &
  for _ in $(seq 100); do compgen -G "$R/.framer/logs/suite.want.*" > /dev/null && break; sleep 0.05; done
  run bash "$L" "$R" mutation-inc --defer "$R/.framer/logs" -- sh -c "echo m >> '$log'"
  wait
  [ "$status" -eq 0 ]
  [ "$(tr '\n' ' ' < "$log")" = "a gate m " ]
}

@test "the command can hand the lock to a waiting suite at its own yield point, through SUITE_LOCK_FD" {
  log="$BATS_TEST_TMPDIR/log"
  bash "$L" "$R" mutation-inc -- bash -c "echo m1 >> '$log'; until [ -e '$BATS_TEST_TMPDIR/go' ]; do sleep 0.05; done; flock -u \"\$SUITE_LOCK_FD\"; sleep 0.5; flock \"\$SUITE_LOCK_FD\"; echo m2 >> '$log'" &
  held
  bash "$L" "$R" gate -- sh -c "echo gate >> '$log'" &
  sleep 0.3
  touch "$BATS_TEST_TMPDIR/go"
  wait
  [ "$(tr '\n' ' ' < "$log")" = "m1 gate m2 " ]
}
