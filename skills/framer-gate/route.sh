#!/usr/bin/env bash
# Decide whether a checked bead merges on its own or goes to Frank's live
# read (testFramer-own.120). The rule is to release only software Frank
# understands. A test or capability whose scripted checks all pass merges
# on its own, and Frank reads it later from BUILD.md's read queue, where
# capabilities come first (.170).
#
# usage: route.sh --bead F --tests F --brief F --outside F
#          [--stakes F] [--origin F] [--kill F] [--dup F] [--unattended]
#
#   --bead     bd show <id> --json
#   --tests    provenance.py check's output
#   --brief    check-brief.sh's output
#   --outside  each changed path outside the bead's Files line, one a line
#   --stakes   recon/stakes.md, whose RISK: line names the risk modules
#   --origin   bd show --json of the bead this one reworks after a merge
#   --kill     framer.sh kill-check's output
#   --dup      dup-check.sh's output
#   --unattended  no one is at the gate. Routes as attended since .170
#
# Prints one "stop: <reason>" line per reason to stop, then one "note:"
# line per fact the gate log should keep, then "route: auto" (exit 0) or
# "route: live" (exit 1). Exit 2 when it couldn't run.
set -uo pipefail

bead='' tests='' brief='' outside='' stakes='' origin='' kill='' dup=''
while [[ $# -gt 0 ]]; do
  case $1 in
    --bead) bead=$2; shift ;;
    --tests) tests=$2; shift ;;
    --brief) brief=$2; shift ;;
    --outside) outside=$2; shift ;;
    --stakes) stakes=$2; shift ;;
    --origin) origin=$2; shift ;;
    --kill) kill=$2; shift ;;
    --dup) dup=$2; shift ;;
    --unattended) ;;
    *) sed -n '8,9p' "$0" >&2; exit 2 ;;
  esac
  shift
done
for f in "$bead" "$tests" "$brief" "$outside"; do
  [[ -n $f && -f $f ]] || { echo "route.sh: missing input ${f:-file}" >&2; sed -n '8,9p' "$0" >&2; exit 2; }
done

stops=() notes=()
stop() { stops+=("$1"); }
note() { notes+=("$1"); }

b() { jq -r ".[0] | $1" "$bead"; }
labels=$(b '(.labels // []) | join(" ")')
has() { [[ " $labels " == *" $1 "* ]]; }

# A check that skips or warns, or didn't pass.
if ! grep -q '^ok:' "$tests"; then
  stop "check-tests didn't pass: $(grep -v '^\(xfail\|char\|skip\|backed\|unbacked\|unclear\|fromsut\|settled\):' "$tests" | head -1)"
fi
while IFS= read -r l; do stop "check-tests skipped: ${l#skip: }"; done < <(grep '^skip:' "$tests")
# A capability whose red-run proof failed stops live, as before .170.
if ! grep -q '^ok: brief matches' "$brief"; then
  what="check-brief failed"
  has capability && what="capability's red-run proof failed"
  stop "$what: $(grep -E '^(mismatch|brief):' "$brief" | paste -sd ' ' -)"
fi
while IFS= read -r l; do stop "check-brief warned: $l"; done < <(grep '^far over budget:' "$brief")

if [[ -s $outside ]]; then
  stop "files outside the Files line: $(sed '/^$/d' "$outside" | paste -sd ',' - | sed 's/,/, /g')"
fi

# The orchestrator labels a bead concern, with a "[claude] concern:" note.
if has concern; then
  stop "orchestrator concern: $(b '.notes // ""' | sed -n 's/^\[claude\] concern:[[:space:]]*//p' | tail -1)"
fi

