#!/usr/bin/env bats
# Rig install: setup copies the skills, agents, settings, run templates and
# profiles into the working repo and commits them as the baseline, so a
# fresh Claude session there finds the whole rig.

bats_require_minimum_version 1.5.0

setup_file() {
  local root work
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  work="$BATS_FILE_TMPDIR/work"
  "$root/setup_framer.sh" "$work" "$BATS_FILE_TMPDIR/fixture" >"$BATS_FILE_TMPDIR/setup.out" 2>&1
  export HOME XDG_CONFIG_HOME RIG=$root W=$work
}

# The rig files under one directory that git tracks or would track, relative
# to that directory. Test files stay behind.
rig_files_in() {
  git -C "$RIG" ls-files -co --exclude-standard -- "$1" | grep -v '\.bats$' | sed "s|^$1/||" | sort
}

# Each file under $1 in the rig is at $2 in the working repo with the same
# bytes and the same exec bit.
same_files() {
  local f n=0
  for f in $(rig_files_in "$1"); do
    if [ "$f" = viewer/index.html ]; then
      # Setup stamps each asset URL's ?v=0 with its own version.
      cmp -s "$RIG/$1/$f" <(sed 's/?v=[0-9-]*"/?v=0"/' "$W/$2/$f") || { echo "$2/$f differs from $1/$f beyond its ?v= stamps"; return 1; }
    else
      cmp -s "$RIG/$1/$f" "$W/$2/$f" || { echo "$2/$f differs from $1/$f"; return 1; }
    fi
    if [ -x "$RIG/$1/$f" ]; then [ -x "$W/$2/$f" ] || { echo "$2/$f lost its exec bit"; return 1; }; fi
    n=$((n + 1))
  done
  [ "$n" -gt 0 ] || { echo "no files under $1"; return 1; }
}

