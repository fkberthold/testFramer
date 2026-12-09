#!/usr/bin/env bats
# skills/framer-run/docs-check.py against a small .framer that passes, and
# copies of it with one planted defect each. The checker may call bd for
# bead ids, so HOME is isolated.

setup() {
  load helpers
  isolate_home
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  W="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$W"
  cp -R "$BATS_TEST_DIRNAME/docs/framer" "$W/.framer"
  cp -R "$BATS_TEST_DIRNAME/docs/sut" "$W/sut"
  mkdir -p "$W/.framer/templates"
  cp "$ROOT"/templates/framer/templates/*.md "$W/.framer/templates/"
  F=$W/.framer
}

check() { python3 "$ROOT/skills/framer-run/docs-check.py" "$F" "$@"; }

# Replace the first line holding $2 in doc $1 with $3.
plant() {
  OLD=$2 NEW=$3 python3 -c '
import os, sys
p = sys.argv[1]
s = open(p).read()
assert os.environ["OLD"] in s, os.environ["OLD"]
open(p, "w").write(s.replace(os.environ["OLD"], os.environ["NEW"], 1))' "$F/$1.md"
}

@test "clean: the sample RECON.md and BUILD.md pass" {
  run check RECON BUILD
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "missing: a doc not written yet, and an unknown doc name" {
  run check PRESENT
  [ "$status" -eq 1 ]
  [ "$output" = "PRESENT.md:1: not written yet" ]
  run check NOTES
  [ "$status" -eq 2 ]
}

@test "links: a missing file, a line past the end, a directory and an unknown heading" {
  plant RECON '[coverage](recon/coverage.md#L3)' '[coverage](recon/cover.md)'
  plant RECON '[orders.py:2](../sut/orders.py#L2)' '[orders.py:9](../sut/orders.py#L9) [dir](recon/) [up](#nowhere)'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"recon/cover.md doesn't exist"* ]]
  [[ "$output" == *"../sut/orders.py#L9: the file has 4 lines"* ]]
  [[ "$output" == *"recon/ is a directory"* ]]
  [[ "$output" == *"#nowhere matches no heading"* ]]
}

@test "links: a heading in another doc must exist, and a link may not leave the repo" {
  plant RECON '[mutation](recon/mutation.md)' '[mutation](BUILD.md#coverage-gain) [x](BUILD.md#nope) [y](../../etc.md)'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" != *"BUILD.md#coverage-gain"* ]]
  [[ "$output" == *"BUILD.md#nope: no heading #nope in BUILD.md"* ]]
  [[ "$output" == *"leaves the working repo"* ]]
}

@test "bead ids: a bare id fails, a plain name with the id in parentheses passes" {
  plant RECON 'The One-command runner (cap-entry) comes first' 'cap-entry comes first, then framer-e2e'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"bare bead id cap-entry"* ]]
  [[ "$output" == *"bare bead id framer-e2e"* ]]
  # A short id with no hyphen, like e2e, is also a layer name, so it passes.
  [[ "$output" != *"bare bead id e2e"* ]]
}

@test "bead ids: code, link targets, file names and Terms may hold ids" {
  plant RECON 'The One-command runner (cap-entry) comes first' 'See `framer-e2e`, [brief](plan.json) and framer-e2e-red.log, first'
  printf -- '- **cap-entry:** The one-command runner.\n' >> "$F/RECON.md"
  run check RECON
  [ "$status" -eq 0 ]
}

@test "themes: a failure count needs themes with counts that add up" {
  plant RECON '18 passed, 2 failed: port clash 2' '18 passed, 3 failed: port clash 2'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"'3 failed' gives no themes with counts that add up to 3"* ]]
}

@test "themes: the row's note can carry them, and 0 needs none" {
  plant RECON '18 passed, 2 failed: port clash 2' '18 passed, 0 errors, 3 skipped'
  plant RECON '- **Its own test suite:** The port clash came from a second run on port 8000.' '- **Its own test suite:** Skips by theme: no database 2, slow marker 1.'
  run check RECON
  [ "$status" -eq 0 ]
}

# testFramer-d72: Rehearsal 1 rendered "  - nuitka missing 1: sut-config, not
# a SUT bug" under the suite's note, copied from docs.md's example. A note
# says its themes in its own sentence.
@test "notes: a nested list in a row note fails" {
  plant RECON '- **Its own test suite:** The port clash came from a second run on port 8000.' "$(printf -- '- **Its own test suite:** The port clash came from a second run.\n\n  - port clash 2: a second run on port 8000')"
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"note 'Its own test suite' holds a nested list. Put its themes in the note's sentence"* ]]
}

# The suite's glance row from recon/tests.md's FAILED lines and the fail-
# picks: Failed while a real failure is left, Risk while only sut-config
# ones are, and every open fail- pick named.
suite_failed() {
  mkdir -p "$F/recon"
  printf 'STATUS: done\nLINE: EXISTING: 1 file\n%s\n---\nevidence\n' "$1" > "$F/recon/tests.md"
  plant RECON '| Its own test suite | 18 passed, 2 failed: port clash 2 | [coverage](recon/coverage.md) |' \
    "| Its own test suite | $2 | [tests](recon/tests.md) |"
  plant RECON '**Passed** | Its own test suite' "**$3** | Its own test suite"
}

pick_block() {
  printf '\n## %s\nQ: q\nOptions: deselect, keep\nTest: %s\nEvidence: e (recon/tests.md)\nRec: deselect [claude]\nPick: %s\n' "$1" "$2" "$3" >> "$F/picks.md"
}

@test "suite row: only sut-config failures left reads Risk, not Failed" {
  suite_failed 'FAILED: tests/t.py::test_token | sut-config | CI secret TALLY_TOKEN, ci.yml:20 | deselect, keep (rec deselect)' \
    '18 passed, 1 failed: no CI secret 1, pick fail-test_token open' Failed
  pick_block fail-test_token tests/t.py::test_token ''
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"row 'Its own test suite' says Failed, but every failure left is sut-config. Use Risk"* ]]
  plant RECON '**Failed** | Its own test suite' '**Risk** | Its own test suite'
  run check RECON
  [ "$status" -eq 0 ]
}

@test "suite row: a real failure left reads Failed" {
  suite_failed 'FAILED: tests/t.py::test_sum | real | sum drops the last row' \
    '18 passed, 1 failed: last row dropped 1, pick fail-test_sum open' Risk
  pick_block fail-test_sum tests/t.py::test_sum ''
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"row 'Its own test suite' says Risk, but a real failure is left. Use Failed"* ]]
}

@test "suite row: an open fail- pick must be named, a deselected one needn't" {
  suite_failed 'FAILED: tests/t.py::test_token | sut-config | CI secret TALLY_TOKEN, ci.yml:20 | deselect, keep (rec deselect)' \
    '18 passed, 1 failed: no CI secret 1' Risk
  pick_block fail-test_token tests/t.py::test_token ''
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"the open pick fail-test_token isn't named"* ]]
  sed -i 's/^Pick: $/Pick: deselect [frank]/' "$F/picks.md"
  plant RECON '18 passed, 1 failed: no CI secret 1' '18 passed, 1 deselected: no CI secret 1'
  plant RECON '**Risk** | Its own test suite' '**Passed** | Its own test suite'
  run check RECON
  [ "$status" -eq 0 ]
}

# testFramer-own.104: mechanics are defaults, shown as Default rows, and a
# test over the slow-test cap is named with its time.
@test "status: a default reads Default in User's answers" {
  plant RECON 'None asked yet.' "$(printf '%s\n' 'One default and no open pick.' '' \
    '| Status | Question | Options | Recommended and picked | Based on | Confirm |' \
    '|---|---|---|---|---|---|' \
    '| **Default** | How we measure coverage | pytest-cov | pytest-cov, default | no SUT edit, follows the CLI | [coverage](recon/coverage.md) |' '' \
    '- **How we measure coverage:** Frank changes it by saying so.')"
  run check RECON
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "suite row: each slow test must be named, with or without failures" {
  mkdir -p "$F/recon"
  printf 'STATUS: done\nSLOW: tests/test_big.py::test_slow_corpus | 5.1s | over the 3 s cap, passed, deselected from later runs\n---\nevidence\n' > "$F/recon/tests.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"slow test test_slow_corpus isn't named. Say it's deselected, with its time"* ]]
  plant RECON '18 passed, 2 failed: port clash 2' '18 passed, 2 failed: port clash 2, test_slow_corpus 5.1s over the cap not run'
  run check RECON
  [[ "$output" != *"slow test"* ]]
}

# testFramer-own.111: framer-recon-slow runs each slow test once in the
# background. RECON shows its state, then its result. BUILD and PRESENT
# never call a slow test passing unless the wrap rerun passed it.
slow_tests_md() {
  mkdir -p "$F/recon"
  printf 'STATUS: done\nSLOW: tests/test_big.py::test_slow_corpus | 5.1s | over the 3 s cap, failed, left out of fast runs, runs once in the background\n---\nevidence\n' > "$F/recon/tests.md"
}

@test "slow run: RECON shows it pending while it runs" {
  slow_tests_md
  printf 'STATUS: running\nUPDATED: 14:05\nLINE: SLOW RUN: pending, 1 slow test, waits for the mutation run\n---\n' > "$F/recon/slow.md"
  plant RECON '18 passed, 2 failed: port clash 2' '18 passed, 2 failed: port clash 2, test_slow_corpus 5.1s left out'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"the slow run's state isn't shown. Say slow run pending"* ]]
  plant RECON 'test_slow_corpus 5.1s left out' 'test_slow_corpus 5.1s left out, slow run pending'
  run check RECON
  [[ "$output" != *"slow run"* ]]
}

@test "slow run: RECON names each result once it lands" {
  slow_tests_md
  printf 'STATUS: done\nUPDATED: 14:20\nLINE: SLOW RUN: 1 of 1 passed, 1 fixed by devbox add lz4, coverage merged\nRESULT: tests/test_big.py::test_slow_corpus | fixed | 5.3s | devbox add lz4 | .framer/logs/slow-run-2.log\n---\n' > "$F/recon/slow.md"
  plant RECON '18 passed, 2 failed: port clash 2' '18 passed, 2 failed: port clash 2, test_slow_corpus 5.1s left out, slow run pending'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"the slow run's result for test_slow_corpus isn't shown. Say fixed, from recon/slow.md"* ]]
  plant RECON 'test_slow_corpus 5.1s left out, slow run pending' 'test_slow_corpus fixed by the slow run, then passed in 5.3s'
  run check RECON
  [[ "$output" != *"slow run"* ]]
}

@test "slow run: BUILD says not run at wrap unless the wrap rerun ran it" {
  slow_tests_md
  printf 'STATUS: done\nRESULT: tests/test_big.py::test_slow_corpus | passed | 5.3s | none | x.log\n---\n' > "$F/recon/slow.md"
  plant BUILD '1 test, exit 0 |' '1 test, exit 0. test_slow_corpus passed |'
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"slow test test_slow_corpus must read not run at wrap"* ]]
  plant BUILD 'test_slow_corpus passed' 'test_slow_corpus not run at wrap'
  run check BUILD
  [[ "$output" != *"slow test"* ]]
  printf 'WRAP: tests/test_big.py::test_slow_corpus | passed | 5.4s | .framer/logs/slow-wrap.log\n' >> "$F/recon/slow.md"
  plant BUILD 'test_slow_corpus not run at wrap' 'test_slow_corpus passed at wrap'
  run check BUILD
  [[ "$output" != *"slow test"* ]]
}

@test "themes: a paragraph's count and a conflict count need them too" {
  plant RECON 'None found.' 'Recon found 2 conflicts.'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"'2 conflicts' gives no themes"* ]]
  plant RECON 'Recon found 2 conflicts.' 'Recon found 2 conflicts: retry wait 1, CLI syntax 1.'
  run check RECON
  [ "$status" -eq 0 ]
}

# A rendered note quotes a capability's summary, and run 12's quoted the
# runner's own line, "harness: FAIL, 1 of 1 layers failed: unit".
@test "themes: a count inside a quoted message is the program's words and needs none" {
  plant RECON 'None found.' 'The runner then prints "harness: FAIL, 1 of 1 layers failed: unit".'
  run check RECON
  [ "$status" -eq 0 ]
  plant RECON '"harness: FAIL, 1 of 1 layers failed: unit"' 'harness: FAIL, 1 of 1 layers failed: unit'
  run check RECON
  [[ "$output" == *"'1 layers failed' gives no themes"* ]]
}

@test "themes: a number after a colon is a file line, not a count (testFramer-own.252)" {
  # Run demo-qs-1's BUILD.md:177 Red row, which docs-check read as 88 skips.
  plant RECON 'None found.' 'The break was sut/orders.py:88 skip the empty check.'
  run check RECON
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "notes: a row without a note, a note for no row, and a note that restates the row" {
  plant RECON '- **Maturity:** Risk modules sit at 50.0%, under the 70% line.' '- **Maturity level:** thin: 70.0% of lines'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"row 'Maturity' has no note"* ]]
  [[ "$output" == *"note 'Maturity level' matches no row"* ]]
  plant RECON '- **Maturity level:** thin: 70.0% of lines' '- **Maturity:** thin: 70.0% of lines'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"note 'Maturity' restates the row"* ]]
}

@test "notes: Sources tables need none" {
  run check RECON
  [ "$status" -eq 0 ]
  grep -q '^| \[report.md\]' "$F/RECON.md"
}

@test "order: a moved section, a missing one and a wrong title" {
  plant RECON '## Shape' '## Library shape'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"section 'Library shape' where the template has 'Shape'"* ]]
  plant RECON '# Recon: kiosk' '# Kiosk recon'
  run check RECON
  [[ "$output" == *"title should start 'Recon:'"* ]]
}

@test "order: Terms must come last" {
  sed -i '/^## Terms/,$d' "$F/RECON.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"section 'Terms' is missing"* ]]
  [[ "$output" == *"the last section isn't ## Terms"* ]]
}

@test "tables: columns out of the template's order, a status that isn't a bold word or isn't listed" {
  plant RECON '| Status | Measure | Fact | Confirm |' '| Status | Fact | Measure | Confirm |'
  plant RECON '| **Found** | Mutation |' '| Found | Mutation |'
  plant RECON '| **Passed** | Its own test suite |' '| **Great** | Its own test suite |'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"columns Status | Fact | Measure | Confirm aren't the template's"* ]]
  [[ "$output" == *"status cell isn't a bold word"* ]]
  [[ "$output" == *"status 'Great' isn't one of docs.md's words"* ]]
}

@test "glance: the at-a-glance table must come first and fit 12 rows" {
  row='| **Done** | Extra | one fact | [gain.md](gain.md) |'
  for i in $(seq 1 11); do sed -i "s/^| \*\*Done\*\* | Maturity |/$row\n&/" "$F/RECON.md"; done
  run check RECON
  [[ "$output" == *"the at-a-glance table has 13 rows, 12 at most"* ]]
}

@test "placeholders and the template comment must go" {
  plant RECON '# Recon: kiosk' "$(printf '<!--\nformat\n-->\n# Recon: <SUT name>')"
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"starts with the template's comment"* ]]
  [[ "$output" == *"a template placeholder is left"* ]]
}

@test "numbers: RECON shows the maturity class and the mutation result" {
  plant RECON 'thin: 70.0% of lines' 'slim: 70.0% of lines'
  plant RECON 'The suite is thin, and mutation killed 6 of 16.' 'The suite is small.'
  plant RECON '6 of 16 killed, 10 survived' 'some killed'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"the maturity class 'thin' from recon/coverage.md isn't shown"* ]]
  [[ "$output" == *"the mutation result 6 of 16 killed isn't shown"* ]]
}

@test "numbers: BUILD shows gain.md's before, after and harness alone" {
  plant BUILD '70.0% before, 90.0% after, 60.0% alone' 'better'
  plant BUILD '70.0% before, 90.0% after.' 'more.'
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"70.0% from gain.md isn't shown"* ]]
  [[ "$output" == *"90.0% from gain.md isn't shown"* ]]
  [[ "$output" == *"60.0% from gain.md isn't shown"* ]]
}

@test "numbers: BUILD shows gain.md's branches before and after" {
  printf '\n## Branches\n\nBranches: 55.0%% before, 75.0%% after, +20.0 points.\n' >> "$F/gain.md"
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"55.0% branches from gain.md isn't shown"* ]]
  [[ "$output" == *"75.0% branches from gain.md isn't shown"* ]]
}

@test "trace: with harness/TRACE.md, BUILD links it" {
  mkdir -p "$W/harness"
  printf '# Why each test exists\n' > "$W/harness/TRACE.md"
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"harness/TRACE.md exists, so link it as ../harness/TRACE.md"* ]]
}

@test "templates: each doc template opens with its format comment and ends with Terms" {
  for d in RECON BUILD PRESENT; do
    t=$ROOT/templates/framer/templates/$d.md
    head -1 "$t" | grep -q '^<!--'
    grep -q 'framer-run/docs.md' "$t"
    [ "$(grep '^## ' "$t" | tail -1)" = "## Terms" ]
    grep -q "^# $(sed -n 's/^# \([A-Za-z]*\):.*/\1/p' "$t"):" "$t"
  done
}

