#!/usr/bin/env bats
# sut-env.sh builds the environment the SUT's own tests expect, so recon
# fixes failures its setup causes. On procrastinate the migration tests read
# git tags from sut/ and met the rig's sut-import tag, and 46 errored (.88).

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  ENVSH="$REPO/skills/framer-recon/sut-env.sh"
  load "$REPO/tests/helpers.bash"
  make_fixture_sut
  git -C "$FIXTURE" tag 1.0.0 HEAD~1
  git -C "$FIXTURE" tag 1.1.0
  echo three > "$FIXTURE/src/new.txt"
  git -C "$FIXTURE" add . && git -C "$FIXTURE" commit -qm third
  W="$BATS_TEST_TMPDIR/work"
  # shellcheck source=/dev/null
  . "$REPO/lib/import.sh"
  import_sut "$W" "$FIXTURE" 2>/dev/null
  unset GIT_DIR GIT_WORK_TREE GIT_CONFIG_COUNT
}

@test "the import keeps the SUT's tags in .framer/sut-src" {
  run git -C "$W/.framer/sut-src" tag --list
  [ "$output" = $'1.0.0\n1.1.0' ]
}

@test "without sut-env, git in sut/ sees the rig's sut-import tag" {
  run git -C "$W/sut" tag --list
  [ "$output" = sut-import ]
}

@test "test.env lines are exported, with FRAMER_TREE set to the tree" {
  printf 'export PGHOST=127.0.0.1\nexport TOOLS="$FRAMER_TREE/.venv/bin"\n' > "$W/.framer/test.env"
  run bash -c '. "$1" "$2" && printf "%s|%s|%s" "$PGHOST" "$TOOLS" "${GIT_DIR:-unset}"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "127.0.0.1|$W/.venv/bin|unset" ]
}

@test "FRAMER_ROOT names the main checkout, from main and from a worktree, so test.env reaches main's venv" {
  printf 'export TOOLS="$FRAMER_ROOT/.venv/bin"\n' > "$W/.framer/test.env"
  run bash -c '. "$1" "$2" && printf "%s|%s" "$FRAMER_ROOT" "$TOOLS"' _ "$ENVSH" "$W"
  [ "$output" = "$W|$W/.venv/bin" ]
  git -C "$W" worktree add -q "$W/.framer/wt/b1" -b b1 2>/dev/null
  cp "$W/.framer/test.env" "$W/.framer/wt/b1/.framer/" 2>/dev/null || { mkdir -p "$W/.framer/wt/b1/.framer"; cp "$W/.framer/test.env" "$W/.framer/wt/b1/.framer/"; }
  run bash -c '. "$1" "$2" && printf "%s|%s|%s" "$FRAMER_TREE" "$FRAMER_ROOT" "$TOOLS"' _ "$ENVSH" "$W/.framer/wt/b1"
  [ "$output" = "$W/.framer/wt/b1|$W|$W/.venv/bin" ]
}

@test "no test.env is fine" {
  run bash -c '. "$1" "$2" && echo "$FRAMER_TREE"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "$W" ]
}

@test "--git: git in sut/ lists the SUT's tags only" {
  run bash -c '. "$1" "$2" --git && cd "$2/sut" && git tag --list' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = $'1.0.0\n1.1.0' ]
}

@test "--git: a diff from a tag uses the SUT's own paths" {
  run bash -c '. "$1" "$2" --git && cd "$2/sut" && git diff --name-only --diff-filter=A 1.1.0..HEAD -- src' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = src/new.txt ]
}

@test "--git: fetch --tags works when origin is out of reach" {
  git -C "$W/.framer/sut-src" remote set-url origin "file://$BATS_TEST_TMPDIR/gone"
  run bash -c '. "$1" "$2" --git && cd "$2/sut" && git fetch -q --tags && git tag --list' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = $'1.0.0\n1.1.0' ]
}

@test "--git: a reachable origin is left alone" {
  run bash -c '. "$1" "$2" --git && echo "${GIT_CONFIG_COUNT:-none}"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = none ]
}

@test "a failing test.env returns non-zero" {
  echo 'return 3' > "$W/.framer/test.env"
  run bash -c '. "$1" "$2"' _ "$ENVSH" "$W"
  [ "$status" -ne 0 ]
}

