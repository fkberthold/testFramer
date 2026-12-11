#!/usr/bin/env bats
# Setup puts the SUT's GitHub issues and PRs in .framer/history/github.json
# (testFramer-6w8.9). On the host, setup fetches them itself. For the VM,
# framer fetches them on the host with the user's gh login and copies only
# the JSON in, so gh never runs in the VM and no token goes there. A stub gh
# stands in for GitHub, and a local directory for the VM.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FRAMER="$ROOT/framer"
  load helpers
  isolate_home
  unset FRAMER_SKIP_HISTORY
  make_fixture_sut
  git -C "$FIXTURE" remote add origin https://github.com/o/r.git
  export FRAMER_GH="$ROOT/tests/fixtures/gh-stub/gh" GH_STUB_LOG="$BATS_TEST_TMPDIR/gh.log"
  export FAKE_VM_HOME="$BATS_TEST_TMPDIR/vmhome"
  mkdir -p "$FAKE_VM_HOME"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  cat > "$FRAMER_VM_SSH" <<'SH'
#!/usr/bin/env bash
cd "$FAKE_VM_HOME" && HOME="$FAKE_VM_HOME" exec bash -c "$1"
SH
  chmod +x "$FRAMER_VM_SSH"
}

@test "on the host, setup fetches the history and the install commit holds it" {
  run "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE"
  [ "$status" -eq 0 ]
  [[ $output == *"history-fetch: "*" items "* ]]
  W="$BATS_TEST_TMPDIR/hostwork"
  [ "$(jq -r .repo "$W/.framer/history/github.json")" = o/r ]
  git -C "$W" cat-file -e HEAD:.framer/history/github.json
}

@test "for the VM, the host fetches and only the JSON goes in" {
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -eq 0 ]
  [[ $output == *"framer: history-fetch: "*" items "* ]]
  [[ $output == *"history: the host's fetch is in .framer/history/github.json"* ]]
  W="$FAKE_VM_HOME/repos/work"
  [ "$(jq -r .repo "$W/.framer/history/github.json")" = o/r ]
  git -C "$W" cat-file -e HEAD:.framer/history/github.json
  # The staged copy moved into place, and gh ran only on the host.
  [ -z "$(ls -A "$FAKE_VM_HOME/.framer/history-in")" ]
  grep -q "HOME=$HOME\$" "$GH_STUB_LOG"
  ! grep -q "HOME=$FAKE_VM_HOME" "$GH_STUB_LOG"
}

@test "no token from the host's environment lands in the VM" {
  tok="gho_test$RANDOM$RANDOM"
  GH_TOKEN=$tok run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -eq 0 ]
  ! grep -rq "$tok" "$FAKE_VM_HOME"
}

@test "with no gh on the host, setup says so once and goes on" {
  FRAMER_GH="$BATS_TEST_TMPDIR/no-gh" run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'history-fetch: skipped' <<< "$output")" -eq 1 ]
  [[ $output == *"framer: history-fetch: skipped, gh isn't installed"* ]]
  git -C "$FAKE_VM_HOME/repos/work" rev-parse -q --verify refs/tags/sut-import
  [ ! -e "$FAKE_VM_HOME/repos/work/.framer/history" ]
}
