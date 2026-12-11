#!/usr/bin/env bats
# Detached jobs (testFramer-6w8.8, own.256). Claude Code stops a background
# task after about 32 minutes, so a long rig step runs as its own process
# with its pid, exit code, output and command under .framer/logs/jobs/.

setup() {
  R="$BATS_TEST_TMPDIR/run"
  mkdir -p "$R/.framer"
  git -C "$R" init -q
  J="$R/.framer/logs/jobs"
  FRAMER="$BATS_TEST_DIRNAME/framer.sh"
  cd "$R" || return 1
}

teardown() {
  local f pid
  for f in "$J"/*.pid; do
    [[ -f $f ]] || continue
    pid=$(<"$f")
    kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true
  done
}

fr() { bash "$FRAMER" "$@"; }

# Wait up to 10 s for a file.
wait_file() {
  local i
  for ((i = 0; i < 100; i++)); do [[ -e $1 ]] && return 0; sleep 0.1; done
  return 1
}

@test "a job runs detached and leaves its exit code, output and command" {
  run fr job start echoer -- bash -c 'echo hello; exit 3'
  [ "$status" -eq 0 ]
  [[ $output == "job echoer started, pid "* ]]
  wait_file "$J/echoer.rc"
  [ "$(cat "$J/echoer.rc")" = 3 ]
  grep -q '^hello$' "$J/echoer.log"
  [ "$(head -n 1 "$J/echoer.cmd")" = bash ]
  [ ! -e "$J/echoer.pid" ]
  run fr job status echoer
  [ "$output" = "job echoer done, exit 3" ]
}

@test "a second start of a running job refuses and keeps the first" {
  fr job start sleeper -- sleep 30
  pid=$(cat "$J/sleeper.pid")
  run fr job start sleeper -- sleep 30
  [ "$status" -eq 1 ]
  [ "$output" = "job sleeper running, pid $pid" ]
  [ "$(cat "$J/sleeper.pid")" = "$pid" ]
  run fr job status sleeper
  [[ $output == "job sleeper running, pid $pid, for "* ]]
}

@test "wait returns when the job ends, and reports a job still running at the cap" {
  fr job start quick -- bash -c 'sleep 1; exit 0'
  run fr job wait quick 20
  [ "$status" -eq 0 ]
  [ "$output" = "job quick done, exit 0" ]
  fr job start slow -- sleep 30
  run fr job wait slow 1
  [ "$status" -eq 3 ]
  [[ $output == "job slow running, pid "* ]]
}

@test "a job whose process died without an exit code reads dead, and --again reruns its command" {
  fr job start victim -- bash -c 'sleep 30; echo finished'
  pid=$(cat "$J/victim.pid")
  kill -9 -- "-$pid"
  for ((i = 0; i < 50; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  run fr job status victim
  [ "$status" -eq 4 ]
  [ "$output" = "job victim dead, no exit code, pid $pid gone" ]
  run fr job wait victim 5
  [ "$status" -eq 4 ]
  # The rerun takes the stored command, one arg a line, spaces kept.
  printf '%s\n' bash -c 'echo again and again' > "$J/victim.cmd"
  run fr job start victim --again
  [ "$status" -eq 0 ]
  wait_file "$J/victim.rc"
  grep -q '^again and again$' "$J/victim.log"
}

@test "a pid file whose pid now belongs to another process reads dead, not running" {
  mkdir -p "$J"
  sleep 30 &
  other=$!
  echo "$other" > "$J/stale.pid"
  run fr job status stale
  kill "$other"
  [ "$status" -eq 4 ]
  [[ $output == "job stale dead"* ]]
}

@test "stop ends a running job and leaves no pid" {
  fr job start longone -- sleep 60
  run fr job stop longone
  [ "$status" -eq 0 ]
  [[ $output == "job longone stopped"* ]]
  [ ! -e "$J/longone.pid" ]
  run fr job status longone
  [[ $output == "job longone stopped"* ]]
}

@test "status of a job never started, and bad names, say so" {
  run fr job status nothing
  [ "$status" -eq 4 ]
  [ "$output" = "job nothing never started" ]
  run fr job start 'bad name' -- true
  [ "$status" -eq 2 ]
  run fr job start ok-name
  [ "$status" -eq 2 ]
}
