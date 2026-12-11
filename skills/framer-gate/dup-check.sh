#!/usr/bin/env bash
# The gate's duplicate check (testFramer-own.174, deciding .134).
# usage: dup-check.sh ROOT ID [--covers]
#
# Each test a bead adds must add something over main: a mutant no test on
# main kills, or a SUT line or branch no test on main runs. A test with
# neither is redundant, and the gate sends the bead back. Tests are
# documentation, and a redundant one costs a reader and flatters the
# count. Run 9's kill matrix found 8 of 40 harness tests redundant.
#
# The new tests run alone under .framer/cover-run with trace.sh covers,
# from the bead's worktree at .framer/wt/ID. Main's footprint is the
# newest per-test report for each test on main, under .framer/logs/trace/
# and the per-merge .framer/logs/mutation/inc/covers/. Kills come from the
# kill check's .framer/logs/kill/ID.kills: a mutant a new test kills and no
# test on main does. A test main's reports don't cover can only make a new
# line look unique, so a gap there never sends a good test back.
#
# A test is redundant only when measured (testFramer-own.184). Run 10 sent
# back the one test that killed a boundary mutant, since the kill check
# never ran that mutant. A test with no new line or branch is redundant
# only when the kill check ran every mutant on its lines that main doesn't
# kill (the before run's killed rows and the check's old rows). Otherwise
# it prints unmeasured: and passes, and route.sh notes it in the gate log.
# A strict expected failure pins a bug and is never redundant. Nor is a
# test that catches a probe of checked decisions by an assert, as
# writer.py check logs it in .framer/logs/kill/ID.probes (testFramer-6ew.2).
#
# Prints one ok:, unmeasured: or redundant: line per new test. Exit 0 none
# is redundant, 1 one is, 2 a new test couldn't be measured.
#
# With --covers it only runs the new tests under coverage and stops. The
# kill check does that first, to pick the mutants on their lines
# (testFramer-own.193). covers.head records the branch's commit, and a
# later call on the same commit reuses those reports.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
[[ $# -eq 2 || ($# -eq 3 && $3 == --covers) ]] || { sed -n '3p' "$0" >&2; exit 2; }
ROOT=${1%/} ID=$2 only=${3:-}
[[ $ROOT == /* ]] || { echo "dup-check: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
FR=$ROOT/.framer WT=$ROOT/.framer/wt/$ID
L=$FR/logs/dup/$ID
TR=$here/../framer-run

if ! git -C "$ROOT" rev-parse -q --verify "bead/$ID" >/dev/null || [[ ! -d $WT ]]; then
  echo "dup-check: $ID adds no test, since it has no branch and worktree"; exit 0
fi
mkdir -p "$L"
changed=$(git -C "$ROOT" diff --name-only "main...bead/$ID")
python3 "$TR/trace.py" tests "$WT" 2>/dev/null |
  awk -F'\t' -v ch="$changed" 'BEGIN { n = split(ch, c, "\n"); for (i = 1; i <= n; i++) w[c[i]] = 1 } $1 in w' > "$L/new.tsv"
if [[ ! -s $L/new.tsv ]]; then echo "dup-check: $ID adds no test"; exit 0; fi
# The cover-test verb, else .framer/cover-run (testFramer-2fw.6).
if ! crun=$(bash "$here/../framer-verbs/verbs.sh" cmd "$ROOT" cover-run 2>"$L/cover-run.why"); then
  echo "dup-check: no cover-test verb or .framer/cover-run, so new tests can't be measured against main. Skipped.$(sed 's/^/ /' "$L/cover-run.why")"; exit 0
fi
# The worktree's copy of each new test file, run from the main checkout.
sed "s|^|.framer/wt/$ID/|" "$L/new.tsv" > "$L/tests.tsv"
head=$(git -C "$ROOT" rev-parse "bead/$ID")
if [[ ! -s $L/covers.tsv || $(cat "$L/covers.head" 2>/dev/null) != "$head" ]]; then
  rm -f "$L/covers.head"
  # A bead that changes support code runs its new tests with its own copy.
  sup=()
  grep -q '^harness/support/' <<<"$changed" && sup=(--support "$WT/harness")
  bash "$TR/trace.sh" covers "$ROOT" --run "$crun" --tests "$L/tests.tsv" --logs "$L" "${sup[@]}" > "$L/covers.log" 2>&1
  echo "$head" > "$L/covers.head"
fi
[[ -z $only ]] || exit 0
python3 "$here/dupcheck.py" "$ROOT" "$ID" "$L"
