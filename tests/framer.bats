#!/usr/bin/env bats
# The framer wrapper: runs setup_framer.sh on the host with --host, or in the
# VM by default. These tests stand in a local directory for the VM, through
# FRAMER_VM_SSH, so they never boot it. tests/framer_vm.bats uses the real one.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FRAMER="$ROOT/framer"
  load helpers
  isolate_home
  make_fixture_sut
  git -C "$FIXTURE" branch side
  # The stand-in VM: remote commands run here with HOME pointing at it.
  export FAKE_VM_HOME="$BATS_TEST_TMPDIR/vmhome"
  mkdir -p "$FAKE_VM_HOME"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  cat > "$FRAMER_VM_SSH" <<'SH'
#!/usr/bin/env bash
cd "$FAKE_VM_HOME" && HOME="$FAKE_VM_HOME" exec bash -c "$1"
SH
  chmod +x "$FRAMER_VM_SSH"
}

@test "no arguments prints usage and exits 2" {
  run "$FRAMER"
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: framer"* ]]
}

@test "--host builds the working repo on the host" {
  run "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE"
  [ "$status" -eq 0 ]
  git -C "$BATS_TEST_TMPDIR/hostwork" rev-parse -q --verify refs/tags/sut-import
  grep -qx "SUT_BRANCH=trunk" "$BATS_TEST_TMPDIR/hostwork/.framer/sut.env"
  [ ! -e "$FAKE_VM_HOME/testFramer" ]
}

@test "the default builds the working repo in the VM, under the VM's home" {
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -eq 0 ]
  git -C "$FAKE_VM_HOME/repos/work" rev-parse -q --verify refs/tags/sut-import
  [ ! -e "$HOME/repos/work" ]
}

@test "VM and host imports hold the same SUT tree and branches" {
  "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE"
  "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  host=$BATS_TEST_TMPDIR/hostwork vm=$FAKE_VM_HOME/repos/work
  [ "$(git -C "$host" rev-parse HEAD:sut)" = "$(git -C "$vm" rev-parse HEAD:sut)" ]
  grep -qx "SUT_BRANCH=trunk" "$vm/.framer/sut.env"
  grep -qx "SUT_COMMIT=$(git -C "$FIXTURE" rev-parse HEAD)" "$vm/.framer/sut.env"
  [ "$(git -C "$host/.framer/sut-src" branch -r)" = "$(git -C "$vm/.framer/sut-src" branch -r)" ]
}

@test "the rig is copied into the VM without VM state or the SSH key" {
  "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ -x "$FAKE_VM_HOME/testFramer/setup_framer.sh" ]
  [ -f "$FAKE_VM_HOME/testFramer/lib/vm.sh" ]
  [ -d "$FAKE_VM_HOME/testFramer/.git" ]
  [ ! -e "$FAKE_VM_HOME/testFramer/vm/state" ]
  [ ! -e "$FAKE_VM_HOME/testFramer/vm/.ssh" ]
}

@test "a second copy replaces the first, so files removed on the host go" {
  "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  touch "$FAKE_VM_HOME/testFramer/stale"
  "$FRAMER" "$HOME/repos/work2" "$FIXTURE"
  [ ! -e "$FAKE_VM_HOME/testFramer/stale" ]
}

# The rig is live while it's copied. A git command or a bd export can change
# a file in it mid-read, and GNU tar then exits 1 (.101). A tar stand-in
# copies for real, then exits with TAR_STATUS on the host side.
tar_exits() {
  local real
  real=$(command -v tar)
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\n%q "$@" || exit\n[[ " $* " == *" -cf "* ]] && { echo "tar: .git: file changed as we read it" >&2; exit %s; }\nexit 0\n' \
    "$real" "$1" > "$BATS_TEST_TMPDIR/bin/tar"
  chmod +x "$BATS_TEST_TMPDIR/bin/tar"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "a file that changes while the rig is copied doesn't fail the copy" {
  tar_exits 1
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  echo "$output"
  [ "$status" -eq 0 ]
  [ -f "$FAKE_VM_HOME/testFramer/lib/vm.sh" ]
}

@test "a tar error worse than a changed file still fails the copy" {
  tar_exits 2
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -ne 0 ]
}

