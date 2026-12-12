#!/usr/bin/env bats
# Tests for trace.py and trace.sh, which build the trace table that ships
# with the harness: one row per test, its provenance block plus the
# measured Covers, Reruns and Kills.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  T="$BATS_TEST_DIRNAME/trace.py"
  TS="$BATS_TEST_DIRNAME/trace.sh"
  D="$BATS_TEST_TMPDIR"
}

# A coverage.py data file with test contexts and arcs, in the schema 7.x
# writes: two tests through one if, a third through another function.
make_cov() {
  python3 - "$D/.coverage" "$D/root" <<'PY'
import sqlite3, sys
db, root = sys.argv[1], sys.argv[2]
c = sqlite3.connect(db)
c.executescript("""
create table meta (key text, value text, unique (key));
create table file (id integer primary key, path text, unique (path));
create table context (id integer primary key, context text, unique (context));
create table arc (file_id integer, context_id integer, fromno integer, tono integer);
create table line_bits (file_id integer, context_id integer, numbits blob);
""")
c.execute("insert into meta values ('has_arcs', '1')")
c.execute("insert into file values (1, ?)", (root + "/sut/pkg/m.py",))
c.execute("insert into file values (2, ?)", (root + "/harness/unit/test_m.py",))
for i, ctx in enumerate(["", "harness/unit/test_m.py::test_pos|run", "harness/unit/test_m.py::test_neg|run",
                         "harness/unit/test_m.py::test_g|run", "harness/unit/test_m.py::test_g|setup"], 1):
    c.execute("insert into context values (?, ?)", (i, ctx))
arcs = [(1, 1, 0, -1), (1, 1, 1, 6), (1, 2, 2, 2), (1, 2, 2, 3), (1, 2, 3, -1), (1, 3, 2, 4), (1, 3, 4, -1),
        (1, 4, 7, -6), (1, 4, 7, 7), (1, 5, 9, 9), (2, 2, 3, 4)]
c.executemany("insert into arc values (?, ?, ?, ?)", arcs)
c.commit()
PY
  cat > "$D/cov.json" <<JSON
{"files": {"$D/root/sut/pkg/m.py": {"executed_branches": [[2, 3], [2, 4]], "missing_branches": [[7, 9]]}}}
JSON
}

@test "covers: per test and file, its lines, branches and lines no other test runs" {
  make_cov
  run python3 "$T" covers "$D/.coverage" "$D/cov.json" "$D/root"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote' ]
  [[ $output == *$'harness/unit/test_m.py::test_pos\tsut/pkg/m.py\t2\t1\t1\t1\t'* ]]
  [[ $output == *$'harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t2\t1\t1'* ]]
  # setup and run phases join, and the empty context is no test.
  [[ $output == *$'harness/unit/test_m.py::test_g\tsut/pkg/m.py\t2\t0\t2'* ]]
  # A harness file isn't SUT code.
  [[ $output != *$'\tharness/unit/test_m.py\t'* ]]
}

@test "covers: with no JSON report, branches read as -" {
  make_cov
  run python3 "$T" covers "$D/.coverage" - "$D/root"
  [ "$status" -eq 0 ]
  [[ $output == *$'harness/unit/test_m.py::test_pos\tsut/pkg/m.py\t2\t-\t1'* ]]
}

@test "covers-reports: per-test coverage.py JSON and lcov reports give the same columns" {
  C="$D/cov"
  mkdir -p "$C"
  echo "harness/api/test_a.py::test_one" > "$C/1.id"
  cat > "$C/1.json" <<JSON
{"files": {"$D/root/sut/pkg/m.py": {"executed_lines": [1, 2, 3], "executed_branches": [[2, 3]]},
           "$D/root/harness/api/test_a.py": {"executed_lines": [1], "executed_branches": []}}}
JSON
  echo "harness/api/test_a.py::test_two" > "$C/2.id"
  printf 'SF:%s/root/sut/pkg/m.py\nDA:1,1\nDA:2,1\nDA:4,1\nDA:3,0\nBRDA:2,0,0,0\nBRDA:2,0,1,1\nend_of_record\n' "$D" > "$C/2.info"
  run python3 "$T" covers-reports "$C" "$D/root"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote' ]
  [[ $output == *$'harness/api/test_a.py::test_one\tsut/pkg/m.py\t3\t1\t1\t1\t'* ]]
  [[ $output == *$'harness/api/test_a.py::test_two\tsut/pkg/m.py\t3\t1\t1\t1\t'* ]]
  [[ $output != *$'\tharness/api/test_a.py\t'* ]]
}

# Node's lcov numbers each branch by its place in that run's list of V8
# ranges. Test two lists one more range, on line 2, which test one ran too.
# V8 left it out of test one's list since its count matched g's. So f's
# branch on line 5 is BRDA place 2 in one report and 3 in the other. Keyed
# on those ids, each test read a branch only it ran (testFramer-6w8.31).
@test "covers-reports: two node tests that take the same branch under different BRDA places share it" {
  C="$D/cov"
  mkdir -p "$C"
  da='DA:1,1\nDA:2,1\nDA:3,1\nDA:4,1\nDA:5,1\nDA:6,1\nDA:7,0\nDA:8,0\nDA:9,1\n'
  echo "harness/unit/a-test.js::one" > "$C/1.id"
  printf "SF:%s/root/sut/lib/a.js\nFN:1,g\nFNDA:1,g\nFN:5,f\nFNDA:1,f\nBRDA:1,0,0,1\nBRDA:1,1,0,1\nBRDA:5,2,0,1\nBRDA:7,3,0,0\n${da}end_of_record\n" "$D" > "$C/1.info"
  echo "harness/unit/a-test.js::two" > "$C/2.id"
  printf "SF:%s/root/sut/lib/a.js\nFN:1,g\nFNDA:2,g\nFN:5,f\nFNDA:1,f\nBRDA:1,0,0,1\nBRDA:1,1,0,2\nBRDA:2,2,0,1\nBRDA:5,3,0,1\nBRDA:7,4,0,0\n${da}end_of_record\n" "$D" > "$C/2.info"
  run python3 "$T" covers-reports "$C" "$D/root"
  [ "$status" -eq 0 ]
  one=$(grep $'^harness/unit/a-test.js::one\t' <<<"$output" | cut -f3-6)
  two=$(grep $'^harness/unit/a-test.js::two\t' <<<"$output" | cut -f3-6)
  # Lines, branches, only-here lines, only-here branches.
  [ "$one" = $'7\t4\t0\t0' ]
  [ "$two" = $'7\t4\t0\t0' ]
}

@test "trace.sh covers: runs each harness test alone under the given command, within a budget" {
  make_repo
  run bash "$TS" covers "$R" --run 'printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1, 2], \"executed_branches\": []}}}" "$ROOT" > "$OUT"; echo "$TEST_FILE $TEST_NAME" >> "$ROOT/ran"'
  [ "$status" -eq 0 ]
  [[ $output == *"covers: 3 of 3 tests run alone"* ]]
  grep -q '^harness/unit/test_m.py test_pos$' "$R/ran"
  grep -q '^harness/unit/test_m.py test_g$' "$R/ran"
  grep -qP '^harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t2\t0\t0\t0\t$' "$R/.framer/logs/trace/covers.tsv"
}

@test "junit: an expected failure that held counts as a pass, and is counted" {
  junit "$D/r1" '<skipped type="pytest.xfail" message="doc-2: known bug"/>'
  junit "$D/r2" '<skipped type="pytest.skip" message="no db"/>'
  run python3 "$T" junit "$D/r1" "$D/r2"
  [[ $output == *$'harness.unit.test_m\ttest_neg\t2\t1\t1'* ]]
}

@test "covers: contexts named from the layer directory and root-relative JSON paths still join" {
  make_cov
  python3 - "$D/.coverage" <<'PY'
import sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.execute("update context set context = replace(context, 'harness/unit/', '')")
c.commit()
PY
  mkdir -p "$D/root/sut/pkg"
  touch "$D/root/sut/pkg/m.py"
  printf '{"files": {"sut/pkg/m.py": {"executed_branches": [[2, 3], [2, 4]], "missing_branches": []}}}\n' > "$D/cov.json"
  run python3 "$T" covers "$D/.coverage" "$D/cov.json" "$D/root"
  [[ $output == *$'test_m.py::test_pos\tsut/pkg/m.py\t2\t1\t1'* ]]
  make_repo_at_root
  printf 'test\tfile\tlines\tbranches\tonly\ntest_m.py::test_pos\tsut/pkg/m.py\t2\t1\t1\n' > "$R/.framer/logs/trace/covers.tsv"
  python3 "$T" table "$R"
  grep -qF '| `unit/test_m.py::test_pos` | stake 1 | a positive number gives 1 | doc-1 | spec | 2 lines, 1 branches, 1 only here |' "$R/harness/TRACE.md"
}

junit() {
  mkdir -p "$1"
  cat > "$1/unit.xml" <<XML
<?xml version="1.0"?><testsuites><testsuite name="pytest">
<testcase classname="harness.unit.test_m" name="test_pos" time="0.1"/>
<testcase classname="harness.unit.test_m" name="test_neg" time="0.1">$2</testcase>
<testcase classname="harness.unit.test_m.TestList" name="test_sorted[1]" time="0.1"/>
<testcase classname="harness.unit.test_m.TestList" name="test_sorted[2]" time="0.1"/>
</testsuite></testsuites>
XML
}

@test "junit: counts runs and passes per test case across run directories" {
  junit "$D/r1" ""
  junit "$D/r2" '<failure message="boom"/>'
  junit "$D/r3" ""
  run python3 "$T" junit "$D/r1" "$D/r2" "$D/r3"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'classname\tname\truns\tpassed\txfail' ]
  [[ $output == *$'harness.unit.test_m\ttest_pos\t3\t3\t0'* ]]
  [[ $output == *$'harness.unit.test_m\ttest_neg\t3\t2\t0'* ]]
  [[ $output == *$'harness.unit.test_m.TestList\ttest_sorted[1]\t3\t3'* ]]
}

@test "kills: a test that fails under a mutant and passed at baseline kills it" {
  K="$D/kills"
  junit "$K/base" ""
  junit "$K/1" '<failure message="402 != 201"/>'
  echo "m.x_f__mutmut_1" > "$K/1/id"
  junit "$K/2" ""
  echo "m.x_f__mutmut_2" > "$K/2/id"
  printf '#id\tfile\tline\tstatus\tmutation\nm.x_f__mutmut_1\tsut/pkg/m.py\t2\tkilled\t> to >=\nm.x_f__mutmut_2\tsut/pkg/m.py\t3\tkilled\t1 to 2\n' > "$D/mutants.tsv"
  run python3 "$T" kills "$K" "$D/mutants.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'mutant\tfile\tclassname\tname' ]
  [[ $output == *$'m.x_f__mutmut_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg'* ]]
  [ "${#lines[@]}" -eq 2 ]
}

# Run 11's kill check counted 15 mutants that broke data_model.py at import
# as survived, since both tests failed at collection (testFramer-own.209).
@test "kills: a collection error or a misplaced apply under a mutant is not run, never a survival" {
  K="$D/kills"
  junit "$K/base" ""
  mkdir -p "$K/1"
  echo "m.x_f__mutmut_1" > "$K/1/id"
  printf '<testsuite><testcase classname="" name="test_m"><error message="collection failure">x</error></testcase></testsuite>\n' > "$K/1/unit.xml"
  printf "E   NameError: name 'Timing' is not defined\n" > "$K/1.log"
  junit "$K/2" '<failure/>'
  echo "m.x_f__mutmut_2" > "$K/2/id"
  mkdir -p "$K/3"
  echo "m.x_f__mutmut_3" > "$K/3/id"
  echo "the apply changed code outside f" > "$K/3/notrun"
  printf 'm.x_f__mutmut_1\tsut/pkg/m.py\nm.x_f__mutmut_2\tsut/pkg/m.py\nm.x_f__mutmut_3\tsut/pkg/m.py\n' > "$D/mutants.tsv"
  run python3 "$T" kills "$K" "$D/mutants.tsv" "$D/out"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [[ $output == *$'m.x_f__mutmut_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg'* ]]
  O="$D/out/kill-results.tsv"
  head -1 "$O" | grep -qx $'mutant\tfile\tclassname\tname\tresult\treason'
  grep -qP "^m.x_f__mutmut_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\tnot run\tcollection error: NameError: name 'Timing' is not defined$" "$O"
  grep -qP '^m.x_f__mutmut_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg\tkilled\t$' "$O"
  grep -qP '^m.x_f__mutmut_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\tsurvived\t$' "$O"
  grep -qP '^m.x_f__mutmut_3\t.*\ttest_pos\tnot run\tthe apply changed code outside f$' "$O"
  [ "$(cut -f1 "$D/out/kills-notrun.tsv" | paste -sd' ')" = "m.x_f__mutmut_1 m.x_f__mutmut_3" ]
}

# A working repo with one merged test file, provenance on two of three tests.
make_repo() {
  R="$D/root"
  git init -q -b main "$R"
  mkdir -p "$R/harness/unit" "$R/.framer/gain" "$R/.framer/logs/trace" "$R/sut/pkg"
  cat > "$R/harness/unit/test_m.py" <<'PY'
from pkg.m import f, g


def test_pos():
    """Driver: stake 1
    Proves: a positive number gives 1
    Oracle: doc-1
    Kind: spec
    """
    assert f(1) == 1


def test_neg():
    """Driver: hole sut/pkg/m.py:4
    Proves: a negative number gives 2
    Oracle: char-unit-1
    Kind: characterization
    """
    assert f(-1) == 2


def test_g():
    assert g() == 3
PY
  printf '# stakes\nPositive numbers must give 1\nNothing else matters\n' > "$R/.framer/stakes.md"
  printf 'def f(x):\n    if x > 0:\n        return 1\n    return 2\n' > "$R/sut/pkg/m.py"
  git -C "$R" add -A && git -C "$R" commit -qm base
}

