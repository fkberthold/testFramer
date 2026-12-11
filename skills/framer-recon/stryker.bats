#!/usr/bin/env bats
# stryker.py runs Stryker4s through the mutation lane by mutant id
# (testFramer-own.197). Stryker4s runs whole files and numbers its mutants
# afresh each run, so the script gives them stable ids, runs a file at a
# time and keeps each status under a hash of the copy's inputs.

bats_require_minimum_version 1.5.0

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  SP="$BATS_TEST_DIRNAME/stryker.py"
  MS="$BATS_TEST_DIRNAME/mutants.sh"
  KM="$BATS_TEST_DIRNAME/killmatrix.py"
  D="$BATS_TEST_TMPDIR"
  W="$D/work"
  mkdir -p "$W/src/main/scala/tiny" "$W/src/test/scala/tiny" "$D/bin"
  # The scala-prep sample, as the prep measured it (rehearsals/scala-prep.md).
  cat > "$W/src/main/scala/tiny/Price.scala" <<'EOF'
package tiny

object Price {
  def discount(total: Int, member: Boolean): Int =
    if (total <= 0) 0
    else if (member && total >= 100) total - total / 10
    else total

  def grade(score: Int): String =
    if (score >= 90) "A"
    else if (score >= 75) "B"
    else "C"
}
EOF
  printf 'package tiny\n\nclass PriceSuite extends munit.FunSuite {\n  test("grade A") {}\n}\n' > "$W/src/test/scala/tiny/PriceSuite.scala"
  printf 'stryker4s {\n  mutate: ["src/main/scala/**/*.scala"]\n}\n' > "$W/stryker4s.conf"
  # 8 of the 24 mutants Stryker4s 1.1.1 wrote for it on 2026-12-06, trimmed.
  cat > "$D/report.json" <<'EOF'
{"schemaVersion":"2","thresholds":{"high":80,"low":60},"projectRoot":"/x","framework":{"name":"Stryker4s","version":"1.1.1"},"files":{"src/main/scala/tiny/Price.scala":{"language":"scala","source":"package tiny\n\nobject Price {\n  def discount(total: Int, member: Boolean): Int =\n    if (total <= 0) 0\n    else if (member && total >= 100) total - total / 10\n    else total\n\n  def grade(score: Int): String =\n    if (score >= 90) \"A\"\n    else if (score >= 75) \"B\"\n    else \"C\"\n}\n","mutants":[{"id":"0","mutatorName":"EqualityOperator","replacement":">","location":{"start":{"line":6,"column":30},"end":{"line":6,"column":32}},"status":"Survived","coveredBy":["0","1","2"],"testsCompleted":3},{"id":"1","mutatorName":"EqualityOperator","replacement":"<","location":{"start":{"line":6,"column":30},"end":{"line":6,"column":32}},"status":"Killed","coveredBy":["0","1","2"],"killedBy":["0"],"testsCompleted":3},{"id":"18","mutatorName":"StringLiteral","replacement":"\"\"","location":{"start":{"line":10,"column":22},"end":{"line":10,"column":25}},"status":"Killed","coveredBy":["0","1","2"],"killedBy":["2"],"testsCompleted":3},{"id":"2","mutatorName":"EqualityOperator","replacement":"==","location":{"start":{"line":6,"column":30},"end":{"line":6,"column":32}},"status":"Killed","coveredBy":["0","1","2"],"killedBy":["0"],"testsCompleted":3},{"id":"3","mutatorName":"LogicalOperator","replacement":"||","location":{"start":{"line":6,"column":21},"end":{"line":6,"column":23}},"status":"Killed","coveredBy":["0","1","2"],"killedBy":["1"],"testsCompleted":3},{"id":"6","mutatorName":"EqualityOperator","replacement":"<","location":{"start":{"line":5,"column":15},"end":{"line":5,"column":17}},"status":"Survived","coveredBy":["0","1","2"],"testsCompleted":3},{"id":"7","mutatorName":"EqualityOperator","replacement":">=","location":{"start":{"line":5,"column":15},"end":{"line":5,"column":17}},"status":"Killed","coveredBy":["0","1","2"],"killedBy":["0","1"],"testsCompleted":3},{"id":"8","mutatorName":"EqualityOperator","replacement":"==","location":{"start":{"line":5,"column":15},"end":{"line":5,"column":17}},"status":"Survived","coveredBy":["0","1","2"],"testsCompleted":3}]}},"testFiles":{"tiny/PriceSuite.scala":{"tests":[{"id":"0","name":"tiny.PriceSuite.member over 100 gets ten percent off"},{"id":"1","name":"tiny.PriceSuite.non member pays full"},{"id":"2","name":"tiny.PriceSuite.grade A"}]}}}
EOF
  # A fake sbt stryker: logs the conf it ran with and writes $FAKE_REPORT
  # as Stryker4s does, or fails its initial test run with FAKE_FAIL.
  cat > "$D/bin/fakestryker" <<'SH'
