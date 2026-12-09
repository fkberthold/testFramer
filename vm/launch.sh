# Boot the framer VM inside a user and network namespace made by pasta, and
# load the LAN block rules there first. The guest is root in its own kernel
# but can't reach these rules, which live in the host kernel.
# The flake prepends runner, lan_block, guest_dns, disk_mb and host_ports.
# shellcheck shell=bash disable=SC2154
# usage: framer-vm <state dir>

if [[ ${1:-} == --inside ]]; then
  state=$2
  rules=$state/lan-block.nft
  bash "$lan_block" "$guest_dns" > "$rules"
  nft -f "$rules"
  # The guest's name server leads to the host's resolver. When the host moves
  # to another network its resolver changes, so reload the rules to match.
  # The loop ends when QEMU, which takes this shell's pid, exits.
  (
    while kill -0 $$ 2>/dev/null; do
      sleep 2
      if bash "$lan_block" "$guest_dns" > "$rules.new" 2>/dev/null &&
        ! cmp -s "$rules.new" "$rules" && nft -f "$rules.new"; then
        mv "$rules.new" "$rules"
        echo "framer-vm: guest DNS now goes to $(grep -o 'dnat ip to [^ ]*' "$rules" | cut -d' ' -f4)" >&2
      fi
    done
  ) &
  cd "$state" || exit 1
  export NIX_DISK_IMAGE=$state/framer.qcow2 TMPDIR=$state/tmp USE_TMPDIR=1
  exec "$runner"
fi

state=$(realpath "${1:?usage: framer-vm <state dir>}")
mkdir -p "$state/tmp"
# An image made before diskSize grew keeps its old size. Grow it here, with
# the VM down, and the guest grows its filesystem at boot.
disk=$state/framer.qcow2
if [[ -f $disk ]]; then
  have=$(qemu-img info "$disk" | grep -o '([0-9]* bytes)' | head -n 1 | tr -dc 0-9)
  if ((have < disk_mb * 1024 * 1024)); then
    qemu-img resize -q "$disk" "${disk_mb}M"
    echo "framer-vm: grew $disk from $((have / 1048576)) MB to $disk_mb MB"
  fi
fi
# Each boot leaves a virtiofs socket directory behind.
rm -rf "$state"/tmp/tmp.*
# Forwards bind 127.0.0.1 only, so nothing on the LAN can reach the VM.
# -T and -U none keep host loopback ports out of the namespace.
exec pasta --quiet --config-net --no-map-gw -T none -U none -u none \
  -t "127.0.0.1/$host_ports" -- "$0" --inside "$state"
