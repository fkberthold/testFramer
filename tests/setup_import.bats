#!/usr/bin/env bats
# SUT import: the working repo holds a snapshot of the SUT under sut/, tagged
# so `git diff sut-import` shows everything the rig changed.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/setup_framer.sh"
  SANDBOX="$BATS_TEST_TMPDIR"
  load helpers
  isolate_home
  make_fixture_sut
  WORK="$SANDBOX/work"
}

@test "sut/ holds the SUT's files at its default branch head" {
  run "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK/sut/src/app.txt")" = "$(printf 'one\ntwo')" ]
  [ -f "$WORK/sut/.gitignore" ]
}

@test "sut/ is plain files, not a nested repo" {
  "$SCRIPT" "$WORK" "$FIXTURE"
  [ -d "$WORK/sut/src" ]
  [ ! -e "$WORK/sut/.git" ]
}

@test "import commit is tagged and the tree is clean" {
  "$SCRIPT" "$WORK" "$FIXTURE"
  git -C "$WORK" rev-parse -q --verify refs/tags/sut-import
  [ -z "$(git -C "$WORK" diff sut-import -- sut)" ]
  [ -z "$(git -C "$WORK" status --porcelain)" ]
}

@test "the SUT's commit and source are recorded" {
  "$SCRIPT" "$WORK" "$FIXTURE"
  sha=$(git -C "$FIXTURE" rev-parse HEAD)
  grep -qx "SUT_COMMIT=$sha" "$WORK/.framer/sut.env"
  grep -qx "SUT_URL=$FIXTURE" "$WORK/.framer/sut.env"
  grep -qx "SUT_BRANCH=trunk" "$WORK/.framer/sut.env"
}

@test "the SUT's history is available for recon" {
  "$SCRIPT" "$WORK" "$FIXTURE"
  [ "$(git -C "$WORK/.framer/sut-src" rev-list --count HEAD)" -eq 2 ]
}

@test "a new worktree of the working repo contains sut/" {
  "$SCRIPT" "$WORK" "$FIXTURE"
  git -C "$WORK" worktree add -q "$SANDBOX/wt" -b probe
  [ -f "$SANDBOX/wt/sut/src/app.txt" ]
}

@test "a failed clone exits non-zero and leaves no target" {
  run "$SCRIPT" "$WORK" https://127.0.0.1:1/missing.git
  [ "$status" -ne 0 ]
  [ ! -e "$WORK" ]
}

@test "a failed clone into an empty existing target leaves it empty" {
  mkdir -p "$WORK"
  run "$SCRIPT" "$WORK" https://127.0.0.1:1/missing.git
  [ "$status" -ne 0 ]
  [ -d "$WORK" ]
  [ -z "$(ls -A "$WORK")" ]
}
