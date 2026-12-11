#!/usr/bin/env bats
# The hand-back (testFramer-6w8.16): people want the tests a run wrote
# merged into their own repo. handback.sh takes a fresh clone of the SUT at
# the tested commit, moves each merged harness file to its home per
# .framer/conventions.md, turns rig plumbing into the project's own, adds
# dev dependencies through a headless agent, runs the project's own entry
# point there and writes .framer/handback/: tests.patch, tests.bundle and
# SUMMARY.md. Fixtures come from fixtures/build-handback.sh. A stub stands
# in for claude. Nothing is installed or fetched.

bats_require_minimum_version 1.5.0

setup_file() {
  local repo
  repo="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null HANDBACK_DEVBOX=0
  # One pytest hand-back that the read-only tests share.
  if python3 -c 'import pytest' 2>/dev/null; then
    bash "$repo/fixtures/build-handback.sh" pytest "$BATS_FILE_TMPDIR/py" >/dev/null
    stub_claude "$BATS_FILE_TMPDIR/stub" add
    FRAMER_HANDBACK_CLAUDE="$BATS_FILE_TMPDIR/stub/claude" \
      bash "$repo/skills/framer-run/handback.sh" "$BATS_FILE_TMPDIR/py/work" > "$BATS_FILE_TMPDIR/py.out" 2>&1
    echo $? > "$BATS_FILE_TMPDIR/py.rc"
  fi
}

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  HB="$REPO/skills/framer-run/handback.sh"
  PY="$BATS_FILE_TMPDIR/py"
  W="$PY/work"
  OUT="$W/.framer/handback"
  BR=framer/tests-$(date +%Y-%m-%d)
}

need_pytest() { python3 -c 'import pytest' 2>/dev/null || skip "no pytest for python3"; }
need_node() { command -v node >/dev/null && command -v npm >/dev/null || skip "no node and npm"; }

# stub_claude <dir> add|wreck|none: a claude that logs its arguments and the
# files in its folder, then adds hypothesis to pyproject.toml's dev group,
# rewrites another line too, or does nothing.
stub_claude() {
  mkdir -p "$1"
  cat > "$1/claude" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$1/args"
ls -A > "$1/files"
pwd > "$1/cwd"
case $2 in
  add) printf '\n[dependency-groups]\ndev = ["hypothesis==6.100.1"]\n' >> pyproject.toml ;;
  wreck) sed -i 's/^name = .*/name = "renamed"/' pyproject.toml; printf '\n[dependency-groups]\ndev = ["hypothesis==6.100.1"]\n' >> pyproject.toml ;;
esac
echo "done"
EOF
  chmod +x "$1/claude"
}

# A fresh clone of the hand-back's bundle, checked out on its branch.
unbundle() {
  git clone -q "$PY/upstream" "$BATS_TEST_TMPDIR/theirs"
  git -C "$BATS_TEST_TMPDIR/theirs" fetch -q "$OUT/tests.bundle" "$BR:$BR"
  git -C "$BATS_TEST_TMPDIR/theirs" checkout -q "$BR"
  T="$BATS_TEST_TMPDIR/theirs"
}

has() { [[ $output == *"$1"* ]] || { echo "no \"$1\" in: $output"; return 1; }; }

@test "pytest: one commit on framer/tests-<date> at the tested commit, in the patch and the bundle" {
  need_pytest
  cat "$BATS_FILE_TMPDIR/py.out"
  [ "$(cat "$BATS_FILE_TMPDIR/py.rc")" -eq 0 ]
  [ -s "$OUT/tests.patch" ] && [ -s "$OUT/tests.bundle" ] && [ -s "$OUT/SUMMARY.md" ]
  sha=$(sed -n 's/^SUT_COMMIT=//p' "$W/.framer/sut.env")
  unbundle
  [ "$(git -C "$T" rev-parse "$BR~1")" = "$sha" ]
  [ "$(git -C "$T" rev-list --count "$sha..$BR")" -eq 1 ]
  # The patch applies to their repo at that commit too.
  git clone -q "$PY/upstream" "$BATS_TEST_TMPDIR/am"
  git -C "$BATS_TEST_TMPDIR/am" am -q "$OUT/tests.patch"
  [ "$(git -C "$BATS_TEST_TMPDIR/am" rev-parse 'HEAD^{tree}')" = "$(git -C "$T" rev-parse "$BR^{tree}")" ]
  # The run's repo is untouched.
  [ -z "$(git -C "$W" status --porcelain --untracked-files=no)" ]
}

