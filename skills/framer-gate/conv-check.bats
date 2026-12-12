#!/usr/bin/env bats
# conv-check.sh lays a bead's files at the paths .framer/conventions.md maps
# them to, in a scratch copy of sut/, then runs the SUT's own linter and its
# runner on them there (testFramer-6w8.15). People will want the tests merged
# into their repo, so a test that only passes from harness/ goes back for
# rework. Two fixture styles: pytest with a conftest fixture, and node --test
# with a shared helper imported by relative path.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  CC="$REPO/skills/framer-gate/conv-check.sh"
  CV="$REPO/skills/framer-recon/conventions.py"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  R="$BATS_TEST_TMPDIR/root"
}

build() {
  bash "$REPO/fixtures/build-conv.sh" "$1" "$R" >/dev/null
}

need_pytest() { python3 -c 'import pytest' 2>/dev/null || skip "no pytest for python3"; }
need_node() { command -v node >/dev/null || skip "no node"; }

# A bead branch off main holding the files given as path=content pairs.
bead() {
  local id=$1 pair
  shift
  git -C "$R" checkout -q -b "bead/$id" main
  for pair in "$@"; do
    mkdir -p "$(dirname "$R/${pair%%=*}")"
    printf '%s\n' "${pair#*=}" > "$R/${pair%%=*}"
    git -C "$R" add "${pair%%=*}"
  done
  git -C "$R" commit -qm "$id"
  git -C "$R" checkout -q main
}

swap() {
  awk -v k="$1" -v v="$2" 'index($0, k) == 1 && !d { if (v != "") print v; d = 1; next } { print }' \
    "$R/.framer/conventions.md" > "$R/conv.tmp"
  mv "$R/conv.tmp" "$R/.framer/conventions.md"
}

has() { [[ $output == *"$1"* ]] || { echo "no \"$1\" in: $output"; return 1; }; }

@test "pytest: a test in their style passes their linter and their runner, with their conftest fixture" {
  need_pytest
  build pytest
  run bash "$CC" "$R" pytest-good
  echo "$output"
  [ "$status" -eq 0 ]
  has "bead: harness/unit/test_volume.py -> tests/test_volume.py"
  has "conv: lint ok: python3 scripts/lint.py tests/test_volume.py"
  has "conv: format ok"
  has "conv: run ok: python3 -m pytest -q tests/test_volume.py"
  has "1 passed"
  [ "${lines[-1]}" = "conv: pass" ]
}

@test "pytest: the run leaves no scratch copy and no change under the root" {
  need_pytest
  build pytest
  run bash "$CC" "$R" pytest-good
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$R" status --porcelain)" ]
  [ -z "$(find "$R/.framer/logs" -maxdepth 1 -name 'conv-*.*' -type d)" ]
  [ -s "$R/.framer/logs/conv/pytest-good.run.log" ]
}

@test "pytest: a lint finding fails the bead, with the linter's own line" {
  need_pytest
  build pytest
  bead loud 'harness/unit/test_loud.py=from boxes import area


def test_loud(box):
    print(box)
    assert area(2, 3) == 6'
  run bash "$CC" "$R" loud
  [ "$status" -eq 1 ]
  has "conv: lint fail exit 1: python3 scripts/lint.py tests/test_loud.py"
  has "tests/test_loud.py:5: print call"
  has "conv: run ok"
  [ "${lines[-1]}" = "conv: fail lint" ]
}

@test "pytest: a test that fails at its new home fails the bead, with the runner's output" {
  need_pytest
  build pytest
  bead wrong 'harness/unit/test_wrong.py=from boxes import volume


def test_wrong(box):
    assert volume(*box) == 25'
  run bash "$CC" "$R" wrong
  [ "$status" -eq 1 ]
  has "conv: run fail exit 1: python3 -m pytest -q tests/test_wrong.py"
  has "assert 24 == 25"
  [ "${lines[-1]}" = "conv: fail run" ]
}

@test "pytest: a file whose home is one of their files, or another harness file's, collides" {
  need_pytest
  build pytest
  bead clash 'harness/unit/test_area.py=def test_x():
    assert True' 'harness/support/test_area_more.py=def test_y():
    assert True'
  run bash "$CC" "$R" clash
  [ "$status" -eq 1 ]
  has "collides: harness/unit/test_area.py -> tests/test_area.py, one of their files"
  has "collides: harness/support/test_area_more.py -> tests/test_area_more.py, also harness/unit/test_area_more.py"
  [[ ${lines[-1]} == "conv: fail collides"* ]]
}

@test "pytest: no Narrow line falls back to the framework's form" {
  need_pytest
  build pytest
  swap "Narrow:" ""
  run bash "$CC" "$R" pytest-good
  [ "$status" -eq 0 ]
  has "conv: run ok: python3 -m pytest tests/test_volume.py"
}