# A strict expected failure pins a real bug, so Frank should know of it.
while IFS= read -r l; do
  l=${l#xfail: }
  stop "strict expected failure, pins a real bug: ${l%%: strict*}"
done < <(grep '^xfail:' "$tests")

# A spec test no cited oracle backs, or one the script can't judge
# (testFramer-own.121). One backing entry is enough (.163), and
# provenance.py makes that call. Frank decided these stop and ask.
while IFS= read -r l; do
  l=${l#unbacked: }
  stop "spec test its oracle doesn't back: ${l%%: *} (${l#*: })"
done < <(grep '^unbacked:' "$tests")
while IFS= read -r l; do
  l=${l#unclear: }
  stop "oracle unclear: ${l%%: *} (${l#*: })"
done < <(grep '^unclear:' "$tests")
# A cited standard definition is an oracle when the test computes the
# expected value itself (testFramer-6ew.6). One computed by the SUT, by a
# harness module that imports it, or by the library call the SUT makes for
# that value stops, since an expected value never comes from the SUT [frank].
while IFS= read -r l; do
  l=${l#fromsut: }
  stop "expected value comes from the SUT: ${l%%: *} (${l#*: })"
done < <(grep '^fromsut:' "$tests")
while IFS= read -r l; do
  l=${l#backed: }
  why=${l#*: }
  note "${l%%: *} rests on ${why%%, computed in the test by *}, computed in the test by ${why#*, computed in the test by }"
done < <(grep '^backed: .*: definition .*, computed in the test by ' "$tests")

# A characterization test in a high-risk area: its Driver cites Frank's
# stake, or its Driver or the bead's Proof or Target line names a module on
# the stakes lane's RISK: line.
risk=''
if [[ -n $stakes && -f $stakes ]]; then
  risk=$(awk '/^---/ { exit } /^RISK:/ { sub(/^RISK:[[:space:]]*/, ""); print; exit }' "$stakes" |
    tr ',' '\n' | sed -E 's/^[[:space:]]+|[[:space:]]+$//; s|^sut/||' | sed '/^$/d')
fi
lines=$(b '.description // ""' | sed -n 's/^\(Proof\|Target\):[[:space:]]*//p')
# A survivor bead merges on its checks (.134, decided 2026-12-05): every
# mutant its Driver names dies to a test it added, its tests clear the
# value bar (check-tests ok), and every line of the duplicate check is ok.
# Then its characterization tests don't stop it. Every other stop stands.
mids=$(b '.description // ""' | sed -n 's/^Driver:[[:space:]]*//p' | head -n 1 | tr ',' '\n' |
  sed -nE 's/^[[:space:]]*survivor ([^[:space:]]+)[[:space:]]*$/\1/p')
surv=''
if [[ -n $mids && -f $kill && -f $dup ]] && grep -q '^ok:' "$tests" && ! grep -q '^survived' "$kill" &&
  grep -q '^ok:' "$dup" && ! grep -v -e '^ok:' -e "^dup-check: main's footprint" "$dup" | grep -q .; then
  surv=1
  while IFS= read -r m; do
    grep -qF "killed $m by " "$kill" || surv=''
  done <<<"$mids"
fi
waived=''
while IFS= read -r l; do
  l=${l#char: }
  test=${l%%: Driver *}
  driver=${l#*: Driver }
  why=''
  if [[ $driver =~ (^|[,[:space:]])stake\ ([0-9]+) ]]; then
    why="Driver cites stake ${BASH_REMATCH[2]}"
  else
    while IFS= read -r m; do
      [[ -n $m ]] || continue
      if [[ $driver == *"$m"* || $lines == *"$m"* ]]; then why="$m is a risk module"; break; fi
    done <<<"$risk"
  fi
  [[ -z $why ]] && continue
  if [[ -n $surv ]]; then waived=1; else stop "characterization test in a high-risk area: $test ($why)"; fi
done < <(grep '^char:' "$tests")
# A characterization test whose char entries Frank answered current is spec
# in fact, so it doesn't stop (testFramer-y7l). The log says so.
while IFS= read -r l; do note "${l#settled: }"; done < <(grep '^settled:' "$tests")
[[ -z $waived ]] || note "survivor bead merges on its checks (.134): its new tests kill $(paste -sd, <<<"$mids" | sed 's/,/, /g'), clear the value bar and add something over main"

# A new test the duplicate check couldn't judge for kills merges, and the
# gate log says so (testFramer-own.184).
if [[ -f $dup ]]; then
  while IFS= read -r l; do note "not measured: ${l#unmeasured: }"; done < <(grep '^unmeasured:' "$dup")
fi

# A second rework of the same bead, counting the original's reworks after
# merge when this bead is a fix bead.
n=$(b '.notes // ""' | grep -c '^\[\(frank\|claude\)\] rework')
if [[ -n $origin && -f $origin ]]; then
  n=$(( n + $(jq -r '.[0].notes // ""' "$origin" | grep -c '^\[\(frank\|claude\)\] rework') ))
fi
(( n < 2 )) || stop "second rework of this bead ($n reworks)"

for s in "${stops[@]}"; do echo "stop: $s"; done
for s in "${notes[@]}"; do echo "note: $s"; done
if (( ${#stops[@]} )); then echo "route: live"; exit 1; fi
echo "route: auto"
