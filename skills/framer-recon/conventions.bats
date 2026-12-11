#!/usr/bin/env bats
# .framer/conventions.md says how the SUT's own tests are written and maps
# each harness/ directory to the SUT's own test directory (testFramer-6w8.13).
# The tests lane writes it, workers read it, and the gate's conv-check and the
# hand-back move files by its Map. conventions.py is the one parser.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  CV="$REPO/skills/framer-recon/conventions.py"
  R="$BATS_TEST_TMPDIR/root"
  mkdir -p "$R/.framer"
  F="$R/.framer/conventions.md"
  cat > "$F" <<'MD'
# Conventions: a header the template keeps.
STATUS: done
UPDATED: 14:05
Framework: pytest 9.0.2
Roots: tests/
Test glob: test_*.py
Naming: test_<module>.py files, test_<behavior> functions
Helpers: fixtures in tests/conftest.py
Assertions: plain assert, pytest.raises with match
Markers: slow (pyproject.toml [tool.pytest.ini_options])
Lint: scripts/lint {files} (Makefile:4, ran exit 0)
Format: none
Entry point: python -m pytest -q (Makefile:7, run 1 exit 0)
Narrow: python -m pytest -q {files} (ran exit 0 on tests/test_area.py)
CI: make test (.github/workflows/ci.yml:20)
Map:
harness/unit/ -> tests/unit/
harness/component/ -> tests/
harness/support/ -> tests/helpers/
Skip: harness/unit/conftest.py
---
Evidence: tests/conftest.py:3 defines the box fixture.
Lint: a line below the rule is evidence, never a key.
MD
}

# Replace the line starting with $1 in the conventions file with $2.
swap() {
  local tmp="$F.tmp"
  awk -v k="$1" -v v="$2" 'index($0, k) == 1 && !d { if (v != "") print v; d = 1; next } { print }' "$F" > "$tmp"
  mv "$tmp" "$F"
}

pick() {
  cat >> "$R/.framer/picks.md" <<MD

## $1
Options: $2
Rec: $2 [claude]
Pick: $3
MD
}

@test "check: a full file prints nothing and exits 0" {
  run python3 "$CV" check "$F"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check: names a missing key, a duplicate, an unknown key and a bad status, by line" {
  swap "Helpers:" ""
  swap "Format:" $'Format: none\nFormat: none'
  swap "Markers:" $'Markers: none\nFixtures: conftest'
  swap "STATUS:" "STATUS: finished"
  run python3 "$CV" check "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"conventions.md:2: STATUS is finished, not pending, running, done or failed"* ]]
  [[ $output == *"conventions.md:1: no Helpers: line"* ]]
  [[ $output == *"conventions.md:13: Format: twice, first on line 12"* ]]
  [[ $output == *"conventions.md:10: unknown key Fixtures:"* ]]
}

@test "check: a command without {files}, and Map lines that leave sut/ or harness/" {
  swap "Lint:" "Lint: scripts/lint"
  swap "harness/unit/" "harness/unit/ -> ../tests/"
  swap "harness/component/" "tests/ -> tests/"
  swap "harness/support/" "harness/support/ -> /abs/helpers/"
  run python3 "$CV" check "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"conventions.md:11: Lint: has no {files} and isn't none"* ]]
  [[ $output == *"conventions.md:17: Map target ../tests/ leaves sut/"* ]]
  [[ $output == *"conventions.md:18: Map source tests/ isn't under harness/"* ]]
  [[ $output == *"conventions.md:19: Map target /abs/helpers/ leaves sut/"* ]]
}

@test "check: a done file needs a harness/support/ line and a layer line" {
  swap "harness/support/" ""
  run python3 "$CV" check "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"conventions.md:16: Map has no harness/support/ line"* ]]
  swap "harness/unit/" ""
  swap "harness/component/" ""
  run python3 "$CV" check "$F"
  [[ $output == *"conventions.md:16: Map has no harness/<layer>/ line"* ]]
}

@test "check: a running file may lack keys, but what it has must parse" {
  swap "STATUS:" "STATUS: running"
  swap "Helpers:" ""
  run python3 "$CV" check "$F"
  [ "$status" -eq 0 ]
  swap "Narrow:" "Narrow: pytest"
  run python3 "$CV" check "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"Narrow: has no {files}"* ]]
}

@test "check: the shipped template parses, and says it's pending" {
  run python3 "$CV" check "$REPO/templates/framer/conventions.md"
  [ "$status" -eq 1 ]
  [ "$output" = "$REPO/templates/framer/conventions.md:28: STATUS is pending, so the tests lane hasn't written it yet" ]
}

@test "get: prints a value without its note, and exits 1 for a key the file lacks" {
  run python3 "$CV" get "$R" "Entry point"
  [ "$status" -eq 0 ]
  [ "$output" = "python -m pytest -q" ]
  run python3 "$CV" get "$R" Lint
  [ "$output" = "scripts/lint {files}" ]
  run python3 "$CV" get "$R" Framework
  [ "$output" = "pytest 9.0.2" ]
  swap "Helpers:" ""
  run python3 "$CV" get "$R" Helpers
  [ "$status" -eq 1 ]
  [[ $output == *"no Helpers: line"* ]]
}