# testFramer-own.112: every open pick is a decision brief, an intent pick
# also quotes the doc and the code and rates the intent evidence, and
# RECON.md's User's answers note carries it. A pick never offers one option.
intent_block() {
  cat >> "$F/picks.md" <<'MD'

## intent-doc-1
Kind: intent
Q: Can a customer order more than 5 at once?
Terms: `qty` is the number of items in one order. `ValueError` is Python's error for a bad value.
Doc: "An order holds at most 10 items." (sut/README.md:4)
Code: `if qty > 5: raise ValueError("qty")` (sut/orders.py:2) refuses 6 to 10.
Intent: medium. The error names the limit, but the README says 10. (expectations doc-1)
Options: doc, code, ask
If doc: tests assert an order of 8 succeeds. A user sees the order placed. Risk: tests fail today.
If code: tests assert an order of 8 is refused. A user sees an error. Risk: locks in a limit the docs deny.
If ask: no test asserts the limit. A user sees no change. Risk: the limit goes untested.
Evidence: sut/README.md:4 against sut/orders.py:2 (expectations doc-1)
Rec: ask [claude]
Why: The doc and the code disagree, and no commit says which moved on purpose. Frank can ask the people watching.
Unanswered: it stays open, and no test asserts either side.
Pick:
MD
  plant RECON 'None asked yet.' "$(printf '%s\n' 'One open pick.' '' \
    '| Status | Question | Options | Recommended and picked | Based on | Confirm |' \
    '|---|---|---|---|---|---|' \
    '| **Decide** | Order size limit | doc, code, ask | ask | README against orders.py | [picks.md](picks.md) |' '' \
    '- **Order size limit:** Pick intent-doc-1. The doc says "An order holds at most 10 items." The code refuses 6 to 10.')"
}

