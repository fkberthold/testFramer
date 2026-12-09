#!/usr/bin/env bats
# teardown_suite fails a run that leaves new files in the rig repo. A
# mutinc.sh job with a relative ROOT wrote a .framer tree under ./5 in the
# rig repo, and nothing noticed until a person saw it (testFramer-own.177).

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  R="$BATS_TEST_TMPDIR/rig"
  mkdir -p "$R/tests" "$R/skills/x"
  git init -q "$R"
  echo t > "$R/skills/x/a.sh"
  cp "$BATS_TEST_DIRNAME/setup_suite.bash" "$R/tests/"
  echo kept > "$R/old-untracked"
}

@test "suite leak: a test that writes into the rig repo fails the run and is named" {
  printf '@test "leaks" {\n  mkdir -p "$BATS_TEST_DIRNAME/../5/.framer"\n  : > "$BATS_TEST_DIRNAME/../5/.framer/suite.lock"\n}\n' > "$R/tests/leak.bats"
  git -C "$R" add tests && git -C "$R" commit -qm t
  run bats "$R/tests"
  [ "$status" -ne 0 ]
  [[ $output == *"teardown_suite: the run left files in the rig repo"* ]]
  [[ $output == *"5/.framer/suite.lock"* ]]
  [[ $output != *"old-untracked"* ]]
}

@test "suite leak: a run that leaves the rig repo as it found it passes" {
  printf '@test "clean" {\n  : > "$BATS_TEST_TMPDIR/x"\n}\n' > "$R/tests/clean.bats"
  git -C "$R" add tests && git -C "$R" commit -qm t
  run bats "$R/tests"
  [ "$status" -eq 0 ]
}

@test "suite leak: a new source file outside a dot folder gets a note, not a failure" {
  printf '@test "edits" {\n  echo x > "$BATS_TEST_DIRNAME/../skills/x/b.py"\n}\n' > "$R/tests/edit.bats"
  git -C "$R" add tests skills && git -C "$R" commit -qm t
  run bats "$R/tests"
  [ "$status" -eq 0 ]
  [[ $output == *"likely an agent's edits"*"skills/x/b.py"* ]]
}

@test "suite leak: a .framer tree in a tracked folder still fails the run" {
  printf '@test "leaks" {\n  mkdir -p "$BATS_TEST_DIRNAME/../skills/x/.framer"\n  echo x > "$BATS_TEST_DIRNAME/../skills/x/.framer/notes.md"\n}\n' > "$R/tests/leak.bats"
  git -C "$R" add tests skills && git -C "$R" commit -qm t
  run bats "$R/tests"
  [ "$status" -ne 0 ]
  [[ $output == *"the run left files in the rig repo"*"skills/x/.framer/notes.md"* ]]
}