@test "can't run: no conventions file, a file still running, an unknown narrowing, or no branch" {
  build pytest
  run bash "$CC" "$R" nobranch
  [ "$status" -eq 2 ]
  has "conv: can't run, no branch bead/nobranch"
  swap "Narrow:" "Narrow: unknown"
  swap "Framework:" "Framework: tap 16"
  run bash "$CC" "$R" pytest-good
  [ "$status" -eq 2 ]
  has "conv: lint ok"
  has "conv: run can't: no Narrow command, and tap has no known form"
  [ "${lines[-1]}" = "conv: can't run, no way to run only the new files" ]
  swap "STATUS:" "STATUS: running"
  run bash "$CC" "$R" pytest-good
  [ "$status" -eq 2 ]
  [ "$output" = "conv: can't run, .framer/conventions.md says STATUS: running" ]
  rm "$R/.framer/conventions.md"
  run bash "$CC" "$R" pytest-good
  [ "$status" -eq 2 ]
  [ "$output" = "conv: can't run, no .framer/conventions.md" ]
}

@test "a bead of harness plumbing only has nothing to check, and an unmapped one can't run" {
  build pytest
  bead plumb 'harness/support/boxes/env.sh=export BOX=1'
  run bash "$CC" "$R" plumb
  [ "$status" -eq 0 ]
  has "stays: harness/support/boxes/env.sh (harness plumbing)"
  [ "${lines[-1]}" = "conv: pass, nothing to check, every file stays in harness/" ]
  bead flow 'harness/e2e/test_flow.py=def test_flow():
    assert True'
  run bash "$CC" "$R" flow
  [ "$status" -eq 2 ]
  has "unmapped: harness/e2e/test_flow.py (no Map line covers harness/e2e/)"
  [ "${lines[-1]}" = "conv: can't run, no file at a mapped path" ]
}

@test "a lint command with no {files} gets the files at its end, and a failing step's log is kept" {
  need_pytest
  build pytest
  swap "Lint:" "Lint: python3 scripts/lint.py"
  bead loud2 'harness/unit/test_loud2.py=def test_loud2():
    print(1)
    assert True'
  run bash "$CC" "$R" loud2
  [ "$status" -eq 1 ]
  has "conv: lint fail exit 1: python3 scripts/lint.py tests/test_loud2.py"
  grep -q 'print call' "$R/.framer/logs/conv/loud2.lint.log"
}

@test "node: relative imports into sut/ and the harness are rewritten for the new home, and the test runs there" {
  need_node
  build node
  run bash "$CC" "$R" node-good
  echo "$output"
  [ "$status" -eq 0 ]
  has "bead: harness/unit/perimeter.test.js -> test/perimeter.test.js"
  has "conv: lint ok: node scripts/lint.mjs test/perimeter.test.js"
  has "conv: format skip, none"
  has "conv: run ok: node --test test/perimeter.test.js"
  [ "${lines[-1]}" = "conv: pass" ]
}