@test "picks: a full intent brief with its note in User's answers passes" {
  intent_block
  run check RECON
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "picks: an intent brief missing a part names each one" {
  intent_block
  sed -i -e '/^Terms:/d' -e '/^Doc:/d' -e '/^Why:/d' -e '/^Unanswered:/d' -e '/^If code:/d' "$F/picks.md"
  sed -i 's/^Code: .*/Code: it refuses 6 to 10/; s/^Intent: medium/Intent: probably/' "$F/picks.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"picks.md:"*": intent-doc-1 has no Terms line. Explain each flag, idiom and language term in plain words"* ]]
  [[ $output == *"intent-doc-1 has no Doc line. Quote the doc's words with a path, or say none found and what was searched"* ]]
  [[ $output == *"intent-doc-1: the Code line quotes no path:line"* ]]
  [[ $output == *"intent-doc-1: the Intent line starts with high, medium or low"* ]]
  [[ $output == *"intent-doc-1 has no If code: line. Say what tests assert, what a user sees and the risk"* ]]
  [[ $output == *"intent-doc-1 has no Why line. Give the reasoning in 2 or 3 sentences"* ]]
  [[ $output == *"intent-doc-1 has no Unanswered line. Say what happens if Frank doesn't answer"* ]]
}

@test "picks: an If line needs the assertion, the user's view and the risk, and Why 2 or 3 sentences" {
  intent_block
  sed -i 's/^If doc: .*/If doc: the order works./; s/^Why: .*/Why: Ask./' "$F/picks.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"intent-doc-1: If doc: says no assert, user and Risk:. Say what tests assert, what a user sees and the risk"* ]]
  [[ $output == *"intent-doc-1: the Why line gives 1 sentence. Give 2 or 3"* ]]
}

@test "picks: an open pick with one option fails, and so does a Rec that isn't an option" {
  pick_block fail-test_token tests/t.py::test_token ''
  sed -i 's/^Options: deselect, keep$/Options: deselect/' "$F/picks.md"
  intent_block
  sed -i 's/^Rec: ask/Rec: maybe/' "$F/picks.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"fail-test_token offers 1 option. A pick needs two or more"* ]]
  [[ $output == *"intent-doc-1: Rec maybe isn't one of its options"* ]]
}

@test "picks: a stakes pick needs its brief, without the Doc and Code lines" {
  printf '\n## cut\nKind: stakes\nQ: Which layers, and how far?\nTerms: e2e means one run through the whole CLI.\nOptions: e2e+2unit, e2e\nIf e2e+2unit: the plan builds one e2e and 2 unit tests. Risk: tight on time.\nIf e2e: the plan builds one e2e test. Risk: the parser goes untested.\nEvidence: 60 min left (run.env)\nRec: e2e+2unit [claude]\nWhy: Two unit tests fit the time. The parser is the top risk.\nUnanswered: the plan takes the rec.\nPick:\n' >> "$F/picks.md"
  plant RECON 'None asked yet.' "$(printf '%s\n' 'One open pick.' '' \
    '| Status | Question | Options | Recommended and picked | Based on | Confirm |' \
    '|---|---|---|---|---|---|' \
    '| **Decide** | How far the plan goes | e2e+2unit, e2e | e2e+2unit | 60 min left | [picks.md](picks.md) |' '' \
    '- **How far the plan goes:** Pick cut. Two unit tests fit the time.')"
  run check RECON
  [ "$status" -eq 0 ]
  sed -i '/^Kind: stakes/d; /^If e2e:/d' "$F/picks.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"cut has no Kind line, intent or stakes"* ]]
  [[ $output == *"cut has no If e2e: line"* ]]
}

@test "picks: an answered pick and a default need no brief" {
  printf '\n## cut\nQ: q\nOptions: e2e\nRec: e2e [claude]\nPick: e2e [frank]\n\n## cleanup\nQ: q\nRec: tmp [claude]\nWhy: files only\nPick: tmp [default]\n' >> "$F/picks.md"
  run check RECON
  [ "$status" -eq 0 ]
}

@test "picks: an open pick's note in User's answers must name it and quote the doc" {
  intent_block
  plant RECON '- **Order size limit:** Pick intent-doc-1. The doc says "An order holds at most 10 items." The code refuses 6 to 10.' \
    '- **Order size limit:** The code refuses 6 to 10.'
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"the open pick intent-doc-1 has no note in User's answers that names it and quotes the doc. Put its brief there"* ]]
}

