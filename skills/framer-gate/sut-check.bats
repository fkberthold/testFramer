#!/usr/bin/env bats
# sut-check.sh fails a bead whose branch adds, changes or deletes a path
# under sut/, against its merge base with main (testFramer-6w8.23). In smoke
# run cc-smoke-1 a component runner capability ran tests from sut/test/, 7
# of 8 new tests landed there, and every measure counted only the 1 under
# harness/. No bead changes sut/, a capability included, except under the
# SUT's own test paths in run.env's SUT_TEST_PATHS. The tests lane sets it
# only for a SUT whose tests must build with it, such as an sbt project.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SC="$REPO/skills/framer-gate/sut-check.sh"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  R="$BATS_TEST_TMPDIR/root"
  git init -q -b main "$R"
  mkdir -p "$R/sut/lib" "$R/sut/test" "$R/harness/component"
  echo 'module.exports = 1' > "$R/sut/lib/parse.js"
  echo 'old' > "$R/sut/README.md"
  echo 'test' > "$R/sut/test/parse-test.js"
  printf '#!/usr/bin/env bash\n' > "$R/harness/run"
  git -C "$R" add -A
  git -C "$R" commit -qm base
}

# A bead branch off main. Each argument is path=content to write, or -path
# to delete.
bead() {
  local id=$1 a
  shift
  git -C "$R" checkout -q -b "bead/$id" main
  for a in "$@"; do
    if [[ $a == -* ]]; then
      git -C "$R" rm -q "${a#-}"
    else
      mkdir -p "$(dirname "$R/${a%%=*}")"
      printf '%s\n' "${a#*=}" > "$R/${a%%=*}"
      git -C "$R" add "${a%%=*}"
    fi
  done
  git -C "$R" commit -qm "$id"
  git -C "$R" checkout -q main
}

has() { [[ $output == *"$1"* ]] || { echo "no \"$1\" in: $output"; return 1; }; }

@test "a bead with only harness/ files passes" {
  bead framer-component-parse 'harness/component/parse-test.js=test'
  run bash "$SC" "$R" framer-component-parse
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = "sut: pass, nothing under sut/" ]
}

@test "a capability whose tests land under sut/ fails, naming each path, and says where tests go" {
  bead framer-cap-component-runner \
    'harness/component/run=#!/usr/bin/env bash' \
    'sut/test/framer-po-test.js=test' \
    'sut/test/framer-mo-test.js=test'
  run bash "$SC" "$R" framer-cap-component-runner
  echo "$output"
  [ "$status" -eq 1 ]
  has "sut: added sut/test/framer-mo-test.js"
  has "sut: added sut/test/framer-po-test.js"
  [[ $output != *harness/component/run* ]]
  has 'fail, the branch changes 2 paths under sut/, and run.env names no SUT_TEST_PATHS.'
  has 'Tests go under harness/<layer>/'
  has 'python3 .claude/skills/framer-recon/conventions.py where "$ROOT" harness/<layer>/<file>'
}

@test "a changed or deleted SUT file fails too, each with how it changed" {
  bead framer-unit-parse \
    'harness/unit/parse-test.js=test' \
    'sut/lib/parse.js=module.exports = 2' \
    -sut/README.md
  run bash "$SC" "$R" framer-unit-parse
  echo "$output"
  [ "$status" -eq 1 ]
  has "sut: changed sut/lib/parse.js"
  has "sut: deleted sut/README.md"
  has 'changes 2 paths under sut/,'
}

@test "a move out of sut/ counts as the deletion it is" {
  bead framer-unit-move -sut/test/parse-test.js 'harness/unit/parse-test.js=test'
  run bash "$SC" "$R" framer-unit-move
  [ "$status" -eq 1 ]
  has "sut: deleted sut/test/parse-test.js"
  has 'changes 1 path under sut/,'
}

@test "past 40 paths it names the first 40 and counts the rest, so the rework note stays short" {
  local a=() i
  for i in $(seq 45); do a+=("sut/node_modules/m$i.js=x"); done
  bead framer-cap-deps "${a[@]}"
  run bash "$SC" "$R" framer-cap-deps
  [ "$status" -eq 1 ]
  [ "$(grep -c '^sut: added ' <<<"$output")" -eq 40 ]
  has "sut: and 5 more under sut/"
  has 'changes 45 paths under sut/,'
  [ "${#lines[@]}" -eq 42 ]
}

