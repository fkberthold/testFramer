#!/usr/bin/env bats
# framer pr (testFramer-6w8.17): the hand-back's PR goes from the host, with
# the user's gh login, only after a typed yes with the target named. A stub
# gh on PATH logs each call, and FRAMER_PR_GIT_BASE points git at local
# repos that stand in for github.com, so nothing touches the network.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FRAMER="$ROOT/framer"
  load helpers
  isolate_home
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export G="$BATS_TEST_TMPDIR/gh" GH_LOG="$BATS_TEST_TMPDIR/gh.log" GH_BODY="$BATS_TEST_TMPDIR/body.md"
  export FRAMER_PR_GIT_BASE="file://$G"
  BR=framer/tests-2026-12-10
  # Their repo, as github.com/example/boxes would hold it.
  up="$BATS_TEST_TMPDIR/up"
  git init -q -b main "$up"
  echo 'def area(w, h): return w * h' > "$up/boxes.py"
  git -C "$up" add . && git -C "$up" commit -qm "boxes"
  mkdir -p "$G/example"
  git clone -q --bare "$up" "$G/example/boxes.git"
  SHA=$(git -C "$up" rev-parse HEAD)
  # A working repo on this machine with a passing hand-back.
  W="$HOME/hostwork"
  mkdir -p "$W/.framer/handback"
  git clone -q "$up" "$BATS_TEST_TMPDIR/c"
  git -C "$BATS_TEST_TMPDIR/c" checkout -q -b "$BR"
  mkdir -p "$BATS_TEST_TMPDIR/c/tests"
  printf '# Source: README.md:3\ndef test_area():\n    assert True\n' > "$BATS_TEST_TMPDIR/c/tests/test_area.py"
  git -C "$BATS_TEST_TMPDIR/c" add . && git -C "$BATS_TEST_TMPDIR/c" commit -qm "Add 2 test files from a testFramer run"
  git -C "$BATS_TEST_TMPDIR/c" bundle create -q "$W/.framer/handback/tests.bundle" "$BR" "^$SHA"
  git -C "$BATS_TEST_TMPDIR/c" format-patch -1 --stdout "$BR" > "$W/.framer/handback/tests.patch"
  printf 'SUT_URL=https://github.com/example/boxes\nSUT_BRANCH=main\nSUT_COMMIT=%s\n' "$SHA" > "$W/.framer/sut.env"
  printf '# Coverage gain\n\nThe harness adds 4 lines, +20.0 points: 60.0%% before, 80.0%% after.\n' > "$W/.framer/gain.md"
  cat > "$W/.framer/handback/SUMMARY.md" <<'MD'
# Hand-back: passed

2 files moved into https://github.com/example/boxes on branch framer/tests-2026-12-10, one commit on abc.
PR: run `./framer pr ~/hostwork` on the host, from the rig's folder. It asks before it opens anything.

## Entry point

