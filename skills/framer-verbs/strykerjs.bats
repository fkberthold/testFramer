#!/usr/bin/env bats
# The StrykerJS bodies of list-mutants, mutate and apply-mutant
# (testFramer-2fw.2). In all three JS smoke runs the mutation lane wrote its
# own Stryker driver, result parser, per-id runner and kind map, with four
# id schemes among them, and the mutation pipeline broke every time
# (handoffs/evidence-2026-12-11/inv-b-run-time-scripts.md, rows 1-13).
#
# No StrykerJS, node or SUT runs here. A fake npx reads the config the verb
# wrote and writes a canned StrykerJS report, built from the gettext-parser
# reports in tests/fixtures/strykerjs. It numbers mutants afresh each run,
# as StrykerJS does, and takes a mutate range as StrykerJS reads one: lines
# from 1, columns from 0, every mutant wholly inside.

bats_require_minimum_version 1.5.0

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  unset ROOT VERB_SCRIPT HARNESS_JUNIT MUTATION_DIR JUNIT NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS FRAMER_TREE \
    FRAMER_ROOT FRAMER_NPM STRYKER_CMD FAKE_FAIL FAKE_SLEEP_ON FAKE_ORDER FAKE_NODE_FAIL
  V="$BATS_TEST_DIRNAME"
  FX="$V/../../tests/fixtures/strykerjs"
  D="$BATS_TEST_TMPDIR"
  R="$D/run"
  SD="$R/.framer/scripts"
  L="$R/.framer/logs/mutation"
  C="$L/work"
  export FRAMER_VERBS="$V"
  # The working repo, with the SUT under sut/ and the scripts recon ships.
  mkdir -p "$R/sut/lib" "$SD" "$D/bin"
  cp "$FX"/lib/*.js "$R/sut/lib/"
  printf 'export const same = (a, b) => a === b;\n' > "$R/sut/lib/c.js"
  git -C "$R" init -q && git -C "$R" add sut && git -C "$R" commit -qm base
  for v in list-mutants mutate apply-mutant; do bash "$V/verbs.sh" ship "$v" strykerjs "$SD" > /dev/null; done
  # The mutation copy: the SUT at its root with StrykerJS installed, and the
  # merged harness beside it, as mutinc.sh's copies hold them.
  mkdir -p "$C/harness/unit" "$C/node_modules/@stryker-mutator/core" "$C/node_modules/@stryker-mutator/tap-runner"
  cp -R "$R/sut/lib" "$C/"
  echo '{"name": "@stryker-mutator/core"}' > "$C/node_modules/@stryker-mutator/core/package.json"
  echo '{"name": "@stryker-mutator/tap-runner"}' > "$C/node_modules/@stryker-mutator/tap-runner/package.json"
  printf "import test from 'node:test';\ntest('size is big over 10', () => {});\n" > "$C/harness/unit/size.test.js"
  mkdir -p "$C/test" && printf "test('own', () => {});\n" > "$C/test/a.test.js"
  printf 'sut/lib/a.js\nsut/lib/b.js\nsut/lib/c.js\nsut/lib/gone.js\n' > "$D/targets.txt"
  # The full report the fake StrykerJS answers from: m-a.json's lib/a.js and
  # m-b.json's lib/b.js, with killers, and lib/c.js with a strict equality
  # and a mutant a disable comment ignores.
  python3 - "$FX" "$D/full.json" <<'PY'
import json, sys
fx, out = sys.argv[1], sys.argv[2]
a, b = (json.load(open(f"{fx}/{n}")) for n in ("m-a.json", "m-b.json"))
files = dict(a["files"], **b["files"])
for f in files.values():
    for m in f["mutants"]:
        m["coveredBy"], m["testsCompleted"] = ["0", "1"], 2
        if m["status"] == "Killed":
            m["killedBy"] = ["0"]
c = "export const same = (a, b) => a === b;\n"
loc = {"start": {"line": 1, "column": 31}, "end": {"line": 1, "column": 38}}
files["lib/c.js"] = {"language": "javascript", "source": c, "mutants": [
    {"id": "0", "mutatorName": "EqualityOperator", "replacement": "a !== b", "status": "Survived", "location": loc,
     "coveredBy": ["1"], "testsCompleted": 1},
    {"id": "1", "mutatorName": "ConditionalExpression", "replacement": "true", "status": "Ignored", "location": loc}]}
tests = {"harness/unit/size.test.js": {"tests": [{"id": "0", "name": "size is big over 10"}, {"id": "1", "name": "size is small"}]}}
json.dump({"schemaVersion": "1", "thresholds": {"high": 80, "low": 60}, "files": files, "testFiles": tests}, open(out, "w"))
PY
  # A fake StrykerJS: `npx --no-install stryker run CONFIG`. It keeps each
  # config it ran with as calls.<n>.json and writes its report where the
  # config's jsonReporter says.
  cat > "$D/bin/npx" <<'SH'
#!/usr/bin/env bash
n=$(( $(grep -c '^npx' "$FAKE_CALLS" 2>/dev/null || true) + 1 ))
echo "npx $*" >> "$FAKE_CALLS"
echo "NODE_OPTIONS=${NODE_OPTIONS:-}" >> "$FAKE_CALLS"
# A fake vitest or jest-junit preflight writes JUnit as each does. vitest
# names a case by its describe() and title and gives no file, jest-junit
# here by its title with the file. FAKE_TEST_FAIL fails a case.
if [[ $1 == --no-install && ($2 == vitest || $2 == jest) ]]; then
  echo "JEST_JUNIT=${JEST_JUNIT_OUTPUT_FILE:-} ${JEST_JUNIT_TITLE:-} ${JEST_JUNIT_ADD_FILE_ATTRIBUTE:-}" >> "$FAKE_CALLS"
  out=${JEST_JUNIT_OUTPUT_FILE:-} pre='size &gt; ' at=''
  for a in "$@"; do [[ $a != --outputFile=* ]] || out=${a#*=}; done
  [[ $2 == vitest ]] || { pre='' at=' file="harness/unit/size.test.js"'; }
  bad='/>'
  [[ -z ${FAKE_TEST_FAIL:-} ]] || bad='><failure message="expected &apos;small&apos;"/></testcase>'
  printf '<?xml version="1.0" encoding="UTF-8" ?>\n<testsuites><testsuite name="harness/unit/size.test.js"><testcase classname="harness/unit/size.test.js" name="%ssize is big over 10"%s/><testcase classname="harness/unit/size.test.js" name="%ssize is small"%s%s</testsuite></testsuites>\n' "$pre" "$at" "$pre" "$at" "$bad" > "$out"
  [[ -z ${FAKE_TEST_FAIL:-} ]]
  exit
fi
[[ $1 == --no-install && $2 == stryker && $3 == run && -f $4 ]] || { echo "fake npx: unexpected call: $*"; exit 9; }
cp "$4" "$FAKE_CALLS.$n.json"
exec python3 "$FAKE_PY" "$4"
SH
  cat > "$D/bin/fakestryker.py" <<'PY'
import json, os, re, sys, time
cfg = json.load(open(sys.argv[1]))
full = json.load(open(os.environ["FAKE_REPORT"]))
mutate = cfg["mutate"]
if os.environ.get("FAKE_SLEEP_ON") and any(os.environ["FAKE_SLEEP_ON"] in m for m in mutate):
    time.sleep(30)
if os.environ.get("FAKE_FAIL"):
    print("12:00:00 (4242) INFO ProjectReader Found 2 of 9 file(s) to be mutated.")
    print("12:00:01 (4242) ERROR DryRunExecutor One or more tests failed in the initial test run:")
    print(f"\t{os.getcwd()}/.stryker-tmp/sandbox-AbC123/harness/unit/size.test.js")
    print("\t\tsize is big over 10: expected 'big'")
    print("got 'small'")
    print("\ttest/other.test.js")
    print("\t\tboom")
    print("12:00:01 (4242) ERROR Stryker There were failed tests in the initial test run.")
    sys.exit(1)
if cfg.get("dryRunOnly"):
    sys.exit(0)
listing = cfg["testRunner"] == "command"
files = {}
for spec in mutate:
    r = re.fullmatch(r"(.+):(\d+):(\d+)-(\d+):(\d+)", spec)
    path = r.group(1) if r else spec
    if path not in full["files"]:
        continue
    f = files.setdefault(path, {"language": "javascript", "source": full["files"][path]["source"], "mutants": []})
    for m in full["files"][path]["mutants"]:
        s, e = m["location"]["start"], m["location"]["end"]
        if r:
            sl, sc, el, ec = map(int, r.groups()[1:])
            if not ((s["line"], s["column"] - 1) >= (sl, sc) and (e["line"], e["column"] - 1) <= (el, ec)):
                continue
        if not any(x is m for x in f["mutants"]):
            f["mutants"].append(m)
n = 100 if not listing else 0
for f in files.values():
    if os.environ.get("FAKE_ORDER") != "asis":
        f["mutants"].reverse()
    out = []
    for m in f["mutants"]:
        m = dict(m, id=str(n))
        n += 1
        if listing:
            m["status"] = "Ignored" if m["status"] == "Ignored" else "Survived"
            for k in ("killedBy", "coveredBy", "testsCompleted"):
                m.pop(k, None)
        out.append(m)
    f["mutants"] = out
rep = {"schemaVersion": "1", "thresholds": {"high": 80, "low": 60}, "files": files}
if not listing:
    rep["testFiles"] = full["testFiles"]
dest = cfg["jsonReporter"]["fileName"]
os.makedirs(os.path.dirname(dest), exist_ok=True)
json.dump(rep, open(dest, "w"))
print("12:00:02 (4242) INFO MutationTestExecutor Done in 1 second.")
PY
  # A fake node for the tap preflight: it writes the junit reporter's file,
  # with a failing case for a file FAKE_NODE_FAIL names.
  cat > "$D/bin/node" <<'SH'
#!/usr/bin/env bash
echo "node $*" >> "$FAKE_CALLS"
state='' dest=''
for a in "$@"; do
  case $a in
    --test-reporter=junit) state=junit ;;
    --test-reporter-destination=*) [[ $state == junit ]] && dest=${a#*=} && state=done ;;
  esac
done
file=${!#}
if [[ -n ${FAKE_NODE_FAIL:-} && $file == *"$FAKE_NODE_FAIL"* ]]; then
  printf '<?xml version="1.0" encoding="utf-8"?>\n<testsuites><testcase name="size is big over 10" classname="test"/><testcase name="size is small" classname="test"><failure type="testCodeFailure" message="expected &apos;small&apos;"/></testcase></testsuites>\n' > "$dest"
  echo "not ok 2 - size is small"
  exit 1
fi
printf '<?xml version="1.0" encoding="utf-8"?>\n<testsuites><testcase name="size is big over 10" classname="test"/></testsuites>\n' > "$dest"
echo "ok 1 - size is big over 10"
SH
  chmod +x "$D/bin/npx" "$D/bin/node"
  export PATH="$D/bin:$PATH" FAKE_CALLS="$D/calls" FAKE_REPORT="$D/full.json" FAKE_PY="$D/bin/fakestryker.py"
}

until_later() { echo $(( $(date +%s) + 600 )); }

list() { "$SD/list-mutants" "$C" "$D/targets.txt" --until "$(until_later)"; }

# The config of the Nth StrykerJS call, one key a line as KEY=JSON.
cfg() { python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(json.dumps(eval(sys.argv[2], {"c": c})))' "$FAKE_CALLS.$1.json" "$2"; }

calls() { grep -c '^npx' "$FAKE_CALLS" 2>/dev/null || true; }

@test "list-mutants: stable ids, the catalog's five columns and the rig's kinds, gen.tsv, and no test runs" {
  run --separate-stderr list
  [ "$status" -eq 0 ] || { echo "$output $stderr"; false; }
  M=$L/catalog.tsv
  [ "$(wc -l < "$M")" -eq 10 ]
  ! awk -F'\t' 'NF != 5 { bad = 1 } END { exit !bad }' "$M"
  # n counts the file's mutants by start, end, mutator and replacement.
  grep -qP '^lib/a.js#1:25:BlockStatement:0\tsut/lib/a.js\t1\tother\t.+ -> .*$' "$M"
  grep -qP '^lib/a.js#2:7:ConditionalExpression:1\tsut/lib/a.js\t2\tlogic\t.* -> false$' "$M"
  grep -qP '^lib/a.js#2:7:ConditionalExpression:2\tsut/lib/a.js\t2\tlogic\t.* -> true$' "$M"
  grep -qxF 'lib/a.js#2:7:EqualityOperator:3	sut/lib/a.js	2	boundary	> -> <=' "$M"
  grep -qxF 'lib/a.js#2:7:EqualityOperator:4	sut/lib/a.js	2	boundary	> -> >=' "$M"
  grep -qxF "lib/a.js#3:12:StringLiteral:5	sut/lib/a.js	3	string	'big' -> \"\"" "$M"
  grep -qxF "lib/a.js#5:10:StringLiteral:6	sut/lib/a.js	5	string	'small' -> \"\"" "$M"
  grep -qxF 'lib/b.js#1:30:ArithmeticOperator:1	sut/lib/b.js	1	arith	+ -> -' "$M"
  # A strict equality flipped is negate, as == and != are.
  grep -qxF 'lib/c.js#1:31:EqualityOperator:1	sut/lib/c.js	1	negate	=== -> !==' "$M"
  # A mutant a disable comment ignores never runs, so it isn't in the catalog.
  ! grep -q ConditionalExpression:0 <(grep '^lib/c.js' "$M")
  [ "$(cat "$L/gen.tsv")" = "$(printf 'sut/lib/a.js\tok\t7\nsut/lib/b.js\tok\t2\nsut/lib/c.js\tok\t1\nsut/lib/gone.js\tnot in the copy\t0')" ]
  # One StrykerJS run a target, with a no-op test command, so no test runs.
  [ "$(calls)" -eq 3 ]
  [ "$(cfg 1 'c["testRunner"]')" = '"command"' ]
  [ "$(cfg 1 'c["commandRunner"]["command"]')" = '"true"' ]
  [ "$(cfg 1 'c["coverageAnalysis"]')" = '"off"' ]
  [ "$(cfg 1 'c["mutate"]')" = '["lib/a.js"]' ]
  [ "$(cfg 1 'c["reporters"]')" = '["json"]' ]
  [[ $(cfg 1 'c["ignorePatterns"]') == *'"/.stryker-lane"'* ]]
  # Each target's report and log, and the listing the other verbs map through.
  [ -s "$L/strykerjs/list/lib_a_js.json" ] && [ -s "$L/strykerjs/list/lib_a_js.log" ]
  [ -s "$L/strykerjs/listing.json" ]
  [[ $stderr == *"listed 10 mutants in 3 of 4 targets"* ]]
}

# StrykerJS numbers its mutants afresh each run, in whatever order it finds them.
@test "list-mutants: another run that numbers and orders the mutants differently gives the same ids" {
  list 2> /dev/null
  cp "$L/catalog.tsv" "$D/first.tsv"
  FAKE_ORDER=asis list 2> /dev/null
  cmp "$D/first.tsv" "$L/catalog.tsv"
  # A second call with one target keeps the others' listing and ids.
  printf 'sut/lib/b.js\n' > "$D/one.txt"
  "$SD/list-mutants" "$C" "$D/one.txt" --until "$(until_later)" 2> /dev/null
  cmp "$D/first.tsv" "$L/catalog.tsv"
  [ "$(cat "$L/gen.tsv")" = "$(printf 'sut/lib/b.js\tok\t2')" ]
}

@test "list-mutants: --until cuts the target it's running and marks the ones after, and its proof passes" {
  FAKE_SLEEP_ON=lib/b.js run --separate-stderr "$SD/list-mutants" "$C" "$D/targets.txt" --until $(( $(date +%s) + 3 ))
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$L/gen.tsv")" = "$(printf 'sut/lib/a.js\tok\t7')" ]
  [[ $(sed -n 2p "$L/gen.tsv") == "sut/lib/b.js	cut: --until passed during its run, see strykerjs/list/lib_b_js.log	0" ]]
  [ "$(sed -n 3p "$L/gen.tsv")" = "$(printf 'sut/lib/c.js\tcut: --until passed before it ran\t0')" ]
  [ "$(cut -f2 "$L/catalog.tsv" | sort -u)" = "sut/lib/a.js" ]
  # Nothing generated: exit 1.
  run "$SD/list-mutants" "$C" "$D/targets.txt" --until 1000
  [ "$status" -eq 1 ]
  [ "$(cut -f2 "$L/gen.tsv" | sort -u)" = "cut: --until passed before it ran" ]
  printf '%s\n' "$C" "$D/targets.txt" --until "$(until_later)" > "$SD/list-mutants.proof"
  run "$SD/list-mutants" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = "proof: pass 10 mutants" ]
}

@test "mutate: one call with a range an id, results mapped to catalog ids though the run's ids differ, extras kept" {
  list 2> /dev/null
  run --separate-stderr "$SD/mutate" "$C" --tests harness lib/a.js#2:7:EqualityOperator:4 lib/a.js#3:12:StringLiteral:5 lib/b.js#1:30:ArithmeticOperator:1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; false; }
  [ "$output" = "$(printf 'lib/a.js#2:7:EqualityOperator:4\tsurvived\nlib/a.js#3:12:StringLiteral:5\tkilled\nlib/b.js#1:30:ArithmeticOperator:1\tsurvived')" ]
  [ "$(calls)" -eq 4 ]
  # Ranges as StrykerJS reads them: the report's columns less one.
  [ "$(cfg 4 'c["mutate"]')" = '["lib/a.js:2:6-2:12", "lib/a.js:3:11-3:16", "lib/b.js:1:29-1:34"]' ]
  [ "$(cfg 4 'c["testRunner"]')" = '"tap"' ]
  [ "$(cfg 4 'c["tap"]["testFiles"]')" = '["harness/unit/size.test.js"]' ]
  [ "$(cfg 4 'c["tap"]["nodeArgs"]')" = '["--test-reporter=tap"]' ]
  [ "$(cfg 4 'c["coverageAnalysis"]')" = '"perTest"' ]
  # The 2:7 range pulled in its 3 other mutants, kept but not printed.
  run "$SD/mutate" "$C" --tests harness --results
  [ "${#lines[@]}" -eq 6 ]
  [[ $output == *"lib/a.js#2:7:ConditionalExpression:1	killed"* ]]
  [[ $output == *"lib/a.js#2:7:ConditionalExpression:2	survived"* ]]
  [[ $output == *"lib/a.js#2:7:EqualityOperator:3	killed"* ]]
  # --results runs nothing, and an id with no status reads not-checked.
  run "$SD/mutate" "$C" --tests harness --results lib/a.js#2:7:EqualityOperator:3 lib/a.js#1:25:BlockStatement:0
  [ "$output" = "$(printf 'lib/a.js#2:7:EqualityOperator:3\tkilled\nlib/a.js#1:25:BlockStatement:0\tnot-checked')" ]
  # The same ids again, with the same inputs: nothing runs.
  run --separate-stderr "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5
  [ "$output" = "$(printf 'lib/a.js#3:12:StringLiteral:5\tkilled')" ]
  # Statuses under --tests sut are another set.
  run "$SD/mutate" "$C" --tests sut --results lib/a.js#3:12:StringLiteral:5
  [ "$output" = "$(printf 'lib/a.js#3:12:StringLiteral:5\tnot-checked')" ]
  [ "$(calls)" -eq 4 ]
  # An id the listing lacks doesn't run and reads not-checked.
  run --separate-stderr "$SD/mutate" "$C" --tests harness lib/a.js#9:9:BlockStatement:0
  [ "$output" = "$(printf 'lib/a.js#9:9:BlockStatement:0\tnot-checked')" ]
  [[ $stderr == *"1 ids aren't in the listing"* ]]
  # Every config StrykerJS read is in the copy, never in the working repo.
  ls "$C"/.stryker-lane/run-*.config.json "$C"/.stryker-lane/list-lib_a_js.config.json > /dev/null
}

@test "mutate: each call's report has stable ids and killers as file::test, which killmatrix.py mte reads" {
  list 2> /dev/null
  "$SD/mutate" "$C" --tests harness lib/a.js#2:7:EqualityOperator:4 lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  rep=$(ls "$C"/.stryker-lane/reports/*.json)
  python3 "$V/../framer-run/tree/mte.py" check "$rep"
  run python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))
m={m["id"]: m for m in r["files"]["lib/a.js"]["mutants"]}
print(m["lib/a.js#3:12:StringLiteral:5"]["killedBy"]); print(sorted(m)); print(list(r["testFiles"]))' "$rep"
  [ "${lines[0]}" = "['harness/unit/size.test.js::size is big over 10']" ]
  [ "${lines[1]}" = "['lib/a.js#2:7:ConditionalExpression:1', 'lib/a.js#2:7:ConditionalExpression:2', 'lib/a.js#2:7:EqualityOperator:3', 'lib/a.js#2:7:EqualityOperator:4', 'lib/a.js#3:12:StringLiteral:5']" ]
  [ "${lines[2]}" = "['harness/unit/size.test.js']" ]
  run python3 "$V/../framer-recon/killmatrix.py" mte "$R" 1 "$C/.stryker-lane/reports"
  [ "$status" -eq 0 ]
  [[ $output == *"kill matrix: 1 tool reports, 5 mutants against 2 tests, 3 kills"* ]]
  grep -qP '^lib/a.js#3:12:StringLiteral:5\tsut/lib/a.js\t\tsize is big over 10\tkilled\t1\tharness/unit/size.test.js::size is big over 10$' "$L/inc/matrix/matrix.tsv"
}

# The tap runner runs a file a test and names it by its path in the sandbox.
@test "mutate: a tap runner's killer is its test file from the repo root, which mte gives no per-test row" {
  list 2> /dev/null
  python3 - "$FAKE_REPORT" "$D/tap.json" "$C" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
f = sys.argv[3] + "/.stryker-tmp/sandbox-Xy9/harness/unit/size.test.js"
r["testFiles"] = {f: {"tests": [{"id": "0", "name": f}, {"id": "1", "name": f}]}}
json.dump(r, open(sys.argv[2], "w"))
PY
  FAKE_REPORT="$D/tap.json" "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  run python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))
print(r["files"]["lib/a.js"]["mutants"][0]["killedBy"]); print(list(r["testFiles"]))' "$(ls "$C"/.stryker-lane/reports/*.json)"
  [ "${lines[0]}" = "['harness/unit/size.test.js']" ]
  [ "${lines[1]}" = "['harness/unit/size.test.js']" ]
  run python3 "$V/../framer-recon/killmatrix.py" mte "$R" 1 "$C/.stryker-lane/reports"
  [[ $output == *"1 mutants against 0 tests, 0 kills"* || $output == *"0 mutants against 0 tests, 0 kills"* ]]
}

# A merge changes the harness, and its mutants must run against it again.
@test "mutate: a changed harness test is a new input, so the mutants run again and old statuses don't print" {
  list 2> /dev/null
  "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(calls)" -eq 4 ]
  printf "test('size is small', () => {});\n" >> "$C/harness/unit/size.test.js"
  run "$SD/mutate" "$C" --tests harness --results lib/a.js#3:12:StringLiteral:5
  [ "$output" = "$(printf 'lib/a.js#3:12:StringLiteral:5\tnot-checked')" ]
  run --separate-stderr "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5
  [ "$output" = "$(printf 'lib/a.js#3:12:StringLiteral:5\tkilled')" ]
  [ "$(calls)" -eq 5 ]
  # A new harness test file joins the run's test files.
  printf "test('adds', () => {});\n" > "$C/harness/unit/add-test.js"
  "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(calls)" -eq 6 ]
  [ "$(cfg 6 'c["tap"]["testFiles"]')" = '["harness/unit/add-test.js", "harness/unit/size.test.js"]' ]
  # The lane's own state and harness results aren't inputs.
  mkdir -p "$C/harness/results" && echo x > "$C/harness/results/TEST-a.xml"
  run "$SD/mutate" "$C" --tests harness --results lib/a.js#3:12:StringLiteral:5
  [ "$output" = "$(printf 'lib/a.js#3:12:StringLiteral:5\tkilled')" ]
}

@test "mutate: a failed initial test run exits 3 with a line naming each failing test, and records nothing" {
  list 2> /dev/null
  FAKE_FAIL=1 run --separate-stderr "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5
  [ "$status" -eq 3 ]
  [[ ${lines[0]} == "baseline failed: StrykerJS's initial test run, see .stryker-lane/logs/"*".log" ]]
  [ "${lines[1]}" = "failed: harness/unit/size.test.js (size is big over 10: expected 'big')" ]
  [ "${lines[2]}" = "failed: sut/test/other.test.js (boom)" ]
  [ "${#lines[@]}" -eq 3 ]
  run "$SD/mutate" "$C" --tests harness --results
  [ -z "$output" ]
}

@test "StrykerJS or its runner not installed in the copy is not measured, exit 2, and nothing runs" {
  list 2> /dev/null
  rm "$C/node_modules/@stryker-mutator/tap-runner/package.json"
  run "$SD/mutate" "$C" lib/a.js#3:12:StringLiteral:5
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: StrykerJS's tap runner (@stryker-mutator/tap-runner) isn't installed in the copy" ]
  rm "$C/node_modules/@stryker-mutator/core/package.json"
  run "$SD/mutate" "$C" --preflight
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: StrykerJS isn't installed in the copy" ]
  run "$SD/list-mutants" "$C" "$D/targets.txt" --until "$(until_later)"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: StrykerJS isn't installed in the copy" ]
  [ "$(calls)" -eq 3 ]
  # --results reads only the copy's statuses, so it needs no StrykerJS.
  run "$SD/mutate" "$C" --results
  [ "$status" -eq 0 ]
  # No listing: an id maps to nothing.
  mv "$L/strykerjs/listing.json" "$D/"
  echo '{}' > "$C/node_modules/@stryker-mutator/core/package.json"
  cp "$C/node_modules/@stryker-mutator/core/package.json" "$C/node_modules/@stryker-mutator/tap-runner/"
  run "$SD/mutate" "$C" lib/a.js#3:12:StringLiteral:5
  [ "$status" -eq 2 ]
  [[ $output == "not measured: no StrykerJS listing at $L/strykerjs/listing.json"* ]]
}

@test "mutate --preflight: node on each test file the tap runner's way, JUnit to \$JUNIT, pass or exit 3 by test" {
  list 2> /dev/null
  printf "test('adds', () => {});\n" > "$C/harness/unit/add-test.js"
  echo 'MUTATE_NODE_ARGS="--import tsx --test-reporter=spec"' > "$SD/mutate.env"
  JUNIT="$D/pf.xml" run "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "preflight	pass" ]
  [ "$(grep -c '^node ' "$FAKE_CALLS")" -eq 2 ]
  grep -q '^node --import tsx --test-reporter=tap --test-reporter-destination=stdout --test-reporter=junit --test-reporter-destination=.* harness/unit/size.test.js$' "$FAKE_CALLS"
  # Each case carries its file, as mutprep.py check matches a JS test.
  grep -q 'file="harness/unit/size.test.js"' "$D/pf.xml"
  grep -q 'file="harness/unit/add-test.js"' "$D/pf.xml"
  [ "$(calls)" -eq 3 ]
  FAKE_NODE_FAIL=size.test.js JUNIT="$D/pf2.xml" run "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 3 ]
  [ "$output" = "failed: harness/unit/size.test.js::size is small (expected 'small')" ]
  grep -q '<failure' "$D/pf2.xml"
  # The run's config gets the same node args, with tap's reporter first.
  "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(cfg 4 'c["tap"]["nodeArgs"]')" = '["--test-reporter=tap", "--import", "tsx"]' ]
  # Another runner's preflight is a setting: its command, with the test files and $JUNIT.
  cat > "$SD/mutate.env" <<EOF
MUTATE_RUNNER=mocha
MUTATE_PREFLIGHT_CMD='echo "\$@" > $D/pf-args; printf "<testsuites><testcase classname=\\"x\\" name=\\"y\\"/></testsuites>" > "\$JUNIT"'
EOF
  mkdir -p "$C/node_modules/@stryker-mutator/mocha-runner" && echo '{}' > "$C/node_modules/@stryker-mutator/mocha-runner/package.json"
  JUNIT="$D/pf3.xml" run "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cat "$D/pf-args")" = "harness/unit/add-test.js harness/unit/size.test.js" ]
  grep -q 'name="y"' "$D/pf3.xml"
  "$SD/mutate" "$C" --tests harness lib/a.js#2:7:EqualityOperator:4 > /dev/null 2>&1
  [ "$(cfg 5 'c["testRunner"]')" = '"mocha"' ]
  [ "$(cfg 5 'c["mochaOptions"]["spec"]')" = '["harness/unit/add-test.js", "harness/unit/size.test.js"]' ]
}

# testFramer-6w8.22: in cc-smoke-1 the copy ran plain node and fast-check never loaded.
@test "mutate --tests harness loads the harness's packages through js-deps.sh, unless the caller did" {
  list 2> /dev/null
  echo '{"name": "harness", "private": true, "devDependencies": {"fakeprop": "1.0.0"}}' > "$C/harness/package.json"
  printf '#!/usr/bin/env bash\necho "npm $*" >> "$FAKE_CALLS"\nwhile (($#)); do [[ $1 == --prefix ]] && mkdir -p "$2/node_modules/fakeprop"; shift; done\n' > "$D/bin/fakenpm"
  chmod +x "$D/bin/fakenpm"
  FRAMER_NPM="$D/bin/fakenpm" "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ -d "$L/deps/js/node_modules/fakeprop" ]
  grep -q '^NODE_OPTIONS=.*js-deps.mjs' <(grep -A1 '^npx' "$FAKE_CALLS" | tail -n 1)
  # The caller's hook is kept, and nothing is installed again.
  printf "test('adds', () => {});\n" > "$C/harness/unit/add-test.js"
  NODE_OPTIONS='--import="/x/js-deps.mjs"' FRAMER_NPM="$D/bin/fakenpm" "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(grep -c '^npm ' "$FAKE_CALLS")" -eq 1 ]
  [ "$(grep -A1 '^npx' "$FAKE_CALLS" | tail -n 1)" = "NODE_OPTIONS=--import=\"/x/js-deps.mjs\" --import=$V/strykerjs-harness.mjs" ]
  # --tests sut runs the SUT's own suite, which needs no hook.
  "$SD/mutate" "$C" --tests sut lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(grep -A1 '^npx' "$FAKE_CALLS" | tail -n 1)" = 'NODE_OPTIONS=' ]
}

@test "mutate: its proof runs one id and wants an id TAB status line" {
  list 2> /dev/null
  printf '%s\n' "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > "$SD/mutate.proof"
  run "$SD/mutate" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = "proof: pass 1 statuses" ]
}

@test "apply-mutant: puts one catalog mutant in the tree's file, and refuses a stale tree, an id or file it can't map, and sut/" {
  list 2> /dev/null
  T="$D/tree"
  git clone -q "$R" "$T"
  run "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/a.js "$T"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == *"applied lib/a.js#2:7:EqualityOperator:4 (EqualityOperator)"* ]]
  grep -qxF '  if (n >= 10) {' "$T/sut/lib/a.js"
  [ "$(git -C "$T" diff --numstat | cut -f1,2)" = "1	1" ]
  git -C "$T" checkout -q -- sut
  # A block spans lines.
  "$SD/apply-mutant" lib/a.js#1:25:BlockStatement:0 sut/lib/a.js "$T" > /dev/null
  [ "$(cat "$T/sut/lib/a.js")" = "export function size(n) {}" ]
  git -C "$T" checkout -q -- sut
  # The tree's text at the mutant's place differs from the listing's source.
  sed -i 's/n > 10/n >  9/' "$T/sut/lib/a.js"
  run "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/a.js "$T"
  [ "$status" -eq 2 ]
  [[ ${lines[-1]} == "refused: $T/sut/lib/a.js doesn't hold lib/a.js#2:7:EqualityOperator:4's text at line 2, so it isn't applied" ]]
  git -C "$T" checkout -q -- sut
  run "$SD/apply-mutant" lib/a.js#9:1:BlockStatement:0 sut/lib/a.js "$T"
  [ "$status" -eq 2 ]
  [[ $output == "refused: lib/a.js#9:1:BlockStatement:0 isn't in the listing at "* ]]
  # A stable id with another n names another mutant: never a near match.
  run "$SD/apply-mutant" lib/a.js#3:12:StringLiteral:6 sut/lib/a.js "$T"
  [ "$status" -eq 2 ]
  run "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/b.js "$T"
  [ "$status" -eq 2 ]
  [ "$output" = "refused: lib/a.js#2:7:EqualityOperator:4 is a mutant of lib/a.js, not of sut/lib/b.js" ]
  [ -z "$(git -C "$T" status --short)" ]
  # The working repo's own sut/ (rule 4).
  run "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/a.js "$R"
  [ "$status" -eq 2 ]
  [[ $output == *"in the working repo's sut/, which a verb never changes" ]]
  # The proof changes the file, then git restores it.
  printf '%s\n' lib/b.js#1:30:ArithmeticOperator:1 sut/lib/b.js "$T" > "$SD/apply-mutant.proof"
  run "$SD/apply-mutant" --self-test
  [ "$status" -eq 0 ]
  [ "$output" = "proof: pass lib/b.js#1:30:ArithmeticOperator:1 changed sut/lib/b.js, restored" ]
  [ -z "$(git -C "$T" status --short)" ]
  # No listing: not measured.
  rm "$L/strykerjs/listing.json"
  run "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/a.js "$T"
  [ "$status" -eq 2 ]
  [[ $output == "not measured: no StrykerJS listing at"* ]]
}

@test "nothing any of the three verbs does writes under sut/" {
  before=$(cd "$R" && find sut -type f -print0 | sort -z | xargs -0 sha1sum)
  list 2> /dev/null
  "$SD/mutate" "$C" --tests harness lib/a.js#1:25:BlockStatement:0 lib/b.js#1:20:ArrowFunction:0 > /dev/null 2>&1
  "$SD/mutate" "$C" --tests sut lib/a.js#1:25:BlockStatement:0 > /dev/null 2>&1
  "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1
  FAKE_FAIL=1 "$SD/mutate" "$C" --tests harness lib/b.js#1:30:ArithmeticOperator:1 > /dev/null 2>&1 || true
  T="$D/tree"
  git clone -q "$R" "$T"
  "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/a.js "$T" > /dev/null
  "$SD/apply-mutant" lib/a.js#2:7:EqualityOperator:4 sut/lib/a.js "$R" > /dev/null || true
  [ "$(cd "$R" && find sut -type f -print0 | sort -z | xargs -0 sha1sum)" = "$before" ]
  [ -z "$(git -C "$R" status --short sut)" ]
  # StrykerJS only ever ran from the copy, on configs inside it.
  [ "$(grep "^npx" "$FAKE_CALLS" | awk "{ print \$5 }" | grep -cvE "^\.stryker-lane/(list-lib_[abc]_js|run-[0-9-]+)\.config\.json\$")" -eq 0 ]
}

# testFramer-2fw.2, from smoke run cc-smoke-4: a harness test loads the SUT
# by $FRAMER_SUT, as harness/run sets it. The per-merge preflight gave it
# none, so it crashed at import. StrykerJS runs tests in a sandbox, so the
# SUT is each test process's working directory, never the copy's path.
@test "mutate --tests harness gives a test FRAMER_SUT as its own working directory, StrykerJS's sandbox" {
  command -v node > /dev/null || skip "needs node"
  list 2> /dev/null
  mkdir -p "$C/harness/support/fix"
  echo 'export FIX_DIR="$HARNESS_DIR/support/fix"' > "$C/harness/support/fix/env.sh"
  NODE_OPTIONS='--import="/x/js-deps.mjs"' "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  opts=$(grep -A1 '^npx' "$FAKE_CALLS" | tail -n 1)
  [[ $opts == *"--import=$V/strykerjs-harness.mjs" ]]
  # A real node in another folder, as a sandbox's test process runs, sees
  # that folder as the SUT and the tree.
  mkdir -p "$D/sandbox-1"
  run bash -c 'cd "$1" && FRAMER_SUT=/elsewhere PATH=/usr/bin:/bin node --import="$2" -e "console.log(process.env.FRAMER_SUT, process.env.HARNESS_DIR)"' x "$D/sandbox-1" "$V/strykerjs-harness.mjs"
  [ "$status" -eq 0 ]
  [ "$output" = "$D/sandbox-1 $D/sandbox-1/harness" ]
}

@test "mutate --tests harness maps a test's import of ../../sut/ to the copy's root, which has no sut/" {
  command -v node > /dev/null || skip "needs node"
  # A sandbox as StrykerJS makes it: the SUT at the root, the harness beside it.
  X="$D/sandbox-2"
  mkdir -p "$X/lib" "$X/harness/e2e"
  echo 'export const who = () => "sandbox";' > "$X/lib/a.js"
  echo '{"type": "module"}' > "$X/package.json"
  cat > "$X/harness/e2e/a-test.js" <<'JS'
import { who } from '../../sut/lib/a.js';
const viaEnv = await import(process.env.FRAMER_SUT + '/lib/a.js');
console.log(who(), viaEnv.who());
JS
  run bash -c 'cd "$1" && PATH=/usr/bin:/bin node --import="$2" harness/e2e/a-test.js' x "$X" "$V/strykerjs-harness.mjs"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "sandbox sandbox" ]
  # A tree with its own sut/ keeps it.
  mkdir -p "$X/sut/lib" && echo 'export const who = () => "tree";' > "$X/sut/lib/a.js"
  run bash -c 'cd "$1" && PATH=/usr/bin:/bin node --import="$2" -e "import(\"./harness/e2e/a-test.js\")"' x "$X" "$V/strykerjs-harness.mjs"
  [ "${lines[0]}" = "tree sandbox" ]
}

# testFramer-2fw.13, from smoke run ts-smoke-1 (unjs/ufo): vitest dir=harness
# kept the project's include, test/**/*.test.ts, so no harness test ran. And
# with no MUTATE_PREFLIGHT_CMD the preflight was StrykerJS's dry run, which
# writes no JUnit, so mutinc.sh failed every per-merge preflight.

