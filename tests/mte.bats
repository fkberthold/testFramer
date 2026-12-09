#!/usr/bin/env bats
# Mutation reports in the mutation testing elements schema (testFramer-own.155):
# mte.py writes the rig's mutmut results as one, reads Stryker and PIT
# reports, and checks a report against the copy in tree/mte/ plus the rig's
# x-framer extension. The samples in tests/connectors/samples:
#   strykerjs.json   StrykerJS 10.1.1 on fixtures/sut-lib, statusReason dropped
#   stryker-net.json Stryker.NET, the csharp-example from mutation-testing-elements
#   stryker4s.json   Stryker4s, the scala-example there, first 3 files
#   pit-report.js    PIT, the pitest-example there, as prettier left it
# The three published ones come from stryker-mutator/mutation-testing-elements
# at 4336628f, packages/elements/testResources.

setup() {
  T="$BATS_TEST_DIRNAME/../skills/framer-run/tree"
  S="$BATS_TEST_DIRNAME/connectors/samples"
  R="$BATS_TEST_TMPDIR/run"
  O="$BATS_TEST_TMPDIR/out.json"
}

make_run() {
  python3 - "$R" <<'PY'
import os, sys
root = sys.argv[1]
def w(p, text):
    p = os.path.join(root, p)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w").write(text)
HOSTILE = '<img src=x onerror="window.__pwned=1">'
w("sut/pkg/orders.py", 'def order(n):\n    if n > 5:\n        return "refused"\n    return "ok"\n')
w(".framer/gain/mutants-after.tsv", "# id\tfile\tline\tstatus\tmutation\tkind\n"
  "m1\tsut/pkg/orders.py\t2\tsurvived\t> -> >=\tboundary\n"
  "m2\tsut/pkg/orders.py\t3\tkilled\t\"refused\" -> \"XXrefusedXX\"\tstring\n"
  "m3\tsut/pkg/orders.py\t4\tno-tests\t\"ok\" -> None\tnone\n"
  "m4\tsut/pkg/orders.py\t2\tsuspicious\tn -> " + HOSTILE + "\tname\n")
w(".framer/gain/survivors-after.tsv", "# id\tfile\tline\tchange\tclass\tequivalent\twhy\n"
  "m1\tsut/pkg/orders.py\t2\t> -> >=\tbehavior\tno\tboundary the tests don't pin " + HOSTILE + "\n")
w("harness/trace.tsv", "file\ttest\tdriver\tproves\toracle\tkind\tlines\tbranches\tonly\treruns_passed\treruns_run\tkills\tkills_run\tkilled\n"
  "harness/test_o.py\ttest_big\td\tp\to\tspec\t3\t1\t1\t3\t3\t1\t4\tm2\n"
  "harness/test_o.py\ttest_text\td\tp\to\tspec\t3\t1\t1\t3\t3\t1\t4\tm2\n")
PY
}

@test "from-mutmut: one side as a report that passes the schema and the x-framer extension" {
  make_run
  python3 "$T/mte.py" from-mutmut "$R" after --out "$O"
  run python3 "$T/mte.py" check "$O"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok, 1 files, 4 mutants" ]]
  q() { jq -cr "$1" "$O"; }
  [ "$(q '.["x-framer"]')" = '{"version":"1","side":"after","tool":"mutmut","killsMeasured":true}' ]
  [ "$(q '[.files["sut/pkg/orders.py"].mutants[] | .status] | join(",")')" = "Survived,Killed,NoCoverage,RuntimeError" ]
  # The old text sits once on the line, so the location covers it.
  [ "$(q '.files["sut/pkg/orders.py"].mutants[0] | [.location.start.column, .location.end.column, .replacement] | join(",")')" = "10,11,>=" ]
  [ "$(q '.files["sut/pkg/orders.py"].mutants[0]["x-framer"] | [.class, .triage.class, .outcome] | join(",")')" = "behavior,behavior,survived" ]
  # Each test that kills it, with killedByAll saying the list is whole.
  [ "$(q '.files["sut/pkg/orders.py"].mutants[1] | [(.killedBy | join(" ")), .["x-framer"].killedByAll] | join(",")')" = "harness/test_o.py::test_big harness/test_o.py::test_text,true" ]
  [ "$(q '.files["sut/pkg/orders.py"].mutants[3] | [.statusReason, .["x-framer"].outcome] | join(",")')" = "mutmut: suspicious,suspicious" ]
  [ "$(q '.testFiles["harness/test_o.py"].tests | length')" = 2 ]
}

