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
    stub_uv "$BATS_FILE_TMPDIR/stub"
    PATH="$BATS_FILE_TMPDIR/stub:$PATH" FRAMER_HANDBACK_CLAUDE="$BATS_FILE_TMPDIR/stub/claude" \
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

# stub_claude <dir> add|wreck|addjs|none: a claude that logs its arguments
# and the files in its folder, then adds hypothesis to pyproject.toml's dev
# group, rewrites another line too, adds fast-check to package.json at the
# version its prompt gives, or does nothing.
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
  addjs) v=\$(printf '%s\n' "\$@" | grep -o 'fast-check@[0-9][0-9.]*[0-9]' | head -n 1)
    python3 -c 'import json, sys
d = json.load(open("package.json"))
d.setdefault("devDependencies", {})["fast-check"] = sys.argv[1]
open("package.json", "w").write(json.dumps(d, indent=2) + "\n")' "\${v#fast-check@}" ;;
esac
echo "done"
EOF
  chmod +x "$1/claude"
}

# stub_npm <dir>: an npm that, for install, logs its arguments, its folder
# and what node_modules held, lays fast-check 4.11.0 into node_modules and package-lock.json, then exits
# STUB_NPM_RC. Any other command goes to the real npm.
stub_npm() {
  mkdir -p "$1"
  cat > "$1/npm" <<EOF
#!/usr/bin/env bash
s='$1:'
if [ "\$1" != install ]; then PATH=\${PATH//"\$s"/}; exec npm "\$@"; fi
printf '%s\n' "\$@" > "$1/npm.args"
pwd > "$1/npm.cwd"
{ ls -A node_modules; [ -L node_modules ] && echo "a link"; } > "$1/npm.had" 2> /dev/null
mkdir -p node_modules/fast-check
printf '{"name": "fast-check", "version": "4.11.0", "type": "module", "main": "index.js"}\n' > node_modules/fast-check/package.json
printf 'export default { version: "4.11.0" };\n' > node_modules/fast-check/index.js
python3 -c 'import json
p = json.load(open("package-lock.json"))
p["packages"][""]["devDependencies"] = {"fast-check": "4.11.0"}
p["packages"]["node_modules/fast-check"] = {"version": "4.11.0", "dev": True}
open("package-lock.json", "w").write(json.dumps(p, indent=2) + "\n")'
echo "added 1 package"
exit \${STUB_NPM_RC:-0}
EOF
  chmod +x "$1/npm"
}

# stub_uv <dir>: a uv that logs its arguments and lays a hypothesis 6.100.1
# into the folder its --target names.
stub_uv() {
  mkdir -p "$1"
  cat > "$1/uv" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$1/uv.args"
t=''
while [ \$# -gt 0 ]; do [ "\$1" = --target ] && t=\$2; shift; done
mkdir -p "\$t/hypothesis"
printf '__version__ = "6.100.1"\n' > "\$t/hypothesis/__init__.py"
EOF
  chmod +x "$1/uv"
}

# The node fixture with a harness test that imports fast-check, which
# harness/package.json pins, merged on main. Sets w.
node_with_fast_check() {
  bash "$REPO/fixtures/build-handback.sh" node "$BATS_TEST_TMPDIR/n" >/dev/null
  w="$BATS_TEST_TMPDIR/n/work"
  printf '{\n  "devDependencies": {\n    "fast-check": "4.11.0"\n  }\n}\n' > "$w/harness/package.json"
  printf '%s\n' 'import { test } from "node:test";' 'import assert from "node:assert/strict";' 'import fc from "fast-check";' '' \
    '// Driver: doc-1' '// Proves: the property tool loads' '// Oracle: doc-1' '// Kind: spec' \
    'test("fast-check loads", () => {' '  assert.equal(fc.version, "4.11.0");' '});' > "$w/harness/unit/prop.test.js"
  git -C "$w" add -A && git -C "$w" commit -qm "a property bead"
  stub_claude "$BATS_TEST_TMPDIR/stub" addjs
  stub_npm "$BATS_TEST_TMPDIR/stub"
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
  grep -q 'each at the version written after its name' "$stub/args"
  unbundle
  grep -qF 'dev = ["hypothesis==6.100.1"]' "$T/pyproject.toml"
  run sed -n '/^## Dev dependencies/,/^## /p' "$OUT/SUMMARY.md"
  has "Added to pyproject.toml: hypothesis==6.100.1"
}

@test "pytest: what the agent added goes into a folder on the entry point's PYTHONPATH, never the run's venv, and SUMMARY records the install" {
  need_pytest
  stub=$BATS_FILE_TMPDIR/stub
  run cat "$stub/uv.args"
  [ "${lines[0]}" = pip ] && [ "${lines[1]}" = install ]
  has "hypothesis==6.100.1"
  t=$(grep -A1 -x -- '--target' "$stub/uv.args" | tail -n 1)
  [[ $t == "$W/.framer/logs/handback."* ]]
  [ -f "$OUT/install.log" ]
  run sed -n '/^## Entry point/,/^## /p' "$OUT/SUMMARY.md"
  has "Install: pip install --target <a folder on the entry point's PYTHONPATH> hypothesis==6.100.1, exit 0. Log: .framer/handback/install.log"
}

@test "pytest: a moved test imports the package the hand-back installed, so the entry point passes" {
  need_pytest
  bash "$REPO/fixtures/build-handback.sh" pytest "$BATS_TEST_TMPDIR/b" >/dev/null
  w="$BATS_TEST_TMPDIR/b/work"
  printf '%s\n' 'import hypothesis' '' '' 'def test_the_property_tool_loads():' \
    '    """Driver: doc-1' '    Proves: the property tool loads' '    Oracle: doc-1' '    Kind: spec' '    """' \
    '    assert hypothesis.__version__ == "6.100.1"' > "$w/harness/unit/test_prop.py"
  git -C "$w" add -A && git -C "$w" commit -qm "a property bead"
  stub_claude "$BATS_TEST_TMPDIR/stub" add
  stub_uv "$BATS_TEST_TMPDIR/stub"
  run env PATH="$BATS_TEST_TMPDIR/stub:$PATH" FRAMER_HANDBACK_CLAUDE="$BATS_TEST_TMPDIR/stub/claude" bash "$HB" "$w"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(head -n 1 "$w/.framer/handback/SUMMARY.md")" = "# Hand-back: passed" ]
  grep -q 'tests/test_prop.py' "$w/.framer/handback/tests.patch"
}

@test "npm: an added package takes the harness's pinned version, npm installs it in the clone, and the commit holds the lock" {
  need_node
  node_with_fast_check
  stub=$BATS_TEST_TMPDIR/stub
  # The run's own install, which the clone copies and npm adds to.
  mkdir -p "$w/sut/node_modules/left-pad"
  run env PATH="$stub:$PATH" FRAMER_HANDBACK_CLAUDE="$stub/claude" bash "$HB" "$w"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(cat "$stub/npm.had")" = left-pad ]
  grep -q 'fast-check@4.11.0' "$stub/args"
  [ "$(head -n 1 "$stub/npm.args")" = install ]
  grep -qx -- '--no-audit' "$stub/npm.args" && grep -qx -- '--no-fund' "$stub/npm.args"
  # In the clone, never the run's sut/.
  [[ $(cat "$stub/npm.cwd") == "$w/.framer/logs/handback."*/repo ]]
  [ ! -e "$w/sut/node_modules/fast-check" ]
  T="$BATS_TEST_TMPDIR/theirs"
  git clone -q "$BATS_TEST_TMPDIR/n/upstream" "$T"
  git -C "$T" fetch -q "$w/.framer/handback/tests.bundle" "$BR:$BR"
  git -C "$T" checkout -q "$BR"
  grep -qF '"fast-check": "4.11.0"' "$T/package.json"
  ! grep -qF '"*"' "$T/package.json"
  run git -C "$T" diff --name-only "$BR~1" "$BR"
  has package-lock.json
  grep -qF '"node_modules/fast-check"' "$T/package-lock.json"
  grep -q '^diff --git a/package-lock.json' "$w/.framer/handback/tests.patch"
  run cat "$w/.framer/handback/SUMMARY.md"
  [ "${lines[0]}" = "# Hand-back: passed" ]
  has "Added to package.json: fast-check@4.11.0"
  has "- Install: npm install --no-audit --no-fund --prefer-offline, exit 0. Log: .framer/handback/install.log"
  has "- npm install -> package-lock.json"
  grep -q 'added 1 package' "$w/.framer/handback/install.log"
  grep -q 'fast-check loads' "$w/.framer/handback/entry.log"
}

@test "npm: a failed install fails the hand-back with its exit and log, and the entry point doesn't run" {
  need_node
  node_with_fast_check
  stub=$BATS_TEST_TMPDIR/stub
  run env PATH="$stub:$PATH" FRAMER_HANDBACK_CLAUDE="$stub/claude" STUB_NPM_RC=1 bash "$HB" "$w"
  echo "$output"
  [ "$status" -eq 1 ]
  [ -s "$w/.framer/handback/tests.patch" ] && [ -s "$w/.framer/handback/tests.bundle" ]
  [ ! -e "$w/.framer/handback/entry.log" ]
  run cat "$w/.framer/handback/SUMMARY.md"
  [ "${lines[0]}" = "# FAILED: the install failed: npm install --no-audit --no-fund --prefer-offline exited 1, see .framer/handback/install.log" ]
  has "- Install: npm install --no-audit --no-fund --prefer-offline, exit 1. Log: .framer/handback/install.log"
  [[ $(cat "$w/.framer/handback/result") == "failed the install failed: "* ]]
}

@test "summary: a file the hand-back adds can't regress, so only a file their repo had fails against recon's baseline" {
  st="$BATS_TEST_TMPDIR/st" out="$BATS_TEST_TMPDIR/out" root="$BATS_TEST_TMPDIR/root"
  mkdir -p "$st" "$out" "$root/.framer/recon"
  printf 'STATUS: done\n---\nCommand: npm test\nRan: 70 (70 passed, 0 failed, 0 errors, 0 skipped)\n' > "$root/.framer/recon/tests.md"
  printf 'CLONE=/x/repo\nCOMMIT=45d5f80eb058\nENTRY=npm test\nBRANCH=framer/tests-x\n' > "$st/info.env"
  echo 1 > "$st/entry.rc"
  printf 'harness/support/generators/index.js\ttest/generators/index.js\nharness/component/a-test.js\ttest/a-test.js\n' > "$st/moved.tsv"
  printf 'test/a-test.js\n' > "$st/new-tests.txt"
  printf 'test/a-test.js\ntest/generators/index.js\n' > "$st/added.txt"
  : > "$st/tests.tsv"
  printf '%s\n' 'ℹ fail 2' '✖ failing tests:' '' 'test at test/generators/index.js:1:1' '✖ test/generators/index.js (72ms)' \
    '' 'test at test/old-test.js:1:1' '✖ test/old-test.js (9ms)' > "$out/entry.log"
  run python3 "$REPO/skills/framer-run/handback.py" summary "$root" "$st" "$out"
  [ "$status" -eq 1 ]
  [ "$output" = "Hand-back FAILED: test/old-test.js fails now and passed in recon's baseline, test/generators/index.js fails. .framer/handback/SUMMARY.md" ]
  run cat "$out/SUMMARY.md"
  has "Their tests: 1 fail now that passed in recon's baseline (test/old-test.js)"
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

@test "deps: a JS file's bare imports their package.json lacks are needed, at the harness's version, and builtins and their own deps aren't" {
  d="$BATS_TEST_TMPDIR/js"
  mkdir -p "$d/clone/test" "$d/tree/harness/e2e"
  printf '{"name": "shapes", "devDependencies": {"vitest": "^2.0.0"}}\n' > "$d/clone/package.json"
  printf '{"devDependencies": {"fast-check": "4.11.0", "vitest": "^2.0.0"}}\n' > "$d/tree/harness/package.json"
  # A layer's manifest that says * gives way to its lock's version.
  printf '{"devDependencies": {"@scope/pkg": "*"}}\n' > "$d/tree/harness/e2e/package.json"
  printf '{"packages": {"node_modules/@scope/pkg": {"version": "1.2.3"}}}\n' > "$d/tree/harness/e2e/package-lock.json"
  printf '%s\n' 'import { test } from "vitest";' 'import fc from "fast-check";' 'import { x } from "@scope/pkg/sub";' \
    'import fs from "node:fs";' 'import path from "path";' 'import { a } from "./helpers.js";' 'import s from "shapes";' \
    'import pad from "left-pad";' > "$d/clone/test/a.test.js"
  printf 'harness/unit/a.test.js\ttest/a.test.js\n' > "$d/moved.tsv"
  run python3 "$REPO/skills/framer-run/handback.py" deps "$d/clone" "$d/tree" "$d/moved.tsv"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'package.json\tfast-check@4.11.0\npackage.json\t@scope/pkg@1.2.3\npackage.json\tleft-pad\tno version for it in the harness'"'"'s package.json files or their locks')" ]
}

@test "depcheck: an agent edit that writes * or another version in place of the harness's isn't kept" {
  d="$BATS_TEST_TMPDIR/dc"
  mkdir -p "$d"
  printf '{\n  "devDependencies": {\n    "eslint": "^9.0.0"\n  }\n}\n' > "$d/before"
  printf '{\n  "devDependencies": {\n    "eslint": "^9.0.0",\n    "fast-check": "*"\n  }\n}\n' > "$d/star"
  printf '{\n  "devDependencies": {\n    "eslint": "^9.0.0",\n    "fast-check": "4.11.0"\n  }\n}\n' > "$d/pinned"
  run python3 "$REPO/skills/framer-run/handback.py" depcheck "$d/before" "$d/star" fast-check@4.11.0
  [ "$status" -eq 1 ]
  [ "$output" = "the agent didn't add fast-check at 4.11.0" ]
  run python3 "$REPO/skills/framer-run/handback.py" depcheck "$d/before" "$d/pinned" fast-check@4.11.0
  [ "$status" -eq 0 ]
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

# Smoke run py-smoke-2 (humanize): the SUT's install wrote
# humanize/_version.py, which git ignores, so the fresh clone had none and
# their own tests failed to import. The clone gets each such source file,
# and the commit never takes it.
@test "pytest: a source file the SUT's install generated and git ignores goes into the clone, never into the commit" {
  need_pytest
  d="$BATS_TEST_TMPDIR/gen"
  bash "$REPO/fixtures/build-handback.sh" pytest "$d" >/dev/null
  echo 'VERSION = "0+framer"' > "$d/work/sut/src/boxes/_gen.py"
  echo '/sut/src/boxes/_gen.py' >> "$d/work/.git/info/exclude"
  stub_claude "$BATS_TEST_TMPDIR/stub" add
  stub_uv "$BATS_TEST_TMPDIR/stub"
  PATH="$BATS_TEST_TMPDIR/stub:$PATH" FRAMER_HANDBACK_CLAUDE="$BATS_TEST_TMPDIR/stub/claude" \
    run bash "$HB" "$d/work"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -qx 'generated: src/boxes/_gen.py' "$d/work/.framer/handback/generated.txt"
  ! grep -q '_gen.py' "$d/work/.framer/handback/tests.patch"
}
