#!/usr/bin/env bats
# gain.sh writes .framer/gain.md at wrap: coverage before (recon's baseline),
# harness alone, both combined, the gain overall and per risk module, and the
# mutation score before and after when a baseline exists (testFramer-own.91).

setup() {
  G="$BATS_TEST_DIRNAME/gain.sh"
  F="$BATS_TEST_TMPDIR/.framer"
  mkdir -p "$F/recon" "$F/gain"
  printf 'STATUS: done\nRISK: sut/app/retry.py, sut/app/jobs/\n---\n' > "$F/recon/stakes.md"
}

@test "before, harness and after give the gain overall and per risk module" {
  printf 'sut/app/retry.py\t60\t66\t1-6\nsut/app/jobs/a.py\t10\t20\t11-20\nsut/app/util.py\t30\t34\t1-4\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t1-16\nsut/app/jobs/a.py\t15\t20\t1-5\nsut/app/util.py\t0\t34\t1-34\n' > "$F/gain/harness.tsv"
  printf 'sut/app/retry.py\t62\t66\t1-4\nsut/app/jobs/a.py\t18\t20\t19-20\nsut/app/util.py\t30\t34\t1-4\n' > "$F/gain/combined.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# Coverage gain" ]
  [[ $output == *"The harness adds 10 lines, +8.3 points: 83.3% before, 91.7% after."* ]]
  [[ $output == *"| Before: the SUT's own tests | 100 of 120 | 83.3% |"* ]]
  [[ $output == *"| Harness alone | 65 of 120 | 54.2% |"* ]]
  [[ $output == *"| After: both | 110 of 120 | 91.7% |"* ]]
  [[ $output == *"| Gain | +10 lines | +8.3 points |"* ]]
  [[ $output == *'| `sut/app/retry.py` | 60 of 66, 90.9% | 50, 75.8% | 62, 93.9% | +2 |'* ]]
  [[ $output == *'| `sut/app/jobs/` | 10 of 20, 50.0% | 15, 75.0% | 18, 90.0% | +8 |'* ]]
  [[ $output != *'util.py`'* ]]
}

@test "with no SUT tests, before is 0% and after is the harness" {
  printf 'sut/app/retry.py\t33\t66\t\nsut/app/jobs/a.py\t5\t20\t\n' > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"| Before: the SUT's own tests | 0 of 86, no tests | 0.0% |"* ]]
  [[ $output == *"| After: both | 38 of 86 | 44.2% |"* ]]
  [[ $output == *"| Gain | +38 lines | +44.2 points |"* ]]
  [[ $output == *"No mutation baseline: no recon mutation run finished."* ]]
}

@test "a baseline and an after run give the mutation table" {
  printf 'sut/app/retry.py\t60\t66\t\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'sut/app/retry.py\t62\t66\t\n' > "$F/gain/combined.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\nm2\tsut/app/retry.py\t4\tsurvived\tx\nm3\tsut/app/jobs/a.py\t5\tsurvived\tx\nm4\tsut/app/jobs/a.py\t6\ttimeout\tx\n' > "$F/gain/mutants-before.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\nm2\tsut/app/retry.py\t4\tkilled\tx\nm3\tsut/app/jobs/a.py\t5\tsurvived\tx\nm4\tsut/app/jobs/a.py\t6\ttimeout\tx\n' > "$F/gain/mutants-after.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"## Mutation on the risk modules"* ]]
  [[ $output == *'| `sut/app/retry.py` | 2 | 1, 50.0% | 2, 100.0% | +1 |'* ]]
  [[ $output == *'| `sut/app/jobs/` | 2 | 1, 50.0% | 1, 50.0% | +0 |'* ]]
  [[ $output == *'| All | 4 | 2, 50.0% | 3, 75.0% | +1 |'* ]]
}