@test "from-mutmut: no table for that side exits 1, and check names a broken extension" {
  make_run
  run python3 "$T/mte.py" from-mutmut "$R" before
  [ "$status" -eq 1 ]
  [[ "$output" == *"mutants-before.tsv isn't there"* ]]
  python3 "$T/mte.py" from-mutmut "$R" after --out "$O"
  jq '.files["sut/pkg/orders.py"].mutants[0]["x-framer"].class = "nice" | .files["sut/pkg/orders.py"].mutants[1].status = "Dead"' "$O" > "$BATS_TEST_TMPDIR/bad.json"
  run python3 "$T/mte.py" check "$BATS_TEST_TMPDIR/bad.json"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ "$output" == *'mutants[0].x-framer.class: is '"'nice'"', want one of'* ]]
  [[ "$output" == *'mutants[1].status: is '"'Dead'"', want one of'* ]]
}

@test "read: a round trip keeps outcome, class, triage and killers" {
  make_run
  python3 "$T/mte.py" from-mutmut "$R" after --out "$O"
  run python3 "$T/mte.py" read "$O"
  [ "$status" -eq 0 ]
  echo "$output" > "$BATS_TEST_TMPDIR/ms.json"
  q() { jq -cr "$1" "$BATS_TEST_TMPDIR/ms.json"; }
  [ "$(q '[.[] | .outcome] | join(",")')" = "survived,killed,no-tests,suspicious" ]
  [ "$(q '.[0] | [.id, .file, .line, .operator, .text, .class] | join("|")')" = 'm1|sut/pkg/orders.py|2|boundary|    if n >= 5:|behavior' ]
  [ "$(q '.[1].killers | join(" ")')" = "harness/test_o.py::test_big harness/test_o.py::test_text" ]
  [[ "$(q '.[0].triage.why')" == *'<img src=x onerror="window.__pwned=1">' ]]
}

@test "read: StrykerJS JSON from the sut-lib fixture, and the same report inside its HTML" {
  run python3 "$T/mte.py" check "$S/strykerjs.json"
  [ "$status" -eq 0 ]
  python3 "$T/mte.py" read "$S/strykerjs.json" > "$O"
  [ "$(jq 'length' "$O")" = 101 ]
  [ "$(jq -c 'group_by(.outcome) | map([.[0].outcome, length])' "$O")" = '[["killed",93],["survived",7],["timeout",1]]' ]
  [ "$(jq -r '.[] | select(.id == "3") | [.file, .line, .operator, .text] | join("|")' "$O")" = 'src/ops.ts|12|ArrayDeclaration|  const out: Range[] = ["Stryker was here"];' ]
  # The HTML report assigns the JSON to app.report and splits each "<" with "+".
  python3 - "$S/strykerjs.json" "$BATS_TEST_TMPDIR/mutation.html" <<'PY'
import json, sys
text = json.dumps(json.load(open(sys.argv[1]))).replace("<", '<"+"')
open(sys.argv[2], "w").write("<script>el.report = {x: 1};</script><script>\n const app = document.querySelector('mutation-test-report-app');\n app.report = " + text + ";\n</script>")
PY
  python3 "$T/mte.py" read "$BATS_TEST_TMPDIR/mutation.html" > "$BATS_TEST_TMPDIR/html.json"
  cmp "$O" "$BATS_TEST_TMPDIR/html.json"
}