#!/usr/bin/env bash
{ echo "== call"; cat stryker4s.conf; echo "env MR_TEST_DB_PORT=${MR_TEST_DB_PORT:-} SOURCED=${SOURCED:-}"; } >> "$FAKE_CALLS"
[[ -z ${FAKE_SLEEP:-} ]] || sleep "$FAKE_SLEEP"
if [[ -n ${FAKE_FAIL:-} ]]; then echo "[error] stryker4s.exception.InitialTestRunFailedException: Initial test run failed."; exit 1; fi
d=target/stryker4s-report/$(date +%s%N); mkdir -p "$d"
if grep -q NoTestMatchesThis stryker4s.conf; then
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))
for f in r["files"].values():
    for m in f["mutants"]:
        m["status"] = "NoCoverage"; [m.pop(k, None) for k in ("killedBy", "coveredBy", "testsCompleted")]
json.dump(r, open(sys.argv[2], "w"))' "$FAKE_REPORT" "$d/report.json"
else cp "$FAKE_REPORT" "$d/report.json"; fi
echo "[info] Written JSON report to $d/report.json"
SH
  chmod +x "$D/bin/fakestryker"
  export FAKE_CALLS="$D/calls" FAKE_REPORT="$D/report.json" STRYKER_CMD="bash $D/bin/fakestryker"
}

ids() { (cd "$W" && python3 "$SP" catalog "$D/report.json" | cut -f1); }

@test "catalog: stable ids, the file from the repo root, the line, the rig's kind and the change" {
  run python3 "$SP" catalog "$D/report.json"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 8 ]
  [ "${lines[0]}" = "src/main/scala/tiny/Price.scala:5:15:0	sut/src/main/scala/tiny/Price.scala	5	boundary	<= -> <" ]
  [[ $output == *"src/main/scala/tiny/Price.scala:5:15:1	sut/src/main/scala/tiny/Price.scala	5	boundary	<= -> =="* ]]
  [[ $output == *"src/main/scala/tiny/Price.scala:6:21:0	sut/src/main/scala/tiny/Price.scala	6	logic	&& -> ||"* ]]
  [[ $output == *"src/main/scala/tiny/Price.scala:10:22:0	sut/src/main/scala/tiny/Price.scala	10	string	"* ]]
  [ "${lines[7]}" = "src/main/scala/tiny/Price.scala:10:22:0	sut/src/main/scala/tiny/Price.scala	10	string	\"A\" -> \"\"" ]
}

# Stryker4s numbers mutants in the order it finds them, so another run or
# another mutate glob numbers them differently. The ids come from the source.
@test "catalog: a run that numbers and orders the mutants differently gives the same ids" {
  python3 "$SP" catalog "$D/report.json" > "$D/a.tsv"
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))
f=r["files"]["src/main/scala/tiny/Price.scala"]; f["mutants"].reverse()
for i, m in enumerate(f["mutants"]): m["id"] = str(100 + i)
json.dump(r, open(sys.argv[2], "w"))' "$D/report.json" "$D/b.json"
  python3 "$SP" catalog "$D/b.json" > "$D/b.tsv"
  cmp "$D/a.tsv" "$D/b.tsv"
}

@test "by-file: each file's mutants run together, files in the order they first show" {
  printf 'a1\tsut/a.scala\nb1\tsut/b.scala\na2\tsut/a.scala\nb2\tsut/b.scala\n' | python3 "$SP" by-file > "$D/q"
  [ "$(cut -f1 "$D/q" | paste -sd' ')" = "a1 a2 b1 b2" ]
}

