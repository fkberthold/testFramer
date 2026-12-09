#!/usr/bin/env bats
# Tests for red-run.sh, which runs a bead's layer with the break in place and
# keeps the evidence the gate checks the brief against.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  RED="$BATS_TEST_DIRNAME/red-run.sh"
  R="$BATS_TEST_TMPDIR/root"
  ID=framer-api-orders
  git init -q -b main "$R"
  mkdir -p "$R/harness/api" "$R/sut" "$R/.framer"
  printf 'logs/\nwt/\n' > "$R/.framer/.gitignore"
  # A harness whose api layer fails when the SUT's total is wrong.
  cat > "$R/harness/run" <<'SH'
#!/usr/bin/env bash
cd "$(dirname "$0")/.."
echo "bead=$FRAMER_BEAD layers=$*"
if [ "$(cat sut/total)" = 30 ]; then echo "1 passed"; exit 0; fi
echo "FAILED harness/api/test_orders.py::test_total_dict_1 - expected 30, got $(cat sut/total)"
exit 1
SH
  chmod +x "$R/harness/run"
  echo 30 > "$R/sut/total"
  git -C "$R" add -A && git -C "$R" commit -qm base
  git -C "$R" worktree add -q -b "bead/$ID" "$R/.framer/wt/$ID" main
  WT="$R/.framer/wt/$ID"
  mkdir -p "$WT/harness/api" && echo "# test_total_dict_1" > "$WT/harness/api/test_orders.py"
  git -C "$WT" add -A && git -C "$WT" commit -qm "$ID: orders"
}

@test "with a break that turns the run red, it records the break and the failure" {
  echo 0 > "$WT/sut/total"
  run bash -c "cd '$WT' && bash '$RED' '$ID' api"
  [ "$status" -eq 0 ]
  [[ $output == "red: exit 1, log $R/.framer/logs/$ID-red.log" ]]
  log="$R/.framer/logs/$ID-red.log"
  [ "$(sed -n 1p "$log")" = "Bead: $ID" ]
  [ "$(sed -n 2p "$log")" = "Command: FRAMER_BEAD=$ID harness/run api" ]
  [ "$(sed -n 3p "$log")" = "Exit: 1" ]
  grep -q '^--- break$' "$log"
  grep -q '^+++ b/sut/total$' "$log"
  grep -q '^-30$' "$log"
  grep -q '^--- output$' "$log"
  grep -q 'FAILED harness/api/test_orders.py::test_total_dict_1 - expected 30, got 0' "$log"
  grep -q "bead=$ID layers=api" "$log"
}

@test "works from the root, not only from the worktree" {
  echo 0 > "$WT/sut/total"
  run bash -c "cd '$R' && bash '$RED' '$ID' api"
  [ "$status" -eq 0 ]
  [[ $output == "red: exit 1,"* ]]
}

@test "a run that stays green isn't red, and the log says so" {
  echo "# comment" >> "$WT/harness/api/test_orders.py"
  run bash -c "cd '$WT' && bash '$RED' '$ID' api"
  [ "$status" -eq 1 ]
  [[ $output == *"not red: harness/run passed with the break in place"* ]]
  grep -q '^Exit: 0$' "$R/.framer/logs/$ID-red.log"
}

@test "no uncommitted change means no break, and nothing runs" {
  run bash -c "cd '$WT' && bash '$RED' '$ID' api"
  [ "$status" -eq 2 ]
  [[ $output == *"no break"* ]]
  [ ! -e "$R/.framer/logs/$ID-red.log" ]
}

@test "a missing worktree is an error" {
  run bash -c "cd '$R' && bash '$RED' framer-api-nothere api"
  [ "$status" -eq 2 ]
  [[ $output == *"no worktree"* ]]
}

@test "a rerun keeps the old log and writes the next name" {
  echo 0 > "$WT/sut/total"
  bash -c "cd '$WT' && bash '$RED' '$ID' api" >/dev/null
  echo 7 > "$WT/sut/total"
  run bash -c "cd '$WT' && bash '$RED' '$ID' api"
  [[ $output == "red: exit 1, log $R/.framer/logs/$ID-red.2.log" ]]
  grep -q 'got 0' "$R/.framer/logs/$ID-red.log"
  grep -q 'got 7' "$R/.framer/logs/$ID-red.2.log"
  [ "$(grep -c '^Bead:' "$R/.framer/logs/$ID-red.2.log")" = 1 ]
}

@test "a new untracked file counts as the break, as framer-cap-entry's harness/unit/run does" {
  mkdir -p "$WT/harness/unit"
  printf '#!/bin/sh\nexit 1\n' > "$WT/harness/unit/run"
  # This harness stays green, so the run is "not red", but the log holds the break.
  run bash -c "cd '$WT' && bash '$RED' '$ID' unit"
  [ "$status" -eq 1 ]
  grep -q '^+++ b/harness/unit/run$' "$R/.framer/logs/$ID-red.log"
  grep -q '^+exit 1$' "$R/.framer/logs/$ID-red.log"
}