@test "read: Stryker.NET, Stryker4s and PIT's published samples, with older status names and int ids" {
  python3 "$T/mte.py" read "$S/stryker-net.json" > "$O"
  [ "$(jq -c 'group_by(.outcome) | map([.[0].outcome, length])' "$O")" = '[["compile-error",2],["ignored",1],["killed",2],["pending",1],["survived",11],["timeout",1]]' ]
  [ "$(jq -r '.[0] | [.id, .line, .text] | join("|")' "$O")" = $'0|9|\t\t\twhile(second < 0) {' ]
  python3 "$T/mte.py" read "$S/stryker4s.json" > "$O"
  [ "$(jq 'length' "$O")" = 18 ]
  [ "$(jq -r '[.[].file] | unique | length' "$O")" = 3 ]
  # PIT's report.js, as the published sample holds it, is a JS literal.
  python3 "$T/mte.py" read "$S/pit-report.js" > "$O"
  [ "$(jq -c 'group_by(.outcome) | map([.[0].outcome, length])' "$O")" = '[["killed",53],["no-tests",21],["runtime-error",1],["survived",12]]' ]
  [ "$(jq -r '.[0] | [.file, .line, .operator, .text] | join("|")' "$O")" = 'org/pitest/elements/models/PackageSummaryData.java|20|NegateConditionalsMutator|negated conditional' ]
  # The current schema wants string ids and versions, so the old ones don't pass check.
  run python3 "$T/mte.py" check "$S/stryker-net.json"
  [ "$status" -eq 1 ]
  [[ "$output" == *".id: is int, want string"* ]]
}

@test "the JS literal reader takes quotes, bare keys, joins and comments, and runs nothing" {
  printf "x.report = {\n  // a comment\n  a: 'it\\\\'s', \"b\": [1, -2.5e1, true, null,],\n  c: 'one' +\n 'two', d: undefined, /* gone */\n};\n" > "$BATS_TEST_TMPDIR/r.js"
  run python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import mte, json; print(json.dumps(mte.load(open(sys.argv[2]).read()), sort_keys=True))' "$T" "$BATS_TEST_TMPDIR/r.js"
  echo "$output"
  [ "$output" = '{"a": "it'"'"'s", "b": [1, -25.0, true, null], "c": "onetwo", "d": null}' ]
  printf 'x.report = {a: alert(1)};\n' > "$BATS_TEST_TMPDIR/bad.js"
  run python3 "$T/mte.py" read "$BATS_TEST_TMPDIR/bad.js"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unexpected '('"* ]]
}

@test "explore.py reads reports in .framer/logs/mutation/<side>, with triage from the extension" {
  make_run
  python3 "$T/mte.py" from-mutmut "$R" after --out "$O"
  mkdir -p "$R/.framer/logs/mutation/after" "$R/.framer/logs/mutation/before"
  mv "$O" "$R/.framer/logs/mutation/after/mutmut.json"
  rm "$R/.framer/gain/mutants-after.tsv" "$R/.framer/gain/survivors-after.tsv"
  # A Stryker report on before, for a file the run holds at sut/src/ops.ts.
  mkdir -p "$R/sut/src" && printf 'x\n' > "$R/sut/src/ops.ts"
  cp "$S/strykerjs.json" "$R/.framer/logs/mutation/before/mutation.json"
  FRAMER_OUTLINE=off python3 "$BATS_TEST_DIRNAME/../skills/framer-run/explore.py" "$R" > /dev/null
  OUT="$R/.framer/viewer/explore/tree.json"
  python3 "$T/check.py" "$OUT"
  [ "$(jq -r '.measured | [.mutants_before, .mutants_after, .survivors_after] | map(tostring) | join(",")' "$OUT")" = "true,true,true" ]
  c=$(jq -r '.project.groups[] | select(any(.files[]; .path == "sut/pkg/orders.py")) | .chunk' "$OUT")
  jq -r '.files[] | select(.path == "sut/pkg/orders.py") | .mutants[] | select(.id == "m1") | [.outcome.after, .class.after, .triage.after.class] | join(",")' "$R/.framer/viewer/explore/$c" > "$BATS_TEST_TMPDIR/m1"
  [ "$(cat "$BATS_TEST_TMPDIR/m1")" = "survived,behavior,behavior" ]
  [ "$(jq -r '.files[] | select(.path == "sut/pkg/orders.py") | .mutants[] | select(.id == "m2") | .killers | length' "$R/.framer/viewer/explore/$c")" = 2 ]
  c=$(jq -r '.project.groups[] | select(any(.files[]; .path == "sut/src/ops.ts")) | .chunk' "$OUT")
  [ "$(jq -r '.files[] | select(.path == "sut/src/ops.ts") | .totals.mutants.before.total' "$R/.framer/viewer/explore/$c")" = 53 ]
}
