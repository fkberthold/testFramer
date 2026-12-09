#!/usr/bin/env bats
# Argument handling for setup_framer.sh: the SUT location is normalized to
# something git can clone, and a bad call never leaves a directory behind.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/setup_framer.sh"
  source "$ROOT/lib/args.sh"
  SANDBOX="$BATS_TEST_TMPDIR"
}

@test "no arguments prints usage and exits 2" {
  run "$SCRIPT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: setup_framer.sh"* ]]
}

@test "one argument prints usage and exits 2" {
  run "$SCRIPT" "$SANDBOX/work"
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: setup_framer.sh"* ]]
  [ ! -e "$SANDBOX/work" ]
}

@test "a non-empty target is refused and left unchanged" {
  mkdir -p "$SANDBOX/work"
  echo keep > "$SANDBOX/work/file"
  run "$SCRIPT" "$SANDBOX/work" github.com/owner/repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"isn't empty"* ]]
  [ "$(ls -A "$SANDBOX/work")" = "file" ]
  [ "$(cat "$SANDBOX/work/file")" = "keep" ]
}

@test "bare github.com/owner/repo becomes an https clone URL" {
  run normalize_sut github.com/owner/repo
  [ "$status" -eq 0 ]
  [ "$output" = "https://github.com/owner/repo.git" ]
}

@test "https URL without .git gets .git" {
  run normalize_sut https://github.com/owner/repo
  [ "$output" = "https://github.com/owner/repo.git" ]
}

@test "https URL with a trailing slash gets .git" {
  run normalize_sut https://github.com/owner/repo/
  [ "$output" = "https://github.com/owner/repo.git" ]
}

@test "https URL with .git is unchanged" {
  run normalize_sut https://github.com/owner/repo.git
  [ "$output" = "https://github.com/owner/repo.git" ]
}

@test "ssh URL is unchanged" {
  run normalize_sut git@github.com:owner/repo.git
  [ "$output" = "git@github.com:owner/repo.git" ]
}

@test "relative path to a local git repo becomes absolute" {
  git init -q "$SANDBOX/localsut"
  cd "$SANDBOX"
  run normalize_sut localsut
  [ "$status" -eq 0 ]
  [ "$output" = "$SANDBOX/localsut" ]
}

@test "local directory that isn't a git repo is refused" {
  mkdir -p "$SANDBOX/plain"
  run normalize_sut "$SANDBOX/plain"
  [ "$status" -eq 1 ]
}

@test "something that is neither a URL nor a path is refused" {
  run normalize_sut notaurl
  [ "$status" -eq 1 ]
}

@test "a bad SUT exits 1 and creates no target directory" {
  run "$SCRIPT" "$SANDBOX/work" notaurl
  [ "$status" -eq 1 ]
  [[ "$output" == *"can't use SUT"* ]]
  [ ! -e "$SANDBOX/work" ]
}

@test "a target under a directory named sut is refused before anything is created" {
  run "$SCRIPT" "$SANDBOX/sut/work" github.com/owner/repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"directory named sut"* ]]
  [ ! -e "$SANDBOX/sut" ]
}

@test "a target named sut is refused" {
  run target_outside_sut "$SANDBOX/sut"
  [ "$status" -eq 1 ]
}

@test "a relative target inside a sut directory is refused" {
  mkdir -p "$SANDBOX/sut"
  cd "$SANDBOX/sut"
  run target_outside_sut work
  [ "$status" -eq 1 ]
}

@test "a target reached through a link into a sut directory is refused" {
  mkdir -p "$SANDBOX/sut/real"
  ln -s "$SANDBOX/sut/real" "$SANDBOX/link"
  run target_outside_sut "$SANDBOX/link/work"
  [ "$status" -eq 1 ]
}

@test "names that only contain sut are fine" {
  run target_outside_sut "$SANDBOX/sut-x/my-sut/sutwork"
  [ "$status" -eq 0 ]
}
