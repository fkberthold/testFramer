#!/usr/bin/env bats
# Plan questions (testFramer-own.171): when a cut item has no oracle, the
# planner keeps it on a char entry from a real run, asks Frank an intent
# question in picks.md with the level it can deliver now, and the build
# goes on. His answer upgrades the tests that entry backs to spec.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  mkdir -p "$base/.claude/skills"
  cp -R "$root/skills/framer-run" "$root/skills/framer-plan" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$root/templates/framer/expectations.md" "$base/.framer/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  cat >> "$base/.framer/expectations.md" <<'EOF'

### char-1 (rank 4) [claude]
Claim: `tool export -a` on a one-chat db writes one HTML file per chat, named `<jid user>-<name>.html`.
Source: sut/app/export.py:20
Ran: `tool export -a -d db -o out` exit 0, wrote out/1555-Alice.html (.framer/logs/plan/char-1/run.log)
Layer: e2e
Area: sut/app/export.py
Confidence: none, searched the README and the help text
EOF
  cat > "$base/.framer/picks.md" <<'EOF'
# Picks

## cut
Kind: stakes
Options: e2e+4comp, e2e
Rec: e2e [claude]
Pick: e2e+4comp [frank]

## intent-char-1
Kind: intent
Asked-by: framer-plan [claude]
Q: What should export write for a chat with media?
Terms: export, the -a flag, turns a phone's message db into HTML
Doc: none found. Searched the README usage section and the help text.
Code: `write_html(chat)` (sut/app/export.py:20) writes one file per chat
Intent: low. Nothing states the file names or what happens to media.
Need: the file names export should write, and where media files go
Level: e2e with a characterization oracle now (char-1), spec once you answer
Options: current, char
If current: tests assert what char-1 recorded, as spec. A user sees no change. Risk: a bug in today's output becomes the spec.
If char: tests assert what char-1 recorded, labeled characterization. A user sees no change. Risk: the test pins a bug.
Evidence: char-1 ran the export on a one-chat db (.framer/logs/plan/char-1/run.log)
Rec: char [claude]
Why: The build doesn't wait for this answer. char-1 is what the code does today.
Unanswered: the e2e test stays characterization on char-1.
Pick: char [default]
EOF
  git -C "$base" add -f .claude .framer
  git -C "$base" commit -qm "install rig"
  (
    cd "$base" || exit 1
    cat > graph.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run: export harness", "type": "epic", "priority": 2,
   "description": "Harness for the export CLI.", "notes": "cut: e2e+4comp [frank]"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: harness entry point", "labels": ["capability"], "priority": 1,
   "description": "Entry.\n\nFiles: harness/run, harness/README.md, harness/.gitignore"},
  {"key": "e2e", "id": "framer-e2e-export-characterization", "title": "E2E characterization: export happy path", "labels": ["test", "layer:e2e"], "priority": 0,
   "description": "The cut's e2e happy path, on char-1 until Frank answers intent-char-1.\n\nDriver: hotspot sut/app/export.py\nOracle: char-1\nKind: characterization\nFiles: harness/e2e/test_export.py\nProof: rename the output file, watch it fail, revert"},
  {"key": "names", "id": "framer-component-names", "title": "Component: file names (characterization)", "labels": ["test", "layer:component"], "priority": 2,
   "description": "File names from chat names, on char-1.\n\nDriver: hotspot sut/app/export.py\nOracle: char-1\nKind: characterization\nFiles: harness/component/test_names.py\nProof: drop the jid prefix, watch it fail, revert"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "run", "type": "parent-child"},
  {"from_key": "names", "to_key": "run", "type": "parent-child"},
  {"from_key": "e2e", "to_key": "entry", "type": "blocks"},
  {"from_key": "names", "to_key": "entry", "type": "blocks"}]}
EOF
    bd create --graph graph.json </dev/null >/dev/null
    rm graph.json
    bd close framer-component-names --force --reason merged </dev/null >/dev/null
  )
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

up() { bash "$W/.claude/skills/framer-plan/upgrade.sh" "$@"; }
fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }
desc_of() { bd show "$1" --json </dev/null | jq -r '.[0].description'; }
title_of() { bd show "$1" --json </dev/null | jq -r '.[0].title'; }

@test "upgrade: an unanswered plan question keeps its tests characterization" {
  run up intent-char-1
  [ "$status" -eq 0 ]
  [[ $output == *"Frank hasn't answered intent-char-1"* ]]
  [[ $(desc_of framer-e2e-export-characterization) == *"Kind: characterization"* ]]
  ! bd show framer-component-names-spec --json </dev/null >/dev/null 2>&1
}

@test "upgrade: the plan question block stays a default, so the stage isn't held at picks" {
  [ "$(fr picks)" = "" ]
}

@test "upgrade: Frank's answer turns an open test spec and files a re-route bead for a merged one" {
  fr pick intent-char-1 current
  run up intent-char-1
  [ "$status" -eq 0 ]
  d=$(desc_of framer-e2e-export-characterization)
  [[ $d == *"Kind: spec"* ]]
  [[ $d == *"Driver: hotspot sut/app/export.py, pick intent-char-1"* ]]
  [[ $d == *"Oracle: char-1"* ]]
  [ "$(title_of framer-e2e-export-characterization)" = "E2E: export happy path" ]
  [[ $output == *"framer-e2e-export-characterization: Kind spec, Driver names pick intent-char-1"* ]]
  # The merged test's file needs its provenance block re-routed, so a bead does it.
  d=$(desc_of framer-component-names-spec)
  [[ $d == *"Kind: spec"* && $d == *"Driver: hotspot sut/app/export.py, pick intent-char-1"* && $d == *"Files: harness/component/test_names.py"* ]]
  [[ $(bd show framer-component-names-spec --json </dev/null | jq -r '.[0].labels | sort | join(",")') == "layer:component,test" ]]
  [[ $output == *"framer-component-names-spec filed"* ]]
  # A second run changes nothing and files nothing new.
  run up intent-char-1
  [ "$status" -eq 0 ]
  [[ $output == *"nothing left to upgrade"* ]]
}

@test "upgrade: a longer answer is kept for the worker, and ask or char upgrades nothing" {
  fr pick intent-char-1 <<'EOF'
media goes to a folder named after the chat
EOF
  run up intent-char-1
  [ "$status" -eq 0 ]
  [[ $(desc_of framer-e2e-export-characterization) == *"Kind: spec"* ]]
  [[ $(bd show framer-e2e-export-characterization --json </dev/null | jq -r '.[0].notes') == *"media goes to a folder named after the chat"* ]]
  cp -a "$BASE" "$BATS_TEST_TMPDIR/w2"
  cd "$BATS_TEST_TMPDIR/w2"
  bash .claude/skills/framer-run/framer.sh pick intent-char-1 ask
  run bash .claude/skills/framer-plan/upgrade.sh intent-char-1
  [ "$status" -eq 0 ]
  [[ $output == *"answered ask"* ]]
  [[ $(bd show framer-e2e-export-characterization --json </dev/null | jq -r '.[0].description') == *"Kind: characterization"* ]]
}

@test "upgrade: a key that isn't an intent pick is refused" {
  run up cut
  [ "$status" -eq 2 ]
  [[ $output == *"usage"* ]]
}