make_repo_at_root() { rm -rf "$D/root"; make_repo; }

table_inputs() {
  L="$R/.framer/logs/trace"
  printf 'test\tfile\tlines\tbranches\tonly\nharness/unit/test_m.py::test_pos\tsut/pkg/m.py\t2\t1\t1\nharness/unit/test_m.py::test_neg\tsut/pkg/m.py\t3\t1\t2\n' > "$L/covers.tsv"
  printf 'classname\tname\truns\tpassed\txfail\nharness.unit.test_m\ttest_pos\t3\t3\t0\nharness.unit.test_m\ttest_neg\t3\t2\t0\nharness.unit.test_m\ttest_g\t3\t3\t0\n' > "$L/reruns.tsv"
  printf 'mutant\tfile\tclassname\tname\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\nmu_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\nmu_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg\n' > "$L/kills.tsv"
  printf 'mu_1\nmu_2\nmu_3\n' > "$L/kills-ran.txt"
  printf 'sut/pkg/m.py\t3\t4\t4\t1\t2\t2>4\n' > "$R/.framer/gain/harness.tsv"
  printf '#id\tfile\tline\tstatus\tmutation\nmu_1\tsut/pkg/m.py\t2\tsurvived\tx\nmu_2\tsut/pkg/m.py\t3\tsurvived\tx\nmu_3\tsut/pkg/m.py\t4\tsurvived\tx\nmu_4\tsut/pkg/m.py\t4\tkilled\tx\n' > "$R/.framer/gain/mutants-before.tsv"
  line_reports "test_pos 2,3" "test_neg 2,3,4"
}

# Per-test cover reports, "test lines" each: the lines of sut/pkg/m.py it
# runs, which place mutants on its lines (testFramer-own.208).
line_reports() {
  local C="$R/.framer/logs/trace/covers" t n=0
  mkdir -p "$C"
  rm -f "$C"/*.id "$C"/*.json
  for t in "$@"; do
    n=$((n + 1))
    echo "harness/unit/test_m.py::${t% *}" > "$C/$n.id"
    printf '{"files": {"%s/sut/pkg/m.py": {"executed_lines": [%s], "executed_branches": []}}}\n' "$R" "${t#* }" > "$C/$n.json"
  done
}

@test "table: one row per harness test, provenance from the test, measures from the scripts" {
  make_repo
  table_inputs
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  [ -f "$M" ] && [ -f "$R/harness/trace.tsv" ]
  grep -qF '| `unit/test_m.py::test_pos` | stake 1 | a positive number gives 1 | doc-1 | spec | 2 lines, 1 branches, 1 only here | 3/3 | 2 of 3: `mu_1`, `mu_2` |' "$M"
  grep -qF '| `unit/test_m.py::test_neg` | hole sut/pkg/m.py:4 | a negative number gives 2 | char-unit-1, what the code does today | characterization | 3 lines, 1 branches, 2 only here | 2/3 | 1 of 3: `mu_2` |' "$M"
  grep -qF '| `unit/test_m.py::test_g` | none | none | none | none | not measured | 3/3 | 0 of 3 |' "$M"
  grep -qF '| `mu_2` | `sut/pkg/m.py` | x | `unit/test_m.py::test_neg`, `unit/test_m.py::test_pos` |' "$M"
  grep -qF '| `mu_3` | `sut/pkg/m.py` | x | none |' "$M"
  [[ $output == *"3 tests, 1 without provenance"* ]]
}

@test "table: rollups by module and by stake" {
  make_repo
  table_inputs
  python3 "$T" table "$R"
  M="$R/harness/TRACE.md"
  grep -qF '| `sut/pkg/m.py` | 2 | 3 of 4 lines, 1 of 2 branches | 2 of 4 sampled, 2 of 3 run |' "$M"
  printf 'test\tfile\tlines\tbranches\tonly\nharness/unit/test_m.py::test_pos\tsut/pkg/n.py\t1\t0\t1\n' >> "$R/.framer/logs/trace/covers.tsv"
  python3 "$T" table "$R"
  grep -qF '| `sut/pkg/n.py` | 1 | not measured | none sampled |' "$M"
  grep -qF '| stake 1 | Positive numbers must give 1 | 1 | 2 of 4 sampled in `sut/pkg/m.py` | 3/3 |' "$M"
  grep -qF '| no stake: hole | none | 1 | 1 of 4 sampled in `sut/pkg/m.py` | 2/3 |' "$M"
  grep -qF '| no stake: none | none | 1 | none killed | 3/3 |' "$M"
  grep -qF '| stake 2 | Nothing else matters | 0 | none killed | not measured |' "$M"
  grep -q '^## How each column was measured' "$M"
}

@test "table: with no measures yet, the columns say not measured" {
  make_repo
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  grep -qF '| `unit/test_m.py::test_pos` | stake 1 | a positive number gives 1 | doc-1 | spec | not measured | not measured | not measured |' "$R/harness/TRACE.md"
  # A test the mutation tool can't run says why, before any kill exists (testFramer-own.227).
  mkdir -p "$R/.framer/logs/mutation/inc"
  printf 'harness/unit/test_m.py\ttest_pos\tunit\n' > "$R/.framer/logs/mutation/inc/blind.tsv"
  run python3 "$T" table "$R"
  grep -qF "| not measured, the mutation tool can't run its layer (unit) |" "$R/harness/TRACE.md"
}

# A fake harness: one layer whose JUnit fails test_pos when sut/pkg/m.py
# holds MUTATED, and fails test_neg at random when FLAKY is set.
fake_harness() {
  mkdir -p "$R/harness/unit"
  cat > "$R/harness/run" <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
pos='<testcase classname="harness.unit.test_m" name="test_pos"/>'
grep -q MUTATED "$H/../sut/pkg/m.py" && pos='<testcase classname="harness.unit.test_m" name="test_pos"><failure/></testcase>'
echo "<testsuite>$pos<testcase classname=\"harness.unit.test_m\" name=\"test_neg\"/></testsuite>" > "$H/results/unit.xml"
grep -q MUTATED "$H/../sut/pkg/m.py" && exit 1
exit 0
SH
  chmod +x "$R/harness/run"
  echo "results/" > "$R/harness/.gitignore"
  git -C "$R" add -A && git -C "$R" commit -qm harness
}

@test "trace.sh reruns: runs the harness N times and tallies each test" {
  make_repo
  fake_harness
  run bash "$TS" reruns "$R" 2
  [ "$status" -eq 0 ]
  [[ $output == *"reruns: 2 runs of harness/run"* ]]
  grep -qP '^harness.unit.test_m\ttest_pos\t2\t2\t0$' "$R/.framer/logs/trace/reruns.tsv"
  [ -f "$R/.framer/logs/trace/rerun-2.log" ]
}

@test "trace.sh kills: applies each mutant in a worktree, runs the harness, restores" {
  make_repo
  fake_harness
  printf '#id\tfile\tline\tstatus\tmutation\nmu_1\tsut/pkg/m.py\t2\tkilled\tx\nmu_2\tsut/pkg/m.py\t3\tsurvived\tx\n' > "$R/.framer/gain/mutants-before.tsv"
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\nmu_2\tsut/pkg/m.py\t3\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  run bash "$TS" kills "$R" --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"; echo "$MUTANT" >> "$ROOT/applied"' --restore 'echo "$MUTANT" >> "$ROOT/restored"'
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 2 of 2 mutants run"* ]]
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$R/.framer/logs/trace/kills.tsv"
  [ "$(cat "$R/applied" | paste -sd' ')" = "mu_1 mu_2" ]
  [ "$(cat "$R/restored" | paste -sd' ')" = "mu_1 mu_2" ]
  # The worktree is gone and main's SUT is untouched.
  [ ! -d "$R/.framer/wt/trace" ]
  ! grep -q MUTATED "$R/sut/pkg/m.py"
}

@test "trace.sh kills: only harness-killed mutants run, and the budget stops the loop" {
  make_repo
  fake_harness
  printf 'mu_1\tsut/pkg/m.py\t2\tsurvived\tx\nmu_2\tsut/pkg/m.py\t3\tkilled\tx\nmu_3\tsut/pkg/m.py\t3\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  run bash "$TS" kills "$R" --budget 0 --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"' --restore 'true'
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 1 of 2 mutants run"* ]]
  [ "$(cat "$R/.framer/logs/trace/kills-ran.txt")" = mu_2 ]
}

@test "trace.sh kills: files take turns in proportion, so a short budget samples every risk module" {
  make_repo
  fake_harness
  { for i in 1 2 3 4 5 6; do printf 'a_%s\tsut/pkg/a.py\t%s\tkilled\tx\n' "$i" "$i"; done
    printf 'b_1\tsut/pkg/b.py\t1\tkilled\tx\nb_2\tsut/pkg/b.py\t2\tkilled\tx\nc_1\tsut/pkg/c.py\t1\tkilled\tx\n'; } > "$R/.framer/gain/mutants-harness.tsv"
  run bash "$TS" kills "$R" --budget 0 --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"' --restore 'true'
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$R/.framer/logs/trace/kills-ids.tsv" | paste -sd' ')" = "a_1 b_1 c_1 a_2 a_3 a_4 a_5 b_2 a_6" ]
}

@test "trace.sh kills: --ref runs a branch's tests and --logs keeps its files apart from wrap's trace" {
  make_repo
  fake_harness
  printf 'mu_1\tsut/pkg/m.py\t2\tsurvived\tx\n' > "$R/.framer/gain/mutants-before.tsv"
  git -C "$R" checkout -qb bead/b1
  sed -i 's/test_neg/test_new/g' "$R/harness/run"
  git -C "$R" commit -qam "new test"
  git -C "$R" checkout -q main
  run bash "$TS" kills "$R" --ref bead/b1 --logs "$R/.framer/logs/kill/b1" --ids <(echo mu_1) --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"' --restore 'true'
  [ "$status" -eq 0 ]
  grep -q 'test_new' "$R/.framer/logs/kill/b1/kills/base/"*.xml
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$R/.framer/logs/kill/b1/kills.tsv"
  [ ! -e "$R/.framer/logs/trace/kills.tsv" ]
  [ ! -d "$R/.framer/wt/kill-b1" ]
}

@test "table: a test the harness added at the SUT's test path counts, the SUT's own don't" {
  make_repo
  mkdir -p "$R/sut/tests"
  printf 'def test_theirs():\n    assert True\n' > "$R/sut/tests/test_theirs.py"
  git -C "$R" add -A && git -C "$R" commit -qm import && git -C "$R" tag sut-import
  printf 'def test_ours():\n    """Driver: stake 2\n    Proves: x\n    Oracle: doc-1\n    Kind: spec\n    """\n    assert True\n' > "$R/sut/tests/test_ours.py"
  git -C "$R" add -A && git -C "$R" commit -qm ours
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  grep -qF '| `sut/tests/test_ours.py::test_ours` | stake 2 |' "$R/harness/TRACE.md"
  ! grep -q test_theirs "$R/harness/TRACE.md"
}

@test "trace.sh kills: an --apply a shell already expanded stops before any run, naming devbox run" {
  make_repo
  fake_harness
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  # What devbox run hands on after its own shell expands the quoted command.
  run bash "$TS" kills "$R" --apply 'cd "/.framer/logs/mutation/work" && mutmut apply "" && cp "" "/"' --restore 'true'
  [ "$status" -eq 2 ]
  [[ $output == *'--apply never reads $MUTANT'* ]]
  [[ $output == *"devbox run"* ]]
  [ ! -d "$R/.framer/wt/trace" ]
  [ ! -d "$R/.framer/logs/trace/kills" ]
}

# make_repo as a Python SUT installed editable into a shared venv at the
# root, with the harness template's runner and a unit layer that runs each
# test function in the venv's python and writes JUnit. A mutation copy at
# .framer/logs/mutation/work holds mutants/<id>.py, each a whole m.py.
py_repo() {
  make_repo
  printf 'def f(x):\n    if x > 0:\n        return 1\n    return 2\n\n\ndef g():\n    return 3\n' > "$R/sut/pkg/m.py"
  : > "$R/sut/pkg/__init__.py"
  printf '[project]\nname = "pkg"\n' > "$R/sut/pyproject.toml"
  cp "$BATS_TEST_DIRNAME/../../templates/harness/run" "$R/harness/run"
  printf 'results/\n__pycache__/\n' > "$R/harness/.gitignore"
  printf '.framer/\n.venv/\n' > "$R/.gitignore"
  cat > "$R/harness/unit/run" <<'SH'
#!/usr/bin/env bash
cd "$HARNESS_DIR/unit" && "$FRAMER_ROOT/.venv/bin/python" - "$HARNESS_JUNIT" <<'PY'
import sys, traceback, test_m
cases, bad = [], 0
for n in ("test_pos", "test_neg", "test_g"):
    try:
        getattr(test_m, n)()
        cases.append(f'<testcase classname="harness.unit.test_m" name="{n}"/>')
    except Exception:
        bad += 1
        cases.append(f'<testcase classname="harness.unit.test_m" name="{n}"><failure/></testcase>')
        traceback.print_exc()
open(sys.argv[1], "w").write("<testsuite>" + "".join(cases) + "</testsuite>")
sys.exit(1 if bad else 0)
PY
SH
  chmod +x "$R/harness/run" "$R/harness/unit/run"
  python3 -m venv --without-pip "$R/.venv"
  echo "$R/sut" > "$(echo "$R"/.venv/lib/python3*/site-packages)/_pkg.pth"
  git -C "$R" add -A && git -C "$R" commit -qm "python sut"
  W="$R/.framer/logs/mutation/work"
  mkdir -p "$W/pkg" "$W/mutants"
  cp "$R/sut/pkg/m.py" "$W/pkg/m.py"
  sed 's/x > 0/x >= 0/' "$R/sut/pkg/m.py" > "$W/mutants/m.x_f__mutmut_1.py"
  sed 's/return 1$/return 0/' "$R/sut/pkg/m.py" > "$W/mutants/m.x_f__mutmut_2.py"
  sed 's/return 3/return 4/' "$R/sut/pkg/m.py" > "$W/mutants/m.x_g__mutmut_1.py"
  printf '#id\tfile\tline\tstatus\tmutation\nm.x_f__mutmut_1\tsut/pkg/m.py\t2\tsurvived\t> to >=\nm.x_f__mutmut_2\tsut/pkg/m.py\t3\tkilled\t1 to 0\nm.x_g__mutmut_1\tsut/pkg/m.py\t8\tkilled\t3 to 4\n' > "$R/.framer/gain/mutants-before.tsv"
}

