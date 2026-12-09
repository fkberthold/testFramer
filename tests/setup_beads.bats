#!/usr/bin/env bats
# Beads in the working repo: one database at the root, reachable from sut/
# and from every worktree, with no changes to user-level config.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/setup_framer.sh"
  load helpers
  isolate_home
  make_fixture_sut
  WORK="$BATS_TEST_TMPDIR/work"
  "$SCRIPT" "$WORK" "$FIXTURE"
  cd "$WORK"
  bd create "from root" -d x --silent </dev/null
}

count_issues() { bd list --json </dev/null | jq length; }

@test "bd reads the same database from root, sut/ and a worktree" {
  [ "$(count_issues)" -eq 1 ]
  [ "$(cd sut && count_issues)" -eq 1 ]
  git worktree add -q "$BATS_TEST_TMPDIR/wt" -b probe
  [ "$(cd "$BATS_TEST_TMPDIR/wt" && count_issues)" -eq 1 ]
}

@test "12 concurrent creates all succeed" {
  for i in $(seq 1 12); do
    bd create "c$i" -d x --silent </dev/null >/dev/null 2>&1 &
  done
  wait
  [ "$(count_issues)" -eq 13 ]
}

@test "user-level bd config is unchanged" {
  [ "$(cat "$XDG_CONFIG_HOME/bd/config.yaml")" = "$(printf 'metrics:\n    disabled: true\n    notice_shown: true')" ]
}

@test "git hooks aren't redirected" {
  run git config --local core.hooksPath
  [ "$status" -ne 0 ]
}

@test "beads files are committed and the tree is clean" {
  git ls-files --error-unmatch .beads >/dev/null
  # Issue data lives in .beads/embeddeddolt, which bd keeps ignored.
  [ -z "$(git status --porcelain)" ]
}

@test "bd init didn't write agent instruction files" {
  [ ! -e AGENTS.md ]
  [ ! -e .cursor ]
  [ ! -e .codex ]
}
