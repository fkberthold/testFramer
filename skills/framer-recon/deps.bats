#!/usr/bin/env bats
# Wording checks for rules a model has broken in a rehearsal. Each rule lives
# in skill or agent text, so the test reads that text.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

# Fail with the file name when the file doesn't hold the pattern. Line
# breaks count as spaces, so rewrapping a paragraph doesn't break a check.
holds() {
  grep -qiE "$2" "$REPO/$1" && return 0
  tr '\n' ' ' < "$REPO/$1" | tr -s ' ' | grep -qiE "$2" || { echo "$1 lacks: $2"; return 1; }
}

# A run flagged the SUT's dev dependency httpx2 as a lookalike, then skipped
# or removed it, so the suite and coverage never ran (bead .72).
@test "declared dependencies: every installing or judging file installs them as declared" {
  for f in agents/framer-recon-standup.md agents/framer-recon-tests.md \
           agents/framer-recon-coverage.md agents/framer-recon-map.md \
           agents/framer-recon-tools.md skills/framer-recon/SKILL.md \
           skills/framer-plan/SKILL.md skills/framer-work/SKILL.md templates/CLAUDE.md; do
    holds "$f" 'declared dependenc'
    holds "$f" 'never remove, replace or (block|skip)'
  done
}

@test "declared dependencies: an unusual name is a finding for Frank, not a pick" {
  holds skills/framer-recon/SKILL.md 'unusual name'
  holds skills/framer-recon/report.md '`NOTE: '
  ! grep -q 'deps: check-first' "$REPO/skills/framer-plan/SKILL.md"
}

@test "worktree rule: workers may write their brief and red-run log outside the worktree" {
  holds templates/CLAUDE.md '\.framer/briefs/<id>\.md'
  holds templates/CLAUDE.md '\.framer/logs/<id>-red\.log'
}

@test "cap-entry: framer-work checks every template file landed, dotfiles too" {
  holds skills/framer-work/SKILL.md 'harness/\.gitignore'
  holds skills/framer-work/SKILL.md 'ls -A "\$ROOT/\.framer/templates/harness"'
}