@test "trace.sh kills: a mutant in the trace worktree's sut/ reaches a test through a shared venv, and TRACE.md names the killer" {
  py_repo
  run bash "$TS" kills "$R" \
    --ids <(printf 'm.x_f__mutmut_2\nm.x_g__mutmut_1\nm.x_f__mutmut_1\n') \
    --apply 'cd "$ROOT/.framer/logs/mutation/work" && cp "mutants/$MUTANT.py" "${MUTANT_FILE#sut/}" && cp "${MUTANT_FILE#sut/}" "$TREE/$MUTANT_FILE"' \
    --restore 'cp "$ROOT/sut/pkg/m.py" "$ROOT/.framer/logs/mutation/work/${MUTANT_FILE#sut/}"'
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 3 of 3 mutants run"* ]]
  grep -qP '^m.x_f__mutmut_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$R/.framer/logs/trace/kills.tsv"
  grep -qP '^m.x_g__mutmut_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_g$' "$R/.framer/logs/trace/kills.tsv"
  ! grep -q 'm.x_f__mutmut_1' "$R/.framer/logs/trace/kills.tsv"
  ! grep -q 'No such file' "$R"/.framer/logs/trace/kills/*.log
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_pos` | stake 1 | a positive number gives 1 | doc-1 | spec | not measured | not measured | 1 of 3: `m.x_f__mutmut_2` |' "$M"
  grep -qF '| `m.x_f__mutmut_2` | `sut/pkg/m.py` | 1 to 0 | `unit/test_m.py::test_pos` |' "$M"
  grep -qF '| `m.x_g__mutmut_1` | `sut/pkg/m.py` | 3 to 4 | `unit/test_m.py::test_g` |' "$M"
  grep -qF '| `m.x_f__mutmut_1` | `sut/pkg/m.py` | > to >= | none |' "$M"
  [ "$(grep -c . "$R/.framer/logs/trace/kill-results.tsv")" -eq 10 ]
  # main's SUT and the mutation copy are back as they were.
  ! git -C "$R" status --porcelain | grep -q sut/
  cmp "$R/sut/pkg/m.py" "$R/.framer/logs/mutation/work/pkg/m.py"
}

# --- Per-merge reuse (testFramer-own.149) ---
# mutinc.sh runs covers, reruns and kills after each merge, with --logs
# under .framer/logs/mutation/inc. Wrap then reuses what's still current.

COVER='printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1, 2], \"executed_branches\": []}}}" "$ROOT" > "$OUT"; echo "$TEST_FILE $TEST_NAME" >> "$ROOT/ran"'

@test "trace.sh covers: --tests runs only the tests named, --logs keeps them apart, and each records its file's blob" {
  make_repo
  printf 'harness/unit/test_m.py\ttest_neg\n' > "$D/tests.tsv"
  run bash "$TS" covers "$R" --run "$COVER" --tests "$D/tests.tsv" --logs "$D/inc"
  [ "$status" -eq 0 ]
  [[ $output == *"covers: 1 of 1 tests run alone"* ]]
  [ "$(cat "$R/ran")" = "harness/unit/test_m.py test_neg" ]
  grep -qP '^harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t2\t0\t2\t0\t$' "$D/inc/covers.tsv"
  [ "$(cat "$D/inc/covers/1.blob")" = "$(git -C "$R" rev-parse HEAD:harness/unit/test_m.py)" ]
  [ ! -e "$R/.framer/logs/trace/covers.tsv" ]
}

@test "trace.sh covers: --reuse copies a report whose test file is unchanged on main, and runs the rest" {
  make_repo
  printf 'harness/unit/test_m.py\ttest_neg\n' > "$D/tests.tsv"
  bash "$TS" covers "$R" --run "$COVER" --tests "$D/tests.tsv" --logs "$D/inc/b1" >/dev/null
  : > "$R/ran"
  run bash "$TS" covers "$R" --run "$COVER" --reuse "$D/inc"
  [ "$status" -eq 0 ]
  [[ $output == *"covers: 2 of 2 tests run alone, 1 reused"* ]]
  ! grep -q test_neg "$R/ran"
  grep -qP '^harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t2\t0\t0\t0\t$' "$R/.framer/logs/trace/covers.tsv"
  # A test file changed since its report runs again.
  echo "# changed" >> "$R/harness/unit/test_m.py"
  git -C "$R" commit -qam changed
  : > "$R/ran"
  run bash "$TS" covers "$R" --run "$COVER" --reuse "$D/inc"
  [[ $output == *"covers: 3 of 3 tests run alone, 0 reused"* ]]
}

@test "trace.sh reruns: --tree runs another checkout's harness, --logs keeps it apart, with the harness tree id" {
  make_repo
  fake_harness
  git -C "$R" worktree add -q --detach "$D/tree" main
  run bash "$TS" reruns "$R" 2 --tree "$D/tree" --logs "$D/inc"
  [ "$status" -eq 0 ]
  grep -qP '^harness.unit.test_m\ttest_pos\t2\t2\t0$' "$D/inc/reruns.tsv"
  [ "$(cat "$D/inc/reruns.tree")" = "$(git -C "$R" rev-parse main:harness)" ]
  [ ! -e "$R/.framer/logs/trace/reruns.tsv" ]
}

@test "trace.sh reruns: --reuse copies a tally made on main's harness tree, and runs when the harness moved" {
  make_repo
  fake_harness
  mkdir -p "$D/inc"
  printf 'classname\tname\truns\tpassed\txfail\nharness.unit.test_m\ttest_pos\t3\t2\t0\n' > "$D/inc/reruns.tsv"
  git -C "$R" rev-parse main:harness > "$D/inc/reruns.tree"
  run bash "$TS" reruns "$R" 2 --reuse "$D/inc"
  [ "$status" -eq 0 ]
  [[ $output == *"reruns: reused"* ]]
  grep -qP '^harness.unit.test_m\ttest_pos\t3\t2\t0$' "$R/.framer/logs/trace/reruns.tsv"
  echo "# moved" >> "$R/harness/run"
  git -C "$R" commit -qam moved
  run bash "$TS" reruns "$R" 2 --reuse "$D/inc"
  [[ $output == *"reruns: 2 runs of harness/run"* ]]
  grep -qP '^harness.unit.test_m\ttest_pos\t2\t2\t0$' "$R/.framer/logs/trace/reruns.tsv"
}

# mutmut 3.8.1's apply put run 11's Message.__init__ mutants into
# Timing.__init__ (testFramer-own.209). A mutmut apply that changes code
# outside the mutant's function is not run, and kills-ran.txt leaves it out.
@test "trace.sh kills: a mutmut apply that lands outside the mutant's function is not run" {
  py_repo
  # A stand-in for mutmut apply that puts x_f__mutmut_2's change in g.
  run bash "$TS" kills "$R" \
    --ids <(printf 'm.x_f__mutmut_1\nm.x_f__mutmut_2\n') \
    --apply 'cd "$ROOT/.framer/logs/mutation/work" && src=mutants/$MUTANT.py && { [ "$MUTANT" != m.x_f__mutmut_2 ] || src=mutants/m.x_g__mutmut_1.py; } && cp "$src" "$TREE/$MUTANT_FILE" # mutmut apply' \
    --restore 'true'
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 2 of 2 mutants run, 1 not run"* ]]
  [ "$(cat "$R/.framer/logs/trace/kills-ran.txt")" = m.x_f__mutmut_1 ]
  grep -qP '^m.x_f__mutmut_2\tthe apply changed code outside f$' "$R/.framer/logs/trace/kills-notrun.tsv"
  grep -qP '^m.x_f__mutmut_2\t.*\ttest_g\tnot run\tthe apply changed code outside f$' "$R/.framer/logs/trace/kill-results.tsv"
  ! grep -q 'm.x_f__mutmut_2' "$R/.framer/logs/trace/kills.tsv"
}

# The kill check's default apply is mutapply.py, which finds the method in
# its own class, so a kill check on a mutmut copy measures every mutant.
@test "trace.sh wrap: the default apply puts a mutmut method mutant in its own class" {
  py_repo
  printf 'class A:\n    def f(self):\n        return 1\n\n\nclass B:\n    def f(self):\n        return 2\n' > "$R/sut/pkg/c.py"
  git -C "$R" add -A && git -C "$R" commit -qm classes
  W="$R/.framer/logs/mutation/work"
  mkdir -p "$W/mutants/pkg"
  printf 'class A:\n    def xǁAǁf__mutmut_orig(self):\n        return 1\n\n\nclass B:\n    def xǁBǁf__mutmut_orig(self):\n        return 2\n\n    def xǁBǁf__mutmut_1(self):\n        return 3\n' > "$W/mutants/pkg/c.py"
  printf 'pkg.c.xǁBǁf__mutmut_1\tsut/pkg/c.py\t8\tsurvived\t2 to 3\n' >> "$R/.framer/gain/mutants-before.tsv"
  grep -o "APPLY='cd [^']*'" "$TS" | head -1 | sed "s/^APPLY='//; s/'$//" > "$D/apply"
  run bash "$TS" kills "$R" --ids <(printf 'pkg.c.xǁBǁf__mutmut_1\n') --apply "$(cat "$D/apply")" --restore true
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 1 of 1 mutants run"* ]]
  [[ $output != *"not run"* ]]
  S="$R/.framer/logs/trace/kills/1/mutant.src"
  grep -qx '        return 1' "$S"
  grep -qx '        return 3' "$S"
  # The gate's kill check uses the same apply.
  grep -qF "apply='$(cat "$D/apply")'" "$BATS_TEST_DIRNAME/framer.sh"
}

@test "trace.sh kills: --reuse keeps the rows of current traces and runs only the rest" {
  make_repo
  fake_harness
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\nmu_2\tsut/pkg/m.py\t3\tkilled\tx\nmu_3\tsut/pkg/m.py\t3\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  mkdir -p "$D/inc"
  printf 'mutant\tfile\tclassname\tname\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_old\nmu_3\tsut/pkg/m.py\tharness.unit.test_m\ttest_stale\n' > "$D/inc/kills.tsv"
  printf 'mu_1\nmu_3\n' > "$D/inc/kills-ran.txt"
  echo mu_1 > "$D/inc/current.txt"
  run bash "$TS" kills "$R" --reuse "$D/inc" --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"; echo "$MUTANT" >> "$ROOT/applied"' --restore 'true'
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 2 of 2 mutants run, 1 reused"* ]]
  [ "$(paste -sd' ' "$R/applied")" = "mu_2 mu_3" ]
  K="$R/.framer/logs/trace/kills.tsv"
  [ "$(head -1 "$K")" = $'mutant\tfile\tclassname\tname' ]
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_old$' "$K"
  ! grep -q test_stale "$K"
  grep -qP '^mu_3\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$K"
  [ "$(sort "$R/.framer/logs/trace/kills-ran.txt" | paste -sd' ')" = "mu_1 mu_2 mu_3" ]
}

@test "trace.sh kills: --reuse with every trace current runs nothing and adds no worktree" {
  make_repo
  fake_harness
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  mkdir -p "$D/inc"
  printf 'mutant\tfile\tclassname\tname\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_old\n' > "$D/inc/kills.tsv"
  echo mu_1 > "$D/inc/kills-ran.txt"
  echo mu_1 > "$D/inc/current.txt"
  run bash "$TS" kills "$R" --reuse "$D/inc" --apply 'echo "$MUTANT" >> "$ROOT/applied"' --restore 'true'
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 0 of 0 mutants run, 1 reused"* ]]
  [ ! -e "$R/applied" ]
  grep -q test_old "$R/.framer/logs/trace/kills.tsv"
}

@test "trace.sh kills: apply and restore hold the mutation copy's lock, and the harness runs without it" {
  make_repo
  fake_harness
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  LK="$R/.framer/logs/mutation/apply.lock"
  run bash "$TS" kills "$R" \
    --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"; if flock -n "$ROOT/.framer/logs/mutation/apply.lock" true; then echo free; else echo held; fi >> "$ROOT/lock"' \
    --restore 'if flock -n "$ROOT/.framer/logs/mutation/apply.lock" true; then echo free; else echo held; fi >> "$ROOT/lock"'
  [ "$status" -eq 0 ]
  [ "$(paste -sd' ' "$R/lock")" = "held held" ]
  # The mutant still reached the harness after the restore ran.
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$R/.framer/logs/trace/kills.tsv"
  [ -f "$LK" ]
}

@test "trace.sh kills: a mutant run gives the harness's ready checks TRACE_READY_SECONDS, not their full minute" {
  make_repo
  fake_harness
  sed -i '2i echo "${HARNESS_READY_TIMEOUT:-unset}" >> "$READY_LOG"' "$R/harness/run"
  git -C "$R" commit -qam ready
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  READY_LOG="$D/ready.log" run bash "$TS" kills "$R" --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"' --restore 'true'
  [ "$status" -eq 0 ]
  [ "$(paste -sd' ' "$D/ready.log")" = "unset 5" ]
}

@test "trace.sh kills: a mutant that hangs the harness stops after TRACE_MUTANT_SECONDS" {
  make_repo
  fake_harness
  sed -i '2i grep -q MUTATED "$(dirname "$0")/../sut/pkg/m.py" \&\& sleep 30' "$R/harness/run"
  git -C "$R" commit -qam hang
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  t0=$(date +%s)
  TRACE_MUTANT_SECONDS=1 run bash "$TS" kills "$R" --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"' --restore 'true'
  [ "$status" -eq 0 ]
  [ $(( $(date +%s) - t0 )) -lt 25 ]
}


# --- Complete per-test coverage (testFramer-own.172) ---
# Run 9's TRACE had no footprint for 12 of 40 tests. Each per-test run
# failed to collect: the CLI tests read HARNESS_DIR, which only harness/run
# set, and the property tests imported hypothesis, which only the unit
# runner installed. A collection error still records the SUT's import-time
# lines, so two more read as a footprint they never had.

@test "covers-reports: a test with no report, no SUT line or a failed JUnit case is an error row, never a zero" {
  C="$D/cov"
  mkdir -p "$C"
  sut='{"files": {"%s/root/sut/pkg/m.py": {"executed_lines": [1, 2, 3], "executed_branches": [[2, 3]]}}}'
  echo "harness/unit/test_a.py::test_ok" > "$C/1.id"
  printf "$sut" "$D" > "$C/1.json"
  echo "harness/unit/test_a.py::test_gone" > "$C/2.id"
  printf 'E   ModuleNotFoundError: No module named %s\n' "'hypothesis'" > "$C/2.log"
  echo "harness/unit/test_a.py::test_empty" > "$C/3.id"
  printf '{"files": {"%s/root/sut/pkg/m.py": {"executed_lines": [], "executed_branches": []}}}' "$D" > "$C/3.json"
  echo "harness/e2e/test_b.py::test_import_only" > "$C/4.id"
  printf "$sut" "$D" > "$C/4.json"
  printf '<testsuites><testsuite errors="1" tests="0"><testcase classname="" name="harness.e2e.test_b"><error message="collection failure">KeyError</error></testcase></testsuite></testsuites>' > "$C/4.xml"
  printf "E   KeyError: 'HARNESS_DIR'\n" > "$C/4.log"
  run python3 "$T" covers-reports "$C" "$D/root"
  [ "$status" -eq 0 ]
  [[ $output == *$'harness/unit/test_a.py::test_ok\tsut/pkg/m.py\t3\t1\t3\t1\t'* ]]
  [[ $output == *$'harness/unit/test_a.py::test_gone\t\t0\t0\t0\t0\terror: no coverage report'*"No module named 'hypothesis'"* ]]
  [[ $output == *$'harness/unit/test_a.py::test_empty\t\t0\t0\t0\t0\terror: empty footprint'* ]]
  [[ $output == *$'harness/e2e/test_b.py::test_import_only\t\t0\t0\t0\t0\terror: the test didn\'t pass under the cover run'*"KeyError: 'HARNESS_DIR'"* ]]
  # An error row's lines never count against another test's only-here lines.
  [ "$(grep -c $'\tsut/pkg/m.py\t' <<<"$output")" -eq 1 ]
}

@test "trace.sh covers: each run gets harness/run's env, the layer's requirements and the seed plugin" {
  make_repo
  mkdir -p "$R/harness/support/cap"
  echo 'export CAP_SET=yes' > "$R/harness/support/cap/env.sh"
  echo 'export TEST_ENV_SET=yes' > "$R/.framer/test.env"
  echo 'propertytool==1.0' > "$R/harness/unit/requirements.txt"
  git -C "$R" add -A && git -C "$R" commit -qm env
  # The install command gets the target folder and the requirements file.
  printf '#!/usr/bin/env bash\nmkdir -p "$1/propertytool" && cp "$2" "$1/propertytool/pinned.txt"\n' > "$D/install"
  export TRACE_DEPS="bash $D/install"
  run bash "$TS" covers "$R" --tests <(printf 'harness/unit/test_m.py\ttest_pos\n') --run '
    { echo "dir=$HARNESS_DIR layer=$HARNESS_LAYER tree=$HARNESS_TREE root=$FRAMER_ROOT sut=$FRAMER_SUT cap=${CAP_SET:-} env=${TEST_ENV_SET:-}"
      echo "plugins=$PYTEST_PLUGINS addopts=$PYTEST_ADDOPTS"
      echo "path=$PYTHONPATH"; } > "$ROOT/seen"
    printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1], \"executed_branches\": []}}}" "$ROOT" > "$OUT"'
  [ "$status" -eq 0 ]
  grep -qF "dir=$R/harness layer=unit tree=$R root=$R sut=$R/sut cap=yes env=yes" "$R/seen"
  grep -q 'plugins=.*framer_seed' "$R/seen"
  grep -q "addopts=.*--junitxml=$R/.framer/logs/trace/covers/1.xml" "$R/seen"
  grep -q "path=.*$BATS_TEST_DIRNAME/plugins" "$R/seen"
  deps=$(sed -n 's/^path=//p' "$R/seen" | tr ':' '\n' | grep '/deps$')
  [ "$(cat "$deps/propertytool/pinned.txt")" = "propertytool==1.0" ]
}

@test "trace.sh covers: --support puts a bead's support code ahead of main's, even when the run sources main's again" {
  make_repo
  # The env.sh a capability bead writes for a Python support package: put the
  # support folder on PYTHONPATH unless it's there.
  envsh='_h=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); case ":${PYTHONPATH:-}:" in *":$_h:"*) ;; *) export PYTHONPATH="$_h${PYTHONPATH:+:$PYTHONPATH}" ;; esac'
  mkdir -p "$R/harness/support/db" "$D/wt/harness/support/db"
  echo "$envsh" > "$R/harness/support/db/env.sh"
  echo "$envsh" > "$D/wt/harness/support/db/env.sh"
  git -C "$R" add -A && git -C "$R" commit -qm env
  run bash "$TS" covers "$R" --support "$D/wt/harness" --tests <(printf 'harness/unit/test_m.py\ttest_pos\n') --run '
    for e in "$ROOT"/harness/support/*/env.sh; do . "$e"; done
    echo "path=$PYTHONPATH" > "$ROOT/seen"
    printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1], \"executed_branches\": []}}}" "$ROOT" > "$OUT"'
  [ "$status" -eq 0 ]
  path=$(sed -n 's/^path=//p' "$R/seen" | tr ':' '\n' | grep '/harness/support$')
  [ "$(head -1 <<<"$path")" = "$D/wt/harness/support" ]
  [ "$(grep -c . <<<"$path")" -eq 2 ]
}