@test "pytest: each merged test goes to its home, plumbing stays, and an unmapped file is named" {
  need_pytest
  unbundle
  run git -C "$T" diff --name-only "$BR~1" "$BR"
  [ "$output" = "$(printf '%s\n' pyproject.toml tests/test_area_more.py tests/test_readme.py tests/test_surface_bug.py tests/test_volume.py)" ]
  run cat "$OUT/SUMMARY.md"
  has "harness/unit/test_volume.py -> tests/test_volume.py"
  has "harness/e2e/test_flow.py (no Map line covers harness/e2e/)"
}

@test "pytest: a provenance block becomes one Source line, and FRAMER_SUT a path from the test file" {
  need_pytest
  unbundle
  run grep -rlE 'Driver:|Oracle:|Kind:|FRAMER_SUT|HARNESS_' "$T/tests"
  [ -z "$output" ]
  grep -qxF '# Source: README.md:3' "$T/tests/test_readme.py"
  grep -qxF '    """The README says the package measures a box'"'"'s volume."""' "$T/tests/test_readme.py"
  grep -qF 'os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))' "$T/tests/test_readme.py"
  grep -qxF '# Source: docstring src/boxes/__init__.py:10' "$T/tests/test_volume.py"
  # A docstring that held only the block keeps its Proves line.
  grep -qxF '    """A 2 by 3 by 4 box has a surface of 52."""' "$T/tests/test_surface_bug.py"
  [ "$(grep -c '^# Source:' "$T/tests/test_area_more.py")" -eq 1 ]
}

@test "pytest: a pinned bug stays a strict expected failure, with its reason and the issue" {
  need_pytest
  unbundle
  grep -qF '@pytest.mark.xfail(strict=True, reason="real bug: src/boxes/__init__.py:16 counts three faces, not six, expected per https://github.com/example/boxes/issues/7")' "$T/tests/test_surface_bug.py"
  grep -qxF '# Source: https://github.com/example/boxes/issues/7' "$T/tests/test_surface_bug.py"
  run sed -n '/^## Bugs pinned/,/^## /p' "$OUT/SUMMARY.md"
  has "tests/test_surface_bug.py::test_surface_is_twice_the_three_faces: real bug: src/boxes/__init__.py:16"
}

@test "pytest: dev dependencies go through the agent in a folder holding only the manifest" {
  need_pytest
  stub=$BATS_FILE_TMPDIR/stub
  [ "$(cat "$stub/files")" = pyproject.toml ]
  [[ $(cat "$stub/cwd") != "$W"* ]]
  grep -qx -- '-p' "$stub/args"
  grep -q 'hypothesis==6.100.1' "$stub/args"
  grep -q 'Change nothing else' "$stub/args"
  grep -qx 'Read,Edit' "$stub/args"
  unbundle
  grep -qF 'dev = ["hypothesis==6.100.1"]' "$T/pyproject.toml"
  run sed -n '/^## Dev dependencies/,/^## /p' "$OUT/SUMMARY.md"
  has "Added to pyproject.toml: hypothesis==6.100.1"
}

@test "pytest: the entry point matches the baseline, so SUMMARY says passed with each test's source" {
  need_pytest
  run cat "$OUT/SUMMARY.md"
  [ "${lines[0]}" = "# Hand-back: passed" ]
  has "Command: python3 -m pytest -q"
  has "Their tests: same as recon's baseline, 1 failing before and now (tests/test_surface.py::test_surface_counts_six_faces)"
  has "New tests: all pass, 1 expected failure"
  has "| tests/test_readme.py::test_the_readme_names_the_volume | README.md:3 |"
  has "| tests/test_volume.py::test_volume_is_width_by_height_by_depth | docstring src/boxes/__init__.py:10 |"
  has "The harness adds 4 lines, +20.0 points: 60.0% before, 80.0% after."
  has "./framer pr $W"
  [ "$(cat "$OUT/result")" = "passed" ]
  grep -qP '\thandback\tHand-back passed' "$W/.framer/events.tsv"
  grep -q 'passed' "$OUT/entry.log"
}