@test "list: one run with a filter no test matches, catalog rows on stdout and Stryker's output on stderr" {
  cd "$W"
  run --separate-stderr python3 "$SP" list src/main/scala/tiny/Price.scala
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 8 ]
  [[ ${lines[0]} == "src/main/scala/tiny/Price.scala:5:15:0	sut/"* ]]
  [[ $stderr == *"Written JSON report"* ]]
  [[ $stderr == *"stryker: listed 8 mutants in 1 files"* ]]
  grep -q 'stryker4s.test-filter = \["framer.stryker.NoTestMatchesThis"\]' "$D/calls"
  grep -q 'stryker4s.mutate = \["src/main/scala/tiny/Price.scala"\]' "$D/calls"
  [ -s .stryker-lane/list.json ]
  # The SUT's conf is back as it was.
  [ "$(cat stryker4s.conf)" = "$(printf 'stryker4s {\n  mutate: ["src/main/scala/**/*.scala"]\n}')" ]
}

@test "run: one call a file, its statuses kept, and a second call with the same inputs runs nothing" {
  cd "$W"
  mapfile -t all < <(ids)
  run python3 "$SP" run "${all[@]:0:3}"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^== call' "$D/calls")" -eq 1 ]
  grep -q 'stryker4s.mutate = \["src/main/scala/tiny/Price.scala"\]' "$D/calls"
  grep -q 'stryker4s.reporters = \["console", "json"\]' "$D/calls"
  grep -q 'stryker4s.thresholds.break = 0' "$D/calls"
  [[ $output == *"stryker: src/main/scala/tiny/Price.scala: 8 mutants in "*" s, 5 killed, 3 survived"* ]]
  ! grep -q "stryker.py: lines below" stryker4s.conf
  run python3 "$SP" run "${all[@]}"
  [ "$status" -eq 0 ]
  [[ $output == *"all 8 ids have a status for these inputs, so nothing ran"* ]]
  [ "$(grep -c '^== call' "$D/calls")" -eq 1 ]
  run python3 "$SP" results
  [ "${#lines[@]}" -eq 8 ]
  [[ $output == *"src/main/scala/tiny/Price.scala:5:15:2	killed"* ]]
  [[ $output == *"src/main/scala/tiny/Price.scala:6:30:2	survived"* ]]
}

# A merge changes the harness, and its mutants must run against it again.
@test "run: a changed test file is a new input, so the mutants run again and old statuses don't print" {
  cd "$W"
  mapfile -t all < <(ids)
  python3 "$SP" run "${all[@]}" > /dev/null
  mkdir -p harness/unit/src/test/scala/tiny
  printf 'package tiny\nclass HarnessSuite extends munit.FunSuite\n' > harness/unit/src/test/scala/tiny/HarnessSuite.scala
  [ -z "$(python3 "$SP" results)" ]
  python3 "$SP" run "${all[0]}" > /dev/null
  [ "$(grep -c '^== call' "$D/calls")" -eq 2 ]
  [ "$(python3 "$SP" results | wc -l)" -eq 8 ]
  # Build output and the harness's results don't count as inputs.
  mkdir -p target harness/results && echo x > target/a.class && echo y > harness/results/TEST-a.xml
  [ "$(python3 "$SP" results | wc -l)" -eq 8 ]
}