@test "trace.sh covers: an empty footprint is an error on stderr and the exit, with the log's reason" {
  make_repo
  run bash "$TS" covers "$R" --tests <(printf 'harness/unit/test_m.py\ttest_pos\nharness/unit/test_m.py\ttest_neg\n') --run '
    if [ "$TEST_NAME" = test_neg ]; then echo "E   KeyError: '"'"'HARNESS_DIR'"'"'"; printf "{\"files\": {}}" > "$OUT"; exit 0; fi
    printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1], \"executed_branches\": []}}}" "$ROOT" > "$OUT"'
  [ "$status" -eq 1 ]
  [[ $output == *"covers: 1 of 2 tests recorded no footprint"* ]]
  [[ $output == *"harness/unit/test_m.py::test_neg: error: empty footprint"*"KeyError: 'HARNESS_DIR'"* ]]
  grep -qP '^harness/unit/test_m.py::test_neg\t\t0\t0\t0\t0\terror: empty footprint' "$R/.framer/logs/trace/covers.tsv"
}

@test "seed plugin: loads a derandomized hypothesis profile when hypothesis imports, and does nothing when it doesn't" {
  mkdir -p "$D/fake/hypothesis"
  cat > "$D/fake/hypothesis/__init__.py" <<'PY'
class settings:
    profiles = {}
    loaded = None
    @classmethod
    def register_profile(cls, name, **kw): cls.profiles[name] = kw
    @classmethod
    def load_profile(cls, name): cls.loaded = name
PY
  run env PYTHONPATH="$BATS_TEST_DIRNAME/plugins:$D/fake" python3 -c '
import framer_seed, hypothesis
framer_seed.pytest_configure(None)
print(hypothesis.settings.loaded, hypothesis.settings.profiles[hypothesis.settings.loaded])'
  [ "$status" -eq 0 ]
  [[ $output == *"trace-seeded {'derandomize': True"* ]]
  run env PYTHONPATH="$BATS_TEST_DIRNAME/plugins" python3 -c 'import framer_seed; framer_seed.pytest_configure(None); print("ok")'
  [ "$status" -eq 0 ]
  [ "$output" = ok ]
}

@test "trace.sh kills: each run loads the seed plugin, so a property test's kills hold from run to run" {
  make_repo
  fake_harness
  sed -i "2i echo \"plugins=\$PYTEST_PLUGINS path=\$PYTHONPATH\" >> '$D/seen'" "$R/harness/run"
  git -C "$R" commit -qam seen
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  run bash "$TS" kills "$R" --apply 'echo MUTATED >> "$TREE/$MUTANT_FILE"' --restore 'true'
  [ "$status" -eq 0 ]
  [ "$(grep -c "plugins=framer_seed,framer_subcov path=$BATS_TEST_DIRNAME/plugins" "$D/seen")" -eq 2 ]
}

# --- Redundancy (testFramer-own.174) ---

@test "table: each test's unique kills, unique lines and branches, and a keep, redundant or weak verdict" {
  # A fixture of 3 mutants: judge on any sample (testFramer-own.195).
  export TRACE_KILL_MIN=1
  make_repo
  table_inputs
  L="$R/.framer/logs/trace"
  # test_g runs only lines test_pos runs, and kills only what test_pos kills.
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\nharness/unit/test_m.py::test_pos\tsut/pkg/m.py\t3\t1\t1\t1\t\nharness/unit/test_m.py::test_neg\tsut/pkg/m.py\t3\t1\t2\t1\t\nharness/unit/test_m.py::test_g\tsut/pkg/m.py\t1\t0\t0\t0\t\n' > "$L/covers.tsv"
  printf 'mutant\tfile\tclassname\tname\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_g\nmu_3\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\n' > "$L/kills.tsv"
  line_reports "test_pos 2,3,4" "test_neg 2,3,4" "test_g 2"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"1 redundant, 1 weak"* ]]
  M="$R/harness/TRACE.md"
  grep -q '^## Redundancy' "$M"
  grep -qF '1 of 3 tests are redundant, with no unique kill and no unique line or branch. 1 are weak, with no kill. Each is judged only on the live mutants on its own lines.' "$M"
  grep -qF '| `unit/test_m.py::test_pos` | 2 | 1 | 1, 1 | keep |' "$M"
  grep -qF '| `unit/test_m.py::test_neg` | 0 | 0 | 2, 1 | weak, none of 3 live mutants on its lines killed |' "$M"
  grep -qF '| `unit/test_m.py::test_g` | 1 | 0 | 0, 0 | redundant |' "$M"
  head -1 "$R/harness/trace.tsv" | grep -qP '\tunique_kills\tonly_branches\tverdict\tflag\tlive_sample\tlive_kills\texpected_from\tkind_declared$'
  grep -qP '^harness/unit/test_m.py\ttest_g\t.*\t0\t0\tredundant\t\t1\t1\t[^\t]*\t[^\t]*$' "$R/harness/trace.tsv"
}