@test "report: a DECIDE line with one option fails" {
  printf 'STATUS: final 9/9 lanes 14:12\nDECIDE:       cut  e2e+3api | e2e   (rec e2e+3api)\nDECIDE:       intent-doc-1  doc   (rec doc)\n' > "$F/report.md"
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"report.md:3: DECIDE intent-doc-1 offers 1 option. Give two or more"* ]]
  [[ $output != *"report.md:2"* ]]
}

@test "intent section: confidence and kind words, spec on found intent, a citation per row" {
  plant RECON '| **Found** | Orders | An order over 5 is refused (doc-1) | high | spec | [orders.py:2](../sut/orders.py#L2) |' \
    "$(printf '%s\n' '| **Found** | Orders | An order over 5 is refused (doc-1) | low | spec | [orders.py:2](../sut/orders.py#L2) |' \
      '| **Unknown** | Totals | Totals round half up (char-1) | high | characterization | none |' \
      '| **Decide** | Refunds | Refunds restock (char-2) | sure | maybe | [orders.py:1](../sut/orders.py#L1) |')"
  plant RECON '- **Orders:** The error message names the limit, and the docs say the same.' \
    "$(printf '%s\n' '- **Orders:** The error message names the limit, and the docs say the same.' \
      '- **Totals:** Nothing states the rounding.' '- **Refunds:** High risk, so it goes to Frank.')"
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"row 'Orders' is spec on low confidence. Intent found means high or medium, else characterization or an intent pick"* ]]
  [[ $output == *"row 'Totals' is characterization on high confidence. Found intent makes it spec"* ]]
  [[ $output == *"row 'Totals' cites no source. Link the doc, message, commit or code behind it"* ]]
  [[ $output == *"row 'Refunds': confidence 'sure' isn't high, medium, low or none"* ]]
  [[ $output == *"row 'Refunds': kind 'maybe' isn't spec, characterization or intent pick"* ]]
}