@test "run: the report keeps stable ids, test files from the repo root and killers as file::test" {
  cd "$W"
  mapfile -t all < <(ids)
  python3 "$SP" run "${all[0]}" > /dev/null
  rep=$(ls .stryker-lane/reports/*.json)
  python3 "$BATS_TEST_DIRNAME/../framer-run/tree/mte.py" check "$rep"
  run python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))
m=[m for m in r["files"]["src/main/scala/tiny/Price.scala"]["mutants"] if m["id"].endswith(":5:15:2")][0]
print(" | ".join(m["killedBy"])); print(list(r["testFiles"]))' "$rep"
  [ "${lines[0]}" = "sut/src/test/scala/tiny/PriceSuite.scala::member over 100 gets ten percent off | sut/src/test/scala/tiny/PriceSuite.scala::non member pays full" ]
  [ "${lines[1]}" = "['sut/src/test/scala/tiny/PriceSuite.scala']" ]
}

@test "run: a harness test file keeps its harness/ path" {
  cd "$W"
  mkdir -p harness/unit/src/test/scala/tiny
  printf 'class HarnessSuite { test("grade A") }\n' > harness/unit/src/test/scala/tiny/HarnessSuite.scala
  sed 's#tiny/PriceSuite.scala#tiny/HarnessSuite.scala#; s#tiny.PriceSuite\.#tiny.HarnessSuite.#g' "$D/report.json" > "$D/h.json"
  FAKE_REPORT="$D/h.json" python3 "$SP" run "$(ids | head -n 1)" > /dev/null
  grep -q '"harness/unit/src/test/scala/tiny/HarnessSuite.scala::grade A"' .stryker-lane/reports/*.json
}

@test "run: Stryker4s's failing exit and output pass through, and nothing is recorded" {
  cd "$W"
  FAKE_FAIL=1 run python3 "$SP" run "$(ids | head -n 1)"
  [ "$status" -eq 1 ]
  [[ $output == *"Initial test run failed"* ]]
  [[ $output == *"Stryker4s exited 1, so nothing is recorded"* ]]
  [ -z "$(python3 "$SP" results)" ]
  ! grep -q "stryker.py: lines below" stryker4s.conf
}

@test "run: a call stopped mid-run puts the conf back, and a marker a killed run left is stripped" {
  cd "$W"
  FAKE_SLEEP=5 python3 "$SP" run "$(ids | head -n 1)" > "$D/out" 2>&1 &
  pid=$!
  for _ in $(seq 50); do grep -q '^== call' "$D/calls" 2>/dev/null && break; sleep 0.1; done
  grep -q "stryker.py: lines below" stryker4s.conf
  kill -TERM "$pid"
  wait "$pid" || true
  ! grep -q "stryker.py: lines below" stryker4s.conf
  printf '# stryker.py: lines below are its own, for one call\nstryker4s.mutate = ["x"]\n' >> stryker4s.conf
  python3 "$SP" results > /dev/null
  ! grep -q "stryker.py: lines below" stryker4s.conf
}

# The acceptance for the bead: mutants-before.tsv rows from a Stryker4s run.
@test "results feed mutants.sh rows: mutants-before.tsv rows with file, line, status, change and kind" {
  cd "$W"
  python3 "$SP" catalog "$D/report.json" > "$D/catalog.tsv"
  bash "$MS" queue 91 < "$D/catalog.tsv" | python3 "$SP" by-file > "$D/queue.tsv"
  cut -f1 "$D/queue.tsv" > "$D/ran.txt"
  python3 "$SP" run $(cat "$D/ran.txt") > /dev/null
  python3 "$SP" results | bash "$MS" rows "$D/catalog.tsv" "$D/ran.txt" > "$D/before.tsv"
  [ "$(wc -l < "$D/before.tsv")" -eq 8 ]
  grep -qP '^src/main/scala/tiny/Price.scala:5:15:2\tsut/src/main/scala/tiny/Price.scala\t5\tkilled\t<= -> >=\tboundary$' "$D/before.tsv"
  grep -qP '^src/main/scala/tiny/Price.scala:6:30:2\tsut/src/main/scala/tiny/Price.scala\t6\tsurvived\t>= -> >\tboundary$' "$D/before.tsv"
  run bash "$MS" score "$D/before.tsv"
  [[ $output == *"all	8	5	3	0	62.5%"* ]]
}

@test "results: a pending mutant reads not-checked, so rows drops it" {
  cd "$W"
  sed 's/"status":"Survived"/"status":"Pending"/g' "$D/report.json" > "$D/p.json"
  FAKE_REPORT="$D/p.json" python3 "$SP" run "$(ids | head -n 1)" > /dev/null
  [ "$(python3 "$SP" results | grep -c 'not-checked$')" -eq 3 ]
}

# The kill check's apply: one mutant into the tree, undone by git.
@test "apply: puts one mutant in the target from its location and replacement, and git restores it" {
  T="$D/tree"
  mkdir -p "$T/sut/src/main/scala/tiny"
  cp "$W/src/main/scala/tiny/Price.scala" "$T/sut/src/main/scala/tiny/"
  git -C "$T" init -q && git -C "$T" add -A && git -C "$T" commit -qm base
  python3 "$SP" catalog "$D/report.json" > /dev/null
  (cd "$W" && python3 "$SP" run "$(ids | head -n 1)" > /dev/null)
  rep=$(ls "$W"/.stryker-lane/reports/*.json)
  run python3 "$SP" apply "$rep" "src/main/scala/tiny/Price.scala:5:15:0" "$T/sut/src/main/scala/tiny/Price.scala"
  [ "$status" -eq 0 ]
  [[ $output == *"applied src/main/scala/tiny/Price.scala:5:15:0 (EqualityOperator)"* ]]
  [ "$(git -C "$T" diff --numstat | cut -f1,2)" = "1	1" ]
  grep -q '    if (total < 0) 0' "$T/sut/src/main/scala/tiny/Price.scala"
  git -C "$T" checkout -q -- sut
  [ -z "$(git -C "$T" status --short)" ]
  # A tree whose text differs at the location gets no mutant.
  sed -i 's/total <= 0/total <  0/' "$T/sut/src/main/scala/tiny/Price.scala"
  run python3 "$SP" apply "$rep" "src/main/scala/tiny/Price.scala:5:15:0" "$T/sut/src/main/scala/tiny/Price.scala"
  [ "$status" -eq 1 ]
  [[ $output == *"doesn't hold src/main/scala/tiny/Price.scala:5:15:0's text at line 5, so it isn't applied"* ]]
  run python3 "$SP" apply "$rep" "nope:1:1:0" "$T/sut/src/main/scala/tiny/Price.scala"
  [ "$status" -eq 1 ]
}

# A StrykerJS lane leaves one report a module, with Stryker's ids from 0 in
# each, and work/reports/m.json from another round, holding lib/a.js's
# mutants numbered and ordered another way (testFramer-6w8.21). Its stable
# ids read file#line:column:mutator:n.
js_tree() {
  J="$D/js"
  cp -R "$BATS_TEST_DIRNAME/../../tests/fixtures/strykerjs" "$J"
  T="$D/tree"
  mkdir -p "$T/sut"
  cp -R "$J/lib" "$T/sut/"
  git -C "$T" init -q && git -C "$T" add -A && git -C "$T" commit -qm base
}

@test "apply: a StrykerJS stable id finds its mutant by file, line, column and mutator, in reports whose ids collide" {
  js_tree
  # A report Stryker is still writing doesn't load, and is skipped.
  : > "$J/work/reports/partial.json"
  # The globs are quoted, so stryker.py expands them.
  run --separate-stderr python3 "$SP" apply "$J/m-*.json" "$J/work/reports/*.json" "lib/b.js#1:30:ArithmeticOperator:8" "$T/sut/lib/b.js"
  [ "$status" -eq 0 ]
  [ "$output" = "stryker: applied lib/b.js#1:30:ArithmeticOperator:8 (ArithmeticOperator) at lib/b.js:1" ]
  [[ $stderr == *"skipped $J/work/reports/partial.json"* ]]
  [ "$(cat "$T/sut/lib/b.js")" = "export const add = (a, b) => a - b;" ]
  git -C "$T" checkout -q -- sut
  # m-a.json and work/reports/m.json both hold this one, so it's one mutant.
  run --separate-stderr python3 "$SP" apply "$J/m-*.json" "$J/work/reports/*.json" "lib/a.js#3:12:StringLiteral:5" "$T/sut/lib/a.js"
  [ "$status" -eq 0 ]
  [[ $stderr != *match* ]]
  grep -qxF '    return "";' "$T/sut/lib/a.js"
  git -C "$T" checkout -q -- sut
  # A block spans lines.
  run python3 "$SP" apply "$J/m-a.json" "lib/a.js#1:25:BlockStatement:0" "$T/sut/lib/a.js"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/sut/lib/a.js")" = "export function size(n) {}" ]
  git -C "$T" checkout -q -- sut
  # An id the reports don't hold, and globs that match no report.
  run python3 "$SP" apply "$J/m-*.json" "lib/a.js#9:1:BlockStatement:0" "$T/sut/lib/a.js"
  [ "$status" -eq 1 ]
  [[ $output == *"no mutant lib/a.js#9:1:BlockStatement:0 in 2 reports"* ]]
  run python3 "$SP" apply "$D/none/*.json" "lib/a.js#3:12:StringLiteral:5" "$T/sut/lib/a.js"
  [ "$status" -eq 1 ]
  [[ $output == *"no report loads from $D/none/*.json"* ]]
  [ -z "$(git -C "$T" status --short)" ]
}

@test "apply: two mutants at one place with one mutator, the id's counter picks one, and stderr says which" {
  js_tree
  # In line, column, end, mutator and replacement order, lib/a.js's
  # EqualityOperators at 2:7 are numbers 3 (n <= 10) and 4 (n >= 10).
  run --separate-stderr python3 "$SP" apply "$J/m-*.json" "$J/work/reports/*.json" "lib/a.js#2:7:EqualityOperator:4" "$T/sut/lib/a.js"
  [ "$status" -eq 0 ]
  [[ $stderr == *'2 mutants match lib/a.js#2:7:EqualityOperator:4. It took "n >= 10", number 4 of lib/a.js in line, column, end, mutator and replacement order'* ]]
  grep -qxF '  if (n >= 10) {' "$T/sut/lib/a.js"
  git -C "$T" checkout -q -- sut
  run python3 "$SP" apply "$J/m-*.json" "$J/work/reports/*.json" "lib/a.js#2:7:EqualityOperator:3" "$T/sut/lib/a.js"
  [ "$status" -eq 0 ]
  grep -qxF '  if (n <= 10) {' "$T/sut/lib/a.js"
  git -C "$T" checkout -q -- sut
  # Number 3 in that order is an EqualityOperator. In m-a.json's own order
  # it's the ConditionalExpression to true, so a lane that counted the
  # report as written gets its mutant.
  run --separate-stderr python3 "$SP" apply "$J/m-*.json" "$J/work/reports/*.json" "lib/a.js#2:7:ConditionalExpression:3" "$T/sut/lib/a.js"
  [ "$status" -eq 0 ]
  [[ $stderr == *"It took \"true\", number 3 of lib/a.js in $J/m-a.json's own order"* ]]
  grep -qxF '  if (true) {' "$T/sut/lib/a.js"
  git -C "$T" checkout -q -- sut
  # Number 0 is the block in both orders, so nothing is applied.
  run python3 "$SP" apply "$J/m-*.json" "$J/work/reports/*.json" "lib/a.js#2:7:EqualityOperator:0" "$T/sut/lib/a.js"
  [ "$status" -eq 1 ]
  [[ $output == *"2 mutants match lib/a.js#2:7:EqualityOperator:0, and number 0 is none of them in either order, so it isn't applied"* ]]
  [ -z "$(git -C "$T" status --short)" ]
}

@test "apply: a Stryker id that names different mutants in two reports isn't applied, and one report still takes it" {
  js_tree
  run python3 "$SP" apply "$J/m-a.json" "$J/m-b.json" 0 "$T/sut/lib/b.js"
  [ "$status" -eq 1 ]
  [[ $output == *"0 names 2 different mutants in 2 reports, so it isn't applied"* ]]
  [ -z "$(git -C "$T" status --short)" ]
  run python3 "$SP" apply "$J/m-b.json" 0 "$T/sut/lib/b.js"
  [ "$status" -eq 0 ]
  [ "$(cat "$T/sut/lib/b.js")" = "export const add = () => undefined;" ]
}

@test "junit: joins sbt's suite files into one report, from --since on" {
  mkdir -p "$D/tr"
  printf '<?xml version="1.0"?><testsuite name="tiny.A"><properties><property name="p" value="v"/></properties><testcase classname="tiny.A" name="one"/></testsuite>' > "$D/tr/TEST-tiny.A.xml"
  printf '<?xml version="1.0"?><testsuite name="tiny.B"><testcase classname="tiny.B" name="two"><failure message="x"/></testcase></testsuite>' > "$D/tr/TEST-tiny.B.xml"
  touch -d '-1 hour' "$D/tr/TEST-tiny.B.xml"
  run python3 "$SP" junit "$D/tr" "$D/j.xml" --since "$(( $(date +%s) - 60 ))"
  [ "$status" -eq 0 ]
  [[ $output == *"1 suites into"* ]]
  grep -q 'classname="tiny.A" name="one"' "$D/j.xml"
  ! grep -q 'tiny.B' "$D/j.xml"
  ! grep -q property "$D/j.xml"
  python3 "$SP" junit "$D/tr" "$D/j2.xml"
  grep -q 'tiny.B' "$D/j2.xml"
}

@test "killmatrix mte: killers get killed rows, covering tests survived rows, the file from the catalog" {
  R="$D/root" X="$D/root/.framer/logs/mutation/inc/matrix"
  mkdir -p "$R/.framer/logs/mutation"
  (cd "$W" && python3 "$SP" catalog "$D/report.json" > "$R/.framer/logs/mutation/catalog.tsv" && python3 "$SP" run "$(ids | head -n 1)" > /dev/null)
  run python3 "$KM" mte "$R" 3 "$W/.stryker-lane/reports"
  [ "$status" -eq 0 ]
  [[ $output == *"kill matrix: 1 tool reports, 8 mutants against 3 tests, 6 kills"* ]]
  P=sut/src/test/scala/tiny/PriceSuite.scala
  grep -qP "^src/main/scala/tiny/Price.scala:5:15:2\tsut/src/main/scala/tiny/Price.scala\ttiny.PriceSuite\tnon member pays full\tkilled\t3\t$P::non member pays full\$" "$X/matrix.tsv"
  grep -qP "^src/main/scala/tiny/Price.scala:5:15:2\t.*\tgrade A\tsurvived\t3\t" "$X/matrix.tsv"
  [ "$(grep -c '^src/main/scala/tiny/Price.scala:5:15:0	' "$X/matrix.tsv")" -eq 3 ]
}

# Frank's rule: no number from missing data. A mutant whose run stopped
# before every covering test ran says nothing about the ones that didn't.
@test "killmatrix mte: partial kills give killed rows only, and a report older than --since is left out" {
  R="$D/root" X="$D/root/.framer/logs/mutation/inc/matrix" M="$D/mte"
  mkdir -p "$R/.framer/logs/mutation" "$M"
  (cd "$W" && python3 "$SP" run "$(ids | head -n 1)" > /dev/null)
  sed 's/"testsCompleted":3/"testsCompleted":1/g' "$W"/.stryker-lane/reports/*.json > "$M/new.json"
  cp "$W"/.stryker-lane/reports/*.json "$M/old.json"
  touch -d '-1 hour' "$M/old.json"
  run python3 "$KM" mte "$R" 1 "$M" --since "$(( $(date +%s) - 60 ))"
  [ "$status" -eq 0 ]
  [[ $output == *"kill matrix: 1 tool reports, 5 mutants against 3 tests, 6 kills, 8 mutants with partial kills, so their other tests aren't measured"* ]]
  ! grep -q 'survived' "$X/matrix.tsv"
}

@test "score and compare leave compile errors and ignored mutants out" {
  printf 'a\tsut/a.scala\t1\tkilled\tx -> y\tboundary\nb\tsut/a.scala\t2\tcompile-error\tx -> y\tboundary\nc\tsut/a.scala\t3\tsurvived\tx -> y\tboundary\nd\tsut/a.scala\t4\tignored\tx -> y\tother\n' > "$D/r.tsv"
  run bash "$MS" score "$D/r.tsv"
  [[ $output == *"all	2	1	1	0	50.0%"* ]]
  run bash "$MS" compare "$D/r.tsv" "$D/r.tsv"
  [[ $output == *"all	2	1	1	0	0	2	1	1"* ]]
}

# testFramer-own.224. devbox's sbt runs on its own JDK 21 and ignores
# JAVA_HOME (profiles/scala.md), so a SUT on JDK 17 needs --java-home.
@test "the default command passes --java-home when JAVA_HOME is set, and leaves it out when not" {
  cd "$W"
  unset STRYKER_CMD
  printf '#!/usr/bin/env bash\necho "sbt $*" >> "$FAKE_CALLS"\nexec bash %q\n' "$D/bin/fakestryker" > "$D/bin/sbt"
  chmod +x "$D/bin/sbt"
  mkdir -p "$D/jdk 17"
  PATH="$D/bin:$PATH" JAVA_HOME="$D/jdk 17" python3 "$SP" run "$(ids | head -n 1)" > "$D/out" 2>&1
  grep -qxF "sbt --java-home $D/jdk 17 --batch stryker" "$D/calls"
  PATH="$D/bin:$PATH" JAVA_HOME="$D/jdk 17" python3 "$SP" list src/main/scala/tiny/Price.scala > /dev/null 2>&1
  [ "$(grep -cxF "sbt --java-home $D/jdk 17 --batch stryker" "$D/calls")" -eq 2 ]
  (unset JAVA_HOME; PATH="$D/bin:$PATH" python3 "$SP" list src/main/scala/tiny/Price.scala > /dev/null 2>&1)
  [ "$(grep -c '^sbt ' "$D/calls")" -eq 3 ]
  [ "$(grep -cxF "sbt --batch stryker" "$D/calls")" -eq 1 ]
}

# testFramer-own.224. A SUT whose tests need a database aborts without the
# settings the stand-up lane put in .framer/test.env. mutinc.sh exports ROOT,
# and stryker.py loads them through sut-env.sh, as the other lanes do.
@test "run and list load the tree's test.env through sut-env.sh when ROOT is set" {
  R="$D/root"
  mkdir -p "$R/.framer"
  printf '# Settings for the SUT tests.\nexport MR_TEST_DB_PORT=55432\nexport SOURCED="${SOURCED:-}x"\n' > "$R/.framer/test.env"
  cd "$W"
  ROOT="$R" python3 "$SP" run "$(ids | head -n 1)" > "$D/out" 2>&1
  grep -qxF "env MR_TEST_DB_PORT=55432 SOURCED=x" "$D/calls"
  ROOT="$R" python3 "$SP" list src/main/scala/tiny/Price.scala > /dev/null 2>&1
  [ "$(grep -cxF "env MR_TEST_DB_PORT=55432 SOURCED=x" "$D/calls")" -eq 2 ]
  # A caller that sourced sut-env.sh already isn't loaded twice.
  (. "$BATS_TEST_DIRNAME/sut-env.sh" "$R" && ROOT="$R" python3 "$SP" list src/main/scala/tiny/Price.scala > /dev/null 2>&1)
  [ "$(grep -cxF "env MR_TEST_DB_PORT=55432 SOURCED=x" "$D/calls")" -eq 3 ]
  # With no ROOT, the command runs as given.
  (unset ROOT FRAMER_TREE; python3 "$SP" list src/main/scala/tiny/Price.scala > /dev/null 2>&1)
  [ "$(tail -n 1 "$D/calls")" = "env MR_TEST_DB_PORT= SOURCED=" ]
}

# testFramer-own.224. On Play, Stryker4s keys files from the SUT root
# (app/...) and test files from the test root (org/... under test/), and
# ScalaTest names carry no class prefix. Trimmed from a maproulette run.
@test "run: Play's app/ and test/ roots map to sut/ paths, and a ScalaTest killer to its file" {
  cd "$W"
  mkdir -p app/org/x test/org/x
  printf 'package org.x\n\ncase class Paging(limit: Int = 0, page: Int = 0) {\n  def offset: Int =\n    if (limit > 0) page * limit else 0\n}\n' > app/org/x/Paging.scala
  printf 'package org.x\nclass PagingSpec extends AnyWordSpec { "Paging" should { "not be set if limit set to zero" in {} } }\n' > test/org/x/PagingSpec.scala
  cat > "$D/play.json" <<'EOF'
{"schemaVersion":"2","thresholds":{"high":80,"low":60},"files":{"app/org/x/Paging.scala":{"language":"scala","source":"package org.x\n\ncase class Paging(limit: Int = 0, page: Int = 0) {\n  def offset: Int =\n    if (limit > 0) page * limit else 0\n}\n","mutants":[{"id":"0","mutatorName":"EqualityOperator","replacement":">=","location":{"start":{"line":5,"column":15},"end":{"line":5,"column":16}},"status":"Killed","coveredBy":["0","1"],"killedBy":["0"],"testsCompleted":2},{"id":"1","mutatorName":"EqualityOperator","replacement":"<","location":{"start":{"line":5,"column":15},"end":{"line":5,"column":16}},"status":"Survived","coveredBy":["0","1"],"testsCompleted":2}]}},"testFiles":{"org/x/PagingSpec.scala":{"tests":[{"id":"0","name":"Paging should not be set if limit set to zero"},{"id":"1","name":"Paging should set to limit greater than zero"}]}}}
EOF
  run python3 "$SP" catalog "$D/play.json"
  [ "${lines[0]}" = "app/org/x/Paging.scala:5:15:0	sut/app/org/x/Paging.scala	5	boundary	> -> <" ]
  FAKE_REPORT="$D/play.json" python3 "$SP" run "app/org/x/Paging.scala:5:15:0" > /dev/null
  grep -q '"killedBy":\["sut/test/org/x/PagingSpec.scala::Paging should not be set if limit set to zero"\]' .stryker-lane/reports/*.json
  R="$D/root" X="$D/root/.framer/logs/mutation/inc/matrix"
  mkdir -p "$R/.framer/logs/mutation"
  python3 "$SP" catalog "$D/play.json" > "$R/.framer/logs/mutation/catalog.tsv"
  python3 "$KM" mte "$R" 1 .stryker-lane/reports > /dev/null
  grep -qP '^app/org/x/Paging.scala:5:15:1\tsut/app/org/x/Paging.scala\t\tPaging should not be set if limit set to zero\tkilled\t1\tsut/test/org/x/PagingSpec.scala::Paging should not be set if limit set to zero$' "$X/matrix.tsv"
}

@test "a test.env that fails to load stops the call before Stryker4s runs" {
  R="$D/root"
  mkdir -p "$R/.framer"
  printf 'return 3\n' > "$R/.framer/test.env"
  cd "$W"
  ROOT="$R" run python3 "$SP" run "$(ids | head -n 1)"
  [ "$status" -ne 0 ]
  [[ $output == *"so nothing is recorded"* ]]
  [ ! -s "$D/calls" ]
}