# In run demo-qs-1 reports.py's generation took the whole mutation lane, and
# the plot and report tests would have run for each mutant (own.245, own.248).
@test "modules and tests the mutation run left out are named as not measured, with the survivors" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tarith\nm2\tsut/app/retry.py\t4\tsurvived\tx\tarith\n' > "$F/gain/mutants-before.tsv"
  printf 'm2\tsut/app/retry.py\t4\tx\tbehavior\t\t\n' > "$F/gain/survivors-before.tsv"
  mkdir -p "$F/logs/mutation"
  printf 'sut/app/report.py\trender\trenders output, imports jinja2\nsut/app/big.py\tgen\tnot measured, generation passed its 90 s cap\ntests/test_plots.py\ttest\texercises only rendering (app.plots), left out of mutation runs\n' > "$F/logs/mutation/left-out.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *'Not measured by mutation, with no mutant in either score: `sut/app/report.py` (renders output, imports jinja2), `sut/app/big.py` (generation passed its 90 s cap).'* ]]
  [[ $output == *"The SUT's own run left out the tests that exercise only rendering, so the before score ran without 1 test file: \`tests/test_plots.py\`."* ]]
  [[ $output == *'Survivors before the harness: 1 behavior, 0 documented message, 0 wording-only, 0 likely equivalent, in `gain/survivors-before.tsv`.'* ]]
}

@test "a baseline with no after run says so" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\n' > "$F/gain/mutants-before.tsv"
  run bash "$G" "$F"
  [[ $output == *"Mutation before: 1 of 1 killed, 100.0%. After: not run."* ]]
}

@test "before without combined: after comes from the lines both runs missed" {
  printf 'sut/app/retry.py\t60\t66\t1-6\nsut/app/jobs/a.py\t10\t20\t11-20\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t3-18\nsut/app/jobs/b.py\t4\t8\t5-8\n' > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  # retry: both missed 3-6, so 62 of 66. jobs/a.py: before alone, 10 of 20.
  # jobs/b.py: harness alone, 4 of 8.
  [[ $output == *'| `sut/app/retry.py` | 60 of 66, 90.9% | 50, 75.8% | 62, 93.9% | +2 |'* ]]
  [[ $output == *'| `sut/app/jobs/` | 10 of 28, 35.7% | 4, 14.3% | 14, 50.0% | +4 |'* ]]
}

@test "branch columns give a branches table: before, harness alone, after and gain" {
  printf 'sut/app/retry.py\t60\t66\t1-6\t6\t10\t2>4,3>5,8>9,9>-1\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t3-18\t5\t10\t2>4,3>5,5>6,6>7,7>8\n' > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  # Both missed 2>4 and 3>5, so after is 8 of 10.
  [[ $output == *"## Branches"* ]]
  [[ $output == *"Branches: 60.0% before, 80.0% after, +20.0 points."* ]]
  [[ $output == *"| Before: the SUT's own tests | 6 of 10 | 60.0% |"* ]]
  [[ $output == *"| Harness alone | 5 of 10 | 50.0% |"* ]]
  [[ $output == *"| After: both | 8 of 10 | 80.0% |"* ]]
  [[ $output == *"| Gain | +2 branches | +20.0 points |"* ]]
}

@test "combined branch columns win, and a before with no branches says not measured" {
  printf 'sut/app/retry.py\t60\t66\t1-6\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t3-18\t5\t10\t2>4\n' > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [[ $output == *"Branches: not measured before. Harness alone 50.0%."* ]]
  [[ $output == *"| Before: the SUT's own tests | not measured | not measured |"* ]]
  printf 'sut/app/retry.py\t60\t66\t1-6\t7\t10\t1>2\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t62\t66\t1-4\t9\t10\t1>2\n' > "$F/gain/combined.tsv"
  run bash "$G" "$F"
  [[ $output == *"Branches: 70.0% before, 90.0% after, +20.0 points."* ]]
}

@test "with no branch columns anywhere, no branches table" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [[ $output == *"No branch data: the coverage runs measured lines only."* ]]
  [[ $output != *"| Gain | +"*"branches"* ]]
}