@test "intent section: the first sentence's spec, characterization and pick counts match the rows" {
  plant RECON 'One behavior in one risk area: 1 spec, 0 characterization, 0 intent picks.' \
    'Two behaviors in one risk area: 2 spec, 1 characterization, 0 intent picks.'
  run check RECON
  [ "$status" -eq 1 ]
  [[ $output == *"the stakeholder section says 2 spec, and 1 row is spec"* ]]
  [[ $output == *"the stakeholder section says 1 characterization, and 0 rows are characterization"* ]]
  [[ $output != *"intent pick"* ]]
}

# --- the Reserve sections (testFramer-own.84) ---

reserve_files() {
  printf '%s\n' "pulled in API: refunds at T+40, estimate 10 min, 1 left" > "$F/reserve.log"
  printf '%s\n' "# Estimates are half the planner's guess and half this run's median, 9 min per merged test bead over 2." \
    $'rank\tid\tstate\testimate\ttitle\treason' \
    $'1\tframer-api-refunds\tmerged\t10\tAPI: refunds\t' \
    $'2\tframer-api-paging\treserve\t15\tAPI: paging\tat T+50 it needed 15 + 5 gate + 3 buffer = 23 min, 20 left before CHECK_STOP' > "$F/reserve.tsv"
}

reserve_section() {
  cat <<'MD'
## Reserve

Estimates are half the planner's guess and half this run's median, 9 min per merged test bead over 2. One of 2 pulled and merged.

| Status | Item | Rank | Estimate | Fact | Confirm |
|---|---|---|---|---|---|
| **Done** | Refunds test (api-refunds) | 1 | 10 min | MERGED | [queue](reserve.tsv) |
| **Reserve** | Paging test (api-paging) | 2 | 15 min | PAGING | [queue](reserve.tsv) |

- **Refunds test (api-refunds):** Refunds return the full amount, as the API doc says.
- **Paging test (api-paging):** REASON

MD
}

@test "reserve: BUILD shows each pull line, the estimate rule and each reserve bead" {
  reserve_files
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"the reserve pull 'pulled in API: refunds at T+40, estimate 10 min, 1 left' isn't shown. Copy every line of reserve.log"* ]]
  [[ "$output" == *"the estimate rule from reserve.tsv isn't shown"* ]]
  [[ "$output" == *"framer-api-refunds from reserve.tsv has no row in the Reserve section"* ]]
  sec=$(reserve_section | sed 's/MERGED/merged at T+48/; s/PAGING/in reserve/; s/REASON/At T+50 it needed 15 + 5 gate + 3 buffer = 23 min, 20 left before CHECK_STOP./')
  plant BUILD $'## Reserve\n\nNo reserve beads.\n' "$sec"$'\n\n```text\npulled in API: refunds at T+40, estimate 10 min, 1 left\n```\n'
  run check BUILD
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "reserve: BUILD names the state each reserve bead is in" {
  reserve_files
  sec=$(reserve_section | sed 's/MERGED/merged at T+48/; s/PAGING/waiting/; s/REASON/Paging stays cheap to add./')
  plant BUILD $'## Reserve\n\nNo reserve beads.\n' "$sec"$'\n\n```text\npulled in API: refunds at T+40, estimate 10 min, 1 left\n```\n'
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"framer-api-paging is in reserve, so its row says in reserve"* ]]
  [[ "$output" == *"framer-api-paging is in reserve, so its row or note gives the reason: at T+50 it needed 15 + 5 gate + 3 buffer = 23 min, 20 left before CHECK_STOP"* ]]
}