# The copy on vitest, with a project config that includes only test/.
vitest_copy() {
  mkdir -p "$C/node_modules/@stryker-mutator/vitest-runner"
  echo '{}' > "$C/node_modules/@stryker-mutator/vitest-runner/package.json"
  printf "import { defineConfig } from 'vitest/config';\nexport default defineConfig({ test: { include: ['test/**/*.test.ts'] } });\n" > "$C/vitest.config.ts"
  echo 'MUTATE_RUNNER=vitest' > "$SD/mutate.env"
}

@test "mutate --tests harness on vitest: a config in .stryker-lane runs the project's with only the harness globs" {
  list 2> /dev/null
  vitest_copy
  run --separate-stderr "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5
  [ "$status" -eq 0 ] || { echo "$output $stderr"; false; }
  [ "$output" = "$(printf 'lib/a.js#3:12:StringLiteral:5\tkilled')" ]
  G="$C/.stryker-lane/vitest.harness.config.mjs"
  [ "$(cfg 4 'c["testRunner"]')" = '"vitest"' ]
  [ "$(cfg 4 'c["vitest"]')" = "{\"configFile\": \"$G\"}" ]
  grep -qxF 'import own from "../vitest.config.ts";' "$G"
  grep -qxF 'const include = ["harness/**/*.{test,spec}.{js,mjs,cjs,ts,mts,cts,jsx,tsx}", "harness/**/*-test.{js,mjs,cjs,ts,mts,cts}"];' "$G"
  grep -qxF 'const skip = [];' "$G"
  grep -qF "{ find: /^(\.\.\/)+sut\//, replacement: here + '/' }" "$G"
  # --tests sut runs the project's own config, as StrykerJS finds it.
  "$SD/mutate" "$C" --tests sut lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(cfg 5 'c.get("vitest")')" = 'null' ]
  # The lane's globs: a ! glob is left out, and one outside harness/ isn't a harness test.
  echo "MUTATE_HARNESS_TESTS='./harness/unit/*.@(test|spec).js !harness/unit/old.test.js test/*.test.js'" >> "$SD/mutate.env"
  run --separate-stderr "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 0 ] || { echo "$output $stderr"; false; }
  grep -qxF 'const include = ["harness/unit/*.{test,spec}.js"];' "$G"
  grep -qxF 'const skip = ["harness/unit/old.test.js"];' "$G"
  [[ $stderr == *"leaves out globs outside harness/: test/*.test.js"* ]]
  # With no project config the generated one stands alone.
  rm "$C/vitest.config.ts"
  "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1
  grep -qxF 'const own = {};' "$G"
  ! grep -q '^import own' "$G"
}

