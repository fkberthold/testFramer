#!/usr/bin/env bats
# fixtures/build-lib.sh, build-cli.sh and build-ci.sh build three fixture
# SUTs as local git repos with a fixed history. Recon sorts a SUT into a
# shape first, and lib and cli cover the two shapes the web service fixture
# doesn't. ci plants test failures that only the SUT's CI setup explains. These tests stay fast: no package installs. Each fixture's
# check.sh runs its tests in devbox and shows its planted problems.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  OUT="$BATS_TEST_TMPDIR/sut"
}

build_script() { echo "$ROOT/fixtures/build-$1.sh"; }
source_dir() { echo "$ROOT/fixtures/sut-$1"; }

check_usage() {
  run "$(build_script "$1")"
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
}

check_refuses_full_target() {
  mkdir -p "$OUT"
  echo keep > "$OUT/file"
  run "$(build_script "$1")" "$OUT"
  [ "$status" -eq 1 ]
  [ "$(ls -A "$OUT")" = file ]
}

check_clean_main() {
  run "$(build_script "$1")" "$OUT"
  [ "$status" -eq 0 ]
  [ "$(git -C "$OUT" symbolic-ref --short HEAD)" = main ]
  [ -z "$(git -C "$OUT" status --porcelain)" ]
  # setup_framer.sh clones with --filter, which a local repo refuses without this.
  [ "$(git -C "$OUT" config uploadpack.allowFilter)" = true ]
}