@test "reserve: PRESENT gives each reserve bead merged, started, not finished, or left in reserve" {
  reserve_files
  printf '3\tframer-api-export\tstarted\t12\tAPI: export\t\n' >> "$F/reserve.tsv"
  { echo "# Present: kiosk harness"; echo; reserve_section | sed 's/MERGED/merged/; s/PAGING/in reserve/; s/REASON/Paging./'; } > "$F/PRESENT.md"
  run check PRESENT
  [ "$status" -eq 1 ]
  [[ "$output" == *"framer-api-paging is in reserve, so its row says left in reserve"* ]]
  [[ "$output" == *"framer-api-export from reserve.tsv has no row in the Reserve section"* ]]
  [[ "$output" != *"framer-api-refunds is"* ]]
  [[ "$output" != *"reserve pull"* ]]
}

# --- PRESENT's Survivors rows (testFramer-own.132) ---

survivor_files() {
  printf '%s\n' '# 4 in all, 2 turned into tests (1 killed, 1 survived the kill check), 1 accepted, 0 killed by other tests, 1 left' \
    $'id\tfile\tline\tchange\tclass\tstate\tbead\treason' \
    $'app.util.x_clip__mutmut_1\tsut/app/util.py\t2\t> -> >=\tbehavior\ttest-killed\tframer-api-surv-clip-1\tmerged, the mutant dies under test_clip' \
    $'app.util.x_clip__mutmut_10\tsut/app/util.py\t3\t+ -> -\tbehavior\ttest-survived\tframer-api-surv-clip-10\tthe kill check ran the mutant and no test failed' \
    $'app.util.x_say__mutmut_2\tsut/app/util.py\t5\t"a" -> "b"\twording\taccepted\t\twording only' \
    $'app.util.x_pad__mutmut_4\tsut/app/util.py\t8\t1 -> 2\tbehavior\tleft\t\tnot reached' > "$F/survivors.tsv"
}

survivor_section() {
  cat <<'MD'
## Reserve

No reserve beads.

4 in all, 2 turned into tests (1 killed, 1 survived the kill check), 1 accepted, 0 killed by other tests, 1 left

| Status | Survivor | Change | Fact | Confirm |
|---|---|---|---|---|
| **ROW1** | `app.util.x_clip__mutmut_1` at util.py:2 | `> -> >=` | turned into a test (surv-clip-1) and killed | [survivors](survivors.tsv) |
| **Reworked** | `app.util.x_clip__mutmut_10` at util.py:3 | `+ -> -` | survived the kill check (surv-clip-10) | [survivors](survivors.tsv) |
| **Accepted** | `app.util.x_say__mutmut_2` at util.py:5 | `"a" -> "b"` | accepted: wording only | [survivors](survivors.tsv) |
| **Open** | `app.util.x_pad__mutmut_4` at util.py:8 | `1 -> 2` | left | [survivors](survivors.tsv) |

- **`app.util.x_clip__mutmut_1` at util.py:2:** The clip boundary now has a test.
- **`app.util.x_clip__mutmut_10` at util.py:3:** The test went back for rework.
- **`app.util.x_say__mutmut_2` at util.py:5:** Only the wording changes.
- **`app.util.x_pad__mutmut_4` at util.py:8:** The reserve never ran dry in time.

MD
}

@test "survivors: PRESENT's Survivors table matching survivors.tsv passes" {
  survivor_files
  { echo "# Present: kiosk harness"; echo; survivor_section | sed 's/ROW1/Done/'; } > "$F/PRESENT.md"
  run check PRESENT
  [[ "$output" != *survivor* ]] || { echo "$output"; false; }
  [[ "$output" != *mutmut* ]] || { echo "$output"; false; }
}

@test "survivors: PRESENT needs the count line, a row per survivor and the right status" {
  survivor_files
  { echo "# Present: kiosk harness"; echo; survivor_section | sed 's/ROW1/Pending/; /x_pad__mutmut_4` at/d; s/^4 in all.*$/Four survivors./'; } > "$F/PRESENT.md"
  run check PRESENT
  [ "$status" -eq 1 ]
  [[ "$output" == *"the count line from survivors.tsv isn't shown: 4 in all, 2 turned into tests"* ]]
  [[ "$output" == *"app.util.x_pad__mutmut_4 from survivors.tsv has no row in the Reserve section's Survivors table"* ]]
  [[ "$output" == *"app.util.x_clip__mutmut_1 is test-killed, so its Status is Done"* ]]
  [[ "$output" != *"x_clip__mutmut_10 is"* ]]
}

# --- the read queue and the gate counts (testFramer-own.120) ---

gate_log() {
  printf '# Gate log\n\n## T+12 live framer-cap-entry\n\n## T+20 auto framer-e2e\n\n## T+24 auto framer-api-refunds\n\n## T+30 read framer-e2e\n' > "$F/gate-log.md"
}

queue_section() {
  cat <<'MD'
## Read queue

Two tests merged on their own. Frank read 1 of 2.

| Status | Item | Merged at minute | Proves | Confirm |
|---|---|---|---|---|
| **ROW1** | Buy test (e2e) | 20 | one coffee lowers the balance | [brief](briefs/framer-e2e.md) |
| **ROW2** | Refunds test (api-refunds) | 24 | a refund returns the amount | [gate log](gate-log.md) |

- **Buy test (e2e):** Break: balance off by one.
- **Refunds test (api-refunds):** Break: refund of zero.

MD
}