@test "a relative working dir maps from the current directory" {
  mkdir -p "$HOME/repos"
  cd "$HOME/repos"
  run "$FRAMER" rel "$FIXTURE"
  [ "$status" -eq 0 ]
  [ -d "$FAKE_VM_HOME/repos/rel/sut" ]
}

@test "a VM working dir outside your home is refused before anything runs" {
  run "$FRAMER" "$BATS_TEST_TMPDIR/outside" "$FIXTURE"
  [ "$status" -eq 1 ]
  [[ "$output" == *"under your home"* ]]
  [ ! -e "$FAKE_VM_HOME/testFramer" ]
}

@test "a bad SUT is refused before anything runs" {
  run "$FRAMER" "$HOME/repos/work" notaurl
  [ "$status" -eq 1 ]
  [[ "$output" == *"can't use SUT"* ]]
  [ ! -e "$FAKE_VM_HOME/testFramer" ]
}

@test "ports lists each SUT port with its host address" {
  run "$FRAMER" ports
  [ "$status" -eq 0 ]
  while read -r p; do
    [[ "$output" == *"$p -> 127.0.0.1:$((p + 10000))"* ]]
  done < "$ROOT/vm/ports"
  [[ "$output" == *"ssh -> 127.0.0.1:2222"* ]]
}

@test "ssh to the VM reads no user config and forwards no agent" {
  source "$ROOT/lib/vm.sh"
  FRAMER_HOME=$ROOT
  vm_ssh_opts
  opts=" ${VM_SSH_OPTS[*]} "
  [[ "$opts" == *" -F none "* ]]
  [[ "$opts" == *" -a "* ]]
  [[ "$opts" == *"IdentitiesOnly=yes"* ]]
  [[ "$opts" == *"framer@127.0.0.1"* ]]
}

# --go in the VM: framer marks the working dir trusted in the VM user's
# ~/.claude.json first, so Claude starts on the entry skill with no dialog.
# FRAMER_CLAUDE stands in for Claude, so no test starts a real one.
fake_claude() {
  export LAUNCH_LOG="$BATS_TEST_TMPDIR/launch.log"
  export FRAMER_CLAUDE="$BATS_TEST_TMPDIR/fake-claude"
  printf '#!/usr/bin/env bash\necho "cwd=$PWD" > "$LAUNCH_LOG"\n' > "$FRAMER_CLAUDE"
  chmod +x "$FRAMER_CLAUDE"
}

# Print the VM's recorded trust answer for a path under its home.
vm_trust_of() {
  local p
  p=$(realpath -m "$FAKE_VM_HOME/$1")
  jq -r --arg p "$p" '.projects[$p].hasTrustDialogAccepted' "$FAKE_VM_HOME/.claude.json"
}

@test "--go in the VM pre-accepts the trust dialog for the working dir" {
  fake_claude
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  [ "$(vm_trust_of repos/work)" = true ]
  [ -s "$LAUNCH_LOG" ]
  [[ "$output" != *"Press Down"* ]]
}

@test "the trust write keeps the rest of the VM's ~/.claude.json and leaves no temp file" {
  fake_claude
  echo '{"hasCompletedOnboarding":true,"projects":{"/other":{"allowedTools":["x"]}}}' > "$FAKE_VM_HOME/.claude.json"
  "$FRAMER" "$HOME/repos/work" "$FIXTURE" --go late
  [ "$(vm_trust_of repos/work)" = true ]
  [ "$(jq -r '.hasCompletedOnboarding' "$FAKE_VM_HOME/.claude.json")" = true ]
  [ "$(jq -c '.projects["/other"]' "$FAKE_VM_HOME/.claude.json")" = '{"allowedTools":["x"]}' ]
  [ "$(stat -c %a "$FAKE_VM_HOME/.claude.json")" = 600 ]
  [ -z "$(find "$FAKE_VM_HOME" -maxdepth 1 -name '.claude.json?*')" ]
}

