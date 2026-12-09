#!/usr/bin/env bats
# --go early|late: after setup, start Claude in the working repo on the
# matching entry skill. FRAMER_CLAUDE points at a stand-in that records how
# it was started, so no test starts a real Claude.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/setup_framer.sh"
  load helpers
  isolate_home
  make_fixture_sut
  WORK="$BATS_TEST_TMPDIR/work"
  export LAUNCH_LOG="$BATS_TEST_TMPDIR/launch.log"
  export FRAMER_CLAUDE="$BATS_TEST_TMPDIR/fake-claude"
  cat > "$FRAMER_CLAUDE" <<'SH'
#!/usr/bin/env bash
{
  echo "cwd=$PWD"
  echo "dirty=$(git status --porcelain | wc -l | tr -d ' ')"
  printf 'arg=%s\n' "$@"
} > "$LAUNCH_LOG"
SH
  chmod +x "$FRAMER_CLAUDE"
}

expect_launch() {
  local want
  want=$(printf 'cwd=%s\ndirty=0\narg=--dangerously-skip-permissions\narg=--fallback-model\narg=sonnet\narg=/framer-start-%s' "$WORK" "$1")
  [ "$(cat "$LAUNCH_LOG")" = "$want" ] || { echo "launched:"; cat "$LAUNCH_LOG"; return 1; }
}

@test "--go early after the two paths starts the early entry skill in the finished working repo" {
  run "$SCRIPT" "$WORK" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  expect_launch early
}

@test "the launch says how to get past the trust dialog, whose default is No" {
  run "$SCRIPT" "$WORK" "$FIXTURE" --go early
  [[ "$output" == *"Press Down, then Enter"* ]]
}

@test "--go late starts the late entry skill" {
  run "$SCRIPT" "$WORK" "$FIXTURE" --go late
  [ "$status" -eq 0 ]
  expect_launch late
}

@test "--go=late before the paths works too" {
  run "$SCRIPT" --go=late "$WORK" "$FIXTURE"
  [ "$status" -eq 0 ]
  expect_launch late
}

@test "the framer wrapper passes --go through on the host" {
  run "$ROOT/framer" --host "$WORK" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  expect_launch early
}

@test "without --go setup only sets up and names both entry commands" {
  run "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$status" -eq 0 ]
  [ ! -e "$LAUNCH_LOG" ]
  [[ "$output" == *"/framer-start-early"* ]]
  [[ "$output" == *"/framer-start-late"* ]]
}

@test "an unknown --go mode exits 2 before creating anything" {
  run "$SCRIPT" "$WORK" "$FIXTURE" --go sideways
  [ "$status" -eq 2 ]
  [[ "$output" == *"--go takes early or late"* ]]
  [ ! -e "$WORK" ]
  [ ! -e "$LAUNCH_LOG" ]
}

@test "--go with no mode exits 2 before creating anything" {
  run "$SCRIPT" "$WORK" "$FIXTURE" --go
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: setup_framer.sh"* ]]
  [ ! -e "$WORK" ]
}

@test "an unknown option exits 2 before creating anything" {
  run "$SCRIPT" "$WORK" "$FIXTURE" --fast
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown option --fast"* ]]
  [ ! -e "$WORK" ]
}

@test "a third path exits 2 before creating anything" {
  run "$SCRIPT" "$WORK" "$FIXTURE" extra
  [ "$status" -eq 2 ]
  [ ! -e "$WORK" ]
}

@test "a missing claude keeps the finished working repo and says how to start it" {
  export FRAMER_CLAUDE="$BATS_TEST_TMPDIR/no-such-claude"
  run "$SCRIPT" "$WORK" "$FIXTURE" --go early
  [ "$status" -eq 1 ]
  [[ "$output" == *"no-such-claude"* ]]
  [[ "$output" == *"--dangerously-skip-permissions --fallback-model sonnet /framer-start-early"* ]]
  [ -z "$(git -C "$WORK" status --porcelain)" ]
  [ -f "$WORK/.claude/skills/framer-start-early/SKILL.md" ]
}