@test "every skill is installed under .claude/skills with its files" {
  same_files skills .claude/skills
  for d in "$RIG"/skills/*/; do
    [ -f "$W/.claude/skills/$(basename "$d")/SKILL.md" ]
  done
}

@test "skill scripts keep their exec bit" {
  [ -x "$W/.claude/skills/framer-research-tool/lint-profile.sh" ]
  [ -x "$W/.claude/skills/framer-run/framer.sh" ]
}

@test "no test file reaches the working repo" {
  [ -z "$(find "$W/.claude" "$W/.framer" -name '*.bats' -print)" ]
}

@test "every agent is installed under .claude/agents" {
  same_files agents .claude/agents
}

@test "templates/claude lands in .claude, settings.json included" {
  same_files templates/claude .claude
  jq -e . "$W/.claude/settings.json" >/dev/null
}

@test "the run templates land in .framer" {
  same_files templates/framer .framer
}

@test "the harness template lands in .framer/templates/harness" {
  same_files templates/harness .framer/templates/harness
  [ -x "$W/.framer/templates/harness/run" ]
}

@test "the profiles and their schema land in .framer/profiles, without samples" {
  expected=$(git -C "$RIG" ls-files -co --exclude-standard -- ':(glob)profiles/*.md' | sed 's|^profiles/||' | sort)
  [ -n "$expected" ]
  [ "$(cd "$W/.framer/profiles" && find . -type f | sed 's|^\./||' | sort)" = "$expected" ]
  [ -f "$W/.framer/profiles/SCHEMA.md" ]
  [ ! -e "$W/.framer/profiles/samples" ]
}

@test "CLAUDE.md at the root comes from templates/CLAUDE.md" {
  cmp "$RIG/templates/CLAUDE.md" "$W/CLAUDE.md"
  # The settings hide any .claude/CLAUDE.md, so the rig's must not go there.
  [ ! -e "$W/.claude/CLAUDE.md" ]
}

@test "CLAUDE.md carries each rule from the contract" {
  for phrase in 'sut/' 'production code' '.framer/' 'Files' 'git add <path>' 'git add -A' \
    'bd init' 'bd reclaim' '[frank]' '[claude]' '[agreed]' '[attested]' 'interviewers' \
    'Never start `claude` inside `sut/`'; do
    grep -qF -- "$phrase" "$W/CLAUDE.md" || { echo "CLAUDE.md lacks $phrase"; return 1; }
  done
}

@test "CLAUDE.md stays short" {
  [ "$(wc -l < "$W/CLAUDE.md")" -le 30 ]
}

@test ".framer/.gitignore ignores run state at the top of .framer only" {
  for p in /sut-src/ /wt/ /logs/ /run.env /status /blocks.tsv /handback/; do
    grep -qx "$p" "$W/.framer/.gitignore" || { echo "no $p"; return 1; }
  done
  for p in .framer/run.env .framer/status .framer/wt/x .framer/logs/x.log .framer/sut-src/HEAD; do
    git -C "$W" check-ignore -q "$p" || { echo "$p not ignored"; return 1; }
  done
  ! git -C "$W" check-ignore -q .framer/sut-claude/claude/status
  ! git -C "$W" check-ignore -q .framer/sut-claude/claude/logs/x
}

@test "the root .gitignore ignores coverage and test output anywhere" {
  for p in .devbox/ .coverage coverage.json results.xml mutants/; do
    grep -qx "$p" "$W/.gitignore" || { echo "no $p"; return 1; }
  done
  for p in sut/.coverage harness/coverage.json results.xml sut/mutants/x; do
    git -C "$W" check-ignore -q "$p" || { echo "$p not ignored"; return 1; }
  done
}

@test "run.env holds the template defaults and stays untracked" {
  cmp "$RIG/templates/framer/run.env" "$W/.framer/run.env"
  ! git -C "$W" ls-files --error-unmatch .framer/run.env 2>/dev/null
}

@test "a status line is waiting for the entry skill" {
  [ "$(wc -l < "$W/.framer/status")" -eq 1 ]
  grep -q 'framer-start-' "$W/.framer/status"
}

@test "progress.json says setup, carries the status line and stays untracked" {
  [ "$(jq -r .stage "$W/.framer/progress.json")" = setup ]
  [ "$(jq -r .status "$W/.framer/progress.json")" = "$(cat "$W/.framer/status")" ]
  jq -e '.updated | type == "number"' "$W/.framer/progress.json" >/dev/null
  grep -qx /progress.json "$W/.framer/.gitignore"
  ! git -C "$W" ls-files --error-unmatch .framer/progress.json 2>/dev/null
}

@test "the rig's commit is recorded" {
  expected=$(git -C "$RIG" rev-parse -q --verify HEAD || echo none)
  grep -qx "RIG_COMMIT=$expected" "$W/.framer/rig.env"
  grep -qE '^RIG_CHANGED=[0-9]+$' "$W/.framer/rig.env"
}

@test "the baseline commit holds the install, after the import, and the tree is clean" {
  [ -z "$(git -C "$W" status --porcelain)" ]
  git -C "$W" merge-base --is-ancestor sut-import HEAD
  [[ "$(git -C "$W" log -1 --format=%s)" == "Install the testFramer rig"* ]]
  for p in CLAUDE.md .claude/settings.json .claude/skills/framer-run/SKILL.md \
    .claude/agents/framer-worker.md .framer/stakes.md .framer/profiles/SCHEMA.md \
    .framer/templates/harness/run .framer/rig.env .framer/.gitignore .gitignore; do
    git -C "$W" cat-file -e "HEAD:$p" || { echo "$p not in HEAD"; return 1; }
  done
}

@test "the install leaves sut/ as imported" {
  [ -z "$(git -C "$W" diff --stat sut-import HEAD -- sut)" ]
}

@test "a worktree gets the skills, agents and CLAUDE.md" {
  git -C "$W" worktree add -q "$BATS_TEST_TMPDIR/wt" -b probe
  [ -f "$BATS_TEST_TMPDIR/wt/.claude/skills/framer-work/SKILL.md" ]
  [ -f "$BATS_TEST_TMPDIR/wt/.claude/agents/framer-worker.md" ]
  [ -f "$BATS_TEST_TMPDIR/wt/CLAUDE.md" ]
  git -C "$W" worktree remove "$BATS_TEST_TMPDIR/wt"
}

@test "setup prints how long each step took" {
  for s in import beads devbox install; do
    grep -qE "^$s +[0-9]+\.[0-9] s$" "$BATS_FILE_TMPDIR/setup.out" || { cat "$BATS_FILE_TMPDIR/setup.out"; return 1; }
  done
  grep -qE '^setup done in [0-9]+\.[0-9] s$' "$BATS_FILE_TMPDIR/setup.out"
}

# Rehearsal 1 run 4: the install commit claimed 7 uncommitted changes while
# the deployed files matched HEAD. Untracked files outside what deploy
# copies made the count.
@test "the stamp counts only changes in the files deploy copies" {
  local rig="$BATS_TEST_TMPDIR/rig" f
  git init -q "$rig"
  mkdir -p "$rig"/skills/s "$rig"/agents "$rig"/templates/claude "$rig"/profiles/samples/x "$rig"/handoffs
  for f in skills/s/SKILL.md skills/s/s.bats agents/a.md templates/claude/t.json templates/CLAUDE.md \
    profiles/p.md profiles/samples/x/f.py handoffs/h.md README.md; do
    echo one > "$rig/$f"
  done
  git -C "$rig" add . && git -C "$rig" -c user.name=t -c user.email=t@t commit -qm base
  count() { bash -c 'FRAMER_HOME=$1; . "$2/lib/deploy.sh"; rig_changes' _ "$rig" "$RIG"; }
  [ "$(count)" = 0 ]
  echo two >> "$rig/handoffs/h.md"
  echo new > "$rig/handoffs/new.md"
  echo two >> "$rig/README.md"
  echo two >> "$rig/profiles/samples/x/f.py"
  echo two >> "$rig/skills/s/s.bats"
  echo new > "$rig/skills/s/new.bats"
  echo new > "$rig/agents/notes.txt"
  [ "$(count)" = 0 ]
  echo two >> "$rig/skills/s/SKILL.md"
  mkdir -p "$rig/skills/n" && echo new > "$rig/skills/n/SKILL.md"
  echo new > "$rig/agents/b.md"
  git -C "$rig" rm -q templates/claude/t.json
  echo two >> "$rig/templates/CLAUDE.md"
  echo two >> "$rig/profiles/p.md"
  [ "$(count)" = 6 ]
}

@test "the install stamp uses the copied-files count" {
  grep -q 'rig_changed=$(rig_changes)' "$RIG/lib/deploy.sh"
}