# testFramer-7qn: harness alone is the union of the per-test covers. A test
# with no report leaves it, and after, a lower bound, never a plain number.
@test "a test with no cover report makes harness alone and after lower bounds, named" {
  printf 'sut/app/retry.py\t60\t66\t1-6\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t1-16\n' > "$F/gain/harness.tsv"
  printf 'harness/e2e/test_cli.py::test_help\n' > "$F/gain/harness.missing"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"The harness adds at least 0 lines, +0.0 points: 90.9% before, at least 90.9% after."* ]]
  [[ $output == *'Harness alone and after are lower bounds: 1 harness test has no coverage report (.framer/gain/harness.missing): `harness/e2e/test_cli.py::test_help`.'* ]]
  [[ $output == *"| Harness alone | at least 50 of 66 | at least 75.8% |"* ]]
  [[ $output == *"| After: both | at least 60 of 66 | at least 90.9% |"* ]]
  rm "$F/gain/harness.missing"
  run bash "$G" "$F"
  [[ $output != *"at least"* ]]
}

# testFramer-own.228: auto-scala-1's gain.md read "at least +0" with no
# per-test report read at all. Zero measured is not measured.
@test "no harness test with a cover report: harness alone and gain read not measured, never 0" {
  printf 'sut/app/retry.py\t60\t66\t1-6\n' > "$F/gain/before.tsv"
  : > "$F/gain/harness.tsv"
  printf 'harness/e2e/test_cli.py::test_help\nharness/unit/test_a.py::test_a\n' > "$F/gain/harness.missing"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"The harness's gain isn't measured: none of 2 harness tests has a coverage report (.framer/gain/harness.missing)"* ]]
  [[ $output == *"| Harness alone | not measured | not measured |"* ]]
  [[ $output == *"| After: both | at least 60 of 66 | at least 90.9% |"* ]]
  [[ $output == *"| Gain | not measured | not measured |"* ]]
  [[ $output == *'| `sut/app/retry.py` | 60 of 66, 90.9% | not measured | at least 60, 90.9% | not measured |'* ]]
  [[ $output != *"+0"* ]]
}

# testFramer-6w8.27: in smoke run cc-smoke-2 the trace listed no harness
# test, so covunion.py wrote an empty harness.tsv and an empty
# harness.missing, and gain.md read "Harness alone 0 of 2006" with 18 test
# beads merged.
@test "an empty harness.tsv with no test named missing reads not measured too, never 0" {
  printf 'sut/app/retry.py\t60\t66\t1-6\n' > "$F/gain/before.tsv"
  : > "$F/gain/harness.tsv"
  : > "$F/gain/harness.missing"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [ "$(sed -n 3p <<< "$output")" = "The harness's gain isn't measured: .framer/gain/harness.tsv has no row, and no harness test was traced to cover. Before is 90.9%, so after is at least that." ]
  [[ $output == *"| Harness alone | not measured | not measured |"* ]]
  [[ $output == *"| After: both | at least 60 of 66 | at least 90.9% |"* ]]
  [[ $output == *"| Gain | not measured | not measured |"* ]]
  [[ $output != *"| Harness alone | 0 of"* ]]
}

