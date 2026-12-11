#!/usr/bin/env bats
# Workers write each test for its home in the SUT's own repo, as
# .framer/conventions.md says (testFramer-6w8.14). These hold the worker's
# skill, agent, brief format and the harness README to that, and run the
# README's pytest bridge on the pytest fixture.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
}

holds() {
  grep -qF -- "$2" "$REPO/$1" && return 0
  tr '\n' ' ' < "$REPO/$1" | tr -s ' ' | grep -qF -- "$2" || { echo "$1 lacks: $2"; return 1; }
}

# The body of a named bash block in a skill.
snippet() {
  awk -v n="$2" '$0 == "```bash " n { on = 1; next } on && /^```$/ { exit } on' "$REPO/$1"
}

@test "framer-work reads conventions.md before it writes, and checks the homes before the brief" {
  holds skills/framer-work/SKILL.md 'How the SUT writes its own tests, and the Map to their homes'
  [ -n "$(snippet skills/framer-work/SKILL.md conventions)" ]
  holds skills/framer-work/SKILL.md '### Their home'
  holds skills/framer-work/SKILL.md 'conventions.py" where "$ROOT" harness/<layer>/<file>'
  holds skills/framer-work/SKILL.md 'framer-gate/conv-check.sh" "$ROOT" "$ID"'
  holds skills/framer-work/SKILL.md 'Conv: <the last line conv-check printed>'
  # conv-check runs on the committed branch, so it comes after step 7.
  [ "$(grep -n 'conv-check.sh" "$ROOT" "$ID"' "$REPO/skills/framer-work/SKILL.md" | cut -d: -f1)" -gt \
    "$(grep -n '^## 7. Commit' "$REPO/skills/framer-work/SKILL.md" | cut -d: -f1)" ]
}

@test "the worker agent, the brief format and the harness README name the home" {
  holds agents/framer-worker.md 'Read `.framer/conventions.md` before you write'
  holds skills/framer-work/brief.md '`Home:` lists where each new file goes'
  grep -q '^Home: ' "$REPO/skills/framer-work/brief.md"
  holds templates/harness/README.md '## Their home'
  holds templates/harness/README.md '-p tests.conftest'
}

# In smoke run cc-smoke-1 a component runner ran tests from sut/test/, and
# 7 of 8 new tests landed there, where no measure counted them. Tests that
# must build with the SUT still live in sut/, at the paths the tests lane
# names in SUT_TEST_PATHS (testFramer-own.235).
@test "a black-box layer's runner reads harness/<layer>/ only, and tests that build with the SUT keep their sut/ paths (testFramer-6w8.23)" {
  holds skills/framer-work/SKILL.md 'A black-box layer'"'"'s runner reads tests from `harness/<layer>/` only, never `sut/`'
  holds skills/framer-work/SKILL.md 'any README you write point workers at `harness/<layer>/`'
  holds skills/framer-work/SKILL.md 'When the layer'"'"'s `run` says its tests live in `sut/`, at the SUT'"'"'s own test path.'
  holds skills/framer-plan/SKILL.md 'Tests that must build with the SUT go at the SUT'"'"'s own test paths in `sut/`.'
  holds templates/harness/README.md 'Tests that must build with the system under test live in `sut/` at its own test paths'
  holds docs/design/skills.md '**Harness outside `sut/`.** Default: black-box layers and capabilities in `harness/`, tests that must build with the SUT inside `sut/`.'
  local f
  for f in skills/framer-work/SKILL.md skills/framer-plan/SKILL.md templates/harness/README.md skills/framer-gate/SKILL.md agents/framer-recon-tests.md; do
    holds "$f" SUT_TEST_PATHS
  done
  holds agents/framer-recon-tests.md 'echo "SUT_TEST_PATHS='"'"'sut/src/test/ sut/test/'"'"'" >> "$ROOT/.framer/run.env"'
}

@test "the worker's conventions snippet and where command run on a fixture" {
  R="$BATS_TEST_TMPDIR/root"
  bash "$REPO/fixtures/build-conv.sh" pytest "$R" >/dev/null
  mkdir -p "$R/.claude/skills"
  cp -R "$REPO/skills/framer-recon" "$R/.claude/skills/"
  run env ROOT="$R" bash -c "$(snippet skills/framer-work/SKILL.md conventions)"
  [ "$status" -eq 0 ]
  [[ $output == *"harness/unit/ -> tests/"* ]]
  run python3 "$R/.claude/skills/framer-recon/conventions.py" where "$R" harness/unit/test_volume.py
  [ "$output" = "harness/unit/test_volume.py -> tests/test_volume.py" ]
}

@test "the README's pytest bridge runs a harness test on the SUT's conftest fixture, under its strict markers" {
  python3 -c 'import pytest' 2>/dev/null || skip "no pytest for python3"
  R="$BATS_TEST_TMPDIR/root"
  bash "$REPO/fixtures/build-conv.sh" pytest "$R" >/dev/null
  cd "$R"
  run env PYTHONPATH="$R/sut/src:$R/sut" PYTHONDONTWRITEBYTECODE=1 python3 -m pytest -q -p no:cacheprovider \
    -p tests.conftest -c sut/pyproject.toml --rootdir "$R" harness/unit/test_area_more.py
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"1 passed"* ]]
  # Without the bridge the fixture is missing.
  run env PYTHONPATH="$R/sut/src:$R/sut" PYTHONDONTWRITEBYTECODE=1 python3 -m pytest -q -p no:cacheprovider \
    harness/unit/test_area_more.py
  [ "$status" -ne 0 ]
  [[ $output == *"fixture 'box' not found"* ]]
}
