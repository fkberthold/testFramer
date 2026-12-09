#!/usr/bin/env bats
# Devbox in the working repo: config at the root beside sut/, never inside it,
# usable from the root and from worktrees.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/setup_framer.sh"
  load helpers
  isolate_home
  make_fixture_sut
  WORK="$BATS_TEST_TMPDIR/work"
  "$SCRIPT" "$WORK" "$FIXTURE"
}

@test "devbox.json sits at the root and not in sut/" {
  [ -f "$WORK/devbox.json" ]
  [ ! -e "$WORK/sut/devbox.json" ]
  [ ! -e "$WORK/sut/.devbox" ]
}

@test "the rig's base tools are in devbox.json" {
  for pkg in jq ripgrep; do
    jq -e --arg p "$pkg" '.packages | map(sub("@.*"; "")) | index($p)' "$WORK/devbox.json" >/dev/null
  done
}

@test "devbox runs in the root and leaves the tree clean" {
  cd "$WORK"
  devbox run -- jq --version
  [ -z "$(git status --porcelain)" ]
}

@test "devbox runs in a worktree" {
  git -C "$WORK" worktree add -q "$BATS_TEST_TMPDIR/wt" -b probe
  cd "$BATS_TEST_TMPDIR/wt"
  devbox run -- rg --version
}