# testFramer-d72: a fail- pick of deselect lands in .framer/deselect.txt.
# The tests lane, the coverage lane and the mutation run all source this
# file, so one list reaches all three.
@test "deselect.txt: each id goes to pytest after the caller's options" {
  printf 'tests/a.py::test_one\n\ntests/b.py::test_two\n' > "$W/.framer/deselect.txt"
  run bash -c 'PYTEST_ADDOPTS=-q; . "$1" "$2" && printf "%s|%s" "$PYTEST_ADDOPTS" "$FRAMER_DESELECT"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "-q --deselect=tests/a.py::test_one --deselect=tests/b.py::test_two|$W/.framer/deselect.txt" ]
}

@test "deselect.txt: sourcing twice adds each id once" {
  echo tests/a.py::test_one > "$W/.framer/deselect.txt"
  run bash -c '. "$1" "$2" && . "$1" "$2" && echo "$PYTEST_ADDOPTS"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "--deselect=tests/a.py::test_one" ]
}

@test "deselect.txt: an empty or missing list changes nothing" {
  run bash -c '. "$1" "$2" && echo "${PYTEST_ADDOPTS-unset}|${FRAMER_DESELECT-unset}"' _ "$ENVSH" "$W"
  [ "$output" = "unset|unset" ]
  : > "$W/.framer/deselect.txt"
  run bash -c '. "$1" "$2" && echo "${PYTEST_ADDOPTS-unset}|${FRAMER_DESELECT-unset}"' _ "$ENVSH" "$W"
  [ "$output" = "unset|unset" ]
}

# testFramer-own.104: slow-tests.sh lists tests over the cap in slow.txt.
# They leave every later run the way deselect.txt's tests do.
@test "slow.txt: its ids are deselected too, and FRAMER_SLOW names it" {
  echo tests/a.py::test_one > "$W/.framer/deselect.txt"
  printf 'tests/big.py::test_build\n' > "$W/.framer/slow.txt"
  run bash -c '. "$1" "$2" && printf "%s|%s" "$PYTEST_ADDOPTS" "$FRAMER_SLOW"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "--deselect=tests/a.py::test_one --deselect=tests/big.py::test_build|$W/.framer/slow.txt" ]
}

@test "slow.txt: an id in both lists is passed once" {
  echo tests/a.py::test_one > "$W/.framer/deselect.txt"
  echo tests/a.py::test_one > "$W/.framer/slow.txt"
  run bash -c '. "$1" "$2" && echo "$PYTEST_ADDOPTS"' _ "$ENVSH" "$W"
  [ "$output" = "--deselect=tests/a.py::test_one" ]
}

@test "SLOW_TEST_SECONDS in run.env asks pytest for the tests over it" {
  printf 'SLOW_TEST_SECONDS=60\nSLOW_TEST_SECONDS=3\n' > "$W/.framer/run.env"
  run bash -c '. "$1" "$2" && . "$1" "$2" && echo "$PYTEST_ADDOPTS"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "--durations=0 --durations-min=3" ]
}

# testFramer-own.111: framer-recon-slow runs the slow tests by id, so it
# sources sut-env.sh with --slow. deselect.txt still applies.
@test "--slow leaves slow.txt's ids in, and deselect.txt's out" {
  echo tests/a.py::test_one > "$W/.framer/deselect.txt"
  printf 'tests/big.py::test_build\n' > "$W/.framer/slow.txt"
  run bash -c 'unset PYTEST_ADDOPTS; . "$1" "$2" --slow && printf "%s|%s" "$PYTEST_ADDOPTS" "${FRAMER_SLOW:-unset}"' _ "$ENVSH" "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "--deselect=tests/a.py::test_one|unset" ]
}

@test "--slow and --git work in either order" {
  printf 'tests/big.py::test_build\n' > "$W/.framer/slow.txt"
  run bash -c 'unset PYTEST_ADDOPTS; . "$1" "$2" --slow --git && printf "%s|%s" "${PYTEST_ADDOPTS:-none}" "$GIT_DIR"' _ "$ENVSH" "$W"
  [ "$output" = "none|$W/.framer/sut-src" ]
  run bash -c 'unset PYTEST_ADDOPTS; . "$1" "$2" --git --slow && printf "%s|%s" "${PYTEST_ADDOPTS:-none}" "$GIT_DIR"' _ "$ENVSH" "$W"
  [ "$output" = "none|$W/.framer/sut-src" ]
}