@test "pytest: a moved test that breaks one of theirs fails it, and the files are still written" {
  need_pytest
  bash "$REPO/fixtures/build-handback.sh" pytest "$BATS_TEST_TMPDIR/b" >/dev/null
  w="$BATS_TEST_TMPDIR/b/work"
  # Sorted before test_area.py, it swaps area out when pytest imports it.
  printf '%s\n' 'import boxes' '' 'boxes.area = lambda width, height: 0' '' '' 'def test_nothing():' \
    '    """Driver: doc-1' '    Proves: nothing' '    Oracle: doc-1' '    Kind: spec' '    """' '    assert True' \
    > "$w/harness/unit/test_aaa.py"
  git -C "$w" add -A && git -C "$w" commit -qm "a bad bead"
  stub_claude "$BATS_TEST_TMPDIR/stub" none
  run env FRAMER_HANDBACK_CLAUDE="$BATS_TEST_TMPDIR/stub/claude" bash "$HB" "$w"
  echo "$output"
  [ "$status" -eq 1 ]
  [ -s "$w/.framer/handback/tests.patch" ] && [ -s "$w/.framer/handback/tests.bundle" ]
  run cat "$w/.framer/handback/SUMMARY.md"
  [[ ${lines[0]} == "# FAILED: "* ]]
  has "tests/test_area.py::test_area_of_the_front_face fails now and passed in recon's baseline"
  [[ $(cat "$w/.framer/handback/result") == failed* ]]
}

@test "pytest: a new test that fails fails it, and an agent edit outside the deps isn't kept" {
  need_pytest
  bash "$REPO/fixtures/build-handback.sh" pytest "$BATS_TEST_TMPDIR/b" >/dev/null
  w="$BATS_TEST_TMPDIR/b/work"
  sed -i 's/== 24/== 25/' "$w/harness/unit/test_volume.py"
  git -C "$w" commit -qam "a wrong test"
  stub_claude "$BATS_TEST_TMPDIR/stub" wreck
  run env FRAMER_HANDBACK_CLAUDE="$BATS_TEST_TMPDIR/stub/claude" bash "$HB" "$w"
  [ "$status" -eq 1 ]
  run cat "$w/.framer/handback/SUMMARY.md"
  [[ ${lines[0]} == "# FAILED: "* ]]
  has "tests/test_volume.py::test_volume_is_width_by_height_by_depth fails"
  has "Not added: the agent changed a line other than the new dependencies"
  ! grep -q renamed "$w/.framer/handback/tests.patch"
}

@test "can't run: no conventions, conventions not done, or no SUT history, and SUMMARY says why" {
  bash "$REPO/fixtures/build-handback.sh" pytest "$BATS_TEST_TMPDIR/b" >/dev/null
  w="$BATS_TEST_TMPDIR/b/work"
  sed -i 's/^STATUS: done/STATUS: running/' "$w/.framer/conventions.md"
  run bash "$HB" "$w"
  [ "$status" -eq 2 ]
  has "can't run, .framer/conventions.md says STATUS: running"
  [ "$(head -n 1 "$w/.framer/handback/SUMMARY.md")" = "# FAILED: can't run, .framer/conventions.md says STATUS: running" ]
  rm "$w/.framer/conventions.md"
  run bash "$HB" "$w"
  [ "$status" -eq 2 ]
  has "can't run, no .framer/conventions.md"
  git -C "$w" checkout -q -- .framer/conventions.md
  mv "$w/.framer/sut-src" "$w/sut-src.gone"
  run bash "$HB" "$w"
  [ "$status" -eq 2 ]
  has "can't run, no .framer/sut-src"
  run bash "$HB"
  [ "$status" -eq 2 ]
}

