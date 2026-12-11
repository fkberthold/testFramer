#!/usr/bin/env bats
# Setup runs the fast preflight before it creates anything. The checks point
# at stand-ins through the PREFLIGHT_* settings, so the result doesn't depend
# on this machine or its network.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/setup_framer.sh"
  load helpers
  isolate_home
  make_fixture_sut
  unset FRAMER_SKIP_PREFLIGHT
  WORK="$BATS_TEST_TMPDIR/work"
  BIN="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$BIN"
  fake docker 'echo 29.0.0'
  fake claude 'case $1 in
  --version) echo "2.1.0 (Claude Code)" ;;
  auth) echo "{\"loggedIn\": true, \"authMethod\": \"claude.ai\"}" ;;
esac'
  # A real devbox takes over 2 s to print its version on a loaded machine.
  fake devbox 'echo 0.17.5'
  printf 'MemAvailable:   8388608 kB\n' > "$BATS_TEST_TMPDIR/meminfo"
  export PREFLIGHT_DOCKER="$BIN/docker" PREFLIGHT_CLAUDE="$BIN/claude" PREFLIGHT_DEVBOX="$BIN/devbox"
  export PREFLIGHT_MEMINFO="$BATS_TEST_TMPDIR/meminfo" PREFLIGHT_MIN_DISK_GB=0
  # Nothing listens on port 1, so this answers at once as a warning.
  export PREFLIGHT_ENDPOINTS='local|http://127.0.0.1:1/|warn' PREFLIGHT_TIMEOUT=2
}

fake() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" > "$BIN/$1"
  chmod +x "$BIN/$1"
}

@test "a failing preflight stops setup and leaves no target" {
  export PREFLIGHT_CLAUDE="$BIN/no-such-claude"
  run "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fail  claude"* ]]
  [[ "$output" == *"preflight failed"* ]]
  [ ! -e "$WORK" ]
}

@test "a failing preflight leaves an empty existing target empty" {
  mkdir -p "$WORK"
  export PREFLIGHT_CLAUDE="$BIN/no-such-claude"
  run "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$status" -eq 1 ]
  [ -d "$WORK" ]
  [ -z "$(ls -A "$WORK")" ]
}

@test "a passing preflight shows its warnings and summary, then setup goes on" {
  run "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"warn  net local"* ]]
  [[ "$output" == *"preflight fast: "*", 1 warning, 0 failed"* ]]
  [[ "$output" != *"pass  git"* ]]
  [ -f "$WORK/.framer/sut.env" ]
}

@test "a bad call is refused before preflight runs" {
  export PREFLIGHT_CLAUDE="$BIN/no-such-claude"
  run "$SCRIPT" "$WORK" notaurl
  [ "$status" -eq 1 ]
  [[ "$output" == *"can't use SUT"* ]]
  [[ "$output" != *"preflight"* ]]
}

@test "FRAMER_SKIP_PREFLIGHT skips it" {
  export PREFLIGHT_CLAUDE="$BIN/no-such-claude" FRAMER_SKIP_PREFLIGHT=1
  run "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$status" -eq 0 ]
  [[ "$output" != *"fail  claude"* ]]
}
