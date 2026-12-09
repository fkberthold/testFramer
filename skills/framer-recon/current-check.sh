#!/usr/bin/env bash
# Name each claim about what the code does today that no run backs.
# usage: current-check.sh <file> [file ...]
#
# In run 7 a brief's `current` option said an empty chat was absent by
# default. The code kept it in result.json either way, and a gate found it
# at T+40 (testFramer-own.119). So a claim about today's behavior quotes a
# run, or says it's unverified.
#
# A brief (a `## <key>` block in docs.md or picks.md) with an `If current:`
# or `If code:` line needs an `Evidence: ran ...` line, or `[claude]
# unverified` on that If line. An expectations entry `### char-<n>` needs a
# `Ran:` line, or `[claude] unverified` on its Claim.
#
# A `Message:` line names a message the code shows a user, as `<path:line>
# <channel> "<text>"`. Its entry is an expectation only when a doc backs it
# (testFramer-own.126), so its `Source:` must name a file other than the
# code that prints it. Prints one line per gap. Exits 1 if any, 0 if none,
# 2 on bad arguments.
set -euo pipefail

[[ $# -ge 1 ]] || { echo "usage: current-check.sh <file> [file ...]" >&2; exit 2; }

rc=0
for f in "$@"; do
  [[ -f $f ]] || { echo "current-check: no file $f" >&2; exit 2; }
  out=$(awk -v F="$f" '
    function flush() {
      if (key == "") return
      if (opt != "" && !ran && !tagged)
        printf "%s: %s: If %s: says what the code does today, with no Evidence: ran line and no [claude] unverified\n", F, key, opt
      if (chr && !ranline && !claimtag)
        printf "%s: %s: Claim says what the code does today, with no Ran: line and no [claude] unverified\n", F, key
      if (msg && mpath == "")
        printf "%s: %s: Message: names no path:line for the code that prints it\n", F, key
      else if (msg && (src == "" || src == mpath))
        printf "%s: %s: Message: has no doc behind it, since Source: is the code that prints it\n", F, key
    }
    function reset(k) { key = k; opt = ""; ran = 0; tagged = 0; chr = 0; ranline = 0; claimtag = 0; msg = 0; mpath = ""; src = "" }
    function path(s) { if (match(s, /[A-Za-z0-9_.\/-]+:[0-9]+/)) { s = substr(s, RSTART, RLENGTH); sub(/:[0-9]+$/, "", s); return s } return "" }
    /^#{2,3} / {
      flush()
      reset($2)
      if ($1 == "###" && $2 ~ /^char-[0-9]+$/) chr = 1
      next
    }
    {
      line = $0
      sub(/^[ \t]+/, "", line)
    }
    line ~ /^If (current|code):/ {
      o = line; sub(/^If /, "", o); sub(/:.*/, "", o)
      if (opt == "") opt = o
      if (line ~ /\[claude\] unverified/) tagged = 1
    }
    line ~ /^Evidence: ran / { ran = 1 }
    line ~ /^Ran: / { ranline = 1 }
    line ~ /^Message:/ { msg = 1; m = line; sub(/^Message:[ \t]*/, "", m); split(m, w, /[ \t]+/); mpath = path(w[1]) }
    line ~ /^Source:/ { s = line; sub(/^Source:[ \t]*/, "", s); src = path(s); if (src == "") src = s }
    line ~ /^Claim:/ && line ~ /\[claude\] unverified/ { claimtag = 1 }
    END { flush() }
  ' "$f")
  if [[ -n $out ]]; then
    printf '%s\n' "$out"
    rc=1
  fi
done
exit "$rc"