# testFramer-own.227: a test the mutation tool can't run ran in no mutation
# run, so weak or redundant would rest on missing kills.
@test "table: a test in a layer the mutation tool can't run gets no weak or redundant verdict, and a unique kill still keeps" {
  export TRACE_KILL_MIN=1
  make_repo
  table_inputs
  L="$R/.framer/logs/trace"
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\nharness/unit/test_m.py::test_pos\tsut/pkg/m.py\t3\t1\t1\t1\t\nharness/unit/test_m.py::test_neg\tsut/pkg/m.py\t3\t1\t2\t1\t\nharness/unit/test_m.py::test_g\tsut/pkg/m.py\t1\t0\t0\t0\t\n' > "$L/covers.tsv"
  printf 'mutant\tfile\tclassname\tname\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_g\nmu_3\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\n' > "$L/kills.tsv"
  line_reports "test_pos 2,3,4" "test_neg 2,3,4" "test_g 2"
  mkdir -p "$R/.framer/logs/mutation/inc"
  printf 'harness/unit/test_m.py\ttest_pos\tunit\nharness/unit/test_m.py\ttest_neg\tunit\nharness/unit/test_m.py\ttest_g\tunit\n' > "$R/.framer/logs/mutation/inc/blind.tsv"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"0 redundant, 0 weak"* ]]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_pos` | 2 | 1 | 1, 1 | keep |' "$M"
  grep -qF '| `unit/test_m.py::test_neg` | 0 | 0 | 2, 1 | not measured, the mutation tool can'"'"'t run its layer (unit) |' "$M"
  grep -qF '| `unit/test_m.py::test_g` | 1 | 0 | 0, 0 | not measured, the mutation tool can'"'"'t run its layer (unit) |' "$M"
  grep -qF "2 of those ran in no mutation run, since the mutation tool can't run their layer." "$M"
}

@test "table: a test whose kills all fall to one other test, while it runs code that one doesn't, is flagged, not redundant" {
  make_repo
  table_inputs
  # Run 9's vCard pair: both run one warning's branch point, each takes a
  # side the other doesn't, and no mutant breaks the quiet side.
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_neg` | 1 | 0 | 2, 0 | keep, mutants can'"'"'t distinguish it from `unit/test_m.py::test_pos` |' "$M"
  grep -qF "1 share every kill with one other test that runs different code, so mutants can't distinguish them." "$M"
  grep -qP "^harness/unit/test_m.py\ttest_neg\t.*\tkeep\tmutants can't distinguish it from unit/test_m.py::test_pos\t3\t1\t[^\t]*\t[^\t]*$" "$R/harness/trace.tsv"
}

