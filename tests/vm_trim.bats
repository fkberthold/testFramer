#!/usr/bin/env bats
# The Nix store share's fd leak (testFramer-own.213): the guest's trim
# script, the service that runs it, and the fd line in framer status.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T=$BATS_TEST_TMPDIR
  TRIM=$ROOT/vm/virtiofs-trim.sh
  export VIRTIOFS_SLABINFO=$T/slabinfo VIRTIOFS_DROP_CACHES=$T/drop_caches
}

slab() {
  printf 'slabinfo - version: 2.1\n' > "$T/slabinfo"
  printf 'fuse_inode        %s %s    896   18    4 : tunables    0    0    0 : slabdata   6351   6351      0\n' "$1" "$1" >> "$T/slabinfo"
  printf 'inode_cache          786   1352    616   26    4 : tunables    0    0    0 : slabdata     52     52      0\n' >> "$T/slabinfo"
}

@test "trim: under the threshold it drops nothing and prints nothing" {
  slab 149999
  run bash "$TRIM"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$T/drop_caches" ]
}

@test "trim: at the threshold it drops dentries and inodes only, and says how many" {
  slab 150000
  run bash "$TRIM"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/drop_caches")" = 2 ]
  [[ $output == "virtiofs-trim: 150000 cached virtiofs inodes, at or over 150000, dropped to "* ]]
}

@test "trim: the threshold comes from the argument, then VIRTIOFS_TRIM_AT" {
  slab 500
  VIRTIOFS_TRIM_AT=400 run bash "$TRIM"
  [ "$(cat "$T/drop_caches")" = 2 ]
  rm "$T/drop_caches"
  VIRTIOFS_TRIM_AT=400 run bash "$TRIM" 600
  [ ! -e "$T/drop_caches" ]
}

@test "trim: a guest with no fuse_inode slab has nothing to drop" {
  printf 'slabinfo - version: 2.1\n' > "$T/slabinfo"
  run bash "$TRIM" 1
  [ "$status" -eq 0 ]
  [ ! -e "$T/drop_caches" ]
}

@test "trim: an unreadable slabinfo fails loudly" {
  VIRTIOFS_SLABINFO=$T/missing run bash "$TRIM"
  [ "$status" -eq 1 ]
  [[ $output == *"can't read $T/missing"* ]]
}

@test "the VM runs the trim every 5 s in a service that restarts" {
  grep -q 'systemd.services.framer-virtiofs-trim' "$ROOT/vm/flake.nix"
  grep -qF 'script = "while :; do ${pkgs.bash}/bin/bash ${./virtiofs-trim.sh}; sleep 5; done"' "$ROOT/vm/flake.nix"
  grep -qF 'Restart = "always"' "$ROOT/vm/flake.nix"
  grep -qF 'wantedBy = [ "multi-user.target" ]' "$ROOT/vm/flake.nix"
}

# A fake /proc with one virtiofsd for this rig's VM, holding $1 fds of $2.
fake_proc() {
  local p=$T/proc/4242 i
  mkdir -p "$p/fd" "$T/proc/77/fd"
  printf 'virtiofsd\0--socket-path=%s/tmp/tmp.x/nix-store\0--cache=always\0' "$FRAMER_HOME/vm/state" > "$p/cmdline"
  printf 'virtiofsd\0--socket-path=/elsewhere/tmp/nix-store\0' > "$T/proc/77/cmdline"
  for ((i = 0; i < $1; i++)); do touch "$p/fd/$i"; done
  printf 'Limit                     Soft Limit           Hard Limit           Units\nMax open files            %s               %s               files\n' "$2" "$2" > "$p/limits"
}

@test "status: names the store share's fds against its limit" {
  FRAMER_HOME=$ROOT
  source "$ROOT/lib/vm.sh"
  fake_proc 3 10
  VM_PROC=$T/proc run vm_store_fds
  [ "$output" = "store share: 3 of 10 fds" ]
}

@test "status: warns once the share holds half its limit" {
  FRAMER_HOME=$ROOT
  source "$ROOT/lib/vm.sh"
  fake_proc 5 10
  VM_PROC=$T/proc run vm_store_fds
  [ "$output" = "store share: 5 of 10 fds, WARNING over half. Restart the VM if it reaches the limit" ]
}
