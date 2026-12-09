#!/usr/bin/env bash
# Print an nftables ruleset that rejects TCP and UDP to private, shared and
# link-local addresses. The guest's one name server is a fixed address that
# no network uses. A dnat rule sends it on to the host's current resolver,
# which may sit on the LAN. Only traffic sent to that fixed address passes, so
# the guest can't reach the LAN resolver, or anything else there, by its own
# address. The launcher loads this in the network namespace pasta makes for
# QEMU, out of the guest's reach, and reloads it when the host's resolver
# changes.
# usage: lan-block.sh <guest dns address> [resolv.conf ...]
set -euo pipefail
guest_dns=${1:?usage: lan-block.sh <guest dns address> [resolv.conf ...]}
shift
(($#)) || set -- /etc/resolv.conf /run/systemd/resolve/resolv.conf
# Used when no file names an IPv4 resolver off loopback.
fallback=1.1.1.1

# The first IPv4 name server off loopback, from the first file that has one.
# A loopback stub such as systemd-resolved exists only on the host, so the
# next file, where resolved lists its upstreams, is tried.
upstream=""
for f in "$@"; do
  [[ -r $f ]] || continue
  upstream=$(awk '$1 == "nameserver" && $2 ~ /^[0-9.]+$/ && $2 !~ /^127[.]/ {print $2; exit}' "$f")
  [[ -z $upstream ]] || break
done
if [[ -z $upstream ]]; then
  echo "lan-block: no IPv4 name server off loopback in $*, guest DNS goes to $fallback" >&2
  upstream=$fallback
fi

cat <<RULES
table inet framer_lan
delete table inet framer_lan
table inet framer_lan {
  chain dns {
    type nat hook output priority dstnat; policy accept;
    meta l4proto { tcp, udp } ip daddr $guest_dns th dport 53 dnat ip to $upstream
  }
  chain out {
    type filter hook output priority filter; policy accept;
    oifname "lo" accept
    ct state established,related accept
    meta l4proto { tcp, udp } ct original ip daddr $guest_dns th dport 53 accept
    meta l4proto { tcp, udp } ip daddr { 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 } reject
    meta l4proto { tcp, udp } ip6 daddr { fc00::/7, fe80::/10 } reject
  }
}
RULES
