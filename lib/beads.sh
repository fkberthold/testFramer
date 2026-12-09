#!/usr/bin/env bash
# Beads setup for setup_framer.sh. Sourced, not run.

# One beads database at the working repo root. Agent files and git hooks are
# skipped because the rig installs its own instructions, and redirecting
# core.hooksPath would disable any hooks the SUT relies on.
init_beads() {
  local target=$1
  git -C "$target" config beads.role maintainer
  (cd "$target" && bd init --non-interactive --skip-agents --skip-hooks --prefix framer -q </dev/null)
  # bd init commits its own files when the repo already has a commit. Commit
  # only what it left behind.
  framer_git -C "$target" add -A
  git -C "$target" diff --cached --quiet || framer_git -C "$target" commit -qm "Initialize beads"
}
