#!/usr/bin/env bats
# Pre-warm's network-off check against the real VM. It boots the VM when it
# isn't up and shuts it down after, so it only runs with FRAMER_VM_TEST=1.
# tests/prewarm.bats covers the stages with stubs.

bats_require_minimum_version 1.5.0

setup_file() {
  [[ ${FRAMER_VM_TEST:-} == 1 ]] || skip "set FRAMER_VM_TEST=1 to boot the VM"
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export FRAMER="$ROOT/framer"
  if "$FRAMER" status | grep -q '^VM: up'; then
    export BOOTED_HERE=false
  else
    export BOOTED_HERE=true
  fi
  "$FRAMER" up
}

teardown_file() {
  if [[ ${BOOTED_HERE:-false} == true ]]; then "$FRAMER" down; fi
}

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  source "$ROOT/lib/vm.sh"
  FRAMER_HOME=$ROOT
}

@test "the network block holds over SSH, then lifts" {
  # No profile matches, so only the block itself is checked. Its output
  # arriving over SSH shows the session survived the block.
  run vm_run 'PREWARM_ONLY=none PREWARM_STATE=$(mktemp -d) bash testFramer/lib/prewarm.sh offline'
  [ "$status" -eq 0 ]
  [[ $output == *"network off: cache.nixos.org and DNS don't answer"* ]]
  [[ $output != *GAP* ]]
  run vm_run 'sudo nft list table inet framer_offline'
  [ "$status" -ne 0 ]
  vm_run 'curl -sS -m 10 -o /dev/null https://cache.nixos.org/nix-cache-info'
}

@test "a container can't reach out while the block is up" {
  # Pull first, so a missing image can't pass for a blocked network.
  vm_run 'docker image inspect busybox:1.37 >/dev/null 2>&1 || docker pull -q busybox:1.37'
  vm_run 'bash testFramer/lib/prewarm.sh offline-rules eth0 | sudo nft -f -'
  run vm_run 'docker run --rm --pull never busybox:1.37 wget -q -T 5 -O /dev/null http://cache.nixos.org/nix-cache-info'
  vm_run 'sudo nft delete table inet framer_offline'
  [ "$status" -ne 0 ]
  vm_run 'docker run --rm --pull never busybox:1.37 wget -q -T 10 -O /dev/null http://cache.nixos.org/nix-cache-info'
}

@test "the VS Code server for the host's VS Code starts in the VM with the network off" {
  commit=$(code --version 2>/dev/null | sed -n 2p) || true
  [[ $commit =~ ^[0-9a-f]{40}$ ]] || skip "no VS Code on the host"
  vm_sync_rig
  vm_run "PREWARM_VSCODE_COMMIT=$commit bash testFramer/lib/prewarm.sh vscode"
  run vm_run "PREWARM_ONLY=none PREWARM_STATE=\$(mktemp -d) PREWARM_VSCODE_COMMIT=$commit bash testFramer/lib/prewarm.sh offline"
  [ "$status" -eq 0 ]
  [[ $output == *"offline vscode: server started and answered"* ]]
  [[ $output != *GAP* ]]
}
