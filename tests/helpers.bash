# Shared setup for setup_framer.sh tests.

# A fixture SUT on a branch that isn't main, with two commits of history.
make_fixture_sut() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  FIXTURE="$BATS_TEST_TMPDIR/fixture"
  git init -q -b trunk "$FIXTURE"
  # Lets setup_framer's filtered clone work on a local path without a warning.
  git -C "$FIXTURE" config uploadpack.allowFilter true
  mkdir -p "$FIXTURE/src"
  echo one > "$FIXTURE/src/app.txt"
  git -C "$FIXTURE" add . && git -C "$FIXTURE" commit -qm first
  echo two >> "$FIXTURE/src/app.txt"
  echo "*.log" > "$FIXTURE/.gitignore"
  git -C "$FIXTURE" add . && git -C "$FIXTURE" commit -qm second
}

# Point HOME at the sandbox so bd can't touch the real user config. The
# sandbox has no Claude login, so setup's preflight would fail there.
isolate_home() {
  export HOME="$BATS_TEST_TMPDIR/home" XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/home/.config"
  export FRAMER_SKIP_PREFLIGHT=1
  # Setup's doc server would outlive the test and hold port 8888.
  export FRAMER_SKIP_VIEWER=1
  # Setup's history fetch would run the real gh. The history tests unset it.
  export FRAMER_SKIP_HISTORY=1
  mkdir -p "$XDG_CONFIG_HOME/bd"
  printf 'metrics:\n    disabled: true\n    notice_shown: true\n' > "$XDG_CONFIG_HOME/bd/config.yaml"
}