@test "table: a coverage error reads as an error in Covers and leaves a test with no unique kill unjudged" {
  # A fixture of 3 mutants: judge on any sample (testFramer-own.195).
  export TRACE_KILL_MIN=1
  make_repo
  table_inputs
  printf 'harness/unit/test_m.py::test_g\t\t0\t0\t0\t0\terror: empty footprint, no SUT line recorded: KeyError\n' >> "$R/.framer/logs/trace/covers.tsv"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"1 with no footprint (an error)"* ]]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_g` | none | none | none | none | error: empty footprint, no SUT line recorded: KeyError | 3/3 | 0 of 3 |' "$M"
  grep -qF '| `unit/test_m.py::test_g` | 0 | 0 | error | not measured, no per-test line footprint to place mutants on |' "$M"
  # An error row names no module.
  ! grep -qF '| `` |' "$M"
}

@test "trace.sh covers: the SUT venv gets a startup hook, so a CLI child with no coverage of its own is measured" {
  make_repo
  python3 -m venv --without-pip "$R/.venv"
  site=$("$R/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
  # A stand-in coverage the cover run's python has and the venv doesn't.
  mkdir -p "$D/covsite/coverage"
  printf 'def process_startup():\n    import os\n    open(os.environ["STARTED"], "w").write("started")\n' > "$D/covsite/coverage/__init__.py"
  run bash "$TS" covers "$R" --tests <(printf 'harness/unit/test_m.py\ttest_pos\n') --run '
    printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1], \"executed_branches\": []}}}" "$ROOT" > "$OUT"'
  [ "$status" -eq 0 ]
  [ -f "$site/framer-subcov.pth" ]
  # Outside a cover run the hook does nothing.
  "$R/.venv/bin/python" -c 'import sys; assert "coverage" not in sys.modules'
  STARTED="$D/started" FRAMER_COVERAGE_PATH="$D/covsite" COVERAGE_PROCESS_CONFIG=x "$R/.venv/bin/python" -c 'pass'
  [ "$(cat "$D/started")" = started ]
  # framer_subcov names the folder coverage imports from in the test process.
  run env PYTHONPATH="$BATS_TEST_DIRNAME/plugins:$D/covsite" python3 -c '
import os, coverage, framer_subcov
framer_subcov.pytest_configure(None)
print(os.environ["FRAMER_COVERAGE_PATH"])'
  [ "$output" = "$D/covsite" ]
}

# testFramer-7qn: run 12's gain run, an agent step, missed the CLI child and
# read __main__.py at 0 lines, while the per-test covers gave 239. Harness
# alone is now the union of the per-test reports, one source for gain.md
# and Explore.
@test "covunion: harness alone is the union of the per-test coverage.py reports, with each line's tests" {
  CU="$BATS_TEST_DIRNAME/covunion.py"
  make_repo
  L="$R/.framer/logs/trace"
  printf 'harness/unit/test_m.py\ttest_pos\nharness/e2e/test_cli.py\ttest_cli\n' > "$L/covers-tests.tsv"
  mkdir -p "$L/covers"
  echo "harness/unit/test_m.py::test_pos" > "$L/covers/1.id"
  printf '{"meta": {"branch_coverage": true}, "files": {"%s/sut/pkg/m.py": {"executed_lines": [1, 2, 3], "missing_lines": [4, 7, 8], "executed_branches": [[2, 3]], "missing_branches": [[2, 4]], "functions": {"f": {"start_line": 1, "executed_lines": [2, 3], "missing_lines": [4]}}}, "%s/harness/unit/test_m.py": {"executed_lines": [1], "missing_lines": []}}}\n' "$R" "$R" > "$L/covers/1.json"
  # The CLI test's lines come from the child, in a sut-relative key.
  echo "harness/e2e/test_cli.py::test_cli" > "$L/covers/2.id"
  printf '{"meta": {"branch_coverage": true}, "files": {"sut/pkg/m.py": {"executed_lines": [1, 2, 4, 7, 8], "missing_lines": [3], "executed_branches": [[2, 4]], "missing_branches": [[2, 3]], "functions": {"f": {"start_line": 1, "executed_lines": [2, 4], "missing_lines": [3]}}}}}\n' > "$L/covers/2.json"
  run python3 "$CU" "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"union of 2 of 2 per-test reports, 6 of 6 lines"* ]]
  [ "$(cat "$R/.framer/gain/harness.tsv")" = "$(printf 'sut/pkg/m.py\t6\t6\t\t2\t2\t')" ]
  [ ! -e "$R/.framer/gain/harness.missing" ]
  J="$R/.framer/logs/gain/harness.json"
  [ "$(jq -c '.files["sut/pkg/m.py"].contexts["2"]' "$J")" = '["harness/e2e/test_cli.py::test_cli","harness/unit/test_m.py::test_pos"]' ]
  [ "$(jq -c '.files["sut/pkg/m.py"].functions.f.summary.covered_lines' "$J")" = 3 ]
  [ "$(jq -r '.files | keys | join(",")' "$J")" = sut/pkg/m.py ]
  # explore.py reads the union as the harness side.
  python3 "$BATS_TEST_DIRNAME/explore.py" "$R" > /dev/null
  [ "$(jq -c '.reports.harness.format' "$R/.framer/viewer/explore/tree.json")" = '"coverage.py json"' ]
}

@test "covunion: a test with no report or an error row is named in harness.missing, the union is a lower bound, exit 3" {
  CU="$BATS_TEST_DIRNAME/covunion.py"
  make_repo
  L="$R/.framer/logs/trace"
  printf 'harness/unit/test_m.py\ttest_pos\nharness/unit/test_m.py\ttest_neg\nharness/unit/test_m.py\ttest_g\n' > "$L/covers-tests.tsv"
  mkdir -p "$L/covers"
  echo "harness/unit/test_m.py::test_pos" > "$L/covers/1.id"
  printf '{"files": {"sut/pkg/m.py": {"executed_lines": [1], "missing_lines": [2]}}}\n' > "$L/covers/1.json"
  echo "harness/unit/test_m.py::test_neg" > "$L/covers/2.id"
  printf '{"files": {"sut/pkg/m.py": {"executed_lines": [], "missing_lines": [1, 2]}}}\n' > "$L/covers/2.json"
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\nharness/unit/test_m.py::test_neg\t\t0\t0\t0\t0\terror: empty footprint\n' > "$L/covers.tsv"
  run python3 "$CU" "$R"
  [ "$status" -eq 3 ]
  [[ $output == *"1 of 3 per-test reports, 1 of 2 lines"*"2 tests have no report, so it's a lower bound"* ]]
  [ "$(cat "$R/.framer/gain/harness.missing")" = "$(printf 'harness/unit/test_m.py::test_neg\nharness/unit/test_m.py::test_g')" ]
  # No report at all leaves harness alone unmeasured, every test named.
  rm "$L/covers/1.json" "$R/.framer/gain/harness.tsv"
  run python3 "$CU" "$R"
  [ "$status" -eq 1 ]
  [ ! -s "$R/.framer/gain/harness.tsv" ]
  [ "$(grep -c . "$R/.framer/gain/harness.missing")" -eq 3 ]
}

@test "covunion: lcov reports sum per line, branch and function" {
  CU="$BATS_TEST_DIRNAME/covunion.py"
  make_repo
  L="$R/.framer/logs/trace"
  printf 'harness/unit/test_m.py\ttest_pos\nharness/unit/test_m.py\ttest_neg\n' > "$L/covers-tests.tsv"
  mkdir -p "$L/covers"
  echo "harness/unit/test_m.py::test_pos" > "$L/covers/1.id"
  printf 'SF:%s/sut/pkg/m.go\nFN:1,f\nFNDA:1,f\nBRDA:2,0,0,1\nBRDA:2,0,1,0\nDA:1,1\nDA:2,1\nDA:3,0\nend_of_record\n' "$R" > "$L/covers/1.info"
  echo "harness/unit/test_m.py::test_neg" > "$L/covers/2.id"
  printf 'SF:%s/sut/pkg/m.go\nFN:1,f\nFNDA:0,f\nBRDA:2,0,0,-\nBRDA:2,0,1,1\nDA:1,0\nDA:2,1\nDA:3,2\nend_of_record\n' "$R" > "$L/covers/2.info"
  run python3 "$CU" "$R"
  [ "$status" -eq 0 ]
  I="$R/.framer/logs/gain/harness.info"
  grep -qx 'SF:sut/pkg/m.go' "$I"
  grep -qx 'DA:3,2' "$I" && grep -qx 'DA:1,1' "$I" && grep -qx 'LH:3' "$I"
  grep -qx 'BRDA:2,0,0,1' "$I" && grep -qx 'BRDA:2,0,1,1' "$I" && grep -qx 'BRH:2' "$I"
  grep -qx 'FNDA:1,f' "$I"
  [[ $(cat "$R/.framer/gain/harness.tsv") == $'sut/pkg/m.go\t3\t3\t'* ]]
}

# testFramer-own.228: in auto-scala-1 the cover-run ran sbt in the mutation
# copy and piped scoverage XML through covxml.py into $OUT, named .json.
# trace.py read the lcov and keyed it to the copy. covunion.py skipped it as
# bad JSON, so gain.md read "at least +0" while TRACE gave 930 lines.
COPY_COVER='W="$ROOT/.framer/logs/mutation/inc/work"; printf "SF:%s/pkg/m.py\nDA:1,1\nDA:2,1\nDA:4,0\nend_of_record\nSF:%s/target/routes/Routes.scala\nDA:1,1\nend_of_record\n" "$W" "$W" > "$OUT"'

@test "trace.sh covers: lcov from a copy of the SUT, written to a .json OUT, is keyed sut/ and read alike by TRACE and gain" {
  make_repo
  mkdir -p "$R/.framer/logs/mutation/inc/work/pkg"
  cp "$R/sut/pkg/m.py" "$R/.framer/logs/mutation/inc/work/pkg/"
  run bash "$TS" covers "$R" --run "$COPY_COVER"
  [ "$status" -eq 0 ]
  L="$R/.framer/logs/trace"
  [ -f "$L/covers/1.info" ] && [ ! -e "$L/covers/1.json" ]
  grep -qx 'SF:sut/pkg/m.py' "$L/covers/1.info"
  # Generated code in the copy has no file under sut/, so it isn't SUT source.
  ! grep -q Routes "$L/covers/1.info"
  grep -qP '^harness/unit/test_m.py::test_pos\tsut/pkg/m.py\t2\t0\t0\t0\t$' "$L/covers.tsv"
  ! grep -q '\.framer/' "$L/covers.tsv"
  run python3 "$BATS_TEST_DIRNAME/covunion.py" "$R"
  [ "$status" -eq 0 ]
  [[ $output == *"union of 3 of 3 per-test reports, 2 of 3 lines"* ]]
  [ "$(cut -f1-3 "$R/.framer/gain/harness.tsv")" = "$(printf 'sut/pkg/m.py\t2\t3')" ]
}

@test "covnorm: a reused report from an older rig is fixed too, and a JSON key in a copy maps to sut/" {
  make_repo
  mkdir -p "$D/inc/covers"
  printf 'harness/unit/test_m.py\ttest_neg\n' > "$D/tests.tsv"
  bash "$TS" covers "$R" --run "$COVER" --tests "$D/tests.tsv" --logs "$D/inc/b1" >/dev/null
  # As auto-scala-1's per-merge covers left it: lcov in a .json, copy paths.
  printf 'SF:%s/.framer/logs/mutation/inc/work/pkg/m.py\nDA:1,1\nDA:2,0\nend_of_record\n' "$R" > "$D/inc/b1/covers/1.json"
  run bash "$TS" covers "$R" --run "$COVER" --reuse "$D/inc"
  [[ $output == *"1 reused"* ]]
  grep -qP '^harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t1\t0\t' "$R/.framer/logs/trace/covers.tsv"
  ! grep -q '\.framer/' "$R/.framer/logs/trace/covers.tsv"
  printf '{"files": {"%s/.framer/wt/trace/sut/pkg/m.py": {"executed_lines": [1]}, "pkg/m.py": {"executed_lines": [2]}}}' "$R" > "$D/w.json"
  run python3 "$BATS_TEST_DIRNAME/covnorm.py" "$D/w.json" "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "$D/w.json" ]
  [ "$(jq -r '.files | keys | join(",")' "$D/w.json")" = sut/pkg/m.py ]
}

# A node:test harness as smoke run cc-smoke-2's: a *-test.js file that
# imports the SUT and a harness support module, run from sut/ under node's
# own coverage with a rig hook on NODE_OPTIONS, as js-deps.sh loads one.
# The run's rig traced 0 of its 36 tests, and its reports, read with the
# rule since, named the hook and the support file sut/../... (testFramer-6w8.27).
node_repo() {
  R="$D/root"
  git init -q -b main "$R"
  mkdir -p "$R/sut/lib" "$R/harness/component" "$R/harness/support/h" "$R/.claude/hook" "$R/.framer/logs/trace"
  printf 'export function add(a, b) {\n  return a + b;\n}\n\nexport function sub(a, b) {\n  return a - b;\n}\n' > "$R/sut/lib/a.js"
  printf 'export function twice(f, x) {\n  return f(f(x, 1), 1);\n}\n' > "$R/harness/support/h/index.js"
  cat > "$R/harness/component/add-test.js" <<'JS'
import { test } from "node:test";
import assert from "node:assert/strict";
import { add } from "../../sut/lib/a.js";
import { twice } from "../support/h/index.js";

test("add sums two numbers", () => {
  assert.equal(add(2, 3), 5);
});

test("twice adds one twice", () => {
  assert.equal(twice(add, 1), 3);
});
JS
  echo 'globalThis.framerHook = 1;' > "$R/.claude/hook/hook.mjs"
  printf '.framer/\n' > "$R/.gitignore"
  git -C "$R" add -A && git -C "$R" commit -qm base
  # The run's .framer/cover-run, less js-deps.sh.
  # shellcheck disable=SC2016 # expanded by trace.sh's inner shell
  NODE_COVER='cd "$FRAMER_SUT" && NODE_OPTIONS="--import=$ROOT/.claude/hook/hook.mjs" node --test --experimental-test-coverage --test-reporter=lcov --test-reporter-destination="$OUT" --test-reporter=junit --test-reporter-destination="$HARNESS_JUNIT" "$ROOT/$TEST_FILE"'
}

@test "trace.sh covers: a node:test *-test.js harness gives harness alone its SUT lines, and the rig's hook and harness support stay out" {
  command -v node >/dev/null || skip "no node"
  node_repo
  run python3 "$T" tests "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'harness/component/add-test.js\tadd sums two numbers\nharness/component/add-test.js\ttwice adds one twice')" ]
  run bash "$TS" covers "$R" --run "$NODE_COVER"
  [ "$status" -eq 0 ]
  [[ $output == *"covers: 2 of 2 tests run alone"* ]]
  L="$R/.framer/logs/trace"
  grep -qx 'SF:sut/lib/a.js' "$L/covers/1.info"
  grep -qx 'SF:harness/support/h/index.js' "$L/covers/1.info"
  ! grep -q -e '\.\./' -e '\.claude' "$L/covers/1.info"
  grep -qP '^harness/component/add-test.js::add sums two numbers\tsut/lib/a.js\t[1-9]' "$L/covers.tsv"
  [ "$(awk -F'\t' 'NR > 1 { print $2 }' "$L/covers.tsv" | sort -u)" = sut/lib/a.js ]
  run python3 "$BATS_TEST_DIRNAME/covunion.py" "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$R/.framer/gain/harness.tsv")" = sut/lib/a.js ]
  [ "$(cut -f2 "$R/.framer/gain/harness.tsv")" -gt 0 ]
}

@test "covnorm: a path relative to sut/ that leaves it lands under harness/ or is dropped, and a file under ROOT outside sut/ and harness/ is dropped" {
  make_repo
  mkdir -p "$R/harness/support/h" "$R/.claude/hook"
  : > "$R/harness/support/h/index.js"
  : > "$R/.claude/hook/hook.mjs"
  printf 'SF:../.claude/hook/hook.mjs\nDA:1,1\nend_of_record\nSF:../harness/support/h/index.js\nDA:1,1\nend_of_record\nSF:pkg/m.py\nDA:1,1\nend_of_record\nSF:%s/.claude/hook/hook.mjs\nDA:1,1\nend_of_record\n' "$R" > "$D/n.info"
  run python3 "$BATS_TEST_DIRNAME/covnorm.py" "$D/n.info" "$R"
  [ "$status" -eq 0 ]
  [ "$(grep '^SF:' "$D/n.info")" = "$(printf 'SF:harness/support/h/index.js\nSF:sut/pkg/m.py')" ]
  [ "$(grep -c '^DA:' "$D/n.info")" -eq 2 ]
}

@test "trace.sh covers: past the budget, later tests still reuse current reports, and the rest are named" {
  make_repo
  printf 'harness/unit/test_m.py\ttest_g\n' > "$D/tests.tsv"
  bash "$TS" covers "$R" --run "$COVER" --tests "$D/tests.tsv" --logs "$D/inc/b1" >/dev/null
  : > "$R/ran"
  run bash "$TS" covers "$R" --run "$COVER; sleep 1" --budget 1 --reuse "$D/inc"
  [[ $output == *"covers: 1 of 2 tests run alone, 1 reused"*"1 not run, over the budget: harness/unit/test_m.py::test_neg"* ]]
  [ "$(cat "$R/ran")" = "harness/unit/test_m.py test_pos" ]
  grep -qP '^harness/unit/test_m.py::test_g\tsut/pkg/m.py\t' "$R/.framer/logs/trace/covers.tsv"
  run python3 "$BATS_TEST_DIRNAME/covunion.py" "$R"
  [ "$status" -eq 3 ]
  [ "$(cat "$R/.framer/gain/harness.missing")" = "harness/unit/test_m.py::test_neg" ]
}

@test "covunion: no readable report writes an empty harness.tsv, names every test and drops a stale union" {
  CU="$BATS_TEST_DIRNAME/covunion.py"
  make_repo
  L="$R/.framer/logs/trace"
  printf 'harness/unit/test_m.py\ttest_pos\nharness/unit/test_m.py\ttest_neg\n' > "$L/covers-tests.tsv"
  mkdir -p "$L/covers" "$R/.framer/logs/gain"
  echo "harness/unit/test_m.py::test_pos" > "$L/covers/1.id"
  echo 'not a report' > "$L/covers/1.json"
  echo '{}' > "$R/.framer/logs/gain/harness.json"
  printf 'sut/pkg/m.py\t4\t4\t\n' > "$R/.framer/gain/harness.tsv"
  run python3 "$CU" "$R"
  [ "$status" -eq 1 ]
  [[ $output == *"none of 2 harness tests has a cover report"* ]]
  [ ! -s "$R/.framer/gain/harness.tsv" ] && [ -e "$R/.framer/gain/harness.tsv" ]
  [ "$(grep -c . "$R/.framer/gain/harness.missing")" -eq 2 ]
  [ ! -e "$R/.framer/logs/gain/harness.json" ]
}

@test "table: two redundant tests with the same kills are each told to keep one" {
  # A fixture of 3 mutants: judge on any sample (testFramer-own.195).
  export TRACE_KILL_MIN=1
  make_repo
  table_inputs
  L="$R/.framer/logs/trace"
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\nharness/unit/test_m.py::test_pos\tsut/pkg/m.py\t3\t1\t0\t0\t\nharness/unit/test_m.py::test_neg\tsut/pkg/m.py\t3\t1\t0\t0\t\nharness/unit/test_m.py::test_g\tsut/pkg/m.py\t4\t1\t1\t0\t\n' > "$L/covers.tsv"
  printf 'mutant\tfile\tclassname\tname\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\nmu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg\nmu_3\tsut/pkg/m.py\tharness.unit.test_m\ttest_g\n' > "$L/kills.tsv"
  run python3 "$T" table "$R"
  [[ $output == *"2 redundant, 0 weak"* ]]
  grep -qF '| `unit/test_m.py::test_pos` | 1 | 0 | 0, 0 | redundant, same kills as `unit/test_m.py::test_neg`, drop one of the two, not both |' "$R/harness/TRACE.md"
  grep -qF '2 of 3 tests are redundant' "$R/harness/TRACE.md"
}

# Run 10's wrap skipped covers, reruns and kills as "cut for time" with 8
# minutes left, and TRACE gave every test "not measured" (testFramer-own.183).
# trace.sh wrap runs all three from the run's own commands, each under a
# share of the time left, then the table.
@test "trace.sh wrap: covers, reruns and kills from the run's commands, then the table, every test with a verdict" {
  # A fixture of 3 mutants: judge on any sample (testFramer-own.195).
  export TRACE_KILL_MIN=1
  py_repo
  # shellcheck disable=SC2016 # expanded by trace.sh
  printf '%s\n' 'printf "{\"files\": {\"%s/sut/pkg/m.py\": {\"executed_lines\": [1, 2], \"executed_branches\": []}}}" "$ROOT" > "$OUT"' > "$R/.framer/cover-run"
  # shellcheck disable=SC2016
  printf '%s\n' 'cd "$ROOT/.framer/logs/mutation/work" && cp "mutants/$MUTANT.py" "${MUTANT_FILE#sut/}" && cp "${MUTANT_FILE#sut/}" "$TREE/$MUTANT_FILE"' > "$R/.framer/kill-apply"
  # shellcheck disable=SC2016
  printf '%s\n' 'cp "$ROOT/sut/pkg/m.py" "$ROOT/.framer/logs/mutation/work/${MUTANT_FILE#sut/}"' > "$R/.framer/kill-restore"
  run bash "$TS" wrap "$R" --left 900
  [ "$status" -eq 0 ]
  [[ $output == *"trace wrap: covers ran"* ]]
  [[ $output == *"trace wrap: reruns ran"* ]]
  [[ $output == *"trace wrap: kills ran"* ]]
  [[ $output != *"NOT MEASURED"* ]]
  [ -s "$R/.framer/logs/trace/covers.tsv" ] && [ -s "$R/.framer/logs/trace/reruns.tsv" ] && [ -s "$R/.framer/logs/trace/kills.tsv" ]
  [ "$(awk -F'\t' 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == "verdict") k = i; next } $k == "not measured" || $k == ""' "$R/harness/trace.tsv" | wc -l)" -eq 0 ]
  [ "$(grep -c . "$R/harness/trace.tsv")" -eq 4 ]
  grep -qP '^covers\tran\t' "$R/.framer/logs/trace/wrap.tsv"
  # Checked decisions runs last. With no RISK line it doesn't apply, and the exit stays 0 (testFramer-6ew.1).
  [[ $output == *"trace wrap: checked doesn't apply"* ]]
  grep -qP '^checked\tnot measured\t' "$R/.framer/logs/trace/wrap.tsv"
  # Harness alone comes from the same per-test reports (testFramer-7qn).
  [[ $output == *"trace wrap: harness coverage from the per-test reports. covunion: harness alone is the union of 3 of 3 per-test reports"* ]]
  grep -qP '^harness\tran\t' "$R/.framer/logs/trace/wrap.tsv"
  [[ $(cat "$R/.framer/gain/harness.tsv") == $'sut/pkg/m.py\t2\t'* ]]
}

@test "trace.sh wrap: a step it can't run says NOT MEASURED with why, the table still gets written, and it exits 1" {
  make_repo
  fake_harness
  run bash "$TS" wrap "$R" --left 900
  [ "$status" -eq 1 ]
  [[ $output == *"trace wrap: covers NOT MEASURED: no .framer/cover-run and no gain run with test contexts"* ]]
  [[ $output == *"trace wrap: reruns ran"* ]]
  [[ $output == *"trace wrap: kills NOT MEASURED: no apply command"* ]]
  [ -f "$R/harness/TRACE.md" ]
  grep -qP '^kills\tnot measured\tno apply command' "$R/.framer/logs/trace/wrap.tsv"
}

# testFramer-6w8.21: with no kill-apply and no mutmut copy, kills apply a
# StrykerJS lane's mutants from its mte reports, by stable id.
@test "trace.sh wrap: with no kill-apply, kills apply StrykerJS mutants from the lane's reports" {
  make_repo
  J=$BATS_TEST_DIRNAME/../../tests/fixtures/strykerjs M=$R/.framer/logs/mutation
  mkdir -p "$R/sut/lib" "$M/work/reports"
  cp "$J"/lib/*.js "$R/sut/lib/"
  cp "$J"/m-*.json "$M/"
  cp "$J/work/reports/m.json" "$M/work/reports/"
  cat > "$R/harness/run" <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
pos='<testcase classname="harness.unit.test_m" name="test_pos"/>'
grep -qF 'n >= 10' "$H/../sut/lib/a.js" && pos='<testcase classname="harness.unit.test_m" name="test_pos"><failure/></testcase>'
echo "<testsuite>$pos<testcase classname=\"harness.unit.test_m\" name=\"test_neg\"/></testsuite>" > "$H/results/unit.xml"
SH
  chmod +x "$R/harness/run"
  echo "results/" > "$R/harness/.gitignore"
  git -C "$R" add sut harness && git -C "$R" commit -qm 'a JS module'
  printf 'lib/a.js#2:7:EqualityOperator:4\tsut/lib/a.js\t2\tsurvived\tn > 10 => n >= 10\nlib/b.js#1:30:ArithmeticOperator:8\tsut/lib/b.js\t1\tsurvived\ta + b => a - b\n' > "$R/.framer/gain/mutants-before.tsv"
  run bash "$TS" wrap "$R" --left 900
  echo "$output"
  [[ $output == *"trace wrap: kills ran"* ]]
  [ "$(grep -c . "$R/.framer/logs/trace/kills-ran.txt")" -eq 2 ]
  grep -qP '^lib/a.js#2:7:EqualityOperator:4\tsut/lib/a.js\tharness.unit.test_m\ttest_pos$' "$R/.framer/logs/trace/kills.tsv"
  ! grep -q 'lib/b.js' "$R/.framer/logs/trace/kills.tsv"
  ! grep -qF 'n >= 10' "$R/sut/lib/a.js"
}

# testFramer-2fw.14: a lane for a bytecode tool, as PIT, writes apply-mutant
# missing and mutate present. The stub mutate logs each call's test, and
# test_pos kills mu_1 when its copy holds the ref's test_m.py. With FAILNEG
# set, test_neg fails its baseline. The rest survive. The per-merge copy
# holds the SUT and an older harness.
pit_verbs() {
  local VS=$BATS_TEST_DIRNAME/../framer-verbs/verbs.sh SD=$R/.framer/scripts W=$R/.framer/logs/mutation/inc/work
  export FRAMER_VERBS=$BATS_TEST_DIRNAME/../framer-verbs
  bash "$VS" missing apply-mutant "$SD" "PIT mutates bytecode, so no source edit puts a mutant in a file" > /dev/null
  bash "$VS" new mutate "$SD" > /dev/null
  cat > "$D/mutate.body" <<'SH'
  t=$(cat "$V_TEST_IDS")
  printf '%s|%s|%s|%s\n' "${V_COPY##*/}" "$V_TESTS" "$t" "${V_MUTANTS[*]}" >> "$ROOT/mutate-calls"
  if [[ -n ${FAILNEG:-} && $t == *::test_neg ]]; then printf 'baseline\tfail\nFAILED %s - assert 1 == 2\n' "$t"; exit 3; fi
  for m in "${V_MUTANTS[@]}"; do
    s=survived
    [[ $m == mu_1 && $t == harness/unit/test_m.py::test_pos && -f $V_COPY/harness/unit/test_m.py ]] && s=killed
    printf '%s\t%s\n' "$m" "$s"
  done
SH
  awk -v b="$D/mutate.body" '/^  verb_not_measured "no body for / { while ((getline l < b) > 0) print l; next } { print }' "$SD/mutate" > "$SD/mutate.new"
  mv "$SD/mutate.new" "$SD/mutate" && chmod +x "$SD/mutate"
  bash "$VS" manifest mutate "$SD" status=present tool=pit body=written
  bash "$VS" index "$SD" > /dev/null
  mkdir -p "$W/pkg" "$W/harness/unit"
  cp "$R/sut/pkg/m.py" "$W/pkg/"
}

@test "trace.sh wrap: with apply-mutant missing and mutate present, kills run each test through mutate in a copy, with the apply path's rows" {
  make_repo
  fake_harness
  pit_verbs
  printf 'mu_1\tsut/pkg/m.py\t2\tkilled\tx\nmu_2\tsut/pkg/m.py\t3\tkilled\tx\n' > "$R/.framer/gain/mutants-harness.tsv"
  run bash "$TS" wrap "$R" --left 900
  echo "$output"
  [[ $output == *"trace wrap: kills ran. kills: 2 of 2 mutants run against 3 tests through mutate"* ]]
  K=$R/.framer/logs/trace
  [ "$(grep -c . "$K/kills.tsv")" -eq 2 ]
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$K/kills.tsv"
  grep -qP '^mu_2\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\tsurvived\t$' "$K/kill-results.tsv"
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg\tsurvived\t$' "$K/kill-results.tsv"
  [ "$(sort "$K/kills-ran.txt" | paste -sd' ')" = "mu_1 mu_2" ]
  [ ! -s "$K/kills-notrun.tsv" ]
  # One call a test, each from the copy with --tests harness and every mutant.
  [ "$(sort "$R/mutate-calls" | paste -sd' ')" = "trace-copy|harness|harness/unit/test_m.py::test_g|mu_1 mu_2 trace-copy|harness|harness/unit/test_m.py::test_neg|mu_1 mu_2 trace-copy|harness|harness/unit/test_m.py::test_pos|mu_1 mu_2" ]
  # The copy has the per-merge copy's SUT and main's harness. The per-merge
  # copy is as it was, and the worktree is gone.
  [ -f "$R/.framer/wt/trace-copy/harness/unit/test_m.py" ]
  [ -f "$R/.framer/wt/trace-copy/pkg/m.py" ]
  [ ! -e "$R/.framer/logs/mutation/inc/work/harness/unit/test_m.py" ]
  [ ! -d "$R/.framer/wt/trace" ]
  grep -qP '^kills\tran\t' "$K/wrap.tsv"
  # TRACE reads the kill: test_pos kills 1 of the 2 run.
  [ "$(awk -F'\t' '$2 == "test_pos" { print $12 "/" $13 }' "$R/harness/trace.tsv")" = 1/2 ]
}

@test "trace.sh kills --mutate: --test-ids picks the tests, a failed baseline is not run, and a budget cut leaves an unkilled mutant not run" {
  make_repo
  fake_harness
  pit_verbs
  printf '#id\tfile\tline\tstatus\tmutation\nmu_1\tsut/pkg/m.py\t2\tsurvived\tx\nmu_2\tsut/pkg/m.py\t3\tsurvived\tx\n' > "$R/.framer/gain/mutants-before.tsv"
  printf 'harness/unit/test_m.py::test_neg\nharness/unit/test_m.py::test_pos\n' > "$D/tests"
  printf 'mu_1\nmu_2\n' > "$D/ids"
  K=$R/.framer/logs/kill/b1
  FAILNEG=1 run bash "$TS" kills "$R" --mutate "$R/.framer/logs/mutation/inc/work" --test-ids "$D/tests" --ids "$D/ids" --logs "$K"
  echo "$output"
  [ "$status" -eq 0 ]
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos$' "$K/kills.tsv"
  grep -qP '^mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_neg\tnot run\tthe baseline failed: FAILED harness/unit/test_m.py::test_neg - assert 1 == 2$' "$K/kill-results.tsv"
  [ "$(sort "$K/kills-ran.txt" | paste -sd' ')" = "mu_1 mu_2" ]
  [ "$(grep -c . "$R/mutate-calls")" -eq 2 ]
  [ -d "$R/.framer/wt/kill-b1-copy" ]
  [ ! -e "$R/.framer/logs/trace/kills.tsv" ]
  # Past the budget only the first test runs. Neither mutant died under it,
  # and the cut test might have killed them, so neither counts as run.
  run bash "$TS" kills "$R" --mutate "$R/.framer/logs/mutation/inc/work" --test-ids "$D/tests" --ids "$D/ids" --logs "$K" --budget 0
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"kills: 2 of 2 mutants run against 2 tests, 1 cut by the budget through mutate"* ]]
  [ ! -s "$K/kills-ran.txt" ]
  grep -qP '^mu_2\tthe budget cut 1 of its 2 tests, and none that ran killed it$' "$K/kills-notrun.tsv"
  grep -qP '^mu_2\t.*\ttest_neg\tsurvived\t$' "$K/kill-results.tsv"
  # mutate and --apply don't mix.
  run bash "$TS" kills "$R" --mutate "$R/.framer/logs/mutation/inc/work" --apply 'x "$MUTANT"' --restore true
  [ "$status" -eq 2 ]
}

@test "trace.sh and framer.sh hold the same MTE_APPLY and mte_reports" {
  for x in '^MTE_APPLY=' '^  (shopt -s globstar' '^  local -a reps'; do
    [ -n "$(grep "$x" "$TS")" ]
    [ "$(grep "$x" "$TS")" = "$(grep "$x" "$BATS_TEST_DIRNAME/framer.sh")" ]
  done
}

@test "trace.sh wrap: budgets come from the time left after the docs pass, with a floor for each step" {
  make_repo
  fake_harness
  run bash "$TS" wrap "$R" --left 600
  [[ $output == *"trace wrap: 300s for trace, after 300s kept for the docs pass"* ]]
  [[ $output == *"covers budget 105s"* ]]
  run bash "$TS" wrap "$R" --left 100
  [[ $output == *"trace wrap: 0s for trace, after 300s kept for the docs pass. Each step runs at its floor"* ]]
  [[ $output == *"covers budget 30s"* ]]
}

# --- Kill sample (testFramer-own.195) ---
# Run 10's TRACE called test_time_offset_15_is_refused redundant on 7
# mutants, though it alone killed the time-offset boundary mutant.

# The per-merge kill matrix mutinc.sh builds: each row a mutant, a test and
# whether the test failed on it. candidates.tsv counts the mutants on each
# test's lines.
matrix_rows() {
  local X="$R/.framer/logs/mutation/inc/matrix" i
  mkdir -p "$X"
  {
    printf 'mutant\tfile\tclassname\tname\tresult\tk\tnode\n'
    printf 'mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_g\tkilled\t3\tharness/unit/test_m.py::test_g\n'
    printf 'mu_1\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\tkilled\t1\tharness/unit/test_m.py::test_pos\n'
    printf 'mu_5\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\tkilled\t1\tharness/unit/test_m.py::test_pos\n'
    for i in $(seq 10 32); do printf 'mu_%s\tsut/pkg/m.py\tharness.unit.test_m\ttest_pos\tsurvived\t1\tharness/unit/test_m.py::test_pos\n' "$i"; done
  } > "$X/matrix.tsv"
  printf 'node\tcandidates\nharness/unit/test_m.py::test_pos\t60\nharness/unit/test_m.py::test_g\t%s\n' "$1" > "$X/candidates.tsv"
}

@test "table: a weak or redundant verdict needs TRACE_KILL_MIN live mutants on its lines run against the test, else it's not measured" {
  make_repo
  table_inputs
  # 21 more live mutants on test_g's lines, none run against it.
  for i in $(seq 5 25); do printf 'mu_%s\tsut/pkg/m.py\t3\tsurvived\tx\n' "$i"; done >> "$R/.framer/gain/mutants-before.tsv"
  line_reports "test_pos 2,3" "test_neg 2,3,4" "test_g 2,3,4"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  # test_g killed none of the 3 run, short of the 20 a verdict needs.
  grep -qF '| `unit/test_m.py::test_g` | 0 | 0 | not measured | not measured, 3 of the 20 live mutants on its lines a verdict needs ran against it |' "$M"
  grep -qP '^harness/unit/test_m.py\ttest_g\t.*\tnot measured\t' "$R/harness/trace.tsv"
  # A unique kill is a keep on any sample.
  grep -qF '| `unit/test_m.py::test_pos` | 2 | 1 | 1, 0 | keep |' "$M"
  grep -qF '1 have no verdict, since fewer than 20 live mutants on their lines ran against them, or a measure is missing.' "$M"
  [[ $output == *"0 redundant, 0 weak"* ]]
  run env TRACE_KILL_MIN=3 python3 "$T" table "$R"
  [[ $output == *"0 redundant, 1 weak"* ]]
}

@test "table: kills from the per-merge matrix count, and a test that shares its one kill on a sample of 1 isn't redundant" {
  # Small fixtures, so the absolute floor (testFramer-0bd) is 1 here.
  export TRACE_KILL_FLOOR=1
  make_repo
  table_inputs
  rm "$R/.framer/logs/trace/kills-ran.txt" "$R/.framer/logs/trace/kills.tsv"
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\nharness/unit/test_m.py::test_pos\tsut/pkg/m.py\t3\t1\t1\t0\t\nharness/unit/test_m.py::test_g\tsut/pkg/m.py\t1\t0\t0\t0\t\n' > "$R/.framer/logs/trace/covers.tsv"
  for i in 5 $(seq 10 32); do printf 'mu_%s\tsut/pkg/m.py\t3\tsurvived\tx\n' "$i"; done >> "$R/.framer/gain/mutants-before.tsv"
  # 25 more live mutants on test_g's one line, none run against it.
  for i in $(seq 40 64); do printf 'mu_%s\tsut/pkg/m.py\t2\tsurvived\tx\n' "$i"; done >> "$R/.framer/gain/mutants-before.tsv"
  line_reports "test_pos 2,3" "test_g 2"
  matrix_rows 40
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_pos` | 2 | 1 | 1, 0 | keep |' "$M"
  grep -qF '| `unit/test_m.py::test_g` | 1 | 0 | 0, 0 | not measured, 1 of the 20 live mutants on its lines a verdict needs ran against it |' "$M"
  grep -qF '2 of 25: `mu_1`, `mu_5`' "$M"
  # With every live mutant on its lines run, a sample of 1 is the whole set.
  sed -i '/^mu_[4-6][0-9]\t/d' "$R/.framer/gain/mutants-before.tsv"
  run python3 "$T" table "$R"
  grep -qF '| `unit/test_m.py::test_g` | 1 | 0 | 0, 0 | redundant |' "$M"
  # No live mutant on its lines is no measure, never a full one.
  sed -i 's/^mu_1\tsut\/pkg\/m.py\t2\tsurvived/mu_1\tsut\/pkg\/m.py\t2\tkilled/' "$R/.framer/gain/mutants-before.tsv"
  run python3 "$T" table "$R"
  grep -qF '| `unit/test_m.py::test_g` | 0 | 0 | 0, 0 | not measured, no live mutant on its lines |' "$M"
}

