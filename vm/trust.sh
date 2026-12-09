#!/usr/bin/env bash
# Mark a working dir trusted for Claude Code, so Claude starts there without
# its trust dialog. framer runs this in the VM before a --go run. Don't run
# it on the host, where other Claude sessions write the same file.
# usage: vm/trust.sh <dir>
#
# Claude keys trust on the git root. The permissions docs name
# projects[<root>].hasTrustDialogAccepted in ~/.claude.json as the way to
# trust one by hand.
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: trust.sh <dir>" >&2; exit 2; }
f=$HOME/.claude.json
lock=$f.lock
dir=$(realpath -m "$1")

# Claude takes this lock, a directory, before it writes the file, and reads
# the file again under it. Holding it while we write means a running session
# keeps our key. Claude treats a lock nobody has touched for 30 s as left
# over, so this does too.
got=false
for _ in $(seq 100); do
  if mkdir "$lock" 2>/dev/null; then
    got=true
    break
  fi
  age=$(($(date +%s) - $(stat -c %Y "$lock" 2>/dev/null || date +%s)))
  if ((age > 30)); then
    rmdir "$lock" 2>/dev/null || true
    continue
  fi
  sleep 0.1
done
if ! $got; then
  echo "trust.sh: another process held $lock for 10 s" >&2
  exit 1
fi

umask 077
tmp=$(mktemp "$f.framer.XXXXXX")
trap 'rm -f "$tmp"; rmdir "$lock"' EXIT
# shellcheck disable=SC2016 # $p is a jq variable
filter='.projects[$p].hasTrustDialogAccepted = true'
if [[ -s $f ]]; then
  jq --arg p "$dir" "$filter" "$f"
else
  jq -n --arg p "$dir" "$filter"
fi > "$tmp"
[[ -s $tmp ]]
# A rename, so Claude never reads half a file.
mv "$tmp" "$f"