# Smoke run cc-smoke-2 (2026-12-11): a generators capability imports
# fast-check, a harness package the SUT's package.json lacks, so the check
# at its home failed. The hand-back adds it as a dev dependency, so the
# check loads the harness's packages as harness/run does (js-deps.sh).
@test "node: a test importing a harness-only package runs at its home, through the harness's deps" {
  need_node
  build node
  printf '{"name": "harness", "private": true, "devDependencies": {"fakeprop": "1.0.0"}}\n' > "$R/harness/package.json"
  git -C "$R" add harness/package.json && git -C "$R" commit -qm "harness deps"
  bead node-dep "harness/unit/prop.test.js=import { test } from \"node:test\";
import assert from \"node:assert/strict\";
import { twice } from \"fakeprop\";
test(\"twice doubles\", () => { assert.equal(twice(2), 4); });"
  # An npm stand-in that installs fakeprop from nowhere, so no network.
  printf '#!/usr/bin/env bash\nwhile [[ $1 != --prefix ]]; do shift; done\nd=$2/node_modules/fakeprop; mkdir -p "$d"\nprintf %%s "{\\"name\\": \\"fakeprop\\", \\"type\\": \\"module\\", \\"main\\": \\"index.js\\"}" > "$d/package.json"\necho "export const twice = (x) => 2 * x;" > "$d/index.js"\n' > "$BATS_TEST_TMPDIR/npm-stub"
  chmod +x "$BATS_TEST_TMPDIR/npm-stub"
  FRAMER_NPM="$BATS_TEST_TMPDIR/npm-stub" CONV_DEVBOX=0 run bash "$CC" "$R" node-dep
  echo "$output"
  has "conv: run ok: node --test test/prop.test.js"
  [ "${lines[-1]}" = "conv: pass" ]
}

@test "node: lay writes the moved file with imports from its new place" {
  need_node
  build node
  T="$BATS_TEST_TMPDIR/tree"
  mkdir -p "$T"
  git -C "$R" archive bead/node-good -- sut harness | tar -x -C "$T"
  run python3 "$CV" lay "$R" "$T" --bead harness/unit/perimeter.test.js
  [ "$status" -eq 0 ]
  has "bead: harness/unit/perimeter.test.js -> test/perimeter.test.js"
  grep -qF 'import { perimeter } from "../src/shapes.js";' "$T/sut/test/perimeter.test.js"
  grep -qF 'import { square } from "./helpers.js";' "$T/sut/test/perimeter.test.js"
  grep -qF 'import { rect } from "./support/fixtures/rects.js";' "$T/sut/test/perimeter.test.js"
  grep -qF 'export function rect' "$T/sut/test/support/fixtures/rects.js"
}

@test "node: lay rewrites an import through FRAMER_SUT to a relative one" {
  build node
  T="$BATS_TEST_TMPDIR/tree"
  mkdir -p "$T/harness/unit"
  git -C "$R" archive main -- sut | tar -x -C "$T"
  # shellcheck disable=SC2016
  printf '%s\n' 'const { area } = await import(process.env.FRAMER_SUT + "/src/shapes.js");' \
    'const h = await import(`${process.env.FRAMER_SUT}/test/helpers.js`);' > "$T/harness/unit/env.test.js"
  run python3 "$CV" lay "$R" "$T" --bead harness/unit/env.test.js
  [ "$status" -eq 0 ]
  grep -qF 'const { area } = await import("../src/shapes.js");' "$T/sut/test/env.test.js"
  grep -qF 'const h = await import("./helpers.js");' "$T/sut/test/env.test.js"
}

@test "node: a lint finding in the moved file fails the bead" {
  need_node
  build node
  bead sloppy "harness/unit/area.test.js=import { test } from 'node:test';
test('x', () => {});"
  run bash "$CC" "$R" sloppy
  [ "$status" -eq 1 ]
  has "test/area.test.js:1: single quotes"
  [ "${lines[-1]}" = "conv: fail lint" ]
}

# java-smoke-1 (commons-cli): the tests lane's Narrow line was
# mvn test -Dtest={files,}, and fill gave Maven paths it read as lifecycle
# phases. conv-check and handback fill the same way.
@test "fill: {files,} joins with commas, -Dtest= takes class names, {classes} gives them, and a plain {files} is unchanged" {
  for f in "$BATS_TEST_DIRNAME/conv-check.sh" "$BATS_TEST_DIRNAME/../framer-run/handback.sh"; do
    run bash -c 'source <(sed -n "/^fill() {/,/^}/p" "$1"); fill "mvn test -Dtest={files,} -q" src/test/java/a/BTest.java src/test/java/a/CTest.java; fill "pytest -q {files}" "t/a b.py" t/c.py; fill "npx vitest run" a.test.ts; fill "run {files,} {classes,}" x/A.kt x/B.kt; fill "mvn -q checkstyle:check -Dcheckstyle.includes={files} -Dx.y={files}" a/B.java a/C.java' x "$f"
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "mvn test -Dtest=BTest,CTest -q" ]
    [ "${lines[1]}" = 'pytest -q t/a\ b.py t/c.py' ]
    [ "${lines[2]}" = "npx vitest run a.test.ts" ]
    [ "${lines[3]}" = "run x/A.kt,x/B.kt A,B" ]
    # Any other -Dname={files} is one property: java-smoke-2's checkstyle line.
    [ "${lines[4]}" = "mvn -q checkstyle:check -Dcheckstyle.includes=a/B.java,a/C.java -Dx.y=a/B.java,a/C.java" ]
  done
}

# java-smoke-2 (2026-12-12): checkstyle got a harness layer's pom.xml, laid
# at its home with the tests, and the lint step failed every such bead.
@test "lint and format take the bead's source files only, never a build or data file laid beside them" {
  need_pytest
  build pytest
  bead data 'harness/unit/test_data.py=def test_data():
    assert True' 'harness/unit/settings.json={"note": "print(1) is data"}'
  run bash "$CC" "$R" data
  echo "$output"
  [ "$status" -eq 0 ]
  printf '%s\n' "${lines[@]}" | grep -qx 'conv: lint ok: python3 scripts/lint.py tests/test_data.py'
  printf '%s\n' "${lines[@]}" | grep -q '^conv: format ok: .*tests/test_data.py$'
  [ "${lines[-1]}" = "conv: pass" ]
}
