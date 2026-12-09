#!/usr/bin/env bats
# fixtures/build.sh builds the fixture SUT as a local git repo with a fixed
# history, so smoke runs start from the same commits every time. These tests
# stay fast: no package installs, no server. fixtures/check.sh does that.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  BUILD="$ROOT/fixtures/build.sh"
  OUT="$BATS_TEST_TMPDIR/sut"
}

@test "no argument prints usage and exits 2" {
  run "$BUILD"
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
}

@test "a target that isn't empty is refused and left alone" {
  mkdir -p "$OUT"
  echo keep > "$OUT/file"
  run "$BUILD" "$OUT"
  [ "$status" -eq 1 ]
  [ "$(ls -A "$OUT")" = file ]
}

@test "builds a repo on main with a clean tree" {
  run "$BUILD" "$OUT"
  [ "$status" -eq 0 ]
  [ "$(git -C "$OUT" symbolic-ref --short HEAD)" = main ]
  [ -z "$(git -C "$OUT" status --porcelain)" ]
}

@test "the history has one commit per step, oldest first" {
  "$BUILD" "$OUT"
  steps=$(find "$ROOT/fixtures/sut-python" -mindepth 1 -maxdepth 1 -type d | wc -l)
  [ "$steps" -ge 5 ]
  [ "$(git -C "$OUT" rev-list --count HEAD)" -eq "$steps" ]
  first=$(git -C "$OUT" log --reverse --format=%aI | head -1)
  last=$(git -C "$OUT" log -1 --format=%aI)
  [[ $first < $last ]]
}

@test "a build under another clock, identity and git config gives the same commits" {
  "$BUILD" "$OUT"
  want=$(git -C "$OUT" rev-parse HEAD)

  # A hostile caller: its own identity and dates in the environment, and a
  # global config that signs commits, runs failing hooks and renames main.
  hostile="$BATS_TEST_TMPDIR/hostile"
  mkdir -p "$hostile/hooks"
  printf '#!/bin/sh\nexit 1\n' > "$hostile/hooks/pre-commit"
  chmod +x "$hostile/hooks/pre-commit"
  printf '[user]\n\tname = other\n\temail = other@x\n[commit]\n\tgpgsign = true\n[core]\n\thooksPath = %s\n[init]\n\tdefaultBranch = trunk\n' \
    "$hostile/hooks" > "$hostile/gitconfig"
  GIT_CONFIG_GLOBAL="$hostile/gitconfig" \
    GIT_AUTHOR_NAME=other GIT_AUTHOR_EMAIL=other@x GIT_AUTHOR_DATE=2001-01-01T00:00:00Z \
    GIT_COMMITTER_NAME=other GIT_COMMITTER_EMAIL=other@x GIT_COMMITTER_DATE=2001-01-01T00:00:00Z \
    "$BUILD" "$BATS_TEST_TMPDIR/again"
  [ "$(git -C "$BATS_TEST_TMPDIR/again" rev-parse HEAD)" = "$want" ]
}

@test "the repo looks like a small Python web service" {
  "$BUILD" "$OUT"
  for f in README.md docs/api.md pyproject.toml uv.lock .gitignore kiosk/app.py kiosk/orders.py kiosk/settings.py; do
    [ -f "$OUT/$f" ] || { echo "missing $f"; return 1; }
  done
  [ "$(find "$OUT/tests" -name 'test_*.py' | wc -l)" -ge 3 ]
}

@test "nothing from the build source leaks into the repo" {
  "$BUILD" "$OUT"
  [ -z "$(git -C "$OUT" ls-files | grep -E '(^|/)(COMMIT|tree)(/|$)')" ]
  run grep -rIil -e testframer -e planted -e answers.md "$OUT" --exclude-dir=.git
  [ "$status" -eq 1 ]
  run git -C "$OUT" log --format=%B
  [[ ! $output =~ [Tt]est[Ff]ramer|[Pp]lanted|[Ff]ixture ]]
}

@test "ANSWERS.md opens with the warning to rig agents" {
  head -1 "$ROOT/fixtures/ANSWERS.md" | grep -q 'Rig agents must never read this file'
}

@test "setup_framer.sh accepts the built repo with its history" {
  load helpers
  isolate_home
  "$BUILD" "$OUT"
  run "$ROOT/setup_framer.sh" "$BATS_TEST_TMPDIR/work" "$OUT"
  [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/work/sut/kiosk/orders.py" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/work/.framer/sut-src" rev-list --count HEAD)" -eq "$(git -C "$OUT" rev-list --count HEAD)" ]
}
