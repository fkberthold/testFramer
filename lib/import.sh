#!/usr/bin/env bash
# SUT import for setup_framer.sh. Sourced, not run.

# git with a fallback identity, since a fresh VM has none configured.
framer_git() {
  if git config user.email >/dev/null; then
    git "$@"
  else
    git -c user.name=testFramer -c user.email=framer@localhost "$@"
  fi
}

# Root .gitignore lines that keep the rig's own paths trackable when a
# global gitignore skips them. One user's global file skips .beads/,
# .claude/skills/ and .mcp.json, which left the rig's skills and beads out
# of every commit and worktree. Repo patterns outrank the global file.
ROOT_UNIGNORE='# Rig paths, tracked even when a global gitignore skips them.
!.beads/
!.claude/
!.claude/agents/
!.claude/skills/
!.claude/settings.json
!.mcp.json
!CLAUDE.md'

# Snapshot the SUT into <target>/sut and commit it, tagged sut-import.
# The clone skips old file contents, which keeps a big history fast. Its git
# dir stays in .framer/sut-src so recon can read the history.
import_sut() {
  local target=$1 sut=$2
  local src="$target/.framer/sut-src" clone_from=$sut
  # Local paths ignore --filter unless given as file:// URLs.
  [[ $sut == /* ]] && clone_from="file://$sut"

  git init -q -b main "$target"
  mkdir -p "$target/.framer"
  # A normal checkout fetches the head's files in one batch. Checking out
  # into another work tree afterward fetched them one at a time, which took
  # minutes on fastapi/fastapi.
  git clone -q --filter=blob:none --separate-git-dir="$src" "$clone_from" "$target/sut"
  rm "$target/sut/.git"
  git -C "$src" config core.bare true

  local branch sha
  branch=$(git -C "$src" symbolic-ref --short HEAD)
  sha=$(git -C "$src" rev-parse HEAD)

  printf '%s\n' "$ROOT_UNIGNORE" > "$target/.gitignore"
  printf '/sut-src/\n' > "$target/.framer/.gitignore"
  printf 'SUT_URL=%s\nSUT_BRANCH=%s\nSUT_COMMIT=%s\n' "$sut" "$branch" "$sha" > "$target/.framer/sut.env"

  # sut/ holds only what the clone checked out, which is every file the SUT
  # tracks. Forcing keeps the ones an ignore rule here or in the user's
  # global gitignore would drop.
  framer_git -C "$target" add -f sut
  framer_git -C "$target" add .gitignore .framer
  framer_git -C "$target" commit -qm "Import SUT from $sut at ${sha:0:12}"
  git -C "$target" tag sut-import
}

# Move every .claude directory under sut/ to .framer/sut-claude/, at the same
# path with the dot dropped, and commit that on its own after sut-import. A
# session lists the skills under any .claude/skills/ near a file it reads,
# and no setting turns that off. .framer/sut-claude/MOVED lists each move.
quarantine_sut_claude() {
  local target=$1 d rel dest moved=()
  while IFS= read -r -d '' d; do
    rel=${d#"$target/sut/"}
    dest=.framer/sut-claude/${rel%.claude}claude
    mkdir -p "$target/${dest%/*}"
    git -C "$target" mv "sut/$rel" "$dest"
    moved+=("sut/$rel -> $dest")
  done < <(find "$target/sut" -name .claude -type d -prune -print0)
  [[ ${#moved[@]} -gt 0 ]] || return 0

  printf '%s\n' "${moved[@]}" > "$target/.framer/sut-claude/MOVED"
  framer_git -C "$target" add .framer/sut-claude/MOVED
  framer_git -C "$target" commit -qm "Move the SUT's .claude directories out of sut/" \
    -m "A Claude session lists skills from any .claude/skills/ near a file it reads. Moved, as listed in .framer/sut-claude/MOVED:" \
    -m "$(printf '%s\n' "${moved[@]}")"
}