@test "without --go framer leaves the VM's ~/.claude.json alone" {
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -eq 0 ]
  [ ! -e "$FAKE_VM_HOME/.claude.json" ]
  [[ "$output" == *"Press Down"* ]]
}

@test "a bad --go mode records no trust" {
  fake_claude
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE" --go sideways
  [ "$status" -ne 0 ]
  [ ! -e "$FAKE_VM_HOME/.claude.json" ]
}

@test "an unreadable ~/.claude.json in the VM leaves it as is, and setup still runs and names the dialog" {
  fake_claude
  echo 'not json' > "$FAKE_VM_HOME/.claude.json"
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  [ "$(cat "$FAKE_VM_HOME/.claude.json")" = "not json" ]
  [[ "$output" == *"couldn't pre-accept"* ]]
  [[ "$output" == *"Press Down"* ]]
  [ -s "$LAUNCH_LOG" ]
}

@test "--host --go never writes ~/.claude.json on the host" {
  fake_claude
  run "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude.json" ]
  [[ "$output" == *"Press Down"* ]]
}

@test "the trust write waits for Claude's config lock and releases it after" {
  mkdir "$FAKE_VM_HOME/.claude.json.lock"
  # The holder notes whether the file was written while it held the lock.
  (sleep 1
    [ -e "$FAKE_VM_HOME/.claude.json" ] || touch "$BATS_TEST_TMPDIR/waited"
    rmdir "$FAKE_VM_HOME/.claude.json.lock") &
  HOME=$FAKE_VM_HOME run "$ROOT/vm/trust.sh" "$FAKE_VM_HOME/repos/work"
  wait
  [ "$status" -eq 0 ]
  [ -e "$BATS_TEST_TMPDIR/waited" ]
  [ "$(vm_trust_of repos/work)" = true ]
  [ ! -e "$FAKE_VM_HOME/.claude.json.lock" ]
}

@test "the trust write takes over a config lock untouched for over 30 s" {
  mkdir "$FAKE_VM_HOME/.claude.json.lock"
  touch -d '-60 seconds' "$FAKE_VM_HOME/.claude.json.lock"
  HOME=$FAKE_VM_HOME run "$ROOT/vm/trust.sh" "$FAKE_VM_HOME/repos/work"
  [ "$status" -eq 0 ]
  [ "$(vm_trust_of repos/work)" = true ]
  [ ! -e "$FAKE_VM_HOME/.claude.json.lock" ]
}

@test "setup on its own never writes ~/.claude.json" {
  fake_claude
  run "$ROOT/setup_framer.sh" "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude.json" ]
  [[ "$output" == *"Press Down"* ]]
}

@test "setup gives no trust note for a folder whose trust is already recorded, and leaves the file as is" {
  fake_claude
  work=$BATS_TEST_TMPDIR/hostwork
  jq -n --arg p "$(realpath -m "$work")" '{projects: {($p): {hasTrustDialogAccepted: true}}}' > "$HOME/.claude.json"
  before=$(cat "$HOME/.claude.json")
  run "$ROOT/setup_framer.sh" "$work" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  [ "$(cat "$LAUNCH_LOG")" = "cwd=$work" ]
  [[ "$output" != *"Press Down"* ]]
  [ "$(cat "$HOME/.claude.json")" = "$before" ]
}

# A URL for Frank's browser adds FRAMER_PORT_OFFSET. The VM forwards each
# guest port to guest + 10000 on the host, so every VM session gets 10000.
offset_claude() {
  export LAUNCH_LOG="$BATS_TEST_TMPDIR/launch.log"
  export FRAMER_CLAUDE="$BATS_TEST_TMPDIR/fake-claude"
  printf '#!/usr/bin/env bash\necho "offset=${FRAMER_PORT_OFFSET:-unset}" > "$LAUNCH_LOG"\n' > "$FRAMER_CLAUDE"
  chmod +x "$FRAMER_CLAUDE"
}