- Command: python3 -m pytest -q (.framer/conventions.md's Entry point, run from the repo root)
- Result: exit 0, 2 passed, 1 xfailed in 0.01s. Log: .framer/handback/entry.log
- New tests: all pass, 1 expected failure

## Files moved

- harness/unit/test_area.py -> tests/test_area.py
- harness/unit/test_bug.py -> tests/test_bug.py

## Dev dependencies

- Added to pyproject.toml: hypothesis==6.100.1

## Tests and their sources

| Test | Source |
|---|---|
| tests/test_area.py::test_area | README.md:3 |
| tests/test_bug.py::test_bug | https://github.com/example/boxes/issues/7 |

## Bugs pinned

- tests/test_bug.py::test_bug: real bug: boxes.py:1 drops the depth, expected per https://github.com/example/boxes/issues/7
MD
  # The stand-in gh: logs each call, forks into $G, and is the user tester.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/gh" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_LOG"
case "$1 $2" in
  "repo fork") [ -d "$G/tester/${3#*/}.git" ] || git clone -q --bare "$G/$3.git" "$G/tester/${3#*/}.git" ;;
  "api user") echo tester ;;
  "pr create")
    while [ $# -gt 0 ]; do [ "$1" = --body-file ] && cp "$2" "$GH_BODY"; shift; done
    echo "https://github.com/example/boxes/pull/1" ;;
esac
SH
  chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

has() { [[ $output == *"$1"* ]] || { echo "no \"$1\" in: $output"; return 1; }; }

@test "pr: usage names it" {
  run "$FRAMER"
  [ "$status" -eq 2 ]
  has "framer pr [--dry-run] <working dir>"
  run "$FRAMER" pr
  [ "$status" -eq 2 ]
}

@test "pr: yes forks their repo, pushes the bundle's branch to the fork and opens the PR from it" {
  run bash -c 'echo yes | "$1" pr "$2"' _ "$FRAMER" "$W"
  echo "$output"
  [ "$status" -eq 0 ]
  has "Open a PR to example/boxes from your fork? Type yes: "
  has "https://github.com/example/boxes/pull/1"
  [ "${#lines[@]}" -ge 1 ]
  run cat "$GH_LOG"
  [ "${lines[0]}" = "repo fork example/boxes --clone=false" ]
  [ "${lines[1]}" = "api user --jq .login" ]
  [[ ${lines[2]} == "pr create --repo example/boxes --head tester:$BR --base main --title Add 2 tests from a testFramer run, with 1 known bug pinned as expected failures --body-file "* ]]
  [ "${#lines[@]}" -eq 3 ]
  # The fork holds the branch, one commit on their tested commit.
  [ "$(git -C "$G/tester/boxes.git" rev-parse "$BR")" = "$(git -C "$BATS_TEST_TMPDIR/c" rev-parse "$BR")" ]
  [ "$(git -C "$G/tester/boxes.git" rev-parse "$BR~1")" = "$SHA" ]
}

@test "pr: the body carries the gain, the files, the bugs, each test's source and how it was checked" {
  echo yes | "$FRAMER" pr "$W"
  run cat "$GH_BODY"
  has "These tests came from a testFramer run on ${SHA:0:12}."
  has "The harness adds 4 lines, +20.0 points: 60.0% before, 80.0% after."
  has "- tests/test_area.py"
  has "- Added to pyproject.toml: hypothesis==6.100.1"
  has "## Bugs found"
  has "- tests/test_bug.py::test_bug: real bug: boxes.py:1 drops the depth"
  has "| tests/test_area.py::test_area | README.md:3 |"
  has "- Result: exit 0, 2 passed, 1 xfailed in 0.01s."
  ! grep -q 'Log: \|harness/\|\./framer pr' "$GH_BODY"
}

@test "pr: anything but yes opens nothing" {
  for ans in y YES no ''; do
    run bash -c 'printf "%s\n" "$3" | "$1" pr "$2"' _ "$FRAMER" "$W" "$ans"
    [ "$status" -eq 1 ]
    has "Type yes: framer: no PR opened."
  done
  [ ! -e "$GH_LOG" ]
  [ ! -e "$G/tester" ]
}

@test "pr: a FAILED hand-back is refused before any question, and so is a missing one" {
  sed -i '1s/.*/# FAILED: tests\/test_area.py::test_area fails/' "$W/.framer/handback/SUMMARY.md"
  run bash -c 'echo yes | "$1" pr "$2"' _ "$FRAMER" "$W"
  [ "$status" -eq 1 ]
  has "the hand-back says FAILED: tests/test_area.py::test_area fails. No PR from a failed hand-back."
  [[ $output != *"Type yes"* ]]
  [ ! -e "$GH_LOG" ]
  mv "$W/.framer/handback" "$W/.framer/handback.old"
  run "$FRAMER" pr "$W"
  [ "$status" -eq 1 ]
  has "no hand-back in $W yet"
}

@test "pr: a SUT that isn't on GitHub has no PR to open" {
  sed -i 's#^SUT_URL=.*#SUT_URL=.framer/suts/boxes#' "$W/.framer/sut.env"
  run "$FRAMER" pr "$W"
  [ "$status" -eq 1 ]
  has "isn't a GitHub repo, so there's no PR to open. The patch is .framer/handback/tests.patch"
  [ ! -e "$GH_LOG" ]
}

@test "pr: --dry-run prints every command and the body, asks nothing and runs no gh" {
  run "$FRAMER" pr --dry-run "$W" < /dev/null
  echo "$output"
  [ "$status" -eq 0 ]
  has "  gh repo fork example/boxes --clone=false"
  has "  gh api user --jq .login"
  has "fetch -q --depth=1 file://$G/example/boxes.git $SHA"
  has "push -q file://$G/YOUR-LOGIN/boxes.git $BR:$BR"
  has "  gh pr create --repo example/boxes --head YOUR-LOGIN:$BR --base main --title 'Add 2 tests from a testFramer run, with 1 known bug pinned as expected failures' --body-file "
  has "| tests/test_bug.py::test_bug | https://github.com/example/boxes/issues/7 |"
  [[ $output != *"Type yes"* ]]
  [ ! -e "$GH_LOG" ]
}

@test "pr: a working dir in the VM is read through the VM" {
  export FAKE_VM_HOME="$BATS_TEST_TMPDIR/vmhome"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  printf '#!/usr/bin/env bash\ncd "$FAKE_VM_HOME" && HOME="$FAKE_VM_HOME" exec bash -c "$1"\n' > "$FRAMER_VM_SSH"
  chmod +x "$FRAMER_VM_SSH"
  mkdir -p "$FAKE_VM_HOME/repos"
  mv "$W" "$FAKE_VM_HOME/repos/work"
  run "$FRAMER" pr --dry-run "$HOME/repos/work"
  echo "$output"
  [ "$status" -eq 0 ]
  has "framer: the hand-back's branch $BR, on example/boxes at ${SHA:0:12}"
  has "The harness adds 4 lines"
  run "$FRAMER" pr "$HOME/repos/nothing"
  [ "$status" -eq 1 ]
  has "isn't a working repo in the VM"
}

# ts-smoke-1: the hand-back finished before wrap wrote gain.md, and
# framer pr --dry-run stopped with exit 2 and said nothing.
@test "pr: a hand-back before wrap's gain.md still gives the body, with no gain line" {
  rm "$W/.framer/gain.md"
  echo yes | "$FRAMER" pr "$W"
  run cat "$GH_BODY"
  has "These tests came from a testFramer run on ${SHA:0:12}."
  has "- tests/test_area.py"
  ! grep -q 'The harness adds' "$GH_BODY"
}
