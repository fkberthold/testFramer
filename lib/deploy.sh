#!/usr/bin/env bash
# Rig install for setup_framer.sh. Sourced, not run. Needs FRAMER_HOME and
# framer_git from lib/import.sh.

# Copy the files under one rig directory into dest, keeping their modes.
# Only files git tracks or would track go, so ignored build output and
# node_modules in the profile samples stay behind. Test files stay behind
# too. Extra arguments are git pathspecs that narrow the list.
rig_copy() {
  local src=$1 dest=$2 slashes=${1//[!\/]/} f
  shift 2
  [[ $# -gt 0 ]] || set -- "$src"
  mkdir -p "$dest"
  # An exclude pathspec for *.bats emptied the list for some paths on git
  # 2.54, so the loop drops test files instead.
  git -C "$FRAMER_HOME" ls-files -co --exclude-standard -z -- "$@" |
    while IFS= read -r -d '' f; do
      # The index can list a file that's gone from disk.
      if [[ -f $FRAMER_HOME/$f && $f != *.bats ]]; then printf '%s\0' "$f"; fi
    done |
    # An agent can edit a rig file mid-read. GNU tar exits 1 for that, and
    # the copy holds what it read.
    { tar -C "$FRAMER_HOME" --null -T - --ignore-failed-read -cf - || (($? == 1)); } |
    tar -C "$dest" --strip-components=$((${#slashes} + 1)) -xf -
}

# Count the rig's uncommitted changes in the files the install copies:
# skills, agents, templates and profiles, without test files. Rehearsal 1's
# install claimed 7 changes from untracked files outside them while the
# copied files matched HEAD.
rig_changes() {
  git -C "$FRAMER_HOME" status --porcelain --untracked-files=all -- \
    skills ':(glob)agents/*.md' templates ':(glob)profiles/*.md' |
    grep -vc '\.bats$' || true
}

# Install the rig into the working repo and commit it as the baseline.
# Section 1 of docs/design/skills.md lists what goes where.
deploy_rig() {
  local target=$1 rig_commit rig_changed
  rig_copy skills "$target/.claude/skills"
  rig_copy agents "$target/.claude/agents" ':(glob)agents/*.md'
  rig_copy templates/claude "$target/.claude"
  rig_copy templates/framer "$target/.framer"
  # Each setup versions the viewer's asset URLs, so a browser that cached an
  # earlier run's viewer on the same port fetches this one.
  sed "s/?v=0\"/?v=$(date +%s)-$RANDOM\"/" "$target/.framer/viewer/index.html" > "$target/.framer/viewer/index.html.new"
  mv "$target/.framer/viewer/index.html.new" "$target/.framer/viewer/index.html"
  rig_copy templates/harness "$target/.framer/templates/harness"
  # The samples behind each profile are evidence for this repo's tests. No
  # skill reads them, and they hold build output.
  rig_copy profiles "$target/.framer/profiles" ':(glob)profiles/*.md'
  cp "$FRAMER_HOME/templates/CLAUDE.md" "$target/CLAUDE.md"

  # Anchored, so a file the SUT ships under .framer/sut-claude/ can't match.
  # The viewer is rig code, 5.6 MB of it vendored, so it stays out of the
  # working repo's history.
  # The page's inbox and its states are run state, like status.
  printf '%s\n' /wt/ /logs/ /run.env /status /progress.json /viewer/ /inbox.tsv /inbox-state.tsv /checked/copy/ >> "$target/.framer/.gitignore"
  # The page's blocks are run state too (testFramer-6w8.5), and the
  # hand-back's patch, bundle and logs are run output (testFramer-6w8.16).
  printf '%s\n' /blocks.tsv /handback/ >> "$target/.framer/.gitignore"
  printf '%s\n' .coverage coverage.json results.xml mutants/ >> "$target/.gitignore"

  rig_commit=$(git -C "$FRAMER_HOME" rev-parse -q --verify HEAD) || rig_commit=none
  rig_changed=$(rig_changes)
  printf 'RIG_COMMIT=%s\nRIG_CHANGED=%d\n' "$rig_commit" "$rig_changed" > "$target/.framer/rig.env"
  local line
  line="$(date +%H:%M) setup done, waiting for /framer-start-early or /framer-start-late"
  echo "$line" > "$target/.framer/status"
  # The viewer's bar. framer.sh status rewrites it from here on.
  printf '{"stage":"setup","status":"%s","updated":%s}\n' "$line" "$(date +%s)" > "$target/.framer/progress.json"

  # Forced, since a global gitignore may skip .claude/skills/. .framer isn't
  # forced, so its own ignores keep run state out.
  framer_git -C "$target" add -f CLAUDE.md .claude
  framer_git -C "$target" add .framer .gitignore
  local msg="Install the testFramer rig"
  [[ $rig_commit == none ]] || msg+=" at ${rig_commit:0:12}"
  ((rig_changed == 0)) || msg+=" with $rig_changed uncommitted changes"
  framer_git -C "$target" commit -qm "$msg"
}