@test "--go in the VM starts Claude with FRAMER_PORT_OFFSET=10000" {
  offset_claude
  unset FRAMER_PORT_OFFSET
  run "$FRAMER" "$HOME/repos/work" "$FIXTURE" --go early
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(cat "$LAUNCH_LOG")" = "offset=10000" ]
}

@test "--host --go leaves FRAMER_PORT_OFFSET unset" {
  offset_claude
  unset FRAMER_PORT_OFFSET
  run "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE" --go early
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(cat "$LAUNCH_LOG")" = "offset=unset" ]
}

@test "a shell from framer ssh has FRAMER_PORT_OFFSET=10000" {
  unset FRAMER_PORT_OFFSET
  mkdir -p "$FAKE_VM_HOME/repos/work"
  printf '#!/usr/bin/env bash\necho "offset=${FRAMER_PORT_OFFSET:-unset} cwd=$PWD"\n' > "$BATS_TEST_TMPDIR/fake-shell"
  chmod +x "$BATS_TEST_TMPDIR/fake-shell"
  SHELL=$BATS_TEST_TMPDIR/fake-shell run "$FRAMER" ssh "$HOME/repos/work"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = "offset=10000 cwd=$FAKE_VM_HOME/repos/work" ]
}

@test "framer.sh url in a framer ssh shell prints the host-side port" {
  unset FRAMER_PORT_OFFSET
  w=$FAKE_VM_HOME/repos/work
  mkdir -p "$w/.framer/recon"
  git -C "$w" init -q
  printf 'URL: http://localhost:8000/docs\n' > "$w/.framer/recon/standup.md"
  printf '#!/usr/bin/env bash\nexec bash %q url\n' "$ROOT/skills/framer-run/framer.sh" > "$BATS_TEST_TMPDIR/url-shell"
  chmod +x "$BATS_TEST_TMPDIR/url-shell"
  SHELL=$BATS_TEST_TMPDIR/url-shell run "$FRAMER" ssh "$HOME/repos/work"
  [ "$status" -eq 0 ]
  [ "$output" = http://localhost:18000/docs ]
}

# testFramer-own.211: run 11's preflight failed on VM disk, and
# FRAMER_SKIP_PREFLIGHT set on the host never reached setup in the VM. A
# real ssh carries no environment, so this stand-in drops both settings.
bare_ssh() {
  cat > "$FRAMER_VM_SSH" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$FAKE_VM_HOME/../vm-cmds"
cd "$FAKE_VM_HOME" && exec env -u FRAMER_SKIP_PREFLIGHT $(env | sed -n 's/^\(PREFLIGHT_[A-Za-z_]*\)=.*/-u \1/p') HOME="$FAKE_VM_HOME" bash -c "$1"
SH
}

@test "FRAMER_SKIP_PREFLIGHT reaches setup in the VM, beside FRAMER_PORT_OFFSET" {
  bare_ssh
  FRAMER_SKIP_PREFLIGHT=1 PREFLIGHT_MIN_DISK_GB=999999 run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  [ "$status" -eq 0 ]
  [ -f "$FAKE_VM_HOME/repos/work/.framer/sut.env" ]
  grep 'setup_framer.sh' "$BATS_TEST_TMPDIR/vm-cmds" | grep -q 'export FRAMER_PORT_OFFSET=10000; export FRAMER_SKIP_PREFLIGHT=1 PREFLIGHT_MIN_DISK_GB=999999;'
}

@test "PREFLIGHT_ settings reach the VM's preflight too" {
  bare_ssh
  unset FRAMER_SKIP_PREFLIGHT
  # Every check points at a stand-in, so only the disk floor can fail.
  local f="$BATS_TEST_TMPDIR/pf"
  mkdir -p "$f"
  printf '#!/usr/bin/env bash\ncase $1 in --version) echo 2.1.0 ;; auth) echo "{\\"loggedIn\\": true}" ;; info) echo 29.0.0 ;; *) echo 1.0.0 ;; esac\n' > "$f/tool"
  chmod +x "$f/tool"
  printf 'MemAvailable:   8388608 kB\n' > "$f/meminfo"
  touch "$f/endpoint"
  PREFLIGHT_DOCKER="$f/tool" PREFLIGHT_CLAUDE="$f/tool" PREFLIGHT_DEVBOX="$f/tool" PREFLIGHT_BD="$f/tool" \
    PREFLIGHT_MEMINFO="$f/meminfo" PREFLIGHT_ENDPOINTS="local|file://$f/endpoint|fail" \
    PREFLIGHT_MIN_DISK_GB=999999 run "$FRAMER" "$HOME/repos/work" "$FIXTURE"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"fail  disk"*"under 999999 GB"* ]]
  [ "$(grep -c '^fail' <<<"$output")" -eq 1 ]
  [ ! -e "$FAKE_VM_HOME/repos/work" ]
}