# In smoke run cc-smoke-1 wrap printed a bare "not measured". The measure
# watch (testFramer-6w8.24) keeps each fault it couldn't repair open in
# logs/watch/faults.tsv, and gain.md names it beside the measure it broke.
@test "a measure fault the watch holds open is named beside the measure it broke, and a repaired one isn't" {
  printf 'sut/app/retry.py\t60\t66\t1-6\n' > "$F/gain/before.tsv"
  : > "$F/gain/harness.tsv"
  printf 'harness/unit/test_a.py::test_a\n' > "$F/gain/harness.missing"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\n' > "$F/gain/mutants-before.tsv"
  mkdir -p "$F/logs/watch"
  {
    printf '# time\tfault\tkind\tdetail\tstate\n'
    printf '1\tmutation:preflight\tpreflight\tThe per-merge mutation preflight failed, so the watch reran it, and it still fails: x\tblocked\n'
    printf '2\tcoverage:job:trace-wrap\tdead-job\tThe background job trace-wrap stopped with no result\topen\n'
    printf '3\tcoverage:drop\tcoverage-drop\tCoverage after is below before\trepaired\n'
    printf '4\tharness:sut:b1\tsut-path\tb1 merged 1 path under sut/ outside SUT_TEST_PATHS: sut/t.js\topen\n'
  } > "$F/logs/watch/faults.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  # The headline stays line 3, which wrap's gain snippet prints.
  [[ $(sed -n 3p <<< "$output") == "The harness's gain isn't measured: none of 1 harness test has a coverage report"* ]]
  cov=${output%%## Branches*}
  mut=${output##*## Mutation on the risk modules}
  [[ $cov == *'Measure fault `coverage:job:trace-wrap` (open): The background job trace-wrap stopped with no result.'* ]]
  [[ $cov == *'Measure fault `harness:sut:b1` (open): b1 merged 1 path under sut/ outside SUT_TEST_PATHS: sut/t.js.'* ]]
  [[ $cov != *mutation:preflight* ]]
  [[ $mut == *'Measure fault `mutation:preflight` (blocked): The per-merge mutation preflight failed, so the watch reran it, and it still fails: x.'* ]]
  [[ $mut == *'Measure fault `harness:sut:b1` (open)'* ]]
  [[ $mut != *trace-wrap* ]]
  # The fault comes before the score it explains.
  [[ ${mut%%Mutation before*} == *"Measure fault"* ]]
  [[ $output != *coverage:drop* ]]
}

@test "a lower bound reads at least in the risk module rows too" {
  printf 'sut/app/retry.py\t60\t66\t1-6\n' > "$F/gain/before.tsv"
  printf 'sut/app/retry.py\t50\t66\t1-16\n' > "$F/gain/harness.tsv"
  printf 'harness/e2e/test_cli.py::test_help\n' > "$F/gain/harness.missing"
  run bash "$G" "$F"
  [[ $output == *'| `sut/app/retry.py` | 60 of 66, 90.9% | at least 50, 75.8% | at least 60, 90.9% | at least +0 |'* ]]
}

@test "no harness.tsv is an error" {
  run bash "$G" "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"harness.tsv"* ]]
}

# testFramer-own.123: the score both ways, files the hotspots added, and
# the mutants only the after phase ran.

@test "the mutation table adds a meaningful-only row, hotspot files and the after phase's extra mutants" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tnone\nm2\tsut/app/retry.py\t4\tsurvived\tx\tboundary\nm3\tsut/app/main.py\t5\tsurvived\tx\tnegate\nm4\tsut/app/main.py\t6\tkilled\tx\tstring\n' > "$F/gain/mutants-before.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tnone\nm2\tsut/app/retry.py\t4\tkilled\tx\tboundary\nm3\tsut/app/main.py\t5\tsurvived\tx\tnegate\nm4\tsut/app/main.py\t6\tkilled\tx\tstring\n' > "$F/gain/mutants-after.tsv"
  printf 'm2\tsut/app/retry.py\t4\tkilled\tx\tboundary\nm5\tsut/app/main.py\t9\tkilled\tx\tlogic\nm6\tsut/app/main.py\t10\tsurvived\tx\tnone\n' > "$F/gain/mutants-harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tnone\nm3\tsut/app/main.py\t5\tsurvived\tx\tnegate\nm4\tsut/app/main.py\t6\tkilled\tx\tstring\n' >> "$F/gain/mutants-harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *'| `sut/app/retry.py` | 2 | 1, 50.0% | 2, 100.0% | +1 |'* ]]
  [[ $output == *'| `sut/app/main.py` (hotspot) | 2 | 1, 50.0% | 1, 50.0% | +0 |'* ]]
  [[ $output == *'| All | 4 | 2, 50.0% | 3, 75.0% | +1 |'* ]]
  [[ $output == *'| Meaningful only | 2 | 0, 0.0% | 1, 50.0% | +1 |'* ]]
  [[ $output == *"The after phase also ran 2 mutants recon didn't reach. The harness killed 1 of them. They're left out of the table, which compares the same mutants."* ]]
}