@test "node: relative imports and FRAMER_SUT point from the new home, a comment block becomes one Source line, and npm test passes" {
  need_node
  bash "$REPO/fixtures/build-handback.sh" node "$BATS_TEST_TMPDIR/n" >/dev/null
  w="$BATS_TEST_TMPDIR/n/work"
  run bash "$HB" "$w"
  echo "$output"
  [ "$status" -eq 0 ]
  T="$BATS_TEST_TMPDIR/theirs"
  git clone -q "$BATS_TEST_TMPDIR/n/upstream" "$T"
  git -C "$T" fetch -q "$w/.framer/handback/tests.bundle" "$BR:$BR"
  git -C "$T" checkout -q "$BR"
  grep -qF 'import { perimeter } from "../src/shapes.js";' "$T/test/perimeter.test.js"
  grep -qF 'import { rect } from "./support/fixtures/rects.js";' "$T/test/perimeter.test.js"
  grep -qxF '// Source: docstring src/shapes.js:8' "$T/test/perimeter.test.js"
  grep -qxF '// Source: README.md:3' "$T/test/readme.test.js"
  grep -qF 'join(new URL("../", import.meta.url).pathname, "README.md")' "$T/test/readme.test.js"
  ! grep -rqE 'Driver:|FRAMER_SUT' "$T/test"
  run cat "$w/.framer/handback/SUMMARY.md"
  [ "${lines[0]}" = "# Hand-back: passed" ]
  has "Command: npm test"
  has "Dev dependencies: none needed"
}

@test "deps: a JS file's bare imports their package.json lacks are needed, and builtins and their own deps aren't" {
  d="$BATS_TEST_TMPDIR/js"
  mkdir -p "$d/clone/test" "$d/tree/harness"
  printf '{"name": "shapes", "devDependencies": {"vitest": "^2.0.0"}}\n' > "$d/clone/package.json"
  printf '%s\n' 'import { test } from "vitest";' 'import fc from "fast-check";' 'import { x } from "@scope/pkg/sub";' \
    'import fs from "node:fs";' 'import path from "path";' 'import { a } from "./helpers.js";' 'import s from "shapes";' > "$d/clone/test/a.test.js"
  printf 'harness/unit/a.test.js\ttest/a.test.js\n' > "$d/moved.tsv"
  run python3 "$REPO/skills/framer-run/handback.py" deps "$d/clone" "$d/tree" "$d/moved.tsv"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'package.json\tfast-check\npackage.json\t@scope/pkg')" ]
}

@test "framer.sh handback start runs it as a job, and handback status prints the result" {
  need_pytest
  bash "$REPO/fixtures/build-handback.sh" pytest "$BATS_TEST_TMPDIR/b" >/dev/null
  w="$BATS_TEST_TMPDIR/b/work"
  stub_claude "$BATS_TEST_TMPDIR/stub" none
  cd "$w"
  export FRAMER_HANDBACK_CLAUDE="$BATS_TEST_TMPDIR/stub/claude"
  run bash "$REPO/skills/framer-run/framer.sh" handback status
  [ "$output" = "handback: never run" ]
  run bash "$REPO/skills/framer-run/framer.sh" handback start
  [ "$status" -eq 0 ]
  has "job handback started"
  bash "$REPO/skills/framer-run/framer.sh" job wait handback 120
  run bash "$REPO/skills/framer-run/framer.sh" handback status
  [ "$output" = "handback: passed, .framer/handback/SUMMARY.md" ]
}

@test "viewer-serve takes handback alone, and the page offers Hand back on PRESENT at wrap and done" {
  run python3 - "$REPO/skills/framer-run/viewer-serve.py" <<'PY'
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("vs", sys.argv[1])
vs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vs)
print(vs.check(json.dumps({"cmd": "handback"})))
try:
    vs.check(json.dumps({"cmd": "handback now"}))
    print("took it")
except ValueError as e:
    print("refused")
PY
  [ "${lines[0]}" = "('-', 'handback')" ]
  [ "${lines[1]}" = "refused" ]
  js=$REPO/templates/framer/viewer/commands.js
  grep -q 'button("Hand back", "handback"' "$js"
  grep -q 'step === "wrap" || step === "done"' "$js"
  grep -q 'getText("handback/SUMMARY.md")' "$js"
}