# framer clean lists old VM working repos and copies with sizes, and
# removes only the names Frank gives.
vm_repos() {
  local d
  for d in test-wce-3 r10-181 test-wce-11; do
    mkdir -p "$FAKE_VM_HOME/repos/$d/.framer" && touch "$FAKE_VM_HOME/repos/$d/.framer/sut.env"
  done
  mkdir -p "$FAKE_VM_HOME/r11c/x" "$FAKE_VM_HOME/repos/r10-185t29" "$FAKE_VM_HOME/testFramer"
  touch "$FAKE_VM_HOME/testFramer/setup_framer.sh"
  head -c 2000000 /dev/zero > "$FAKE_VM_HOME/repos/r10-181/blob"
  head -c 500000 /dev/zero > "$FAKE_VM_HOME/r11c/x/blob"
}

@test "clean with no names lists the VM's working repos and copies by size, and removes nothing" {
  vm_repos
  run "$FRAMER" clean
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "disk: "*" free of "* ]]
  [[ $output == *"repos/r10-181"*"working repo"* ]]
  [[ $output == *"repos/r10-185t29"*"copy"* ]]
  [[ $output == *"r11c"*"copy"* ]]
  [[ $output != *testFramer* ]]
  # Biggest first.
  [[ $(grep -n 'repos/r10-181' <<<"$output" | cut -d: -f1) -lt $(grep -n 'r11c' <<<"$output" | cut -d: -f1) ]]
  [[ ${lines[-1]} == "framer clean NAME... removes only the names you give, as listed here" ]]
  [ -d "$FAKE_VM_HOME/repos/r10-181" ] && [ -d "$FAKE_VM_HOME/r11c" ]
}

@test "clean removes only the names given, and refuses any name it didn't list" {
  vm_repos
  run "$FRAMER" clean repos/r10-181 r11c
  echo "$output"
  [ "$status" -eq 0 ]
  [ ! -e "$FAKE_VM_HOME/repos/r10-181" ]
  [ ! -e "$FAKE_VM_HOME/r11c" ]
  [ -d "$FAKE_VM_HOME/repos/test-wce-3" ] && [ -d "$FAKE_VM_HOME/repos/test-wce-11" ]
  [[ $output == *"removed repos/r10-181"* ]]
  for bad in repos testFramer ../x repos/../testFramer '*' repos/nope ''; do
    run "$FRAMER" clean repos/test-wce-3 "$bad"
    [ "$status" -eq 1 ]
    [ -d "$FAKE_VM_HOME/repos/test-wce-3" ]
  done
  [ -f "$FAKE_VM_HOME/testFramer/setup_framer.sh" ]
}

