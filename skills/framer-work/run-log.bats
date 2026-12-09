#!/usr/bin/env bats
# Tests for run-log.sh, which keeps every test run's full output under
# .framer/logs/ in the working repo, and wording checks that the worker, the
# gate and wrap name their logs (bead .100).

setup() {
  export GIT_CONFIG_GLOBAL=/dev/null
  RUNLOG="$BATS_TEST_DIRNAME/run-log.sh"
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  R="$BATS_TEST_TMPDIR/root"
  git init -q -b main "$R"
  L="$R/.framer/logs"
}

# Fail with the file name when the file doesn't hold the pattern. Line
# breaks count as spaces, so rewrapping a paragraph doesn't break a check.
holds() {
  grep -qE "$2" "$REPO/$1" && return 0
  tr '\n' ' ' < "$REPO/$1" | tr -s ' ' | grep -qE "$2" || { echo "$1 lacks: $2"; return 1; }
}

@test "a run keeps the command, the whole output and the exit code" {
  run bash -c "cd '$R' && bash '$RUNLOG' b1-green -- bash -c 'seq 1 100; echo boom >&2; exit 3'"
  [ "$status" -eq 3 ]
  log="$L/b1-green.log"
  [ "$(sed -n 1p "$log")" = "Command: bash -c seq 1 100; echo boom >&2; exit 3" ]
  [ "$(grep -c '^[0-9]*$' "$log")" = 100 ]
  grep -q '^boom$' "$log"
  [ "$(tail -1 "$log")" = "Exit: 3" ]
  [[ ${lines[-1]} == "exit 3, log $log" ]]
}

@test "it prints the tail with line numbers, so a quote can cite path:line" {
  run bash -c "cd '$R' && bash '$RUNLOG' b1-gate -- bash -c 'seq 1 50; echo FAILED test_x - expected 30'"
  [ "$status" -eq 0 ]
  n=$(grep -n '^FAILED test_x' "$L/b1-gate.log" | cut -d: -f1)
  [[ $output == *"$n: FAILED test_x - expected 30"* ]]
  [[ $output != *$'\n'"2: 1"$'\n'* ]]
}

@test "a rerun never overwrites an earlier log, and the earlier name stays put" {
  bash -c "cd '$R' && bash '$RUNLOG' b1-gate -- echo first" >/dev/null
  bash -c "cd '$R' && bash '$RUNLOG' b1-gate -- echo second" >/dev/null
  bash -c "cd '$R' && bash '$RUNLOG' b1-gate -- echo third" >/dev/null
  grep -q '^first$' "$L/b1-gate.log"
  grep -q '^second$' "$L/b1-gate.2.log"
  grep -q '^third$' "$L/b1-gate.3.log"
}

@test "--latest prints the newest log of a name, and fails when there's none" {
  run bash -c "cd '$R' && bash '$RUNLOG' --latest b1-red"
  [ "$status" -eq 1 ]
  mkdir -p "$L" && touch "$L/b1-red.log"
  run bash -c "cd '$R' && bash '$RUNLOG' --latest b1-red"
  [ "$output" = "$L/b1-red.log" ]
  touch "$L/b1-red.2.log" "$L/b1-red-other.log"
  run bash -c "cd '$R' && bash '$RUNLOG' --latest b1-red"
  [ "$output" = "$L/b1-red.2.log" ]
}

@test "--path prints the next free name without writing it" {
  run bash -c "cd '$R' && bash '$RUNLOG' --path b1-red"
  [ "$output" = "$L/b1-red.log" ]
  [ ! -e "$L/b1-red.log" ]
  mkdir -p "$L" && touch "$L/b1-red.log"
  run bash -c "cd '$R' && bash '$RUNLOG' --path b1-red"
  [ "$output" = "$L/b1-red.2.log" ]
}

@test "from a worktree, the log goes to the root, so removing the worktree keeps it" {
  git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
  git -C "$R" worktree add -q -b bead/b1 "$R/.framer/wt/b1" main
  bash -c "cd '$R/.framer/wt/b1' && bash '$RUNLOG' b1-green -- echo ok" >/dev/null
  git -C "$R" worktree remove --force "$R/.framer/wt/b1"
  grep -q '^ok$' "$L/b1-green.log"
}

@test "no command is a usage error" {
  run bash -c "cd '$R' && bash '$RUNLOG' b1-green"
  [ "$status" -eq 2 ]
  [[ $output == *usage* ]]
}

@test "skills: the worker logs its green runs and checks the newest red log" {
  holds skills/framer-work/SKILL.md 'run-log\.sh" "\$ID-green" -- '
  holds skills/framer-work/SKILL.md 'run-log\.sh" --latest "\$ID-red"'
  holds skills/framer-work/SKILL.md 'Log \.framer/logs/<id>-green'
}

@test "skills: the gate logs its suite run, cites the log line and reads the newest red log" {
  holds skills/framer-gate/SKILL.md 'run-log\.sh" "\$ID-gate" -- '
  holds skills/framer-gate/SKILL.md 'run-log\.sh" --latest "\$ID-red"'
  holds skills/framer-gate/SKILL.md '\.framer/logs/<id>-gate[^ ]*\.log:<line>'
}

@test "skills: wrap logs its suite run" {
  holds skills/framer-run/SKILL.md 'run-log\.sh" wrap-suite -- '
}

@test "docs: the contract and the manual name each log" {
  for k in red green gate; do
    holds docs/design/skills.md "logs/<id>-$k"
    holds docs/manual.md "<id>-$k"
  done
  holds docs/design/skills.md 'logs/wrap-suite'
  holds docs/manual.md 'wrap-suite'
}

# checkpoint.sh derive clears wrap's trace logs in its own scratch copy,
# never in a live run, so a check can't pass on the source run's copy.
@test "nothing in the rig deletes a test log under .framer/logs" {
  run bash -c "cd '$REPO' && grep -rnE '(rm|unlink|find)[^|;]*\.framer/logs' skills agents templates lib setup_framer.sh framer --include='*.md' --include='*.sh' --include=framer |
    grep -vE 'gate-\\\$ID\.(start|lines|depth|accepted)|standup-\*\.pid|\\\$tmp/\.framer/logs/trace'"
  [ -z "$output" ] || { echo "$output"; return 1; }
}