plant_queue() {
  mkdir -p "$F/briefs"
  printf 'Proves: x\n' > "$F/briefs/framer-e2e.md"
  plant BUILD $'## Read queue\n\nNo test merged on its own yet.\n' "$(queue_section | sed "$1")"$'\n'
}

@test "read queue: BUILD gives each auto merge a row, Unread or Read as gate-log.md says, in merge order" {
  gate_log
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"framer-e2e from gate-log.md has no row in the Read queue section"* ]]
  [[ "$output" == *"framer-api-refunds from gate-log.md has no row in the Read queue section"* ]]
  plant_queue 's/ROW1/Unread/; s/ROW2/Unread/'
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"framer-e2e is read in gate-log.md, so its row is Read"* ]]
  [[ "$output" != *"framer-api-refunds is"* ]]
}

@test "read queue: rows that match gate-log.md pass, and rows out of merge order fail" {
  gate_log
  plant_queue 's/ROW1/Read/; s/ROW2/Unread/'
  run check BUILD
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '\n## T+40 auto framer-cap-entry\n' >> "$F/gate-log.md"
  sed -i 's/^| \*\*Read\*\* | Buy test (e2e) |.*$/| **Unread** | Runner (cap-entry) | 40 | x | [gate log](gate-log.md) |\n&/' "$F/BUILD.md"
  sed -i 's/^- \*\*Buy test (e2e):\*\*.*$/- **Runner (cap-entry):** Break: none.\n&/' "$F/BUILD.md"
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"the Read queue rows aren't capabilities first, then tests in merge order: framer-e2e, framer-api-refunds, framer-cap-entry"* ]]
}

# testFramer-own.170: an auto-merged capability goes first, marked as one.
@test "read queue: an auto-merged capability comes before the tests and says Capability" {
  gate_log
  plant_queue 's/ROW1/Read/; s/ROW2/Unread/'
  printf '\n## T+40 auto framer-cap-entry\n\nMerge: `abc`, x\nread_depth: auto\nKind: capability\n' >> "$F/gate-log.md"
  sed -i 's/^| \*\*Unread\*\* | Refunds test (api-refunds) |.*$/&\n| **Unread** | Runner (cap-entry) | 40 | x | [gate log](gate-log.md) |/' "$F/BUILD.md"
  run check BUILD
  [ "$status" -eq 1 ]
  [[ "$output" == *"the Read queue rows aren't capabilities first, then tests in merge order: framer-cap-entry, framer-e2e, framer-api-refunds"* ]]
  [[ "$output" == *"framer-cap-entry is a capability, so its row's Item starts Capability:"* ]]
  sed -i '/Runner (cap-entry)/d' "$F/BUILD.md"
  sed -i 's/^| \*\*Read\*\* | Buy test (e2e) |.*$/| **Unread** | Capability: Runner (cap-entry) | 40 | x | [gate log](gate-log.md) |\n&/' "$F/BUILD.md"
  sed -i 's/^- \*\*Buy test (e2e):\*\* Break: balance off by one\.$/- **Capability: Runner (cap-entry):** Summary: runs the layer.\n&/' "$F/BUILD.md"
  run check BUILD
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "gate counts: PRESENT says how many merged auto and live, and how much of the queue the user read" {
  gate_log
  printf '# Present: kiosk harness\n\n## Gate reads\n\nAll merged.\n' > "$F/PRESENT.md"
  run check PRESENT
  [ "$status" -eq 1 ]
  [[ "$output" == *"PRESENT.md:3: the gate counts from gate-log.md aren't shown: 2 merged on their checks alone, 1 read by the user before merging, 1 of 2 read since"* ]]
  printf '# Present: kiosk harness\n\n## Gate reads\n\n2 merged on their checks alone, 1 read by the user before merging, 1 of 2 read since.\n' > "$F/PRESENT.md"
  run check PRESENT
  [[ "$output" != *"gate counts"* ]]
}

# --- Explore links (testFramer-own.127) ---

@test "explore links: a row that names a SUT file in backticks links it into the file view" {
  plant RECON '| **Found** | Orders | An order over 5 is refused (doc-1) |' '| **Found** | `orders.py` | An order over 5 is refused (doc-1) |'
  plant RECON '- **Orders:** The error' '- **orders.py:** The error'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"names \`orders.py\`. Link it to viewer/index.html#explore/file/orders.py"* ]]
  plant RECON '| **Found** | `orders.py` |' '| **Found** | [`orders.py`](viewer/index.html#explore/file/orders.py) |'
  run check RECON
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "explore links: a stake named inside a code span is a quoted message and needs no link (testFramer-own.252)" {
  printf '# Stakes\n\nNo order over 5 ships.\n' > "$F/stakes.md"
  plant RECON '| **Found** | Orders | An order over 5 is refused (doc-1) |' '| **Found** | Orders | `[XPASS(strict)] doc-1 stake 1 real bug` (doc-1) |'
  run check RECON
  echo "$output"
  [ "$status" -eq 0 ]
  plant RECON '`[XPASS(strict)] doc-1 stake 1 real bug`' 'doc-1 stake 1 real bug'
  run check RECON
  [[ "$output" == *"names stake 1. Link it to viewer/index.html#explore/stake/stake-1"* ]]
}