@test "mutate on vitest: a vitest configFile or preflight command the lane set wins over the body's own" {
  list 2> /dev/null
  vitest_copy
  cat >> "$SD/mutate.env" <<'EOF'
MUTATE_STRYKER_CONFIG='{"vitest":{"configFile":"vitest.harness.config.mts"}}'
EOF
  "$SD/mutate" "$C" --tests harness lib/a.js#3:12:StringLiteral:5 > /dev/null 2>&1
  [ "$(cfg 4 'c["vitest"]')" = '{"configFile": "vitest.harness.config.mts"}' ]
  [ ! -e "$C/.stryker-lane/vitest.harness.config.mjs" ]
  JUNIT="$D/pf.xml" "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1
  grep -qxF "npx --no-install vitest run --config $C/vitest.harness.config.mts --reporter=junit --outputFile=$D/pf.xml harness/unit/size.test.js" "$FAKE_CALLS"
  echo "MUTATE_PREFLIGHT_CMD='echo lane > \"\$JUNIT.lane\"'" >> "$SD/mutate.env"
  JUNIT="$D/pf2.xml" "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1 || true
  [ "$(cat "$D/pf2.xml.lane")" = lane ]
  [ "$(grep -c '^npx --no-install vitest' "$FAKE_CALLS")" -eq 1 ]
}

