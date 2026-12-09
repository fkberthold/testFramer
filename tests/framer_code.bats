#!/usr/bin/env bats
# framer code: opens a VM working repo in VS Code over Remote-SSH. A stand-in
# VM (FRAMER_VM_SSH) and a stand-in code binary (FRAMER_CODE) keep the VM and
# the GUI out of it.

bats_require_minimum_version 1.5.0

COMMIT=8b640eef5a6c6089c029249d48efa5c99adf7d51

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FRAMER="$ROOT/framer"
  load helpers
  isolate_home
  export FAKE_VM_HOME="$BATS_TEST_TMPDIR/vmhome"
  mkdir -p "$FAKE_VM_HOME/repos/work"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  cat > "$FRAMER_VM_SSH" <<'SH'
#!/usr/bin/env bash
cd "$FAKE_VM_HOME" && HOME="$FAKE_VM_HOME" exec bash -c "$1"
SH
  chmod +x "$FRAMER_VM_SSH"
  CODE_LOG="$BATS_TEST_TMPDIR/code.log"
  export FRAMER_CODE="$BATS_TEST_TMPDIR/code"
  cat > "$FRAMER_CODE" <<SH
#!/usr/bin/env bash
if [[ \$1 == --version ]]; then printf '1.119.0\n$COMMIT\nx64\n'; exit 0; fi
echo "\$*" >> "$CODE_LOG"
SH
  chmod +x "$FRAMER_CODE"
}

@test "opens the working repo over Remote-SSH at its VM path" {
  run "$FRAMER" code "$HOME/repos/work"
  [ "$status" -eq 0 ]
  [ "$(cat "$CODE_LOG")" = "--remote ssh-remote+framer-vm /home/framer/repos/work" ]
}

@test "with no working dir it opens the VM user's home" {
  run "$FRAMER" code
  [ "$status" -eq 0 ]
  [ "$(cat "$CODE_LOG")" = "--remote ssh-remote+framer-vm /home/framer" ]
}

@test "writes the VM's SSH settings to their own file" {
  "$FRAMER" code "$HOME/repos/work"
  f=$HOME/.ssh/framer_config
  grep -qx 'Host framer-vm' "$f"
  grep -qx '  HostName 127.0.0.1' "$f"
  grep -qx '  Port 2222' "$f"
  grep -qx '  User framer' "$f"
  grep -qx "  IdentityFile $ROOT/vm/.ssh/id_ed25519" "$f"
  grep -qx '  IdentitiesOnly yes' "$f"
  grep -qx '  StrictHostKeyChecking no' "$f"
  grep -qx '  UserKnownHostsFile /dev/null' "$f"
  grep -qx '  ForwardAgent no' "$f"
  grep -qx '  ForwardX11 no' "$f"
  [ "$(stat -c %a "$f")" = 600 ]
}

@test "creates ~/.ssh/config with only the Include line when it's missing" {
  "$FRAMER" code "$HOME/repos/work"
  [ "$(cat "$HOME/.ssh/config")" = "Include ~/.ssh/framer_config" ]
  [ "$(stat -c %a "$HOME/.ssh/config")" = 600 ]
  [ "$(stat -c %a "$HOME/.ssh")" = 700 ]
}

@test "leaves an existing ~/.ssh/config alone and says what line to add" {
  mkdir -p "$HOME/.ssh"
  printf 'Host box\n  User me\n' > "$HOME/.ssh/config"
  cp "$HOME/.ssh/config" "$BATS_TEST_TMPDIR/before"
  run "$FRAMER" code "$HOME/repos/work"
  [ "$status" -eq 1 ]
  cmp "$HOME/.ssh/config" "$BATS_TEST_TMPDIR/before"
  [[ $output == *"Include ~/.ssh/framer_config"* ]]
  [[ $output == *"top"* ]]
  [ ! -e "$CODE_LOG" ]
  # The settings file is still written, so adding the line is all it takes.
  grep -qx 'Host framer-vm' "$HOME/.ssh/framer_config"
}

@test "an existing ~/.ssh/config that already includes the file is unchanged" {
  mkdir -p "$HOME/.ssh"
  printf 'Include ~/.ssh/framer_config\n\nHost box\n  User me\n' > "$HOME/.ssh/config"
  cp "$HOME/.ssh/config" "$BATS_TEST_TMPDIR/before"
  run "$FRAMER" code "$HOME/repos/work"
  [ "$status" -eq 0 ]
  cmp "$HOME/.ssh/config" "$BATS_TEST_TMPDIR/before"
  [ -s "$CODE_LOG" ]
}

@test "a working dir missing in the VM is refused before VS Code starts" {
  run "$FRAMER" code "$HOME/repos/nope"
  [ "$status" -eq 1 ]
  [[ $output == *"~/repos/nope"* ]]
  [ ! -e "$CODE_LOG" ]
}

@test "a working dir outside home is refused" {
  run "$FRAMER" code /tmp/elsewhere
  [ "$status" -eq 1 ]
  [[ $output == *"under your home"* ]]
  [ ! -e "$CODE_LOG" ]
}

@test "no VS Code on the host names what to install" {
  export FRAMER_CODE=$BATS_TEST_TMPDIR/no-such-code
  run "$FRAMER" code "$HOME/repos/work"
  [ "$status" -eq 1 ]
  [[ $output == *"VS Code"* ]]
}

@test "warns when the VM lacks the VS Code server for the host's commit" {
  run "$FRAMER" code "$HOME/repos/work"
  [ "$status" -eq 0 ]
  [[ $output == *"prewarm.sh"* ]]
  [[ $output == *"$COMMIT"* ]]
}

@test "no warning when pre-warm put the matching server in the VM" {
  mkdir -p "$FAKE_VM_HOME/.vscode-server/cli/servers/Stable-$COMMIT/server/bin"
  install -m 755 /dev/null "$FAKE_VM_HOME/.vscode-server/code-$COMMIT"
  install -m 755 /dev/null \
    "$FAKE_VM_HOME/.vscode-server/cli/servers/Stable-$COMMIT/server/bin/code-server"
  run "$FRAMER" code "$HOME/repos/work"
  [ "$status" -eq 0 ]
  [[ $output != *"prewarm.sh"* ]]
}

@test "two arguments after code is a usage error" {
  run "$FRAMER" code a b
  [ "$status" -eq 2 ]
  [[ $output == *"framer code [working dir]"* ]]
}