# testFramer-own.142: run 8's after phase stopped at 3278 of 5781 on its
# budget, and gain.md scored the other 2503 as survivors.

@test "after scores only the mutants both phases ran, and says how many weren't run" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tboundary\nm2\tsut/app/retry.py\t4\tsurvived\tx\tboundary\nm3\tsut/app/retry.py\t5\tsurvived\tx\tnegate\nm4\tsut/app/jobs/a.py\t6\tsurvived\tx\tstring\nm5\tsut/app/jobs/a.py\t7\tsurvived\tx\tnone\n' > "$F/gain/mutants-before.tsv"
  # The budget ran out after m1 and m2.
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tboundary\nm2\tsut/app/retry.py\t4\tkilled\tx\tboundary\n' > "$F/gain/mutants-harness.tsv"
  bash "$BATS_TEST_DIRNAME/../framer-recon/mutants.sh" union "$F/gain/mutants-before.tsv" "$F/gain/mutants-harness.tsv" > "$F/gain/mutants-after.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  # testFramer-a8z: the whole score, as a range over what isn't known.
  [[ $output == *"Over all 5 scored mutants: before 1 killed, 20.0%. After 2 to 5 killed, 40.0% to 100.0%."* ]]
  [[ $output == *"The range is what isn't known yet: 3 were due but never ran after. Each could still die."* ]]
  [[ $output == *"Where the harness runs: 2 of 2 killed, 100.0%, against 1 before, 50.0%."* ]]
  [[ $output == *'| `sut/app/retry.py` | 2 | 1, 50.0% | 2, 100.0% | +1 |'* ]]
  [[ ${output#*## Mutation} != *'sut/app/jobs/`'* ]]
  [[ $output == *'| All | 2 | 1, 50.0% | 2, 100.0% | +1 |'* ]]
}

# Run demo-qs-1: recon made 3074 mutants and its 10 minute budget ran
# 1620. "Over all 1607" read as the whole package. Each count has one name
# now (testFramer-1mq.14): made, ran, didn't run, left out, scored.
@test "gain.md, facts and the report page say how many were made, ran, left out and scored, and that the rest weren't run" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  mkdir -p "$F/logs/mutation"
  for i in 1 2 3 4 5; do printf 'm%s\tsut/app/retry.py\t%s\tboundary\tx\n' "$i" "$i"; done > "$F/logs/mutation/catalog.tsv"
  printf 'm1\tsut/app/retry.py\t1\tkilled\tx\tboundary\nm2\tsut/app/retry.py\t2\tsurvived\tx\tboundary\nm3\tsut/app/retry.py\t3\tsurvived\tx\tstring\n' > "$F/gain/mutants-before.tsv"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\nm3\tsut/app/retry.py\t3\tx\twording-only\tno\tw\n' > "$F/gain/survivors-before.tsv"
  run bash "$G" "$F"
  [[ $output == *"Recon made 5 mutants. 3 ran before its time ran out and 2 didn't run, so no score counts those. Of the 3 run, 1 is left out as equivalent or wording-only, so 2 are scored."*"Mutation before: 1 of 2 killed"* ]]
  printf 'm1\tsut/app/retry.py\t1\tkilled\tx\tboundary\nm2\tsut/app/retry.py\t2\tkilled\tx\tboundary\nm3\tsut/app/retry.py\t3\tsurvived\tx\tstring\n' > "$F/gain/mutants-harness.tsv"
  bash "$G" "$F" > "$F/gain.md"
  grep -qF "Recon made 5 mutants. 3 ran before its time ran out and 2 didn't run, so no score counts those. Of the 3 run, 1 is left out as equivalent or wording-only, so 2 are scored." "$F/gain.md"
  grep -qF "Over all 2 scored mutants: before 1 killed, 50.0%. After 2 killed, 100.0%." "$F/gain.md"
  ! grep -qF "Where the harness runs" "$F/gain.md"
  R=$BATS_TEST_TMPDIR
  git -C "$R" init -q
  run python3 "$BATS_TEST_DIRNAME/facts.py" "$R" --print
  [[ $output == *'"gain.mutants.generated": {'*'"value": 5,'* ]]
  [[ $output == *'"gain.mutants.ran": {'*'"value": 3,'* ]]
  [[ $output == *'"gain.mutants.excluded": {'*'"value": 1,'* ]]
  [[ $output == *'"gain.mutants.scored": {'*'"value": 2,'* ]]
  [[ $output == *'"gain.mutants.unrun": {'*'"value": 2,'* ]]
  python3 "$BATS_TEST_DIRNAME/facts.py" "$R" > /dev/null
  python3 "$BATS_TEST_DIRNAME/report.py" render "$R" "$R/report.html" || true
  sed -i 's/<abbr [^>]*>//g; s#</abbr>##g' "$R/report.html"
  grep -qF "made 5 mutants. 3 ran before its time ran out and 2 didn&#x27;t run, so no score counts those. Of the 3 run, 1 is left out as equivalent or wording-only, so 2 are scored." "$R/report.html"
  grep -qF "<td>Mutants killed, of those scored</td>" "$R/report.html"
  ! grep -qF "where the harness runs" "$R/report.html"
  ! grep -qF "whole project" "$R/report.html"
}

# A run whose before run ran every mutant says so.
@test "gain.md says the before run ran all the mutants when it did" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  mkdir -p "$F/logs/mutation"
  printf 'm1\tsut/app/retry.py\t1\tboundary\tx\n' > "$F/logs/mutation/catalog.tsv"
  printf 'm1\tsut/app/retry.py\t1\tkilled\tx\tboundary\n' > "$F/gain/mutants-before.tsv"
  run bash "$G" "$F"
  [[ $output == *"Recon made 1 mutant. It ran. All 1 run are scored."* ]]
  [[ $output != *"didn't run"* ]]
}