# --- Live mutants on a test's own lines (testFramer-own.208) ---
# Run 11's TRACE called readable_bytes weak on mutants in functions it
# never runs, and has_change_5 redundant while its gate kill check found 10
# kills no other test has.

# m.py has f, which test_pos and test_neg run, and g, whose default sits
# on a line every test runs at import. f's mutant 4 died before the harness.
reach_repo() {
  make_repo
  printf 'def f(x):\n    if x > 0:\n        return 1\n    return 2\n\n\ndef g(flag=False):\n    return 3\n' > "$R/sut/pkg/m.py"
  git -C "$R" commit -qam "f and g"
  {
    printf '#id\tfile\tline\tstatus\tmutation\n'
    printf 'pkg.m.x_f__mutmut_1\tsut/pkg/m.py\t2\tsurvived\tx\n'
    printf 'pkg.m.x_f__mutmut_2\tsut/pkg/m.py\t3\tsurvived\tx\n'
    printf 'pkg.m.x_f__mutmut_3\tsut/pkg/m.py\t4\tsurvived\tx\n'
    printf 'pkg.m.x_f__mutmut_4\tsut/pkg/m.py\t4\tkilled\tx\n'
    printf 'pkg.m.x_g__mutmut_1\tsut/pkg/m.py\t7\tsurvived\tx\n'
    printf 'pkg.m.x_g__mutmut_2\tsut/pkg/m.py\t8\tsurvived\tx\n'
  } > "$R/.framer/gain/mutants-before.tsv"
  L="$R/.framer/logs/trace"
  mkdir -p "$L/covers"
  local n=0 t
  for t in "test_pos 1,2,3,7" "test_neg 1,2,4,7" "test_g 1,7,8"; do
    n=$((n + 1))
    echo "harness/unit/test_m.py::${t% *}" > "$L/covers/$n.id"
    printf '{"files": {"%s/sut/pkg/m.py": {"executed_lines": [%s], "executed_branches": []}}}\n' "$R" "${t#* }" > "$L/covers/$n.json"
  done
  printf 'test\tfile\tlines\tbranches\tonly\tonly_branches\tnote\n' > "$L/covers.tsv"
  printf 'harness/unit/test_m.py::test_pos\tsut/pkg/m.py\t4\t0\t1\t0\t\n' >> "$L/covers.tsv"
  printf 'harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t4\t0\t0\t0\t\nharness/unit/test_m.py::test_g\tsut/pkg/m.py\t3\t0\t1\t0\t\n' >> "$L/covers.tsv"
  printf 'classname\tname\truns\tpassed\txfail\nharness.unit.test_m\ttest_pos\t3\t3\t0\nharness.unit.test_m\ttest_neg\t3\t3\t0\nharness.unit.test_m\ttest_g\t3\t3\t0\n' > "$L/reruns.tsv"
  X="$R/.framer/logs/mutation/inc/matrix"
  mkdir -p "$X"
  printf 'mutant\tfile\tclassname\tname\tresult\tk\tnode\n' > "$X/matrix.tsv"
}