@test "clean keeps a repo a process is working in" {
  vm_repos
  mkdir -p "$FAKE_VM_HOME/repos/test-wce-11/sub"
  (cd "$FAKE_VM_HOME/repos/test-wce-11/sub" && exec bash -c 'n=0; until [ -e "$0" ] || [ $n -ge 300 ]; do sleep 0.1; n=$((n+1)); done' "$BATS_TEST_TMPDIR/release") &
  holder=$!
  run "$FRAMER" clean repos/test-wce-11
  touch "$BATS_TEST_TMPDIR/release"
  wait "$holder"
  [ "$status" -eq 1 ]
  [[ $output == *"repos/test-wce-11 is in use"* ]]
  [ -d "$FAKE_VM_HOME/repos/test-wce-11" ]
}

# framer checkpoint and framer replay run replay/ in the VM.
@test "replay copies this rig into the VM first, then replays there" {
  w=$FAKE_VM_HOME/repos/w
  mkdir -p "$w/.framer" && git init -q -b main "$w"
  git -C "$w" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  echo "x" > "$w/.framer/gain.md"
  CK_HOME=$FAKE_VM_HOME/checkpoints bash "$ROOT/skills/framer-run/checkpoint.sh" save wce c1 "$w" --point after-wrap --t 5
  [ ! -e "$FAKE_VM_HOME/testFramer" ]
  run "$FRAMER" replay wce --from c1 --stage none --subsystem coverage
  echo "$output"
  [ -f "$FAKE_VM_HOME/testFramer/replay/replay.sh" ]
  [[ $output == *"FAIL  coverage  line coverage after is 44 to 48%: no After line in gain.md"* ]]
  [[ $output == *"replay: wce/c1 none, 0 passed, 1 failed"* ]]
  [ "$status" -eq 1 ]
}

@test "checkpoint list runs in the VM without copying the rig" {
  mkdir -p "$FAKE_VM_HOME/testFramer/skills/framer-run"
  cp "$ROOT/skills/framer-run/checkpoint.sh" "$FAKE_VM_HOME/testFramer/skills/framer-run/"
  w=$FAKE_VM_HOME/repos/w
  mkdir -p "$w/.framer" && git init -q -b main "$w"
  CK_HOME=$FAKE_VM_HOME/checkpoints bash "$ROOT/skills/framer-run/checkpoint.sh" save wce c1 "$w" --point after-setup --t 0 --note "a note"
  run "$FRAMER" checkpoint list
  [ "$status" -eq 0 ]
  [[ $output == *"wce"*"c1"*"after-setup"*"a note"* ]]
  [ ! -e "$FAKE_VM_HOME/testFramer/setup_framer.sh" ]
}

@test "clean lists each replay on its own, and never offers checkpoints" {
  mkdir -p "$FAKE_VM_HOME/replays/wce-r11-m3-merge-job-1/.framer" "$FAKE_VM_HOME/checkpoints/wce/r11-final"
  touch "$FAKE_VM_HOME/replays/wce-r11-m3-merge-job-1/.framer/sut.env"
  run "$FRAMER" clean
  [ "$status" -eq 0 ]
  [[ $output == *"replays/wce-r11-m3-merge-job-1"*"working repo"* ]]
  [[ $output != *checkpoints* ]]
  run "$FRAMER" clean checkpoints
  [ "$status" -ne 0 ]
  [ -d "$FAKE_VM_HOME/checkpoints/wce/r11-final" ]
  run "$FRAMER" clean replays/wce-r11-m3-merge-job-1
  [ "$status" -eq 0 ]
  [ ! -e "$FAKE_VM_HOME/replays/wce-r11-m3-merge-job-1" ]
}

@test "clean --nix collects the VM's nix garbage and reports the disk before and after" {
  printf '#!/usr/bin/env bash\necho "3 store paths deleted, 1.0 GiB freed"\n' > "$BATS_TEST_TMPDIR/gc"
  chmod +x "$BATS_TEST_TMPDIR/gc"
  CLEAN_NIX_GC="$BATS_TEST_TMPDIR/gc" run "$FRAMER" clean --nix
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "3 store paths deleted, 1.0 GiB freed" ]]
  [[ ${lines[1]} == "disk: "*" free before, "*" after."* ]]
}
