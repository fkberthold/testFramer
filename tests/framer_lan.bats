#!/usr/bin/env bats
# LAN block rules for the VM. The guest's one name server is a fixed address
# that the rules send on to the host's current resolver. TCP and UDP to
# private and link-local ranges is rejected, so the guest can't query a LAN
# resolver, or anything else on the LAN, by its own address.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  RULES="$ROOT/vm/lan-block.sh"
  RESOLV="$BATS_TEST_TMPDIR/resolv.conf"
  GUEST_DNS=192.0.2.53
}

@test "the guest's name server goes to a LAN resolver through dnat" {
  printf 'nameserver 192.168.1.1\n' > "$RESOLV"
  run "$RULES" "$GUEST_DNS" "$RESOLV"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ip daddr 192.0.2.53 th dport 53 dnat ip to 192.168.1.1"* ]]
}

@test "only traffic sent to the guest's name server passes on port 53 before the reject" {
  printf 'nameserver 192.168.1.1\n' > "$RESOLV"
  run "$RULES" "$GUEST_DNS" "$RESOLV"
  dns=$(grep -n 'ct original ip daddr 192.0.2.53 th dport 53 accept' <<<"$output" | cut -d: -f1)
  reject=$(grep -n '192.168.0.0/16 } reject' <<<"$output" | cut -d: -f1)
  [ -n "$dns" ]
  [ -n "$reject" ]
  [ "$dns" -lt "$reject" ]
  # No rule lets port 53 through to the resolver's own address.
  [[ "$output" != *"daddr { 192.168.1.1 }"* ]]
}

@test "private, shared and link-local ranges are rejected for tcp and udp" {
  printf 'nameserver 1.1.1.1\n' > "$RESOLV"
  run "$RULES" "$GUEST_DNS" "$RESOLV"
  for net in 10.0.0.0/8 100.64.0.0/10 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 fc00::/7 fe80::/10; do
    grep -F "meta l4proto { tcp, udp }" <<<"$output" | grep -qF "$net"
  done
}

@test "the first IPv4 name server wins, IPv6 ones are skipped" {
  printf 'nameserver 2001:db8::1\nnameserver 9.9.9.9\nnameserver 8.8.8.8\noptions edns0\n' > "$RESOLV"
  run "$RULES" "$GUEST_DNS" "$RESOLV"
  [[ "$output" == *"dnat ip to 9.9.9.9"* ]]
}

@test "a loopback stub falls through to the next resolv file" {
  printf 'nameserver 127.0.0.53\n' > "$RESOLV"
  printf 'nameserver 10.1.2.3\n' > "$BATS_TEST_TMPDIR/upstream.conf"
  run --separate-stderr "$RULES" "$GUEST_DNS" "$RESOLV" "$BATS_TEST_TMPDIR/upstream.conf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"dnat ip to 10.1.2.3"* ]]
  [ -z "$stderr" ]
}

@test "with no usable name server it falls back to a public one and warns" {
  printf 'nameserver 127.0.0.53\n' > "$RESOLV"
  run --separate-stderr "$RULES" "$GUEST_DNS" "$RESOLV" "$BATS_TEST_TMPDIR/missing.conf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"dnat ip to 1.1.1.1"* ]]
  [[ "$stderr" == *"no IPv4 name server"* ]]
}

@test "loopback traffic and replies are accepted first" {
  printf 'nameserver 9.9.9.9\n' > "$RESOLV"
  run "$RULES" "$GUEST_DNS" "$RESOLV"
  first=$(sed -n '/chain out/,$p' <<<"$output" | grep -m1 -E '^ +(oifname|ct|meta) ')
  [[ "$first" == *'oifname "lo" accept'* ]]
}

@test "the ruleset replaces an older copy of itself in one load" {
  printf 'nameserver 9.9.9.9\n' > "$RESOLV"
  run "$RULES" "$GUEST_DNS" "$RESOLV"
  [ "${lines[0]}" = "table inet framer_lan" ]
  [ "${lines[1]}" = "delete table inet framer_lan" ]
}

@test "nft accepts the ruleset, loaded twice in a fresh namespace" {
  nft=$(command -v nft || true)
  [ -n "$nft" ] || skip "no nft on PATH"
  unshare -rn true 2>/dev/null || skip "no unprivileged user namespaces"
  printf 'nameserver 192.168.1.1\n' > "$RESOLV"
  "$RULES" "$GUEST_DNS" "$RESOLV" > "$BATS_TEST_TMPDIR/rules.nft"
  run unshare -rn sh -c "'$nft' -f '$BATS_TEST_TMPDIR/rules.nft' && '$nft' -f '$BATS_TEST_TMPDIR/rules.nft' && '$nft' list ruleset"
  [ "$status" -eq 0 ]
  [[ "$output" == *"dnat ip to 192.168.1.1"* ]]
}

@test "a missing guest DNS address is a usage error" {
  run "$RULES"
  [ "$status" -ne 0 ]
  [[ "$output" == *"usage"* ]]
}
