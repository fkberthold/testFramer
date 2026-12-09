#!/usr/bin/env bats
# One name per quantity, and the person shown as the user (testFramer-1mq.14).
# Two cold reads of the quantstats export found mutants out of 1607, 1620 and
# 3074, and tests counted as 22, 31, 24 and 17, with nothing saying why.
# canon.py names each count once, and its check fails when a canonical count
# reads as two numbers.

setup() {
  H="$BATS_TEST_DIRNAME"
  F="$BATS_TEST_TMPDIR/facts.json"
  cat > "$F" <<'EOF'
{"gain.mutants.generated": {"value": 3074}, "gain.mutants.ran": {"value": 1620},
 "gain.mutants.unrun": {"value": 1454}, "gain.mutants.excluded": {"value": 13},
 "gain.mutants.scored": {"value": 1607}, "gain.mutants.no_test": {"value": 333},
 "gain.mutants.before": {"value": 551}, "gain.mutants.after.lo": {"value": 571},
 "gain.mutants.module.stats.run": {"value": 999},
 "trace.tests": {"value": 22}, "harness.runs": {"value": 31}, "plan.planned": {"value": 13},
 "beads.total": {"value": 18}, "beads.merged": {"value": 16}, "bugs.count": {"value": 5}}
EOF
}

py() { (cd "$H" && python3 -c "$1"); }

@test "canon: user_words shows the person as the user and the tag as [user]" {
  run py "import canon
for s in ['Frank picked nan.', 'a line Frank typed', '## Frank\'s answers', 'STAKES: [frank] Risk', 'Sent to Frank\'s live read.', '[frank 2026-12-07]']:
    print(canon.user_words(s))"
  echo "$output"
  [ "${lines[0]}" = "The user picked nan." ]
  [ "${lines[1]}" = "a line the user typed" ]
  [ "${lines[2]}" = "## User's answers" ]
  [ "${lines[3]}" = "STAKES: [user] Risk" ]
  [ "${lines[4]}" = "Sent to the user's live read." ]
  [ "${lines[5]}" = "[user 2026-12-07]" ]
}

@test "canon: the mutant scope names made, run, left out and scored, and the check reads each back" {
  run py "import canon, json
f = json.load(open('$F'))
t = canon.mutant_scope(lambda k: (f.get(k) or {}).get('value'))
print(t)
print(canon.check({'BUILD': t}, f))"
  echo "$output"
  [ "${lines[0]}" = "Recon made 3074 mutants. 1620 ran before its time ran out and 1454 didn't run, so no score counts those. Of the 1620 run, 13 are left out as equivalent or wording-only, so 1607 are scored. 333 of the scored sit on lines no test runs, so they count as not killed." ]
  [ "${lines[1]}" = "[]" ]
}

@test "canon: a page that counts test runs as tests, or another mutant base, fails with its line" {
  printf '# PRESENT\n\n| **Passed** | Harness run | 31 tests in 3 layers |\n\nMutants killed: 551 of 1620 mutants.\n' > "$BATS_TEST_TMPDIR/PRESENT.md"
  run py "import canon, json
f = json.load(open('$F'))
for p in canon.check({'PRESENT': open('$BATS_TEST_TMPDIR/PRESENT.md').read()}, f):
    print(p)"
  echo "$output"
  [[ $output == *"('PRESENT', 3, \"'31 tests in 3 layers' says 31 tests, and trace.tests is 22\")"* ]]
  [[ $output == *"('PRESENT', 5, \"'of 1620 mutants' says 1620 mutants scored, and gain.mutants.scored is 1607\")"* ]]
}

@test "canon: with no fact, a count must still agree across pages" {
  run py "import canon
print(canon.check({'BUILD': '13 planned beads, 13 merged.', 'REPORT': '<p>12 tasks (beads) planned, 3 held back.</p>'}, {}))"
  echo "$output"
  [[ $output == *"plan.planned (beads planned) reads 13 in BUILD, 12 in REPORT"* ]]
}

@test "canon: Explore's scored base and kills must match the docs' facts" {
  run py "import canon, json
f = json.load(open('$F'))
good = {'total': 1620, 'left_out': 13, 'killed': 571}
tree = {'project': {'totals': {'mutants': {'before': dict(good, killed=551), 'after': good}},
        'groups': [{'files': [{'path': 'sut/q/stats.py', 'totals': {'mutants': {'after': {'total': 1009, 'left_out': 10}}}}]}]},
        'tests': [{}] * 22}
print(canon.check_explore(tree, f))
tree['project']['totals']['mutants']['after'] = {'total': 1620, 'left_out': 0, 'killed': 571}
tree['project']['groups'][0]['files'][0]['totals']['mutants']['after']['left_out'] = 0
tree['tests'] = [{}] * 31
for p in canon.check_explore(tree, f):
    print(p)"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [[ $output == *"Explore: 1620 mutants scored after, and gain.mutants.scored is 1607"* ]]
  [[ $output == *"Explore: sut/q/stats.py has 1009 mutants scored, and gain.mutants.module.stats.run is 999"* ]]
  [[ $output == *"Explore: 31 tests, and trace.tests is 22"* ]]
}

@test "canon: data_words turns a hyphen tag or a quoted name into user, and leaves a path alone" {
  run py "import canon
for s in ['stops the bead with needs-frank.', '\"by\": \"frank\"', 'Needs-Frank-Read', 'see sut/frank/x.py', 'Frank picked nan.']:
    print(canon.data_words(s))"
  echo "$output"
  [ "${lines[0]}" = "stops the bead with needs-user." ]
  [ "${lines[1]}" = '"by": "user"' ]
  [ "${lines[2]}" = "Needs-User-Read" ]
  [ "${lines[3]}" = "see sut/frank/x.py" ]
  [ "${lines[4]}" = "The user picked nan." ]
}

# testFramer-own.265: run demo-qs-2 pinned one bug with 3 tests, so bugs and
# the tests that pin them are two counts with two names.
@test "canon: bugs count causes and pinned-by counts tests, each against its own fact" {
  run py "import canon
f = {'bugs.count': {'value': 2}, 'bugs.pins': {'value': 4}, 'beads.added': {'value': 3}}
print(canon.check({'REPORT': '<p>2 bugs, pinned by 4 harness tests.</p>', 'BUILD': '3 added during the build, 82 beads in all'}, f))
for p in canon.check({'REPORT': '<p>4 bugs, pinned by 2 harness tests.</p>'}, f):
    print(p)"
  echo "$output"
  [ "${lines[0]}" = "[]" ]
  [[ $output == *"'4 bugs' says 4 bugs, and bugs.count is 2"* ]]
  [[ $output == *"'pinned by 2 harness tests' says 2 tests that pin a bug, and bugs.pins is 4"* ]]
}
