#!/usr/bin/env bash
# Drop the guest's inode cache when it pins too many host fds
# (testFramer-own.213). A service in the VM runs it every 5 s.
#
# The Nix store reaches the guest over virtiofs with --cache=always. Each
# inode the guest keeps cached holds an fd open in virtiofsd on the host,
# and the guest kernel keeps them until memory runs short, which a 6 GB
# guest rarely sees. On 2026-12-06 virtiofsd held 523,643 of its 524,288
# fds, and ssh and every dynamically linked program in the VM failed. One
# walk of /nix/store three levels deep added 115,000 fds, and one drop of
# the cache released them all.
#
# The guest's fuse_inode slab count tracks virtiofsd's fds to within 0.1%,
# so the guest can tell when to drop without asking the host.
#
# usage: virtiofs-trim.sh [threshold]   default VIRTIOFS_TRIM_AT, else 150000
# VIRTIOFS_SLABINFO and VIRTIOFS_DROP_CACHES move the /proc files, for tests.
set -uo pipefail

at=${1:-${VIRTIOFS_TRIM_AT:-150000}}
slab=${VIRTIOFS_SLABINFO:-/proc/slabinfo}
drop=${VIRTIOFS_DROP_CACHES:-/proc/sys/vm/drop_caches}

count() { awk '$1 == "fuse_inode" { print $2; found = 1 } END { if (!found) print 0 }' "$slab"; }

n=$(count) || { echo "virtiofs-trim: can't read $slab" >&2; exit 1; }
if ((n < at)); then
  exit 0
fi
sync
# 2 drops dentries and inodes, not the page cache.
echo 2 > "$drop" || { echo "virtiofs-trim: can't write $drop" >&2; exit 1; }
echo "virtiofs-trim: $n cached virtiofs inodes, at or over $at, dropped to $(count)"