@test "equivalent and wording-only survivors leave both scores" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tboundary\nm2\tsut/app/retry.py\t4\tsurvived\tx\tboundary\nm3\tsut/app/retry.py\t5\tsurvived\tx\tstring\n' > "$F/gain/mutants-before.tsv"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\nm2\tsut/app/retry.py\t4\tx\tbehavior\tno\tw\nm3\tsut/app/retry.py\t5\tx\twording-only\tno\tw\n' > "$F/gain/survivors-before.tsv"
  run bash "$G" "$F"
  [[ $output == *"Mutation before: 1 of 2 killed, 50.0%. After: not run."*"1 equivalent or wording-only left out."* ]]
  # A --help test killed m3 after. It still stays out.
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\tboundary\nm2\tsut/app/retry.py\t4\tsurvived\tx\tboundary\nm3\tsut/app/retry.py\t5\tkilled\tx\tstring\n' > "$F/gain/mutants-harness.tsv"
  run bash "$G" "$F"
  [[ $output == *"Over all 2 scored mutants: before 1 killed, 50.0%. After 1 killed, 50.0%. 1 equivalent or wording-only left out."* ]]
  [[ $output != *"The range is"* ]]
  [[ $output == *'| All | 2 | 1, 50.0% | 1, 50.0% | +0 |'* ]]
}

# Run 10: before.tsv said sut/..., harness.tsv /home/framer/repos/test-wce-10/sut/....
# gain.md counted 22 files and 4838 lines in place of 11 and 2419, and every
# risk module showed the harness adding 0 lines (testFramer-own.182).
@test "a relative before and an absolute harness join on one path, one row per file" {
  R=$(dirname "$F")
  printf 'sut/app/retry.py\t30\t60\t31-60\nsut/app/jobs/a.py\t10\t20\t11-20\n' > "$F/gain/before.tsv"
  printf '%s/sut/app/retry.py\t40\t60\t1-20\n./sut/app/jobs/a.py\t5\t20\t1-15\n' "$R" > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"| Before: the SUT's own tests | 40 of 80 | 50.0% |"* ]]
  [[ $output == *"| Harness alone | 45 of 80 | 56.2% |"* ]]
  # retry: before misses 31-60, harness misses 1-20, so all 60 run. a.py: 11-15 missed by both.
  [[ $output == *"| After: both | 75 of 80 | 93.8% |"* ]]
  [[ $output == *'| `sut/app/retry.py` | 30 of 60, 50.0% | 40, 66.7% | 60, 100.0% | +30 |'* ]]
  [[ $output != *"$R/sut"* ]]
}

