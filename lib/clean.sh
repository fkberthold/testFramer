#!/usr/bin/env bash
# List the VM's old working repos and copies with their sizes, or remove the
# ones named (testFramer-own.211). `framer clean` runs it in the VM over
# stdin.
#
# usage: clean.sh            list them, biggest first
#        clean.sh NAME...    remove exactly these, each as the list names it
#        clean.sh --nix      collect the VM's nix garbage
#
# It lists each folder under ~/repos and each other folder in the home but
# the rig (testFramer), repos, Downloads and dot folders, and each replay
# under ~/replays. Checkpoints stay out: checkpoint.sh drop removes those.
# A folder with .framer/sut.env is a working repo, any other a copy. It
# removes nothing unless named, and refuses the whole call when any name
# isn't on the list or a process works inside one. Run 11's VM ended at 95% disk, with about
# 12 GB of replay copies.
set -uo pipefail
cd "$HOME" || exit 2

entries() {
  local d
  for d in repos/*/ replays/*/ */; do
    d=${d%/}
    [[ -d $d && ! -L $d ]] || continue
    # checkpoint.sh drop removes checkpoints, one by name.
    case $d in testFramer|repos|replays|checkpoints|Downloads) continue ;; esac
    printf '%s\n' "$d"
  done
}

human() {
  local kb=$1
  if ((kb >= 1048576)); then
    awk -v k="$kb" 'BEGIN { printf "%.1f GB", k / 1048576 }'
  elif ((kb >= 1024)); then
    awk -v k="$kb" 'BEGIN { printf "%.1f MB", k / 1024 }'
  else
    printf '%s KB' "$kb"
  fi
}

# A process whose working dir is inside the folder.
in_use() {
  local p want
  want=$(cd "$1" && pwd -P)
  for p in /proc/[0-9]*/cwd; do
    case $(readlink "$p" 2>/dev/null) in "$want"|"$want"/*) return 0 ;; esac
  done
  return 1
}

list() {
  local kb d kind days now
  df -Pk "$HOME" | awk 'NR == 2 { printf "disk: %.1f GB free of %.1f GB (%s used) at %s\n", $4 / 1048576, $2 / 1048576, $5, $6 }'
  now=$(date +%s)
  entries | tr '\n' '\0' | xargs -0 -r -P 2 -n 1 du -sk 2>/dev/null | sort -rn |
    while read -r kb d; do
      kind=copy
      [[ -f $d/.framer/sut.env ]] && kind='working repo'
      days=$(( (now - $(stat -c %Y "$d")) / 86400 ))
      printf '  %9s  %-28s  %-12s  %s days old\n' "$(human "$kb")" "$d" "$kind" "$days"
    done
  echo "framer clean NAME... removes only the names you give, as listed here"
}

remove() {
  local all name bad=0 kb freed=0
  all=$(entries)
  for name in "$@"; do
    if [[ -z $name ]] || ! grep -qxF -- "$name" <<<"$all"; then
      echo "clean: '$name' isn't on the list. Run framer clean to see it" >&2
      bad=1
    elif in_use "$name"; then
      echo "clean: $name is in use by a running process, so it stays" >&2
      bad=1
    fi
  done
  ((bad == 0)) || { echo "clean: removed nothing" >&2; return 1; }
  for name in "$@"; do
    kb=$(du -sk "$name" 2>/dev/null | cut -f1)
    chmod -R u+w "$name" 2>/dev/null
    if find "$name" -depth -delete 2>/dev/null; then
      echo "removed $name, $(human "${kb:-0}")"
      freed=$((freed + ${kb:-0}))
    else
      echo "clean: couldn't remove all of $name, see what's left with ls -la ~/$name" >&2
      bad=1
    fi
  done
  echo "freed $(human "$freed")"
  df -Pk "$HOME" | awk 'NR == 2 { printf "disk: %.1f GB free of %.1f GB (%s used)\n", $4 / 1048576, $2 / 1048576, $5 }'
  return "$bad"
}

# The VM's /nix/store is an overlay: the host's store, read only, under a
# layer on the VM's disk. Collecting can't touch the host, and only frees
# what the VM built or fetched itself. On 2026-12-07 it took the disk from
# 13 to 30 GB free, and the working repos' devbox shells still loaded, since
# their profiles are roots. Frank allows it without asking.
nixgc() {
  local before after
  before=$(df -Pk "$HOME" | awk 'NR == 2 { print $4 }')
  ${CLEAN_NIX_GC:-sudo nix-collect-garbage -d} 2>&1 | tail -n 1
  after=$(df -Pk "$HOME" | awk 'NR == 2 { print $4 }')
  echo "disk: $(human "$before") free before, $(human "$after") after. Paths from the host's store only hide in the VM, so nix's own count runs high"
}

if (($# == 0)); then list
elif [[ $1 == --nix && $# -eq 1 ]]; then nixgc
else remove "$@"; fi
