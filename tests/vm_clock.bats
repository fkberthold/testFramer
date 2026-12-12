#!/usr/bin/env bats
# A laptop's sleep stops the VM's clock, which has no time sync, and a run
# measures its build and every stop on it. A new run's setup sets it to the
# host's. framer up never does, so a run paused by the sleep resumes at the
# minute it stopped [the user 2026-12-11].

@test "vm_clock sets the VM's clock to the host's epoch, a new run's setup calls it, and framer up doesn't" {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  run bash -c '. "$1/lib/vm.sh"; vm_run() { echo "$1"; }; vm_clock' x "$ROOT"
  [ "$status" -eq 0 ]
  [[ $output == "sudo -n date -u -s @"[0-9]*" > /dev/null 2>&1 || echo"* ]]
  e=$(sed -E 's/^sudo -n date -u -s @([0-9]+) .*/\1/' <<<"$output")
  (( e >= $(date +%s) - 5 && e <= $(date +%s) ))
  ! awk '/^vm_up\(\) \{/ { on = 1 } on && /vm_clock/ { f = 1 } on && /^}/ { exit } END { exit !f }' "$ROOT/lib/vm.sh"
  grep -A1 '^  vm_up$' "$ROOT/framer" | grep -qx '  vm_clock'
  ! grep -A1 '^  up) vm_up' "$ROOT/framer" | grep -q vm_clock
}