@test "a report that lists a file twice, in any path form, stops gain.sh" {
  R=$(dirname "$F")
  printf 'sut/app/retry.py\t40\t60\t1-20\n%s/sut/app/retry.py\t40\t60\t1-20\n' "$R" > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"harness.tsv lists sut/app/retry.py twice"* ]]
}

@test "an absolute path outside the run's root stops gain.sh, since it can't join" {
  printf '/elsewhere/sut/app/retry.py\t40\t60\t1-20\n' > "$F/gain/harness.tsv"
  run bash "$G" "$F"
  [ "$status" -eq 1 ]
  [[ $output == *"names /elsewhere/sut/app/retry.py, which isn't under"* ]]
}

# Run 10's replay deselected the only Android export test, and gain.md gave
# android_handler 1.7% with no sign of it (testFramer-own.196).
@test "each test a mutation run deselected is named with its reason and job next to the after score" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tsurvived\tx\nm2\tsut/app/retry.py\t4\tsurvived\tx\n' > "$F/gain/mutants-before.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\nm2\tsut/app/retry.py\t4\tsurvived\tx\n' > "$F/gain/mutants-harness.tsv"
  I="$F/logs/mutation/inc"
  mkdir -p "$I"
  printf '7\tmerge\tharness/e2e/test_export.py::test_writes_json\tassert ['"'"'null'"'"'] == ['"'"'1'"'"']\t.framer/logs/mutation/inc/run-1\n' > "$I/deselects.tsv"
  printf '12\tmerge\tharness/e2e/test_export.py::test_writes_json\tassert x\t.framer/logs/mutation/inc/run-2\n' >> "$I/deselects.tsv"
  printf '18\twrap\tharness/unit/test_b.py::test_b\tKeyError: '"'"'HOME'"'"'\t.framer/logs/mutation/inc/run-3\n' >> "$I/deselects.tsv"
  printf 'harness/unit/test_c.py::test_c\n' > "$F/deselect.txt"
  printf 'harness/unit/test_slow.py::test_slow\ntests/test_sut.py::test_own\n' > "$F/slow.txt"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"### Tests the mutation runs left out"* ]]
  [[ $output == *"The mutation runs left out 2 harness tests after each broke a run's clean baseline, so the after score ran without them and reads low."* ]]
  [[ $output == *"| \`harness/e2e/test_export.py::test_writes_json\` | the jobs at merges 7, 12 | assert ['null'] == ['1'] |"* ]]
  [[ $output == *"| \`harness/unit/test_b.py::test_b\` | wrap | KeyError: 'HOME' |"* ]]
  [[ $output == *"1 more is a deselect pick in .framer/deselect.txt: \`harness/unit/test_c.py::test_c\`."* ]]
  [[ $output == *"1 harness test over the slow-test cap ran in no mutation run: \`harness/unit/test_slow.py::test_slow\`."* ]]
  [[ $output != *"test_own"* ]]
}

@test "with no test left out of a mutation run, gain.md says so" {
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  printf 'm1\tsut/app/retry.py\t3\tsurvived\tx\n' > "$F/gain/mutants-before.tsv"
  printf 'm1\tsut/app/retry.py\t3\tkilled\tx\n' > "$F/gain/mutants-harness.tsv"
  # A slow SUT test isn't a harness test.
  printf 'tests/test_sut.py::test_own\n' > "$F/slow.txt"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"No harness test was left out of a mutation run."* ]]
}