mrow() { printf '%s\tsut/pkg/m.py\tharness.unit.test_m\t%s\t%s\t1\tharness/unit/test_m.py::%s\n' "$1" "$2" "$3" "$2" >> "$X/matrix.tsv"; }

@test "table: a test is judged only on live mutants on its own lines" {
  # Small fixtures, so the absolute floor (testFramer-0bd) is 1 here.
  export TRACE_KILL_FLOOR=1
  reach_repo
  # test_neg ran g's default (g never ran for it), a dead mutant, and one on test_pos's line only.
  mrow pkg.m.x_g__mutmut_1 test_neg survived
  mrow pkg.m.x_f__mutmut_4 test_neg survived
  mrow pkg.m.x_f__mutmut_2 test_neg survived
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_neg` | 0 | 0 | 0, 0 | not measured, 0 of the 2 live mutants on its lines a verdict needs ran against it |' "$M"
  # Its 2 live mutants on its own lines, run and survived, make it weak.
  mrow pkg.m.x_f__mutmut_1 test_neg survived
  mrow pkg.m.x_f__mutmut_3 test_neg survived
  run python3 "$T" table "$R"
  grep -qF '| `unit/test_m.py::test_neg` | 0 | 0 | 0, 0 | weak, none of 2 live mutants on its lines killed |' "$M"
  grep -qP '^harness/unit/test_m.py\ttest_neg\t.*\tweak\t\t2\t0\t[^\t]*\t[^\t]*$' "$R/harness/trace.tsv"
  # At the default floor of 5, 2 live mutants are too few to call it weak.
  run env -u TRACE_KILL_FLOOR python3 "$T" table "$R"
  grep -qF '| `unit/test_m.py::test_neg` | 0 | 0 | 0, 0 | not measured, only 2 live mutants on its lines, under the 5 a verdict needs |' "$M"
  # And the floor never rises above TRACE_KILL_MIN.
  run env -u TRACE_KILL_FLOOR TRACE_KILL_MIN=2 python3 "$T" table "$R"
  grep -qF '| `unit/test_m.py::test_neg` | 0 | 0 | 0, 0 | weak, none of 2 live mutants on its lines killed |' "$M"
  head -1 "$R/harness/trace.tsv" | grep -qP '\tverdict\tflag\tlive_sample\tlive_kills\texpected_from\tkind_declared$'
  # Kills keeps every mutant run against it.
  grep -qF '| `unit/test_m.py::test_neg` | hole sut/pkg/m.py:4 |' "$M"
  grep -q '0 of 5 |$' <(grep -F '| `unit/test_m.py::test_neg` | hole' "$M")
}

@test "table: a gate kill check's kills count, so a test whose kill no other test has is a keep" {
  # Small fixtures, so the absolute floor (testFramer-0bd) is 1 here.
  export TRACE_KILL_FLOOR=1
  reach_repo
  # The matrix alone: test_neg shares its one kill with test_pos.
  mrow pkg.m.x_f__mutmut_1 test_pos killed
  mrow pkg.m.x_f__mutmut_1 test_neg killed
  mrow pkg.m.x_f__mutmut_3 test_neg survived
  run python3 "$T" table "$R"
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_neg` | 1 | 0 | 0, 0 | redundant |' "$M"
  # Its bead's kill check found it kills f's mutant 3, which the matrix missed.
  K="$R/.framer/logs/kill/framer-unit-neg/kills"
  mkdir -p "$K/base" "$K/1" "$K/2"
  printf '<testsuite><testcase classname="harness.unit.test_m" name="test_neg"/></testsuite>\n' > "$K/base/unit.xml"
  echo pkg.m.x_f__mutmut_3 > "$K/1/id"
  printf '<testsuite><testcase classname="harness.unit.test_m" name="test_neg"><failure/></testcase></testsuite>\n' > "$K/1/unit.xml"
  # A run whose tests failed to collect counts for nothing.
  echo pkg.m.x_f__mutmut_1 > "$K/2/id"
  printf '<testsuite><testcase classname="" name="test_m"><error message="collection failure"/></testcase></testsuite>\n' > "$K/2/unit.xml"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  grep -qF '| `unit/test_m.py::test_neg` | 2 | 1 | 0, 0 | keep |' "$M"
  grep -qF '| `pkg.m.x_f__mutmut_3` | `sut/pkg/m.py` | x | `unit/test_m.py::test_neg` |' "$M"
}

@test "table: a strict expected failure gets its own verdict, not weak" {
  reach_repo
  printf 'classname\tname\truns\tpassed\txfail\nharness.unit.test_m\ttest_pos\t3\t3\t0\nharness.unit.test_m\ttest_neg\t3\t3\t0\nharness.unit.test_m\ttest_g\t3\t3\t3\n' > "$R/.framer/logs/trace/reruns.tsv"
  mrow pkg.m.x_g__mutmut_2 test_g survived
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_g` | 0 | 0 | 1, 0 | expected failure, it records a bug, so kills don'"'"'t judge it |' "$M"
  grep -qF '1 are expected failures' "$M"
  [[ $output == *"0 redundant, 0 weak"* ]]
}

@test "table: a strict expected failure keeps its verdict with no mutation data at all (testFramer-own.246)" {
  # Run demo-qs-1 had no mutants, so every test read not measured, the 5
  # strict xfails too, and the report counted 0 bugs.
  make_repo
  L="$R/.framer/logs/trace"
  printf 'classname\tname\truns\tpassed\txfail\nharness.unit.test_m\ttest_pos\t3\t3\t0\nharness.unit.test_m\ttest_neg\t3\t3\t0\nharness.unit.test_m\ttest_g\t3\t3\t3\n' > "$L/reruns.tsv"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  M="$R/harness/TRACE.md"
  grep -qF '| `unit/test_m.py::test_g` | not measured | not measured | not measured | expected failure, it records a bug, so kills don'"'"'t judge it |' "$M"
  grep -qP '^harness/unit/test_m.py\ttest_g\t.*\texpected failure\t' "$R/harness/trace.tsv"
  grep -qF '| `unit/test_m.py::test_pos` | not measured | not measured | not measured | not measured |' "$M"
  grep -qF '1 are expected failures' "$M"
  grep -qF ' 2 have no verdict' "$M"
}

@test "table: a kill check run from before mutapply that put a method mutant in another class counts for nothing" {
  # Small fixtures, so the absolute floor (testFramer-0bd) is 1 here.
  export TRACE_KILL_FLOOR=1
  reach_repo
  printf 'class A:\n    def f(self):\n        return 1\n\n\nclass B:\n    def f(self):\n        return 2\n' > "$R/sut/pkg/c.py"
  git -C "$R" add -A && git -C "$R" commit -qm classes
  printf 'pkg.c.xǁBǁf__mutmut_1\tsut/pkg/c.py\t8\tsurvived\tx\n' >> "$R/.framer/gain/mutants-before.tsv"
  printf '{"files": {"%s/sut/pkg/m.py": {"executed_lines": [1, 7, 8]}, "%s/sut/pkg/c.py": {"executed_lines": [1, 2, 6, 7, 8]}}}\n' "$R" "$R" > "$R/.framer/logs/trace/covers/3.json"
  K="$R/.framer/logs/kill/framer-unit-g/kills"
  mkdir -p "$K/base" "$K/1"
  printf '<testsuite><testcase classname="harness.unit.test_m" name="test_g"/></testsuite>\n' > "$K/base/unit.xml"
  echo 'pkg.c.xǁBǁf__mutmut_1' > "$K/1/id"
  cp "$K/base/unit.xml" "$K/1/unit.xml"
  # mutmut 3.8.1's apply: B's mutant body in A.f.
  sed '3s/return 1/return 3/' "$R/sut/pkg/c.py" > "$K/1/mutant.src"
  run python3 "$T" table "$R"
  [ "$status" -eq 0 ]
  grep -qF '| `unit/test_m.py::test_g` | 0 | 0 | 1, 0 | not measured, 0 of the 3 live mutants on its lines a verdict needs ran against it |' "$R/harness/TRACE.md"
}

# testFramer-own.190: run 12's first cover-run called uv, which only the
# working repo's devbox env has, and failed at merges 4 and 5.
@test "trace.sh covers: the working repo's devbox PATH is loaded, so a cover-run's runner is found, and PYTHONPATH keeps its paths" {
  make_repo
  mkdir -p "$D/dbx/bin" "$D/bin"
  printf '#!/usr/bin/env bash\nprintf "{\\"files\\": {\\"%%s/sut/pkg/m.py\\": {\\"executed_lines\\": [1, 2], \\"executed_branches\\": []}}}" "$ROOT" > "$OUT"\necho "$PYTHONPATH" >> "$ROOT/pp"\n' > "$D/dbx/bin/fakeuv"
  printf '#!/usr/bin/env bash\necho "export PATH=%s:\\$PATH; export PYTHONPATH=/devbox/only"\n' "$D/dbx/bin" > "$D/bin/devbox"
  chmod +x "$D/dbx/bin/fakeuv" "$D/bin/devbox"
  echo '{}' > "$R/devbox.json"
  printf 'harness/unit/test_m.py\ttest_neg\n' > "$D/tests.tsv"
  PATH="$D/bin:$PATH" PYTHONPATH=/kept run bash "$TS" covers "$R" --run 'fakeuv' --tests "$D/tests.tsv" --logs "$D/inc"
  [ "$status" -eq 0 ]
  grep -qP '^harness/unit/test_m.py::test_neg\tsut/pkg/m.py\t2\t' "$D/inc/covers.tsv"
  [[ $(cat "$R/pp") == *"/kept"* && $(cat "$R/pp") != *"/devbox/only"* ]]
}

# testFramer-2fw.10: TRACE matches a JUnit case to its test the same way.
@test "a JUnit case fills a test name's template literal, and a literal name still matches exactly" {
  run python3 -c '
import sys; sys.path.insert(0, sys.argv[1])
import trace as t
print(t.junit_key_matches("lexer-test", "throws on a quote leaving key msgid", "harness/component/lexer-test.js", "throws on a quote leaving key ${key}"))
print(t.junit_key_matches("lexer-test", "throws on a quote leaving key", "harness/component/lexer-test.js", "throws on a quote leaving key ${key}"))
print(t.junit_key_matches("lexer-test", "plain", "harness/component/lexer-test.js", "plain"))
print(t.same_name("for 3 strings", "for ${n} items"))
' "$BATS_TEST_DIRNAME"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'True\nFalse\nTrue\nFalse')" ]
}