@test "get: a file that isn't there exits 2" {
  rm "$F"
  run python3 "$CV" get "$R" Lint
  [ "$status" -eq 2 ]
  [[ $output == *"no .framer/conventions.md"* ]]
}

@test "where: the longest Map prefix wins, sut/ paths are home already, rig files stay" {
  swap "harness/unit/" $'harness/unit/ -> tests/unit/\nharness/unit/sub/ -> tests/deep/'
  run python3 "$CV" where "$R" harness/unit/test_a.py harness/unit/sub/test_b.py harness/component/x/test_c.py \
    harness/support/orders/factory.py sut/tests/test_d.py harness/unit/run harness/support/orders/env.sh \
    harness/unit/conftest.py harness/README.md
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "harness/unit/test_a.py -> tests/unit/test_a.py" ]
  [ "${lines[1]}" = "harness/unit/sub/test_b.py -> tests/deep/test_b.py" ]
  [ "${lines[2]}" = "harness/component/x/test_c.py -> tests/x/test_c.py" ]
  [ "${lines[3]}" = "harness/support/orders/factory.py -> tests/helpers/orders/factory.py" ]
  [ "${lines[4]}" = "sut/tests/test_d.py -> tests/test_d.py" ]
  [ "${lines[5]}" = "harness/unit/run stays: harness plumbing" ]
  [ "${lines[6]}" = "harness/support/orders/env.sh stays: harness plumbing" ]
  [ "${lines[7]}" = "harness/unit/conftest.py stays: Skip names it" ]
  [ "${lines[8]}" = "harness/README.md stays: harness plumbing" ]
}

@test "where: a path no Map line covers prints unmapped and exits 1" {
  run python3 "$CV" where "$R" harness/e2e/test_flow.py harness/unit/test_a.py
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "harness/e2e/test_flow.py unmapped: no Map line covers harness/e2e/" ]
  [ "${lines[1]}" = "harness/unit/test_a.py -> tests/unit/test_a.py" ]
}

@test "where: a filled home- pick overrides its Map line, an open one doesn't" {
  pick home-unit tests/unit/ "tests/fast [frank]"
  pick home-e2e tests/e2e/ "tests/e2e/ [default]"
  pick home-support tests/helpers/ ""
  run python3 "$CV" where "$R" harness/unit/test_a.py harness/e2e/test_flow.py harness/support/f.py
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "harness/unit/test_a.py -> tests/fast/test_a.py" ]
  [ "${lines[1]}" = "harness/e2e/test_flow.py -> tests/e2e/test_flow.py" ]
  [ "${lines[2]}" = "harness/support/f.py -> tests/helpers/f.py" ]
}

@test "where: a pick that leaves sut/ is ignored, with a note" {
  pick home-unit tests/unit/ "../elsewhere/ [frank]"
  run python3 "$CV" where "$R" harness/unit/test_a.py
  [ "$status" -eq 0 ]
  [[ $output == *"harness/unit/test_a.py -> tests/unit/test_a.py"* ]]
  [[ $output == *"note: pick home-unit ../elsewhere/ leaves sut/, so the Map line stands"* ]]
}

@test "where: a Map target of ./ is the SUT's root" {
  swap "harness/component/" "harness/component/ -> ./"
  run python3 "$CV" where "$R" harness/component/test_c.py
  [ "$output" = "harness/component/test_c.py -> test_c.py" ]
}

@test "show: prints the keys and the Map as the picks leave it, and --json for a script" {
  pick home-unit tests/unit/ "tests/fast/ [frank]"
  run python3 "$CV" show "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"Framework: pytest 9.0.2"* ]]
  [[ $output == *"harness/unit/ -> tests/fast/ (pick home-unit)"* ]]
  [[ $output == *"harness/component/ -> tests/"* ]]
  run python3 "$CV" show "$R" --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '.keys["Entry point"].value' <<<"$output")" = "python -m pytest -q" ]
  [ "$(jq -r '.keys["Entry point"].note' <<<"$output")" = "Makefile:7, run 1 exit 0" ]
  [ "$(jq -r '.map[] | select(.from == "harness/unit/") | "\(.to) \(.by)"' <<<"$output")" = "tests/fast/ pick home-unit" ]
  [ "$(jq -r '.map[] | select(.from == "harness/support/") | "\(.to) \(.by)"' <<<"$output")" = "tests/helpers/ conventions.md:19" ]
  [ "$(jq -r '.skip | join(",")' <<<"$output")" = "harness/unit/conftest.py" ]
  [ "$(jq -r .status <<<"$output")" = "done" ]
}

@test "the tests lane's example passes check, and the lane checks what it writes" {
  awk '/^## Conventions/ { on = 1 } on && /^```$/ { if (inb) exit; inb = 1; next } inb' \
    "$REPO/agents/framer-recon-tests.md" > "$F"
  grep -q '^Map:$' "$F"
  run python3 "$CV" check "$F"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q 'conventions.py" check "$ROOT/.framer/conventions.md"' "$REPO/agents/framer-recon-tests.md"
  grep -q '^DEFAULT: home-<layer>:' "$REPO/agents/framer-recon-tests.md"
  grep -qF '.framer/conventions.md' "$REPO/skills/framer-recon/SKILL.md"
}