# testFramer-own.207: run 11's gain.md said "0 of 6729 sampled weren't run
# after" while 4,533 rows were not-reached or never rerun, and it was written
# before wrap's after run.
inc_fixture() {
  mkdir -p "$F/logs/mutation/inc"
  touch "$F/logs/mutation/inc/tool.env"
  printf 'sut/app/retry.py\t50\t66\t\n' > "$F/gain/harness.tsv"
  for i in 1 2 3 4 5 6 7 8; do printf 'm%s\tsut/app/retry.py\t%s\tsurvived\tx\tboundary\n' "$i" "$i"; done > "$F/gain/mutants-before.tsv"
  sed -i '1s/survived/killed/' "$F/gain/mutants-before.tsv"
  # m1 died before. m2 to m4 ran after, m5 ran with a test left out, m6
  # and m7 no merged test reached, and m8 never ran.
  printf 'm1\tsut/app/retry.py\t1\tkilled-before\tx\tboundary\nm2\tsut/app/retry.py\t2\tkilled\tx\tboundary\nm3\tsut/app/retry.py\t3\tkilled\tx\tboundary\nm4\tsut/app/retry.py\t4\tsurvived\tx\tboundary\nm5\tsut/app/retry.py\t5\tsurvived\tx\tboundary\nm6\tsut/app/retry.py\t6\tnot-reached\tx\tboundary\nm7\tsut/app/retry.py\t7\tnot-reached\tx\tboundary\n' > "$F/gain/mutants-harness.tsv"
  printf 'm5\tharness/e2e/test_export.py::test_export\n' > "$F/logs/mutation/inc/partial.tsv"
}

@test "with a per-merge copy, gain.md scores every scored mutant, a range over the unknown, and the reached rate second" {
  inc_fixture
  date +%s > "$F/logs/mutation/inc/wrap.done"
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  # Not-reached mutants count as survived: nothing runs their code (testFramer-a8z).
  [[ $output == *"Over all 8 scored mutants: before 1 killed, 12.5%. After 3 to 5 killed, 37.5% to 62.5%."* ]]
  [[ $output == *"The range is what isn't known yet: 1 was due but never ran after, 1 ran while a merged test was left out. Each could still die."* ]]
  [[ $output == *"2 sit on code no merged test runs, by coverage, so they count as survived. That's the line coverage gap, not missing data."* ]]
  [[ $output == *"Where the harness runs: 3 of 4 killed, 75.0%, against 1 before, 25.0%. This is the harness's strength on the code it reaches, not the whole score."* ]]
  # The whole score comes first.
  [[ ${output%%Where the harness runs*} == *"Over all 8 scored"* ]]
  [[ $output == *'| All | 4 | 1, 25.0% | 3, 75.0% | +2 |'* ]]
}

# On the scala-prep proof, gain.sh .framer from the root exited 2: it asked
# mutinc.sh for the due ids with a relative root, which mutinc.sh refuses.
@test "with a per-merge copy, a relative .framer path gives the same mutation section" {
  inc_fixture
  date +%s > "$F/logs/mutation/inc/wrap.done"
  run bash -c 'cd "$1/.." && bash "$2" .framer' _ "$F" "$G"
  [ "$status" -eq 0 ]
  [[ $output == *"Over all 8 scored mutants: before 1 killed, 12.5%. After 3 to 5 killed"* ]]
}

@test "with a per-merge copy and no finished wrap run, gain.md gives the before score and no after score" {
  inc_fixture
  run bash "$G" "$F"
  [ "$status" -eq 0 ]
  [[ $output == *"Mutation before: 1 of 8 killed, 12.5%. After: pending. Wrap's mutation run (mutinc.sh wrap) hasn't finished, so this gives no after score yet. It rewrites gain.md when it ends."* ]]
  [[ $output != *"scored mutants: before"* ]]
  # While wrap's run holds the copy, the same.
  date +%s > "$F/logs/mutation/inc/wrap.done"
  date +%s > "$F/logs/mutation/inc/wrap.stop"
  run bash "$G" "$F"
  [[ $output == *"After: pending."* ]]
}