check_history() {
  "$(build_script "$1")" "$OUT"
  steps=$(find "$(source_dir "$1")" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*' | wc -l)
  [ "$steps" -ge 4 ]
  [ "$(git -C "$OUT" rev-list --count HEAD)" -eq "$steps" ]
  first=$(git -C "$OUT" log --reverse --format=%aI | head -1)
  last=$(git -C "$OUT" log -1 --format=%aI)
  [[ $first < $last ]]
  # The doc/code disagreement comes from a second author with a reason.
  [ "$(git -C "$OUT" log --format=%ae | sort -u | wc -l)" -eq 2 ]
}

check_repeatable() {
  local build
  build=$(build_script "$1")
  "$build" "$OUT"
  want=$(git -C "$OUT" rev-parse HEAD)

  # A hostile caller: its own identity and dates in the environment, and a
  # global config that signs commits, runs failing hooks and renames main.
  hostile="$BATS_TEST_TMPDIR/hostile"
  mkdir -p "$hostile/hooks"
  printf '#!/bin/sh\nexit 1\n' > "$hostile/hooks/pre-commit"
  chmod +x "$hostile/hooks/pre-commit"
  printf '[user]\n\tname = other\n\temail = other@x\n[commit]\n\tgpgsign = true\n[core]\n\thooksPath = %s\n[init]\n\tdefaultBranch = trunk\n' \
    "$hostile/hooks" > "$hostile/gitconfig"
  GIT_CONFIG_GLOBAL="$hostile/gitconfig" \
    GIT_AUTHOR_NAME=other GIT_AUTHOR_EMAIL=other@x GIT_AUTHOR_DATE=2001-01-01T00:00:00Z \
    GIT_COMMITTER_NAME=other GIT_COMMITTER_EMAIL=other@x GIT_COMMITTER_DATE=2001-01-01T00:00:00Z \
    "$build" "$BATS_TEST_TMPDIR/again"
  [ "$(git -C "$BATS_TEST_TMPDIR/again" rev-parse HEAD)" = "$want" ]
}

# check_files <shape> <path>... : each path is tracked at head.
check_files() {
  local shape=$1 f
  shift
  "$(build_script "$shape")" "$OUT"
  for f in "$@"; do
    [ -n "$(git -C "$OUT" ls-files -- "$f")" ] || { echo "missing $f"; return 1; }
  done
  # Devbox config sits beside the SUT, never in it.
  [ -z "$(git -C "$OUT" ls-files -- devbox.json devbox.lock .devbox)" ]
}

check_no_leaks() {
  "$(build_script "$1")" "$OUT"
  [ -z "$(git -C "$OUT" ls-files | grep -E '(^|/)(COMMIT|tree)(/|$)')" ]
  run grep -rIil -e testframer -e planted -e answers -e fixture "$OUT" --exclude-dir=.git
  [ "$status" -eq 1 ]
  run git -C "$OUT" log --format=%B
  [[ ! $output =~ [Tt]est[Ff]ramer|[Pp]lanted|[Ff]ixture|[Aa]nswers ]]
}

check_warnings() {
  head -1 "$ROOT/fixtures/ANSWERS-$1.md" | grep -q 'Rig agents must never read this file'
  sed -n 2p "$(source_dir "$1")/check.sh" | grep -q 'Rig agents must never read this file'
}

# check_devbox <shape> <package>: the config check.sh puts beside sut/.
check_devbox() {
  local dir
  dir="$(source_dir "$1")/devbox"
  [ -f "$dir/devbox.lock" ]
  jq -e --arg p "$2" '.packages | index($p)' "$dir/devbox.json" >/dev/null
}

check_setup_accepts() {
  load helpers
  isolate_home
  "$(build_script "$1")" "$OUT"
  run "$ROOT/setup_framer.sh" "$BATS_TEST_TMPDIR/work" "$OUT"
  [ "$status" -eq 0 ]
  [[ $output != *warning* ]]
  [ -f "$BATS_TEST_TMPDIR/work/sut/README.md" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/work/.framer/sut-src" rev-list --count HEAD)" -eq "$(git -C "$OUT" rev-list --count HEAD)" ]
}

@test "lib: no argument prints usage and exits 2" { check_usage lib; }
@test "cli: no argument prints usage and exits 2" { check_usage cli; }

@test "lib: a target that isn't empty is refused and left alone" { check_refuses_full_target lib; }
@test "cli: a target that isn't empty is refused and left alone" { check_refuses_full_target cli; }

@test "lib: builds a repo on main with a clean tree" { check_clean_main lib; }
@test "cli: builds a repo on main with a clean tree" { check_clean_main cli; }

@test "lib: one commit per step, oldest first, two authors" { check_history lib; }
@test "cli: one commit per step, oldest first, two authors" { check_history cli; }

@test "lib: another clock, identity and git config give the same commits" { check_repeatable lib; }
@test "cli: another clock, identity and git config give the same commits" { check_repeatable cli; }

@test "lib: the repo looks like a small TypeScript library" {
  check_files lib README.md package.json package-lock.json tsconfig.json .gitignore src/index.ts test
}
@test "cli: the repo looks like a small Go command" {
  check_files cli README.md go.mod main.go .gitignore testdata
  [ -z "$(git -C "$OUT" ls-files -- go.sum)" ]
}

@test "lib: nothing from the build source leaks into the repo" { check_no_leaks lib; }
@test "cli: nothing from the build source leaks into the repo" { check_no_leaks cli; }

@test "lib: ANSWERS-lib.md and check.sh open with the warning to rig agents" { check_warnings lib; }
@test "cli: ANSWERS-cli.md and check.sh open with the warning to rig agents" { check_warnings cli; }

@test "lib: devbox config for the SUT names Node" { check_devbox lib nodejs@24; }
@test "cli: devbox config for the SUT names Go" { check_devbox cli go@1.26; }

@test "lib: setup_framer.sh accepts the built repo with its history" { check_setup_accepts lib; }
@test "cli: setup_framer.sh accepts the built repo with its history" { check_setup_accepts cli; }

# testFramer-d72: a Python library with one test that needs a package only
# its CI installs, and one that needs a CI secret.
@test "ci: no argument prints usage and exits 2" { check_usage ci; }
@test "ci: a target that isn't empty is refused and left alone" { check_refuses_full_target ci; }
@test "ci: builds a repo on main with a clean tree" { check_clean_main ci; }
@test "ci: one commit per step, oldest first, two authors" { check_history ci; }
@test "ci: another clock, identity and git config give the same commits" { check_repeatable ci; }
@test "ci: the repo looks like a small Python library with a CI workflow" {
  check_files ci README.md pyproject.toml .gitignore tally/count.py tests .github/workflows/ci.yml
  git -C "$OUT" show HEAD:.github/workflows/ci.yml | grep -q 'pip install -e .\[test\] tomli-w'
  ! git -C "$OUT" show HEAD:pyproject.toml | grep -q tomli
}
# testFramer-own.104: a command the tests run as a subprocess, and one slow test.
@test "ci: a tally command, tests that run it as a subprocess, and a slow test" {
  check_files ci tally/__main__.py tests/test_cli.py tests/test_corpus.py
  git -C "$OUT" show HEAD:pyproject.toml | grep -qx 'tally = "tally.__main__:main"'
  git -C "$OUT" show HEAD:tests/test_cli.py | grep -q 'subprocess.run(\["tally"'
  git -C "$OUT" show HEAD:tests/test_corpus.py | grep -q 'time.sleep(5)'
  # testFramer-own.111: it fails at its end until the rig adds lz4.
  git -C "$OUT" show HEAD:tests/test_corpus.py | grep -q '\["lz4", "-q"'
}
@test "ci: nothing from the build source leaks into the repo" { check_no_leaks ci; }
@test "ci: ANSWERS-ci.md and check.sh open with the warning to rig agents" { check_warnings ci; }
@test "ci: devbox config for the SUT names Python" { check_devbox ci python@3.13; }
@test "ci: setup_framer.sh accepts the built repo with its history" { check_setup_accepts ci; }