@test "mutate --preflight on vitest with no MUTATE_PREFLIGHT_CMD: vitest's JUnit at \$JUNIT, each case its file and title" {
  list 2> /dev/null
  vitest_copy
  JUNIT="$D/pf.xml" run --separate-stderr "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 0 ] || { echo "$output $stderr"; false; }
  [ "$output" = "preflight	pass" ]
  grep -qxF "npx --no-install vitest run --config $C/.stryker-lane/vitest.harness.config.mjs --reporter=junit --outputFile=$D/pf.xml harness/unit/size.test.js" "$FAKE_CALLS"
  # No StrykerJS dry run: list-mutants' three calls are the only ones.
  [ "$(grep -c '^npx --no-install stryker' "$FAKE_CALLS")" -eq 3 ]
  # vitest's "size > " is gone and the file is the classname, so mutprep.py check finds the test.
  grep -qF '<testcase classname="harness/unit/size.test.js" name="size is big over 10" file="harness/unit/size.test.js"' "$D/pf.xml"
  ! grep -q '&gt;' "$D/pf.xml"
  printf 'harness/unit/size.test.js\tsize is big over 10\nharness/unit/size.test.js\tsize is small\n' > "$D/run.tsv"
  run python3 "$V/../framer-recon/mutprep.py" check "$D/run.tsv" "$D/pf.xml"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == "PREFLIGHT: ok, 2 of 2 merged tests passed in the copy"* ]]
  # A failing case exits 3 by its test.
  FAKE_TEST_FAIL=1 JUNIT="$D/pf2.xml" run "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 3 ]
  [ "$output" = "failed: harness/unit/size.test.js::size is small (expected 'small')" ]
  # --tests sut runs the project's own config, with no files when MUTATE_SUT_TESTS names none.
  JUNIT="$D/pf3.xml" run "$SD/mutate" "$C" --tests sut --preflight
  [ "$status" -eq 0 ]
  grep -qxF "npx --no-install vitest run --config $C/vitest.config.ts --reporter=junit --outputFile=$D/pf3.xml" "$FAKE_CALLS"
}