@test "a non-ASCII path is named as it is, unquoted" {
  bead framer-unit-po 'sut/test/fixtures/ünïcode.po=x'
  run bash "$SC" "$R" framer-unit-po
  [ "$status" -eq 1 ]
  has "sut: added sut/test/fixtures/ünïcode.po"
}

@test "a sut/ change on main after the branch point isn't the bead's" {
  bead framer-unit-parse 'harness/unit/parse-test.js=test'
  echo 'module.exports = 3' > "$R/sut/lib/parse.js"
  git -C "$R" commit -qam "main moves"
  run bash "$SC" "$R" framer-unit-parse
  [ "$status" -eq 0 ]
}

@test "a path that only starts with sut, such as sutils/, is outside sut/" {
  bead framer-unit-sutils 'sutils/x.js=1'
  run bash "$SC" "$R" framer-unit-sutils
  [ "$status" -eq 0 ]
}

# testFramer-own.235: on a Play SUT the api runner ran specs in-process
# with sbt, so they sat in sut/test/. The SUT's own build compiles them.
@test "SUT_TEST_PATHS: a path under one of its prefixes passes, and any other sut/ path still fails" {
  mkdir -p "$R/.framer"
  printf 'CHECK_STOP=60\n# tests lane\nSUT_TEST_PATHS='"'"'sut/test/scala/ sut/src/test'"'"'\n' > "$R/.framer/run.env"
  bead framer-api-specs 'sut/test/scala/framer/OrdersSpec.scala=x' 'sut/src/test/java/FooTest.java=x' 'harness/api/run=x'
  run bash "$SC" "$R" framer-api-specs
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = "sut: pass, 2 paths under SUT_TEST_PATHS, nothing else under sut/" ]
  # A prefix names a directory, so sut/src/tests/ isn't under sut/src/test.
  bead framer-api-more 'sut/test/scala/framer/MoreSpec.scala=x' 'sut/src/tests/x.java=x' 'sut/lib/parse.js=module.exports = 9'
  run bash "$SC" "$R" framer-api-more
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output != *MoreSpec* ]]
  has "sut: added sut/src/tests/x.java"
  has "sut: changed sut/lib/parse.js"
  has 'the branch changes 2 paths under sut/ outside SUT_TEST_PATHS (sut/test/scala/ sut/src/test/).'
  has 'Tests that build with the SUT go under those.'
}

@test "SUT_TEST_PATHS: unset or set empty later, as for a JS or Python SUT, no sut/ path passes" {
  mkdir -p "$R/.framer"
  printf 'SUT_TEST_PATHS="sut/test/"\nSUT_TEST_PATHS=\n' > "$R/.framer/run.env"
  bead framer-unit-parse 'sut/test/framer-parse-test.js=test'
  run bash "$SC" "$R" framer-unit-parse
  [ "$status" -eq 1 ]
  has "sut: added sut/test/framer-parse-test.js"
  has 'run.env names no SUT_TEST_PATHS'
  printf 'SUT_TEST_PATHS="sut/test/"\n' > "$R/.framer/run.env"
  run bash "$SC" "$R" framer-unit-parse
  [ "$status" -eq 0 ]
}

@test "SUT_TEST_PATHS: the tests lane's line keeps run.env sourceable, and the check reads it" {
  mkdir -p "$R/.framer"
  echo 'CHECK_STOP=60' > "$R/.framer/run.env"
  line=$(grep -E '^echo "SUT_TEST_PATHS=' "$REPO/agents/framer-recon-tests.md")
  [ -n "$line" ]
  ROOT="$R" bash -c "$line"
  # The gate and framer.sh source run.env, so a space in the value must be quoted.
  run bash -c '. "$1/.framer/run.env" && echo "$SUT_TEST_PATHS"' _ "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "sut/src/test/ sut/test/" ]
  bead framer-api-spec 'sut/test/OrdersSpec.scala=x'
  run bash "$SC" "$R" framer-api-spec
  [ "$status" -eq 0 ]
}

@test "no branch or a relative root can't run" {
  run bash "$SC" "$R" framer-unit-none
  [ "$status" -eq 2 ]
  [ "$output" = "sut: can't run, no branch bead/framer-unit-none" ]
  run bash "$SC" root framer-unit-none
  [ "$status" -eq 2 ]
  run bash "$SC" "$R"
  [ "$status" -eq 2 ]
}
