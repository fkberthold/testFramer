#!/usr/bin/env bats
# ready.sh says whether the stand-up lane has settled, so the tests and
# coverage lanes know when to run the suite (testFramer-own.95). On one run
# the stand-up's first write held `ENV: pending` and `READY: none`. The
# tests lane read `READY:` as settled, recorded the suite as not run, and
# coverage measured the unit tests alone.

setup() {
  RD="$BATS_TEST_DIRNAME/ready.sh"
  F="$BATS_TEST_TMPDIR/standup.md"
}

lane() { printf '%s\n' "$@" '---' 'READY: 10:00 evidence line' > "$F"; }

@test "ENV pending with READY none hasn't settled" {
  lane 'STATUS: running' 'ENV: pending' 'READY: none'
  run bash "$RD" "$F"
  [ "$status" -eq 1 ]
}

@test "READY pending hasn't settled" {
  lane 'STATUS: running' 'ENV: ready 10:01' 'READY: pending'
  run bash "$RD" "$F"
  [ "$status" -eq 1 ]
}

@test "a READY time with ENV ready has settled and prints both lines" {
  lane 'STATUS: running' 'ENV: ready 10:01' 'READY: 10:02 pg_isready -q'
  run bash "$RD" "$F"
  [ "$status" -eq 0 ]
  [ "$output" = $'ENV: ready 10:01\nREADY: 10:02 pg_isready -q' ]
}

@test "READY none with ENV ready has settled" {
  lane 'STATUS: running' 'ENV: ready 10:01' 'READY: none'
  run bash "$RD" "$F"
  [ "$status" -eq 0 ]
}

@test "a failed ENV or READY has settled" {
  lane 'STATUS: running' 'ENV: failed uv sync' 'READY: pending'
  run bash "$RD" "$F"
  [ "$status" -eq 0 ]
  lane 'STATUS: running' 'ENV: ready 10:01' 'READY: failed port busy'
  run bash "$RD" "$F"
  [ "$status" -eq 0 ]
}

@test "a lane that ended has settled, whatever its lines say" {
  lane 'STATUS: done' 'ENV: pending'
  run bash "$RD" "$F"
  [ "$status" -eq 0 ]
  lane 'STATUS: failed out of time'
  run bash "$RD" "$F"
  [ "$status" -eq 0 ]
}

@test "lines below the --- don't count" {
  printf 'STATUS: running\nENV: pending\n---\nENV: ready 10:01\nREADY: 10:02 x\n' > "$F"
  run bash "$RD" "$F"
  [ "$status" -eq 1 ]
}

@test "a missing file hasn't settled" {
  run bash "$RD" "$BATS_TEST_TMPDIR/none.md"
  [ "$status" -eq 1 ]
}