@test "mutate --preflight on jest: jest-junit's JUnit at \$JUNIT when the copy has it, else StrykerJS's dry run" {
  list 2> /dev/null
  mkdir -p "$C/node_modules/@stryker-mutator/jest-runner"
  echo '{}' > "$C/node_modules/@stryker-mutator/jest-runner/package.json"
  echo 'MUTATE_RUNNER=jest' > "$SD/mutate.env"
  JUNIT="$D/pf.xml" run --separate-stderr "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 0 ]
  [ "$(cfg 4 'c["dryRunOnly"]')" = 'true' ]
  [[ $stderr == *"StrykerJS's dry run writes no JUnit"* ]]
  mkdir -p "$C/node_modules/jest-junit" && echo '{}' > "$C/node_modules/jest-junit/package.json"
  JUNIT="$D/pf2.xml" run "$SD/mutate" "$C" --tests harness --preflight
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -qxF "npx --no-install jest --ci --reporters=default --reporters=jest-junit harness/unit/size.test.js" "$FAKE_CALLS"
  grep -qxF "JEST_JUNIT=$D/pf2.xml {title} true" "$FAKE_CALLS"
  grep -q 'name="size is small" file="harness/unit/size.test.js"' "$D/pf2.xml"
  [ "$(grep -c '^npx --no-install stryker' "$FAKE_CALLS")" -eq 4 ]
}