@test "explore links: a row that names a harness test or a stake links each" {
  mkdir -p "$W/harness/unit"
  printf 'def test_cap():\n    assert True\n' > "$W/harness/unit/test_orders.py"
  printf '# Stakes\n\nNo order over 5 ships.\n' > "$F/stakes.md"
  plant RECON '| **Found** | Orders | An order over 5 is refused (doc-1) |' '| **Found** | Orders | `test_cap` holds stake 1 (doc-1) |'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"names \`test_cap\`. Link it to viewer/index.html#explore/test/test_cap"* ]]
  [[ "$output" == *"names stake 1. Link it to viewer/index.html#explore/stake/stake-1"* ]]
  plant RECON '`test_cap` holds stake 1' '[`test_cap`](viewer/index.html#explore/test/test_cap) holds [stake 1](viewer/index.html#explore/stake/stake-1)'
  run check RECON
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "explore links: each link names a view and a target that exist" {
  printf '# Stakes\n\nNo order over 5 ships.\n' > "$F/stakes.md"
  printf 'STATUS: done\nRISK: sut/orders.py\n---\n1. Orders. sut/orders.py takes money.\n' > "$F/recon/stakes.md"
  plant RECON '[mutation](recon/mutation.md)' '[mutation](recon/mutation.md) [m](viewer/index.html#explore/map/gain) [a](viewer/index.html#explore/stake/area-1) [f](viewer/index.html#explore/file/sut/orders.py/after/L2) [x](viewer/index.html#explore/file/nope.py) [t](viewer/index.html#explore/test/test_nope) [s](viewer/index.html#explore/stake/stake-9) [b](viewer/index.html#explore/bogus) [l](viewer/index.html#explore/file/orders.py/after/L99)'
  run check RECON
  [ "$status" -eq 1 ]
  [[ "$output" == *"#explore/file/nope.py: no SUT file named nope.py"* ]]
  [[ "$output" == *"#explore/test/test_nope: no harness test named test_nope"* ]]
  [[ "$output" == *"#explore/stake/stake-9: no stake-9"* ]]
  [[ "$output" == *"#explore/bogus: no Explore view named bogus"* ]]
  [[ "$output" == *"#explore/file/orders.py/after/L99: orders.py has 4 lines"* ]]
  [[ "$output" != *"explore/map/gain"* ]]
  [[ "$output" != *"area-1"* ]]
  [[ "$output" != *"sut/orders.py/after/L2"* ]]
  [ "$(grep -c 'explore' <<<"$output")" -eq 5 ]
}

@test "explore links: a code view link names a function or lines tree.json's code map holds (testFramer-1mq.13)" {
  mkdir -p "$F/viewer/explore"
  printf '{"code":{"sut/orders.py":{"kind":"sut","lines":4,"functions":[["order",1,4]]}}}\n' > "$F/viewer/explore/tree.json"
  plant RECON '[mutation](recon/mutation.md)' '[mutation](recon/mutation.md) [o](viewer/index.html#explore/code/sut/orders.py/order) [l](viewer/index.html#explore/code/sut/orders.py/L2-L3) [n](viewer/index.html#explore/code/sut/orders.py/nope) [p](viewer/index.html#explore/code/sut/orders.py/L9)'
  run check RECON
  echo "$output"
  [ "$status" -eq 1 ]
  [[ "$output" == *"code/sut/orders.py/nope: no function nope in sut/orders.py"* ]]
  [[ "$output" == *"code/sut/orders.py/L9: sut/orders.py has 4 lines, not 9"* ]]
  [ "$(grep -c 'explore/code' <<<"$output")" -eq 2 ]
}

# --- no summary number from missing data (testFramer-own.183) ---

# Run 10's TRACE gave every test "not measured", and PRESENT still said
# "0 of 23 harness tests are redundant".
@test "measured: a redundancy count while trace.tsv has no verdict for a test fails" {
  mkdir -p "$W/harness"
  printf 'file\ttest\tverdict\nharness/unit/test_a.py\ttest_one\tnot measured\nharness/unit/test_a.py\ttest_two\tkeep\n' > "$W/harness/trace.tsv"
  printf '# Present: kiosk harness\n\n## Redundant tests\n\n0 of 2 harness tests are redundant, with no unique kill.\n' > "$F/PRESENT.md"
  run check PRESENT
  [ "$status" -eq 1 ]
  [[ "$output" == *"PRESENT.md:5: states a redundancy count, but 1 of 2 tests have no verdict in harness/trace.tsv. Say not measured"* ]]
  printf '# Present: kiosk harness\n\n## Redundant tests\n\nNot measured for 1 of 2 harness tests. 0 of the 1 measured are redundant.\n' > "$F/PRESENT.md"
  run check PRESENT
  [[ "$output" != *"redundancy count"* ]]
  printf 'file\ttest\tverdict\nharness/unit/test_a.py\ttest_one\tweak\nharness/unit/test_a.py\ttest_two\tkeep\n' > "$W/harness/trace.tsv"
  printf '# Present: kiosk harness\n\n## Redundant tests\n\n0 of 2 harness tests are redundant, with no unique kill.\n' > "$F/PRESENT.md"
  run check PRESENT
  [[ "$output" != *"redundancy count"* ]]
  rm "$W/harness/trace.tsv"
  run check PRESENT
  [[ "$output" == *"states a redundancy count, but harness/trace.tsv is missing. Say not measured"* ]]
}

@test "measured: a mutation after score while gain.md says the after run failed or didn't run fails" {
  printf '# Coverage gain\n\n## Mutation on the risk modules\n\nMutation before: 10 of 40 killed, 25.0%%. After: FAILED.\n' > "$F/gain.md"
  printf '# Present: kiosk harness\n\n## What the harness added\n\nMutants killed went from 10 of 40 to 18 of 40 after the harness.\n\nMutation after: FAILED, so no after score.\n' > "$F/PRESENT.md"
  run check PRESENT
  [ "$status" -eq 1 ]
  [[ "$output" == *"PRESENT.md:5: states a mutation after score, but gain.md has none (After: FAILED). Say not measured"* ]]
  [[ "$output" != *"PRESENT.md:7: states a mutation"* ]]
}
