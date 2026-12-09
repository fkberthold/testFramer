#!/usr/bin/env bash
# Take each test over the slow-test cap out of the fast suite runs.
# usage: slow-tests.sh <tree> <log> [<cap seconds>]
#
# Reads per-test times from a suite log: pytest's --durations lines, which
# sut-env.sh asks for, or go test -v's `--- PASS: TestX (1.20s)` lines. A
# pytest test's setup, call and teardown times add up. Each test over the cap
# goes in <tree>/.framer/slow.txt once, and sut-env.sh deselects the list
# like deselect.txt in every fast run. framer-recon-slow runs each one once
# in the background (testFramer-own.111). Prints one line per slow test:
#   SLOW: <id> | <seconds>s | over the <cap> s cap, <passed|failed>, left out of fast runs, runs once in the background
# The cap defaults to run.env's last SLOW_TEST_SECONDS, else 60. In
# rehearsal 1 a 170 s test ran 3 times and left the mutation run 2 minutes
# (testFramer-own.104).
set -euo pipefail

[[ $# -ge 2 ]] || { echo "usage: slow-tests.sh <tree> <log> [<cap seconds>]" >&2; exit 2; }
tree=$1 log=$2 cap=${3:-}
[[ -f $log ]] || { echo "slow-tests.sh: no log at $log" >&2; exit 1; }
if [[ -z $cap ]]; then
  cap=$(sed -n 's/^SLOW_TEST_SECONDS=\([0-9][0-9]*\).*/\1/p' "$tree/.framer/run.env" 2>/dev/null | tail -1 || true)
  cap=${cap:-60}
fi
[[ $cap =~ ^[0-9]+$ ]] || { echo "slow-tests.sh: cap must be whole seconds, got $cap" >&2; exit 2; }

slow=$(tr '\r' '\n' < "$log" | CAP=$cap awk '
  match($0, /^[[:space:]]*[0-9.]+s (setup|call|teardown)[[:space:]]+[^[:space:]]+/) {
    s = $1; sub(/s$/, "", s); id = $3
    if (!(id in t)) order[++n] = id
    t[id] += s; next
  }
  match($0, /^[[:space:]]*--- (PASS|FAIL|SKIP): [^[:space:]]+ \([0-9.]+s\)/) {
    id = $3; s = $4; gsub(/[()s]/, "", s)
    if (!(id in t)) order[++n] = id
    t[id] += s
    if ($2 == "FAIL:") bad[id] = 1
    next
  }
  /^(FAILED|ERROR) / { bad[$2] = 1 }
  END {
    for (i = 1; i <= n; i++) {
      id = order[i]
      if (t[id] > ENVIRON["CAP"] + 0)
        printf "%s\t%.1f\t%s\n", id, t[id], (id in bad ? "failed" : "passed")
    }
  }')
[[ -n $slow ]] || exit 0

list=$tree/.framer/slow.txt
touch "$list"
while IFS=$'\t' read -r id secs state; do
  grep -qxF -- "$id" "$list" || printf '%s\n' "$id" >> "$list"
  echo "SLOW: $id | ${secs}s | over the $cap s cap, $state, left out of fast runs, runs once in the background"
done <<<"$slow"