# The config runs in vitest's own loader, which also bundles its imports.
# node loads it here with a stand-in for vitest/config whose mergeConfig
# joins arrays, as vite's does, and a project config node can load.
@test "the harness's vitest config loads: the project's settings kept, only harness tests, the working directory as dir and SUT" {
  nodejs=$(PATH=/usr/bin:/bin command -v node) || skip "needs node"
  list 2> /dev/null
  vitest_copy
  rm "$C/vitest.config.ts"
  mkdir -p "$C/node_modules/vitest"
  echo '{"name": "vitest", "type": "module", "exports": {"./config": "./config.mjs"}}' > "$C/node_modules/vitest/package.json"
  cat > "$C/node_modules/vitest/config.mjs" <<'JS'
export const configDefaults = { exclude: ['**/node_modules/**'] };
export const defineConfig = (c) => c;
const obj = (v) => v && typeof v === 'object' && !Array.isArray(v) && !(v instanceof RegExp);
export function mergeConfig(a, b) {
  if (typeof a === 'function' || typeof b === 'function') throw new Error('Cannot merge config in form of callback');
  const out = { ...a };
  for (const [k, v] of Object.entries(b)) {
    if (Array.isArray(v) && Array.isArray(out[k])) out[k] = [...out[k], ...v];
    else if (obj(v) && obj(out[k])) out[k] = mergeConfig(out[k], v);
    else out[k] = v;
  }
  return out;
}
JS
  cat > "$C/vitest.config.mjs" <<'JS'
import { defineConfig } from 'vitest/config';
export default defineConfig({ test: { include: ['test/**/*.test.ts'], exclude: ['dist/**'], globals: true,
  typecheck: { enabled: true }, projects: ['test'] } });
JS
  cat > "$D/load.mjs" <<'JS'
const c = await (await import(process.argv[2])).default({ mode: 'test', command: 'serve' });
const a = (c.resolve?.alias || []).find((x) => x.find instanceof RegExp);
console.log(JSON.stringify([c.test.include.length, c.test.include[0], c.test.exclude, c.test.dir, c.test.globals,
  c.test.typecheck.enabled, 'projects' in c.test, a ? '../../sut/src/x.ts'.replace(a.find, a.replacement) : null,
  c.define?.MODE ?? null]));
JS
  G="$C/.stryker-lane/vitest.harness.config.mjs"
  "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1
  grep -qxF 'import own from "../vitest.config.mjs";' "$G"
  # From a sandbox, as StrykerJS's vitest runner loads it.
  X="$C/.stryker-tmp/sandbox-1"
  mkdir -p "$X"
  X=$(cd "$X" && pwd -P)
  run bash -c 'cd "$1" && "$2" "$3" "$4"' x "$X" "$nodejs" "$D/load.mjs" "$G"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "[2,\"harness/**/*.{test,spec}.{js,mjs,cjs,ts,mts,cts,jsx,tsx}\",[\"dist/**\"],\"$X\",true,false,false,\"$X/src/x.ts\",null]" ]
  # A tree with its own sut/ keeps it, and a config that is a function gets vitest's env.
  mkdir -p "$X/sut"
  printf "export default (env) => ({ define: { MODE: env.mode } });\n" > "$C/vitest.config.mjs"
  "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1
  run bash -c 'cd "$1" && "$2" "$3" "$4"' x "$X" "$nodejs" "$D/load.mjs" "$G"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "[2,\"harness/**/*.{test,spec}.{js,mjs,cjs,ts,mts,cts,jsx,tsx}\",[\"**/node_modules/**\"],\"$X\",null,false,false,null,\"test\"]" ]
  # No project config: the generated one stands alone.
  rm "$C/vitest.config.mjs"
  "$SD/mutate" "$C" --tests harness --preflight > /dev/null 2>&1
  run bash -c 'cd "$1" && "$2" "$3" "$4"' x "$X" "$nodejs" "$D/load.mjs" "$G"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ $output == '[2,'*'["**/node_modules/**"],"'"$X"'",null,false,false,null,null]' ]]
}
