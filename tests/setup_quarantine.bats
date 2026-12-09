#!/usr/bin/env bats
# Agent config in the SUT and global gitignores. Setup moves every .claude
# directory out of sut/, since a session lists skills from any .claude/skills/
# near a file it reads. A global gitignore that skips .claude/skills/,
# .beads/ or .mcp.json must not keep the rig's files or the SUT's out of git.
# isolate_home hides the user's real global file, so this one stands in.

bats_require_minimum_version 1.5.0

setup_file() {
  local root fx
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  fx="$BATS_FILE_TMPDIR/fixture"
  mkdir -p "$fx/.claude/skills/zebra" "$fx/pkg/.claude/agents"
  echo 'zebra skill' > "$fx/.claude/skills/zebra/SKILL.md"
  echo '{}' > "$fx/.claude/settings.json"
  echo 'pkg agent' > "$fx/pkg/.claude/agents/x.md"
  echo 'not run state' > "$fx/pkg/.claude/status"
  echo '{"mcpServers": {}}' > "$fx/.mcp.json"
  echo 'kept on purpose' > "$fx/keep.log"
  # keep.log matches the SUT's own *.log rule, so it's tracked by force.
  git -C "$fx" add -f . && git -C "$fx" commit -qm "agent config"

  # The user's global gitignore skips the rig's paths, and more.
  printf '%s\n' .claude/settings.local.json .claude/commands/ .claude/skills/ .mcp.json \
    .beads/ .claude/ CLAUDE.md > "$BATS_FILE_TMPDIR/global-ignore"
  git config -f "$BATS_FILE_TMPDIR/global-config" core.excludesFile "$BATS_FILE_TMPDIR/global-ignore"
  export GIT_CONFIG_GLOBAL="$BATS_FILE_TMPDIR/global-config"

  "$root/setup_framer.sh" "$BATS_FILE_TMPDIR/work" "$fx" >"$BATS_FILE_TMPDIR/setup.out" 2>&1
  export HOME XDG_CONFIG_HOME W="$BATS_FILE_TMPDIR/work"
}

tracked() { git -C "$W" ls-files --error-unmatch "$1" >/dev/null 2>&1 || { echo "$1 isn't tracked"; return 1; }; }

@test "the stand-in global gitignore is in force" {
  git -C "$W" config core.excludesFile
  mkdir -p "$BATS_TEST_TMPDIR/probe" && git -C "$BATS_TEST_TMPDIR/probe" init -q
  mkdir -p "$BATS_TEST_TMPDIR/probe/.claude/skills"
  git -C "$BATS_TEST_TMPDIR/probe" check-ignore -q .claude/skills/x
}

@test "the rig's skills, agents, settings and CLAUDE.md are tracked" {
  tracked .claude/skills/framer-run/SKILL.md
  tracked .claude/skills/framer-run/framer.sh
  tracked .claude/agents/framer-worker.md
  tracked .claude/settings.json
  tracked CLAUDE.md
}

@test "the beads files are tracked" {
  [ -n "$(git -C "$W" ls-files .beads)" ]
}

@test "a new skill file is trackable with a plain git add" {
  echo x > "$W/.claude/skills/framer-run/extra.md"
  ! git -C "$W" check-ignore -q .claude/skills/framer-run/extra.md
  rm "$W/.claude/skills/framer-run/extra.md"
}

@test "the import keeps SUT files that an ignore rule matches" {
  git -C "$W" cat-file -e sut-import:sut/.mcp.json
  git -C "$W" cat-file -e sut-import:sut/keep.log
  tracked sut/.mcp.json
  tracked sut/keep.log
}

@test "sut-import holds the SUT's .claude directories as cloned" {
  git -C "$W" cat-file -e sut-import:sut/.claude/skills/zebra/SKILL.md
  git -C "$W" cat-file -e sut-import:sut/pkg/.claude/agents/x.md
}

@test "no .claude directory is left under sut/" {
  [ -z "$(find "$W/sut" -name .claude)" ]
  [ -z "$(git -C "$W" ls-files sut | grep '/\.claude/')" ]
  [ -z "$(git -C "$W" ls-files sut | grep '^sut/\.claude/')" ]
}

@test "each .claude directory sits in .framer/sut-claude without the dot" {
  [ "$(cat "$W/.framer/sut-claude/claude/skills/zebra/SKILL.md")" = "zebra skill" ]
  [ "$(cat "$W/.framer/sut-claude/pkg/claude/agents/x.md")" = "pkg agent" ]
  tracked .framer/sut-claude/claude/settings.json
  tracked .framer/sut-claude/pkg/claude/status
  [ -z "$(find "$W/.framer/sut-claude" -name .claude)" ]
}

@test "MOVED lists each move" {
  [ "$(sort "$W/.framer/sut-claude/MOVED")" = "$(printf '%s\n' \
    'sut/.claude -> .framer/sut-claude/claude' \
    'sut/pkg/.claude -> .framer/sut-claude/pkg/claude' | sort)" ]
}

@test "the move is its own commit right after sut-import" {
  move=$(git -C "$W" rev-list --reverse sut-import..HEAD | head -1)
  [ "$(git -C "$W" rev-parse "$move^")" = "$(git -C "$W" rev-parse sut-import)" ]
  [[ "$(git -C "$W" log -1 --format=%s "$move")" == *".claude directories out of sut/"* ]]
  git -C "$W" log -1 --format=%b "$move" | grep -qF 'sut/pkg/.claude -> .framer/sut-claude/pkg/claude'
  [ -z "$(git -C "$W" diff --name-only "$move^" "$move" | grep -vE '^(sut/(pkg/)?\.claude/|\.framer/sut-claude/)')" ]
}

@test "git diff sut-import shows the move" {
  git -C "$W" diff --name-status sut-import -- sut | grep -qx $'D\tsut/.claude/skills/zebra/SKILL.md'
  git -C "$W" diff --name-status sut-import -- sut | grep -qx $'D\tsut/pkg/.claude/agents/x.md'
}

@test "the tree is clean" {
  [ -z "$(git -C "$W" status --porcelain)" ]
}

@test "a SUT without .claude gets no move commit" {
  load helpers
  isolate_home
  make_fixture_sut
  "$BATS_TEST_DIRNAME/../setup_framer.sh" "$BATS_TEST_TMPDIR/plain" "$FIXTURE" >/dev/null
  [ ! -e "$BATS_TEST_TMPDIR/plain/.framer/sut-claude" ]
  ! git -C "$BATS_TEST_TMPDIR/plain" log --format=%s | grep -q '.claude directories'
}
